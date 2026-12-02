import type {
  ReportOperation,
  ReportReason,
} from '../../domain/quality/qualityInteractions';
import { canModerate } from '../../domain/moderation/moderation';
import type {
  ModerationReport,
  ModerationReportPage,
  ModerationReportReason,
  ModerationReportStatus,
  ModerationReportUpdate,
} from '../../domain/quality/moderationReport';
import { getApiBaseUrl } from '../apiBaseUrl';

export type ReportReasonContract = ModerationReportReason;

export interface CreateReportInput {
  materialId: string;
  reason: ReportReasonContract;
  details?: string;
  accessToken: string;
  idempotencyKey: string;
}

export interface CreateReportReceipt {
  httpStatus: number;
  reportId: string;
  status: string;
}

export class ReportRequestError extends Error {
  status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = 'ReportRequestError';
    this.status = status;
  }
}

function assertCanManageReports(role: string, accessToken: string): void {
  if (!canModerate(role)) {
    throw new ReportRequestError(
      403,
      'Solo usuarios MODERATOR o ADMIN pueden gestionar reportes.'
    );
  }
  if (!accessToken.trim()) {
    throw new ReportRequestError(
      401,
      'Tu sesión expiró o no es válida. Inicia sesión nuevamente.'
    );
  }
}

function isReportReason(value: unknown): value is ModerationReportReason {
  return (
    value === 'INAPPROPRIATE_CONTENT' ||
    value === 'COPYRIGHT' ||
    value === 'INCORRECT_INFORMATION' ||
    value === 'BROKEN_RESOURCE' ||
    value === 'OTHER'
  );
}

function isReportStatus(value: unknown): value is ModerationReportStatus {
  return (
    value === 'OPEN' ||
    value === 'IN_REVIEW' ||
    value === 'RESOLVED' ||
    value === 'DISMISSED'
  );
}

function isModerationReport(value: unknown): value is ModerationReport {
  if (typeof value !== 'object' || value === null) return false;
  const report = value as Record<string, unknown>;
  return (
    typeof report.id === 'string' &&
    typeof report.materialId === 'string' &&
    typeof report.userId === 'string' &&
    isReportReason(report.reason) &&
    (typeof report.details === 'string' || report.details === null) &&
    isReportStatus(report.status) &&
    (typeof report.resolutionNote === 'string' ||
      report.resolutionNote === null) &&
    typeof report.createdAt === 'string' &&
    typeof report.updatedAt === 'string'
  );
}

function isModerationReportPage(value: unknown): value is ModerationReportPage {
  if (typeof value !== 'object' || value === null) return false;
  const page = value as Record<string, unknown>;
  return (
    Array.isArray(page.items) &&
    page.items.every(isModerationReport) &&
    Number.isInteger(page.page) &&
    Number(page.page) >= 1 &&
    Number.isInteger(page.pageSize) &&
    Number(page.pageSize) >= 1 &&
    Number(page.pageSize) <= 100 &&
    Number.isInteger(page.total) &&
    Number(page.total) >= 0
  );
}

function statusErrorMessage(status: number): string {
  if (status === 401)
    return 'Tu sesión expiró o no es válida. Inicia sesión nuevamente.';
  if (status === 403)
    return 'No tienes permisos administrativos para gestionar este reporte.';
  if (status === 409)
    return 'El reporte cambió desde la última consulta. Actualiza la lista e inténtalo nuevamente.';
  if (status === 503)
    return 'Quality Service no está disponible. Inténtalo nuevamente más tarde.';
  return `La operación de reportes falló (HTTP ${status}).`;
}

