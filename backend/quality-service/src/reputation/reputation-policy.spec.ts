import { calculateReputation } from './reputation-policy';
const materials = [
  { id: 'a', verified: false, revision: 1 },
  { id: 'b', verified: true, revision: 1 },
];
describe('Reputación v1', () => {
  it('sin materiales o notas define cero y null', () => {
    expect(calculateReputation('author', [], [])).toMatchObject({
      score: 0,
      averageRating: null,
      ratingCount: 0,
    });
    expect(calculateReputation('author', materials, [])).toMatchObject({
      score: 0,
      publishedMaterialCount: 2,
    });
  });
  it.each([
    [1, false, 0],
    [5, false, 80],
    [1, true, 20],
    [5, true, 100],
  ])('extremos %s/%s', (score, verified, expected) => {
    expect(
      calculateReputation(
        'author',
        [{ id: 'a', verified: Boolean(verified), revision: 1 }],
        [{ materialId: 'a', count: 1, sum: Number(score) }],
      ).score,
    ).toBe(expected);
  });
  it('pondera por valoración, no por material; redondea sólo al final', () => {
    expect(
      calculateReputation('author', materials, [
        { materialId: 'a', count: 2, sum: 10 },
        { materialId: 'b', count: 1, sum: 1 },
      ]),
    ).toMatchObject({
      averageRating: 3.67,
      score: 63.33,
      verifiedRatedMaterialCount: 1,
      ratedMaterialCount: 2,
      ratingCount: 3,
    });
  });
  it('ignora grupos no publicados y verificaciones de materiales sin notas', () => {
    expect(
      calculateReputation('author', materials, [
        { materialId: 'a', count: 1, sum: 5 },
        { materialId: 'hidden', count: 1, sum: 1 },
      ]),
    ).toMatchObject({ score: 80, ratingCount: 1, verifiedRatedMaterialCount: 0 });
  });
  it('es invariante al orden', () => {
    const groups = [
      { materialId: 'a', count: 2, sum: 7 },
      { materialId: 'b', count: 1, sum: 5 },
    ];
    expect(calculateReputation('author', materials, groups)).toEqual(
      calculateReputation('author', [...materials].reverse(), [...groups].reverse()),
    );
  });
});
