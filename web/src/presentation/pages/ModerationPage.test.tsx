import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { SessionContext } from '../../application/auth/session';
import { ModerationPage } from './ModerationPage';

vi.mock('../../infrastructure/quality/reportApi', async (importOriginal) => {
  const actual =
    await importOriginal<
      typeof import('../../infrastructure/quality/reportApi')
    >();
  return {
    ...actual,
    fetchModerationReports: vi.fn(async () => ({
      items: [],
      page: 1,
      pageSize: 20,
      total: 0,
    })),
  };
});

const materialId = '11111111-1111-4111-8111-111111111111';
const versionId = '44444444-4444-4444-8444-444444444444';
const pendingMaterial = {
  id: materialId,
  uploaderId: '22222222-2222-4222-8222-222222222222',
  title: 'Material pendiente',
  description: 'Apuntes de cálculo.',
  materialType: 'DOCUMENT',
  externalLink: null,
  status: 'PENDING_REVIEW',
  verified: false,
  revision: 7,
  currentVersionId: versionId,
  versions: [
    {
      id: versionId,
      versionNumber: 1,
      originalFilename: 'calculo.pdf',
      mimeType: 'application/pdf',
      fileSize: '1024',
      createdAt: '2026-01-03T10:00:00Z',
    },
  ],
  createdAt: '2026-01-03T10:00:00Z',
  updatedAt: '2026-01-03T10:00:00Z',
};
const fetchMock = vi.fn();
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
function mount(
  role: 'STUDENT' | 'MODERATOR' | 'ADMIN' = 'ADMIN',
  active = true
) {
  return render(
    <QueryClientProvider
      client={
        new QueryClient({ defaultOptions: { queries: { retry: false } } })
      }
    >
      <SessionContext.Provider
        value={{
          session: {
            accessToken: 'admin-token',
            tokenType: 'Bearer',
            expiresIn: 3600,
            user: {
              id: '22222222-2222-4222-8222-222222222222',
              name: 'Moderadora',
              email: 'mod@uct.cl',
              role,
              active,
            },
          },
          logout: vi.fn(),
          startSession: vi.fn(),
          notice: '',
        }}
      >
        <ModerationPage />
      </SessionContext.Provider>
    </QueryClientProvider>
  );
}
beforeEach(() => {
  vi.stubGlobal('fetch', fetchMock);
  fetchMock.mockReset();
  fetchMock.mockImplementation((input, init) => {
    const url = String(input);
    if (url.includes('/quality/moderation/reports')) {
      return Promise.resolve(
        json({ items: [], page: 1, pageSize: 20, total: 0 })
      );
    }
    if (init?.method === 'POST') {
      return Promise.resolve(json({}, 500));
    }
    if (url.endsWith('/download')) {
      return Promise.resolve(
        new Response('private file', {
          status: 200,
          headers: {
            'Content-Disposition': 'attachment; filename="calculo.pdf"',
          },
        })
      );
    }
    if (url.endsWith(`/materials/${materialId}`)) {
      return Promise.resolve(json(pendingMaterial));
    }
    return Promise.resolve(
      json({ items: [pendingMaterial], page: 1, pageSize: 20, total: 1 })
    );
  });
  vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

it.each([false, true])(
  'recupera la operación al volver al material (seguimiento detenido: %s)',
  async (paused) => {
    const user = userEvent.setup();
    const other = {
      ...pendingMaterial,
      id: '55555555-5555-4555-8555-555555555555',
      title: 'Otro material',
    };
    const operationId = '33333333-3333-4333-8333-333333333333';
    let returning = false;
    let applied = false;
    let finish!: (response: Response) => void;
    const operationBody = {
      id: operationId,
      materialId,
      actorId: pendingMaterial.uploaderId,
      action: 'APPROVE',
      reason: null,
      expectedRevision: 7,
      createdAt: pendingMaterial.createdAt,
      updatedAt: pendingMaterial.updatedAt,
      state: 'PENDING_APPLICATION',
      result: null,
      failure: null,
    };
    fetchMock.mockImplementation((input, init) => {
      const url = String(input);
      if (init?.method === 'POST')
        return Promise.resolve(json(operationBody, 202));
      if (url.endsWith(`/operations/${operationId}`)) {
        if (returning)
          return new Promise<Response>((resolve) => {
            finish = resolve;
          });
        return Promise.resolve(json(operationBody));
      }
      if (url.endsWith(`/materials/${materialId}`))
        return Promise.resolve(json(pendingMaterial));
      if (url.endsWith(`/materials/${other.id}`))
        return Promise.resolve(json(other));
      return Promise.resolve(
        json({
          items: applied ? [other] : [pendingMaterial, other],
          page: 1,
          pageSize: 20,
          total: applied ? 1 : 2,
        })
      );
    });
    mount();
    await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
    await screen.findByText('Seguimiento de la decisión en curso.');
    if (paused)
      await user.click(
        screen.getByRole('button', { name: 'Detener seguimiento' })
      );
    await user.click(screen.getByRole('button', { name: /Otro material/ }));
    await screen.findByRole('button', { name: 'Aprobar' });
    returning = true;
    await user.click(
      screen.getByRole('button', { name: /Material pendiente/ })
    );
    expect(
      await screen.findByRole('button', { name: 'Decisión en curso...' })
    ).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
    if (paused) {
      expect(finish).toBeUndefined();
      await user.click(
        screen.getByRole('button', { name: 'Reanudar seguimiento' })
      );
    }
    await waitFor(() => expect(finish).toBeTypeOf('function'));
    applied = true;
    finish(
      json({
        ...operationBody,
        state: 'APPLIED',
        result: {
          materialId,
          status: 'PUBLISHED',
          verified: false,
          revision: 8,
        },
      })
    );
    await screen.findByText('Material aprobado y retirado de los pendientes.');
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST')
    ).toHaveLength(1);
  }
);

it('impide consultar y moderar a STUDENT', async () => {
  mount('STUDENT');
  expect(screen.getByRole('alert')).toHaveTextContent(
    'Solo usuarios activos con rol MODERATOR o ADMIN'
  );
  expect(
    screen.queryByRole('button', { name: 'Aprobar' })
  ).not.toBeInTheDocument();
  expect(fetchMock).not.toHaveBeenCalled();
});

it('impide consultar a usuarios con rol permitido pero sesión inactiva', () => {
  mount('MODERATOR', false);
  expect(screen.getByRole('alert')).toHaveTextContent('usuarios activos');
  expect(fetchMock).not.toHaveBeenCalled();
});

it('presenta detalles y permite descargar por el endpoint privado de Quality', async () => {
  window.URL.createObjectURL = vi.fn(() => 'blob:moderation');
  window.URL.revokeObjectURL = vi.fn();
  mount('MODERATOR');

  expect(await screen.findByText('Apuntes de cálculo.')).toBeInTheDocument();
  await userEvent.click(
    screen.getByRole('button', { name: 'Descargar calculo.pdf' })
  );

  const [url, init] = fetchMock.mock.calls.find(([value]) =>
    String(value).endsWith('/download')
  )!;
  expect(url).toBe(
    `https://gateway.test/api/v1/quality/moderation/materials/${materialId}/versions/${versionId}/download`
  );
  expect(init.headers.Authorization).toBe('Bearer admin-token');
  expect(window.URL.createObjectURL).toHaveBeenCalled();
});

it('muestra la lista vacía devuelta por Quality', async () => {
  fetchMock.mockImplementation(() =>
    Promise.resolve(json({ items: [], page: 1, pageSize: 20, total: 0 }))
  );
  mount();
  expect(
    await screen.findByText('No hay materiales pendientes de revisión.')
  ).toBeInTheDocument();
  expect(
    screen.queryByRole('button', { name: 'Aprobar' })
  ).not.toBeInTheDocument();
});

it('permite verificar un material publicado desde la cola correspondiente', async () => {
  const user = userEvent.setup();
  let resolveDecision!: (response: Response) => void;
  const publishedMaterial = {
    ...pendingMaterial,
    title: 'Material publicado',
    status: 'PUBLISHED',
  };
  let verified = false;
  fetchMock.mockImplementation((input, init) => {
    const url = String(input);
    if (url.includes('/quality/moderation/reports')) {
      return Promise.resolve(
        json({ items: [], page: 1, pageSize: 20, total: 0 })
      );
    }
    if (init?.method === 'POST') {
      return new Promise<Response>((resolve) => {
        resolveDecision = resolve;
      });
    }
    if (url.endsWith(`/materials/${materialId}`)) {
      return Promise.resolve(
        json({
          ...publishedMaterial,
          verified,
          revision: verified ? 8 : 7,
        })
      );
    }
    if (url.includes('status=PUBLISHED')) {
      return Promise.resolve(
        json({
          items: [
            {
              ...publishedMaterial,
              verified,
              revision: verified ? 8 : 7,
            },
          ],
          page: 1,
          pageSize: 20,
          total: 1,
        })
      );
    }
    return Promise.resolve(
      json({ items: [pendingMaterial], page: 1, pageSize: 20, total: 1 })
    );
  });
  mount('MODERATOR');

  await user.selectOptions(
    screen.getByRole('combobox', { name: 'Estado de materiales para moderar' }),
    'PUBLISHED'
  );
  expect(
    await screen.findByRole('button', { name: /Material publicado/ })
  ).toBeInTheDocument();
  await user.click(screen.getByRole('button', { name: 'Verificar material' }));
  expect(screen.getByRole('alertdialog')).toBeInTheDocument();
  expect(
    fetchMock.mock.calls.some(([, options]) => options?.method === 'POST')
  ).toBe(false);

  await user.click(
    screen.getByRole('button', { name: 'Confirmar verificación' })
  );
  await waitFor(() => expect(resolveDecision).toBeTypeOf('function'));
  expect(screen.queryByText('Material verificado.')).not.toBeInTheDocument();

  const [url, init] = fetchMock.mock.calls.find(
    ([, options]) => options?.method === 'POST'
  )!;
  expect(url).toBe(
    `https://gateway.test/api/v1/quality/moderation/materials/${materialId}/decisions`
  );
  expect(JSON.parse(String(init?.body))).toEqual({
    action: 'VERIFY',
    expectedRevision: 7,
  });
  verified = true;
  resolveDecision(
    json({
      id: '33333333-3333-4333-8333-333333333333',
      state: 'APPLIED',
      result: {
        materialId,
        status: 'PUBLISHED',
        verified: true,
        revision: 8,
      },
      failure: null,
    })
  );

  expect(await screen.findByText('Material verificado.')).toBeInTheDocument();
  expect(await screen.findByText(/PUBLISHED · revisión 8/)).toBeInTheDocument();
});

it('actualiza la cola tras una decisión aplicada y conserva su confirmación', async () => {
  let queueCalls = 0;
  let operationCalls = 0;
  fetchMock.mockImplementation((input, init) => {
    if (init?.method === 'POST') {
      return Promise.resolve(
        json(
          {
            id: '33333333-3333-4333-8333-333333333333',
            state: 'PENDING_APPLICATION',
            result: null,
            failure: null,
          },
          202
        )
      );
    }
    if (
      String(input).endsWith('/operations/33333333-3333-4333-8333-333333333333')
    ) {
      operationCalls += 1;
      return Promise.resolve(
        json({
          id: '33333333-3333-4333-8333-333333333333',
          materialId,
          actorId: '22222222-2222-4222-8222-222222222222',
          action: 'APPROVE',
          reason: null,
          expectedRevision: 7,
          state: operationCalls === 1 ? 'PENDING_APPLICATION' : 'APPLIED',
          result:
            operationCalls === 1
              ? null
              : {
                  materialId,
                  status: 'PUBLISHED',
                  verified: false,
                  revision: 8,
                },
          failure: null,
          createdAt: '2026-01-03T10:00:00Z',
          updatedAt: '2026-01-03T10:00:00Z',
        })
      );
    }
    if (String(input).endsWith(`/materials/${materialId}`)) {
      return Promise.resolve(json(pendingMaterial));
    }
    queueCalls += 1;
    return Promise.resolve(
      json({
        items: queueCalls === 1 ? [pendingMaterial] : [],
        page: 1,
        pageSize: 20,
        total: queueCalls === 1 ? 1 : 0,
      })
    );
  });
  mount('ADMIN');

  await userEvent.click(await screen.findByRole('button', { name: 'Aprobar' }));

  expect(
    await screen.findByText(
      'Material aprobado y retirado de los pendientes.',
      {},
      { timeout: 5000 }
    )
  ).toBeInTheDocument();
  expect(operationCalls).toBe(2);
  expect(
    screen.queryByRole('button', { name: 'Aprobar' })
  ).not.toBeInTheDocument();
});

it.each([403, 'network'] as const)(
  'bloquea las acciones ante error de recarga del detalle (%s) hasta recuperar',
  async (failure) => {
    let detailCalls = 0;
    fetchMock.mockImplementation((input, init) => {
      const url = String(input);
      if (init?.method === 'POST') return Promise.resolve(json({}, 500));
      if (url.endsWith(`/materials/${materialId}`)) {
        detailCalls += 1;
        if (detailCalls === 2) {
          return failure === 'network'
            ? Promise.reject(new TypeError('Fallo de red'))
            : Promise.resolve(json({}, 403));
        }
        return Promise.resolve(json(pendingMaterial));
      }
      if (url.endsWith('/download')) {
        return Promise.resolve(
          new Response('private file', {
            status: 200,
            headers: {
              'Content-Disposition': 'attachment; filename="calculo.pdf"',
            },
          })
        );
      }
      return Promise.resolve(
        json({ items: [pendingMaterial], page: 1, pageSize: 20, total: 1 })
      );
    });
    mount('MODERATOR');

    await screen.findByRole('button', { name: 'Aprobar' });
    await userEvent.click(
      screen.getByRole('button', { name: 'Actualizar detalle' })
    );

    expect(await screen.findByRole('alert')).toHaveTextContent(
      failure === 'network'
        ? 'No se pudo conectar con el servicio de moderación'
        : 'No tienes permisos administrativos'
    );
    expect(
      screen.getByRole('button', { name: 'Reintentar detalle' })
    ).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Aprobar' })).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
    expect(
      screen.getByRole('button', { name: 'Descargar calculo.pdf' })
    ).toBeDisabled();

    await userEvent.click(
      screen.getByRole('button', { name: 'Reintentar detalle' })
    );
    await screen.findByRole('button', { name: 'Actualizar detalle' });
    expect(screen.getByRole('button', { name: 'Aprobar' })).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeEnabled();
    expect(
      screen.getByRole('button', { name: 'Descargar calculo.pdf' })
    ).toBeEnabled();
  }
);

it('mantiene bloqueadas las acciones si el reintento del detalle vuelve a responder 403', async () => {
  let detailCalls = 0;
  fetchMock.mockImplementation((input) => {
    const url = String(input);
    if (url.endsWith(`/materials/${materialId}`)) {
      detailCalls += 1;
      return Promise.resolve(
        detailCalls === 1 ? json(pendingMaterial) : json({}, 403)
      );
    }
    return Promise.resolve(
      json({ items: [pendingMaterial], page: 1, pageSize: 20, total: 1 })
    );
  });
  mount('ADMIN');

  await screen.findByRole('button', { name: 'Aprobar' });
  await userEvent.click(
    screen.getByRole('button', { name: 'Actualizar detalle' })
  );
  await screen.findByRole('button', { name: 'Reintentar detalle' });
  await userEvent.click(
    screen.getByRole('button', { name: 'Reintentar detalle' })
  );

  expect(await screen.findByRole('alert')).toHaveTextContent(
    'No tienes permisos administrativos'
  );
  expect(screen.getByRole('button', { name: 'Aprobar' })).toBeDisabled();
  expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
  expect(
    screen.getByRole('button', { name: 'Descargar calculo.pdf' })
  ).toBeDisabled();
  expect(
    screen.queryByText(/Material (aprobado|rechazado)\./)
  ).not.toBeInTheDocument();
  expect(fetchMock.mock.calls.some(([, init]) => init?.method === 'POST')).toBe(
    false
  );
});

it.each([403, 500])(
  'muestra error HTTP %s de la cola sin acciones',
  async (status) => {
    fetchMock.mockResolvedValue(json({}, status));
    mount();
    await screen.findByRole('alert');
    expect(
      screen.queryByRole('button', { name: 'Aprobar' })
    ).not.toBeInTheDocument();
  }
);

it.each(['APPROVE', 'REJECT'] as const)(
  'envía %s con revisión del backend, muestra carga y distingue 202 de aplicado',
  async (action) => {
    let operationCalls = 0;
    const operationId = '33333333-3333-4333-8333-333333333333';
    const operationResponse = () => {
      operationCalls += 1;
      return json({
        id: operationId,
        materialId,
        actorId: '22222222-2222-4222-8222-222222222222',
        action,
        reason: action === 'REJECT' ? 'Contenido incorrecto' : null,
        expectedRevision: 7,
        state: operationCalls === 1 ? 'PENDING_APPLICATION' : 'APPLIED',
        result:
          operationCalls === 1
            ? null
            : {
                materialId,
                status: action === 'APPROVE' ? 'PUBLISHED' : 'REJECTED',
                verified: false,
                revision: 8,
              },
        failure: null,
        createdAt: '2026-01-03T10:00:00Z',
        updatedAt: '2026-01-03T10:00:00Z',
      });
    };
    fetchMock.mockImplementation((input, init) =>
      init?.method === 'POST'
        ? Promise.resolve(
            json(
              {
                id: operationId,
                state: 'PENDING_APPLICATION',
                result: null,
                failure: null,
              },
              202
            )
          )
        : Promise.resolve(
            String(input).endsWith(`/materials/${materialId}`)
              ? json(pendingMaterial)
              : String(input).endsWith(`/operations/${operationId}`)
                ? operationResponse()
                : json({
                    items: [pendingMaterial],
                    page: 1,
                    pageSize: 20,
                    total: 1,
                  })
          )
    );
    mount('MODERATOR');
    expect(
      screen.getByText('Cargando materiales pendientes…')
    ).toBeInTheDocument();
    await screen.findByRole('region', {
      name: 'Detalle del material pendiente',
    });
    if (action === 'REJECT')
      await userEvent.type(
        screen.getByLabelText('Motivo del rechazo'),
        'Contenido incorrecto'
      );
    await userEvent.click(
      screen.getByRole('button', {
        name: action === 'APPROVE' ? 'Aprobar' : 'Rechazar',
      })
    );
    expect(
      screen.getByRole('button', { name: 'Decisión en curso...' })
    ).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
    const [url, init] = fetchMock.mock.calls.find(
      ([, options]) => options?.method === 'POST'
    )!;
    expect(url).toBe(
      `https://gateway.test/api/v1/quality/moderation/materials/${materialId}/decisions`
    );
    expect(init.headers.Authorization).toBe('Bearer admin-token');
    expect(init.headers['Idempotency-Key']).toMatch(
      /^[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/i
    );
    expect(JSON.parse(init.body)).toEqual({
      action,
      expectedRevision: 7,
      ...(action === 'REJECT' ? { reason: 'Contenido incorrecto' } : {}),
    });
    await screen.findByText(/Seguimiento de la decisión en curso/);
    expect(
      screen.queryByText(/Material (aprobado|rechazado)\./)
    ).not.toBeInTheDocument();
    expect(
      await screen.findByText(
        action === 'APPROVE' ? 'Material aprobado.' : 'Material rechazado.',
        {},
        { timeout: 5000 }
      )
    ).toBeInTheDocument();
    expect(operationCalls).toBe(2);
    expect(
      fetchMock.mock.calls.filter(([, options]) => options?.method === 'POST')
    ).toHaveLength(1);
  }
);

it.each(['APPROVE', 'REJECT'] as const)(
  'no confirma %s ante 403 o fallo del servicio y conserva clave al reintentar',
  async (action) => {
    fetchMock.mockImplementation((input, init) =>
      Promise.resolve(
        init?.method === 'POST'
          ? json({}, 403)
          : String(input).endsWith(`/materials/${materialId}`)
            ? json(pendingMaterial)
            : json({
                items: [pendingMaterial],
                page: 1,
                pageSize: 20,
                total: 1,
              })
      )
    );
    mount();
    await screen.findByRole('region', {
      name: 'Detalle del material pendiente',
    });
    if (action === 'REJECT')
      await userEvent.type(
        screen.getByLabelText('Motivo del rechazo'),
        'Motivo'
      );
    const button = screen.getByRole('button', {
      name: action === 'APPROVE' ? 'Aprobar' : 'Rechazar',
    });
    await userEvent.click(button);
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No tienes permisos administrativos'
    );
    fetchMock.mockResolvedValue(json({}, 500));
    await userEvent.click(button);
    expect(await screen.findByRole('alert')).toHaveTextContent('HTTP 500');
    expect(
      screen.queryByText(/Material (aprobado|rechazado)\./)
    ).not.toBeInTheDocument();
    const writes = fetchMock.mock.calls.filter(
      ([, options]) => options?.method === 'POST'
    );
    expect(writes[0][1].headers['Idempotency-Key']).toBe(
      writes[1][1].headers['Idempotency-Key']
    );
  }
);

it.each(['APPROVE', 'REJECT'] as const)(
  'vuelve a la página anterior al %s el último pendiente de la última página',
  async (action) => {
    let applied = false;
    const first = {
      ...pendingMaterial,
      id: '55555555-5555-4555-8555-555555555555',
      title: 'Primera página',
    };
    fetchMock.mockImplementation(async (input, init) => {
      const url = new URL(String(input));
      if (init?.method === 'POST') {
        applied = true;
        return json({
          id: 'operation',
          state: 'APPLIED',
          result: {
            materialId,
            status: action === 'APPROVE' ? 'PUBLISHED' : 'REJECTED',
            verified: false,
            revision: 8,
          },
          failure: null,
        });
      }
      if (url.pathname.endsWith(`/materials/${materialId}`))
        return json(pendingMaterial);
      if (url.pathname.endsWith(`/materials/${first.id}`)) return json(first);
      const page = Number(url.searchParams.get('page'));
      return json({
        items: page === 1 ? [first] : applied ? [] : [pendingMaterial],
        page,
        pageSize: 20,
        total: applied ? 20 : 21,
      });
    });
    mount();
    const user = userEvent.setup();
    await screen.findByRole('button', { name: 'Aprobar' });
    await user.click(
      within(
        screen.getByRole('navigation', { name: 'Páginas de moderación' })
      ).getByRole('button', { name: 'Siguiente' })
    );
    await screen.findByRole('heading', { name: 'Material pendiente' });
    expect(screen.getByText('Página 2')).toBeInTheDocument();
    if (action === 'REJECT')
      await user.type(
        screen.getByLabelText('Motivo del rechazo'),
        'Contenido incorrecto'
      );
    await user.click(
      screen.getByRole('button', {
        name: action === 'APPROVE' ? 'Aprobar' : 'Rechazar',
      })
    );
    await within(
      screen.getByRole('navigation', { name: 'Páginas de moderación' })
    ).findByText('Página 1');
    await screen.findByRole('heading', { name: 'Primera página' });
    expect(
      within(
        screen.getByRole('navigation', { name: 'Páginas de moderación' })
      ).getByRole('button', { name: 'Siguiente' })
    ).toBeDisabled();
    expect(
      fetchMock.mock.calls.filter(([url]) => String(url).includes('page=1&'))
    ).toHaveLength(2);
    expect(
      fetchMock.mock.calls.every(([url]) =>
        String(url).includes('/quality/moderation/')
      )
    ).toBe(true);
  }
);

it('bloquea decisiones si otro moderador ya publicó el material', async () => {
  const original = fetchMock.getMockImplementation()!;
  fetchMock.mockImplementation((input, init) =>
    String(input).endsWith(`/materials/${materialId}`)
      ? Promise.resolve(
          json({ ...pendingMaterial, status: 'PUBLISHED', revision: 8 })
        )
      : original(input, init)
  );
  mount();
  expect(
    await screen.findByRole('button', { name: 'Verificar material' })
  ).toBeDisabled();
  expect(
    screen.getByRole('button', { name: 'Retirar material' })
  ).toBeDisabled();
});

it.each([
  [401, 'UNAUTHENTICATED', 'Vuelve a iniciar sesión'],
  [403, 'SELF_REVIEW_FORBIDDEN', 'tus propios materiales'],
  [404, 'NOT_FOUND', 'ya no está disponible'],
  [409, 'STALE_REVISION', 'Actualiza el detalle'],
])(
  'no confirma decisiones rechazadas con HTTP %s',
  async (status, code, message) => {
    const original = fetchMock.getMockImplementation()!;
    fetchMock.mockImplementation((input, init) =>
      init?.method === 'POST'
        ? Promise.resolve(json({ code }, Number(status)))
        : original(input, init)
    );
    mount();
    await userEvent.click(
      await screen.findByRole('button', { name: 'Aprobar' })
    );
    expect(await screen.findByRole('alert')).toHaveTextContent(String(message));
    expect(screen.queryByText(/Material aprobado/)).not.toBeInTheDocument();
    expect(
      screen.getByRole('heading', { name: 'Material pendiente' })
    ).toBeInTheDocument();
  }
);

it.each(['direct', 'tracked'] as const)(
  'permite moderar una revisión reabierta después de APPLIED (%s)',
  async (mode) => {
    let revision = 7;
    const operationId = '33333333-3333-4333-8333-333333333333';
    const receipt = (state: string) => ({
      id: operationId,
      materialId,
      actorId: pendingMaterial.uploaderId,
      action: 'APPROVE',
      expectedRevision: 7,
      reason: null,
      createdAt: pendingMaterial.createdAt,
      updatedAt: pendingMaterial.updatedAt,
      state,
      failure: null,
      result:
        state === 'APPLIED'
          ? { materialId, status: 'PUBLISHED', verified: false, revision: 8 }
          : null,
    });
    fetchMock.mockImplementation(async (input, init) => {
      const url = String(input);
      if (init?.method === 'POST') {
        if (JSON.parse(init.body).expectedRevision === 10) return json({}, 409);
        return mode === 'direct'
          ? json(receipt('APPLIED'))
          : json(receipt('PENDING_APPLICATION'), 202);
      }
      if (url.includes('/operations/')) return json(receipt('APPLIED'));
      if (url.endsWith(`/materials/${materialId}`))
        return json({ ...pendingMaterial, revision });
      return json({
        items: [pendingMaterial],
        page: 1,
        pageSize: 20,
        total: 1,
      });
    });
    mount();
    const user = userEvent.setup();
    await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
    await screen.findByText('Material aprobado.');
    expect(screen.getByRole('button', { name: 'Aprobar' })).toBeDisabled();
    const oldOperationReads = fetchMock.mock.calls.filter(([url]) =>
      String(url).includes('/operations/')
    ).length;
    // APPROVE (8), RETIRE (9), REOPEN (10): mismo ID, nueva revisión pendiente.
    revision = 10;
    await user.click(
      screen.getByRole('button', { name: 'Actualizar detalle' })
    );
    await waitFor(() =>
      expect(screen.getByRole('button', { name: 'Aprobar' })).toBeEnabled()
    );
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeEnabled();
    expect(screen.queryByText('Material aprobado.')).not.toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: 'Aprobar' }));
    await screen.findByText(/El material cambió desde/);
    const writes = fetchMock.mock.calls.filter(
      ([, init]) => init?.method === 'POST'
    );
    expect(writes).toHaveLength(2);
    expect(JSON.parse(writes[1][1].body).expectedRevision).toBe(10);
    expect(writes[1][1].headers['Idempotency-Key']).not.toBe(
      writes[0][1].headers['Idempotency-Key']
    );
    expect(
      fetchMock.mock.calls.filter(([url]) =>
        String(url).includes('/operations/')
      )
    ).toHaveLength(oldOperationReads);
  }
);