export async function fetchModerationReports(
  accessToken: string,
  role: string,
  page = 1,
  status?: ModerationReportStatus,
  signal?: AbortSignal
): Promise<ModerationReportPage> {
  assertCanManageReports(role, accessToken);
  const params = new URLSearchParams({
    page: String(page),
    pageSize: '20',
    ...(status ? { status } : {}),
  });
  const response = await fetch(
    `${getApiBaseUrl()}/quality/moderation/reports?${params}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal,
    }
  );
  if (!response.ok) {
    throw new ReportRequestError(
      response.status,
      statusErrorMessage(response.status)
    );
  }

  const body: unknown = await response.json();
  if (!isModerationReportPage(body) || body.page !== page) {
    throw new ReportRequestError(
      502,
      'La lista de reportes no tiene el formato esperado.'
    );
  }
  return body;
}

export async function updateModerationReport(
  update: ModerationReportUpdate,
  signal?: AbortSignal
): Promise<ModerationReport> {
  assertCanManageReports(update.role, update.accessToken);
  if (update.status !== 'IN_REVIEW' && !update.resolutionNote?.trim()) {
    throw new ReportRequestError(
      400,
      'Indica una nota de resolución para cerrar el reporte.'
    );
  }
  const response = await fetch(
    `${getApiBaseUrl()}/quality/moderation/reports/${encodeURIComponent(update.reportId)}`,
    {
      method: 'PATCH',
      headers: {
        Authorization: `Bearer ${update.accessToken}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': update.idempotencyKey,
      },
      body: JSON.stringify({
        status: update.status,
        expectedUpdatedAt: update.expectedUpdatedAt,
        ...(update.resolutionNote
          ? { resolutionNote: update.resolutionNote.trim() }
          : {}),
      }),
      signal,
    }
  );
  if (!response.ok) {
    throw new ReportRequestError(
      response.status,
      statusErrorMessage(response.status)
    );
  }
  if (response.status !== 200) {
    throw new ReportRequestError(
      502,
      'Quality Service no confirmó la actualización del reporte.'
    );
  }

  const body: unknown = await response.json();
  if (
    !isModerationReport(body) ||
    body.id !== update.reportId ||
    body.status !== update.status
  ) {
    throw new ReportRequestError(
      502,
      'Quality Service no confirmó el estado solicitado para el reporte.'
    );
  }
  return body;
}

export async function createMaterialReport(
  input: CreateReportInput,
  signal?: AbortSignal
): Promise<CreateReportReceipt> {
  if (!input.accessToken.trim()) {
    throw new ReportRequestError(401, 'Se requiere una sesión autenticada.');
  }
  if (input.reason === 'OTHER' && !input.details?.trim()) {
    throw new ReportRequestError(
      400,
      'El motivo OTHER requiere una explicación.'
    );
  }

  const response = await fetch(
    `${getApiBaseUrl()}/quality/materials/${encodeURIComponent(input.materialId)}/reports`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${input.accessToken}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': input.idempotencyKey,
      },
      body: JSON.stringify({
        reason: input.reason,
        ...(input.details ? { details: input.details } : {}),
      }),
      signal,
    }
  );

  if (response.status !== 200 && response.status !== 201) {
    throw new ReportRequestError(
      response.status,
      `No fue posible crear el reporte (HTTP ${response.status}).`
    );
  }

  const body = (await response.json()) as {
    id?: unknown;
    status?: unknown;
  };
  if (typeof body.id !== 'string') {
    throw new ReportRequestError(
      502,
      'La respuesta del reporte no tiene el formato esperado.'
    );
  }

  return {
    httpStatus: response.status,
    reportId: body.id,
    status: typeof body.status === 'string' ? body.status : 'OPEN',
  };
}

const contractReasons: Record<ReportReason, ReportReasonContract> = {
  'incorrect-content': 'INCORRECT_INFORMATION',
  'broken-link': 'BROKEN_RESOURCE',
  spam: 'INAPPROPRIATE_CONTENT',
  copyright: 'COPYRIGHT',
  other: 'OTHER',
};

// Preserve the key for retries of an unchanged request, including network failures.
export function createReportAdapter() {
  let previous: { fingerprint: string; key: string } | undefined;
  return {
    async submitReport(operation: ReportOperation, signal?: AbortSignal) {
      const fingerprint = JSON.stringify(operation);
      if (previous?.fingerprint !== fingerprint) {
        previous = { fingerprint, key: crypto.randomUUID() };
      }
      await createMaterialReport(
        {
          ...operation,
          reason: contractReasons[operation.reason],
          idempotencyKey: previous.key,
        },
        signal
      );
      return { source: 'api' as const };
    },
  };
}
