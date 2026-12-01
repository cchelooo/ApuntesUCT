import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useSession } from '../../application/auth/session';
import {
  canModerate,
  type ModerationAction,
} from '../../domain/moderation/moderation';
import {
  downloadModerationVersion,
  fetchModerationMaterial,
  fetchModerationOperation,
  fetchModerationQueue,
  submitModerationDecision,
} from '../../infrastructure/quality/moderationApi';
import {
  ModerationPanel,
  type ModerationTracking,
} from '../components/moderation/ModerationPanel';
import { Alert } from '../components/Alert';
import { Button } from '../components/Button';
import { ModerationMaterialDetail } from '../components/moderation/ModerationMaterialDetail';

const adapter = {
  submitDecision: submitModerationDecision,
  getOperation: fetchModerationOperation,
};

export function ModerationPage() {
  const { session } = useSession();
  const queryClient = useQueryClient();
  const [page, setPage] = useState(1);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [trackingByRevision, setTrackingByRevision] = useState<
    Record<
      string,
      {
        tracking: ModerationTracking;
        materialId: string;
        revision: number;
        accessToken: string;
      }
    >
  >({});
  const [appliedDecision, setAppliedDecision] = useState<{
    materialId: string;
    revision: number;
    accessToken: string;
    action: ModerationAction;
  } | null>(null);
  const authorized =
    !!session && session.user.active && canModerate(session.user.role);
  const queue = useQuery({
    queryKey: ['moderation', session?.accessToken, page],
    queryFn: ({ signal }) =>
      fetchModerationQueue(
        session!.accessToken,
        session!.user.role,
        page,
        signal
      ),
    enabled: authorized,
    retry: false,
  });
  const selectedMaterial =
    queue.data?.items.find((material) => material.id === selectedId) ??
    queue.data?.items[0];
  const detail = useQuery({
    queryKey: [
      'moderation-detail',
      session?.accessToken,
      selectedMaterial?.id,
      selectedMaterial?.revision,
    ],
    queryFn: ({ signal }) =>
      fetchModerationMaterial(
        session!.accessToken,
        session!.user.role,
        selectedMaterial!.id,
        signal
      ),
    enabled: authorized && !!selectedMaterial,
    retry: false,
  });

  // Una decisión puede eliminar el último elemento de la última página.
  const lastPage = queue.data
    ? Math.max(1, Math.ceil(queue.data.total / queue.data.pageSize))
    : page;
  if (!queue.isFetching && !queue.isError && page > lastPage) {
    setPage(lastPage);
    setSelectedId(null);
  }

  const decisionApplied = (
    materialId: string,
    revision: number,
    accessToken: string,
    action: ModerationAction
  ) => {
    setAppliedDecision({
      materialId: materialId,
      revision: revision,
      accessToken: accessToken,
      action,
    });
    // Todas las páginas cambian de posición al quitar un pendiente.
    void queryClient.invalidateQueries({
      queryKey: ['moderation', accessToken],
    });
    void queryClient.invalidateQueries({
      queryKey: ['moderation-detail', accessToken, materialId],
      refetchType: 'none',
    });
  };

  if (!authorized)
    return (
      <Alert
        variant="error"
        message="Solo usuarios activos con rol MODERATOR o ADMIN pueden moderar materiales."
      />
    );
  return (
    <section className="mx-auto max-w-6xl space-y-6 p-6">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="font-display text-3xl">Moderación de materiales</h1>
          <p className="mt-1 text-sm text-catalog-ink/70">
            Revisa el contenido privado enviado y registra una decisión.
          </p>
        </div>
        <button
          type="button"
          className="rounded border border-catalog-line px-4 py-2"
          disabled={queue.isFetching}
          onClick={() => {
            setAppliedDecision(null);
            void queue.refetch();
          }}
        >
          Actualizar pendientes
        </button>
      </header>

      {appliedDecision &&
        appliedDecision.accessToken === session.accessToken &&
        (queue.isError ||
          !queue.data?.items.some(
            (material) => material.id === appliedDecision.materialId
          )) && (
          <Alert
            variant="success"
            message={
              queue.isError
                ? appliedDecision.action === 'APPROVE'
                  ? 'La decisión de aprobar se aplicó; no se pudo actualizar la lista de pendientes.'
                  : 'La decisión de rechazar se aplicó; no se pudo actualizar la lista de pendientes.'
                : appliedDecision.action === 'APPROVE'
                  ? 'Material aprobado y retirado de los pendientes.'
                  : 'Material rechazado y retirado de los pendientes.'
            }
          />
        )}

      {/* Las operaciones aceptadas sobreviven a los cambios de revisión del detalle. */}
      {Object.entries(trackingByRevision)
        .filter(
          ([, entry]) =>
            entry.accessToken === session.accessToken &&
            (queue.isError ||
              entry.materialId !== detail.data?.id ||
              entry.revision !== detail.data?.revision)
        )
        .map(([key, entry]) => (
          <ModerationPanel
            key={key}
            materialId={entry.materialId}
            expectedRevision={entry.revision}
            accessToken={entry.accessToken}
            role={session.user.role}
            adapter={adapter}
            trackingOnly
            initialTracking={entry.tracking}
            onTrackingChange={(tracking) =>
              setTrackingByRevision((previous) => {
                const next = { ...previous };
                if (tracking) next[key] = { ...entry, tracking };
                else delete next[key];
                return next;
              })
            }
            onDecisionApplied={(action) =>
              decisionApplied(
                entry.materialId,
                entry.revision,
                entry.accessToken,
                action
              )
            }
          />
        ))}

      {queue.isPending && <p role="status">Cargando materiales pendientes…</p>}
      {queue.isError && <Alert variant="error" message={queue.error.message} />}

      {!queue.isError && queue.data?.items.length === 0 && (
        <p className="rounded border border-catalog-line bg-catalog-paper p-5">
          No hay materiales pendientes de revisión.
        </p>
      )}

      {!queue.isError && selectedMaterial && (
        <div className="grid items-start gap-6 lg:grid-cols-[minmax(15rem,0.8fr)_minmax(0,2fr)]">
          <nav aria-label="Materiales pendientes" className="space-y-2">
            <h2 className="font-display text-xl">
              Pendientes ({queue.data?.total ?? 0})
            </h2>
            {queue.data?.items.map((material) => (
              <button
                key={`${material.id}:${material.revision}`}
                type="button"
                aria-current={
                  material.id === selectedMaterial.id ? 'true' : undefined
                }
                onClick={() => setSelectedId(material.id)}
                className="block w-full rounded border border-catalog-line bg-catalog-paper p-3 text-left aria-[current=true]:border-catalog-primary"
              >
                <span className="block font-medium">{material.title}</span>
                <span className="text-xs text-catalog-ink/70">
                  {material.materialType} · {material.status} · revisión{' '}
                  {material.revision}
                </span>
              </button>
            ))}
          </nav>

          <div className="space-y-5">
            {detail.isPending && (
              <p role="status">Cargando detalle del material…</p>
            )}
            {detail.isError && (
              <div className="space-y-3">
                <Alert variant="error" message={detail.error.message} />
                <Button
                  type="button"
                  variant="secondary"
                  disabled={detail.isFetching}
                  onClick={() => void detail.refetch()}
                >
                  {detail.isFetching ? 'Reintentando…' : 'Reintentar detalle'}
                </Button>
              </div>
            )}
            {detail.data && (
              <>
                {!detail.isError && (
                  <Button
                    type="button"
                    variant="secondary"
                    disabled={detail.isFetching}
                    onClick={() => void detail.refetch()}
                  >
                    {detail.isFetching
                      ? 'Actualizando detalle…'
                      : 'Actualizar detalle'}
                  </Button>
                )}
                <ModerationMaterialDetail
                  material={detail.data}
                  actionsDisabled={detail.isError || detail.isFetching}
                  downloadVersion={(version) =>
                    downloadModerationVersion(
                      session.accessToken,
                      session.user.role,
                      detail.data!.id,
                      version
                    )
                  }
                />
                <ModerationPanel
                  key={`${session.accessToken}:${detail.data.id}:${detail.data.revision}`}
                  materialId={detail.data.id}
                  expectedRevision={detail.data.revision}
                  accessToken={session.accessToken}
                  role={session.user.role}
                  adapter={adapter}
                  initialTracking={
                    trackingByRevision[
                      JSON.stringify([
                        session.accessToken,
                        detail.data.id,
                        detail.data.revision,
                      ])
                    ]?.tracking
                  }
                  onTrackingChange={(tracking) => {
                    const key = JSON.stringify([
                      session.accessToken,
                      detail.data!.id,
                      detail.data!.revision,
                    ]);
                    setTrackingByRevision((previous) => {
                      const next = { ...previous };
                      if (tracking)
                        next[key] = {
                          tracking,
                          materialId: detail.data!.id,
                          revision: detail.data!.revision,
                          accessToken: session.accessToken,
                        };
                      else delete next[key];
                      return next;
                    });
                  }}
                  actionsDisabled={
                    detail.isError ||
                    detail.isFetching ||
                    detail.data.status !== 'PENDING_REVIEW' ||
                    (appliedDecision?.materialId === detail.data.id &&
                      appliedDecision.revision === detail.data.revision &&
                      appliedDecision.accessToken === session.accessToken)
                  }
                  onDecisionApplied={(action) => {
                    decisionApplied(
                      detail.data!.id,
                      detail.data!.revision,
                      session.accessToken,
                      action
                    );
                  }}
                />
              </>
            )}
          </div>
        </div>
      )}

      <nav
        aria-label="Páginas de moderación"
        className="flex items-center gap-4"
      >
        <button
          type="button"
          className="rounded border border-catalog-line px-3 py-2"
          disabled={page === 1 || queue.isFetching}
          onClick={() => {
            setPage(page - 1);
            setSelectedId(null);
          }}
        >
          Anterior
        </button>
        <span>Página {page}</span>
        <button
          type="button"
          className="rounded border border-catalog-line px-3 py-2"
          disabled={
            queue.isError ||
            !queue.data ||
            page * queue.data.pageSize >= queue.data.total ||
            queue.isFetching
          }
          onClick={() => {
            setPage(page + 1);
            setSelectedId(null);
          }}
        >
          Siguiente
        </button>
      </nav>
    </section>
  );
}
