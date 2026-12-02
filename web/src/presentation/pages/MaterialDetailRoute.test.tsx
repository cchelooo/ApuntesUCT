import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  onlineManager,
  QueryClient,
  QueryClientProvider,
} from '@tanstack/react-query';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SessionContext } from '../../application/auth/session';
import type { LoginResponse } from '../../domain/auth/auth';
import { MaterialDetailRoute } from './MaterialDetailRoute';

const GATEWAY = 'https://gateway.test/api/v1';
const MATERIAL_ID = '11111111-1111-4111-8111-111111111111';
const AUTHOR_ID = '33333333-3333-4333-8333-333333333333';
const authorSession: LoginResponse = {
  accessToken: 'jwt-author-token',
  tokenType: 'Bearer',
  expiresIn: 3600,
  user: {
    id: AUTHOR_ID,
    name: 'Autor Material',
    email: 'autor@alu.uct.cl',
    role: 'STUDENT',
    active: true,
  },
};
const studentSession: LoginResponse = {
  ...authorSession,
  user: { ...authorSession.user, id: '44444444-4444-4444-8444-444444444444' },
};
const fetchMock = vi.fn();
const originalCreateObjectURL = URL.createObjectURL;
const originalRevokeObjectURL = URL.revokeObjectURL;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function contract(overrides: Record<string, unknown> = {}) {
  return {
    id: MATERIAL_ID,
    title: 'Certamen 1',
    description: null,
    uploaderId: '33333333-3333-4333-8333-333333333333',
    academicOfferingId: null,
    universityId: null,
    careerId: null,
    subjectId: '44444444-4444-4444-8444-444444444444',
    professorId: null,
    materialTypeId: '66666666-6666-4666-8666-666666666666',
    materialType: 'EXAM',
    academicYear: 2026,
    status: 'PUBLISHED',
    verified: false,
    externalLink: null,
    createdAt: '2026-10-01T12:00:00.000Z',
    updatedAt: '2026-10-01T12:00:00.000Z',
    currentVersion: {
      id: '22222222-2222-4222-8222-222222222222',
      versionNumber: 1,
      originalFilename: 'certamen.pdf',
      mimeType: 'application/pdf',
      fileSize: '2048',
      createdAt: '2026-10-02T12:00:00.000Z',
    },
    ...overrides,
  };
}

function qualityResponse(
  input: RequestInfo | URL,
  init?: RequestInit
): Response | null {
  const { pathname } = new URL(String(input));
  const method = (init?.method ?? 'GET').toUpperCase();

  if (pathname.endsWith('/ratings/summary') && method === 'GET') {
    return json({ materialId: MATERIAL_ID, count: 0, average: null });
  }
  if (pathname.endsWith('/ratings/me')) {
    if (method === 'GET') return json({ message: 'Sin calificación' }, 404);
    if (method === 'PUT') {
      const request = JSON.parse(String(init?.body)) as { score: number };
      return json(
        {
          id: '88888888-8888-4888-8888-888888888888',
          materialId: MATERIAL_ID,
          score: request.score,
        },
        201
      );
    }
  }
  if (pathname.endsWith('/favorites/me') && method === 'GET') {
    return json({ items: [], page: 1, pageSize: 100, total: 0 });
  }
  if (pathname.endsWith('/favorite')) {
    if (method === 'DELETE') return new Response(null, { status: 204 });
    if (method === 'PUT') {
      return json(
        {
          id: '99999999-9999-4999-8999-999999999999',
          materialId: MATERIAL_ID,
          createdAt: '2026-11-30T12:00:00.000Z',
          available: true,
        },
        201
      );
    }
  }
  return null;
}

