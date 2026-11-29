import { SearchSignalsService } from './search-signals.service';
import { PrismaService } from '../infrastructure/prisma/prisma.service';
import { PublishedSignalsClient } from './published-signals.client';
const item = {
  id: 'a',
  uploaderId: 'author',
  status: 'PUBLISHED',
  verified: true,
  revision: 1,
  updatedAt: '2026-01-01T00:00:00.000Z',
};
function fixture(states: unknown[]) {
  const get = jest.fn();
  for (const state of states) get.mockResolvedValueOnce(state);
  const query = jest
    .fn()
    .mockResolvedValue([
      { materialId: 'a', count: 2n, sum: 6n, eligibleCount: 1n, eligibleSum: 5n },
    ]);
  return {
    query,
    service: new SearchSignalsService(
      { $queryRaw: query } as unknown as PrismaService,
      { get } as unknown as PublishedSignalsClient,
    ),
  };
}
describe('Quality: señales completas', () => {
  it('rating incluye resumen contractual y reputación excluye autocalificación histórica', async () => {
    const f = fixture([[item], [item]]);
    const result = await f.service.get();
    expect(result.items[0]).toMatchObject({
      ratingAverage: 3,
      ratingCount: 2,
      authorReputation: 100,
      verified: true,
    });
    expect(f.query).toHaveBeenCalledTimes(1);
  });
  it('retiro durante agregación reintenta y omite contribuciones', async () => {
    const f = fixture([[item], [], [], []]);
    expect((await f.service.get()).items).toEqual([]);
  });
  it('cambios continuos no producen un conjunto parcial', async () => {
    const f = fixture([[item], [], [item], []]);
    await expect(f.service.get()).rejects.toMatchObject({ status: 503 });
  });
});
