import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { useSession } from '../../application/auth/session';
import {
  canModerate,
  type ModerationAction,
  type ModerationQueueStatus,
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
import { ModerationReportsPanel } from '../components/moderation/ModerationReportsPanel';

const adapter = {
  submitDecision: submitModerationDecision,
  getOperation: fetchModerationOperation,
};

function decisionConfirmation(action: ModerationAction): string {
  switch (action) {
    case 'APPROVE':
      return 'Material aprobado y retirado de los pendientes.';
    case 'REJECT':
      return 'Material rechazado y retirado de los pendientes.';
    case 'VERIFY':
      return 'Material verificado.';
    case 'REVOKE_VERIFICATION':
      return 'Verificación retirada.';
    case 'RETIRE':
      return 'Material retirado administrativamente.';
    case 'REOPEN':
      return 'Material devuelto a revisión.';
  }
}

export function ModerationPage() {
  const { session } = useSession();
  const [page, setPage] = useState(1);
  const [queueStatus, setQueueStatus] =
    useState<ModerationQueueStatus>('PENDING_REVIEW');
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [trackingByMaterial, setTrackingByMaterial] = useState<
    Record<string, ModerationTracking>
  >({});
  const [appliedDecision, setAppliedDecision] = useState<{
    materialId: string;
    action: ModerationAction;
  } | null>(null);
  const authorized =
    !!session && session.user.active && canModerate(session.user.role);
  const queue = useQuery({
    queryKey: ['moderation', session?.accessToken, queueStatus, page],
    queryFn: ({ signal }) =>
      fetchModerationQueue(
        session!.accessToken,
        session!.user.role,
        page,
        signal,
        queueStatus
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
            Revisa materiales privados y administra su publicación y
            verificación.
          </p>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <label className="grid gap-1 text-sm">
            Estado de materiales
            <select
              aria-label="Estado de materiales para moderar"
              className="min-h-11 rounded border border-catalog-line bg-white px-3"
              value={queueStatus}
              onChange={(event) => {
                const nextStatus = event.target.value;
                if (
                  nextStatus !== 'PENDING_REVIEW' &&
                  nextStatus !== 'PUBLISHED'
                ) {
                  return;
                }
                setQueueStatus(nextStatus);
                setPage(1);
                setSelectedId(null);
                setAppliedDecision(null);
              }}
            >
              <option value="PENDING_REVIEW">Pendientes de revisión</option>
              <option value="PUBLISHED">Publicados</option>
            </select>
          </label>
          <button
            type="button"
            className="rounded border border-catalog-line px-4 py-2"
            disabled={queue.isFetching}
            onClick={() => {
              setAppliedDecision(null);
              void queue.refetch();
            }}
          >
            {queueStatus === 'PENDING_REVIEW'
              ? 'Actualizar pendientes'
              : 'Actualizar publicados'}
          </button>
        </div>
      </header>

      {appliedDecision && (
        <Alert
          variant={queue.isError ? 'warning' : 'success'}
          message={`${decisionConfirmation(appliedDecision.action)}${
            queue.isError
              ? ' No se pudo actualizar la lista; vuelve a intentarlo.'
              : ''
          }`}
        />
      )}

      {queue.isPending && (
        <p role="status">
          {queueStatus === 'PENDING_REVIEW'
            ? 'Cargando materiales pendientes…'
            : 'Cargando materiales publicados…'}
        </p>
      )}
      {queue.isError && <Alert variant="error" message={queue.error.message} />}

      {!queue.isError && queue.data?.items.length === 0 && (
        <p className="rounded border border-catalog-line bg-catalog-paper p-5">
          {queueStatus === 'PENDING_REVIEW'
            ? 'No hay materiales pendientes de revisión.'
            : 'No hay materiales publicados para administrar.'}
        </p>
      )}

      {!queue.isError && selectedMaterial && (
        <div className="grid items-start gap-6 lg:grid-cols-[minmax(15rem,0.8fr)_minmax(0,2fr)]">
          <nav
            aria-label={
              queueStatus === 'PENDING_REVIEW'
                ? 'Materiales pendientes'
                : 'Materiales publicados'
            }
            className="space-y-2"
          >
            <h2 className="font-display text-xl">
              {queueStatus === 'PENDING_REVIEW' ? 'Pendientes' : 'Publicados'} (
              {queue.data?.total ?? 0})
            </h2>
            {queue.data?.items.map((material) => (
              <button
                key={`${material.id}:${material.revision}`}
                type="button"
                aria-current={
                  material.id === selectedMaterial.id ? 'true' : undefined
                }
                onClick={() => {
                  setSelectedId(material.id);
                  setAppliedDecision(null);
                }}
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
                  materialStatus={detail.data.status}
                  verified={detail.data.verified}
                  accessToken={session.accessToken}
                  role={session.user.role}
                  adapter={adapter}
                  initialTracking={
                    trackingByMaterial[
                      JSON.stringify([session.accessToken, detail.data.id])
                    ]
                  }
                  onTrackingChange={(tracking) => {
                    const key = JSON.stringify([
                      session.accessToken,
                      detail.data!.id,
                    ]);
                    setTrackingByMaterial((previous) => {
                      const next = { ...previous };
                      if (tracking) next[key] = tracking;
                      else delete next[key];
                      return next;
                    });
                  }}
                  actionsDisabled={detail.isError || detail.isFetching}
                  onDecisionApplied={(action) => {
                    setAppliedDecision({
                      materialId: detail.data!.id,
                      action,
                    });
                    void queue.refetch();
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
            setAppliedDecision(null);
          }}
        >
          Anterior
        </button>
        <span>Página {page}</span>
        <button
          type="button"
          className="rounded border border-catalog-line px-3 py-2"
          disabled={
            !queue.data ||
            page * queue.data.pageSize >= queue.data.total ||
            queue.isFetching
          }
          onClick={() => {
            setPage(page + 1);
            setSelectedId(null);
            setAppliedDecision(null);
          }}
        >
          Siguiente
        </button>
      </nav>

      <ModerationReportsPanel
        accessToken={session.accessToken}
        role={session.user.role}
        userId={session.user.id}
      />
    </section>
  );
}
