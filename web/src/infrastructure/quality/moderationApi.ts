import { getApiBaseUrl } from '../apiBaseUrl';

export interface ModerationVersion {
  id: string;
  versionNumber: number;
  originalFilename: string;
  mimeType: string;
  fileSize: string;
  createdAt: string;
}

export interface ModerationMaterial {
  id: string;
  uploaderId: string;
  revision: number;
  status: 'PENDING_REVIEW' | 'PUBLISHED' | 'REJECTED' | 'RETIRED';
  verified: boolean;
  title: string;
  description: string | null;
  materialType: string;
  externalLink: string | null;
  currentVersionId: string | null;
  versions: ModerationVersion[];
  createdAt: string;
  updatedAt: string;
}

export interface ModerationPage {
  items: ModerationMaterial[];
  page: number;
  pageSize: number;
  total: number;
}

export interface ModerationOperation {
  id: string;
  materialId: string;
  action: 'APPROVE' | 'REJECT';
  reason: string | null;
  expectedRevision: number;
  state: 'PENDING_APPLICATION' | 'APPLIED' | 'FAILED';
  failure: { statusCode?: number; code?: string } | null;
}

export class ModerationRequestError extends Error {
  readonly status?: number;
  readonly code?: string;

  constructor(
    message: string,
    status?: number,
    code?: string
  ) {
    super(message);
    this.name = 'ModerationRequestError';
    this.status = status;
    this.code = code;
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

async function request<T>(
  path: string,
  accessToken: string,
  options: { method?: string; body?: unknown; signal?: AbortSignal; idempotencyKey?: string } = {}
): Promise<T> {
  const url = `${getApiBaseUrl()}${path}`;
  let response: Response;
  try {
    response = await fetch(url, {
      method: options.method ?? 'GET',
      signal: options.signal,
      headers: {
        Authorization: `Bearer ${accessToken}`,
        ...(options.body === undefined ? {} : { 'Content-Type': 'application/json' }),
        ...(options.idempotencyKey
          ? { 'Idempotency-Key': options.idempotencyKey }
          : {}),
      },
      ...(options.body === undefined ? {} : { body: JSON.stringify(options.body) }),
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') throw error;
    throw new ModerationRequestError(
      'No se pudo conectar con Quality Service. Revisa tu conexión e inténtalo nuevamente.'
    );
  }

  if (!response.ok) {
    let payload: unknown;
    try {
      payload = await response.json();
    } catch {
      payload = null;
    }
    const code = isRecord(payload) && typeof payload.code === 'string' ? payload.code : undefined;
    const messages: Record<number, string> = {
      400: 'La solicitud de moderación no es válida.',
      401: 'Tu sesión no es válida o expiró. Inicia sesión nuevamente.',
      403: 'No tienes permisos para moderar este material.',
      404: 'El material o la operación ya no está disponible.',
      409: 'El material cambió desde que lo abriste. Actualiza la cola antes de decidir.',
    };
    throw new ModerationRequestError(
      messages[response.status] ??
        `Quality Service no pudo completar la solicitud (HTTP ${response.status}).`,
      response.status,
      code
    );
  }

  try {
    return (await response.json()) as T;
  } catch {
    throw new ModerationRequestError('Quality Service devolvió una respuesta inválida.');
  }
}

export const moderationApi = {
  listPending(
    accessToken: string,
    page: number,
    pageSize: number,
    signal?: AbortSignal
  ) {
    const query = new URLSearchParams({
      page: String(page),
      pageSize: String(pageSize),
      status: 'PENDING_REVIEW',
    });
    return request<ModerationPage>(
      `/quality/moderation/materials?${query}`,
      accessToken,
      { signal }
    );
  },

  getMaterial(accessToken: string, materialId: string, signal?: AbortSignal) {
    return request<ModerationMaterial>(
      `/quality/moderation/materials/${encodeURIComponent(materialId)}`,
      accessToken,
      { signal }
    );
  },

  async downloadVersion(
    accessToken: string,
    materialId: string,
    versionId: string,
    signal?: AbortSignal
  ) {
    const path = `/quality/moderation/materials/${encodeURIComponent(
      materialId
    )}/versions/${encodeURIComponent(versionId)}/download`;
    const url = `${getApiBaseUrl()}${path}`;
    let response: Response;
    try {
      response = await fetch(url, {
        headers: { Authorization: `Bearer ${accessToken}` },
        signal,
      });
    } catch (error) {
      if (error instanceof DOMException && error.name === 'AbortError') throw error;
      throw new ModerationRequestError(
        'No se pudo conectar para descargar el archivo protegido.'
      );
    }
    if (!response.ok) {
      const messages: Record<number, string> = {
        401: 'Tu sesión no es válida o expiró. Inicia sesión nuevamente.',
        403: 'No tienes permisos para acceder a este archivo.',
        404: 'El archivo ya no está disponible.',
        409: 'El archivo cambió. Actualiza el detalle del material.',
      };
      throw new ModerationRequestError(
        messages[response.status] ??
          `No se pudo descargar el archivo (HTTP ${response.status}).`,
        response.status
      );
    }
    return response.blob();
  },

  submitDecision(
    accessToken: string,
    materialId: string,
    decision: { action: 'APPROVE' | 'REJECT'; expectedRevision: number; reason?: string },
    idempotencyKey: string
  ) {
    return request<ModerationOperation>(
      `/quality/moderation/materials/${encodeURIComponent(materialId)}/decisions`,
      accessToken,
      {
        method: 'POST',
        body: decision,
        idempotencyKey,
      }
    );
  },

  getOperation(accessToken: string, operationId: string, signal?: AbortSignal) {
    return request<ModerationOperation>(
      `/quality/moderation/operations/${encodeURIComponent(operationId)}`,
      accessToken,
      { signal }
    );
  },
};

export function getModerationErrorMessage(error: unknown): string {
  return error instanceof ModerationRequestError
    ? error.message
    : 'No fue posible completar la operación de moderación. Inténtalo nuevamente.';
}
