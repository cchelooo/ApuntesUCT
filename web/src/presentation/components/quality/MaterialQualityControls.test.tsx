import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { useQualityInteractionsAdapter } from '../../../application/quality/useQualityQueries';
import type { QualityInteractionsAdapter } from '../../../domain/quality/qualityInteractions';
import { MaterialQualityControls } from './MaterialQualityControls';

const MATERIAL_ID = '11111111-1111-4111-8111-111111111111';
const GATEWAY = 'https://gateway.test/api/v1';
const fetchMock = vi.fn();

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function page(items: Array<{ materialId: string }>) {
  return { items, page: 1, pageSize: 100, total: items.length };
}

function createAdapter(
  overrides: Partial<QualityInteractionsAdapter> = {}
): QualityInteractionsAdapter {
  return {
    setFavorite: vi.fn(async () => ({ source: 'api' as const })),
    submitRating: vi.fn(async () => ({ source: 'api' as const })),
    submitReport: vi.fn(async () => ({ source: 'api' as const })),
    ...overrides,
  };
}

function renderControls(
  accessToken?: string,
  isAuthor = false,
  adapter = createAdapter()
) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={queryClient}>
      <MaterialQualityControls
        materialId={MATERIAL_ID}
        accessToken={accessToken}
        isAuthor={isAuthor}
        adapter={adapter}
      />
    </QueryClientProvider>
  );
}

function renderControlsWithApiAdapter(accessToken: string) {
  function ControlsWithApiAdapter() {
    const adapter = useQualityInteractionsAdapter();
    return (
      <MaterialQualityControls
        materialId={MATERIAL_ID}
        accessToken={accessToken}
        isAuthor={false}
        adapter={adapter}
      />
    );
  }

  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={queryClient}>
      <ControlsWithApiAdapter />
    </QueryClientProvider>
  );
}

