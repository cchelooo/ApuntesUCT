import type {
  CreatedMaterial,
  CreateMaterialRequest,
  CreateMaterialResponse,
  MaterialDetailResponse,
  MaterialCurrentVersion,
  ListMaterialsParams,
} from '../../domain/material/materialApi';

import type { MaterialApiError } from './materialErrorHandler';
import { mapRawMaterialPage } from './mapMaterial';
import type { RawMaterialPage } from './rawMaterial';
import type { MaterialPage } from '../../domain/material/materialPage';
import { getApiBaseUrl } from '../apiBaseUrl';

export interface MaterialRequestOptions {
  accessToken?: string;
  signal?: AbortSignal;
}

function getMaterialsUrl(path = ''): string {
  return `${getApiBaseUrl()}/materials${path}`;
}

export const DEFAULT_MATERIALS_PAGE_SIZE = 20;

export type MaterialsParams = ListMaterialsParams;

export class MaterialRequestError extends Error implements MaterialApiError {
  status?: number;
  isNetworkError?: boolean;

  constructor(
    message: string,
    init: { status?: number; isNetworkError?: boolean }
  ) {
    super(message);
    this.name = 'MaterialRequestError';
    this.status = init.status;
    this.isNetworkError = init.isNetworkError;
  }
}

export function isMaterialNotFound(error: unknown): boolean {
  return (
    error instanceof MaterialRequestError &&
    (error.status === 404 || error.status === 400)
  );
}

export function isMaterialForbidden(error: unknown): boolean {
  return error instanceof MaterialRequestError && error.status === 403;
}

async function throwApiError(response: Response): Promise<never> {
  const body = await response.text();
  let message = body;

  if (body) {
    try {
      const parsed: unknown = JSON.parse(body);
      if (
        typeof parsed === 'object' &&
        parsed !== null &&
        'message' in parsed
      ) {
        const apiMessage = parsed.message;
        message = Array.isArray(apiMessage)
          ? apiMessage.join(', ')
          : String(apiMessage);
      }
    } catch {
      message = body;
    }
  }

  throw new MaterialRequestError(
    `Error al consultar Material Service (status ${response.status})${
      message ? `: ${message}` : ''
    }`,
    { status: response.status }
  );
}

function isRawMaterialPage(value: unknown): value is RawMaterialPage {
  if (typeof value !== 'object' || value === null) return false;
  const candidate = value as Partial<RawMaterialPage>;
  return (
    Array.isArray(candidate.items) &&
    typeof candidate.page === 'number' &&
    typeof candidate.pageSize === 'number' &&
    typeof candidate.total === 'number'
  );
}