it.each(['PUBLISHED', 'PENDING_REVIEW'] as const)(
  'mantiene el operationId al actualizar el detalle a otra revisión (%s)',
  async (status) => {
    let refreshed = false;
    let finished = false;
    let operationReads = 0;
    const operationId = '33333333-3333-4333-8333-333333333333';
    const operation = {
      id: operationId,
      materialId,
      actorId: pendingMaterial.uploaderId,
      action: 'APPROVE',
      expectedRevision: 7,
      reason: null,
      createdAt: pendingMaterial.createdAt,
      updatedAt: pendingMaterial.updatedAt,
      state: 'PENDING_APPLICATION',
      result: null,
      failure: null,
    };
    fetchMock.mockImplementation(async (input, init) => {
      const url = String(input);
      if (init?.method === 'POST') return json(operation, 202);
      if (url.endsWith(`/operations/${operationId}`)) {
        operationReads++;
        if (!refreshed) return json(operation);
        finished = true;
        return json({
          ...operation,
          state: 'APPLIED',
          result: {
            materialId,
            status: 'PUBLISHED',
            revision: 8,
            verified: false,
          },
        });
      }
      if (url.endsWith(`/materials/${materialId}`))
        return json(
          refreshed
            ? {
                ...pendingMaterial,
                status,
                revision: status === 'PUBLISHED' ? 8 : 10,
              }
            : pendingMaterial
        );
      return json({
        items:
          finished && status === 'PUBLISHED'
            ? []
            : [
                refreshed
                  ? { ...pendingMaterial, revision: 10 }
                  : pendingMaterial,
              ],
        page: 1,
        pageSize: 20,
        total: finished && status === 'PUBLISHED' ? 0 : 1,
      });
    });
    mount();
    const user = userEvent.setup();
    await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
    await waitFor(() => expect(operationReads).toBe(1));
    refreshed = true;
    await user.click(
      screen.getByRole('button', { name: 'Actualizar detalle' })
    );
    if (status === 'PUBLISHED') {
      await screen.findByText(
        'Material aprobado y retirado de los pendientes.',
        {},
        { timeout: 5000 }
      );
      await screen.findByText('No hay materiales pendientes de revisión.');
    } else {
      await waitFor(() => expect(finished).toBe(true), { timeout: 5000 });
      await waitFor(() =>
        expect(screen.getByRole('button', { name: 'Aprobar' })).toBeEnabled()
      );
      expect(screen.getByRole('button', { name: 'Rechazar' })).toBeEnabled();
    }
    expect(operationReads).toBeGreaterThanOrEqual(2);
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST')
    ).toHaveLength(1);
  }
);
it.each([false, true])(
  'conserva el POST al cambiar de material antes del 202 (respuesta en B: %s)',
  async (respondInOther) => {
    const user = userEvent.setup();
    const other = {
      ...pendingMaterial,
      id: '55555555-5555-4555-8555-555555555555',
      title: 'Otro material',
    };
    const operationId = '33333333-3333-4333-8333-333333333333';
    const operation = {
      id: operationId,
      materialId,
      actorId: pendingMaterial.uploaderId,
      action: 'APPROVE',
      reason: null,
      expectedRevision: 7,
      createdAt: pendingMaterial.createdAt,
      updatedAt: pendingMaterial.updatedAt,
      state: 'PENDING_APPLICATION',
      result: null,
      failure: null,
    };
    let resolvePost!: (response: Response) => void;
    const posts = () =>
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST');
    fetchMock.mockImplementation((input, init) => {
      const url = String(input);
      if (init?.method === 'POST') {
        return new Promise<Response>((resolve) => {
          resolvePost = resolve;
        });
      }
      if (url.endsWith(`/operations/${operationId}`))
        return Promise.resolve(json(operation));
      if (url.endsWith(`/materials/${materialId}`))
        return Promise.resolve(json(pendingMaterial));
      if (url.endsWith(`/materials/${other.id}`))
        return Promise.resolve(json(other));
      return Promise.resolve(
        json({
          items: [pendingMaterial, other],
          page: 1,
          pageSize: 20,
          total: 2,
        })
      );
    });
    mount();
    await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
    await waitFor(() => expect(posts()).toHaveLength(1));
    const key = posts()[0][1].headers['Idempotency-Key'];
    await user.click(screen.getByRole('button', { name: /Otro material/ }));
    expect(
      await screen.findByRole('button', { name: 'Aprobar' })
    ).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeEnabled();
    if (respondInOther) {
      resolvePost(json(operation, 202));
      await screen.findByText('Seguimiento de la decisión en curso.');
    }
    await user.click(
      screen.getByRole('button', { name: /Material pendiente/ })
    );
    const blocked = await screen.findByRole('button', {
      name: respondInOther ? 'Decisión en curso...' : 'Procesando...',
    });
    expect(blocked).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
    await user.click(blocked);
    await user.click(screen.getByRole('button', { name: 'Rechazar' }));
    expect(posts()).toHaveLength(1);
    if (!respondInOther) resolvePost(json(operation, 202));
    expect(
      await screen.findByRole('button', { name: 'Decisión en curso...' })
    ).toBeDisabled();
    await screen.findByText('Seguimiento de la decisión en curso.');
    expect(posts()).toHaveLength(1);
    expect(posts()[0][1].headers['Idempotency-Key']).toBe(key);
  }
);

