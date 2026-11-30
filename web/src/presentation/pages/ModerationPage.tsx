import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { useSession } from '../../application/auth/session';
import { canModerate } from '../../domain/moderation/moderation';
import {
  fetchModerationQueue,
  submitModerationDecision,
} from '../../infrastructure/quality/moderationApi';
import { ModerationPanel } from '../components/moderation/ModerationPanel';
import { Alert } from '../components/Alert';

const adapter = { submitDecision: submitModerationDecision };

export function ModerationPage() {
  const { session } = useSession();
  const [page, setPage] = useState(1);
  const authorized = !!session && canModerate(session.user.role);
  const queue = useQuery({
    queryKey: ['moderation', session?.accessToken, page],
    queryFn: ({ signal }) =>
      fetchModerationQueue(session!.accessToken, page, signal),
    enabled: authorized,
    retry: false,
  });

  if (!authorized)
    return (
      <Alert
        variant="error"
        message="Solo usuarios MODERATOR o ADMIN pueden moderar materiales."
      />
    );
  return (
    <section className="mx-auto max-w-5xl space-y-6 p-6">
      <h1 className="font-display text-3xl">Moderación de materiales</h1>
      <button
        type="button"
        disabled={queue.isFetching}
        onClick={() => void queue.refetch()}
      >
        Actualizar pendientes
      </button>
      {queue.isPending && <p role="status">Cargando materiales pendientes…</p>}
      {queue.isError && <Alert variant="error" message={queue.error.message} />}
      {!queue.isError &&
        queue.data?.items.map((material) => (
          <article
            key={`${session.accessToken}:${material.id}:${material.revision}`}
            className="space-y-3 rounded border p-4"
          >
            <h2 className="text-xl">{material.title}</h2>
            <ModerationPanel
              materialId={material.id}
              expectedRevision={material.revision}
              accessToken={session.accessToken}
              role={session.user.role}
              adapter={adapter}
            />
          </article>
        ))}
      {!queue.isError && queue.data?.items.length === 0 && (
        <p>No hay materiales pendientes.</p>
      )}
      <nav aria-label="Páginas de moderación" className="flex gap-4">
        <button
          type="button"
          disabled={page === 1 || queue.isFetching}
          onClick={() => setPage(page - 1)}
        >
          Anterior
        </button>
        <span>Página {page}</span>
        <button
          type="button"
          disabled={
            !queue.data || page * 20 >= queue.data.total || queue.isFetching
          }
          onClick={() => setPage(page + 1)}
        >
          Siguiente
        </button>
      </nav>
    </section>
  );
}
