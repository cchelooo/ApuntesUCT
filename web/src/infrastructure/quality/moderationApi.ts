import { getApiBaseUrl } from '../apiBaseUrl';
import { canModerate } from '../../domain/moderation/moderation';
import type {
  ModerationDecision,
  ModerationDecisionReceipt,
  ModerationFileDownload,
  ModerationMaterial,
  ModerationMaterialPage,
  ModerationOperationState,
  ModerationVersion,
} from '../../domain/moderation/moderation';

export class ModerationRequestError extends Error {
  status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = 'ModerationRequestError';
    this.status = status;
  }
}

function isOperationState(value: unknown): value is ModerationOperationState {
  return (
    value === 'PENDING_APPLICATION' || value === 'APPLIED' || value === 'FAILED'
  );
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function isModerationVersion(value: unknown): value is ModerationVersion {
  if (!isRecord(value)) return false;
  return (
    typeof value.id === 'string' &&
    Number.isInteger(value.versionNumber) &&
    Number(value.versionNumber) >= 1 &&
    typeof value.originalFilename === 'string' &&
    typeof value.mimeType === 'string' &&
    typeof value.fileSize === 'string' &&
    /^[0-9]+$/.test(value.fileSize) &&
    typeof value.createdAt === 'string'
  );
}

function isModerationMaterial(value: unknown): value is ModerationMaterial {
  if (!isRecord(value)) return false;
  return (
    typeof value.id === 'string' &&
    typeof value.uploaderId === 'string' &&
    typeof value.title === 'string' &&
    (typeof value.description === 'string' || value.description === null) &&
    typeof value.materialType === 'string' &&
    (typeof value.externalLink === 'string' || value.externalLink === null) &&
    typeof value.status === 'string' &&
    typeof value.verified === 'boolean' &&
    Number.isInteger(value.revision) &&
    Number(value.revision) >= 1 &&
    (typeof value.currentVersionId === 'string' ||
      value.currentVersionId === null) &&
    Array.isArray(value.versions) &&
    value.versions.every(isModerationVersion) &&
    typeof value.createdAt === 'string' &&
    typeof value.updatedAt === 'string'
  );
}

function isModerationMaterialPage(
  value: unknown
): value is ModerationMaterialPage {
  return (
    isRecord(value) &&
    Array.isArray(value.items) &&
    Number.isInteger(value.page) &&
    Number(value.page) >= 1 &&
    Number.isInteger(value.pageSize) &&
    Number(value.pageSize) >= 1 &&
    Number(value.pageSize) <= 100 &&
    Number.isInteger(value.total) &&
    Number(value.total) >= 0 &&
    value.items.every(isModerationMaterial)
  );
}

function parseFilename(disposition: string | null, fallback: string): string {
  const filename =
    disposition?.match(/filename="?([^";]+)"?/i)?.[1]?.trim() || fallback;
  return filename.replace(/^.*[\\/]/, '') || fallback;
}

function assertCanModerate(role: string): void {
  if (!canModerate(role)) {
    throw new ModerationRequestError(
      403,
      'Solo los moderadores y administradores pueden acceder a la moderación.'
    );
  }
}

