import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  moderationApi,
  ModerationRequestError,
} from './moderationApi';

const GATEWAY = 'https://gateway.test/api/v1';
const MATERIAL_ID = '11111111-1111-4111-8111-111111111111';
const VERSION_ID = '22222222-2222-4222-8222-222222222222';

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

describe('moderationApi', () => {
  it('consulta solo la ruta administrativa paginada y autentica la solicitud', async () => {
    vi.stubEnv('VITE_API_URL', `${GATEWAY}/`);
    const fetchMock = vi.fn().mockResolvedValue(
      Response.json({ items: [], page: 2, pageSize: 10, total: 11 })
    );
    vi.stubGlobal('fetch', fetchMock);

    await expect(moderationApi.listPending('token', 2, 10)).resolves.toEqual({
      items: [],
      page: 2,
      pageSize: 10,
      total: 11,
    });

    const [url, options] = fetchMock.mock.calls[0];
    expect(String(url)).toBe(
      `${GATEWAY}/quality/moderation/materials?page=2&pageSize=10&status=PENDING_REVIEW`
    );
    expect(options.headers).toEqual({ Authorization: 'Bearer token' });
    expect(new URL(String(url)).pathname).toBe(
      '/api/v1/quality/moderation/materials'
    );
  });

  it('envía aprobación con revisión esperada e idempotencia', async () => {
    vi.stubEnv('VITE_API_URL', GATEWAY);
    const fetchMock = vi.fn().mockResolvedValue(
      Response.json(
        {
          id: '33333333-3333-4333-8333-333333333333',
          materialId: MATERIAL_ID,
          action: 'APPROVE',
          reason: null,
          expectedRevision: 4,
          state: 'PENDING_APPLICATION',
        },
        { status: 202 }
      )
    );
    vi.stubGlobal('fetch', fetchMock);

    const response = await moderationApi.submitDecision(
      'token',
      MATERIAL_ID,
      { action: 'APPROVE', expectedRevision: 4 },
      '44444444-4444-4444-8444-444444444444'
    );

    expect(response.state).toBe('PENDING_APPLICATION');
    expect(fetchMock.mock.calls[0][1]).toMatchObject({
      method: 'POST',
      headers: {
        Authorization: 'Bearer token',
        'Content-Type': 'application/json',
        'Idempotency-Key': '44444444-4444-4444-8444-444444444444',
      },
      body: JSON.stringify({ action: 'APPROVE', expectedRevision: 4 }),
    });
  });

  it('accede al archivo usando la ruta administrativa protegida', async () => {
    vi.stubEnv('VITE_API_URL', GATEWAY);
    const blob = new Blob(['archivo']);
    const fetchMock = vi.fn().mockResolvedValue({
      ok: true,
      status: 200,
      blob: async () => blob,
    } as Response);
    vi.stubGlobal('fetch', fetchMock);

    await expect(
      moderationApi.downloadVersion('token', MATERIAL_ID, VERSION_ID)
    ).resolves.toBeInstanceOf(Blob);

    expect(String(fetchMock.mock.calls[0][0])).toBe(
      `${GATEWAY}/quality/moderation/materials/${MATERIAL_ID}/versions/${VERSION_ID}/download`
    );
    expect(fetchMock.mock.calls[0][1].headers).toEqual({
      Authorization: 'Bearer token',
    });
  });

  it.each([
    [401, 'Tu sesión no es válida o expiró. Inicia sesión nuevamente.'],
    [403, 'No tienes permisos para moderar este material.'],
    [404, 'El material o la operación ya no está disponible.'],
    [
      409,
      'El material cambió desde que lo abriste. Actualiza la cola antes de decidir.',
    ],
  ])('expone el error HTTP %s de manera clara', async (status, message) => {
    vi.stubEnv('VITE_API_URL', GATEWAY);
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(Response.json({ code: 'REQUEST_ERROR' }, { status }))
    );

    const error = await moderationApi
      .getMaterial('token', MATERIAL_ID)
      .catch((reason: unknown) => reason);
    expect(error).toBeInstanceOf(ModerationRequestError);
    expect(error).toMatchObject({ status, message });
  });
});
