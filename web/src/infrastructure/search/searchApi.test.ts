import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { buildSearchQuery, fetchSearch } from './searchApi';

const GATEWAY = 'https://gateway.test/api/v1';

describe('searchApi', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_API_URL', GATEWAY);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it('construye texto, filtros y paginación para la búsqueda', () => {
    const params = buildSearchQuery({
      q: '  cálculo  ',
      sort: 'year_desc',
      page: 3,
      pageSize: 12,
      filters: {
        universityId: 'u1',
        careerId: 'c1',
        subjectId: 's1',
        professorId: 'p1',
        year: 2026,
        type: 'EXAM',
      },
    });

    expect(params.toString()).toBe(
      'q=c%C3%A1lculo&universityId=u1&careerId=c1&subjectId=s1&professorId=p1&year=2026&type=EXAM&sortBy=year&order=desc&page=3&pageSize=12'
    );
  });

  it('consulta Search exclusivamente a través del Gateway', async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          results: [{ id: 'm1', title: 'Guía', academicYear: 2026 }],
          page: 2,
          pageSize: 10,
          total: 11,
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } }
      )
    );
    vi.stubGlobal('fetch', fetchMock);

    await fetchSearch({ q: 'guía', page: 2, pageSize: 10 });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    const requestedUrl = new URL(String(fetchMock.mock.calls[0][0]));
    expect(requestedUrl.origin + requestedUrl.pathname).toBe(
      `${GATEWAY}/search`
    );
    expect(requestedUrl.searchParams.get('q')).toBe('guía');
    expect(requestedUrl.searchParams.get('page')).toBe('2');
    expect(requestedUrl.pathname).not.toContain('material');
  });

  it('envía la búsqueda al Gateway con los parámetros solicitados', async () => {
    vi.stubEnv('VITE_API_URL', GATEWAY);
    const fetchMock = vi
      .fn()
      .mockResolvedValue(
        Response.json({ results: [], page: 2, pageSize: 10, total: 0 })
      );
    vi.stubGlobal('fetch', fetchMock);
    const signal = new AbortController().signal;

    await fetchSearch(
      { q: 'álgebra', sort: 'year_desc', page: 2, pageSize: 10 },
      signal
    );

    expect(fetchMock).toHaveBeenCalledWith(
      `${GATEWAY}/search?q=%C3%A1lgebra&sortBy=year&order=desc&page=2&pageSize=10`,
      { signal }
    );
  });

  it.each([
    ['rating', 'rating'],
    ['verified', 'verified'],
    ['reputation', 'reputation'],
  ] as const)(
    'envía el orden %s al Backend sin reordenar localmente la página',
    async (sort, sortBy) => {
      const fetchMock = vi.fn().mockResolvedValue(
        Response.json({
          results: [
            {
              id: 'backend-first',
              status: 'PUBLISHED',
              ratingAverage: 2,
              ratingCount: 1,
              authorReputation: 10,
            },
            {
              id: 'backend-second',
              status: 'PUBLISHED',
              ratingAverage: 5,
              ratingCount: 3,
              authorReputation: 99,
            },
          ],
          page: 2,
          pageSize: 10,
          total: 25,
        })
      );
      vi.stubGlobal('fetch', fetchMock);

      const result = await fetchSearch({
        q: 'cálculo',
        sort,
        page: 2,
        pageSize: 10,
        filters: { universityId: 'u1', type: 'EXAM' },
      });

      const requestedUrl = new URL(String(fetchMock.mock.calls[0][0]));
      expect(requestedUrl.searchParams.get('sortBy')).toBe(sortBy);
      expect(requestedUrl.searchParams.get('order')).toBe('desc');
      expect(requestedUrl.searchParams.get('q')).toBe('cálculo');
      expect(requestedUrl.searchParams.get('universityId')).toBe('u1');
      expect(requestedUrl.searchParams.get('type')).toBe('EXAM');
      expect(requestedUrl.searchParams.get('page')).toBe('2');
      expect(result.items.map((item) => item.id)).toEqual([
        'backend-first',
        'backend-second',
      ]);
    }
  );

  it('no consulta un origen alternativo cuando VITE_API_URL está vacía', async () => {
    vi.stubEnv('VITE_API_URL', '');
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);

    await expect(fetchSearch({ q: 'álgebra' })).rejects.toThrow('VITE_API_URL');
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
