import { fault } from './service-assertion';

/** Acciones S3-04 admitidas por el contrato privado Quality → Material. */
export const DECISION_ACTIONS = [
  'APPROVE',
  'REJECT',
  'RETIRE',
  'REOPEN',
  'VERIFY',
  'REVOKE_VERIFICATION',
] as const;
export type DecisionAction = (typeof DECISION_ACTIONS)[number];
export type Decision = { action: DecisionAction; expectedRevision: number; reason?: string };
export type MaterialStatus = 'PENDING_REVIEW' | 'PUBLISHED' | 'REJECTED' | 'RETIRED';
export type DecisionEffect = { status: MaterialStatus; verified: boolean };

const REASON_REQUIRED: ReadonlySet<DecisionAction> = new Set([
  'REJECT',
  'RETIRE',
  'REOPEN',
  'REVOKE_VERIFICATION',
]);
export function requiresReason(action: DecisionAction): boolean {
  return REASON_REQUIRED.has(action);
}

/** Resultado esperado de una acción, independiente del estado previo. */
export function outcomeFor(action: DecisionAction): DecisionEffect {
  switch (action) {
    case 'APPROVE':
      return { status: 'PUBLISHED', verified: false };
    case 'REJECT':
      return { status: 'REJECTED', verified: false };
    case 'RETIRE':
      return { status: 'RETIRED', verified: false };
    case 'REOPEN':
      return { status: 'PENDING_REVIEW', verified: false };
    case 'VERIFY':
      return { status: 'PUBLISHED', verified: true };
    case 'REVOKE_VERIFICATION':
      return { status: 'PUBLISHED', verified: false };
  }
}

/** Estado previo exigido por S3-04; null si la transición no es válida. */
export function transitionFor(
  action: DecisionAction,
  current: { status: string; verified: boolean },
): DecisionEffect | null {
  const allowed =
    action === 'APPROVE' || action === 'REJECT'
      ? current.status === 'PENDING_REVIEW'
      : action === 'RETIRE'
        ? current.status === 'PUBLISHED'
        : action === 'REOPEN'
          ? current.status === 'REJECTED' || current.status === 'RETIRED'
          : action === 'VERIFY'
            ? current.status === 'PUBLISHED' && current.verified === false
            : current.status === 'PUBLISHED' && current.verified === true;
  return allowed ? outcomeFor(action) : null;
}

export function decision(body: unknown): Decision {
  if (!body || typeof body !== 'object' || Array.isArray(body))
    throw fault(400, 'VALIDATION_ERROR', 'Solicitud inválida.');
  const b = body as Record<string, unknown>;
  if (
    Object.keys(b).some((k) => !['action', 'expectedRevision', 'reason'].includes(k)) ||
    typeof b.action !== 'string' ||
    !DECISION_ACTIONS.includes(b.action as DecisionAction) ||
    !Number.isInteger(b.expectedRevision) ||
    Number(b.expectedRevision) < 1 ||
    Number(b.expectedRevision) > 2147483647
  )
    throw fault(
      400,
      'VALIDATION_ERROR',
      'Se requiere una acción válida y expectedRevision entero positivo.',
    );
  if (
    b.reason !== undefined &&
    (typeof b.reason !== 'string' || !b.reason.trim() || b.reason.trim().length > 2000)
  )
    throw fault(400, 'VALIDATION_ERROR', 'Motivo inválido.');
  if (requiresReason(b.action as DecisionAction) && b.reason === undefined)
    throw fault(400, 'VALIDATION_ERROR', `La acción ${b.action} exige un motivo.`);
  return {
    action: b.action as DecisionAction,
    expectedRevision: b.expectedRevision as number,
    ...(typeof b.reason === 'string' ? { reason: b.reason.trim() } : {}),
  };
}
export function pageQuery(query: Record<string, unknown>) {
  if (Object.keys(query).some((k) => !['page', 'pageSize', 'status'].includes(k)))
    throw fault(400, 'VALIDATION_ERROR', 'Parámetro desconocido.');
  const integer = (key: string, fallback: number, max: number) => {
    const v = query[key];
    if (v === undefined) return fallback;
    if (typeof v !== 'string' || !/^\d+$/.test(v) || Number(v) < 1 || Number(v) > max)
      throw fault(400, 'VALIDATION_ERROR', 'Paginación inválida.');
    return Number(v);
  };
  const page = integer('page', 1, 2147483647),
    pageSize = integer('pageSize', 20, 100);
  const status = query.status ?? 'PENDING_REVIEW';
  if (
    typeof status !== 'string' ||
    !['PENDING_REVIEW', 'PUBLISHED', 'REJECTED', 'RETIRED'].includes(status) ||
    (page - 1) * pageSize > 2147483647
  )
    throw fault(400, 'VALIDATION_ERROR', 'Filtro o desplazamiento inválido.');
  return {
    page,
    pageSize,
    status: status as 'PENDING_REVIEW' | 'PUBLISHED' | 'REJECTED' | 'RETIRED',
  };
}