it('conserva la clave de una decisión fallida al cambiar de material y reintentar', async () => {
  const user = userEvent.setup();
  const other = {
    ...pendingMaterial,
    id: '55555555-5555-4555-8555-555555555555',
    title: 'Otro material',
  };
  fetchMock.mockImplementation(async (input, init) => {
    const url = String(input);
    if (init?.method === 'POST') return json({}, 500);
    if (url.endsWith(`/materials/${materialId}`)) return json(pendingMaterial);
    if (url.endsWith(`/materials/${other.id}`)) return json(other);
    return json({
      items: [pendingMaterial, other],
      page: 1,
      pageSize: 20,
      total: 2,
    });
  });
  mount();
  await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
  await screen.findByText(/HTTP 500/);
  await user.click(screen.getByRole('button', { name: /Otro material/ }));
  await screen.findByRole('heading', { name: 'Otro material' });
  await user.click(screen.getByRole('button', { name: /Material pendiente/ }));
  await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
  await screen.findByText(/HTTP 500/);
  const writes = fetchMock.mock.calls.filter(
    ([, init]) => init?.method === 'POST'
  );
  expect(writes).toHaveLength(2);
  expect(writes[1][1].headers['Idempotency-Key']).toBe(
    writes[0][1].headers['Idempotency-Key']
  );
});

