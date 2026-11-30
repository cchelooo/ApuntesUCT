export interface Indicator {
  id: string;
  verified: boolean;
  revision: number;
}
export interface RatingGroup {
  materialId: string;
  count: number;
  sum: number;
}
export const FORMULA_VERSION = 'ratings-verification-v1';

/** Uses integer sums; rounds only the final output, not individual material averages. */
export function calculateReputation(
  authorId: string,
  materials: Indicator[],
  groups: RatingGroup[],
) {
  const published = new Map(materials.map((item) => [item.id, item]));
  const eligible = groups.filter((item) => published.has(item.materialId) && item.count > 0);
  const ratingCount = eligible.reduce((total, item) => total + item.count, 0);
  const sum = eligible.reduce((total, item) => total + item.sum, 0);
  const ratedMaterialCount = eligible.length;
  const verifiedRatedMaterialCount = eligible.filter(
    (item) => published.get(item.materialId)?.verified,
  ).length;
  const round = (value: number) => Math.round((value + Number.EPSILON) * 100) / 100;
  // 80 * (average - 1) / 4 + 20 * verifiedRated / rated.
  // Compute with one rational expression to avoid rounding intermediate averages.
  const score =
    ratingCount === 0
      ? 0
      : round(
          (20 *
            ((sum - ratingCount) * ratedMaterialCount + verifiedRatedMaterialCount * ratingCount)) /
            (ratingCount * ratedMaterialCount),
        );
  return {
    authorId,
    formulaVersion: FORMULA_VERSION,
    score,
    publishedMaterialCount: materials.length,
    ratedMaterialCount,
    verifiedRatedMaterialCount,
    ratingCount,
    averageRating: ratingCount ? round(sum / ratingCount) : null,
  };
}
