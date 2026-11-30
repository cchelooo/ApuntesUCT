// @vitest-environment jsdom
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { LoginResponse } from '../../domain/auth/auth';
import { SessionContext } from '../../application/auth/session';
import { ModerationPage } from './ModerationPage';

const MATERIAL_ID = '22222222-2222-4222-8222-222222222222';
const OPERATION_ID = '33333333-3333-4333-8333-333333333333';
const material = {
  id: MATERIAL_ID,
  uploaderId: '11111111-1111-4111-8111-111111111111',
  title: 'Apuntes de prueba',
  description: 'Material para revisar',
  materialType: 'DOCUMENT',
  externalLink: null,
  status: 'PENDING_REVIEW',
  verified: false,
  revision: 4,
  currentVersionId: null,
  versions: [],
  createdAt: '2026-11-13T15:00:00Z',
  updatedAt: '2026-11-13T15:00:00Z',
};

const session: LoginResponse = {
  accessToken: 'moderator-token',
  tokenType: 'Bearer',
  expiresIn: 3600,
  user: {
    id: 'moderator-user',
    name: 'Moderación',
    email: 'moderator@uct.cl',
    role: 'MODERATOR',
    active: true,
  },
};

function renderModeration(
  fetchMock: ReturnType<typeof vi.fn>,
  initialEntry = '/moderation'
) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  render(
    <QueryClientProvider client={queryClient}>
      <SessionContext.Provider
        value={{
          session,
          notice: '',
          startSession: vi.fn(),
          logout: vi.fn(),
        }}
      >
        <MemoryRouter initialEntries={[initialEntry]}>
          <Routes>
            <Route path="/moderation" element={<ModerationPage />} />
            <Route
              path="/moderation/:materialId"
              element={<ModerationPage />}
            />
          </Routes>
        </MemoryRouter>
      </SessionContext.Provider>
    </QueryClientProvider>
  );
  return fetchMock;
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