it('identifica y permite descartar un FAILED antiguo antes de aprobar la nueva revisión', async () => {
  const user = userEvent.setup();
  const operationId = '33333333-3333-4333-8333-333333333333';
  const other = {
    ...pendingMaterial,
    id: '55555555-5555-4555-8555-555555555555',
    title: 'Otro material',
  };
  let revision = 7;
  let resolveOld!: (response: Response) => void;
  const operation = {
    id: operationId,
    materialId,
    actorId: pendingMaterial.uploaderId,
    action: 'APPROVE',
    reason: null,
    expectedRevision: 7,
    createdAt: pendingMaterial.createdAt,
    updatedAt: pendingMaterial.updatedAt,
    state: 'PENDING_APPLICATION',
    result: null,
    failure: null,
  };
  fetchMock.mockImplementation(async (input, init) => {
    const url = String(input);
    if (init?.method === 'POST') {
      if (JSON.parse(init.body).expectedRevision === 7)
        return json(operation, 202);
      return json({
        ...operation,
        id: '66666666-6666-4666-8666-666666666666',
        expectedRevision: 10,
        state: 'APPLIED',
        result: {
          materialId,
          status: 'PUBLISHED',
          revision: 11,
          verified: false,
        },
      });
    }
    if (url.endsWith(`/operations/${operationId}`)) {
      return new Promise<Response>((resolve) => {
        resolveOld = resolve;
      });
    }
    if (url.endsWith(`/materials/${materialId}`))
      return json({ ...pendingMaterial, revision });
    if (url.endsWith(`/materials/${other.id}`)) return json(other);
    return json({
      items: [pendingMaterial, other],
      page: 1,
      pageSize: 20,
      total: 2,
    });
  });
  mount();
  await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
  await waitFor(() => expect(resolveOld).toBeTypeOf('function'));
  revision = 10;
  await user.click(screen.getByRole('button', { name: 'Actualizar detalle' }));
  await screen.findByRole('button', { name: 'Aprobar' });
  resolveOld(
    json({
      ...operation,
      state: 'FAILED',
      failure: {
        statusCode: 409,
        code: 'STALE_REVISION',
        message: 'Revisión antigua',
      },
    })
  );
  const old = await screen.findByRole('region', {
    name: 'Moderación de Material pendiente · revisión 7',
  });
  expect(await within(old).findByRole('alert')).toHaveTextContent(
    /El material cambió desde/
  );
  expect(
    within(old).getByText('Material pendiente · revisión 7')
  ).toBeInTheDocument();
  await user.click(within(old).getByRole('button', { name: 'Cerrar aviso' }));
  expect(
    screen.queryByRole('region', {
      name: 'Moderación de Material pendiente · revisión 7',
    })
  ).not.toBeInTheDocument();
  await user.click(screen.getByRole('button', { name: 'Aprobar' }));
  expect(await screen.findByText('Material aprobado.')).toBeInTheDocument();
  await user.click(screen.getByRole('button', { name: /Otro material/ }));
  expect(await screen.findByRole('button', { name: 'Aprobar' })).toBeEnabled();
  await user.click(screen.getByRole('button', { name: /Material pendiente/ }));
  expect(await screen.findByText('Material aprobado.')).toBeInTheDocument();
  expect(
    screen.queryByRole('region', {
      name: 'Moderación de Material pendiente · revisión 7',
    })
  ).not.toBeInTheDocument();
  expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  const writes = fetchMock.mock.calls.filter(
    ([, init]) => init?.method === 'POST'
  );
  expect(writes).toHaveLength(2);
  expect(JSON.parse(writes[1][1].body).expectedRevision).toBe(10);
  expect(writes[1][1].headers['Idempotency-Key']).not.toBe(
    writes[0][1].headers['Idempotency-Key']
  );
});

