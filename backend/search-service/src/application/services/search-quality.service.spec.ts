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

  const signals = jest.fn().mockResolvedValue(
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
      items: items.slice((query.page - 1) * query.pageSize, query.page * query.pageSize),
      page: query.page,
      pageSize: query.pageSize,
      total: items.length,
    }));

  return {
    items,
    signals,
    findCandidates,
    service: new SearchService(
      {
        getAcademicContext: jest.fn().mockResolvedValue([]),
      },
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
    const pages: string[] = [];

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
      Object.assign(new SearchQueryDto(), {
        sortBy: SearchSortBy.RATING,
        pageSize: 1,
      }),
    );

    expect(result.total).toBe(3);
    expect(result.results[0].id).toBe('c');
  });

  it('actualización concurrente detectada no devuelve metadatos antiguos', async () => {
    const f = setup();

    f.items[0].updatedAt = '2025-01-01T00:00:00.000Z';

    await expect(
      f.service.search(
        Object.assign(new SearchQueryDto(), {
          sortBy: SearchSortBy.RATING,
        }),
      ),
    ).rejects.toMatchObject({ status: 503 });
  });

  it.each([
    SearchSortBy.CREATED_AT,
    SearchSortBy.TITLE,
    SearchSortBy.YEAR,
    SearchSortBy.RATING,
    SearchSortBy.VERIFIED,
    SearchSortBy.REPUTATION,
  ])('devuelve las señales reales en el orden %s', async (sortBy) => {
    const f = setup();

    const result = await f.service.search(
      Object.assign(new SearchQueryDto(), {
        sortBy,
      }),
    );

    expect(result.results.find((item) => item.id === 'a')).toMatchObject({
      verified: true,
      ratingCount: 1,
      ratingAverage: 1,
      authorReputation: 100,
    });

    expect(result.results.find((item) => item.id === 'd')).toMatchObject({
      ratingCount: 0,
      ratingAverage: null,
      authorReputation: 0,
    });

    expect(f.signals).toHaveBeenCalledTimes(1);
  });

  it('la búsqueda clásica con texto conserva métricas y paginación', async () => {
    const f = setup();

    const result = await f.service.search(
      Object.assign(new SearchQueryDto(), {
        q: 'algebra',
        page: 2,
        pageSize: 2,
      }),
    );

    expect(result.total).toBe(4);

    expect(result.results.map((item) => item.id)).toEqual(['b', 'a']);

    expect(result.results[1]).toMatchObject({
      ratingAverage: 1,
      ratingCount: 1,
      authorReputation: 100,
    });

    expect(f.signals).toHaveBeenCalledTimes(1);
  });

  it('omite métricas ausentes o de otra revisión en órdenes clásicos', async () => {
    const f = setup();

    const values: Map<string, QualitySignal> = await f.signals();

    values.delete('b');

    f.items[0].updatedAt = '2025-01-01T00:00:00.000Z';

    f.signals.mockResolvedValue(values);

    const result = await f.service.search(new SearchQueryDto());

    expect(result.total).toBe(4);

    for (const id of ['a', 'b']) {
      const item = result.results.find((entry) => entry.id === id);

      expect(item).toBeDefined();
      expect(item).not.toHaveProperty('ratingAverage');
      expect(item).not.toHaveProperty('ratingCount');
      expect(item).not.toHaveProperty('authorReputation');
    }
  });

  it('órdenes anteriores funcionan cuando Quality no está disponible', async () => {
    const f = setup();

    f.signals.mockRejectedValue(new Error('offline'));

    for (const sortBy of [SearchSortBy.CREATED_AT, SearchSortBy.TITLE, SearchSortBy.YEAR]) {
      const result = await f.service.search(
        Object.assign(new SearchQueryDto(), {
          sortBy,
        }),
      );

      expect(result.total).toBe(4);

      for (const item of result.results) {
        expect(item).not.toHaveProperty('ratingCount');
        expect(item).not.toHaveProperty('ratingAverage');
        expect(item).not.toHaveProperty('authorReputation');
      }
    }

    expect(f.signals).toHaveBeenCalledTimes(3);
    expect(f.signals).toHaveBeenLastCalledWith(1500);
  });

  it.each([null, 'invalid-date', '2025-01-01T00:00:00.000Z'])(
    'omite métricas clásicas con updatedAt %s',
    async (updatedAt) => {
      const f = setup();
      f.items[0].updatedAt = updatedAt;
      const result = await f.service.search(new SearchQueryDto());
      const item = result.results.find((entry) => entry.id === 'a');
      for (const field of ['ratingCount', 'ratingAverage', 'authorReputation'])
        expect(item).not.toHaveProperty(field);
      expect(item?.verified).toBe(false);
    },
  );

  it('sin Quality configurado mantiene la búsqueda clásica y rechaza ranking', async () => {
    const f = setup();
    const service = new SearchService(
      { getAcademicContext: async () => [] },
      { findCandidates: f.findCandidates },
    );
    const result = await service.search(new SearchQueryDto());
    expect(result.total).toBe(4);
    expect(result.results[0]).not.toHaveProperty('ratingCount');
    await expect(
      service.search(
        Object.assign(new SearchQueryDto(), {
          sortBy: SearchSortBy.RATING,
        }),
      ),
    ).rejects.toMatchObject({ status: 503 });
  });

  it('sin coincidencias no consulta señales', async () => {
    const f = setup();

    const empty = await f.service.search(
      Object.assign(new SearchQueryDto(), {
        sortBy: SearchSortBy.RATING,
        q: 'no-match',
      }),
    );

    expect(empty.total).toBe(0);
    expect(empty.results).toEqual([]);
    expect(f.signals).not.toHaveBeenCalled();
  });

  it('el ordenamiento por calidad devuelve 503 cuando Quality no está disponible', async () => {
    const f = setup();

    f.signals.mockRejectedValue(new Error('offline'));

    await expect(
      f.service.search(
        Object.assign(new SearchQueryDto(), {
          sortBy: SearchSortBy.RATING,
        }),
      ),
    ).rejects.toMatchObject({ status: 503 });
  });
});
