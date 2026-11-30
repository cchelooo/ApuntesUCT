import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { SessionContext } from '../../application/auth/session';
import { ModerationPage } from './ModerationPage';

const materialId = '11111111-1111-4111-8111-111111111111';
const fetchMock = vi.fn();
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
function mount(role: 'STUDENT' | 'MODERATOR' | 'ADMIN' = 'ADMIN') {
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
              active: true,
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
  vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

it('impide consultar y moderar a STUDENT', async () => {
  mount('STUDENT');
  expect(screen.getByRole('alert')).toHaveTextContent(
    'Solo usuarios MODERATOR o ADMIN'
  );
  expect(
    screen.queryByRole('button', { name: 'Aprobar' })
  ).not.toBeInTheDocument();
  expect(fetchMock).not.toHaveBeenCalled();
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
    fetchMock.mockImplementation((_url, init) =>
      init?.method === 'POST'
        ? new Promise<Response>((resolve) => {
            finish = resolve;
          })
        : Promise.resolve(
            json({
              items: [
                {
                  id: materialId,
                  title: 'Material pendiente',
                  revision: 7,
                  status: 'PENDING_REVIEW',
                },
              ],
              total: 1,
            })
          )
    );
    mount('MODERATOR');
    expect(screen.getByRole('status')).toHaveTextContent('Cargando materiales');
    await screen.findByText('Material pendiente');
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
        result: { status: action === 'APPROVE' ? 'PUBLISHED' : 'REJECTED' },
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
    fetchMock.mockImplementation((_url, init) =>
      Promise.resolve(
        init?.method === 'POST'
          ? json({}, 403)
          : json({
              items: [
                {
                  id: materialId,
                  title: 'Material pendiente',
                  revision: 3,
                  status: 'PENDING_REVIEW',
                },
              ],
              total: 1,
            })
      )
    );
    mount();
    await screen.findByText('Material pendiente');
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
