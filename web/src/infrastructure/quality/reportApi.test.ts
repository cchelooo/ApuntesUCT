import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  createMaterialReport,
  createReportAdapter,
  ReportRequestError,
} from './reportApi';

describe('createMaterialReport S3-16 contract', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    window.fetch = vi.fn();
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.restoreAllMocks();
  });

  it.each([
    'INAPPROPRIATE_CONTENT',
    'COPYRIGHT',
    'INCORRECT_INFORMATION',
    'BROKEN_RESOURCE',
    'OTHER',
  ] as const)('serializa el motivo contractual %s', async (reason) => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 201,
      json: () =>
        Promise.resolve({
          id: '00000004-1111-4111-8111-111111111111',
          status: 'OPEN',
        }),
    } as unknown as Response);

    await createMaterialReport({
      materialId: '00000001-1111-4111-8111-111111111111',
      reason,
      ...(reason === 'OTHER' ? { details: 'Otro motivo' } : {}),
      accessToken: 'session-token',
      idempotencyKey: '99999999-1111-4111-8111-111111111111',
    });

    const [, init] = vi.mocked(window.fetch).mock.calls[0];
    expect(JSON.parse(String(init?.body))).toEqual({
      reason,
      ...(reason === 'OTHER' ? { details: 'Otro motivo' } : {}),
    });
  });

  it('envía POST 201 y no ejecuta ninguna operación de retiro', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 201,
      json: () =>
        Promise.resolve({
          id: '00000005-1111-4111-8111-111111111111',
          status: 'OPEN',
        }),
    } as unknown as Response);

    const receipt = await createMaterialReport({
      materialId: '00000001-1111-4111-8111-111111111111',
      reason: 'INCORRECT_INFORMATION',
      details: 'El año no coincide.',
      accessToken: 'session-token',
      idempotencyKey: '00000009-1111-4111-8111-111111111111',
    });

    expect(receipt).toEqual({
      httpStatus: 201,
      reportId: '00000005-1111-4111-8111-111111111111',
      status: 'OPEN',
    });
    expect(window.fetch).toHaveBeenCalledTimes(1);
    const [url, init] = vi.mocked(window.fetch).mock.calls[0];
    expect(url).toBe(
      'https://gateway.test/api/v1/quality/materials/00000001-1111-4111-8111-111111111111/reports'
    );
    expect(init).toEqual(
      expect.objectContaining({
        method: 'POST',
        headers: expect.objectContaining({
          Authorization: 'Bearer session-token',
          'Idempotency-Key': '00000009-1111-4111-8111-111111111111',
        }),
      })
    );
    expect(String(init?.body)).not.toContain('RETIRED');
  });

  it('propaga la señal para cancelar un envío pendiente', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 201,
      json: () =>
        Promise.resolve({
          id: '00000005-1111-4111-8111-111111111111',
          status: 'OPEN',
        }),
    } as unknown as Response);
    const controller = new AbortController();

    await createMaterialReport(
      {
        materialId: '00000001-1111-4111-8111-111111111111',
        reason: 'BROKEN_RESOURCE',
        accessToken: 'session-token',
        idempotencyKey: '00000009-1111-4111-8111-111111111111',
      },
      controller.signal
    );

    expect(vi.mocked(window.fetch).mock.calls[0][1]?.signal).toBe(
      controller.signal
    );
  });

  it('reconoce replay HTTP 200 como el reporte existente', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: () =>
        Promise.resolve({
          id: '00000006-1111-4111-8111-111111111111',
          status: 'IN_REVIEW',
        }),
    } as unknown as Response);

    const receipt = await createMaterialReport({
      materialId: '00000001-1111-4111-8111-111111111111',
      reason: 'BROKEN_RESOURCE',
      accessToken: 'session-token',
      idempotencyKey: '00000010-1111-4111-8111-111111111111',
    });

    expect(receipt.httpStatus).toBe(200);
    expect(receipt.reportId).toBe('00000006-1111-4111-8111-111111111111');
  });

  it('rechaza 409 REPORT_ALREADY_OPEN sin retirar el material', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: false,
      status: 409,
    } as Response);

    await expect(
      createMaterialReport({
        materialId: '00000001-1111-4111-8111-111111111111',
        reason: 'COPYRIGHT',
        accessToken: 'session-token',
        idempotencyKey: '00000011-1111-4111-8111-111111111111',
      })
    ).rejects.toMatchObject({ status: 409 });

    expect(window.fetch).toHaveBeenCalledTimes(1);
  });

  it('rechaza el envío sin sesión autenticada (token vacío)', async () => {
    await expect(
      createMaterialReport({
        materialId: '00000001-1111-4111-8111-111111111111',
        reason: 'COPYRIGHT',
        accessToken: '   ',
        idempotencyKey: '00000012-1111-4111-8111-111111111111',
      })
    ).rejects.toMatchObject({
      status: 401,
      message: expect.stringContaining('sesión autenticada'),
    });
    expect(window.fetch).not.toHaveBeenCalled();
  });

  it('exige explicación para OTHER', async () => {
    await expect(
      createMaterialReport({
        materialId: '00000001-1111-4111-8111-111111111111',
        reason: 'OTHER',
        accessToken: 'session-token',
        idempotencyKey: '00000011-1111-4111-8111-111111111111',
      })
    ).rejects.toBeInstanceOf(ReportRequestError);
    expect(window.fetch).not.toHaveBeenCalled();
  });
  it.each([
    ['incorrect-content', 'INCORRECT_INFORMATION'],
    ['broken-link', 'BROKEN_RESOURCE'],
    ['spam', 'INAPPROPRIATE_CONTENT'],
    ['copyright', 'COPYRIGHT'],
    ['other', 'OTHER'],
  ] as const)(
    'conecta el motivo de interfaz %s con %s',
    async (reason, expected) => {
      vi.mocked(fetch).mockResolvedValue(
        new Response(
          JSON.stringify({
            id: '11111111-1111-4111-8111-111111111111',
            status: 'OPEN',
          }),
          { status: 201 }
        )
      );
      const adapter = createReportAdapter();
      expect(
        await adapter.submitReport({
          materialId: '22222222-2222-4222-8222-222222222222',
          reason,
          details: 'Explicación',
          accessToken: 'token',
        })
      ).toEqual({ source: 'api' });
      expect(
        JSON.parse(String(vi.mocked(fetch).mock.calls[0][1]?.body))
      ).toEqual({ reason: expected, details: 'Explicación' });
    }
  );

  it('reutiliza la clave tras un fallo de red y la cambia para otro reporte', async () => {
    const adapter = createReportAdapter();
    const operation = {
      materialId: '22222222-2222-4222-8222-222222222222',
      reason: 'spam' as const,
      accessToken: 'token',
    };
    vi.mocked(fetch).mockRejectedValueOnce(new TypeError('Failed to fetch'));
    await expect(adapter.submitReport(operation)).rejects.toThrow();
    vi.mocked(fetch).mockImplementation(
      async () =>
        new Response(
          JSON.stringify({
            id: '11111111-1111-4111-8111-111111111111',
            status: 'OPEN',
          })
        )
    );
    await adapter.submitReport(operation);
    await adapter.submitReport({ ...operation, reason: 'copyright' });
    const keys = vi
      .mocked(fetch)
      .mock.calls.map(([, init]) =>
        new Headers(init?.headers).get('Idempotency-Key')
      );
    expect(keys[0]).toMatch(
      /^[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/i
    );
    expect(keys[1]).toBe(keys[0]);
    expect(keys[2]).not.toBe(keys[0]);
  });
});