function mockApi(detail: () => Response) {
  fetchMock.mockImplementation(
    (input: RequestInfo | URL, init?: RequestInit) => {
      const { pathname } = new URL(String(input));
      const quality = qualityResponse(input, init);
      if (quality) return Promise.resolve(quality);
      if (/\/materials\/[^/]+\/download$/.test(pathname)) {
        return Promise.resolve(
          new Response('%PDF-1.7', {
            status: 200,
            headers: { 'Content-Type': 'application/pdf' },
          })
        );
      }
      if (/\/materials\/[^/]+$/.test(pathname))
        return Promise.resolve(detail());
      return Promise.resolve(json([]));
    }
  );
}

function callsTo(suffix: RegExp): string[] {
  return fetchMock.mock.calls
    .map((call) => String(call[0]))
    .filter((url) => suffix.test(new URL(url).pathname));
}

function renderRoute(path: string, session: LoginResponse | null = null) {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={client}>
      <SessionContext.Provider
        value={{
          session,
          notice: '',
          startSession: vi.fn(),
          logout: vi.fn(),
        }}
      >
        <MemoryRouter initialEntries={[path]}>
          <Routes>
            <Route
              path="/material/:materialId"
              element={<MaterialDetailRoute />}
            />
            <Route path="/catalog" element={<p>Catálogo</p>} />
          </Routes>
        </MemoryRouter>
      </SessionContext.Provider>
    </QueryClientProvider>
  );
}

describe('MaterialDetailRoute', () => {
  beforeEach(() => {
    fetchMock.mockReset();
    vi.stubGlobal('fetch', fetchMock);
    vi.stubEnv('VITE_API_URL', `${GATEWAY}/`);
    URL.createObjectURL = vi.fn(() => 'blob:mock');
    URL.revokeObjectURL = vi.fn();
    vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(
      () => undefined
    );
  });
  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
    URL.createObjectURL = originalCreateObjectURL;
    URL.revokeObjectURL = originalRevokeObjectURL;
  });

  it('consulta el detalle por el Gateway y muestra metadatos y versión', async () => {
    mockApi(() => json(contract()));
    renderRoute(`/material/${MATERIAL_ID}`);

    expect(await screen.findByText('Certamen 1')).toBeInTheDocument();
    expect(screen.getByText('PDF')).toBeInTheDocument();
    expect(screen.getByText('2.0 KB')).toBeInTheDocument();
    expect(callsTo(/\/materials\/[^/]+$/)).toEqual([
      `${GATEWAY}/materials/${MATERIAL_ID}`,
    ]);
  });

  it('muestra la señal de verificación provista por Quality en el DTO', async () => {
    mockApi(() => json(contract({ verified: true })));
    renderRoute(`/material/${MATERIAL_ID}`);

    expect(await screen.findByText('Material verificado')).toBeInTheDocument();
    expect(screen.getByText('Publicado')).toBeInTheDocument();
  });

  it.each([
    ['PENDING_REVIEW', 'Este material está pendiente de revisión'],
    ['RETIRED', 'Este material fue retirado'],
  ] as const)(
    'no muestra descargas ni datos de detalle cuando el DTO indica %s',
    async (status, message) => {
      mockApi(() => json(contract({ status })));
      renderRoute(`/material/${MATERIAL_ID}`);

      expect(await screen.findByText(message)).toBeInTheDocument();
      expect(
        screen.queryByRole('heading', { name: 'Certamen 1', level: 1 })
      ).not.toBeInTheDocument();
      expect(
        screen.queryByRole('button', { name: /descargar material/i })
      ).not.toBeInTheDocument();
      expect(
        screen.getByRole('link', { name: /volver al catálogo/i })
      ).toHaveAttribute('href', '/catalog');
    }
  );

  it('al pulsar "Descargar material" solicita la URL del Gateway y entrega el archivo', async () => {
    mockApi(() => json(contract()));
    renderRoute(`/material/${MATERIAL_ID}`);

    await waitFor(() => {
      expect(
        screen.getByRole('button', { name: /descargar material/i })
      ).toBeEnabled();
    });

    const button = screen.getByRole('button', {
      name: /descargar material/i,
    });
    expect(button).toBeEnabled();
    expect(callsTo(/\/download$/)).toHaveLength(0);

    await userEvent.click(button);

    await waitFor(() =>
      expect(callsTo(/\/download$/)).toEqual([
        `${GATEWAY}/materials/${MATERIAL_ID}/download`,
      ])
    );
    await waitFor(() => expect(URL.createObjectURL).toHaveBeenCalledTimes(1));
    expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
  });

  it('sin archivo (currentVersion null) la descarga queda deshabilitada', async () => {
    mockApi(() =>
      json(
        contract({
          currentVersion: null,
          materialType: 'LINK',
          externalLink: 'https://example.com/clase',
        })
      )
    );
    renderRoute(`/material/${MATERIAL_ID}`);

    await screen.findByText('Certamen 1');
    expect(
      screen.getByRole('button', { name: /descargar material/i })
    ).toBeDisabled();
  });

  it('un 404 real muestra el estado controlado, con salida al catálogo y sin reintentos', async () => {
    mockApi(() =>
      json({ statusCode: 404, message: 'Material no encontrado.' }, 404)
    );
    renderRoute(`/material/${MATERIAL_ID}`);

    expect(
      await screen.findByText('No encontramos este material')
    ).toBeInTheDocument();
    expect(
      screen.getByRole('link', { name: /volver al catálogo/i })
    ).toHaveAttribute('href', '/catalog');
    expect(
      screen.queryByRole('button', { name: /descargar material/i })
    ).not.toBeInTheDocument();
    expect(callsTo(/\/materials\/[^/]+$/)).toHaveLength(1);
  });

  it('un 403 explica la falta de autorización y mantiene navegación al catálogo', async () => {
    mockApi(() => json({ statusCode: 403, message: 'No autorizado.' }, 403));
    renderRoute(`/material/${MATERIAL_ID}`);

    expect(
      await screen.findByText(
        'No tienes autorización para consultar este material'
      )
    ).toBeInTheDocument();
    expect(
      screen.queryByRole('button', { name: /descargar material/i })
    ).not.toBeInTheDocument();

    await userEvent.click(
      screen.getByRole('link', { name: /volver al catálogo/i })
    );
    expect(await screen.findByText('Catálogo')).toBeInTheDocument();
  });

  it('un 500 agota su único reintento y muestra "no disponible"', async () => {
    mockApi(() => json({}, 500));
    renderRoute(`/material/${MATERIAL_ID}`);

    expect(
      await screen.findByText(
        'Este material no está disponible por ahora',
        undefined,
        { timeout: 4000 }
      )
    ).toBeInTheDocument();
    expect(callsTo(/\/materials\/[^/]+$/)).toHaveLength(2);
  }, 10000);
});

