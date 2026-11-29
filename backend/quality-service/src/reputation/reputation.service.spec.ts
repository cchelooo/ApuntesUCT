import { ReputationService } from './reputation.service';
import { PrismaService } from '../infrastructure/prisma/prisma.service';
import { ReputationMaterialClient } from './reputation-material.client';
describe('Revalidación de reputación', () => {
  const item = { id: 'a', verified: true, revision: 1 };
  function fixture(states: unknown[]) {
    const published = jest.fn();
    for (const state of states) published.mockResolvedValueOnce(state);
    const groupBy = jest
      .fn()
      .mockResolvedValue([{ materialId: 'a', _count: { _all: 1 }, _sum: { score: 5 } }]);
    return {
      published,
      groupBy,
      service: new ReputationService(
        { rating: { groupBy } } as unknown as PrismaService,
        { published } as unknown as ReputationMaterialClient,
      ),
    };
  }
  it('retiro durante cálculo reintenta y elimina la contribución', async () => {
    const f = fixture([[item], [], [], []]);
    expect(await f.service.get('author')).toMatchObject({ score: 0, ratingCount: 0 });
    expect(f.groupBy).toHaveBeenCalledTimes(1);
    expect(f.groupBy).toHaveBeenCalledWith(
      expect.objectContaining({ where: { materialId: { in: ['a'] }, userId: { not: 'author' } } }),
    );
  });
  it('cambio de verificación reintenta y usa el valor vigente', async () => {
    const next = { ...item, verified: false, revision: 2 };
    const f = fixture([[item], [next], [next], [next]]);
    expect(await f.service.get('author')).toMatchObject({ score: 80 });
  });
  it('cambios continuos dan 503, nunca un cálculo parcial', async () => {
    const f = fixture([[item], [], [item], []]);
    await expect(f.service.get('author')).rejects.toMatchObject({ status: 503 });
  });
});
