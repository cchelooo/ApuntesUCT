import { SearchService } from './search.service';
import { SearchOrder, SearchQueryDto, SearchSortBy } from '../dtos/search-query.dto';
import { MaterialCandidate } from '../ports/material.port';
import { QualitySignal } from '../ports/quality.port';
const date = '2026-01-01T00:00:00.000Z';
const material = (id: string): MaterialCandidate => ({
  id,
  title: 'Álgebra',
  description: null,
  materialType: 'LINK',
  academicYear: 2026,
  verified: false,
  subjectId: null,
  careerId: null,
  universityId: null,
  professorId: null,
  createdAt: date,
  updatedAt: date,
});
function setup() {
  const items = ['a', 'b', 'c', 'd'].map(material);
  const signals = jest
    .fn()
    .mockResolvedValue(
      new Map<string, QualitySignal>(
        items.map((item, i) => [
          item.id,
          {
            materialId: item.id,
            status: 'PUBLISHED',
            updatedAt: date,
            verified: i === 0,
            ratingCount: i === 3 ? 0 : 1,
            ratingAverage: i === 3 ? null : i === 0 ? 1 : 5,
            authorReputation: i === 0 ? 100 : 0,
          },
        ]),
      ),
    );
  const findCandidates = jest
    .fn()
    .mockImplementation(async (query: { page: number; pageSize: number }) => ({
      items,
      page: query.page,
      pageSize: query.pageSize,
      total: items.length,
    }));
  return {
    items,
    signals,
    service: new SearchService(
      { getAcademicContext: jest.fn().mockResolvedValue([]) },
      { findCandidates },
      { signals },
    ),
  };
}
describe('Search: orden global de Quality antes de paginar', () => {
  it.each([
    [SearchSortBy.RATING, SearchOrder.DESC, ['c', 'b', 'a', 'd']],
    [SearchSortBy.RATING, SearchOrder.ASC, ['a', 'c', 'b', 'd']],
    [SearchSortBy.VERIFIED, SearchOrder.DESC, ['a', 'd', 'c', 'b']],
    [SearchSortBy.VERIFIED, SearchOrder.ASC, ['d', 'c', 'b', 'a']],
    [SearchSortBy.REPUTATION, SearchOrder.DESC, ['a', 'd', 'c', 'b']],
    [SearchSortBy.REPUTATION, SearchOrder.ASC, ['d', 'c', 'b', 'a']],
  ])('%s/%s', async (sortBy, order, ids) => {
    const f = setup();
    const pages = [];
    for (const page of [1, 2, 3]) {
      const result = await f.service.search(
        Object.assign(new SearchQueryDto(), {
          sortBy,
          order,
          page,
          pageSize: 2,
          q: 'algebra',
          type: 'LINK',
          year: 2026,
        }),
      );
      expect(result.total).toBe(4);
      pages.push(...result.results.map((item) => item.id));
    }
    expect(pages).toEqual(ids);
  });
  it('retirados entre consultas se excluyen antes de total y paginación', async () => {
    const f = setup();
    const values: Map<string, QualitySignal> = await f.signals();
    values.delete('b');
    f.signals.mockResolvedValue(values);
    const result = await f.service.search(
      Object.assign(new SearchQueryDto(), { sortBy: SearchSortBy.RATING, pageSize: 1 }),
    );
    expect(result.total).toBe(3);
    expect(result.results[0].id).toBe('c');
  });
  it('actualización concurrente detectada no devuelve metadatos antiguos', async () => {
    const f = setup();
    f.items[0].updatedAt = '2025-01-01T00:00:00.000Z';
    await expect(
      f.service.search(Object.assign(new SearchQueryDto(), { sortBy: SearchSortBy.RATING })),
    ).rejects.toMatchObject({ status: 503 });
  });
  it('órdenes anteriores funcionan sin Quality; sin coincidencias no consulta señales', async () => {
    const f = setup();
    f.signals.mockRejectedValue(new Error('offline'));
    for (const sortBy of [SearchSortBy.CREATED_AT, SearchSortBy.TITLE, SearchSortBy.YEAR])
      await f.service.search(Object.assign(new SearchQueryDto(), { sortBy }));
    const empty = await f.service.search(
      Object.assign(new SearchQueryDto(), { sortBy: SearchSortBy.RATING, q: 'no-match' }),
    );
    expect(empty.total).toBe(0);
    expect(f.signals).not.toHaveBeenCalled();
    await expect(
      f.service.search(Object.assign(new SearchQueryDto(), { sortBy: SearchSortBy.RATING })),
    ).rejects.toMatchObject({ status: 503 });
  });
});
