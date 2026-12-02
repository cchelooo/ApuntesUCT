import { getApiBaseUrl } from '../apiBaseUrl';
import { canModerate } from '../../domain/moderation/moderation';
import type {
  ModerationAction,
  ModerationDecision,
  ModerationDecisionReceipt,
  ModerationFileDownload,
  ModerationMaterial,
  ModerationMaterialPage,
  ModerationOperation,
  ModerationOperationRequest,
  ModerationOperationState,
  ModerationQueueStatus,
  ModerationVersion,
} from '../../domain/moderation/moderation';

export class ModerationRequestError extends Error {
  status: number;
  code?: string;

  constructor(status: number, message: string, code?: string) {
    super(message);
    this.name = 'ModerationRequestError';
    this.status = status;
    this.code = code;
  }
}

export function moderationErrorMessage(status: number, code?: string): string {
  if (status === 0)
    return 'No se pudo conectar con el servicio de moderación. Revisa tu conexión e inténtalo nuevamente.';
  if (status === 401)
    return 'Tu sesión venció o no es válida. Vuelve a iniciar sesión.';
  if (status === 403)
    return code === 'SELF_REVIEW_FORBIDDEN'
      ? 'No puedes moderar tus propios materiales.'
      : 'No tienes permisos administrativos para realizar esta acción.';
  if (status === 404)
    return 'El material, archivo u operación ya no está disponible. Actualiza los pendientes.';
  if (status === 409) {
    if (code === 'IDEMPOTENCY_CONFLICT')
      return 'La solicitud entra en conflicto con una decisión anterior. Actualiza el detalle antes de continuar.';
    if (code === 'INVALID_TRANSITION')
      return 'El material ya no admite esta decisión. Actualiza los pendientes.';
    return 'El material cambió desde que lo consultaste. Actualiza el detalle antes de decidir nuevamente.';
  }
  return `No se pudo completar la solicitud de moderación (HTTP ${status}). Inténtalo nuevamente.`;
}

async function moderationFetch(
  url: string,
  init: RequestInit
): Promise<Response> {
  try {
    return await fetch(url, init);
  } catch (error) {
    if (init.signal?.aborted) throw error;
    throw new ModerationRequestError(0, moderationErrorMessage(0));
  }
}

async function responseError(
  response: Response
): Promise<ModerationRequestError> {
  // Gateway también puede responder con un cuerpo vacío o un error sin code.
  let body: unknown;
  try {
    body = await response.json();
  } catch {
    body = null;
  }
  const code =
    isRecord(body) && typeof body.code === 'string' ? body.code : undefined;
  return new ModerationRequestError(
    response.status,
    moderationErrorMessage(response.status, code),
    code
  );
}

function isOperationState(value: unknown): value is ModerationOperationState {
  return (
    value === 'PENDING_APPLICATION' || value === 'APPLIED' || value === 'FAILED'
  );
}

