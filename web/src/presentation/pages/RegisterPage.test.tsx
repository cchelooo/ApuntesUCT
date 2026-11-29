// @vitest-environment jsdom

import { fireEvent, render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { RegisterPage } from './RegisterPage';

function renderPage() {
  render(
    <QueryClientProvider client={new QueryClient()}>
      <MemoryRouter>
        <RegisterPage />
      </MemoryRouter>
    </QueryClientProvider>
  );
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

describe('RegisterPage', () => {
  it('retira la alerta al corregir todos los campos sin volver a enviar', () => {
    renderPage();
    fireEvent.click(screen.getByRole('button', { name: 'Crear cuenta' }));
    for (const [label, value] of [
      ['Nombre completo', 'Persona de prueba'],
      ['Correo electrónico', 'persona@uct.cl'],
      ['Contraseña', 'clave-segura-123'],
    ]) {
      fireEvent.change(screen.getByLabelText(label), { target: { value } });
    }
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  });

  it('muestra errores claros para los campos obligatorios', () => {
    renderPage();

    fireEvent.click(screen.getByRole('button', { name: 'Crear cuenta' }));

    expect(screen.getByRole('alert')).toHaveTextContent(
      'Revisa los campos indicados antes de continuar.'
    );
    expect(screen.getByText('Ingresa tu nombre completo.')).toBeInTheDocument();
    expect(
      screen.getByText('Ingresa tu correo electrónico.')
    ).toBeInTheDocument();
    expect(screen.getByText('Ingresa una contraseña.')).toBeInTheDocument();
    expect(screen.getByLabelText('Nombre completo')).toHaveAttribute(
      'aria-invalid',
      'true'
    );
  });

  it('valida correo, contraseña y anuncia cuando los campos están completos', async () => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1');
    vi.stubGlobal(
      'fetch',
      vi
        .fn()
        .mockResolvedValue(
          new Response(
            JSON.stringify({
              user: {
                id: 'test-user',
                name: 'Valentina',
                email: 'valentina@uct.cl',
                role: 'STUDENT',
                active: true,
              },
            }),
            { status: 201 }
          )
        )
    );
    renderPage();

    fireEvent.change(screen.getByLabelText('Nombre completo'), {
      target: { value: 'Valentina Torres' },
    });
    fireEvent.change(screen.getByLabelText('Correo electrónico'), {
      target: { value: 'correo-invalido' },
    });
    fireEvent.change(screen.getByLabelText('Contraseña'), {
      target: { value: '123' },
    });
    fireEvent.click(screen.getByRole('button', { name: 'Crear cuenta' }));

    expect(
      screen.getByText('Ingresa un correo electrónico válido.')
    ).toBeInTheDocument();
    expect(
      screen.getByText('La contraseña debe tener al menos 8 caracteres.')
    ).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText('Correo electrónico'), {
      target: { value: 'valentina@uct.cl' },
    });
    fireEvent.change(screen.getByLabelText('Contraseña'), {
      target: { value: 'clave-segura-123' },
    });
    fireEvent.click(screen.getByRole('button', { name: 'Crear cuenta' }));

    expect(await screen.findByRole('status')).toHaveTextContent(
      'Cuenta creada correctamente. Ya puedes iniciar sesión.'
    );
  });
});