export async function fetchMaterials(
  { page = 1, pageSize = DEFAULT_MATERIALS_PAGE_SIZE }: MaterialsParams = {},
  signal?: AbortSignal
): Promise<MaterialPage> {
  const params = new URLSearchParams({
    page: String(page),
    pageSize: String(pageSize),
  });

  const url = getMaterialsUrl(`?${params.toString()}`);
  let response: Response;
  try {
    response = await fetch(url, {
      signal,
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      throw error;
    }
    throw new MaterialRequestError('Fallo de red al obtener materiales', {
      isNetworkError: true,
    });
  }

  if (!response.ok) {
    throw new MaterialRequestError(
      `No se pudieron obtener los materiales (status ${response.status})`,
      { status: response.status }
    );
  }

  const body: unknown = await response.json();
  if (!isRawMaterialPage(body)) {
    throw new MaterialRequestError(
      'La respuesta de materiales no tiene el formato esperado',
      {}
    );
  }

  return mapRawMaterialPage(body);
}

export type MaterialTypeValue =
  'DOCUMENT' | 'PRESENTATION' | 'EXAM' | 'SUMMARY' | 'LINK';

export interface UploadMaterialInput {
  title: string;
  description?: string;
  year: string;
  type: MaterialTypeValue;
  subjectId: string;
  careerId?: string;
  professorId?: string;
  externalLink?: string;
  file?: File | Blob;
}

function isValidCreateMaterialResponse(
  value: unknown
): value is CreateMaterialResponse {
  if (typeof value !== 'object' || value === null) return false;
  const candidate = value as Partial<CreateMaterialResponse>;
  const data = candidate.data as Partial<CreatedMaterial> | undefined;
  return (
    typeof data === 'object' &&
    data !== null &&
    typeof data.id === 'string' &&
    data.id.trim().length > 0 &&
    data.status === 'PENDING_REVIEW'
  );
}

export async function uploadMaterial(
  input: UploadMaterialInput | FormData,
  options: MaterialRequestOptions = {}
): Promise<CreateMaterialResponse> {
  let body: FormData;
  if (input instanceof FormData) {
    body = input;
  } else {
    body = new FormData();
    body.append('title', input.title);
    if (input.description) body.append('description', input.description);
    body.append('year', input.year);
    body.append('type', input.type);
    body.append('subjectId', input.subjectId);
    if (input.careerId) body.append('careerId', input.careerId);
    if (input.professorId) body.append('professorId', input.professorId);
    if (input.externalLink) body.append('externalLink', input.externalLink);
    if (input.file) body.append('file', input.file);
  }

  const url = getMaterialsUrl();
  let response: Response;
  try {
    response = await fetch(url, {
      method: 'POST',
      body,
      signal: options.signal,
      headers: options.accessToken
        ? { Authorization: `Bearer ${options.accessToken}` }
        : undefined,
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      throw error;
    }
    throw new MaterialRequestError('Fallo de red al subir el material', {
      isNetworkError: true,
    });
  }

  if (!response.ok) {
    let errorMessage = `No se pudo subir el material (status ${response.status})`;
    const data: unknown = await response.json().catch(() => null);
    if (data && typeof data === 'object' && 'message' in data) {
      errorMessage = Array.isArray(data.message)
        ? data.message.join(', ')
        : String(data.message);
    }

    throw new MaterialRequestError(errorMessage, {
      status: response.status,
    });
  }

  let parsed: unknown;
  try {
    parsed = await response.json();
  } catch {
    throw new MaterialRequestError(
      'La respuesta del servidor al subir el material no es válida.',
      {}
    );
  }

  if (!isValidCreateMaterialResponse(parsed)) {
    throw new MaterialRequestError(
      'La respuesta del servidor no incluye el identificador o estado del material.',
      {}
    );
  }

  return parsed;
}

export function buildMaterialDownloadUrl(
  materialId: string,
  versionId?: string
): string {
  return (
    getMaterialsUrl(`/${encodeURIComponent(materialId)}/download`) +
    (versionId ? `?${new URLSearchParams({ versionId })}` : '')
  );
}

export async function fetchMaterial(
  materialId: string,
  signal?: AbortSignal
): Promise<MaterialDetailResponse> {
  const response = await fetch(
    getMaterialsUrl(`/${encodeURIComponent(materialId)}`),
    { signal }
  );

  if (!response.ok) {
    await throwApiError(response);
  }

  return (await response.json()) as MaterialDetailResponse;
}

export async function createMaterial(
  material: CreateMaterialRequest,
  options: MaterialRequestOptions = {}
): Promise<CreateMaterialResponse> {
  const formData = new FormData();
  formData.append('title', material.title);
  formData.append('year', material.year);
  formData.append('type', material.type);
  formData.append('subjectId', material.subjectId);

  if (material.description !== undefined) {
    formData.append('description', material.description);
  }
  if (material.careerId !== undefined) {
    formData.append('careerId', material.careerId);
  }
  if (material.professorId !== undefined) {
    formData.append('professorId', material.professorId);
  }
  if (material.externalLink !== undefined) {
    formData.append('externalLink', material.externalLink);
  }
  if (material.file !== undefined) {
    formData.append('file', material.file);
  }

  return uploadMaterial(formData, options);
}

export async function downloadMaterial(materialId: string): Promise<Response> {
  const response = await fetch(buildMaterialDownloadUrl(materialId));

  if (!response.ok) {
    await throwApiError(response);
  }

  return response;
}

export async function createMaterialVersion(
  materialId: string,
  file: File,
  options: MaterialRequestOptions = {}
): Promise<MaterialCurrentVersion> {
  const body = new FormData();
  body.append('file', file);
  let response: Response;
  try {
    response = await fetch(
      getMaterialsUrl(`/${encodeURIComponent(materialId)}/versions`),
      {
        method: 'POST',
        body,
        signal: options.signal,
        headers: options.accessToken
          ? { Authorization: `Bearer ${options.accessToken}` }
          : undefined,
      }
    );
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      throw error;
    }
    throw new MaterialRequestError('Fallo de red al subir la versión', {
      isNetworkError: true,
    });
  }
  if (!response.ok) await throwApiError(response);
  return (await response.json()) as MaterialCurrentVersion;
}