export async function submitModerationDecision(
  decision: ModerationDecision
): Promise<ModerationDecisionReceipt> {
  assertCanModerate(decision.role);

  const response = await fetch(
    `${getApiBaseUrl()}/quality/moderation/materials/${encodeURIComponent(decision.materialId)}/decisions`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${decision.accessToken}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': decision.idempotencyKey,
      },
      body: JSON.stringify({
        action: decision.action,
        expectedRevision: decision.expectedRevision,
        ...(decision.reason ? { reason: decision.reason } : {}),
      }),
    }
  );

  if (!response.ok) {
    throw new ModerationRequestError(
      response.status,
      response.status === 403
        ? 'No tienes permisos administrativos para moderar este material.'
        : `La decisión de moderación falló (HTTP ${response.status}).`
    );
  }

  const body: unknown = await response.json();
  if (
    !isRecord(body) ||
    !isOperationState(body.state) ||
    typeof body.id !== 'string'
  ) {
    throw new ModerationRequestError(
      502,
      'La respuesta de moderación no tiene el formato esperado.'
    );
  }

  const expectedStatus =
    decision.action === 'APPROVE' ? 'PUBLISHED' : 'REJECTED';
  const validResult =
    isRecord(body.result) &&
    body.result.materialId === decision.materialId &&
    body.result.status === expectedStatus &&
    typeof body.result.verified === 'boolean' &&
    Number.isInteger(body.result.revision) &&
    Number(body.result.revision) >= 1;
  const validFailure =
    isRecord(body.failure) &&
    Number.isInteger(body.failure.statusCode) &&
    typeof body.failure.code === 'string' &&
    typeof body.failure.message === 'string';
  const validReceipt =
    (body.state === 'PENDING_APPLICATION' &&
      body.result === null &&
      body.failure === null) ||
    (body.state === 'APPLIED' && validResult && body.failure === null) ||
    (body.state === 'FAILED' && body.result === null && validFailure);
  if (!validReceipt) {
    throw new ModerationRequestError(
      502,
      'La respuesta de moderación no confirma el resultado esperado.'
    );
  }

  return {
    httpStatus: response.status,
    state: body.state,
    operationId: body.id,
    result: body.result,
    failure: body.failure,
  };
}

export async function fetchModerationQueue(
  accessToken: string,
  role: string,
  page: number,
  signal?: AbortSignal
): Promise<ModerationMaterialPage> {
  assertCanModerate(role);
  const response = await fetch(
    `${getApiBaseUrl()}/quality/moderation/materials?${new URLSearchParams({ page: String(page), pageSize: '20', status: 'PENDING_REVIEW' })}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal,
    }
  );
  if (!response.ok)
    throw new ModerationRequestError(
      response.status,
      response.status === 403
        ? 'No tienes permisos administrativos para consultar la moderación.'
        : 'No fue posible cargar los materiales pendientes.'
    );
  const body: unknown = await response.json();
  if (!isModerationMaterialPage(body)) {
    throw new ModerationRequestError(
      502,
      'La cola de moderación no tiene el formato esperado.'
    );
  }
  return body;
}

export async function fetchModerationMaterial(
  accessToken: string,
  role: string,
  materialId: string,
  signal?: AbortSignal
): Promise<ModerationMaterial> {
  assertCanModerate(role);
  const response = await fetch(
    `${getApiBaseUrl()}/quality/moderation/materials/${encodeURIComponent(materialId)}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal,
    }
  );
  if (!response.ok) {
    throw new ModerationRequestError(
      response.status,
      response.status === 403
        ? 'No tienes permisos administrativos para consultar este material.'
        : `No fue posible consultar el material (HTTP ${response.status}).`
    );
  }
  const body: unknown = await response.json();
  if (!isModerationMaterial(body)) {
    throw new ModerationRequestError(
      502,
      'El detalle de moderación no tiene el formato esperado.'
    );
  }
  return body;
}

export async function downloadModerationVersion(
  accessToken: string,
  role: string,
  materialId: string,
  version: ModerationVersion
): Promise<ModerationFileDownload> {
  assertCanModerate(role);
  const response = await fetch(
    `${getApiBaseUrl()}/quality/moderation/materials/${encodeURIComponent(materialId)}/versions/${encodeURIComponent(version.id)}/download`,
    { headers: { Authorization: `Bearer ${accessToken}` } }
  );
  if (!response.ok) {
    throw new ModerationRequestError(
      response.status,
      response.status === 403
        ? 'No tienes permisos administrativos para descargar este archivo.'
        : `No fue posible descargar el archivo (HTTP ${response.status}).`
    );
  }
  return {
    blob: await response.blob(),
    filename: parseFilename(
      response.headers.get('Content-Disposition'),
      version.originalFilename
    ),
  };
}
