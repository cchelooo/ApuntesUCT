import type { ReactNode } from 'react';

interface MaterialQualityIndicatorsProps {
  publicationStatus?: string | null;
  verified?: boolean;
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

export function MaterialQualityIndicators({
  publicationStatus,
  verified = false,
  children,
  className = '',
}: MaterialQualityIndicatorsProps) {
  if (!publicationStatus && !verified && !children) return null;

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
      {children}
    </div>
  );
}