describe('versionado de materiales', () => {
  beforeEach(() => {
    fetchMock.mockReset();
    vi.stubGlobal('fetch', fetchMock);
    vi.stubEnv('VITE_API_URL', GATEWAY);
    URL.createObjectURL = vi.fn(() => 'blob:mock');
    URL.revokeObjectURL = vi.fn();
    vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(
      () => undefined
    );
  });
  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
    URL.createObjectURL = originalCreateObjectURL;
    URL.revokeObjectURL = originalRevokeObjectURL;
  });
  const v1 = contract().currentVersion;
  const v2 = {
    ...v1,
    id: 'new-version',
    versionNumber: 2,
    originalFilename: 'nuevo.pdf',
  };

  async function openForm(session: LoginResponse | null = authorSession) {
    renderRoute(`/material/${MATERIAL_ID}`, session);
    await userEvent.click(
      await screen.findByRole('button', { name: 'Subir nueva versión' })
    );
    return screen.getByLabelText('Archivo de la nueva versión');
  }

  it('ordena el historial, identifica la actual y descarga una versión anterior', async () => {
    mockApi(() => json(contract({ versions: [v1, v2], currentVersion: v2 })));
    renderRoute(`/material/${MATERIAL_ID}`);
    await screen.findByText('Historial de versiones');
    expect(
      screen
        .getAllByTestId('material-version-number')
        .map((el) => el.textContent)
    ).toEqual(['v2', 'v1']);
    const cards = screen.getAllByRole('complementary');
    expect(within(cards[0]).getByText('Versión actual')).toBeInTheDocument();
    expect(within(cards[0]).getByText('nuevo.pdf')).toBeInTheDocument();
    await userEvent.click(within(cards[1]).getByRole('button'));
    expect(callsTo(/download$/)).toEqual([
      `${GATEWAY}/materials/${MATERIAL_ID}/download?versionId=${v1.id}`,
    ]);
  });

  it('sube solo file, evita duplicados y vuelve a consultar el historial', async () => {
    let uploaded = false;
    let finish!: (response: Response) => void;
    fetchMock.mockImplementation(
      (input: RequestInfo | URL, init?: RequestInit) => {
        const path = new URL(String(input)).pathname;
        const quality = qualityResponse(input, init);
        if (quality) return Promise.resolve(quality);
        if (path.endsWith('/versions'))
          return new Promise<Response>((resolve) => {
            finish = resolve;
          });
        if (path.endsWith(MATERIAL_ID))
          return Promise.resolve(
            json(
              contract({
                versions: uploaded ? [v2, v1] : [v1],
                currentVersion: uploaded ? v2 : v1,
              })
            )
          );
        return Promise.resolve(json([]));
      }
    );
    const input = await openForm();
    await userEvent.upload(
      input,
      new File(['%PDF-data'], 'nuevo.pdf', { type: 'application/pdf' })
    );
    const confirm = screen.getByRole('button', { name: 'Confirmar subida' });
    await userEvent.dblClick(confirm);
    expect(callsTo(/versions$/)).toHaveLength(1);
    expect(screen.getByRole('button', { name: 'Subiendo…' })).toBeDisabled();
    expect(
      screen.queryByText('Nueva versión subida correctamente.')
    ).not.toBeInTheDocument();
    const options = fetchMock.mock.calls.find((call) =>
      String(call[0]).endsWith('/versions')
    )![1];
    expect(options.method).toBe('POST');
    expect(Array.from(options.body.keys())).toEqual(['file']);
    expect(options.headers).toEqual({
      Authorization: 'Bearer jwt-author-token',
    });
    uploaded = true;
    finish(json(v2, 201));
    expect(
      await screen.findByText('Nueva versión subida correctamente.')
    ).toBeInTheDocument();
    expect(await screen.findByText('v2')).toBeInTheDocument();
    expect(callsTo(new RegExp(`${MATERIAL_ID}$`))).toHaveLength(2);
  });

  it.each([
    [new File([], 'vacio.pdf'), 'El archivo está vacío.'],
    [
      new File(['x'], 'imagen.png', { type: 'image/png' }),
      'Formato no permitido.',
    ],
    [
      new File([new Uint8Array(15 * 1024 * 1024 + 1)], 'grande.pdf'),
      'El archivo supera el límite de 15 MiB.',
    ],
  ])('rechaza el archivo inválido %s', async (file, message) => {
    mockApi(() => json(contract()));
    const input = await openForm();
    fireEvent.change(input, { target: { files: [file] } });
    await userEvent.click(
      screen.getByRole('button', { name: 'Confirmar subida' })
    );
    expect(screen.getByRole('alert')).toHaveTextContent(message);
    expect(callsTo(/versions$/)).toHaveLength(0);
  });

  it.each(['pdf', 'doc', 'docx', 'ppt', 'pptx'])(
    'permite %s y el límite exacto de 15 MiB',
    async (extension) => {
      fetchMock.mockImplementation(
        (input: RequestInfo | URL, init?: RequestInit) => {
          const path = new URL(String(input)).pathname;
          const quality = qualityResponse(input, init);
          if (quality) return Promise.resolve(quality);
          return Promise.resolve(
            path.endsWith('/versions')
              ? json(v2, 201)
              : path.endsWith(MATERIAL_ID)
                ? json(contract())
                : json([])
          );
        }
      );
      const input = await openForm();
      const file = new File(['contenido'], `apunte.${extension}`);
      Object.defineProperty(file, 'size', { value: 15 * 1024 * 1024 });
      fireEvent.change(input, { target: { files: [file] } });
      await userEvent.click(
        screen.getByRole('button', { name: 'Confirmar subida' })
      );
      expect(
        await screen.findByText('Nueva versión subida correctamente.')
      ).toBeInTheDocument();
      expect(callsTo(/versions$/)).toHaveLength(1);
    }
  );

  it.each([400, 401, 403, 404, 413, 415, 502])(
    'presenta error HTTP %s sin confirmar éxito',
    async (status) => {
      fetchMock.mockImplementation(
        (input: RequestInfo | URL, init?: RequestInit) => {
          const path = new URL(String(input)).pathname;
          const quality = qualityResponse(input, init);
          if (quality) return Promise.resolve(quality);
          return Promise.resolve(
            path.endsWith('/versions')
              ? json({}, status)
              : path.endsWith(MATERIAL_ID)
                ? json(contract())
                : json([])
          );
        }
      );
      const input = await openForm();
      await userEvent.upload(input, new File(['pdf'], 'apunte.pdf'));
      await userEvent.click(
        screen.getByRole('button', { name: 'Confirmar subida' })
      );
      expect(await screen.findByRole('alert')).not.toHaveTextContent(
        'error inesperado'
      );
      expect(
        screen.queryByText('Nueva versión subida correctamente.')
      ).not.toBeInTheDocument();
      expect(
        screen.getByRole('button', { name: 'Confirmar subida' })
      ).toBeEnabled();
      expect(callsTo(/versions$/)).toHaveLength(1);
    }
  );

  it.each([
    [
      401,
      'Debes iniciar sesión para subir una nueva versión. Por favor, autentícate para continuar.',
    ],
    [403, 'Solo el autor del material puede subir una nueva versión.'],
  ])(
    'muestra el mensaje claro de error HTTP %s sin reintentar',
    async (status, expectedMessage) => {
      fetchMock.mockImplementation(
        (input: RequestInfo | URL, init?: RequestInit) => {
          const path = new URL(String(input)).pathname;
          const quality = qualityResponse(input, init);
          if (quality) return Promise.resolve(quality);
          return Promise.resolve(
            path.endsWith('/versions')
              ? json({}, status)
              : path.endsWith(MATERIAL_ID)
                ? json(contract())
                : json([])
          );
        }
      );
      const input = await openForm();
      await userEvent.upload(input, new File(['pdf'], 'apunte.pdf'));
      await userEvent.click(
        screen.getByRole('button', { name: 'Confirmar subida' })
      );
      expect(await screen.findByRole('alert')).toHaveTextContent(
        expectedMessage
      );
      expect(callsTo(/versions$/)).toHaveLength(1);
    }
  );

  it.each(['LINK', 'guest', 'non-author'])(
    'oculta la subida para %s',
    async (mode) => {
      const session =
        mode === 'guest'
          ? null
          : mode === 'non-author'
            ? {
                ...authorSession,
                user: { ...authorSession.user, id: 'other-user-id' },
              }
            : authorSession;
      mockApi(() =>
        json(
          contract(
            mode === 'LINK'
              ? { materialType: 'LINK', currentVersion: null, versions: [] }
              : {}
          )
        )
      );
      renderRoute(`/material/${MATERIAL_ID}`, session);
      await screen.findByText('Certamen 1');
      expect(
        screen.queryByRole('button', { name: 'Subir nueva versión' })
      ).not.toBeInTheDocument();
    }
  );
});

