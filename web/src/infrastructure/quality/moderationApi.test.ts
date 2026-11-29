import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  downloadModerationVersion,
  fetchPendingModerationMaterials,
  submitModerationDecision,
} from './moderationApi';

const GATEWAY = 'https://gateway.test/api/v1';
const MATERIAL_ID = '22222222-2222-4222-8222-222222222222';
const OPERATION_ID = '33333333-3333-4333-8333-333333333333';
const material = {
  id: MATERIAL_ID,
  uploaderId: '11111111-1111-4111-8111-111111111111',
  title: 'Apuntes de prueba',
  description: null,
  materialType: 'DOCUMENT',
  externalLink: null,
  status: 'PENDING_REVIEW',
  verified: false,
  revision: 4,
  currentVersionId: null,
  versions: [],
  createdAt: '2026-11-13T15:00:00Z',
  updatedAt: '2026-11-13T15:00:00Z',
};

beforeEach(() => {
  vi.stubEnv('VITE_API_URL', GATEWAY);
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

describe('moderationApi', () => {
  it('consulta solo la ruta privada de moderación con paginación y Bearer', async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValue(
        Response.json({ items: [material], page: 2, pageSize: 20, total: 25 })
      );
    vi.stubGlobal('fetch', fetchMock);

    await fetchPendingModerationMaterials('moderator-token', 2);

    const [url, init] = fetchMock.mock.calls[0] as [string, RequestInit];
    expect(new URL(url).pathname).toBe('/api/v1/quality/moderation/materials');
    expect(new URL(url).searchParams.toString()).toBe(
      'status=PENDING_REVIEW&page=2&pageSize=20'
    );
    expect(init.headers).toEqual({ Authorization: 'Bearer moderator-token' });
    expect(url).toContain('/quality/moderation/materials?');
  });

  it('envía decisiones con clave idempotente y revisión esperada', async () => {
    const operation = {
      id: OPERATION_ID,
      materialId: MATERIAL_ID,
      actorId: '11111111-1111-4111-8111-111111111111',
      action: 'REJECT',
      reason: 'Falta identificar la asignatura',
      expectedRevision: 4,
      state: 'PENDING_APPLICATION',
      result: null,
      failure: null,
      createdAt: '2026-11-13T15:00:00Z',
      updatedAt: '2026-11-13T15:00:00Z',
    };
    const fetchMock = vi
      .fn()
      .mockResolvedValue(Response.json(operation, { status: 202 }));
    vi.stubGlobal('fetch', fetchMock);

    await submitModerationDecision('moderator-token', {
      materialId: MATERIAL_ID,
      action: 'REJECT',
      expectedRevision: 4,
      reason: operation.reason,
      idempotencyKey: OPERATION_ID,
    });

    const [url, init] = fetchMock.mock.calls[0] as [string, RequestInit];
    expect(url).toBe(
      `${GATEWAY}/quality/moderation/materials/${MATERIAL_ID}/decisions`
    );
    expect(init.method).toBe('POST');
    expect(new Headers(init.headers).get('Authorization')).toBe(
      'Bearer moderator-token'
    );
    expect(new Headers(init.headers).get('Idempotency-Key')).toBe(OPERATION_ID);
    expect(JSON.parse(String(init.body))).toEqual({
      action: 'REJECT',
      expectedRevision: 4,
      reason: 'Falta identificar la asignatura',
    });
  });

  it.each([
    [401, 'Tu sesión no está autorizada'],
    [403, 'No tienes permisos'],
    [404, 'ya no está disponible'],
    [409, 'entra en conflicto'],
  ])('explica claramente errores HTTP %i', async (status, message) => {
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(new Response(null, { status }))
    );

    await expect(
      fetchPendingModerationMaterials('moderator-token', 1)
    ).rejects.toMatchObject({
      name: 'ModerationRequestError',
      status,
      message: expect.stringContaining(message),
    });
  });

  it('descarga una versión mediante el endpoint administrativo autenticado', async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      new Response('archivo', {
        headers: {
          'Content-Disposition': "attachment; filename*=UTF-8''apuntes.pdf",
        },
      })
    );
    vi.stubGlobal('fetch', fetchMock);

    const downloaded = await downloadModerationVersion(
      'moderator-token',
      MATERIAL_ID,
      OPERATION_ID
    );

    expect(fetchMock.mock.calls[0][0]).toBe(
      `${GATEWAY}/quality/moderation/materials/${MATERIAL_ID}/versions/${OPERATION_ID}/download`
    );
    expect(
      new Headers(fetchMock.mock.calls[0][1].headers).get('Authorization')
    ).toBe('Bearer moderator-token');
    expect(downloaded.filename).toBe('apuntes.pdf');
    expect(downloaded.blob.size).toBe(7);
  });
});
