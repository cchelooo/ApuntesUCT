import { act, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  onlineManager,
  QueryClient,
  QueryClientProvider,
} from '@tanstack/react-query';
import type { ReactElement } from 'react';
import { describe, expect, it, vi } from 'vitest';
import type { ModerationAdapter } from '../../../domain/moderation/moderation';
import { ModerationPanel } from './ModerationPanel';

function renderWithQueryClient(element: ReactElement) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false, gcTime: 0 } },
  });
  return render(
    <QueryClientProvider client={queryClient}>{element}</QueryClientProvider>
  );
}

function createAdapter(): ModerationAdapter {
  return {
    submitDecision: vi.fn(async () => ({
      httpStatus: 202,
      state: 'PENDING_APPLICATION' as const,
      operationId: 'operation-1',
      result: null,
      failure: null,
    })),
    getOperation: vi.fn(async (request) => ({
      operationId: request.operationId,
      materialId: request.materialId,
      action: request.action,
      state: 'PENDING_APPLICATION' as const,
      result: null,
      failure: null,
    })),
  };
}

describe('ModerationPanel', () => {
  it('oculta las acciones para usuarios sin rol administrativo', () => {
    const adapter = createAdapter();

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="STUDENT"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    expect(
      screen.getByText(
        'Solo usuarios MODERATOR o ADMIN pueden moderar materiales.'
      )
    ).toBeInTheDocument();
    expect(
      screen.queryByRole('button', { name: 'Aprobar' })
    ).not.toBeInTheDocument();
    expect(
      screen.queryByRole('button', { name: 'Rechazar' })
    ).not.toBeInTheDocument();
    expect(adapter.submitDecision).not.toHaveBeenCalled();
  });

  it('aprueba y muestra que la operación quedó pendiente de aplicación', async () => {
    const user = userEvent.setup();
    const adapter = createAdapter();

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="MODERATOR"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));

    expect(
      await screen.findByText('Seguimiento de la decisión en curso.')
    ).toBeInTheDocument();
    expect(
      screen.getByRole('button', { name: 'Detener seguimiento' })
    ).toBeEnabled();
    expect(adapter.submitDecision).toHaveBeenCalledWith(
      expect.objectContaining({
        materialId: 'material-1',
        action: 'APPROVE',
        expectedRevision: 4,
      })
    );
  });

  it('sigue una operación pendiente hasta aplicar sin volver a enviar la decisión', async () => {
    const user = userEvent.setup();
    let statusCalls = 0;
    const onDecisionApplied = vi.fn();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 202,
        state: 'PENDING_APPLICATION' as const,
        operationId: 'operation-follow',
        result: null,
        failure: null,
      })),
      getOperation: vi.fn(async (request) => {
        statusCalls += 1;
        const applied = statusCalls > 1;
        return {
          operationId: request.operationId,
          materialId: request.materialId,
          action: request.action,
          state: applied
            ? ('APPLIED' as const)
            : ('PENDING_APPLICATION' as const),
          result: applied
            ? {
                materialId: request.materialId,
                status: 'PUBLISHED',
                verified: false,
                revision: 5,
              }
            : null,
          failure: null,
        };
      }),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="MODERATOR"
        expectedRevision={4}
        adapter={adapter}
        onDecisionApplied={onDecisionApplied}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));

    expect(
      await screen.findByText('Material aprobado.', {}, { timeout: 5000 })
    ).toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledTimes(1);
    expect(adapter.getOperation).toHaveBeenCalledTimes(2);
    expect(onDecisionApplied).toHaveBeenCalledWith('APPROVE');
  });

  it('permite detener el seguimiento sin cancelar ni reenviar la decisión', async () => {
    const user = userEvent.setup();
    const adapter = createAdapter();

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="MODERATOR"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));
    await screen.findByRole('button', { name: 'Detener seguimiento' });
    expect(adapter.getOperation).toHaveBeenCalledTimes(1);

    await user.click(
      screen.getByRole('button', { name: 'Detener seguimiento' })
    );
    expect(
      await screen.findByText(/Seguimiento detenido; la decisión puede seguir/)
    ).toBeInTheDocument();
    await new Promise((resolve) => setTimeout(resolve, 1100));

    expect(adapter.getOperation).toHaveBeenCalledTimes(1);
    expect(adapter.submitDecision).toHaveBeenCalledTimes(1);
    expect(
      screen.getByRole('button', { name: 'Reanudar seguimiento' })
    ).toBeEnabled();
  });

  it('permite reintentar el seguimiento tras un error y refleja el resultado', async () => {
    const user = userEvent.setup();
    let statusCalls = 0;
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 202,
        state: 'PENDING_APPLICATION' as const,
        operationId: 'operation-retry',
        result: null,
        failure: null,
      })),
      getOperation: vi.fn(async (request) => {
        statusCalls += 1;
        if (statusCalls === 1) {
          throw Object.assign(new Error('Servicio de estado no disponible'), {
            status: 503,
          });
        }
        return {
          operationId: request.operationId,
          materialId: request.materialId,
          action: request.action,
          state: 'APPLIED' as const,
          result: {
            materialId: request.materialId,
            status: 'PUBLISHED',
            verified: false,
            revision: 5,
          },
          failure: null,
        };
      }),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="ADMIN"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Servicio de estado no disponible'
    );
    await user.click(
      screen.getByRole('button', { name: 'Reintentar seguimiento' })
    );

    expect(
      await screen.findByText('Material aprobado.', {}, { timeout: 3000 })
    ).toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledTimes(1);
    expect(adapter.getOperation).toHaveBeenCalledTimes(2);
  });

  it('muestra el fallo terminal reportado por la operación sin confirmar éxito', async () => {
    const user = userEvent.setup();
    const onDecisionApplied = vi.fn();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 202,
        state: 'PENDING_APPLICATION' as const,
        operationId: 'operation-failed',
        result: null,
        failure: null,
      })),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'FAILED' as const,
        result: null,
        failure: {
          statusCode: 409,
          code: 'STALE_REVISION',
          message:
            'El material cambió desde que lo consultaste. Actualiza el detalle antes de decidir nuevamente.',
        },
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="ADMIN"
        expectedRevision={4}
        adapter={adapter}
        onDecisionApplied={onDecisionApplied}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));

    expect(
      await screen.findByText(
        'El material cambió desde que lo consultaste. Actualiza el detalle antes de decidir nuevamente.'
      )
    ).toBeInTheDocument();
    expect(screen.queryByText('Material aprobado.')).not.toBeInTheDocument();
    expect(onDecisionApplied).not.toHaveBeenCalled();
    expect(adapter.submitDecision).toHaveBeenCalledTimes(1);
  });

  it('rechaza con motivo obligatorio y confirma una respuesta aplicada', async () => {
    const user = userEvent.setup();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 200,
        state: 'APPLIED' as const,
        operationId: 'operation-2',
        result: {
          materialId: 'material-1',
          status: 'REJECTED',
          verified: false,
          revision: 8,
        },
        failure: null,
      })),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="ADMIN"
        expectedRevision={7}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Rechazar' }));
    expect(
      await screen.findByText(
        'Indica el motivo obligatorio para rechazar el material.'
      )
    ).toBeInTheDocument();

    await user.type(
      screen.getByRole('textbox', { name: 'Motivo del rechazo' }),
      'Contenido incorrecto'
    );
    await user.click(screen.getByRole('button', { name: 'Rechazar' }));

    expect(await screen.findByText('Material rechazado.')).toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledWith(
      expect.objectContaining({
        action: 'REJECT',
        reason: 'Contenido incorrecto',
        expectedRevision: 7,
      })
    );
  });

  it('solicita confirmación antes de verificar y solo confirma la respuesta aplicada', async () => {
    const user = userEvent.setup();
    const materialId = 'material-published';
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 200,
        state: 'APPLIED' as const,
        operationId: 'operation-verify',
        result: {
          materialId,
          status: 'PUBLISHED',
          verified: true,
          revision: 5,
        },
        failure: null,
      })),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId={materialId}
        accessToken="session-token"
        role="MODERATOR"
        materialStatus="PUBLISHED"
        verified={false}
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(
      screen.getByRole('button', { name: 'Verificar material' })
    );
    expect(screen.getByRole('alertdialog')).toHaveTextContent(
      '¿Confirmas la verificación administrativa de este material?'
    );
    expect(adapter.submitDecision).not.toHaveBeenCalled();
    expect(screen.queryByText('Material verificado.')).not.toBeInTheDocument();

    await user.click(
      screen.getByRole('button', { name: 'Confirmar verificación' })
    );

    expect(await screen.findByText('Material verificado.')).toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledWith(
      expect.objectContaining({
        materialId,
        action: 'VERIFY',
        expectedRevision: 4,
      })
    );
  });

  it('requiere motivo y confirmación antes del retiro administrativo', async () => {
    const user = userEvent.setup();
    const materialId = 'material-retired';
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 200,
        state: 'APPLIED' as const,
        operationId: 'operation-retire',
        result: {
          materialId,
          status: 'RETIRED',
          verified: false,
          revision: 5,
        },
        failure: null,
      })),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId={materialId}
        accessToken="session-token"
        role="ADMIN"
        materialStatus="PUBLISHED"
        verified
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Retirar material' }));
    expect(screen.getByRole('alertdialog')).toHaveTextContent(
      '¿Confirmas retirar administrativamente este material?'
    );
    const confirmButton = screen.getByRole('button', {
      name: 'Confirmar retiro',
    });
    expect(confirmButton).toBeDisabled();
    expect(adapter.submitDecision).not.toHaveBeenCalled();

    await user.type(
      screen.getByRole('textbox', {
        name: 'Motivo del retiro administrativo (obligatorio)',
      }),
      'Material obsoleto'
    );
    expect(confirmButton).toBeEnabled();
    await user.click(confirmButton);

    expect(
      await screen.findByText('Material retirado administrativamente.')
    ).toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledWith(
      expect.objectContaining({
        materialId,
        action: 'RETIRE',
        reason: 'Material obsoleto',
        expectedRevision: 4,
      })
    );
  });

  it.each([
    [401, 'Tu sesión venció o no es válida'],
    [403, 'No tienes permisos administrativos para realizar esta acción'],
  ])('no confirma verificación ante HTTP %s', async (status, message) => {
    const user = userEvent.setup();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => {
        throw Object.assign(new Error('Error administrativo'), { status });
      }),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-published"
        accessToken="session-token"
        role="MODERATOR"
        materialStatus="PUBLISHED"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(
      screen.getByRole('button', { name: 'Verificar material' })
    );
    await user.click(
      screen.getByRole('button', { name: 'Confirmar verificación' })
    );

    expect(await screen.findByRole('alert')).toHaveTextContent(message);
    expect(screen.queryByText('Material verificado.')).not.toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledTimes(1);
  });

  it('no confirma verificación si falla la comunicación', async () => {
    const user = userEvent.setup();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => {
        throw new TypeError('Failed to fetch');
      }),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-published"
        accessToken="session-token"
        role="ADMIN"
        materialStatus="PUBLISHED"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(
      screen.getByRole('button', { name: 'Verificar material' })
    );
    await user.click(
      screen.getByRole('button', { name: 'Confirmar verificación' })
    );

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No se pudo conectar con el servicio de moderación.'
    );
    expect(screen.queryByText('Material verificado.')).not.toBeInTheDocument();
  });

  it('muestra el estado de carga y deshabilita ambas acciones', async () => {
    const user = userEvent.setup();
    let resolveDecision!: (receipt: {
      httpStatus: number;
      state: 'APPLIED';
      operationId: string;
      result: null;
      failure: null;
    }) => void;
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(
        () =>
          new Promise<{
            httpStatus: number;
            state: 'APPLIED';
            operationId: string;
            result: null;
            failure: null;
          }>((resolve) => {
            resolveDecision = resolve;
          })
      ),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="MODERATOR"
        expectedRevision={2}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));
    expect(
      screen.getByRole('button', { name: 'Procesando...' })
    ).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();

    resolveDecision({
      httpStatus: 200,
      state: 'APPLIED',
      operationId: 'operation-3',
      result: null,
      failure: null,
    });
    expect(await screen.findByText('Material aprobado.')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Aprobar' })).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
  });

  it('no confirma el rechazo si el servicio responde con error', async () => {
    const user = userEvent.setup();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => {
        throw Object.assign(new Error('Servicio de moderación no disponible'), {
          status: 500,
        });
      }),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="ADMIN"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.type(
      screen.getByRole('textbox', { name: 'Motivo del rechazo' }),
      'Contenido incorrecto'
    );
    await user.click(screen.getByRole('button', { name: 'Rechazar' }));

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'No se pudo completar la solicitud de moderación (HTTP 500)'
    );
    expect(screen.queryByText('Material rechazado.')).not.toBeInTheDocument();
    expect(adapter.submitDecision).toHaveBeenCalledWith(
      expect.objectContaining({ action: 'REJECT' })
    );
  });

  it('nunca anuncia éxito ante HTTP 403', async () => {
    const user = userEvent.setup();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => {
        throw Object.assign(new Error('Respuesta prohibida'), { status: 403 });
      }),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="MODERATOR"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));

    expect(
      await screen.findByText(
        'No tienes permisos administrativos para realizar esta acción.'
      )
    ).toBeInTheDocument();
    expect(screen.queryByText('Material aprobado.')).not.toBeInTheDocument();
  });

  it('muestra un error para una operación fallida', async () => {
    const user = userEvent.setup();
    const adapter: ModerationAdapter = {
      submitDecision: vi.fn(async () => ({
        httpStatus: 200,
        state: 'FAILED' as const,
        operationId: 'operation-4',
        result: null,
        failure: {
          statusCode: 409,
          code: 'STALE_REVISION',
          message: 'Revisión obsoleta.',
        },
      })),
      getOperation: vi.fn(async (request) => ({
        operationId: request.operationId,
        materialId: request.materialId,
        action: request.action,
        state: 'PENDING_APPLICATION' as const,
        result: null,
        failure: null,
      })),
    };

    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="session-token"
        role="ADMIN"
        expectedRevision={4}
        adapter={adapter}
      />
    );

    await user.click(screen.getByRole('button', { name: 'Aprobar' }));
    expect(
      await screen.findByText(
        'El material cambió desde que lo consultaste. Actualiza el detalle antes de decidir nuevamente.'
      )
    ).toBeInTheDocument();
  });
});