describe('reportes y PDF desde el detalle real', () => {
  beforeEach(() => {
    onlineManager.setOnline(true);
    fetchMock.mockReset();
    vi.stubGlobal('fetch', fetchMock);
    vi.stubEnv('VITE_API_URL', GATEWAY);
    URL.createObjectURL = vi.fn(() => 'blob:preview');
    URL.revokeObjectURL = vi.fn();
  });
  afterEach(() => {
    onlineManager.setOnline(true);
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
    URL.createObjectURL = originalCreateObjectURL;
    URL.revokeObjectURL = originalRevokeObjectURL;
  });

  it('integra favoritos y calificaciones remotas sin afectar detalle e historial', async () => {
    const user = userEvent.setup();
    mockApi(() => json(contract({ versions: [contract().currentVersion] })));
    renderRoute(`/material/${MATERIAL_ID}`, studentSession);

    await screen.findByRole('heading', { name: 'Certamen 1', level: 1 });
    expect(
      await screen.findByText('Aún no hay calificaciones para este material.')
    ).toBeInTheDocument();
    expect(screen.getByText('Historial de versiones')).toBeInTheDocument();

    await user.click(
      await screen.findByRole('button', { name: 'Agregar a favoritos' })
    );
    expect(
      await screen.findByText('Material agregado a favoritos.')
    ).toBeInTheDocument();

    await user.click(screen.getByRole('radio', { name: '5 estrellas' }));
    expect(
      await screen.findByText('Tu calificación fue registrada.')
    ).toBeInTheDocument();

    const favoriteWrite = fetchMock.mock.calls.find(
      ([input, init]) =>
        new URL(String(input)).pathname.endsWith('/favorite') &&
        init?.method === 'PUT'
    );
    expect(favoriteWrite?.[1]).toEqual({
      method: 'PUT',
      headers: { Authorization: 'Bearer jwt-author-token' },
    });

    const ratingWrite = fetchMock.mock.calls.find(
      ([input, init]) =>
        new URL(String(input)).pathname.endsWith('/ratings/me') &&
        init?.method === 'PUT'
    );
    expect(ratingWrite?.[1]).toEqual({
      method: 'PUT',
      headers: {
        Authorization: 'Bearer jwt-author-token',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ score: 5 }),
    });
    expect(
      screen.getByRole('heading', { name: 'Certamen 1' })
    ).toBeInTheDocument();
    expect(screen.getByText('Historial de versiones')).toBeInTheDocument();
    expect(
      screen.getByRole('button', { name: 'Descargar material' })
    ).toBeEnabled();
  });

  it.each([201, 200, 409, 403])(
    'reporte HTTP %s conserva el material consultado y no envía retiros',
    async (status) => {
      fetchMock.mockImplementation(
        (input: RequestInfo | URL, init?: RequestInit) => {
          const path = new URL(String(input)).pathname;
          const quality = qualityResponse(input, init);
          if (quality) return Promise.resolve(quality);
          if (path.endsWith('/reports'))
            return Promise.resolve(
              json(
                { id: '77777777-7777-4777-8777-777777777777', status: 'OPEN' },
                status
              )
            );
          if (path.endsWith(MATERIAL_ID))
            return Promise.resolve(json(contract()));
          return Promise.resolve(json([]));
        }
      );
      renderRoute(`/material/${MATERIAL_ID}`, authorSession);
      await screen.findByRole('heading', { name: 'Certamen 1' });
      await userEvent.click(
        screen.getByRole('button', { name: 'Reportar problema' })
      );
      await userEvent.selectOptions(
        screen.getByLabelText('Motivo del reporte'),
        'broken-link'
      );
      await userEvent.click(
        screen.getByRole('button', { name: 'Enviar reporte' })
      );
      if (status < 300)
        expect(
          await screen.findByText('El reporte fue enviado correctamente.')
        ).toBeInTheDocument();
      else {
        expect(await screen.findByRole('alert')).toHaveTextContent(
          'No se pudo enviar el reporte'
        );
        expect(
          screen.queryByText('El reporte fue enviado correctamente.')
        ).not.toBeInTheDocument();
      }
      const writes = fetchMock.mock.calls.filter(
        ([, init]) => init?.method && init.method !== 'GET'
      );
      expect(writes).toHaveLength(1);
      const [url, init] = writes[0];
      expect(url).toBe(`${GATEWAY}/quality/materials/${MATERIAL_ID}/reports`);
      expect(init.method).toBe('POST');
      expect(init.headers.Authorization).toBe('Bearer jwt-author-token');
      expect(init.headers['Idempotency-Key']).toMatch(
        /^[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/i
      );
      expect(JSON.parse(init.body)).toEqual({ reason: 'BROKEN_RESOURCE' });
      expect(
        screen.getByRole('heading', { name: 'Certamen 1' })
      ).toBeInTheDocument();
      expect(
        screen.getByRole('button', { name: 'Descargar material' })
      ).toBeEnabled();
    }
  );

  it('no encola un reporte offline y solo lo envía tras un reintento explícito', async () => {
    fetchMock.mockImplementation(
      (input: RequestInfo | URL, init?: RequestInit) => {
        const path = new URL(String(input)).pathname;
        const quality = qualityResponse(input, init);
        if (quality) return Promise.resolve(quality);
        if (path.endsWith('/reports'))
          return Promise.resolve(
            json(
              { id: '77777777-7777-4777-8777-777777777777', status: 'OPEN' },
              201
            )
          );
        if (path.endsWith(MATERIAL_ID))
          return Promise.resolve(json(contract()));
        return Promise.resolve(json([]));
      }
    );
    renderRoute(`/material/${MATERIAL_ID}`, authorSession);
    await screen.findByRole('heading', { name: 'Certamen 1' });
    await userEvent.click(
      screen.getByRole('button', { name: 'Reportar problema' })
    );
    await userEvent.selectOptions(
      screen.getByLabelText('Motivo del reporte'),
      'broken-link'
    );

    onlineManager.setOnline(false);
    await userEvent.click(
      screen.getByRole('button', { name: 'Enviar reporte' })
    );
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'problema de conexión o transporte'
    );
    expect(
      screen.getByRole('button', { name: 'Enviar reporte' })
    ).toBeEnabled();
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST')
    ).toHaveLength(0);

    onlineManager.setOnline(true);
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST')
    ).toHaveLength(0);

    await userEvent.click(
      screen.getByRole('button', { name: 'Enviar reporte' })
    );
    expect(
      await screen.findByText('El reporte fue enviado correctamente.')
    ).toBeInTheDocument();
    expect(
      fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST')
    ).toHaveLength(1);
  });

  it.each([200, 401, 403, 404, 500])(
    'previsualiza mediante HTTP %s y ofrece descarga cuando falla',
    async (status) => {
      fetchMock.mockImplementation(
        (input: RequestInfo | URL, init?: RequestInit) => {
          const path = new URL(String(input)).pathname;
          const quality = qualityResponse(input, init);
          if (quality) return Promise.resolve(quality);
          if (path.endsWith('/preview'))
            return Promise.resolve(
              new Response(status === 200 ? '%PDF-1.7' : '', {
                status,
                headers: { 'Content-Type': 'application/pdf' },
              })
            );
          if (path.endsWith(MATERIAL_ID))
            return Promise.resolve(json(contract()));
          return Promise.resolve(json([]));
        }
      );
      renderRoute(`/material/${MATERIAL_ID}`);
      await userEvent.click(
        await screen.findByRole('button', { name: 'Previsualizar PDF' })
      );
      if (status === 200)
        expect(
          await screen.findByTitle('Previsualización del material')
        ).toHaveAttribute('src', 'blob:preview');
      else {
        await screen.findByRole('alert');
        expect(
          screen.queryByTitle('Previsualización del material')
        ).not.toBeInTheDocument();
        expect(
          screen.getByRole('link', { name: 'Descargar PDF' })
        ).toHaveAttribute(
          'href',
          `${GATEWAY}/materials/${MATERIAL_ID}/download`
        );
      }
      expect(callsTo(/preview$/)).toEqual([
        `${GATEWAY}/materials/${MATERIAL_ID}/preview?versionId=22222222-2222-4222-8222-222222222222`,
      ]);
    }
  );
});
