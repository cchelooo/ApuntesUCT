import { useEffect, useRef, useState } from 'react';
import {
  Link,
  useNavigate,
  useParams,
  useSearchParams,
} from 'react-router-dom';
import { useQueryClient } from '@tanstack/react-query';
import {
  moderationQueryKeys,
  refreshModerationQueue,
  useDownloadModerationVersion,
  useModerationDecision,
  useModerationMaterial,
  useModerationOperation,
  usePendingModerationMaterials,
} from '../../application/quality/useModerationQueries';
import { useSession } from '../../application/auth/session';
import type { ModerationAction } from '../../domain/quality/moderation';
import { ModerationRequestError } from '../../infrastructure/quality/moderationApi';
import { Alert } from '../components/Alert';
import { Button } from '../components/Button';
import { ModerationPanel } from '../components/moderation/ModerationPanel';
import { Spinner } from '../components/Spinner';

function getErrorMessage(error: unknown): string {
  if (error instanceof ModerationRequestError) return error.message;
  return 'No se pudo completar la moderación. Inténtalo nuevamente.';
}

function errorAlert(error: unknown) {
  return <Alert variant="error" message={getErrorMessage(error)} />;
}

function safeExternalHref(value: string | null): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    return url.protocol === 'http:' || url.protocol === 'https:'
      ? url.href
      : null;
  } catch {
    return null;
  }
}

export function ModerationPage() {
  const { session } = useSession();
  const queryClient = useQueryClient();
  const { materialId } = useParams<{ materialId: string }>();
  const [searchParams] = useSearchParams();
  const parsedPage = Number(searchParams.get('page') ?? '1');
  const page =
    Number.isSafeInteger(parsedPage) && parsedPage > 0 ? parsedPage : 1;
  const accessToken = session?.accessToken ?? '';

  if (!session) return null;

  return materialId ? (
    <ModerationDetail
      accessToken={accessToken}
      actorId={session.user.id}
      materialId={materialId}
      page={page}
      queryClient={queryClient}
    />
  ) : (
    <ModerationQueue accessToken={accessToken} page={page} />
  );
}

