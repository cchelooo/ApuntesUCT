// @vitest-environment jsdom
import { fireEvent, render, screen, within } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { describe, expect, it } from 'vitest';
import { SessionProvider } from '../../application/auth/SessionProvider';
import { useSession } from '../../application/auth/session';
import {
  GuestOnly,
  RequireSession,
} from '../../application/auth/SessionRoutes';
import { MainLayout } from './MainLayout';

function AuthTrigger({ role }: { role: 'STUDENT' | 'MODERATOR' | 'ADMIN' }) {
  const { startSession } = useSession();
  return (
    <button
      type="button"
      onClick={() =>
        startSession({
          accessToken: `${role.toLowerCase()}-token`,
          tokenType: 'Bearer',
          expiresIn: 3600,
          user: {
            id: `user-${role.toLowerCase()}`,
            name: 'Usuario Prueba',
            email: 'usuario@uct.cl',
            role,
            active: true,
          },
        })
      }
    >
      Simular sesión {role}
    </button>
  );
}

function renderLayout(
  initialPath: string,
  role: 'STUDENT' | 'MODERATOR' | 'ADMIN' = 'STUDENT'
) {
  const client = new QueryClient();
  render(
    <QueryClientProvider client={client}>
      <SessionProvider>
        <MemoryRouter initialEntries={[initialPath]}>
          <AuthTrigger role={role} />
          <Routes>
            <Route element={<MainLayout />}>
              <Route path="/" element={<h1>Inicio</h1>} />
              <Route element={<RequireSession />}>
                <Route path="/profile" element={<h1>Perfil protegido</h1>} />
                <Route path="/moderation" element={<h1>Panel moderación</h1>} />
              </Route>
            </Route>
            <Route element={<GuestOnly />}>
              <Route path="/login" element={<h1>Login</h1>} />
            </Route>
          </Routes>
        </MemoryRouter>
      </SessionProvider>
    </QueryClientProvider>
  );
}

describe('MainLayout - sesión, cierre de sesión y roles', () => {
  it('bloquea rutas protegidas cuando no hay sesión', () => {
    renderLayout('/profile');

    expect(screen.getByRole('heading', { name: 'Login' })).toBeInTheDocument();
  });

  it('muestra opciones de invitado cuando no hay sesión', () => {
    renderLayout('/');
    const nav = within(screen.getByRole('navigation'));

    expect(nav.getByRole('link', { name: 'Ingresar' })).toBeInTheDocument();
    expect(nav.getByRole('link', { name: 'Crear cuenta' })).toBeInTheDocument();
    expect(
      nav.queryByRole('button', { name: 'Cerrar sesión' })
    ).not.toBeInTheDocument();
    expect(
      nav.queryByRole('link', { name: 'Moderación' })
    ).not.toBeInTheDocument();
  });

  it('oculta Moderación a STUDENT y permite cerrar sesión bloqueando acciones protegidas', async () => {
    renderLayout('/profile', 'STUDENT');

    fireEvent.click(screen.getByText('Simular sesión STUDENT'));

    expect(
      await screen.findByRole('heading', { name: 'Perfil protegido' })
    ).toBeInTheDocument();
    expect(
      screen.queryByRole('link', { name: 'Moderación' })
    ).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Cerrar sesión' }));

    expect(
      await screen.findByRole('heading', { name: 'Login' })
    ).toBeInTheDocument();
    expect(
      screen.queryByRole('heading', { name: 'Perfil protegido' })
    ).not.toBeInTheDocument();
  });

  it.each(['MODERATOR', 'ADMIN'] as const)(
    'muestra el enlace de Moderación para el rol %s',
    async (role) => {
      renderLayout('/', role);

      fireEvent.click(screen.getByText(`Simular sesión ${role}`));

      expect(
        await screen.findByRole('link', { name: 'Moderación' })
      ).toHaveAttribute('href', '/moderation');
      expect(
        screen.getByRole('button', { name: 'Cerrar sesión' })
      ).toBeInTheDocument();
    }
  );
});
