import type {
  ModerationAction,
  ModerationMaterial,
  ModerationMaterialPage,
  ModerationOperation,
} from '../../domain/quality/moderation';
import { getApiBaseUrl } from '../apiBaseUrl';

export const MODERATION_PAGE_SIZE = 20;

export class ModerationRequestError extends Error {
  readonly status?: number;
  readonly isNetworkError: boolean;

  constructor(message: string, status?: number, isNetworkError = false) {
    super(message);
    this.name = 'ModerationRequestError';
    this.status = status;
    this.isNetworkError = isNetworkError;
  }
}

function getModerationUrl(path: string): string {
  return `${getApiBaseUrl()}/quality/moderation${path}`;
}

function authorizationHeaders(accessToken: string): HeadersInit {
  return { Authorization: `Bearer ${accessToken}` };
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function isVersion(value: unknown): boolean {
  return (
    isObject(value) &&
    typeof value.id === 'string' &&
    typeof value.versionNumber === 'number' &&
    typeof value.originalFilename === 'string' &&
    typeof value.mimeType === 'string' &&
    typeof value.fileSize === 'string' &&
    typeof value.createdAt === 'string'
  );
}

function isMaterial(value: unknown): value is ModerationMaterial {
  return (
    isObject(value) &&
    typeof value.id === 'string' &&
    typeof value.uploaderId === 'string' &&
    typeof value.title === 'string' &&
    (typeof value.description === 'string' || value.description === null) &&
    typeof value.materialType === 'string' &&
    (typeof value.externalLink === 'string' || value.externalLink === null) &&
    typeof value.status === 'string' &&
    typeof value.verified === 'boolean' &&
    typeof value.revision === 'number' &&
    (typeof value.currentVersionId === 'string' ||
      value.currentVersionId === null) &&
    Array.isArray(value.versions) &&
    value.versions.every(isVersion) &&
    typeof value.createdAt === 'string' &&
    typeof value.updatedAt === 'string'
  );
}

function isMaterialPage(value: unknown): value is ModerationMaterialPage {
  return (
    isObject(value) &&
    Array.isArray(value.items) &&
    value.items.every(isMaterial) &&
    typeof value.page === 'number' &&
    typeof value.pageSize === 'number' &&
    typeof value.total === 'number'
  );
}

function isOperation(value: unknown): value is ModerationOperation {
  const validResult =
    value &&
    isObject(value) &&
    (value.result === null ||
      (isObject(value.result) &&
        typeof value.result.materialId === 'string' &&
        typeof value.result.status === 'string' &&
        typeof value.result.verified === 'boolean' &&
        typeof value.result.revision === 'number'));
  const validFailure =
    value &&
    isObject(value) &&
    (value.failure === null ||
      (isObject(value.failure) &&
        typeof value.failure.statusCode === 'number' &&
        typeof value.failure.code === 'string' &&
        typeof value.failure.message === 'string'));
  return (
    isObject(value) &&
    typeof value.id === 'string' &&
    typeof value.materialId === 'string' &&
    typeof value.actorId === 'string' &&
    (value.action === 'APPROVE' || value.action === 'REJECT') &&
    (typeof value.reason === 'string' || value.reason === null) &&
    typeof value.expectedRevision === 'number' &&
    (value.state === 'PENDING_APPLICATION' ||
      value.state === 'APPLIED' ||
      value.state === 'FAILED') &&
    validResult &&
    validFailure &&
    (value.state !== 'PENDING_APPLICATION' ||
      (value.result === null && value.failure === null)) &&
    (value.state !== 'APPLIED' ||
      (value.result !== null && value.failure === null)) &&
    (value.state !== 'FAILED' ||
      (value.result === null && value.failure !== null)) &&
    typeof value.createdAt === 'string' &&
    typeof value.updatedAt === 'string'
  );
}

function getErrorMessage(status: number): string {
  switch (status) {
    case 401:
      return 'Tu sesión no está autorizada para esta solicitud. Inicia sesión nuevamente.';
    case 403:
      return 'No tienes permisos para moderar este material.';
    case 404:
      return 'El material, la versión o la operación ya no está disponible.';
    case 409:
      return 'El material cambió o la decisión entra en conflicto. Actualiza el detalle antes de continuar.';
    default:
      return `No se pudo completar la solicitud de moderación (HTTP ${status}).`;
  }
}

async function request(
  path: string,
  accessToken: string,
  init: RequestInit = {}
): Promise<Response> {
  let response: Response;
  try {
    response = await fetch(getModerationUrl(path), {
      cache: 'no-store',
      ...init,
      headers: {
        ...authorizationHeaders(accessToken),
        ...init.headers,
      },
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      throw error;
    }
    throw new ModerationRequestError(
      'No se pudo conectar con Quality Service. Revisa la conexión e inténtalo nuevamente.',
      undefined,
      true
    );
  }
  if (!response.ok) {
    throw new ModerationRequestError(
      getErrorMessage(response.status),
      response.status
    );
  }
  return response;
}

async function readJson<T>(
  response: Response,
  isExpected: (value: unknown) => value is T
): Promise<T> {
  const body: unknown = await response.json();
  if (!isExpected(body)) {
    throw new ModerationRequestError(
      'Quality Service devolvió una respuesta con formato inesperado.'
    );
  }
  return body;
}

export async function fetchPendingModerationMaterials(
  accessToken: string,
  page: number,
  signal?: AbortSignal
): Promise<ModerationMaterialPage> {
  const params = new URLSearchParams({
    status: 'PENDING_REVIEW',
    page: String(page),
    pageSize: String(MODERATION_PAGE_SIZE),
  });
  const response = await request(
    `/materials?${params.toString()}`,
    accessToken,
    { signal }
  );
  return readJson(response, isMaterialPage);
}

export async function fetchModerationMaterial(
  accessToken: string,
  materialId: string,
  signal?: AbortSignal
): Promise<ModerationMaterial> {
  const response = await request(
    `/materials/${encodeURIComponent(materialId)}`,
    accessToken,
    { signal }
  );
  return readJson(response, isMaterial);
}

export async function downloadModerationVersion(
  accessToken: string,
  materialId: string,
  versionId: string
): Promise<{ blob: Blob; filename: string }> {
  const response = await request(
    `/materials/${encodeURIComponent(materialId)}/versions/${encodeURIComponent(versionId)}/download`,
    accessToken
  );
  const disposition = response.headers.get('Content-Disposition') ?? '';
  const encodedName = disposition.match(/filename\*=UTF-8''([^;]+)/i)?.[1];
  const quotedName = disposition.match(/filename="?([^";]+)"?/i)?.[1];
  const filename = encodedName
    ? decodeURIComponent(encodedName)
    : (quotedName ?? 'material');
  return { blob: await response.blob(), filename };
}

export async function submitModerationDecision(
  accessToken: string,
  input: {
    materialId: string;
    action: ModerationAction;
    expectedRevision: number;
    reason?: string;
    idempotencyKey: string;
  }
): Promise<ModerationOperation> {
  const response = await request(
    `/materials/${encodeURIComponent(input.materialId)}/decisions`,
    accessToken,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Idempotency-Key': input.idempotencyKey,
      },
      body: JSON.stringify({
        action: input.action,
        expectedRevision: input.expectedRevision,
        ...(input.reason ? { reason: input.reason } : {}),
      }),
    }
  );
  return readJson(response, isOperation);
}

export async function fetchModerationOperation(
  accessToken: string,
  operationId: string,
  signal?: AbortSignal
): Promise<ModerationOperation> {
  const response = await request(
    `/operations/${encodeURIComponent(operationId)}`,
    accessToken,
    { signal }
  );
  return readJson(response, isOperation);
}