function ModerationQueue({
  accessToken,
  page,
}: {
  accessToken: string;
  page: number;
}) {
  const navigate = useNavigate();
  const { data, isPending, isError, error, isFetching, isPlaceholderData } =
    usePendingModerationMaterials(accessToken, page);
  const totalPages = data
    ? Math.max(1, Math.ceil(data.total / data.pageSize))
    : 1;

  useEffect(() => {
    if (data && !isFetching && !isPlaceholderData && page > totalPages) {
      navigate(`/moderation?page=${totalPages}`, { replace: true });
    }
  }, [data, isFetching, isPlaceholderData, navigate, page, totalPages]);

  const isPageOutOfRange = Boolean(
    data && !isFetching && !isPlaceholderData && page > totalPages
  );

  return (
    <section className="mx-auto max-w-5xl space-y-6 px-4 py-8 sm:px-6">
      <header className="space-y-2">
        <p className="text-xs font-semibold uppercase tracking-widest text-uct-blueDark">
          Quality Service
        </p>
        <h1 className="text-3xl font-semibold text-uct-navy">
          Cola de moderación
        </h1>
        <p className="text-catalog-ink/70">
          Revisa los materiales pendientes antes de aprobarlos o rechazarlos.
        </p>
      </header>

      {isPending && (
        <div className="flex items-center gap-3" aria-busy="true">
          <Spinner />
          <span>Cargando materiales pendientes…</span>
        </div>
      )}
      {isError && errorAlert(error)}
      {isPageOutOfRange && (
        <p role="status" className="text-sm text-catalog-ink/70">
          La cola cambió. Volviendo a una página disponible…
        </p>
      )}
      {!isPending &&
        !isError &&
        !isPageOutOfRange &&
        data?.items.length === 0 && (
          <div className="rounded-xl border border-uct-border bg-catalog-paper p-6">
            <h2 className="font-semibold text-uct-navy">
              No hay materiales pendientes
            </h2>
            <p className="mt-1 text-sm text-catalog-ink/70">
              La cola está vacía por ahora.
            </p>
          </div>
        )}
      {data && data.items.length > 0 && (
        <>
          {isFetching && (
            <p role="status" className="text-sm text-catalog-ink/70">
              Actualizando cola…
            </p>
          )}
          <ul className="divide-y divide-uct-border overflow-hidden rounded-xl border border-uct-border bg-catalog-paper">
            {data.items.map((material) => (
              <li key={material.id} className="p-5">
                <Link
                  to={`/moderation/${encodeURIComponent(material.id)}?page=${page}`}
                  className="block rounded-md focus:outline-hidden focus:ring-2 focus:ring-uct-blue"
                >
                  <span className="text-lg font-semibold text-uct-blueDark hover:underline">
                    {material.title}
                  </span>
                  <span className="mt-1 block text-sm text-catalog-ink/70">
                    {material.materialType} · Recibido{' '}
                    {new Date(material.createdAt).toLocaleDateString()}
                  </span>
                  <span className="mt-2 block text-sm text-catalog-ink/80">
                    {material.description || 'Sin descripción'}
                  </span>
                </Link>
              </li>
            ))}
          </ul>
          <nav
            aria-label="Paginación de materiales pendientes"
            className="flex items-center justify-between gap-4"
          >
            <Button
              variant="secondary"
              disabled={page <= 1 || isFetching}
              onClick={() => navigate(`/moderation?page=${page - 1}`)}
            >
              Anterior
            </Button>
            <span aria-live="polite" className="text-sm">
              Página {page} de {totalPages} · {data.total} materiales
            </span>
            <Button
              variant="secondary"
              disabled={page >= totalPages || isFetching}
              onClick={() => navigate(`/moderation?page=${page + 1}`)}
            >
              Siguiente
            </Button>
          </nav>
        </>
      )}
    </section>
  );
}

