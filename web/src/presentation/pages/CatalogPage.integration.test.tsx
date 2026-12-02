import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { CatalogPage } from './CatalogPage';

// Helper para crear un cliente de React Query limpio
const createTestQueryClient = () =>
  new QueryClient({
    defaultOptions: {
      queries: {
        retry: false, // Desactivar reintentos para que los tests fallen rápido
      },
    },
  });

describe('Pruebas de Integración - CatalogPage', () => {
  let queryClient: QueryClient;

  beforeEach(() => {
    queryClient = createTestQueryClient();
    vi.stubGlobal('fetch', vi.fn());
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
    queryClient.clear();
  });

  it('1. Debe mostrar el estado de carga (Spinner o Skeleton) inicial', () => {
    // Simulamos una promesa que no se resuelve de inmediato
    vi.mocked(fetch).mockImplementation(() => new Promise(() => {}));

    render(
      <QueryClientProvider client={queryClient}>
        <CatalogPage />
      </QueryClientProvider>
    );

    // Verificamos que se muestra el texto de carga o los elementos con animación (skeleton)
    expect(screen.getByRole('status')).toHaveTextContent(
      'Cargando asignaturas'
    );
  });

  it('2. Debe mostrar alerta de error cuando la API falla', async () => {
    // Simulamos un error 500
    vi.mocked(fetch).mockResolvedValueOnce({
      ok: false,
      status: 500,
      json: async () => ({ message: 'Error interno del servidor' }),
    } as Response);

    render(
      <QueryClientProvider client={queryClient}>
        <CatalogPage />
      </QueryClientProvider>
    );

    // Esperamos a que la alerta de error sea renderizada
    await waitFor(() => {
      expect(
        screen.getByText(/no se pudo cargar el catálogo/i)
      ).toBeInTheDocument();
    });

    expect(screen.getByRole('alert')).toHaveTextContent(
      'No se pudo cargar el catálogo. Comprueba tu conexión e inténtalo nuevamente.'
    );
    expect(screen.getByRole('button', { name: 'Reintentar' })).toBeEnabled();
  });

  it('permite recuperarse del error y distingue el catálogo vacío', async () => {
    vi.mocked(fetch)
      .mockResolvedValueOnce(new Response('{}', { status: 502 }))
      .mockResolvedValueOnce(new Response('[]', { status: 200 }));
    render(
      <QueryClientProvider client={queryClient}>
        <CatalogPage />
      </QueryClientProvider>
    );
    fireEvent.click(await screen.findByRole('button', { name: 'Reintentar' }));
    expect(
      await screen.findByText('Todavía no hay asignaturas disponibles')
    ).toBeInTheDocument();
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
    expect(fetch).toHaveBeenCalledTimes(2);
  });

  it('filtra por universidad, carrera y profesor usando los datos de la API', async () => {
    const data = [
      {
        id: 's1',
        code: 'A1',
        name: 'Asignatura Alfa',
        careerId: 'c1',
        semester: 1,
        active: true,
        career: {
          id: 'c1',
          name: 'Carrera Alfa',
          code: 'CA',
          university: { id: 'u1', name: 'Universidad Alfa', code: 'UA' },
        },
        professors: [
          { id: 'p1', name: 'Docente Alfa', email: 'alfa@example.test' },
        ],
      },
      {
        id: 's2',
        code: 'B1',
        name: 'Asignatura Beta',
        careerId: 'c2',
        semester: 2,
        active: true,
        career: {
          id: 'c2',
          name: 'Carrera Beta',
          code: 'CB',
          university: { id: 'u2', name: 'Universidad Beta', code: 'UB' },
        },
        professors: [],
      },
      {
        id: 's3',
        code: 'A2',
        name: 'Asignatura Gamma',
        careerId: 'c3',
        semester: 1,
        active: true,
        career: {
          id: 'c3',
          name: 'Carrera Gamma',
          code: 'CG',
          university: { id: 'u1', name: 'Universidad Alfa', code: 'UA' },
        },
        professors: [],
      },
    ];
    vi.mocked(fetch).mockResolvedValueOnce(
      new Response(JSON.stringify(data), { status: 200 })
    );
    render(
      <QueryClientProvider client={queryClient}>
        <CatalogPage />
      </QueryClientProvider>
    );
    const alpha = await screen.findByRole('checkbox', {
      name: 'Universidad Alfa',
    });
    const beta = screen.getByRole('checkbox', { name: 'Universidad Beta' });
    const clear = () =>
      fireEvent.click(screen.getByRole('button', { name: 'Limpiar filtros' }));
    const career = screen.getByRole('checkbox', { name: 'Carrera Alfa' });

    expect(screen.getByText('Asignatura Beta')).toBeInTheDocument();
    fireEvent.click(alpha);
    expect(screen.queryByText('Asignatura Beta')).not.toBeInTheDocument();
    clear();

    // Una carrera activa también su universidad y restringe solo su propia rama.
    fireEvent.click(career);
    expect(alpha).toBeChecked();
    expect(screen.queryByText('Asignatura Gamma')).not.toBeInTheDocument();
    fireEvent.click(beta);
    expect(screen.getByText('Asignatura Beta')).toBeInTheDocument();
    expect(screen.queryByText('Asignatura Gamma')).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole('checkbox', { name: 'Docente Alfa' }));
    expect(screen.queryByText('Asignatura Beta')).not.toBeInTheDocument();

    // Regresión: pasar de Alfa a Beta no conserva carrera ni profesor de Alfa.
    fireEvent.click(alpha);
    expect(alpha).not.toBeChecked();
    expect(career).not.toBeChecked();
    expect(beta).toBeChecked();
    expect(
      screen.queryByRole('checkbox', { name: 'Docente Alfa' })
    ).not.toBeInTheDocument();
    expect(screen.getByText('Asignatura Beta')).toBeInTheDocument();
    expect(screen.queryByText('Asignatura Alfa')).not.toBeInTheDocument();
    expect(screen.queryByText('Asignatura Gamma')).not.toBeInTheDocument();

    // Volver a Alfa no restaura el profesor o la carrera que se limpiaron.
    fireEvent.click(alpha);
    expect(career).not.toBeChecked();
    expect(
      screen.getByRole('checkbox', { name: 'Docente Alfa' })
    ).not.toBeChecked();
    expect(screen.getByText('Asignatura Gamma')).toBeInTheDocument();
    clear();

    // También se limpia un docente al seleccionar otra universidad desde el catálogo global.
    fireEvent.click(screen.getByRole('checkbox', { name: 'Docente Alfa' }));
    fireEvent.click(beta);
    expect(screen.getByText('Asignatura Beta')).toBeInTheDocument();
    expect(
      screen.queryByRole('checkbox', { name: 'Docente Alfa' })
    ).not.toBeInTheDocument();
    clear();
    expect(screen.getByText('Asignatura Alfa')).toBeInTheDocument();
    expect(screen.getByText('Asignatura Beta')).toBeInTheDocument();
    expect(screen.getByText('Asignatura Gamma')).toBeInTheDocument();
    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('3. Debe renderizar los datos del backend correctamente (contrato válido)', async () => {
    // Simulamos una respuesta exitosa con la estructura del contrato esperado
    const mockData = [
      {
        id: 'uuid-1',
        name: 'Ingeniería de Software',
        code: 'INF-301',
        semester: 5,
        active: true,
        careerId: 'c-1',
        createdAt: '2026-01-01',
        updatedAt: '2026-01-01',
        career: {
          id: 'c-1',
          name: 'Ingeniería Civil',
          code: 'IC',
          active: true,
          university: {
            id: 'u-1',
            name: 'UCT',
            code: 'UCT',
            active: true,
          },
        },
        professors: [],
      },
    ];

    vi.mocked(fetch).mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => mockData,
    } as Response);

    render(
      <QueryClientProvider client={queryClient}>
        <CatalogPage />
      </QueryClientProvider>
    );

    // Esperamos a que los datos se rendericen
    await waitFor(() => {
      expect(screen.getByText('Ingeniería de Software')).toBeInTheDocument();
    });
    expect(fetch).toHaveBeenCalledWith(
      'https://gateway.test/api/v1/catalog/filter'
    );
  });
});
