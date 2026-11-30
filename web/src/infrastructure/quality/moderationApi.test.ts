import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  ModerationRequestError,
  submitModerationDecision,
} from './moderationApi';

describe('Moderation API contract', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    window.fetch = vi.fn();
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.restoreAllMocks();
  });

  it('envía aprobación con Idempotency-Key y interpreta 202 como pendiente', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 202,
      json: () =>
        Promise.resolve({
          id: '00000002-1111-4111-8111-111111111111',
          state: 'PENDING_APPLICATION',
          result: null,
          failure: null,
        }),
    } as unknown as Response);

    const receipt = await submitModerationDecision({
      materialId: '00000001-1111-4111-8111-111111111111',
      action: 'APPROVE',
      expectedRevision: 4,
      accessToken: 'session-token',
      role: 'MODERATOR',
      idempotencyKey: '00000008-1111-4111-8111-111111111111',
    });

    expect(receipt.state).toBe('PENDING_APPLICATION');
    expect(receipt.httpStatus).toBe(202);
    const [url, init] = vi.mocked(window.fetch).mock.calls[0];
    expect(url).toBe(
      'https://gateway.test/api/v1/quality/moderation/materials/00000001-1111-4111-8111-111111111111/decisions'
    );
    expect(init?.method).toBe('POST');
    expect(init?.headers).toEqual(
      expect.objectContaining({
        Authorization: 'Bearer session-token',
        'Idempotency-Key': '00000008-1111-4111-8111-111111111111',
      })
    );
  });

  it('bloquea antes de fetch para roles no administrativos', async () => {
    await expect(
      submitModerationDecision({
        materialId: '00000001-1111-4111-8111-111111111111',
        action: 'APPROVE',
        expectedRevision: 4,
        accessToken: 'session-token',
        role: 'STUDENT',
        idempotencyKey: '00000008-1111-4111-8111-111111111111',
      })
    ).rejects.toBeInstanceOf(ModerationRequestError);
    expect(window.fetch).not.toHaveBeenCalled();
  });

  it('propaga 403 sin interpretarlo como éxito', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: false,
      status: 403,
    } as Response);

    await expect(
      submitModerationDecision({
        materialId: '00000001-1111-4111-8111-111111111111',
        action: 'APPROVE',
        expectedRevision: 4,
        accessToken: 'session-token',
        role: 'MODERATOR',
        idempotencyKey: '00000008-1111-4111-8111-111111111111',
      })
    ).rejects.toMatchObject({
      status: 403,
      message: expect.stringContaining('permisos administrativos'),
    });
  });

  it('serializa reason para rechazo', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: () =>
        Promise.resolve({
          id: '00000003-1111-4111-8111-111111111111',
          state: 'APPLIED',
          result: { status: 'REJECTED' },
          failure: null,
        }),
    } as unknown as Response);

    await submitModerationDecision({
      materialId: '00000001-1111-4111-8111-111111111111',
      action: 'REJECT',
      reason: 'Contenido inapropiado',
      expectedRevision: 5,
      accessToken: 'session-token',
      role: 'ADMIN',
      idempotencyKey: '00000007-1111-4111-8111-111111111111',
    });

    expect(vi.mocked(window.fetch).mock.calls[0][1]?.body).toBe(
      JSON.stringify({
        action: 'REJECT',
        expectedRevision: 5,
        reason: 'Contenido inapropiado',
      })
    );
  });
});
