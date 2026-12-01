import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter, useLocation, useNavigate } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { SearchSort } from '../../domain/search/search';
import { SearchPage } from './SearchPage';

const GATEWAY = 'https://gateway.test/api/v1';
const PAGE_SIZE = 20;
const TOTAL = 41;
const fetchMock = vi.fn();

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function result(id: string, title: string) {
  return { id, title, academicYear: 2026, materialType: 'EXAM' };
}

function mockApi(search: (url: URL) => Response | Promise<Response>) {
  fetchMock.mockImplementation((input: RequestInfo | URL) => {
    const url = new URL(String(input));
    if (url.pathname.endsWith('/search')) return Promise.resolve(search(url));
    return Promise.resolve(json([]));
  });
}

function mockPagedApi() {
  mockApi((url) => {
    const page = Number(url.searchParams.get('page'));
    return json({
      results: [result(`m-${page}`, `Página ${page}`)],
      page,
      pageSize: PAGE_SIZE,
      total: TOTAL,
    });
  });
}

function searchCalls(): URL[] {
  return fetchMock.mock.calls
    .map((call) => new URL(String(call[0])))
    .filter((url) => url.pathname.endsWith('/search'));
}

function lastCall(): URL {
  return searchCalls().at(-1)!;
}

function renderPage(path = '/search?q=algebra') {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[path]}>
        <SearchPage />
      </MemoryRouter>
    </QueryClientProvider>
  );
}

function SearchHistoryControls() {
  const navigate = useNavigate();
  const location = useLocation();
  return (
    <>
      <SearchPage />
      <button type="button" onClick={() => navigate(-1)}>
        Navegar atrás
      </button>
      <button type="button" onClick={() => navigate(1)}>
        Navegar adelante
      </button>
      <output aria-label="URL actual">{location.search}</output>
    </>
  );
}

const previousButton = () => screen.getByRole('button', { name: 'Anterior' });
const nextButton = () => screen.getByRole('button', { name: 'Siguiente' });