function isModerationAction(value: unknown): value is ModerationAction {
  return (
    value === 'APPROVE' ||
    value === 'REJECT' ||
    value === 'VERIFY' ||
    value === 'REVOKE_VERIFICATION' ||
    value === 'RETIRE' ||
    value === 'REOPEN'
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

function isModerationResult(
  value: unknown,
  materialId: string,
  action: ModerationOperationRequest['action']
): value is NonNullable<ModerationOperation['result']> {
  const expectedResult = {
    APPROVE: { status: 'PUBLISHED', verified: false },
    REJECT: { status: 'REJECTED', verified: false },
    VERIFY: { status: 'PUBLISHED', verified: true },
    REVOKE_VERIFICATION: { status: 'PUBLISHED', verified: false },
    RETIRE: { status: 'RETIRED', verified: false },
    REOPEN: { status: 'PENDING_REVIEW', verified: false },
  }[action];
  return (
    isRecord(value) &&
    value.materialId === materialId &&
    value.status === expectedResult.status &&
    value.verified === expectedResult.verified &&
    Number.isInteger(value.revision) &&
    Number(value.revision) >= 1
  );
}

function isModerationFailure(
  value: unknown
): value is NonNullable<ModerationOperation['failure']> {
  return (
    isRecord(value) &&
    Number.isInteger(value.statusCode) &&
    typeof value.code === 'string' &&
    typeof value.message === 'string'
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
  if (!decision.accessToken.trim()) {
    throw new ModerationRequestError(
      401,
      'Tu sesión expiró o no es válida. Inicia sesión nuevamente.'
    );
  }
  if (
    ['REJECT', 'RETIRE', 'REOPEN', 'REVOKE_VERIFICATION'].includes(
      decision.action
    ) &&
    !decision.reason?.trim()
  ) {
    throw new ModerationRequestError(400, 'Esta acción requiere un motivo.');
  }

  const response = await moderationFetch(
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
    throw await responseError(response);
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

  const validReceipt =
    (body.state === 'PENDING_APPLICATION' &&
      body.result === null &&
      body.failure === null) ||
    (body.state === 'APPLIED' &&
      isModerationResult(body.result, decision.materialId, decision.action) &&
      body.failure === null) ||
    (body.state === 'FAILED' &&
      body.result === null &&
      isModerationFailure(body.failure));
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
    result: isModerationResult(
      body.result,
      decision.materialId,
      decision.action
    )
      ? body.result
      : null,
    failure: isModerationFailure(body.failure) ? body.failure : null,
  };
}

export async function fetchModerationOperation(
  request: ModerationOperationRequest,
  signal?: AbortSignal
): Promise<ModerationOperation> {
  assertCanModerate(request.role);
  const response = await moderationFetch(
    `${getApiBaseUrl()}/quality/moderation/operations/${encodeURIComponent(request.operationId)}`,
    {
      headers: { Authorization: `Bearer ${request.accessToken}` },
      signal,
    }
  );
  if (!response.ok) {
    throw await responseError(response);
  }

  const body: unknown = await response.json();
  if (
    !isRecord(body) ||
    body.id !== request.operationId ||
    body.materialId !== request.materialId ||
    !isModerationAction(body.action) ||
    body.action !== request.action ||
    typeof body.actorId !== 'string' ||
    (typeof body.reason !== 'string' && body.reason !== null) ||
    !Number.isInteger(body.expectedRevision) ||
    Number(body.expectedRevision) < 1 ||
    typeof body.createdAt !== 'string' ||
    typeof body.updatedAt !== 'string' ||
    !isOperationState(body.state)
  ) {
    throw new ModerationRequestError(
      502,
      'El estado de moderación no tiene el formato esperado.'
    );
  }

  let result: ModerationOperation['result'] = null;
  let failure: ModerationOperation['failure'] = null;
  if (body.state === 'PENDING_APPLICATION') {
    if (body.result !== null || body.failure !== null) {
      throw new ModerationRequestError(
        502,
        'El estado pendiente contiene un resultado no válido.'
      );
    }
  } else if (body.state === 'APPLIED') {
    if (!isModerationResult(body.result, request.materialId, request.action)) {
      throw new ModerationRequestError(
        502,
        'El resultado aplicado no coincide con la decisión solicitada.'
      );
    }
    if (body.failure !== null) {
      throw new ModerationRequestError(
        502,
        'El resultado aplicado contiene un fallo no válido.'
      );
    }
    result = body.result;
  } else {
    if (body.result !== null || !isModerationFailure(body.failure)) {
      throw new ModerationRequestError(
        502,
        'El resultado fallido no tiene el formato esperado.'
      );
    }
    failure = body.failure;
  }

  return {
    operationId: body.id,
    materialId: body.materialId,
    action: body.action,
    state: body.state,
    result,
    failure,
  };
}

export async function fetchModerationQueue(
  accessToken: string,
  role: string,
  page: number,
  signal?: AbortSignal,
  status: ModerationQueueStatus = 'PENDING_REVIEW'
): Promise<ModerationMaterialPage> {
  assertCanModerate(role);
  if (!accessToken.trim()) {
    throw new ModerationRequestError(
      401,
      'Tu sesión expiró o no es válida. Inicia sesión nuevamente.'
    );
  }
  const response = await moderationFetch(
    `${getApiBaseUrl()}/quality/moderation/materials?${new URLSearchParams({ page: String(page), pageSize: '20', status })}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal,
    }
  );
  if (!response.ok) throw await responseError(response);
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
  if (!accessToken.trim()) {
    throw new ModerationRequestError(
      401,
      'Tu sesión expiró o no es válida. Inicia sesión nuevamente.'
    );
  }
  const response = await moderationFetch(
    `${getApiBaseUrl()}/quality/moderation/materials/${encodeURIComponent(materialId)}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal,
    }
  );
  if (!response.ok) {
    throw await responseError(response);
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
  if (!accessToken.trim()) {
    throw new ModerationRequestError(
      401,
      'Tu sesión expiró o no es válida. Inicia sesión nuevamente.'
    );
  }
  const response = await moderationFetch(
    `${getApiBaseUrl()}/quality/moderation/materials/${encodeURIComponent(materialId)}/versions/${encodeURIComponent(version.id)}/download`,
    { headers: { Authorization: `Bearer ${accessToken}` } }
  );
  if (!response.ok) {
    throw await responseError(response);
  }
  return {
    blob: await response.blob(),
    filename: parseFilename(
      response.headers.get('Content-Disposition'),
      version.originalFilename
    ),
  };
}

export async function previewModerationVersion(
  accessToken: string,
  role: string,
  materialId: string,
  version: ModerationVersion,
  signal?: AbortSignal
): Promise<Blob> {
  assertCanModerate(role);

  if (!accessToken.trim()) {
    throw new ModerationRequestError(401, moderationErrorMessage(401));
  }

  if (version.mimeType !== 'application/pdf') {
    throw new ModerationRequestError(
      415,
      'El archivo seleccionado no es un PDF.'
    );
  }

  const query = new URLSearchParams({
    versionId: version.id,
  });

  const response = await moderationFetch(
    `${getApiBaseUrl()}/materials/admin/${encodeURIComponent(materialId)}/preview?${query}`,
    {
      method: 'GET',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        Accept: 'application/pdf',
      },
      cache: 'no-store',
      signal,
    }
  );

  if (!response.ok) {
    throw await responseError(response);
  }

  const blob = await response.blob();

  if (blob.type !== 'application/pdf') {
    throw new ModerationRequestError(
      502,
      'El servicio no devolvió un archivo PDF válido.'
    );
  }

  return blob;
}