it.each(['APPROVE', 'REJECT'] as const)(
  'no encola %s sin conexión y exige reintento explícito',
  async (action) => {
    const adapter = createAdapter();
    const user = userEvent.setup();
    renderWithQueryClient(
      <ModerationPanel
        materialId="material-1"
        accessToken="token"
        role="MODERATOR"
        expectedRevision={7}
        adapter={adapter}
      />
    );
    try {
      onlineManager.setOnline(false);
      if (action === 'REJECT')
        await user.type(
          screen.getByLabelText('Motivo del rechazo'),
          'Archivo incorrecto'
        );
      await user.click(
        screen.getByRole('button', {
          name: action === 'APPROVE' ? 'Aprobar' : 'Rechazar',
        })
      );
      expect(await screen.findByRole('alert')).toHaveTextContent(
        'No se pudo conectar'
      );
      expect(screen.getByRole('button', { name: 'Aprobar' })).toBeEnabled();
      expect(adapter.submitDecision).not.toHaveBeenCalled();
      await act(async () => {
        onlineManager.setOnline(true);
      });
      expect(adapter.submitDecision).not.toHaveBeenCalled();
      await user.click(
        screen.getByRole('button', {
          name: action === 'APPROVE' ? 'Aprobar' : 'Rechazar',
        })
      );
      await screen.findByText('Seguimiento de la decisión en curso.');
      expect(adapter.submitDecision).toHaveBeenCalledTimes(1);
    } finally {
      onlineManager.setOnline(true);
    }
  }
);
