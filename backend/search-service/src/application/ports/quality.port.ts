export interface QualitySignal {
  materialId: string;
  status: 'PUBLISHED';
  verified: boolean;
  updatedAt: string;
  ratingCount: number;
  ratingAverage: number | null;
  authorReputation: number;
}
export abstract class QualityPort {
  abstract signals(): Promise<Map<string, QualitySignal>>;
}
