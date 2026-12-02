import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  downloadModerationVersion,
  fetchModerationMaterial,
  fetchModerationOperation,
  fetchModerationQueue,
  ModerationRequestError,
  submitModerationDecision,
  previewModerationVersion,
} from './moderationApi';

const materialId = '00000001-1111-4111-8111-111111111111';
const version = {
  id: '00000004-1111-4111-8111-111111111111',
  versionNumber: 1,
  originalFilename: 'apuntes.pdf',
  mimeType: 'application/pdf',
  fileSize: '2048',
  createdAt: '2026-01-01T10:00:00Z',
};
const material = {
  id: materialId,
  uploaderId: '00000005-1111-4111-8111-111111111111',
  title: 'Apuntes',
  description: null,
  materialType: 'DOCUMENT',
  externalLink: null,
  status: 'PENDING_REVIEW',
  verified: false,
  revision: 4,
  currentVersionId: version.id,
  versions: [version],
  createdAt: '2026-01-01T10:00:00Z',
  updatedAt: '2026-01-01T10:00:00Z',
};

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
          result: {
            materialId,
            status: 'REJECTED',
            verified: false,
            revision: 5,
          },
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

  it.each([
    ['VERIFY', 'PUBLISHED', true, undefined],
    ['REVOKE_VERIFICATION', 'PUBLISHED', false, 'Información desactualizada'],
    ['RETIRE', 'RETIRED', false, 'Incumple las normas'],
  ] as const)(
    'confirma la acción administrativa %s solo con el resultado esperado',
    async (action, status, verified, reason) => {
      vi.mocked(window.fetch).mockResolvedValueOnce({
        ok: true,
        status: 200,
        json: () =>
          Promise.resolve({
            id: '00000009-1111-4111-8111-111111111111',
            state: 'APPLIED',
            result: {
              materialId,
              status,
              verified,
              revision: 5,
            },
            failure: null,
          }),
      } as unknown as Response);

      const decision = {
        materialId,
        action,
        ...(reason ? { reason } : {}),
        expectedRevision: 4,
        accessToken: 'session-token',
        role: 'ADMIN',
        idempotencyKey: '00000008-1111-4111-8111-111111111111',
      };
      await expect(submitModerationDecision(decision)).resolves.toMatchObject({
        state: 'APPLIED',
        result: { status, verified, revision: 5 },
      });

      const [, init] = vi.mocked(window.fetch).mock.calls[0];
      expect(JSON.parse(String(init?.body))).toEqual({
        action,
        expectedRevision: 4,
        ...(reason ? { reason } : {}),
      });
    }
  );

  it('exige motivo para revocar verificación antes de llamar al servicio', async () => {
    await expect(
      submitModerationDecision({
        materialId,
        action: 'REVOKE_VERIFICATION',
        expectedRevision: 4,
        accessToken: 'session-token',
        role: 'ADMIN',
        idempotencyKey: '00000008-1111-4111-8111-111111111111',
      })
    ).rejects.toMatchObject({ status: 400 });
    expect(window.fetch).not.toHaveBeenCalled();
  });

  it('consulta el estado de una operación con bearer y valida su resultado', async () => {
    vi.mocked(window.fetch)
      .mockResolvedValueOnce({
        ok: true,
        json: () =>
          Promise.resolve({
            id: '00000006-1111-4111-8111-111111111111',
            materialId,
            actorId: '00000005-1111-4111-8111-111111111111',
            action: 'APPROVE',
            reason: null,
            expectedRevision: 4,
            state: 'PENDING_APPLICATION',
            result: null,
            failure: null,
            createdAt: '2026-01-01T10:00:00Z',
            updatedAt: '2026-01-01T10:00:00Z',
          }),
      } as unknown as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: () =>
          Promise.resolve({
            id: '00000006-1111-4111-8111-111111111111',
            materialId,
            actorId: '00000005-1111-4111-8111-111111111111',
            action: 'APPROVE',
            reason: null,
            expectedRevision: 4,
            state: 'APPLIED',
            result: {
              materialId,
              status: 'PUBLISHED',
              verified: false,
              revision: 5,
            },
            failure: null,
            createdAt: '2026-01-01T10:00:00Z',
            updatedAt: '2026-01-01T10:00:01Z',
          }),
      } as unknown as Response);

    const request = {
      operationId: '00000006-1111-4111-8111-111111111111',
      materialId,
      action: 'APPROVE' as const,
      accessToken: 'session-token',
      role: 'MODERATOR',
    };
    expect(await fetchModerationOperation(request)).toMatchObject({
      operationId: request.operationId,
      state: 'PENDING_APPLICATION',
      result: null,
    });
    expect(await fetchModerationOperation(request)).toMatchObject({
      operationId: request.operationId,
      state: 'APPLIED',
      result: { status: 'PUBLISHED' },
    });
    expect(vi.mocked(window.fetch).mock.calls[0][0]).toBe(
      `https://gateway.test/api/v1/quality/moderation/operations/${request.operationId}`
    );
    expect(vi.mocked(window.fetch).mock.calls[0][1]?.headers).toEqual({
      Authorization: 'Bearer session-token',
    });
  });

  it('consulta la cola y el detalle usando los DTO privados de moderación', async () => {
    vi.mocked(window.fetch)
      .mockResolvedValueOnce({
        ok: true,
        json: () =>
          Promise.resolve({
            items: [material],
            page: 1,
            pageSize: 20,
            total: 1,
          }),
      } as unknown as Response)
      .mockResolvedValueOnce({
        ok: true,
        json: () => Promise.resolve(material),
      } as unknown as Response);

    const queue = await fetchModerationQueue('session-token', 'ADMIN', 1);
    const detail = await fetchModerationMaterial(
      'session-token',
      'ADMIN',
      materialId
    );

    expect(queue.items).toEqual([material]);
    expect(detail.versions).toEqual([version]);
    expect(vi.mocked(window.fetch).mock.calls[0][0]).toContain(
      '/quality/moderation/materials?page=1&pageSize=20&status=PENDING_REVIEW'
    );
    expect(vi.mocked(window.fetch).mock.calls[1][0]).toBe(
      `https://gateway.test/api/v1/quality/moderation/materials/${materialId}`
    );
    expect(vi.mocked(window.fetch).mock.calls[1][1]?.headers).toEqual({
      Authorization: 'Bearer session-token',
    });
  });

  it('consulta la cola de publicaciones para gestión administrativa', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      json: () =>
        Promise.resolve({
          items: [{ ...material, status: 'PUBLISHED' }],
          page: 1,
          pageSize: 20,
          total: 1,
        }),
    } as unknown as Response);

    await expect(
      fetchModerationQueue('session-token', 'ADMIN', 1, undefined, 'PUBLISHED')
    ).resolves.toMatchObject({
      items: [{ status: 'PUBLISHED' }],
    });
    expect(vi.mocked(window.fetch).mock.calls[0][0]).toContain(
      'status=PUBLISHED'
    );
  });

  it('descarga una versión con autorización y la ruta privada de moderación', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      headers: new Headers({
        'Content-Disposition': 'attachment; filename="revisado.pdf"',
      }),
      blob: () => Promise.resolve(new Blob(['private material'])),
    } as Response);

    const file = await downloadModerationVersion(
      'session-token',
      'MODERATOR',
      materialId,
      version
    );

    expect(file.filename).toBe('revisado.pdf');
    expect(file.blob).toBeInstanceOf(Blob);
    expect(vi.mocked(window.fetch).mock.calls[0][0]).toBe(
      `https://gateway.test/api/v1/quality/moderation/materials/${materialId}/versions/${version.id}/download`
    );
    expect(vi.mocked(window.fetch).mock.calls[0][1]?.headers).toEqual({
      Authorization: 'Bearer session-token',
    });
  });

  it('bloquea detail y descarga si el rol no está autorizado', async () => {
    await expect(
      fetchModerationQueue('session-token', 'STUDENT', 1)
    ).rejects.toMatchObject({ status: 403 });
    await expect(
      fetchModerationMaterial('session-token', 'STUDENT', materialId)
    ).rejects.toMatchObject({ status: 403 });
    await expect(
      downloadModerationVersion('session-token', 'STUDENT', materialId, version)
    ).rejects.toMatchObject({ status: 403 });
    expect(window.fetch).not.toHaveBeenCalled();
  });

  it('rechaza receipts terminales que contradicen la acción solicitada', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: () =>
        Promise.resolve({
          id: '00000003-1111-4111-8111-111111111111',
          state: 'APPLIED',
          result: {
            materialId,
            status: 'REJECTED',
            verified: false,
            revision: 5,
          },
          failure: null,
        }),
    } as unknown as Response);

    await expect(
      submitModerationDecision({
        materialId,
        action: 'APPROVE',
        expectedRevision: 4,
        accessToken: 'session-token',
        role: 'ADMIN',
        idempotencyKey: '00000008-1111-4111-8111-111111111111',
      })
    ).rejects.toMatchObject({ status: 502 });
  });

  it.each(['MODERATOR', 'ADMIN'])(
    'permite previsualizar un PDF con el rol %s',
    async (role) => {
      const pdf = new Blob(['%PDF-1.7'], {
        type: 'application/pdf',
      });

      const controller = new AbortController();

      vi.mocked(window.fetch).mockResolvedValueOnce({
        ok: true,
        status: 200,
        blob: async () => pdf,
      } as Response);

      const result = await previewModerationVersion(
        'session-token',
        role,
        materialId,
        version,
        controller.signal
      );

      expect(result).toBe(pdf);

      expect(window.fetch).toHaveBeenCalledWith(
        `https://gateway.test/api/v1/materials/admin/${materialId}/preview?versionId=${version.id}`,
        {
          method: 'GET',
          headers: {
            Authorization: 'Bearer session-token',
            Accept: 'application/pdf',
          },
          cache: 'no-store',
          signal: controller.signal,
        }
      );
    }
  );

  it('impide previsualizar archivos a un estudiante', async () => {
    await expect(
      previewModerationVersion('session-token', 'STUDENT', materialId, version)
    ).rejects.toMatchObject({ status: 403 });

    expect(window.fetch).not.toHaveBeenCalled();
  });

  it('rechaza una sesión sin token', async () => {
    await expect(
      previewModerationVersion('', 'MODERATOR', materialId, version)
    ).rejects.toMatchObject({ status: 401 });

    expect(window.fetch).not.toHaveBeenCalled();
  });

  it.each([401, 403, 404, 500])(
    'maneja correctamente el error HTTP %i',
    async (status) => {
      vi.mocked(window.fetch).mockResolvedValueOnce({
        ok: false,
        status,
        json: async () => ({}),
      } as Response);

      await expect(
        previewModerationVersion(
          'session-token',
          'MODERATOR',
          materialId,
          version
        )
      ).rejects.toMatchObject({ status });
    }
  );

  it('no solicita la previsualización de archivos que no son PDF', async () => {
    await expect(
      previewModerationVersion('session-token', 'MODERATOR', materialId, {
        ...version,
        mimeType: 'image/png',
      })
    ).rejects.toMatchObject({ status: 415 });

    expect(window.fetch).not.toHaveBeenCalled();
  });

  it('rechaza respuestas que no contienen un PDF', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      status: 200,
      blob: async () =>
        new Blob(['invalid content'], {
          type: 'text/html',
        }),
    } as Response);

    await expect(
      previewModerationVersion(
        'session-token',
        'MODERATOR',
        materialId,
        version
      )
    ).rejects.toMatchObject({ status: 502 });
  });
});

