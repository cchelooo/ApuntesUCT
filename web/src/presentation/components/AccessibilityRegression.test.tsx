import { act, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter } from 'react-router-dom';
import { describe, expect, it, vi } from 'vitest';
import { SessionProvider } from '../../application/auth/SessionProvider';
import { MainLayout } from '../layouts/MainLayout';
import { ModerationPanel } from './moderation/ModerationPanel';
import { MaterialReport } from '../../components/MaterialReport';

describe('Regresión de accesibilidad Web', () => {
  it('el primer Tab ofrece saltar la navegación y Enter enfoca main', async () => {
    const user = userEvent.setup();
    render(
      <QueryClientProvider client={new QueryClient()}>
        <MemoryRouter>
          <SessionProvider>
            <MainLayout />
          </SessionProvider>
        </MemoryRouter>
      </QueryClientProvider>
    );
    await user.tab();
    expect(
      screen.getByRole('link', { name: 'Saltar al contenido' })
    ).toHaveFocus();
    await user.keyboard('{Enter}');
    expect(screen.getByRole('main')).toHaveFocus();
    expect(
      screen.getByRole('navigation', { name: 'Navegación principal' })
    ).toBeInTheDocument();
  });
  it('rechazo sin motivo enfoca y describe el campo sin enviar la decisión', async () => {
    const user = userEvent.setup();
    const adapter = { submitDecision: vi.fn(), getOperation: vi.fn() };
    render(
      <QueryClientProvider client={new QueryClient()}>
        <ModerationPanel
          materialId="m1"
          accessToken="token"
          role="ADMIN"
          expectedRevision={1}
          adapter={adapter}
        />
      </QueryClientProvider>
    );
    screen.getByRole('button', { name: 'Rechazar' }).focus();
    await user.keyboard('{Enter}');
    const reason = screen.getByLabelText('Motivo del rechazo');
    expect(reason).toHaveFocus();
    expect(reason).toHaveAttribute('aria-invalid', 'true');
    expect(reason).toHaveAccessibleDescription(
      'Completa este campo con el motivo del rechazo.'
    );
    expect(adapter.submitDecision).not.toHaveBeenCalled();
    await user.type(reason, 'Contenido incorrecto');
    expect(reason).toHaveAttribute('aria-invalid', 'false');
  });
  it('reporte pendiente retiene Tab/Shift+Tab y el error permite volver al disparador', async () => {
    const user = userEvent.setup();
    let reject!: (error: Error) => void;
    const adapter = {
      submitReport: vi.fn(
        () =>
          new Promise<never>((_resolve, rejectPromise) => {
            reject = rejectPromise;
          })
      ),
    };
    render(
      <MaterialReport materialId="m1" accessToken="token" adapter={adapter} />
    );
    const trigger = screen.getByRole('button', { name: 'Reportar problema' });
    await user.click(trigger);
    const reason = screen.getByLabelText('Motivo del reporte');
    const option = screen
      .getAllByRole('option')
      .find((el) => !(el as HTMLOptionElement).disabled)!;
    await user.selectOptions(reason, option);
    await user.click(screen.getByRole('button', { name: 'Enviar reporte' }));
    const dialog = screen.getByRole('dialog');
    expect(dialog).toHaveFocus();
    await user.tab();
    expect(dialog).toHaveFocus();
    await user.tab({ shift: true });
    expect(dialog).toHaveFocus();
    await act(async () => reject(new Error('fallo controlado')));
    expect(screen.getByRole('alert')).toHaveTextContent('No se pudo enviar');
    await user.tab();
    expect(reason).toHaveFocus();
    await user.keyboard('{Escape}');
    expect(trigger).toHaveFocus();
  });
});