it('oculta automáticamente el FAILED de una revisión anterior al aprobar la nueva sin cerrar el aviso', async () => {
  const user = userEvent.setup();
  const operationId = '33333333-3333-4333-8333-333333333333';
  let revision = 7;
  let retired = false;
  let resolveOld!: (response: Response) => void;
  const operation = {
    id: operationId,
    materialId,
    actorId: pendingMaterial.uploaderId,
    action: 'APPROVE',
    reason: null,
    expectedRevision: 7,
    createdAt: pendingMaterial.createdAt,
    updatedAt: pendingMaterial.updatedAt,
    state: 'PENDING_APPLICATION',
    result: null,
    failure: null,
  };
  fetchMock.mockImplementation(async (input, init) => {
    const url = String(input);
    if (init?.method === 'POST') {
      if (JSON.parse(init.body).expectedRevision === 7)
        return json(operation, 202);
      retired = true;
      return json({
        ...operation,
        id: '66666666-6666-4666-8666-666666666666',
        expectedRevision: 10,
        state: 'APPLIED',
        result: {
          materialId,
          status: 'PUBLISHED',
          revision: 11,
          verified: false,
        },
      });
    }
    if (url.endsWith(`/operations/${operationId}`)) {
      return new Promise<Response>((resolve) => {
        resolveOld = resolve;
      });
    }
    if (url.endsWith(`/materials/${materialId}`))
      return json({ ...pendingMaterial, revision });
    return json({
      items: retired ? [] : [{ ...pendingMaterial, revision }],
      page: 1,
      pageSize: 20,
      total: retired ? 0 : 1,
    });
  });
  mount();
  await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
  await waitFor(() => expect(resolveOld).toBeTypeOf('function'));
  revision = 10;
  await user.click(screen.getByRole('button', { name: 'Actualizar detalle' }));
  await screen.findByRole('button', { name: 'Aprobar' });
  resolveOld(
    json({
      ...operation,
      state: 'FAILED',
      failure: {
        statusCode: 409,
        code: 'STALE_REVISION',
        message: 'Revisión antigua',
      },
    })
  );
  const old = await screen.findByRole('region', {
    name: 'Moderación de Material pendiente · revisión 7',
  });
  expect(await within(old).findByRole('alert')).toHaveTextContent(
    /El material cambió desde/
  );
  await user.click(screen.getByRole('button', { name: 'Aprobar' }));
  expect(
    await screen.findByText('Material aprobado y retirado de los pendientes.')
  ).toBeInTheDocument();
  expect(
    screen.queryByRole('region', {
      name: 'Moderación de Material pendiente · revisión 7',
    })
  ).not.toBeInTheDocument();
  expect(screen.queryByRole('alert')).not.toBeInTheDocument();
});

