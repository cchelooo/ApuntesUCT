import type { QualityInteractionsAdapter } from '../../../domain/quality/qualityInteractions';
import { hasValidAccessToken } from '../../../domain/quality/qualityInteractions';
import {
  useMaterialFavoriteQuery,
  useMyRatingQuery,
  useRatingSummaryQuery,
} from '../../../application/quality/useQualityQueries';
import { FavoriteButton } from './FavoriteButton';
import { MaterialReport } from './MaterialReport';
import { RatingSelector } from './RatingSelector';

interface MaterialQualityControlsProps {
  materialId: string;
  accessToken?: string;
  isAuthor: boolean;
  adapter: QualityInteractionsAdapter;
}

function QueryError({
  message,
  isFetching,
  onRetry,
}: {
  message: string;
  isFetching: boolean;
  onRetry: () => void;
}) {
  return (
    <div className="flex flex-col items-start gap-2">
      <p role="alert" className="text-sm text-red-700">
        {message}
      </p>
      <button
        type="button"
        onClick={onRetry}
        disabled={isFetching}
        className="min-h-11 rounded-xs px-3 py-2 text-sm font-medium text-catalog-primary underline underline-offset-2 disabled:opacity-60"
      >
        {isFetching ? 'Reintentando…' : 'Reintentar'}
      </button>
    </div>
  );
}

export function MaterialQualityControls({
  materialId,
  accessToken,
  isAuthor,
  adapter,
}: MaterialQualityControlsProps) {
  const isAuthenticated = hasValidAccessToken(accessToken);
  const ratingSummary = useRatingSummaryQuery(materialId);
  const favorite = useMaterialFavoriteQuery(materialId, accessToken);
  const myRating = useMyRatingQuery(materialId, accessToken, !isAuthor);

  return (
    <section
      aria-labelledby="material-quality-title"
      className="rounded-xs border border-catalog-line bg-catalog-paper p-5"
    >
      <h2
        id="material-quality-title"
        className="font-display text-lg text-catalog-ink"
      >
        Calidad y comunidad
      </h2>

      <div className="mt-4 space-y-5">
        <div>
          <h3 className="text-sm font-semibold text-catalog-ink">
            Calificaciones
          </h3>
          {ratingSummary.isPending ? (
            <p role="status" className="mt-1 text-sm text-catalog-ink/70">
              Cargando calificaciones…
            </p>
          ) : ratingSummary.isError ? (
            <QueryError
              message="No se pudieron cargar las calificaciones."
              isFetching={ratingSummary.isFetching}
              onRetry={() => void ratingSummary.refetch()}
            />
          ) : ratingSummary.data.count === 0 ? (
            <p role="status" className="mt-1 text-sm text-catalog-ink/70">
              Aún no hay calificaciones para este material.
            </p>
          ) : (
            <p role="status" className="mt-1 text-sm text-catalog-ink/70">
              {ratingSummary.data.average?.toFixed(2) ?? 'Sin promedio'} / 5 ·{' '}
              {ratingSummary.data.count}{' '}
              {ratingSummary.data.count === 1
                ? 'calificación'
                : 'calificaciones'}
            </p>
          )}
        </div>

        <div className="space-y-4">
          {!isAuthenticated || favorite.isSuccess ? (
            <FavoriteButton
              materialId={materialId}
              accessToken={accessToken}
              initialFavorite={favorite.data ?? false}
              initialFavoriteVersion={favorite.dataUpdatedAt}
              adapter={adapter}
            />
          ) : favorite.isError ? (
            <QueryError
              message="No se pudo consultar tu lista de favoritos."
              isFetching={favorite.isFetching}
              onRetry={() => void favorite.refetch()}
            />
          ) : (
            <p role="status" className="text-sm text-catalog-ink/70">
              Cargando tu estado de favorito…
            </p>
          )}

          {isAuthor ? (
            <p role="status" className="text-sm text-catalog-ink/70">
              No puedes calificar tu propio material.
            </p>
          ) : !isAuthenticated || myRating.isSuccess ? (
            <RatingSelector
              materialId={materialId}
              accessToken={accessToken}
              initialRating={myRating.data ?? undefined}
              initialRatingVersion={myRating.dataUpdatedAt}
              adapter={adapter}
            />
          ) : myRating.isError ? (
            <QueryError
              message="No se pudo consultar tu calificación."
              isFetching={myRating.isFetching}
              onRetry={() => void myRating.refetch()}
            />
          ) : (
            <p role="status" className="text-sm text-catalog-ink/70">
              Cargando tu calificación…
            </p>
          )}

          <MaterialReport
            materialId={materialId}
            accessToken={accessToken}
            adapter={adapter}
          />
        </div>
      </div>
    </section>
  );
}
