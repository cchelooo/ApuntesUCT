// @vitest-environment jsdom
import { act, fireEvent, render, screen } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SessionProvider } from './SessionProvider';
import { useSession } from './session';
import { GuestOnly, RequireModerator, RequireSession } from './SessionRoutes';

function Controls() {
  const { startSession, logout, notice } = useSession();
  return (
    <>
      <p role="status">{notice}</p>
      <button
        onClick={() =>
          startSession({
            accessToken: 'test-token',
            tokenType: 'Bearer',
            expiresIn: 2,
            user: {
              id: 'test-user',
              name: 'Prueba',
              email: 'test@uct.cl',
              role: 'STUDENT',
              active: true,
            },
          })
        }
      >
        Entrar prueba
      </button>
      <button
        onClick={() =>
          startSession({
            accessToken: 'moderator-token',
            tokenType: 'Bearer',
            expiresIn: 2,
            user: {
              id: 'moderator-user',
              name: 'Moderación',
              email: 'moderator@uct.cl',
              role: 'MODERATOR',
              active: true,
            },
          })
        }
      >
        Entrar moderador
      </button>
      <button onClick={logout}>Salir prueba</button>
    </>
  );
}
function renderRoutes(path: string, state?: object) {
  const client = new QueryClient();
  client.setQueryData(['private'], 'cached data');
  render(
    <QueryClientProvider client={client}>
      <SessionProvider>
        <MemoryRouter initialEntries={[{ pathname: path, state }]}>
          <Controls />
          <Routes>
            <Route element={<GuestOnly />}>
              <Route path="/login" element={<h1>Login</h1>} />
            </Route>
            <Route element={<RequireSession />}>
              <Route path="/profile" element={<h1>Perfil privado</h1>} />
              <Route path="/library" element={<h1>Biblioteca privada</h1>} />
              <Route element={<RequireModerator />}>
                <Route path="/moderation" element={<h1>Cola privada</h1>} />
              </Route>
            </Route>
          </Routes>
        </MemoryRouter>
      </SessionProvider>
    </QueryClientProvider>
  );
  return client;
}
afterEach(() => vi.useRealTimers());
describe('navegación de sesión', () => {
  it('protege rutas, retorna al destino y limpia caché al salir', async () => {
    const client = renderRoutes('/library');
    expect(screen.getByRole('heading')).toHaveTextContent('Login');
    fireEvent.click(screen.getByText('Entrar prueba'));
    expect(await screen.findByText('Biblioteca privada')).toBeInTheDocument();
    client.setQueryData(['private'], 'new data');
    fireEvent.click(screen.getByText('Salir prueba'));
    expect(await screen.findByRole('heading')).toHaveTextContent('Login');
    expect(client.getQueryData(['private'])).toBeUndefined();
    expect(screen.getByRole('status')).toHaveTextContent('Sesión cerrada');
  });
  it('descarta destinos externos', async () => {
    renderRoutes('/login', { from: '//external.example' });
    fireEvent.click(screen.getByText('Entrar prueba'));
    expect(await screen.findByText('Perfil privado')).toBeInTheDocument();
  });
  it('impide el acceso de STUDENT y permite el de MODERATOR', async () => {
    renderRoutes('/moderation');
    fireEvent.click(screen.getByText('Entrar prueba'));
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Solo usuarios moderadores o administradores'
    );

    fireEvent.click(screen.getByText('Entrar moderador'));
    expect(await screen.findByRole('heading')).toHaveTextContent(
      'Cola privada'
    );
  });
  it('expira la sesión y vuelve al login', () => {
    vi.useFakeTimers();
    renderRoutes('/profile');
    fireEvent.click(screen.getByText('Entrar prueba'));
    expect(screen.getByRole('heading')).toHaveTextContent('Perfil privado');
    act(() => vi.advanceTimersByTime(2000));
    expect(screen.getByRole('heading')).toHaveTextContent('Login');
    expect(screen.getByRole('status')).toHaveTextContent('Tu sesión expiró');
  });
});
