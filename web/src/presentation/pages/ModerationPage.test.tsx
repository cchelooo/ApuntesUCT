// @vitest-environment jsdom
import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SessionProvider } from '../../application/auth/SessionProvider';
import { useSession } from '../../application/auth/session';
import { ModerationPage } from './ModerationPage';

const GATEWAY = 'https://gateway.test/api/v1';
const MATERIAL_ID = '11111111-1111-4111-8111-111111111111';
const OPERATION_ID = '33333333-3333-4333-8333-333333333333';
const material = {
  id: MATERIAL_ID,
  uploaderId: '22222222-2222-4222-8222-222222222222',
  revision: 3,
  status: 'PENDING_REVIEW',
  verified: false,
  title: 'Apunte pendiente',
  description: 'Material para revisar',
  materialType: 'SUMMARY',
  externalLink: null,
  currentVersionId: null,
  versions: [],
  createdAt: '2026-10-01T12:00:00.000Z',
  updatedAt: '2026-10-01T12:00:00.000Z',
};

function SessionControls() {
  const { startSession } = useSession();
  return (
    <button
      onClick={() =>
        startSession({
          accessToken: 'moderator-token',
          tokenType: 'Bearer',
          expiresIn: 3600,
          user: {
            id: '44444444-4444-4444-8444-444444444444',
            name: 'Moderadora',
            email: 'mod@uct.cl',
            role: 'MODERATOR',
            active: true,
          },
        })
      }
    >
      Iniciar sesión moderadora
    </button>
  );
}

function renderPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  render(
    <QueryClientProvider client={queryClient}>
      <SessionProvider>
        <MemoryRouter>
          <SessionControls />
          <ModerationPage />
        </MemoryRouter>
      </SessionProvider>
    </QueryClientProvider>
  );
}

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

describe('ModerationPage', () => {
  it('solo confirma después de que Quality marque aplicada la operación y refresca la cola', async () => {
    vi.stubEnv('VITE_API_URL', GATEWAY);
    let resolveOperation!: (response: Response) => void;
    let queueRequests = 0;
    const fetchMock = vi.fn((input: RequestInfo | URL, init?: RequestInit) => {
      const url = new URL(String(input));
      if (url.pathname.endsWith('/quality/moderation/materials')) {
        queueRequests += 1;
        const items = queueRequests === 1 ? [material] : [];
        return Promise.resolve(
          Response.json({
            items,
            page: 1,
            pageSize: 10,
            total: items.length,
          })
        );
      }
      if (url.pathname.endsWith(`/materials/${MATERIAL_ID}`))
        return Promise.resolve(Response.json(material));
      if (url.pathname.endsWith('/decisions')) {
        expect(init?.method).toBe('POST');
        return Promise.resolve(
          Response.json(
            {
              id: OPERATION_ID,
              materialId: MATERIAL_ID,
              action: 'APPROVE',
              reason: null,
              expectedRevision: 3,
              state: 'PENDING_APPLICATION',
            },
            { status: 202 }
          )
        );
      }
      if (url.pathname.endsWith(`/operations/${OPERATION_ID}`))
        return new Promise<Response>((resolve) => {
          resolveOperation = resolve;
        });
      throw new Error(`Unexpected moderation URL: ${url}`);
    });
    vi.stubGlobal('fetch', fetchMock);
    renderPage();
    await userEvent.click(screen.getByRole('button', { name: 'Iniciar sesión moderadora' }));
    await userEvent.click(await screen.findByRole('button', { name: /Apunte pendiente/ }));
    await userEvent.click(await screen.findByRole('button', { name: 'Aprobar' }));

    expect(await screen.findByText(/esperando que Quality Service la aplique/i)).toBeInTheDocument();
    expect(screen.queryByText('Material aprobado correctamente.')).not.toBeInTheDocument();
    await waitFor(() => expect(resolveOperation).toBeTypeOf('function'));

    resolveOperation(
      Response.json({
        id: OPERATION_ID,
        materialId: MATERIAL_ID,
        action: 'APPROVE',
        reason: null,
        expectedRevision: 3,
        state: 'APPLIED',
        failure: null,
      })
    );

    expect(await screen.findByText('Material aprobado correctamente.')).toBeInTheDocument();
    await waitFor(() => expect(queueRequests).toBeGreaterThan(1));
    expect(await screen.findByText('No hay materiales pendientes de revisión.')).toBeInTheDocument();
  });
});
