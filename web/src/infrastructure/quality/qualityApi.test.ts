import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  fetchMaterialFavorite,
  fetchMyRating,
  fetchRatingSummary,
  QualityApiError,
  setMaterialFavorite,
  upsertMaterialRating,
} from './qualityApi';
import { createQualityInteractionsAdapter } from './qualityInteractionsAdapter';

const GATEWAY = 'https://gateway.test/api/v1';
const MATERIAL_ID = '11111111-1111-4111-8111-111111111111';
const TOKEN = 'session-token';
const fetchMock = vi.fn();

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function favoritePage(
  items: Array<{ materialId: string }>,
  page = 1,
  total = items.length
) {
  return { items, page, pageSize: 100, total };
}

describe('qualityApi', () => {
  beforeEach(() => {
    fetchMock.mockReset();
    vi.stubGlobal('fetch', fetchMock);
    vi.stubEnv('VITE_API_URL', GATEWAY);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it('consulta el resumen público sin credenciales y valida el DTO', async () => {
    fetchMock.mockResolvedValueOnce(
      json({ materialId: MATERIAL_ID, count: 2, average: 4.5 })
    );

    await expect(fetchRatingSummary(MATERIAL_ID)).resolves.toEqual({
      materialId: MATERIAL_ID,
      count: 2,
      average: 4.5,
    });
    expect(fetchMock).toHaveBeenCalledWith(
      `${GATEWAY}/quality/materials/${MATERIAL_ID}/ratings/summary`,
      { signal: undefined }
    );
  });

  it('consulta la página de favoritos con Bearer y localiza el material', async () => {
    fetchMock.mockResolvedValueOnce(
      json(favoritePage([{ materialId: MATERIAL_ID }]))
    );

    await expect(fetchMaterialFavorite(MATERIAL_ID, TOKEN)).resolves.toBe(true);
    const [url, init] = fetchMock.mock.calls[0];
    expect(String(url)).toBe(
      `${GATEWAY}/quality/favorites/me?page=1&pageSize=100`
    );
    expect(init.headers).toEqual({ Authorization: `Bearer ${TOKEN}` });
  });

  it('busca en páginas sucesivas cuando el favorito no está en la primera', async () => {
    fetchMock
      .mockResolvedValueOnce(
        json(favoritePage([{ materialId: 'other-material' }], 1, 101))
      )
      .mockResolvedValueOnce(
        json(favoritePage([{ materialId: MATERIAL_ID }], 2, 101))
      );

    await expect(fetchMaterialFavorite(MATERIAL_ID, TOKEN)).resolves.toBe(true);
    expect(fetchMock.mock.calls.map(([url]) => String(url))).toEqual([
      `${GATEWAY}/quality/favorites/me?page=1&pageSize=100`,
      `${GATEWAY}/quality/favorites/me?page=2&pageSize=100`,
    ]);
  });

  it('no consulta favoritos sin un token válido', async () => {
    await expect(fetchMaterialFavorite(MATERIAL_ID, ' ')).rejects.toMatchObject(
      {
        status: 401,
      }
    );
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('interpreta 404 de mi calificación como ausencia de nota', async () => {
    fetchMock.mockResolvedValueOnce(json({ message: 'Not found' }, 404));

    await expect(fetchMyRating(MATERIAL_ID, TOKEN)).resolves.toBeNull();
    const [url, init] = fetchMock.mock.calls[0];
    expect(String(url)).toBe(
      `${GATEWAY}/quality/materials/${MATERIAL_ID}/ratings/me`
    );
    expect(init.headers).toEqual({ Authorization: `Bearer ${TOKEN}` });
  });

  it('actualiza el favorito por PUT sin cuerpo y valida el recibo', async () => {
    fetchMock.mockResolvedValueOnce(
      json(
        {
          id: '22222222-2222-4222-8222-222222222222',
          materialId: MATERIAL_ID,
          createdAt: '2026-11-30T12:00:00.000Z',
          available: true,
        },
        201
      )
    );

    await expect(
      setMaterialFavorite({
        materialId: MATERIAL_ID,
        isFavorite: true,
        accessToken: TOKEN,
      })
    ).resolves.toBeUndefined();
    const [url, init] = fetchMock.mock.calls[0];
    expect(String(url)).toBe(
      `${GATEWAY}/quality/materials/${MATERIAL_ID}/favorite`
    );
    expect(init).toEqual({
      method: 'PUT',
      headers: { Authorization: `Bearer ${TOKEN}` },
    });
  });

  it('elimina un favorito con DELETE y requiere el 204 contractual', async () => {
    fetchMock.mockResolvedValueOnce(new Response(null, { status: 204 }));

    await setMaterialFavorite({
      materialId: MATERIAL_ID,
      isFavorite: false,
      accessToken: TOKEN,
    });
    expect(fetchMock.mock.calls[0][1]).toEqual({
      method: 'DELETE',
      headers: { Authorization: `Bearer ${TOKEN}` },
    });
  });

  it('actualiza una calificación con el DTO score y valida la respuesta', async () => {
    fetchMock.mockResolvedValueOnce(
      json(
        {
          id: '33333333-3333-4333-8333-333333333333',
          materialId: MATERIAL_ID,
          score: 5,
        },
        200
      )
    );

    await upsertMaterialRating({
      materialId: MATERIAL_ID,
      rating: 5,
      accessToken: TOKEN,
    });
    const [url, init] = fetchMock.mock.calls[0];
    expect(String(url)).toBe(
      `${GATEWAY}/quality/materials/${MATERIAL_ID}/ratings/me`
    );
    expect(init).toEqual({
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${TOKEN}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ score: 5 }),
    });
  });

  it('no presenta como exitosa una respuesta de rating que no confirma el score', async () => {
    fetchMock.mockResolvedValueOnce(
      json({
        id: '33333333-3333-4333-8333-333333333333',
        materialId: MATERIAL_ID,
        score: 4,
      })
    );

    await expect(
      upsertMaterialRating({
        materialId: MATERIAL_ID,
        rating: 5,
        accessToken: TOKEN,
      })
    ).rejects.toBeInstanceOf(QualityApiError);
  });

  it('el adaptador informa origen API solo tras completar las operaciones', async () => {
    fetchMock.mockResolvedValueOnce(
      json(
        {
          id: '33333333-3333-4333-8333-333333333333',
          materialId: MATERIAL_ID,
          score: 4,
        },
        201
      )
    );
    const adapter = createQualityInteractionsAdapter();

    await expect(
      adapter.submitRating({
        materialId: MATERIAL_ID,
        rating: 4,
        accessToken: TOKEN,
      })
    ).resolves.toEqual({ source: 'api' });
  });
});