describe('MaterialQualityControls', () => {
  beforeEach(() => {
    fetchMock.mockReset();
    vi.stubGlobal('fetch', fetchMock);
    vi.stubEnv('VITE_API_URL', GATEWAY);
    fetchMock.mockImplementation((input: RequestInfo | URL) => {
      const url = new URL(String(input));
      if (url.pathname.endsWith('/ratings/summary')) {
        return Promise.resolve(
          json({ materialId: MATERIAL_ID, count: 2, average: 4.25 })
        );
      }
      if (url.pathname.endsWith('/ratings/me')) {
        return Promise.resolve(
          json({ materialId: MATERIAL_ID, score: 3, id: 'rating-1' })
        );
      }
      if (url.pathname.endsWith('/favorites/me')) {
        return Promise.resolve(json(page([{ materialId: MATERIAL_ID }])));
      }
      return Promise.resolve(json({}));
    });
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it('muestra resumen y controles bloqueados sin sesión, sin consultar endpoints privados', async () => {
    renderControls();

    expect(
      await screen.findByText(/4\.25 \/ 5 · 2 calificaciones/)
    ).toBeInTheDocument();
    expect(
      screen.getByRole('button', { name: 'Agregar a favoritos' })
    ).toBeDisabled();
    expect(screen.getByRole('radio', { name: '1 estrella' })).toBeDisabled();
    expect(
      screen.getByRole('button', { name: 'Reportar problema' })
    ).toBeDisabled();
    expect(
      fetchMock.mock.calls.some(([input]) =>
        /\/favorites\/me|\/ratings\/me$/.test(new URL(String(input)).pathname)
      )
    ).toBe(false);
  });

  it('carga favorito y calificación propios e integra mutaciones mediante el adaptador', async () => {
    const user = userEvent.setup();
    const adapter = createAdapter();
    renderControls('session-token', false, adapter);

    expect(
      await screen.findByRole('button', { name: 'Quitar de favoritos' })
    ).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByRole('radio', { name: '3 estrellas' })).toBeChecked();
    expect(fetchMock).toHaveBeenCalledWith(
      `${GATEWAY}/quality/materials/${MATERIAL_ID}/ratings/me`,
      expect.objectContaining({
        headers: { Authorization: 'Bearer session-token' },
      })
    );

    await user.click(
      screen.getByRole('button', { name: 'Quitar de favoritos' })
    );
    expect(
      await screen.findByText('Material quitado de favoritos.')
    ).toBeInTheDocument();
    expect(adapter.setFavorite).toHaveBeenCalledWith({
      materialId: MATERIAL_ID,
      isFavorite: false,
      accessToken: 'session-token',
    });

    await user.click(screen.getByRole('radio', { name: '5 estrellas' }));
    expect(
      await screen.findByText('Tu calificación fue registrada.')
    ).toBeInTheDocument();
    expect(adapter.submitRating).toHaveBeenCalledWith({
      materialId: MATERIAL_ID,
      rating: 5,
      accessToken: 'session-token',
    });
  });

  it('conserva la confirmación de mutación mientras sincroniza las consultas', async () => {
    let isFavorite = false;
    let savedRating: number | null = 3;
    fetchMock.mockImplementation(
      (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(String(input));
        const method = init?.method ?? 'GET';

        if (url.pathname.endsWith('/ratings/summary')) {
          return Promise.resolve(
            json(
              savedRating === null
                ? { materialId: MATERIAL_ID, count: 0, average: null }
                : { materialId: MATERIAL_ID, count: 1, average: savedRating }
            )
          );
        }
        if (url.pathname.endsWith('/ratings/me')) {
          if (method === 'PUT') {
            const submittedRating = Number(
              (JSON.parse(String(init?.body)) as { score: number }).score
            );
            savedRating = submittedRating;
            return Promise.resolve(
              json(
                {
                  id: 'rating-1',
                  materialId: MATERIAL_ID,
                  score: submittedRating,
                },
                201
              )
            ).then((response) => {
              savedRating = 3;
              return response;
            });
          }
          return Promise.resolve(
            savedRating === null
              ? new Response(null, { status: 404 })
              : json({
                  id: 'rating-1',
                  materialId: MATERIAL_ID,
                  score: savedRating,
                })
          );
        }
        if (url.pathname.endsWith('/favorites/me')) {
          return Promise.resolve(
            json(page(isFavorite ? [{ materialId: MATERIAL_ID }] : []))
          );
        }
        if (url.pathname.endsWith('/favorite') && method === 'PUT') {
          isFavorite = true;
          return Promise.resolve(
            json(
              { id: 'favorite-1', materialId: MATERIAL_ID, available: true },
              201
            )
          ).then((response) => {
            isFavorite = false;
            return response;
          });
        }
        return Promise.resolve(json({}));
      }
    );

    const user = userEvent.setup();
    renderControlsWithApiAdapter('session-token');

    await user.click(
      await screen.findByRole('button', { name: 'Agregar a favoritos' })
    );
    expect(
      await screen.findByText('Material agregado a favoritos.')
    ).toBeInTheDocument();
    await waitFor(() =>
      expect(
        screen.getByRole('button', { name: 'Agregar a favoritos' })
      ).toHaveAttribute('aria-pressed', 'false')
    );

    await user.click(await screen.findByRole('radio', { name: '5 estrellas' }));
    expect(
      await screen.findByText('Tu calificación fue registrada.')
    ).toBeInTheDocument();
    await waitFor(() =>
      expect(screen.getByRole('radio', { name: '3 estrellas' })).toBeChecked()
    );
  });

  it('presenta carga y permite reintentar lecturas privadas fallidas', async () => {
    let resolveFavorites!: (response: Response) => void;
    let favoriteAttempts = 0;
    fetchMock.mockImplementation((input: RequestInfo | URL) => {
      const url = new URL(String(input));
      if (url.pathname.endsWith('/ratings/summary')) {
        return Promise.resolve(
          json({ materialId: MATERIAL_ID, count: 0, average: null })
        );
      }
      if (url.pathname.endsWith('/favorites/me')) {
        favoriteAttempts += 1;
        if (favoriteAttempts === 1) {
          return new Promise<Response>((resolve) => {
            resolveFavorites = resolve;
          });
        }
        return Promise.resolve(json(page([])));
      }
      if (url.pathname.endsWith('/ratings/me')) {
        return Promise.resolve(json({ message: 'Prohibido' }, 403));
      }
      return Promise.resolve(json({}));
    });

    renderControls('session-token');
    expect(
      await screen.findByText('Cargando tu estado de favorito…')
    ).toBeInTheDocument();
    expect(
      await screen.findByText('No se pudo consultar tu calificación.')
    ).toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: 'Reintentar' })).toHaveLength(
      1
    );

    resolveFavorites(json(page([])));
    await waitFor(() =>
      expect(
        screen.getByRole('button', { name: 'Agregar a favoritos' })
      ).toBeEnabled()
    );
    expect(screen.queryByRole('alert')).toBeInTheDocument();

    await userEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    await waitFor(() =>
      expect(
        fetchMock.mock.calls.filter(([input]) =>
          new URL(String(input)).pathname.endsWith('/ratings/me')
        )
      ).toHaveLength(2)
    );
  });

  it('no ofrece calificar el propio material', async () => {
    renderControls('session-token', true);

    expect(
      await screen.findByText('No puedes calificar tu propio material.')
    ).toBeInTheDocument();
    expect(
      fetchMock.mock.calls.some(([input]) =>
        new URL(String(input)).pathname.endsWith('/ratings/me')
      )
    ).toBe(false);
    expect(screen.queryByRole('radiogroup')).not.toBeInTheDocument();
  });

  it('no confirma una acción cuando el adaptador falla', async () => {
    const user = userEvent.setup();
    const adapter = createAdapter({
      setFavorite: vi.fn().mockRejectedValue(new Error('HTTP 503')),
    });
    renderControls('session-token', false, adapter);

    await user.click(
      await screen.findByRole('button', { name: 'Quitar de favoritos' })
    );
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No se pudo actualizar favoritos.'
    );
    expect(
      screen.getByRole('button', { name: 'Quitar de favoritos' })
    ).toHaveAttribute('aria-pressed', 'true');
    expect(
      screen.queryByText('Material quitado de favoritos.')
    ).not.toBeInTheDocument();
  });
});