describe('Errores contractuales de moderación', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it.each([
    [401, 'UNAUTHENTICATED', 'Vuelve a iniciar sesión'],
    [403, 'FORBIDDEN', 'permisos administrativos'],
    [403, 'SELF_REVIEW_FORBIDDEN', 'tus propios materiales'],
    [404, 'NOT_FOUND', 'ya no está disponible'],
    [409, 'STALE_REVISION', 'Actualiza el detalle'],
    [409, 'INVALID_TRANSITION', 'ya no admite esta decisión'],
    [409, 'IDEMPOTENCY_CONFLICT', 'decisión anterior'],
  ])(
    'traduce HTTP %s / %s en todas las operaciones',
    async (status, code, message) => {
      vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
      const fetch = vi.fn(
        async () =>
          new Response(JSON.stringify({ code }), { status: Number(status) })
      );
      vi.stubGlobal('fetch', fetch);
      const requests = [
        () => fetchModerationQueue('token', 'ADMIN', 1),
        () => fetchModerationMaterial('token', 'ADMIN', materialId),
        () => downloadModerationVersion('token', 'ADMIN', materialId, version),
        () =>
          submitModerationDecision({
            materialId,
            action: 'APPROVE',
            expectedRevision: 4,
            accessToken: 'token',
            role: 'ADMIN',
            idempotencyKey: 'key',
          }),
        () =>
          fetchModerationOperation({
            operationId: 'operation',
            materialId,
            action: 'APPROVE',
            accessToken: 'token',
            role: 'ADMIN',
          }),
      ];
      for (const request of requests) {
        await expect(request()).rejects.toMatchObject({
          status,
          code,
          message: expect.stringContaining(String(message)),
        });
      }
      expect(fetch).toHaveBeenCalledTimes(5);
      expect(
        fetch.mock.calls.every(([url]: unknown[]) =>
          String(url).startsWith(
            'https://gateway.test/api/v1/quality/moderation/'
          )
        )
      ).toBe(true);
    }
  );

  it.each([
    '',
    '<html>Gateway unavailable</html>',
    '{"message":["No autorizado"]}',
  ])('conserva HTTP 401 aunque el cuerpo no sea ErrorDto: %s', async (body) => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(body, { status: 401 }))
    );
    await expect(
      fetchModerationQueue('token', 'ADMIN', 1)
    ).rejects.toMatchObject({
      status: 401,
      message: expect.stringContaining('Vuelve a iniciar sesión'),
    });
  });
});
