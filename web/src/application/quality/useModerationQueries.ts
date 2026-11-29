import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  downloadModerationVersion,
  fetchModerationMaterial,
  fetchModerationOperation,
  fetchPendingModerationMaterials,
  submitModerationDecision,
} from '../../infrastructure/quality/moderationApi';
import type { ModerationAction } from '../../domain/quality/moderation';

export const moderationQueryKeys = {
  all: ['moderation'] as const,
  lists: () => [...moderationQueryKeys.all, 'list'] as const,
  list: (page: number) => [...moderationQueryKeys.lists(), page] as const,
  details: () => [...moderationQueryKeys.all, 'detail'] as const,
  detail: (materialId: string) =>
    [...moderationQueryKeys.details(), materialId] as const,
  operations: () => [...moderationQueryKeys.all, 'operation'] as const,
  operation: (operationId: string) =>
    [...moderationQueryKeys.operations(), operationId] as const,
};

export function usePendingModerationMaterials(
  accessToken: string,
  page: number
) {
  return useQuery({
    queryKey: moderationQueryKeys.list(page),
    queryFn: ({ signal }) =>
      fetchPendingModerationMaterials(accessToken, page, signal),
    enabled: Boolean(accessToken),
    placeholderData: (previous) => previous,
  });
}

export function useModerationMaterial(accessToken: string, materialId: string) {
  return useQuery({
    queryKey: moderationQueryKeys.detail(materialId),
    queryFn: ({ signal }) =>
      fetchModerationMaterial(accessToken, materialId, signal),
    enabled: Boolean(accessToken && materialId),
  });
}

export function useModerationOperation(
  accessToken: string,
  operationId: string,
  polling: boolean
) {
  return useQuery({
    queryKey: moderationQueryKeys.operation(operationId),
    queryFn: ({ signal }) =>
      fetchModerationOperation(accessToken, operationId, signal),
    enabled: Boolean(accessToken && operationId),
    refetchInterval: (query) =>
      polling && query.state.data?.state === 'PENDING_APPLICATION'
        ? 5000
        : false,
    refetchIntervalInBackground: false,
  });
}

export function useModerationDecision(accessToken: string) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (input: {
      materialId: string;
      action: ModerationAction;
      expectedRevision: number;
      reason?: string;
      idempotencyKey: string;
    }) => submitModerationDecision(accessToken, input),
    onSuccess: (operation) => {
      queryClient.setQueryData(
        moderationQueryKeys.operation(operation.id),
        operation
      );
    },
  });
}

export function useDownloadModerationVersion(accessToken: string) {
  return useMutation({
    mutationFn: (input: { materialId: string; versionId: string }) =>
      downloadModerationVersion(accessToken, input.materialId, input.versionId),
  });
}

export async function refreshModerationQueue(
  queryClient: ReturnType<typeof useQueryClient>
) {
  await queryClient.invalidateQueries({
    queryKey: moderationQueryKeys.lists(),
  });
  await queryClient.invalidateQueries({
    queryKey: moderationQueryKeys.details(),
  });
}
