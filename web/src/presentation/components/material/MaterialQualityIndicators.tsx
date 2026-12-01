import type { ReactNode } from 'react';

interface MaterialQualityIndicatorsProps {
  publicationStatus?: string | null;
  verified?: boolean;
  ratingCount?: number;
  ratingAverage?: number | null;
  authorReputation?: number;
  children?: ReactNode;
  className?: string;
}

function publicationLabel(status: string): string {
  switch (status) {
    case 'PENDING_REVIEW':
      return 'Pendiente de revisión';
    case 'PUBLISHED':
      return 'Publicado';
    case 'REJECTED':
      return 'No publicado';
    case 'RETIRED':
    case 'WITHDRAWN':
      return 'Retirado';
    default:
      return 'Estado de publicación no confirmado';
  }
}

function formatQualityNumber(value: number): string {
  return new Intl.NumberFormat('es-CL', {
    maximumFractionDigits: 2,
  }).format(value);
}

export function MaterialQualityIndicators({
  publicationStatus,
  verified = false,
  ratingCount,
  ratingAverage,
  authorReputation,
  children,
  className = '',
}: MaterialQualityIndicatorsProps) {
  const hasRatingData =
    ratingCount !== undefined || ratingAverage !== undefined;
  const ratingLabel =
    ratingCount === 0
      ? 'Sin valoraciones'
      : ratingAverage !== undefined && ratingAverage !== null
        ? `Calificación promedio: ${formatQualityNumber(ratingAverage)} / 5${
            ratingCount === undefined
              ? ''
              : ` · ${ratingCount} ${
                  ratingCount === 1 ? 'valoración' : 'valoraciones'
                }`
          }`
        : ratingCount !== undefined
          ? `Promedio no disponible · ${ratingCount} ${
              ratingCount === 1 ? 'valoración' : 'valoraciones'
            }`
          : null;
  const validReputation =
    typeof authorReputation === 'number' &&
    Number.isFinite(authorReputation) &&
    authorReputation >= 0 &&
    authorReputation <= 100;

  if (
    !publicationStatus &&
    !verified &&
    !hasRatingData &&
    !validReputation &&
    !children
  ) {
    return null;
  }

  return (
    <div
      role="group"
      aria-label="Estado y señales de calidad"
      className={`flex flex-wrap items-center gap-2 ${className}`}
    >
      {publicationStatus && (
        <span className="rounded-full border border-catalog-line bg-catalog-paperMuted px-2 py-0.5 text-xs font-medium text-catalog-ink/80">
          {publicationLabel(publicationStatus)}
        </span>
      )}
      {verified && (
        <span className="rounded-full border border-emerald-700/30 bg-emerald-50 px-2 py-0.5 text-xs font-medium text-emerald-800">
          Material verificado
        </span>
      )}
      {ratingLabel && (
        <span className="rounded-full border border-catalog-line bg-catalog-paperMuted px-2 py-0.5 text-xs font-medium text-catalog-ink/80">
          {ratingLabel}
        </span>
      )}
      {validReputation && (
        <span className="rounded-full border border-catalog-line bg-catalog-paperMuted px-2 py-0.5 text-xs font-medium text-catalog-ink/80">
          Reputación del autor: {formatQualityNumber(authorReputation)}/100
        </span>
      )}
      {children}
    </div>
  );
}