describe('ModerationPage', () => {
  it('conserva la clave y el payload al reintentar una decisión tras perder la respuesta', async () => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    const uuid = vi
      .fn()
      .mockReturnValueOnce(OPERATION_ID)
      .mockReturnValueOnce('44444444-4444-4444-8444-444444444444');
    vi.stubGlobal('crypto', { randomUUID: uuid });
    const operation = {
      id: OPERATION_ID,
      materialId: MATERIAL_ID,
      actorId: session.user.id,
      action: 'APPROVE',
      reason: null,
      expectedRevision: 4,
      state: 'PENDING_APPLICATION',
      result: null,
      failure: null,
      createdAt: '2026-11-13T15:00:00Z',
      updatedAt: '2026-11-13T15:00:01Z',
    };
    let decisionAttempts = 0;
    const decisionRequests: Array<{ key: string | null; body: unknown }> = [];
    const fetchMock = vi.fn(async (input: string, init?: RequestInit) => {
      const url = String(input);
      if (url.includes('/moderation/materials?')) {
        return Response.json({
          items: [material],
          page: 1,
          pageSize: 20,
          total: 1,
        });
      }
      if (url.endsWith(`/moderation/materials/${MATERIAL_ID}`)) {
        return Response.json(material);
      }
      if (url.endsWith(`/moderation/materials/${MATERIAL_ID}/decisions`)) {
        decisionRequests.push({
          key: new Headers(init?.headers).get('Idempotency-Key'),
          body: JSON.parse(String(init?.body)),
        });
        decisionAttempts += 1;
        if (decisionAttempts === 1) throw new TypeError('Connection lost');
        return Response.json(operation, { status: 202 });
      }
      if (url.endsWith(`/moderation/operations/${OPERATION_ID}`)) {
        return Response.json(operation);
      }
      throw new Error(`Unexpected moderation URL: ${url}`);
    });
    vi.stubGlobal('fetch', fetchMock);

    renderModeration(fetchMock);
    fireEvent.click(
      await screen.findByRole('link', { name: /Apuntes de prueba/ })
    );
    fireEvent.click(
      await screen.findByRole('button', { name: 'Aprobar material' })
    );
    expect(
      await screen.findByText(/No se pudo conectar con Quality Service/)
    ).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Aprobar material' }));
    expect(
      await screen.findByText(/La decisión fue recibida y sigue en proceso/)
    ).toBeInTheDocument();

    expect(decisionRequests).toEqual([
      {
        key: OPERATION_ID,
        body: { action: 'APPROVE', expectedRevision: 4 },
      },
      {
        key: OPERATION_ID,
        body: { action: 'APPROVE', expectedRevision: 4 },
      },
    ]);
    expect(uuid).toHaveBeenCalledTimes(1);
  });

  it('muestra el enlace externo del material LINK en el detalle privado', async () => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    const linkMaterial = {
      ...material,
      materialType: 'LINK',
      externalLink: 'https://example.test/guia',
    };
    const fetchMock = vi.fn(async (input: string) => {
      const url = String(input);
      if (url.includes('/moderation/materials?')) {
        return Response.json({
          items: [linkMaterial],
          page: 1,
          pageSize: 20,
          total: 1,
        });
      }
      if (url.endsWith(`/moderation/materials/${MATERIAL_ID}`)) {
        return Response.json(linkMaterial);
      }
      throw new Error(`Unexpected moderation URL: ${url}`);
    });
    vi.stubGlobal('fetch', fetchMock);

    renderModeration(fetchMock);
    fireEvent.click(
      await screen.findByRole('link', { name: /Apuntes de prueba/ })
    );

    const externalLink = await screen.findByRole('link', {
      name: 'https://example.test/guia',
    });
    expect(externalLink).toHaveAttribute('href', 'https://example.test/guia');
    expect(externalLink).toHaveAttribute('target', '_blank');
    expect(
      screen.getByText('Este material se revisa mediante el enlace externo.')
    ).toBeInTheDocument();
  });

  it('regresa a una página válida cuando queda vacía la última página', async () => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    const fetchMock = vi.fn(async (input: string) => {
      const url = new URL(String(input));
      if (url.pathname.endsWith('/materials')) {
        const page = Number(url.searchParams.get('page'));
        return page === 2
          ? Response.json({ items: [], page: 2, pageSize: 20, total: 20 })
          : Response.json({
              items: [material],
              page: 1,
              pageSize: 20,
              total: 20,
            });
      }
      throw new Error(`Unexpected moderation URL: ${url}`);
    });
    vi.stubGlobal('fetch', fetchMock);

    renderModeration(fetchMock, '/moderation?page=2');

    expect(
      await screen.findByRole('link', { name: /Apuntes de prueba/ })
    ).toBeInTheDocument();
    expect(
      await screen.findByText('Página 1 de 1 · 20 materiales')
    ).toBeInTheDocument();
    await waitFor(() =>
      expect(fetchMock).toHaveBeenCalledWith(
        expect.stringContaining('page=1'),
        expect.objectContaining({ cache: 'no-store' })
      )
    );
    expect(
      screen.queryByText('La cola está vacía por ahora.')
    ).not.toBeInTheDocument();
  });

  it('solo confirma después de que la operación pasa de pendiente a aplicada', async () => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    let operationState = 'PENDING_APPLICATION';
    const fetchMock = vi.fn(async (input: string, init?: RequestInit) => {
      const url = String(input);
      if (url.includes('/moderation/materials?')) {
        return Response.json({
          items: [material],
          page: 1,
          pageSize: 20,
          total: 1,
        });
      }
      if (url.endsWith(`/moderation/materials/${MATERIAL_ID}`)) {
        return Response.json(material);
      }
      if (url.endsWith(`/moderation/materials/${MATERIAL_ID}/decisions`)) {
        expect(new Headers(init?.headers).get('Authorization')).toBe(
          'Bearer moderator-token'
        );
        expect(new Headers(init?.headers).get('Idempotency-Key')).toBe(
          OPERATION_ID
        );
        return Response.json(
          {
            id: OPERATION_ID,
            materialId: MATERIAL_ID,
            actorId: session.user.id,
            action: 'APPROVE',
            reason: null,
            expectedRevision: 4,
            state: 'PENDING_APPLICATION',
            result: null,
            failure: null,
            createdAt: '2026-11-13T15:00:00Z',
            updatedAt: '2026-11-13T15:00:00Z',
          },
          { status: 202 }
        );
      }
      if (url.endsWith(`/moderation/operations/${OPERATION_ID}`)) {
        return Response.json({
          id: OPERATION_ID,
          materialId: MATERIAL_ID,
          actorId: session.user.id,
          action: 'APPROVE',
          reason: null,
          expectedRevision: 4,
          state: operationState,
          result:
            operationState === 'APPLIED'
              ? {
                  materialId: MATERIAL_ID,
                  status: 'PUBLISHED',
                  verified: false,
                  revision: 5,
                }
              : null,
          failure: null,
          createdAt: '2026-11-13T15:00:00Z',
          updatedAt: '2026-11-13T15:00:01Z',
        });
      }
      throw new Error(`Unexpected moderation URL: ${url}`);
    });
    vi.stubGlobal('fetch', fetchMock);
    vi.stubGlobal('crypto', { randomUUID: () => OPERATION_ID });

    renderModeration(fetchMock);
    fireEvent.click(
      await screen.findByRole('link', { name: /Apuntes de prueba/ })
    );
    fireEvent.click(
      await screen.findByRole('button', { name: 'Aprobar material' })
    );

    expect(
      await screen.findByText(/Aún no se confirma su aplicación/)
    ).toBeInTheDocument();
    expect(
      screen.queryByText('Aprobación aplicada correctamente.')
    ).not.toBeInTheDocument();

    operationState = 'APPLIED';
    fireEvent.click(
      screen.getByRole('button', { name: 'Comprobar estado ahora' })
    );
    expect(
      await screen.findByText('Aprobación aplicada correctamente.')
    ).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledWith(
      expect.stringContaining('/quality/moderation/operations/'),
      expect.objectContaining({ cache: 'no-store' })
    );
  });
});
