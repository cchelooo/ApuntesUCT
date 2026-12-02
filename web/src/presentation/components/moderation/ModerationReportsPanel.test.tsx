import {
  onlineManager,
  QueryClient,
  QueryClientProvider,
} from '@tanstack/react-query';
import { act, render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ModerationReportsPanel } from './ModerationReportsPanel';

const reportId = '11111111-1111-4111-8111-111111111111';
const materialId = '22222222-2222-4222-8222-222222222222';
const userId = '33333333-3333-4333-8333-333333333333';
const updatedAt = '2026-11-18T10:00:00.000Z';
const report = {
  id: reportId,
  materialId,
  userId,
  reason: 'BROKEN_RESOURCE',
  details: 'El enlace no abre.',
  status: 'OPEN',
  resolutionNote: null,
  createdAt: updatedAt,
  updatedAt,
};
const fetchMock = vi.fn();

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function mount(
  role = 'MODERATOR',
  mountedUserId = '44444444-4444-4444-8444-444444444444'
) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={queryClient}>
      <ModerationReportsPanel
        accessToken="moderator-token"
        role={role}
        userId={mountedUserId}
      />
    </QueryClientProvider>
  );
}

describe('ModerationReportsPanel', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockReset();
    fetchMock.mockResolvedValue(
      json({ items: [report], page: 1, pageSize: 20, total: 1 })
    );
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
  });

  it('consulta reportes y los resuelve solo tras respuesta confirmada', async () => {
    const user = userEvent.setup();
    let resolveUpdate!: (response: Response) => void;
    let updatedReport = report;
    fetchMock.mockImplementation(
      (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(String(input));
        if (init?.method === 'PATCH') {
          return new Promise<Response>((resolve) => {
            resolveUpdate = resolve;
          });
        }
        if (url.pathname.endsWith('/moderation/reports')) {
          return Promise.resolve(
            json({ items: [updatedReport], page: 1, pageSize: 20, total: 1 })
          );
        }
        return Promise.resolve(json({}));
      }
    );

    mount();
    expect(await screen.findByText('Estado: Abierto')).toBeInTheDocument();
    expect(screen.getByText('El enlace no abre.')).toBeInTheDocument();

    await user.type(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Enlace comprobado y reparado.'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    await waitFor(() => expect(resolveUpdate).toBeTypeOf('function'));
    expect(screen.getByText('Estado: Abierto')).toBeInTheDocument();
    expect(screen.queryByText('Reporte resuelto.')).not.toBeInTheDocument();

    const [url, init] = fetchMock.mock.calls.find(
      ([, options]) => options?.method === 'PATCH'
    )!;
    expect(url).toBe(
      `https://gateway.test/api/v1/quality/moderation/reports/${reportId}`
    );
    expect(init?.headers).toEqual(
      expect.objectContaining({
        Authorization: 'Bearer moderator-token',
        'Idempotency-Key': expect.stringMatching(
          /^[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/i
        ),
      })
    );
    expect(JSON.parse(String(init?.body))).toEqual({
      status: 'RESOLVED',
      expectedUpdatedAt: updatedAt,
      resolutionNote: 'Enlace comprobado y reparado.',
    });

    updatedReport = {
      ...report,
      status: 'RESOLVED',
      resolutionNote: 'Enlace comprobado y reparado.',
      updatedAt: '2026-11-18T10:05:00.000Z',
    };
    resolveUpdate(json(updatedReport));

    expect(await screen.findByText('Reporte resuelto.')).toBeInTheDocument();
    expect(await screen.findByText('Estado: Resuelto')).toBeInTheDocument();
  });

  it('no permite cerrar un reporte sin nota de resolución', async () => {
    mount();
    await screen.findByText('Estado: Abierto');
    expect(
      screen.getByRole('button', { name: 'Resolver reporte' })
    ).toBeDisabled();
    expect(
      screen.getByRole('button', { name: 'Descartar reporte' })
    ).toBeDisabled();
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('permite marcar en revisión sin una nota terminal', async () => {
    const user = userEvent.setup();
    fetchMock.mockImplementation(
      (_input: RequestInfo | URL, init?: RequestInit) =>
        init?.method === 'PATCH'
          ? Promise.resolve(json({ ...report, status: 'IN_REVIEW' }))
          : Promise.resolve(
              json({ items: [report], page: 1, pageSize: 20, total: 1 })
            )
    );
    mount();

    await user.click(
      await screen.findByRole('button', { name: 'Marcar en revisión' })
    );

    expect(
      await screen.findByText('Reporte marcado en revisión.')
    ).toBeInTheDocument();
    const [, init] = fetchMock.mock.calls.find(
      ([, options]) => options?.method === 'PATCH'
    )!;
    expect(JSON.parse(String(init?.body))).toEqual({
      status: 'IN_REVIEW',
      expectedUpdatedAt: updatedAt,
    });
  });

  it('refresca tras un 409 y exige una nueva decisión con el estado vigente', async () => {
    const user = userEvent.setup();
    const currentUpdatedAt = '2026-11-18T10:05:00.000Z';
    let currentReport = report;
    const updates: Array<{ body: Record<string, unknown>; key: string }> = [];
    fetchMock.mockImplementation(
      (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(String(input));
        if (init?.method === 'PATCH') {
          updates.push({
            body: JSON.parse(String(init.body)),
            key: new Headers(init.headers).get('Idempotency-Key') ?? '',
          });
          if (updates.length === 1) {
            currentReport = {
              ...currentReport,
              status: 'IN_REVIEW',
              updatedAt: currentUpdatedAt,
            };
            return Promise.resolve(json({ message: 'Conflict' }, 409));
          }
          currentReport = {
            ...currentReport,
            status: 'RESOLVED',
            resolutionNote: 'Revisado con los datos actuales.',
            updatedAt: '2026-11-18T10:10:00.000Z',
          };
          return Promise.resolve(json(currentReport));
        }
        if (url.pathname.endsWith('/moderation/reports')) {
          return Promise.resolve(
            json({ items: [currentReport], page: 1, pageSize: 20, total: 1 })
          );
        }
        return Promise.resolve(json({}));
      }
    );
    mount();

    await screen.findByText('Estado: Abierto');
    await user.selectOptions(
      screen.getByRole('combobox', { name: 'Filtrar reportes por estado' }),
      'ALL'
    );
    await screen.findByText('Estado: Abierto');
    await user.type(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Nota escrita con el estado anterior.'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'El reporte cambió mientras lo revisabas'
    );
    expect(await screen.findByText('Estado: En revisión')).toBeInTheDocument();
    expect(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      })
    ).toHaveValue('');
    expect(
      screen.queryByRole('button', { name: 'Marcar en revisión' })
    ).not.toBeInTheDocument();
    expect(updates).toHaveLength(1);

    await user.type(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Nota redactada tras revisar el estado actualizado.'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    expect(await screen.findByText('Estado: Resuelto')).toBeInTheDocument();
    expect(updates).toHaveLength(2);
    expect(updates[0].body.expectedUpdatedAt).toBe(updatedAt);
    expect(updates[1].body.expectedUpdatedAt).toBe(currentUpdatedAt);
    expect(updates[1].key).not.toBe(updates[0].key);
    expect(
      fetchMock.mock.calls.filter(([input, init]) => {
        return (
          init?.method !== 'PATCH' &&
          new URL(String(input)).pathname.endsWith('/moderation/reports')
        );
      }).length
    ).toBeGreaterThan(2);
  });

  it('oculta el panel y no consulta a STUDENT', () => {
    mount('STUDENT');
    expect(
      screen.queryByRole('region', { name: 'Reportes de la comunidad' })
    ).not.toBeInTheDocument();
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('no muestra controles para tramitar un reporte propio', async () => {
    mount('ADMIN', userId);

    await screen.findByText('Estado: Abierto');
    expect(
      screen.getByText('No puedes tramitar un reporte presentado por ti.')
    ).toBeInTheDocument();
    expect(
      screen.queryByRole('button', { name: 'Resolver reporte' })
    ).not.toBeInTheDocument();
  });

  it('aplica el filtro de estado al consultar reportes', async () => {
    const user = userEvent.setup();
    mount();

    await screen.findByText('Estado: Abierto');
    await user.selectOptions(
      screen.getByRole('combobox', { name: 'Filtrar reportes por estado' }),
      'IN_REVIEW'
    );

    await waitFor(() =>
      expect(fetchMock).toHaveBeenCalledWith(
        'https://gateway.test/api/v1/quality/moderation/reports?page=1&pageSize=20&status=IN_REVIEW',
        expect.objectContaining({
          headers: { Authorization: 'Bearer moderator-token' },
        })
      )
    );
  });

  it('retrocede desde la página 2 cuando se resuelve su último reporte', async () => {
    const user = userEvent.setup();
    const firstPageReports = Array.from({ length: 20 }, (_, index) => ({
      ...report,
      id: `page-one-report-${index + 1}`,
      details: `Reporte ${index + 1} de la primera página.`,
    }));
    const lastPageReport = {
      ...report,
      id: 'last-report-on-page-two',
      details: 'Último reporte de la segunda página.',
    };
    let resolved = false;
    fetchMock.mockImplementation(
      (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(String(input));
        if (init?.method === 'PATCH') {
          resolved = true;
          return Promise.resolve(
            json({
              ...lastPageReport,
              status: 'RESOLVED',
              resolutionNote: 'Reporte verificado.',
              updatedAt: '2026-11-18T10:05:00.000Z',
            })
          );
        }
        if (url.pathname.endsWith('/moderation/reports')) {
          const requestedPage = Number(url.searchParams.get('page'));
          return Promise.resolve(
            json({
              items:
                requestedPage === 1
                  ? firstPageReports
                  : resolved
                    ? []
                    : [lastPageReport],
              page: requestedPage,
              pageSize: 20,
              total: resolved ? 20 : 21,
            })
          );
        }
        return Promise.resolve(json({}));
      }
    );
    mount();

    await screen.findByText('Reporte 1 de la primera página.');
    await user.click(screen.getByRole('button', { name: 'Siguiente' }));
    expect(await screen.findByText('Página 2')).toBeInTheDocument();
    await screen.findByText('Último reporte de la segunda página.');
    await user.type(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Reporte verificado.'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    expect(await screen.findByText('Página 1')).toBeInTheDocument();
    expect(
      await screen.findByText('Reporte 1 de la primera página.')
    ).toBeInTheDocument();
    expect(
      screen.queryByText('No hay reportes para este filtro.')
    ).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Siguiente' })).toBeDisabled();
  });

  it.each([
    [401, 'Tu sesión expiró o no es válida'],
    [403, 'No tienes permisos administrativos'],
  ])('muestra el error de autorización %s', async (status, message) => {
    fetchMock.mockResolvedValue(json({ message: 'No autorizado' }, status));
    mount();
    expect(await screen.findByRole('alert')).toHaveTextContent(message);
    expect(
      screen.getByRole('button', { name: 'Reintentar reportes' })
    ).toBeEnabled();
  });

  it('explica el fallo de red al consultar reportes', async () => {
    fetchMock.mockRejectedValue(new TypeError('Failed to fetch'));
    mount();
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No se pudo conectar con Quality Service.'
    );
  });

  it('no encola la resolución offline y requiere un nuevo clic al reconectar', async () => {
    const user = userEvent.setup();
    let currentReport = report;
    fetchMock.mockImplementation(
      (_input: RequestInfo | URL, init?: RequestInit) => {
        if (init?.method === 'PATCH') {
          currentReport = {
            ...report,
            status: 'RESOLVED',
            resolutionNote: 'Enlace comprobado.',
            updatedAt: '2026-11-18T10:05:00.000Z',
          };
          return Promise.resolve(json(currentReport));
        }
        return Promise.resolve(
          json({
            items: [currentReport],
            page: 1,
            pageSize: 20,
            total: 1,
          })
        );
      }
    );
    mount();

    await screen.findByText('Estado: Abierto');
    await user.type(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Enlace comprobado.'
    );

    try {
      act(() => onlineManager.setOnline(false));
      await user.click(
        screen.getByRole('button', { name: 'Resolver reporte' })
      );

      expect(await screen.findByRole('alert')).toHaveTextContent(
        'No se pudo conectar con Quality Service.'
      );
      expect(
        fetchMock.mock.calls.filter(([, init]) => init?.method === 'PATCH')
      ).toHaveLength(0);
      expect(screen.getByText('Estado: Abierto')).toBeInTheDocument();
      expect(screen.queryByText('Reporte resuelto.')).not.toBeInTheDocument();

      await act(async () => {
        onlineManager.setOnline(true);
        await new Promise((resolve) => setTimeout(resolve, 25));
      });
      expect(
        fetchMock.mock.calls.filter(([, init]) => init?.method === 'PATCH')
      ).toHaveLength(0);
      expect(screen.getByText('Estado: Abierto')).toBeInTheDocument();

      await user.click(
        screen.getByRole('button', { name: 'Resolver reporte' })
      );
      expect(await screen.findByText('Reporte resuelto.')).toBeInTheDocument();
      expect(await screen.findByText('Estado: Resuelto')).toBeInTheDocument();
      expect(
        fetchMock.mock.calls.filter(([, init]) => init?.method === 'PATCH')
      ).toHaveLength(1);
    } finally {
      onlineManager.setOnline(true);
    }
  });

  it('no reintenta automáticamente tras un error de transporte', async () => {
    const user = userEvent.setup();
    let failPatch = true;
    let currentReport = report;
    fetchMock.mockImplementation(
      (_input: RequestInfo | URL, init?: RequestInit) => {
        if (init?.method === 'PATCH') {
          if (failPatch)
            return Promise.reject(new TypeError('Failed to fetch'));
          currentReport = {
            ...report,
            status: 'RESOLVED',
            resolutionNote: 'Enlace comprobado.',
            updatedAt: '2026-11-18T10:05:00.000Z',
          };
          return Promise.resolve(json(currentReport));
        }
        return Promise.resolve(
          json({
            items: [currentReport],
            page: 1,
            pageSize: 20,
            total: 1,
          })
        );
      }
    );
    mount();

    await screen.findByText('Estado: Abierto');
    await user.type(
      screen.getByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Enlace comprobado.'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No se pudo conectar con Quality Service.'
    );
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'PATCH')
    ).toHaveLength(1);
    expect(screen.getByText('Estado: Abierto')).toBeInTheDocument();
    expect(screen.queryByText('Reporte resuelto.')).not.toBeInTheDocument();

    await act(async () => {
      onlineManager.setOnline(false);
      onlineManager.setOnline(true);
      await new Promise((resolve) => setTimeout(resolve, 25));
    });
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'PATCH')
    ).toHaveLength(1);

    failPatch = false;
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));
    expect(await screen.findByText('Reporte resuelto.')).toBeInTheDocument();
    expect(await screen.findByText('Estado: Resuelto')).toBeInTheDocument();
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'PATCH')
    ).toHaveLength(2);
  });

  it('no cambia el estado ni confirma éxito cuando la resolución responde 403', async () => {
    const user = userEvent.setup();
    fetchMock.mockImplementation(
      (_input: RequestInfo | URL, init?: RequestInit) =>
        init?.method === 'PATCH'
          ? Promise.resolve(json({ message: 'Forbidden' }, 403))
          : Promise.resolve(
              json({ items: [report], page: 1, pageSize: 20, total: 1 })
            )
    );
    mount();

    await user.type(
      await screen.findByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Motivo'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No tienes permisos administrativos'
    );
    expect(screen.getByText('Estado: Abierto')).toBeInTheDocument();
    expect(screen.queryByText('Reporte resuelto.')).not.toBeInTheDocument();
  });

  it('no cambia el estado ni confirma éxito cuando falla la red al resolver', async () => {
    const user = userEvent.setup();
    fetchMock.mockImplementation(
      (_input: RequestInfo | URL, init?: RequestInit) =>
        init?.method === 'PATCH'
          ? Promise.reject(new TypeError('Failed to fetch'))
          : Promise.resolve(
              json({ items: [report], page: 1, pageSize: 20, total: 1 })
            )
    );
    mount();

    await user.type(
      await screen.findByRole('textbox', {
        name: 'Nota de resolución (obligatoria para cerrar)',
      }),
      'Motivo'
    );
    await user.click(screen.getByRole('button', { name: 'Resolver reporte' }));

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No se pudo conectar con Quality Service.'
    );
    expect(screen.getByText('Estado: Abierto')).toBeInTheDocument();
    expect(screen.queryByText('Reporte resuelto.')).not.toBeInTheDocument();
  });
});