it('renueva la Idempotency-Key al reintentar en la misma revisión tras 202 terminado en FAILED', async () => {
  const user = userEvent.setup();
  let attempt = 0;
  fetchMock.mockImplementation(async (input, init) => {
    const url = String(input);
    if (init?.method === 'POST') {
      attempt += 1;
      return json(
        {
          id: `33333333-3333-4333-8333-33333333333${attempt}`,
          materialId,
          actorId: pendingMaterial.uploaderId,
          action: 'APPROVE',
          reason: null,
          expectedRevision: 7,
          createdAt: pendingMaterial.createdAt,
          updatedAt: pendingMaterial.updatedAt,
          state: 'PENDING_APPLICATION',
          result: null,
          failure: null,
        },
        202
      );
    }
    if (url.includes('/operations/')) {
      const id = url.split('/').pop()!;
      return json({
        id,
        materialId,
        actorId: pendingMaterial.uploaderId,
        action: 'APPROVE',
        reason: null,
        expectedRevision: 7,
        createdAt: pendingMaterial.createdAt,
        updatedAt: pendingMaterial.updatedAt,
        state: id.endsWith('1') ? 'FAILED' : 'APPLIED',
        result: id.endsWith('1')
          ? null
          : {
              materialId,
              status: 'PUBLISHED',
              revision: 8,
              verified: false,
            },
        failure: id.endsWith('1')
          ? {
              statusCode: 500,
              code: 'INTERNAL_ERROR',
              message: 'Error temporal',
            }
          : null,
      });
    }
    if (url.endsWith(`/materials/${materialId}`)) return json(pendingMaterial);
    return json({
      items: [pendingMaterial],
      page: 1,
      pageSize: 20,
      total: 1,
    });
  });
  mount();
  await user.click(await screen.findByRole('button', { name: 'Aprobar' }));
  expect(await screen.findByRole('alert')).toHaveTextContent(/HTTP 500/);
  await user.click(screen.getByRole('button', { name: 'Aprobar' }));
  expect(await screen.findByText('Material aprobado.')).toBeInTheDocument();
  const writes = fetchMock.mock.calls.filter(
    ([, init]) => init?.method === 'POST'
  );
  expect(writes).toHaveLength(2);
  expect(writes[1][1].headers['Idempotency-Key']).not.toBe(
    writes[0][1].headers['Idempotency-Key']
  );
});
