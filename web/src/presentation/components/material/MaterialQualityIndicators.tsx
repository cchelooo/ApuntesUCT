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
  const validRatingCount =
    Number.isSafeInteger(ratingCount) && Number(ratingCount) >= 0
      ? Number(ratingCount)
      : undefined;
  const validRatingAverage =
    typeof ratingAverage === 'number' &&
    Number.isFinite(ratingAverage) &&
    ratingAverage >= 1 &&
    ratingAverage <= 5
      ? ratingAverage
      : null;
  const hasRatingData =
    validRatingCount !== undefined || validRatingAverage !== null;
  const ratingLabel =
    validRatingCount === 0
      ? 'Sin valoraciones'
      : validRatingAverage !== null
        ? `Calificación promedio: ${formatQualityNumber(validRatingAverage)} / 5${
            validRatingCount === undefined
              ? ''
              : ` · ${validRatingCount} ${
                  validRatingCount === 1 ? 'valoración' : 'valoraciones'
                }`
          }`
        : validRatingCount !== undefined
          ? `Promedio no disponible · ${validRatingCount} ${
              validRatingCount === 1 ? 'valoración' : 'valoraciones'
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
