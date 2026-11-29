// @vitest-environment jsdom
import { fireEvent, render, screen } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SessionProvider } from '../../application/auth/SessionProvider';
import { LoginPage } from './LoginPage';
import { RegisterPage } from './RegisterPage';

function setup(register = true) {
  render(
    <QueryClientProvider client={new QueryClient()}>
      <SessionProvider>
        <MemoryRouter>
          {register ? <RegisterPage /> : <LoginPage />}
        </MemoryRouter>
      </SessionProvider>
    </QueryClientProvider>
  );
}
function field(label: string, value: string) {
  fireEvent.change(screen.getByLabelText(label), { target: { value } });
}
function fill() {
  field('Nombre completo', '  Persona Prueba  ');
  field('Correo electrónico', '  PERSONA@ALU.UCT.CL  ');
  field('Contraseña', ' clave exacta ');
}
beforeEach(() => vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1'));
afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});
describe('formularios de autenticación', () => {
  it.each([true, false])(
    'rechaza correo externo (registro: %s) sin llamar a la API',
    (register) => {
      const fetchMock = vi.fn();
      vi.stubGlobal('fetch', fetchMock);
      setup(register);
      if (register) field('Nombre completo', 'Persona Prueba');
      field('Correo electrónico', 'persona@uct.cl.example.org');
      field('Contraseña', 'password123');
      fireEvent.click(
        screen.getByRole('button', {
          name: register ? 'Crear cuenta' : 'Ingresar',
        })
      );
      expect(
        screen.getByText('Usa un correo institucional @uct.cl o @alu.uct.cl.')
      ).toBeInTheDocument();
      expect(fetchMock).not.toHaveBeenCalled();
    }
  );
  it('no acepta login exitoso con contrato incompleto', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('{}')));
    setup(false);
    field('Correo electrónico', 'persona@uct.cl');
    field('Contraseña', 'password');
    fireEvent.click(screen.getByRole('button', { name: 'Ingresar' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No fue posible iniciar sesión'
    );
  });
  it('registro bloquea doble envío, normaliza datos y permite reintentar duplicados', async () => {
    let resolve!: (response: Response) => void;
    const fetchMock = vi.fn().mockImplementation(
      () =>
        new Promise<Response>((done) => {
          resolve = done;
        })
    );
    vi.stubGlobal('fetch', fetchMock);
    setup();
    fill();
    fireEvent.click(screen.getByRole('button', { name: 'Crear cuenta' }));
    const pending = await screen.findByRole('button', {
      name: 'Creando cuenta...',
    });
    expect(pending).toBeDisabled();
    fireEvent.click(pending);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0][0]).toBe(
      'https://gateway.test/api/v1/auth/register'
    );
    expect(JSON.parse(fetchMock.mock.calls[0][1].body)).toEqual({
      name: 'Persona Prueba',
      email: 'persona@alu.uct.cl',
      password: ' clave exacta ',
    });
    resolve(new Response('{}', { status: 409 }));
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Ya existe una cuenta'
    );
    expect(screen.getByRole('button', { name: 'Crear cuenta' })).toBeEnabled();
  });
  it.each([
    ['Nombre completo', 'ab', 'El nombre debe tener entre 3 y 100 caracteres.'],
    [
      'Nombre completo',
      'x'.repeat(101),
      'El nombre debe tener entre 3 y 100 caracteres.',
    ],
    ['Contraseña', '        ', 'Ingresa una contraseña.'],
    [
      'Contraseña',
      'x'.repeat(129),
      'La contraseña no puede superar los 128 caracteres.',
    ],
  ])('respeta límites de %s', (label, value, message) => {
    setup();
    fill();
    field(label, value);
    fireEvent.click(screen.getByRole('button', { name: 'Crear cuenta' }));
    expect(screen.getByText(message)).toBeInTheDocument();
  });
  it('login exige campos obligatorios', () => {
    setup(false);
    fireEvent.click(screen.getByRole('button', { name: 'Ingresar' }));
    expect(screen.getByRole('alert')).toHaveTextContent(
      'completa tu correo y contraseña'
    );
  });
});
