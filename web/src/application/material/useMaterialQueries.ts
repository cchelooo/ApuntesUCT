import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type {
  CreateMaterialRequest,
  ListMaterialsParams,
} from '../../domain/material/materialApi';
import {
  createMaterial,
  createMaterialVersion,
  downloadMaterial,
  fetchMaterial,
  isMaterialNotFound,
  MaterialRequestError,
} from '../../infrastructure/material/materialApi';

export const materialQueryKeys = {
  all: ['materials'] as const,
  lists: () => [...materialQueryKeys.all, 'list'] as const,
  list: (params: ListMaterialsParams = {}) =>
    [...materialQueryKeys.lists(), params] as const,
  details: () => [...materialQueryKeys.all, 'detail'] as const,
  detail: (id: string) => [...materialQueryKeys.details(), id] as const,
};

export { useMaterialsQuery } from './useMaterialsQuery';

export const MATERIAL_DETAIL_RETRY_DELAY_MS = 500;

export function useMaterialQuery(materialId: string) {
  return useQuery({
    queryKey: materialQueryKeys.detail(materialId),
    queryFn: ({ signal }) => fetchMaterial(materialId, signal),
    enabled: Boolean(materialId),
    retry: (failureCount, error) => {
      if (isMaterialNotFound(error)) return false;
      if (
        error instanceof MaterialRequestError &&
        (error.status === 401 || error.status === 403)
      ) {
        return false;
      }
      return failureCount < 1;
    },
    retryDelay: MATERIAL_DETAIL_RETRY_DELAY_MS,
  });
}

export function useCreateMaterialMutation(accessToken?: string) {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (material: CreateMaterialRequest) =>
      createMaterial(material, { accessToken }),
    retry: false,
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: materialQueryKeys.all });
    },
  });
}

export function useDownloadMaterialMutation() {
  return useMutation({
    mutationFn: (materialId: string) => downloadMaterial(materialId),
    retry: false,
  });
}

export function useCreateMaterialVersionMutation(
  materialId: string,
  accessToken?: string
) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (file: File) =>
      createMaterialVersion(materialId, file, { accessToken }),
    retry: false,
    onSuccess: async () => {
      await client.invalidateQueries({ queryKey: materialQueryKeys.all });
    },
  });
}