function ModerationDetail({
  accessToken,
  actorId,
  materialId,
  page,
  queryClient,
}: {
  accessToken: string;
  actorId: string;
  materialId: string;
  page: number;
  queryClient: ReturnType<typeof useQueryClient>;
}) {
  const {
    data: material,
    isPending,
    isError,
    error,
  } = useModerationMaterial(accessToken, materialId);
  const decision = useModerationDecision(accessToken);
  const download = useDownloadModerationVersion(accessToken);
  const [rejectReason, setRejectReason] = useState('');
  const [operationId, setOperationId] = useState('');
  const [polling, setPolling] = useState(true);
  const pendingDecision = useRef<{
    materialId: string;
    action: ModerationAction;
    expectedRevision: number;
    reason?: string;
    idempotencyKey: string;
  } | null>(null);
  const operation = useModerationOperation(accessToken, operationId, polling);
  const handledTerminalOperation = useRef('');
  const isSelfReview = material?.uploaderId === actorId;
  const isPendingReview = material?.status === 'PENDING_REVIEW';

  useEffect(() => {
    if (
      (operation.data?.state !== 'APPLIED' &&
        operation.data?.state !== 'FAILED') ||
      handledTerminalOperation.current === operation.data.id
    ) {
      return;
    }
    handledTerminalOperation.current = operation.data.id;
    void refreshModerationQueue(queryClient);
  }, [operation.data, queryClient]);

  const submitDecision = (action: ModerationAction) => {
    if (
      !material ||
      decision.isPending ||
      operation.data?.state === 'PENDING_APPLICATION'
    ) {
      return;
    }
    const reason = rejectReason.trim();
    if (action === 'REJECT' && !reason) return;
    const request = {
      materialId: material.id,
      action,
      expectedRevision: material.revision,
      ...(action === 'REJECT' ? { reason } : {}),
    };
    const previous = pendingDecision.current;
    const idempotencyKey =
      previous &&
      previous.materialId === request.materialId &&
      previous.action === request.action &&
      previous.expectedRevision === request.expectedRevision &&
      previous.reason === request.reason
        ? previous.idempotencyKey
        : crypto.randomUUID();
    const submission = { ...request, idempotencyKey };
    pendingDecision.current = submission;

    decision.mutate(submission, {
      onSuccess: (acceptedOperation) => {
        pendingDecision.current = null;
        setOperationId(acceptedOperation.id);
        setPolling(acceptedOperation.state === 'PENDING_APPLICATION');
      },
    });
  };

  const versions = [...(material?.versions ?? [])].sort((a, b) => {
    if (a.id === material?.currentVersionId) return -1;
    if (b.id === material?.currentVersionId) return 1;
    return b.versionNumber - a.versionNumber;
  });
  const externalHref = safeExternalHref(material?.externalLink ?? null);

  return (
    <section className="mx-auto max-w-4xl space-y-6 px-4 py-8 sm:px-6">
      <Link
        to={`/moderation?page=${page}`}
        className="inline-flex min-h-11 items-center rounded-md text-sm font-medium text-uct-blueDark hover:underline focus:outline-hidden focus:ring-2 focus:ring-uct-blue"
      >
        ← Volver a la cola
      </Link>
      {isPending && (
        <div className="flex items-center gap-3" aria-busy="true">
          <Spinner />
          <span>Cargando detalle privado…</span>
        </div>
      )}
      {isError && errorAlert(error)}
      {material && (
        <>
          <header className="space-y-3">
            <p className="text-xs font-semibold uppercase tracking-widest text-uct-blueDark">
              Revisión de material · {material.materialType}
            </p>
            <h1 className="break-words text-3xl font-semibold text-uct-navy">
              {material.title}
            </h1>
            <p className="whitespace-pre-wrap text-catalog-ink/80">
              {material.description || 'Sin descripción'}
            </p>
            {material.externalLink && (
              <p className="break-all text-sm">
                Material externo:{' '}
                {externalHref ? (
                  <a
                    href={externalHref}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="font-medium text-uct-blueDark underline"
                  >
                    {material.externalLink}
                  </a>
                ) : (
                  <span>{material.externalLink}</span>
                )}
              </p>
            )}
            <dl className="grid gap-3 rounded-xl border border-uct-border bg-catalog-paper p-5 text-sm sm:grid-cols-2">
              <div>
                <dt className="font-semibold">Estado</dt>
                <dd>{material.status}</dd>
              </div>
              <div>
                <dt className="font-semibold">Revisión</dt>
                <dd>{material.revision}</dd>
              </div>
              <div>
                <dt className="font-semibold">ID del material</dt>
                <dd className="break-all font-mono text-xs">{material.id}</dd>
              </div>
              <div>
                <dt className="font-semibold">ID del autor</dt>
                <dd className="break-all font-mono text-xs">
                  {material.uploaderId}
                </dd>
              </div>
            </dl>
          </header>

          <section aria-labelledby="moderation-versions" className="space-y-3">
            <h2
              id="moderation-versions"
              className="text-xl font-semibold text-uct-navy"
            >
              Archivos para revisión
            </h2>
            {versions.length === 0 ? (
              <p className="rounded-lg border border-uct-border bg-catalog-paper p-4 text-sm">
                {material.materialType === 'LINK'
                  ? 'Este material se revisa mediante el enlace externo.'
                  : 'Este material no tiene un archivo asociado para descargar.'}
              </p>
            ) : (
              <ul className="space-y-2">
                {versions.map((version) => (
                  <li
                    key={version.id}
                    className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-uct-border bg-catalog-paper p-4"
                  >
                    <span className="min-w-0 break-words text-sm">
                      {version.originalFilename} · versión{' '}
                      {version.versionNumber}
                      {version.id === material.currentVersionId
                        ? ' (actual)'
                        : ''}
                    </span>
                    <Button
                      size="sm"
                      variant="secondary"
                      disabled={download.isPending}
                      onClick={() =>
                        download.mutate(
                          {
                            materialId: material.id,
                            versionId: version.id,
                          },
                          {
                            onSuccess: (file) => {
                              const url = URL.createObjectURL(file.blob);
                              const anchor = document.createElement('a');
                              anchor.href = url;
                              anchor.download = file.filename;
                              document.body.append(anchor);
                              anchor.click();
                              anchor.remove();
                              window.setTimeout(
                                () => URL.revokeObjectURL(url),
                                0
                              );
                            },
                          }
                        )
                      }
                    >
                      Descargar archivo
                    </Button>
                  </li>
                ))}
              </ul>
            )}
            {download.isError && errorAlert(download.error)}
          </section>

          <section
            aria-labelledby="moderation-decision"
            className="space-y-4 rounded-xl border border-uct-border bg-catalog-paper p-5"
          >
            <h2
              id="moderation-decision"
              className="text-xl font-semibold text-uct-navy"
            >
              Decisión de moderación
            </h2>
            {isSelfReview && (
              <Alert
                variant="warning"
                message="No puedes decidir sobre un material que tú mismo subiste."
              />
            )}
            {!isPendingReview && material && (
              <Alert
                variant="info"
                message="Este material ya no está pendiente de revisión; actualiza la cola para ver su estado."
              />
            )}
            {decision.isError && (
              <>
                {errorAlert(decision.error)}
                {decision.error instanceof ModerationRequestError &&
                  decision.error.status === 409 && (
                    <Button
                      variant="secondary"
                      onClick={() =>
                        void queryClient.invalidateQueries({
                          queryKey: moderationQueryKeys.detail(materialId),
                        })
                      }
                    >
                      Actualizar detalle
                    </Button>
                  )}
              </>
            )}
            {operation.isError && errorAlert(operation.error)}
            {operation.data?.state === 'PENDING_APPLICATION' && (
              <div className="space-y-3">
                <Alert
                  variant="info"
                  message="La decisión fue recibida y sigue en proceso. Aún no se confirma su aplicación."
                />
                <div className="flex flex-wrap items-center gap-3">
                  {polling ? (
                    <Button
                      variant="secondary"
                      onClick={() => setPolling(false)}
                    >
                      Dejar de consultar
                    </Button>
                  ) : (
                    <Button
                      variant="secondary"
                      onClick={() => setPolling(true)}
                    >
                      Reanudar seguimiento
                    </Button>
                  )}
                  <Button
                    variant="ghost"
                    onClick={() => void operation.refetch()}
                  >
                    Comprobar estado ahora
                  </Button>
                </div>
              </div>
            )}
            {operation.data?.state === 'APPLIED' && (
              <Alert
                variant="success"
                message={
                  operation.data.action === 'APPROVE'
                    ? 'Aprobación aplicada correctamente.'
                    : 'Rechazo aplicado correctamente.'
                }
              />
            )}
            {operation.data?.state === 'FAILED' && (
              <Alert
                variant="error"
                message={
                  operation.data.failure?.message ??
                  'Quality Service no pudo aplicar la decisión.'
                }
              />
            )}
            {!isSelfReview &&
              isPendingReview &&
              operation.data?.state !== 'PENDING_APPLICATION' &&
              operation.data?.state !== 'APPLIED' && (
                <ModerationPanel
                  isSubmitting={decision.isPending}
                  submittingAction={decision.variables?.action}
                  rejectReason={rejectReason}
                  onRejectReasonChange={setRejectReason}
                  onSubmit={submitDecision}
                />
              )}
          </section>
        </>
      )}
    </section>
  );
}
