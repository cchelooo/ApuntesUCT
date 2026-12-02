import { useMemo } from 'react';
import {
  onlineManager,
  useMutation,
  useQuery,
  useQueryClient,
} from '@tanstack/react-query';
import type {
  QualityInteractionsAdapter,
  ReportOperation,
} from '../../domain/quality/qualityInteractions';
import {
  fetchMaterialFavorite,
  fetchMyRating,
  fetchRatingSummary,
  setMaterialFavorite,
  upsertMaterialRating,
} from '../../infrastructure/quality/qualityApi';
import { createReportAdapter } from '../../infrastructure/quality/reportApi';

export const qualityQueryKeys = {
  all: ['quality'] as const,
  ratingSummary: (materialId: string) =>
    [...qualityQueryKeys.all, 'rating-summary', materialId] as const,
  myRating: (materialId: string, accessToken?: string) =>
    [...qualityQueryKeys.all, 'my-rating', materialId, accessToken] as const,
  favorite: (materialId: string, accessToken?: string) =>
    [...qualityQueryKeys.all, 'favorite', materialId, accessToken] as const,
};

export function useRatingSummaryQuery(materialId: string) {
  return useQuery({
    queryKey: qualityQueryKeys.ratingSummary(materialId),
    queryFn: ({ signal }) => fetchRatingSummary(materialId, signal),
    enabled: Boolean(materialId),
    retry: false,
  });
}

export function useMyRatingQuery(
  materialId: string,
  accessToken?: string,
  enabled = true
) {
  return useQuery({
    queryKey: qualityQueryKeys.myRating(materialId, accessToken),
    queryFn: ({ signal }) =>
      fetchMyRating(materialId, accessToken ?? '', signal),
    enabled: Boolean(materialId && accessToken?.trim()) && enabled,
    retry: false,
  });
}

export function useMaterialFavoriteQuery(
  materialId: string,
  accessToken?: string
) {
  return useQuery({
    queryKey: qualityQueryKeys.favorite(materialId, accessToken),
    queryFn: ({ signal }) =>
      fetchMaterialFavorite(materialId, accessToken ?? '', signal),
    enabled: Boolean(materialId && accessToken?.trim()),
    retry: false,
  });
}

export function useQualityInteractionsAdapter(): QualityInteractionsAdapter {
  const queryClient = useQueryClient();
  const reportAdapter = useMemo(() => createReportAdapter(), []);
  const favoriteMutation = useMutation({
    mutationFn: setMaterialFavorite,
    retry: false,
  });
  const ratingMutation = useMutation({
    mutationFn: upsertMaterialRating,
    retry: false,
  });
  const reportMutation = useMutation({
    networkMode: 'always',
    mutationFn: ({
      operation,
      signal,
    }: {
      operation: ReportOperation;
      signal?: AbortSignal;
    }) => {
      if (
        !onlineManager.isOnline() ||
        (typeof navigator !== 'undefined' && navigator.onLine === false)
      ) {
        throw new TypeError('Sin conexión para enviar el reporte.');
      }
      return reportAdapter.submitReport(operation, signal);
    },
    retry: false,
  });
  const { mutateAsync: mutateFavorite } = favoriteMutation;
  const { mutateAsync: mutateRating } = ratingMutation;
  const { mutateAsync: mutateReport } = reportMutation;

  return useMemo(
    () => ({
      async setFavorite(operation) {
        await mutateFavorite(operation);
        void queryClient.invalidateQueries({
          queryKey: qualityQueryKeys.favorite(
            operation.materialId,
            operation.accessToken
          ),
        });
        return { source: 'api' };
      },
      async submitRating(operation) {
        await mutateRating(operation);
        void queryClient.invalidateQueries({
          queryKey: qualityQueryKeys.myRating(
            operation.materialId,
            operation.accessToken
          ),
        });
        void queryClient.invalidateQueries({
          queryKey: qualityQueryKeys.ratingSummary(operation.materialId),
        });
        return { source: 'api' };
      },
      submitReport: (operation, signal) => mutateReport({ operation, signal }),
    }),
    [mutateFavorite, mutateRating, mutateReport, queryClient]
  );
}
