import { useCallback, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useSession } from '../../application/auth/session';
import {
  canModerate,
  type ModerationAction,
  type ModerationQueueStatus,
  type ModerationVersion,
} from '../../domain/moderation/moderation';
import {
  downloadModerationVersion,
  fetchModerationMaterial,
  fetchModerationOperation,
  fetchModerationQueue,
  previewModerationVersion,
  submitModerationDecision,
} from '../../infrastructure/quality/moderationApi';
import { ModerationPanel } from '../components/moderation/ModerationPanel';
import { Alert } from '../components/Alert';
import { Button } from '../components/Button';
import { ModerationMaterialDetail } from '../components/moderation/ModerationMaterialDetail';
import { ModerationReportsPanel } from '../components/moderation/ModerationReportsPanel';

interface RetainedPanel {
  materialId: string;
  materialTitle: string;
  revision: number;
  accessToken: string;
}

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
  const accessToken = session?.accessToken;
  const role = session?.user.role;

  const previewVersion = useCallback(
    (
      materialId: string,
      version: ModerationVersion,
      signal: AbortSignal
    ): Promise<Blob> => {
      if (!accessToken || !role) {
        return Promise.reject(new Error('HTTP 401'));
      }

      return previewModerationVersion(
        accessToken,
        role,
        materialId,
        version,
        signal
      );
    },
    [accessToken, role]
  );

  const queryClient = useQueryClient();
  const [page, setPage] = useState(1);
  const [queueStatus, setQueueStatus] =
    useState<ModerationQueueStatus>('PENDING_REVIEW');
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [retainedPanels, setRetainedPanels] = useState<
    Record<string, RetainedPanel>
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
    setRetainedPanels((previous) => {
      const entries = Object.entries(previous);
      const nextEntries = entries.filter(
        ([, entry]) =>
          !(
            entry.accessToken === accessToken &&
            entry.materialId === materialId &&
            entry.revision < revision
          )
      );
      return nextEntries.length === entries.length
        ? previous
        : Object.fromEntries(nextEntries);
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

  const activeDetail =
    !queue.isError && selectedMaterial ? detail.data : undefined;
  const activeKey = activeDetail
    ? JSON.stringify([
        session.accessToken,
        activeDetail.id,
        activeDetail.revision,
      ])
    : null;
  const panels = { ...retainedPanels };
  if (activeDetail && activeKey) {
    panels[activeKey] = {
      materialId: activeDetail.id,
      materialTitle: activeDetail.title,
      revision: activeDetail.revision,
      accessToken: session.accessToken,
    };
  }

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

      {appliedDecision &&
        appliedDecision.accessToken === session.accessToken && (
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

      <div className="grid items-start gap-6 lg:grid-cols-[minmax(15rem,0.8fr)_minmax(0,2fr)]">
        {!queue.isError && selectedMaterial && (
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
        )}

        <div
          className={
            !queue.isError && selectedMaterial
              ? 'space-y-5'
              : 'space-y-5 lg:col-span-2'
          }
        >
          {!queue.isError && selectedMaterial && detail.isPending && (
            <p role="status">Cargando detalle del material…</p>
          )}
          {!queue.isError && selectedMaterial && detail.isError && (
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
          {activeDetail && (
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
                key={JSON.stringify([activeKey, session.user.role])}
                material={activeDetail}
                actionsDisabled={detail.isError || detail.isFetching}
                previewDisabled={
                  activeDetail.status !== 'PENDING_REVIEW' ||
                  (appliedDecision?.materialId === activeDetail.id &&
                    appliedDecision.revision === activeDetail.revision &&
                    appliedDecision.accessToken === session.accessToken)
                }
                previewVersion={previewVersion}
                downloadVersion={(version) =>
                  downloadModerationVersion(
                    session.accessToken,
                    session.user.role,
                    activeDetail.id,
                    version
                  )
                }
              />
            </>
          )}
          {/* Una lista estable conserva las instancias desde el inicio del POST. */}
          {Object.entries(panels)
            .filter(([, entry]) => entry.accessToken === session.accessToken)
            .map(([key, entry]) => (
              <ModerationPanel
                key={key}
                materialId={entry.materialId}
                materialTitle={entry.materialTitle}
                materialStatus={
                  key === activeKey ? activeDetail?.status : undefined
                }
                verified={
                  key === activeKey ? activeDetail?.verified : undefined
                }
                expectedRevision={entry.revision}
                accessToken={entry.accessToken}
                role={session.user.role}
                adapter={adapter}
                trackingOnly={key !== activeKey}
                onDecisionStarted={() => {
                  setRetainedPanels((previous) =>
                    previous[key] ? previous : { ...previous, [key]: entry }
                  );
                }}
                actionsDisabled={
                  key !== activeKey ||
                  detail.isError ||
                  detail.isFetching ||
                  (queueStatus === 'PENDING_REVIEW' &&
                    activeDetail?.status !== 'PENDING_REVIEW') ||
                  (queueStatus === 'PUBLISHED' &&
                    activeDetail?.status !== 'PUBLISHED') ||
                  (appliedDecision?.materialId === entry.materialId &&
                    appliedDecision.revision === entry.revision &&
                    appliedDecision.accessToken === entry.accessToken)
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
        </div>
      </div>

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
            queue.isError ||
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
