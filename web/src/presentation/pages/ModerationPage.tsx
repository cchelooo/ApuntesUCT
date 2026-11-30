import { useEffect, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useSession } from '../../application/auth/session';
import {
  getModerationErrorMessage,
  moderationApi,
  ModerationRequestError,
  type ModerationMaterial,
  type ModerationOperation,
} from '../../infrastructure/quality/moderationApi';
import { Alert } from '../components/Alert';
import { Button } from '../components/Button';
import { Spinner } from '../components/Spinner';

const PAGE_SIZE = 10;

export function ModerationPage() {
  const { session } = useSession();
  const queryClient = useQueryClient();
  const [page, setPage] = useState(1);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [operation, setOperation] = useState<ModerationOperation | null>(null);
  const [reason, setReason] = useState('');
  const [notice, setNotice] = useState<{ type: 'success' | 'error'; message: string } | null>(
    null
  );
  const accessToken = session?.accessToken ?? '';

  const queue = useQuery({
    queryKey: ['moderation', 'pending', page],
    queryFn: ({ signal }) =>
      moderationApi.listPending(accessToken, page, PAGE_SIZE, signal),
    enabled: Boolean(accessToken),
  });
  const detail = useQuery({
    queryKey: ['moderation', 'material', selectedId],
    queryFn: ({ signal }) =>
      moderationApi.getMaterial(accessToken, selectedId!, signal),
    enabled: Boolean(accessToken && selectedId),
  });
  const operationQuery = useQuery({
    queryKey: ['moderation', 'operation', operation?.id],
    queryFn: ({ signal }) =>
      moderationApi.getOperation(accessToken, operation!.id, signal),
    enabled: Boolean(accessToken && operation?.id),
    refetchInterval: (query) =>
      query.state.data?.state === 'PENDING_APPLICATION' ? 1000 : false,
  });

  const decision = useMutation({
    mutationFn: async ({
      material,
      action,
      decisionReason,
    }: {
      material: ModerationMaterial;
      action: 'APPROVE' | 'REJECT';
      decisionReason?: string;
    }) =>
      moderationApi.submitDecision(
        accessToken,
        material.id,
        {
          action,
          expectedRevision: material.revision,
          ...(decisionReason ? { reason: decisionReason } : {}),
        },
        crypto.randomUUID()
      ),
    onSuccess: (submitted) => {
      setOperation(submitted);
      setNotice(null);
    },
    onError: (error, variables) => {
      setNotice({ type: 'error', message: getModerationErrorMessage(error) });
      if (error instanceof ModerationRequestError && error.status === 409) {
        void queryClient.invalidateQueries({
          queryKey: ['moderation', 'material', variables.material.id],
        });
        void queryClient.invalidateQueries({
          queryKey: ['moderation', 'pending'],
        });
      }
    },
  });

  useEffect(() => {
    const current = operationQuery.data;
    if (!current || current.state === 'PENDING_APPLICATION') return;
    void queryClient.invalidateQueries({ queryKey: ['moderation', 'pending'] });
    void queryClient.invalidateQueries({
      queryKey: ['moderation', 'material', current.materialId],
    });
  }, [operationQuery.data, queryClient]);

  async function download(material: ModerationMaterial, versionId: string) {
    const version = material.versions.find((item) => item.id === versionId);
    if (!version) return;
    setNotice(null);
    try {
      const blob = await moderationApi.downloadVersion(
        accessToken,
        material.id,
        version.id
      );
      const url = URL.createObjectURL(blob);
      const link = document.createElement('a');
      link.href = url;
      link.download = version.originalFilename;
      document.body.append(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 0);
    } catch (error) {
      setNotice({ type: 'error', message: getModerationErrorMessage(error) });
    }
  }

  const pending = operation?.state === 'PENDING_APPLICATION' ||
    operationQuery.data?.state === 'PENDING_APPLICATION';
  const completedOperation =
    operationQuery.data && operationQuery.data.state !== 'PENDING_APPLICATION'
      ? operationQuery.data
      : operation?.state !== 'PENDING_APPLICATION'
        ? operation
        : null;
  const totalPages = Math.max(1, Math.ceil((queue.data?.total ?? 0) / PAGE_SIZE));
  const activeMaterial = detail.data;
  const operationNotice = completedOperation
    ? completedOperation.state === 'APPLIED'
      ? {
          type: 'success' as const,
          message: messageForApplied(completedOperation.action),
        }
      : {
          type: 'error' as const,
          message: messageForFailure(completedOperation),
        }
    : null;
  return (
    <section className="mx-auto max-w-6xl space-y-6 px-4 py-8 font-body sm:px-6 sm:py-12">
      <header>
        <p className="text-xs font-semibold uppercase tracking-widest text-uct-blueDark">
          Revisión de aportes
        </p>
        <h1 className="mt-2 text-3xl font-semibold text-uct-navy">Moderación</h1>
        <p className="mt-2 max-w-2xl text-sm text-catalog-ink/70">
          Revisa los materiales pendientes y registra una decisión. Los cambios se
          confirman cuando Quality Service termina de aplicarlos.
        </p>
      </header>

      {(notice ?? operationNotice) && (
        <Alert
          variant={(notice ?? operationNotice)!.type}
          message={(notice ?? operationNotice)!.message}
        />
      )}
      {pending && (
        <Alert
          variant="info"
          message="Decisión recibida; esperando que Quality Service la aplique. No vuelvas a enviarla."
        />
      )}
      {pending && operationQuery.isError && (
        <div className="space-y-2">
          <Alert
            variant="error"
            message="No se pudo consultar el estado de la decisión. La solicitud sigue bloqueada para evitar duplicados."
          />
          <Button
            variant="secondary"
            size="sm"
            onClick={() => void operationQuery.refetch()}
            disabled={operationQuery.isFetching}
          >
            Reintentar consulta de estado
          </Button>
        </div>
      )}

      <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_minmax(20rem,0.9fr)]">
        <section aria-labelledby="pending-heading" className="space-y-4">
          <div className="flex items-center justify-between gap-3">
            <h2 id="pending-heading" className="text-xl font-semibold text-uct-navy">
              Pendientes
            </h2>
            <Button
              variant="secondary"
              size="sm"
              onClick={() => void queue.refetch()}
              disabled={queue.isFetching || Boolean(pending)}
            >
              Actualizar
            </Button>
          </div>

          {queue.isPending && (
            <div className="flex items-center gap-3 rounded-xl border border-catalog-line bg-catalog-paper p-6">
              <Spinner />
              <span role="status">Cargando materiales pendientes…</span>
            </div>
          )}
          {queue.isError && (
            <Alert variant="error" message={getModerationErrorMessage(queue.error)} />
          )}
          {queue.data && queue.data.items.length === 0 && (
            <div className="rounded-xl border border-catalog-line bg-catalog-paper p-6 text-sm text-catalog-ink/70">
              No hay materiales pendientes de revisión.
            </div>
          )}
          {queue.data && queue.data.items.length > 0 && (
            <>
              <ul className="divide-y divide-catalog-line overflow-hidden rounded-xl border border-catalog-line bg-catalog-paper">
                {queue.data.items.map((material) => (
                  <li key={material.id}>
                    <button
                      type="button"
                      disabled={Boolean(pending)}
                      onClick={() => {
                        setSelectedId(material.id);
                        setNotice(null);
                        setReason('');
                        setOperation(null);
                      }}
                      aria-current={selectedId === material.id ? 'true' : undefined}
                      className="w-full px-4 py-4 text-left hover:bg-catalog-paperMuted focus:outline-hidden focus:ring-2 focus:ring-inset focus:ring-uct-blue"
                    >
                      <span className="block font-semibold text-catalog-ink">
                        {material.title}
                      </span>
                      <span className="mt-1 block text-xs text-catalog-ink/60">
                        {material.materialType} · Revisión {material.revision}
                      </span>
                    </button>
                  </li>
                ))}
              </ul>
              <div className="flex items-center justify-between text-sm">
                <span>
                  Página {page} de {totalPages} · {queue.data.total} pendientes
                </span>
                <div className="flex gap-2">
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={page <= 1 || queue.isFetching}
                    onClick={() => setPage((value) => Math.max(1, value - 1))}
                  >
                    Anterior
                  </Button>
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={page >= totalPages || queue.isFetching}
                    onClick={() => setPage((value) => value + 1)}
                  >
                    Siguiente
                  </Button>
                </div>
              </div>
            </>
          )}
        </section>

        <section
          aria-labelledby="detail-heading"
          className="min-h-48 rounded-xl border border-catalog-line bg-catalog-paper p-5"
        >
          <h2 id="detail-heading" className="text-xl font-semibold text-uct-navy">
            Detalle del material
          </h2>
          {!selectedId && (
            <p className="mt-4 text-sm text-catalog-ink/65">
              Selecciona un material de la cola para revisar sus datos.
            </p>
          )}
          {detail.isPending && selectedId && (
            <div className="mt-5 flex items-center gap-3">
              <Spinner />
              <span role="status">Cargando detalle…</span>
            </div>
          )}
          {detail.isError && (
            <div className="mt-4">
              <Alert variant="error" message={getModerationErrorMessage(detail.error)} />
            </div>
          )}
          {activeMaterial && (
            <div className="mt-4 space-y-4">
              <div>
                <h3 className="text-lg font-semibold">{activeMaterial.title}</h3>
                <p className="mt-1 text-sm text-catalog-ink/65">
                  {activeMaterial.materialType} · Estado: {activeMaterial.status} ·
                  Revisión {activeMaterial.revision}
                </p>
              </div>
              <p className="whitespace-pre-wrap text-sm">
                {activeMaterial.description || 'Sin descripción.'}
              </p>
              {activeMaterial.externalLink && (
                <p className="break-all text-sm">
                  Enlace proporcionado: {activeMaterial.externalLink}
                </p>
              )}
              {activeMaterial.versions.map((version) => (
                <div
                  key={version.id}
                  className="flex flex-wrap items-center justify-between gap-3 rounded-lg bg-catalog-paperMuted p-3 text-sm"
                >
                  <span>
                    Versión {version.versionNumber}: {version.originalFilename}
                  </span>
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={Boolean(pending)}
                    onClick={() => void download(activeMaterial, version.id)}
                  >
                    Descargar archivo protegido
                  </Button>
                </div>
              ))}
              {!activeMaterial.versions.length && (
                <p className="text-sm text-catalog-ink/65">Este material no tiene archivo adjunto.</p>
              )}

              {activeMaterial.status === 'PENDING_REVIEW' &&
                completedOperation?.materialId !== activeMaterial.id && (
                <div className="space-y-3 border-t border-catalog-line pt-4">
                  <label className="block text-sm font-medium" htmlFor="moderation-reason">
                    Motivo (obligatorio para rechazar)
                  </label>
                  <textarea
                    id="moderation-reason"
                    value={reason}
                    onChange={(event) => setReason(event.target.value)}
                    maxLength={2000}
                    rows={3}
                    disabled={Boolean(pending) || decision.isPending}
                    className="w-full rounded-md border border-catalog-line bg-white p-3 text-sm focus:outline-hidden focus:ring-2 focus:ring-uct-blue"
                  />
                  <div className="flex flex-wrap gap-3">
                    <Button
                      disabled={decision.isPending || Boolean(pending)}
                      onClick={() =>
                        decision.mutate({ material: activeMaterial, action: 'APPROVE' })
                      }
                    >
                      {decision.isPending ? 'Enviando…' : 'Aprobar'}
                    </Button>
                    <Button
                      variant="danger"
                      disabled={
                        decision.isPending || Boolean(pending) || !reason.trim()
                      }
                      onClick={() =>
                        decision.mutate({
                          material: activeMaterial,
                          action: 'REJECT',
                          decisionReason: reason.trim(),
                        })
                      }
                    >
                      Rechazar
                    </Button>
                  </div>
                </div>
              )}
            </div>
          )}
        </section>
      </div>
    </section>
  );
}

function messageForApplied(action: ModerationOperation['action']): string {
  return action === 'APPROVE'
    ? 'Material aprobado correctamente.'
    : 'Material rechazado correctamente.';
}

function messageForFailure(operation: ModerationOperation): string {
  const code = operation.failure?.code;
  if (code === 'STALE_REVISION' || code === 'INVALID_TRANSITION')
    return 'El material cambió antes de aplicar la decisión. Actualiza la cola e inténtalo nuevamente.';
  if (code === 'NOT_FOUND') return 'El material ya no está disponible.';
  return 'Quality Service no aplicó la decisión. Revisa el material antes de volver a intentarlo.';
}
