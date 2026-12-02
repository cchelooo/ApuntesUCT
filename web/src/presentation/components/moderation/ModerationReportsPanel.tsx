import {
  onlineManager,
  useMutation,
  useQuery,
  useQueryClient,
} from '@tanstack/react-query';
import { useRef, useState } from 'react';
import { canModerate } from '../../../domain/moderation/moderation';
import type {
  ModerationReport,
  ModerationReportPage,
  ModerationReportStatus,
  ModerationReportUpdate,
  ModerationReportUpdateStatus,
} from '../../../domain/quality/moderationReport';
import {
  fetchModerationReports,
  ReportRequestError,
  updateModerationReport,
} from '../../../infrastructure/quality/reportApi';
import { Alert } from '../Alert';
import { Button } from '../Button';

type ReportFilter = ModerationReportStatus | 'ALL';

function isReportFilter(value: string): value is ReportFilter {
  return (
    value === 'ALL' ||
    value === 'OPEN' ||
    value === 'IN_REVIEW' ||
    value === 'RESOLVED' ||
    value === 'DISMISSED'
  );
}

const reportReasons: Record<ModerationReport['reason'], string> = {
  INAPPROPRIATE_CONTENT: 'Contenido inapropiado',
  COPYRIGHT: 'Posible infracción de derechos de autor',
  INCORRECT_INFORMATION: 'Información incorrecta',
  BROKEN_RESOURCE: 'Recurso o enlace roto',
  OTHER: 'Otro motivo',
};

const reportStatuses: Record<ModerationReportStatus, string> = {
  OPEN: 'Abierto',
  IN_REVIEW: 'En revisión',
  RESOLVED: 'Resuelto',
  DISMISSED: 'Descartado',
};

function getErrorMessage(error: unknown): string {
  if (
    typeof error === 'object' &&
    error !== null &&
    'status' in error &&
    error.status === 401
  ) {
    return 'Tu sesión expiró o no es válida. Inicia sesión nuevamente.';
  }
  if (
    typeof error === 'object' &&
    error !== null &&
    'status' in error &&
    error.status === 403
  ) {
    return 'No tienes permisos administrativos para gestionar este reporte.';
  }
  if (
    typeof error === 'object' &&
    error !== null &&
    'status' in error &&
    error.status === 409
  ) {
    return 'El reporte cambió mientras lo revisabas. La lista se actualizó; revisa el estado vigente y decide cómo continuar.';
  }
  if (
    typeof error === 'object' &&
    error !== null &&
    'status' in error &&
    error.status === 0
  ) {
    return 'No se pudo conectar con Quality Service. Verifica tu conexión e inténtalo nuevamente.';
  }
  if (error instanceof TypeError) {
    return 'No se pudo conectar con Quality Service. Verifica tu conexión e inténtalo nuevamente.';
  }
  return error instanceof Error
    ? error.message
    : 'No se pudo completar la operación de reportes.';
}

function updateMessage(status: ModerationReportUpdateStatus): string {
  if (status === 'IN_REVIEW') return 'Reporte marcado en revisión.';
  if (status === 'RESOLVED') return 'Reporte resuelto.';
  return 'Reporte descartado.';
}

export interface ModerationReportsPanelProps {
  accessToken?: string;
  role?: string;
  userId?: string;
}

