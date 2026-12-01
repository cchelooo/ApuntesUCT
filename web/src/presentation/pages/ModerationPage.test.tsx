import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { SessionContext } from '../../application/auth/session';
import { ModerationPage } from './ModerationPage';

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

it('actualiza la cola tras una decisión aplicada y conserva su confirmación', async () => {
  let queueCalls = 0;
  fetchMock.mockImplementation((input, init) => {
    if (init?.method === 'POST') {
      return Promise.resolve(
        json({
          id: '33333333-3333-4333-8333-333333333333',
          state: 'APPLIED',
          result: {
            materialId,
            status: 'PUBLISHED',
            verified: false,
            revision: 8,
          },
          failure: null,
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
    await screen.findByText('Material aprobado y retirado de los pendientes.')
  ).toBeInTheDocument();
  expect(
    screen.queryByRole('button', { name: 'Aprobar' })
  ).not.toBeInTheDocument();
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
    let finish!: (response: Response) => void;
    fetchMock.mockImplementation((input, init) =>
      init?.method === 'POST'
        ? new Promise<Response>((resolve) => {
            finish = resolve;
          })
        : Promise.resolve(
            String(input).endsWith(`/materials/${materialId}`)
              ? json(pendingMaterial)
              : json({
                  items: [pendingMaterial],
                  page: 1,
                  pageSize: 20,
                  total: 1,
                })
          )
    );
    mount('MODERATOR');
    expect(screen.getByRole('status')).toHaveTextContent('Cargando materiales');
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
      screen.getByRole('button', { name: 'Procesando...' })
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
    finish(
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
    await screen.findByText(/seguirá pendiente/);
    expect(
      screen.queryByText(/Material (aprobado|rechazado)\./)
    ).not.toBeInTheDocument();
    // Replaying the same decision preserves its key and accepts a terminal receipt.
    await userEvent.click(
      screen.getByRole('button', {
        name: action === 'APPROVE' ? 'Aprobar' : 'Rechazar',
      })
    );
    const writes = fetchMock.mock.calls.filter(
      ([, options]) => options?.method === 'POST'
    );
    expect(writes[1][1].headers['Idempotency-Key']).toBe(
      init.headers['Idempotency-Key']
    );
    finish(
      json({
        id: '33333333-3333-4333-8333-333333333333',
        state: 'APPLIED',
        result: {
          materialId,
          status: action === 'APPROVE' ? 'PUBLISHED' : 'REJECTED',
          verified: false,
          revision: 8,
        },
        failure: null,
      })
    );
    expect(
      await screen.findByText(
        action === 'APPROVE' ? 'Material aprobado.' : 'Material rechazado.'
      )
    ).toBeInTheDocument();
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
