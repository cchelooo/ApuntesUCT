import type { QualityInteractionsAdapter } from '../../domain/quality/qualityInteractions';
import { setMaterialFavorite, upsertMaterialRating } from './qualityApi';
import { createReportAdapter } from './reportApi';

export function createQualityInteractionsAdapter(): QualityInteractionsAdapter {
  const reportAdapter = createReportAdapter();

  return {
    async setFavorite(operation) {
      await setMaterialFavorite(operation);
      return { source: 'api' };
    },
    async submitRating(operation) {
      await upsertMaterialRating(operation);
      return { source: 'api' };
    },
    submitReport: reportAdapter.submitReport,
  };
}