describe('SearchPage', () => {
  beforeEach(() => {
    fetchMock.mockReset();
    vi.stubGlobal('fetch', fetchMock);
    vi.stubEnv('VITE_API_URL', GATEWAY);
  });
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it('no consulta al backend sin término de búsqueda', () => {
    renderPage('/search');
    expect(screen.getByText('Escribe lo que buscas')).toBeInTheDocument();
    expect(searchCalls()).toHaveLength(0);
  });

  it('muestra results de Search enlazando al id real del material', async () => {
    mockApi(() =>
      json({
        results: [result('real-uuid-1', 'Guía de álgebra')],
        page: 1,
        pageSize: PAGE_SIZE,
        total: 1,
      })
    );
    renderPage();

    expect(await screen.findByText('Guía de álgebra')).toBeInTheDocument();
    expect(
      screen.getByRole('link', { name: /Guía de álgebra/ })
    ).toHaveAttribute('href', '/material/real-uuid-1');
    const [first] = searchCalls();
    expect(first.searchParams.get('q')).toBe('algebra');
    expect(first.searchParams.get('sortBy')).toBe('createdAt');
    expect(first.searchParams.get('order')).toBe('desc');
    expect(first.searchParams.has('sort')).toBe(false);
    expect(first.searchParams.get('page')).toBe('1');
    expect(`${first.origin}${first.pathname}`).toBe(`${GATEWAY}/search`);
  });

  describe('paginación', () => {
    it('avanza de página pidiendo la siguiente al backend', async () => {
      mockPagedApi();
      renderPage();

      await screen.findByText('Página 1');
      await userEvent.click(nextButton());

      expect(await screen.findByText('Página 2')).toBeInTheDocument();
      expect(lastCall().searchParams.get('page')).toBe('2');
    });

    it('retrocede de página pidiendo la anterior al backend', async () => {
      mockPagedApi();
      renderPage('/search?q=algebra&page=2');

      await screen.findByText('Página 2');
      await vi.waitFor(() => expect(previousButton()).toBeEnabled());
      await userEvent.click(previousButton());

      expect(await screen.findByText('Página 1')).toBeInTheDocument();
      expect(lastCall().searchParams.get('page')).toBe('1');
      expect(screen.queryByText('Página 2')).not.toBeInTheDocument();
    });

    it('en la primera página no permite retroceder', async () => {
      mockPagedApi();
      renderPage();

      await screen.findByText('Página 1');
      expect(screen.getByText(/Página 1 de 3/)).toBeInTheDocument();
      await vi.waitFor(() => expect(nextButton()).toBeEnabled());
      expect(previousButton()).toBeDisabled();

      const callsBefore = searchCalls().length;
      await userEvent.click(previousButton());
      expect(searchCalls()).toHaveLength(callsBefore);
    });

    it('en la última página no permite avanzar', async () => {
      mockPagedApi();
      renderPage('/search?q=algebra&page=3');

      await screen.findByText('Página 3');
      expect(screen.getByText(/Página 3 de 3/)).toBeInTheDocument();
      await vi.waitFor(() => expect(previousButton()).toBeEnabled());
      expect(nextButton()).toBeDisabled();

      const callsBefore = searchCalls().length;
      await userEvent.click(nextButton());
      expect(searchCalls()).toHaveLength(callsBefore);
    });

    it('recorre ida y vuelta toda la lista respetando ambos límites', async () => {
      mockPagedApi();
      renderPage();

      await screen.findByText('Página 1');
      await vi.waitFor(() => expect(nextButton()).toBeEnabled());
      await userEvent.click(nextButton());
      await screen.findByText('Página 2');
      await vi.waitFor(() => expect(nextButton()).toBeEnabled());
      await userEvent.click(nextButton());
      await screen.findByText('Página 3');
      await vi.waitFor(() => expect(previousButton()).toBeEnabled());
      expect(nextButton()).toBeDisabled();

      await userEvent.click(previousButton());
      await screen.findByText('Página 2');
      await vi.waitFor(() => expect(previousButton()).toBeEnabled());
      await userEvent.click(previousButton());
      await screen.findByText('Página 1');
      await vi.waitFor(() => expect(nextButton()).toBeEnabled());
      expect(previousButton()).toBeDisabled();

      expect(searchCalls().map((url) => url.searchParams.get('page'))).toEqual([
        '1',
        '2',
        '3',
        '2',
        '1',
      ]);
    });
  });

  describe('ordenamiento', () => {
    it.each([
      ['recent', 'createdAt', 'desc'],
      ['year_desc', 'year', 'desc'],
      ['title', 'title', 'asc'],
    ] as const)(
      'traduce %s a sortBy=%s y order=%s y vuelve a la página 1',
      async (sort, sortBy, order) => {
        mockPagedApi();
        const initial: SearchSort = sort === 'title' ? 'recent' : 'title';
        renderPage(`/search?q=algebra&sort=${initial}&page=2`);

        await screen.findByText('Página 2');
        expect(lastCall().searchParams.get('sortBy')).toBe(
          initial === 'recent' ? 'createdAt' : 'title'
        );
        expect(lastCall().searchParams.get('page')).toBe('2');

        await userEvent.selectOptions(
          screen.getByLabelText('Ordenar por'),
          sort
        );

        expect(await screen.findByText('Página 1')).toBeInTheDocument();
        expect(lastCall().searchParams.get('sortBy')).toBe(sortBy);
        expect(lastCall().searchParams.get('order')).toBe(order);
        expect(lastCall().searchParams.has('sort')).toBe(false);
        expect(lastCall().searchParams.get('page')).toBe('1');
        expect(lastCall().searchParams.get('q')).toBe('algebra');
      }
    );

    it('usa recientes al abrir un enlace antiguo con sort=relevance', async () => {
      mockPagedApi();
      renderPage('/search?q=algebra&sort=relevance');
      await screen.findByText('Página 1');
      expect(screen.getByLabelText('Ordenar por')).toHaveValue('recent');
      expect(lastCall().searchParams.get('sortBy')).toBe('createdAt');
      expect(lastCall().searchParams.get('order')).toBe('desc');
      expect(lastCall().searchParams.has('sort')).toBe(false);
    });

    it('ofrece los criterios de orden implementados por Search', () => {
      mockPagedApi();
      renderPage();
      const select = screen.getByLabelText('Ordenar por');
      const values = Array.from(
        select.querySelectorAll('option'),
        (option) => (option as HTMLOptionElement).value
      );
      expect(values).toEqual([
        'recent',
        'year_desc',
        'title',
        'rating',
        'verified',
        'reputation',
      ]);
    });
  });

  it('muestra el estado de carga (loading) con esqueletos e indicador accesible', async () => {
    let resolveSearch: (val: Response) => void;
    // Mantener Catalog cargando reproduce los dos indicadores presentes en CI.
    fetchMock.mockImplementation((input: RequestInfo | URL) => {
      if (new URL(String(input)).pathname.endsWith('/search')) {
        return new Promise<Response>((resolve) => {
          resolveSearch = resolve;
        });
      }
      return new Promise<Response>(() => {});
    });
    renderPage('/search?q=algebra');

    expect(
      screen.getByText('Cargando materiales…', { selector: '[role="status"]' })
    ).toBeInTheDocument();
    expect(screen.getByText('Cargando...')).toBeInTheDocument();
    expect(
      screen.getAllByTestId('material-card-skeleton').length
    ).toBeGreaterThan(0);
    expect(screen.queryByText(/Sin resultados para/)).not.toBeInTheDocument();

    resolveSearch!(
      json({
        results: [result('real-uuid-1', 'Guía de álgebra')],
        page: 1,
        pageSize: PAGE_SIZE,
        total: 1,
      })
    );

    expect(await screen.findByText('Guía de álgebra')).toBeInTheDocument();
    expect(screen.queryByText('Cargando materiales…')).not.toBeInTheDocument();
    expect(screen.queryAllByTestId('material-card-skeleton')).toHaveLength(0);
    expect(screen.getByText('Cargando...')).toBeInTheDocument();
  });

  it('muestra el estado vacío con el stub actual de Search', async () => {
    mockApi(() => json({ query: 'algebra', results: [], total: 0 }));
    renderPage();
    expect(await screen.findByText(/Sin resultados para/)).toBeInTheDocument();
  });

  it('sincroniza campo, URL y resultados al navegar hacia atrás', async () => {
    mockApi((url) => {
      const q = url.searchParams.get('q') ?? '';
      return json({
        results: [result(`result-${q}`, `Resultado de ${q}`)],
        page: 1,
        pageSize: PAGE_SIZE,
        total: 1,
      });
    });
    const client = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
    const user = userEvent.setup();
    render(
      <QueryClientProvider client={client}>
        <MemoryRouter initialEntries={['/search']}>
          <SearchHistoryControls />
        </MemoryRouter>
      </QueryClientProvider>
    );

    let searchInput = screen.getByLabelText('Buscar materiales');
    await user.type(searchInput, 'algebra');
    await user.click(screen.getByRole('button', { name: 'Buscar' }));
    expect(await screen.findByText('Resultado de algebra')).toBeInTheDocument();

    searchInput = screen.getByLabelText('Buscar materiales');
    await user.clear(searchInput);
    await user.type(searchInput, 'calculo');
    await user.click(screen.getByRole('button', { name: 'Buscar' }));
    expect(await screen.findByText('Resultado de calculo')).toBeInTheDocument();
    expect(searchInput).toHaveValue('calculo');

    searchInput = screen.getByLabelText('Buscar materiales');
    await user.clear(searchInput);
    await user.type(searchInput, 'borrador');

    await userEvent.click(
      screen.getByRole('button', { name: 'Navegar atrás' })
    );

    expect(await screen.findByText('Resultado de algebra')).toBeInTheDocument();
    expect(screen.getByLabelText('Buscar materiales')).toHaveValue('algebra');
    expect(screen.getByLabelText('URL actual')).toHaveTextContent(
      '?q=algebra&sort=recent'
    );

    await userEvent.click(
      screen.getByRole('button', { name: 'Navegar adelante' })
    );

    expect(await screen.findByText('Resultado de calculo')).toBeInTheDocument();
    expect(screen.getByLabelText('Buscar materiales')).toHaveValue('calculo');
    expect(screen.getByLabelText('URL actual')).toHaveTextContent(
      '?q=calculo&sort=recent'
    );
  });

  it('muestra el error y permite reintentar', async () => {
    let attempts = 0;
    mockApi(() => {
      attempts += 1;
      return attempts === 1
        ? json({}, 502)
        : json({ results: [result('a', 'Recuperado')], total: 1 });
    });
    renderPage();

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Error temporal en el servidor'
    );
    await userEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByText('Recuperado')).toBeInTheDocument();
  });
});
