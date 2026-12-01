import { Link } from 'react-router-dom';
import type { MaterialUnavailableStatus } from '../../../domain/material/material';

interface MaterialUnavailableProps {
  status: MaterialUnavailableStatus;
}

const COPY = {
  unavailable: {
    title: 'Este material no está disponible por ahora',
    body: 'No pudimos cargarlo. Vuelve al catálogo o inténtalo de nuevo en unos minutos.',
  },
  'not-found': {
    title: 'No encontramos este material',
    body: 'Puede que el enlace esté incompleto o que el material ya no exista.',
  },
  forbidden: {
    title: 'No tienes autorización para consultar este material',
    body: 'Comprueba que tienes acceso a este recurso o vuelve al catálogo.',
  },
  'pending-review': {
    title: 'Este material está pendiente de revisión',
    body: 'Aún no está publicado y no se puede consultar desde el catálogo.',
  },
  rejected: {
    title: 'Este material no está publicado',
    body: 'No está disponible para consulta desde el catálogo.',
  },
  retired: {
    title: 'Este material fue retirado',
    body: 'Ya no está disponible para consulta desde el catálogo.',
  },
  'publication-unknown': {
    title: 'No pudimos confirmar la publicación de este material',
    body: 'Por seguridad, no mostraremos su contenido. Vuelve al catálogo para continuar.',
  },
} as const;

export function MaterialUnavailable({ status }: MaterialUnavailableProps) {
  const { title, body } = COPY[status];

  return (
    <div
      role="status"
      className="rounded-xs border border-dashed border-catalog-line bg-catalog-paperMuted px-6 py-12 text-center"
    >
      <p className="font-display text-lg text-catalog-ink">{title}</p>
      <p className="mx-auto mt-1 max-w-md text-sm text-catalog-ink/60">
        {body}
      </p>
      <Link
        to="/catalog"
        className="mt-5 inline-block rounded-xs p-2 text-sm font-medium text-catalog-primary underline underline-offset-2 focus:outline-hidden focus:ring-2 focus:ring-catalog-primary"
      >
        Volver al catálogo
      </Link>
    </div>
  );
}
