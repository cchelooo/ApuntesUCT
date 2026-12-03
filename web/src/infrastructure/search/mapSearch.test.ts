import { describe, expect, it } from 'vitest';
import { mapRawSearchPage } from './mapSearch';

const requested = { page: 1, pageSize: 20 };

describe('mapRawSearchPage', () => {
  it('conserva results[].id de Search como id de la tarjeta', () => {
    const page = mapRawSearchPage(
      {
        results: [
          {
            id: 'real-uuid',
            title: 'Certamen 1',
            academicYear: 2026,
            materialType: 'EXAM',
            subjectId: 's-1',
          },
        ],
        page: 1,
        pageSize: 20,
        total: 1,
      },
      requested
    );
    expect(page.items[0]).toMatchObject({
      id: 'real-uuid',
      title: 'Certamen 1',
      year: 2026,
      type: 'EXAM',
      subjectId: 's-1',
    });
  });

  it('descarta resultados sin id válido', () => {
    const page = mapRawSearchPage(
      {
        items: [
          { title: 'sin id' },
          { id: '   ', title: 'id vacío' },
          { materialId: 'antiguo', title: 'contrato anterior' },
          { id: 'ok' },
        ] as never,
      },
      requested
    );
    expect(page.items.map((item) => item.id)).toEqual(['ok']);
  });

  it('excluye estados no publicados del listado público', () => {
    const page = mapRawSearchPage(
      {
        results: [
          {
            id: 'published-material',
            title: 'Publicado',
            status: 'PUBLISHED',
            verified: true,
          },
          {
            id: 'pending-material',
            title: 'Pendiente',
            status: 'PENDING_REVIEW',
            verified: false,
          },
          { id: 'rejected-material', status: 'REJECTED' },
          { id: 'retired-material', status: 'RETIRED' },
          { id: 'without-status', title: 'Contrato público actual' },
        ],
      },
      requested
    );

    expect(page.items.map((item) => item.id)).toEqual([
      'published-material',
      'without-status',
    ]);
    expect(page.items[0]).toMatchObject({
      status: 'PUBLISHED',
      verified: true,
    });
  });

  it('mapea señales de calidad válidas y conserva el orden entregado por Search', () => {
    const page = mapRawSearchPage(
      {
        results: [
          {
            id: 'lower-rated',
            status: 'PUBLISHED',
            ratingAverage: 2.5,
            ratingCount: 2,
            authorReputation: 20,
          },
          {
            id: 'higher-rated',
            status: 'PUBLISHED',
            ratingAverage: 4.75,
            ratingCount: 4,
            authorReputation: 95.5,
          },
        ],
      },
      requested
    );

    expect(page.items.map((item) => item.id)).toEqual([
      'lower-rated',
      'higher-rated',
    ]);
    expect(page.items[0]).toMatchObject({
      ratingAverage: 2.5,
      ratingCount: 2,
      authorReputation: 20,
    });
    expect(page.items[1]).toMatchObject({
      ratingAverage: 4.75,
      ratingCount: 4,
      authorReputation: 95.5,
    });
  });

  it('no inventa métricas para señales faltantes o fuera de rango', () => {
    const page = mapRawSearchPage(
      {
        results: [
          {
            id: 'no-ratings',
            status: 'PUBLISHED',
            ratingCount: 0,
            ratingAverage: null,
            authorReputation: 0,
          },
          {
            id: 'invalid-signals',
            status: 'PUBLISHED',
            ratingCount: -1,
            ratingAverage: 6,
            authorReputation: 101,
          },
        ],
      },
      requested
    );

    expect(page.items[0]).toMatchObject({
      ratingCount: 0,
      ratingAverage: null,
      authorReputation: 0,
    });
    expect(page.items[1]).not.toHaveProperty('ratingCount');
    expect(page.items[1]).toMatchObject({
      ratingAverage: null,
    });
    expect(page.items[1]).not.toHaveProperty('authorReputation');
  });

  it('acepta las señales de calidad omitidas o nulas sin fabricarlas', () => {
    const page = mapRawSearchPage(
      {
        results: [
          { id: 'omitted-quality', status: 'PUBLISHED' },
          {
            id: 'null-quality',
            status: 'PUBLISHED',
            ratingCount: null,
            ratingAverage: null,
            authorReputation: null,
          },
        ],
      },
      requested
    );

    expect(page.items[0]).not.toHaveProperty('ratingCount');
    expect(page.items[0]).not.toHaveProperty('ratingAverage');
    expect(page.items[0]).not.toHaveProperty('authorReputation');
    expect(page.items[1]).toMatchObject({ ratingAverage: null });
    expect(page.items[1]).not.toHaveProperty('ratingCount');
    expect(page.items[1]).not.toHaveProperty('authorReputation');
  });

  it('acepta el stub actual (results vacío) y calcula totalPages', () => {
    const stub = mapRawSearchPage({ results: [], total: 0 }, requested);
    expect(stub).toMatchObject({ items: [], total: 0, totalPages: 1 });

    const paged = mapRawSearchPage(
      { items: [{ id: 'a' }], page: 2, pageSize: 10, total: 25 },
      requested
    );
    expect(paged).toMatchObject({ page: 2, pageSize: 10, totalPages: 3 });
  });
});
