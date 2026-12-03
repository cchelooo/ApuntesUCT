import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fetchModerationReports, updateModerationReport } from './reportApi';

const reportId = '11111111-1111-4111-8111-111111111111';
const updatedAt = '2026-11-18T10:00:00.000Z';
const report = {
  id: reportId,
  materialId: '22222222-2222-4222-8222-222222222222',
  userId: '33333333-3333-4333-8333-333333333333',
  reason: 'BROKEN_RESOURCE',
  details: 'El enlace no abre.',
  status: 'OPEN',
  resolutionNote: null,
  createdAt: updatedAt,
  updatedAt,
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('Moderation reports API contract', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    vi.stubGlobal('fetch', vi.fn());
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
  });

  it('consulta reportes filtrados con autorización y valida la página', async () => {
    vi.mocked(fetch).mockResolvedValue(
      json({ items: [report], page: 2, pageSize: 20, total: 21 })
    );

    await expect(
      fetchModerationReports('moderator-token', 'MODERATOR', 2, 'OPEN')
    ).resolves.toEqual({
      items: [report],
      page: 2,
      pageSize: 20,
      total: 21,
    });

    const [url, init] = vi.mocked(fetch).mock.calls[0];
    expect(url).toBe(
      'https://gateway.test/api/v1/quality/moderation/reports?page=2&pageSize=20&status=OPEN'
    );
    expect(init?.headers).toEqual({
      Authorization: 'Bearer moderator-token',
    });
  });

  it('actualiza el reporte con nota, control de concurrencia e idempotencia', async () => {
    vi.mocked(fetch).mockResolvedValue(
      json({
        ...report,
        status: 'RESOLVED',
        resolutionNote: 'Enlace comprobado y reparado.',
        updatedAt: '2026-11-18T10:05:00.000Z',
      })
    );

    await expect(
      updateModerationReport({
        reportId,
        status: 'RESOLVED',
        expectedUpdatedAt: updatedAt,
        resolutionNote: '  Enlace comprobado y reparado.  ',
        accessToken: 'admin-token',
        role: 'ADMIN',
        idempotencyKey: '44444444-4444-4444-8444-444444444444',
      })
    ).resolves.toMatchObject({
      id: reportId,
      status: 'RESOLVED',
      resolutionNote: 'Enlace comprobado y reparado.',
    });

    const [url, init] = vi.mocked(fetch).mock.calls[0];
    expect(url).toBe(
      `https://gateway.test/api/v1/quality/moderation/reports/${reportId}`
    );
    expect(init?.method).toBe('PATCH');
    expect(init?.headers).toEqual({
      Authorization: 'Bearer admin-token',
      'Content-Type': 'application/json',
      'Idempotency-Key': '44444444-4444-4444-8444-444444444444',
    });
    expect(JSON.parse(String(init?.body))).toEqual({
      status: 'RESOLVED',
      expectedUpdatedAt: updatedAt,
      resolutionNote: 'Enlace comprobado y reparado.',
    });
  });

  it.each(['RESOLVED', 'DISMISSED'] as const)(
    'exige nota para el estado %s antes de llamar al servicio',
    async (status) => {
      await expect(
        updateModerationReport({
          reportId,
          status,
          expectedUpdatedAt: updatedAt,
          accessToken: 'admin-token',
          role: 'ADMIN',
          idempotencyKey: '44444444-4444-4444-8444-444444444444',
        })
      ).rejects.toMatchObject({
        status: 400,
        message: 'Indica una nota de resolución para cerrar el reporte.',
      });
      expect(fetch).not.toHaveBeenCalled();
    }
  );

  it('permite marcar en revisión sin nota de cierre', async () => {
    vi.mocked(fetch).mockResolvedValue(
      json({ ...report, status: 'IN_REVIEW' })
    );

    await expect(
      updateModerationReport({
        reportId,
        status: 'IN_REVIEW',
        expectedUpdatedAt: updatedAt,
        accessToken: 'admin-token',
        role: 'MODERATOR',
        idempotencyKey: '44444444-4444-4444-8444-444444444444',
      })
    ).resolves.toMatchObject({ status: 'IN_REVIEW' });

    expect(JSON.parse(String(vi.mocked(fetch).mock.calls[0][1]?.body))).toEqual(
      { status: 'IN_REVIEW', expectedUpdatedAt: updatedAt }
    );
  });

  it.each([
    [401, 'Tu sesión expiró o no es válida'],
    [403, 'No tienes permisos administrativos'],
  ])(
    'expone el error HTTP %s sin confirmar la actualización',
    async (status, message) => {
      vi.mocked(fetch).mockResolvedValue(json({ message: 'denied' }, status));

      await expect(
        updateModerationReport({
          reportId,
          status: 'IN_REVIEW',
          expectedUpdatedAt: updatedAt,
          accessToken: 'admin-token',
          role: 'ADMIN',
          idempotencyKey: '44444444-4444-4444-8444-444444444444',
        })
      ).rejects.toMatchObject({
        status,
        message: expect.stringContaining(message),
      });
    }
  );

  it('rechaza una respuesta 200 que no confirma el estado solicitado', async () => {
    vi.mocked(fetch).mockResolvedValue(json(report));

    await expect(
      updateModerationReport({
        reportId,
        status: 'RESOLVED',
        expectedUpdatedAt: updatedAt,
        resolutionNote: 'Resuelto',
        accessToken: 'admin-token',
        role: 'ADMIN',
        idempotencyKey: '44444444-4444-4444-8444-444444444444',
      })
    ).rejects.toMatchObject({ status: 502 });
  });

  it('bloquea a STUDENT y las sesiones vacías antes de hacer fetch', async () => {
    await expect(
      fetchModerationReports('student-token', 'STUDENT')
    ).rejects.toMatchObject({ status: 403 });
    await expect(fetchModerationReports('', 'ADMIN')).rejects.toMatchObject({
      status: 401,
    });
    expect(fetch).not.toHaveBeenCalled();
  });
});
