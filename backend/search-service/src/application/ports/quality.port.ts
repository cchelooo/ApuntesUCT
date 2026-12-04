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
  abstract signals(timeoutMs?: number): Promise<Map<string, QualitySignal>>;
}