export function ModerationReportsPanel({
  accessToken,
  role,
  userId,
}: ModerationReportsPanelProps) {
  const queryClient = useQueryClient();
  const [page, setPage] = useState(1);
  const [filter, setFilter] = useState<ReportFilter>('OPEN');
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [notice, setNotice] = useState('');
  const idempotencyByReport = useRef(
    new Map<string, { fingerprint: string; key: string }>()
  );
  const authorized =
    canModerate(role) &&
    typeof accessToken === 'string' &&
    !!accessToken.trim();
  const queryKey = ['moderation-reports', accessToken, page, filter] as const;
  const reports = useQuery({
    queryKey,
    queryFn: ({ signal }) =>
      fetchModerationReports(
        accessToken ?? '',
        role ?? '',
        page,
        filter === 'ALL' ? undefined : filter,
        signal
      ),
    enabled: authorized,
    retry: false,
  });
  const updateMutation = useMutation({
    networkMode: 'always',
    mutationFn: (update: ModerationReportUpdate) => {
      if (!onlineManager.isOnline() || navigator.onLine === false) {
        throw new ReportRequestError(
          0,
          'No se pudo conectar con Quality Service. Verifica tu conexión e inténtalo nuevamente.'
        );
      }
      return updateModerationReport(update);
    },
    retry: false,
    onSuccess: (updatedReport, update) => {
      const currentKeyPrefix = ['moderation-reports', accessToken];
      queryClient.setQueryData<ModerationReportPage>(queryKey, (current) => {
        if (!current) return current;
        const remainsInFilter =
          filter === 'ALL' || updatedReport.status === filter;
        const exists = current.items.some(
          (report) => report.id === updatedReport.id
        );
        return {
          ...current,
          items: remainsInFilter
            ? current.items.map((report) =>
                report.id === updatedReport.id ? updatedReport : report
              )
            : current.items.filter((report) => report.id !== updatedReport.id),
          total:
            !remainsInFilter && exists
              ? Math.max(0, current.total - 1)
              : current.total,
        };
      });
      idempotencyByReport.current.delete(updatedReport.id);
      setNotice(updateMessage(update.status));
      void queryClient.invalidateQueries({ queryKey: currentKeyPrefix });
    },
    onError: async (error, update) => {
      if (!(error instanceof ReportRequestError) || error.status !== 409) {
        return;
      }

      idempotencyByReport.current.delete(update.reportId);
      setNotes((current) => {
        if (!(update.reportId in current)) return current;
        const next = { ...current };
        delete next[update.reportId];
        return next;
      });
      await queryClient.invalidateQueries({
        queryKey: ['moderation-reports', accessToken],
      });
    },
  });

  const lastPage = reports.data
    ? Math.max(1, Math.ceil(reports.data.total / reports.data.pageSize))
    : page;
  if (!reports.isFetching && !reports.isError && page > lastPage) {
    setPage(lastPage);
  }

  if (!authorized) return null;

  function submitUpdate(
    report: ModerationReport,
    status: ModerationReportUpdateStatus
  ) {
    const resolutionNote = notes[report.id]?.trim();
    const fingerprint = JSON.stringify([
      accessToken,
      report.id,
      status,
      report.updatedAt,
      resolutionNote ?? '',
    ]);
    const previous = idempotencyByReport.current.get(report.id);
    const attempt =
      previous?.fingerprint === fingerprint
        ? previous
        : { fingerprint, key: crypto.randomUUID() };
    idempotencyByReport.current.set(report.id, attempt);
    setNotice('');
    updateMutation.mutate({
      reportId: report.id,
      status,
      expectedUpdatedAt: report.updatedAt,
      ...(status === 'IN_REVIEW' ? {} : { resolutionNote }),
      accessToken,
      role,
      idempotencyKey: attempt.key,
    });
  }

  return (
    <section
      aria-labelledby="moderation-reports-title"
      className="space-y-4 rounded-md border border-catalog-line bg-catalog-paper p-5"
    >
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h2
            id="moderation-reports-title"
            className="font-display text-xl text-catalog-ink"
          >
            Reportes de la comunidad
          </h2>
          <p className="mt-1 text-sm text-catalog-ink/70">
            Resolver un reporte no modifica el estado ni la verificación del
            material.
          </p>
        </div>
        <label className="grid gap-1 text-sm">
          Filtrar reportes
          <select
            aria-label="Filtrar reportes por estado"
            className="min-h-11 rounded border border-catalog-line bg-white px-3"
            value={filter}
            disabled={updateMutation.isPending}
            onChange={(event) => {
              if (!isReportFilter(event.target.value)) return;
              setFilter(event.target.value);
              setPage(1);
              setNotice('');
            }}
          >
            <option value="OPEN">Abiertos</option>
            <option value="IN_REVIEW">En revisión</option>
            <option value="RESOLVED">Resueltos</option>
            <option value="DISMISSED">Descartados</option>
            <option value="ALL">Todos</option>
          </select>
        </label>
      </header>

      {notice && <Alert variant="success" message={notice} />}
      {updateMutation.error && (
        <Alert
          variant="error"
          message={getErrorMessage(updateMutation.error)}
        />
      )}
      {reports.isPending && <p role="status">Cargando reportes…</p>}
      {reports.isError && (
        <div className="space-y-3">
          <Alert variant="error" message={getErrorMessage(reports.error)} />
          <Button
            type="button"
            variant="secondary"
            disabled={reports.isFetching}
            onClick={() => void reports.refetch()}
          >
            {reports.isFetching ? 'Reintentando…' : 'Reintentar reportes'}
          </Button>
        </div>
      )}
      {!reports.isError && reports.data?.items.length === 0 && (
        <p className="rounded border border-catalog-line p-4">
          No hay reportes para este filtro.
        </p>
      )}

      {!reports.isError && reports.data && reports.data.items.length > 0 && (
        <ul className="space-y-4">
          {reports.data.items.map((report) => {
            const isOwnReport = report.userId === userId;
            const requiresNote =
              report.status === 'OPEN' || report.status === 'IN_REVIEW';
            return (
              <li
                key={report.id}
                className="space-y-3 rounded border border-catalog-line p-4"
              >
                <div className="flex flex-wrap items-start justify-between gap-3">
                  <div className="space-y-1">
                    <h3 className="font-semibold">
                      {reportReasons[report.reason]}
                    </h3>
                    <p className="text-sm">
                      Estado: {reportStatuses[report.status]}
                    </p>
                    <p className="text-xs text-catalog-ink/70">
                      Material {report.materialId} · Reporte {report.id}
                    </p>
                  </div>
                  <time
                    className="text-xs text-catalog-ink/70"
                    dateTime={report.createdAt}
                  >
                    {new Date(report.createdAt).toLocaleString('es-CL')}
                  </time>
                </div>
                {report.details && (
                  <p className="whitespace-pre-wrap text-sm">
                    {report.details}
                  </p>
                )}
                {report.resolutionNote && (
                  <p className="text-sm">
                    Nota registrada: {report.resolutionNote}
                  </p>
                )}
                {requiresNote && !isOwnReport && (
                  <div className="space-y-2">
                    <label
                      className="block text-sm"
                      htmlFor={`note-${report.id}`}
                    >
                      Nota de resolución (obligatoria para cerrar)
                    </label>
                    <textarea
                      id={`note-${report.id}`}
                      className="min-h-20 w-full rounded border border-catalog-line px-3 py-2"
                      maxLength={2000}
                      value={notes[report.id] ?? ''}
                      disabled={updateMutation.isPending}
                      onChange={(event) =>
                        setNotes((current) => ({
                          ...current,
                          [report.id]: event.target.value,
                        }))
                      }
                    />
                    <div className="flex flex-wrap gap-2">
                      {report.status === 'OPEN' && (
                        <Button
                          type="button"
                          variant="secondary"
                          disabled={updateMutation.isPending}
                          onClick={() => submitUpdate(report, 'IN_REVIEW')}
                        >
                          Marcar en revisión
                        </Button>
                      )}
                      <Button
                        type="button"
                        disabled={
                          updateMutation.isPending || !notes[report.id]?.trim()
                        }
                        onClick={() => submitUpdate(report, 'RESOLVED')}
                      >
                        Resolver reporte
                      </Button>
                      <Button
                        type="button"
                        variant="danger"
                        disabled={
                          updateMutation.isPending || !notes[report.id]?.trim()
                        }
                        onClick={() => submitUpdate(report, 'DISMISSED')}
                      >
                        Descartar reporte
                      </Button>
                    </div>
                  </div>
                )}
                {isOwnReport && (
                  <p role="status" className="text-sm text-catalog-ink/70">
                    No puedes tramitar un reporte presentado por ti.
                  </p>
                )}
              </li>
            );
          })}
        </ul>
      )}

      <nav aria-label="Páginas de reportes" className="flex items-center gap-4">
        <Button
          type="button"
          variant="secondary"
          disabled={page === 1 || reports.isFetching}
          onClick={() => setPage((current) => current - 1)}
        >
          Anterior
        </Button>
        <span>Página {page}</span>
        <Button
          type="button"
          variant="secondary"
          disabled={
            !reports.data ||
            page * reports.data.pageSize >= reports.data.total ||
            reports.isFetching
          }
          onClick={() => setPage((current) => current + 1)}
        >
          Siguiente
        </Button>
      </nav>
    </section>
  );
}
