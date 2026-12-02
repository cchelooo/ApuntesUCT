import { useEffect, useId, useRef, useState } from 'react';
import {
  onlineManager,
  useMutation,
  useQuery,
  useQueryClient,
} from '@tanstack/react-query';
import type {
  AdministrativeRole,
  ModerationAdapter,
  ModerationAction,
  ModerationDecision,
} from '../../../domain/moderation/moderation';
import { canModerate } from '../../../domain/moderation/moderation';
import { moderationErrorMessage } from '../../../infrastructure/quality/moderationApi';
import { Alert } from '../Alert';
import { Button } from '../Button';

export interface ModerationTracking {
  operationId: string;
  action: ModerationAction;
  isFollowing: boolean;
}

interface ModerationPanelProps {
  materialId: string;
  materialTitle?: string;
  accessToken?: string;
  role?: AdministrativeRole | string;
  materialStatus?: string;
  verified?: boolean;
  expectedRevision: number;
  adapter: ModerationAdapter;
  idempotencyKey?: string;
  onDecisionApplied?: (action: ModerationAction) => void;
  onDecisionStarted?: () => void;
  actionsDisabled?: boolean;
  trackingOnly?: boolean;
  initialTracking?: ModerationTracking;
  onTrackingChange?: (tracking: ModerationTracking | null) => void;
}

export function ModerationPanel({
  materialId,
  materialTitle,
  accessToken,
  role,
  materialStatus,
  verified = false,
  expectedRevision,
  adapter,
  idempotencyKey,
  onDecisionApplied,
  onDecisionStarted,
  actionsDisabled = false,
  trackingOnly = false,
  initialTracking,
  onTrackingChange,
}: ModerationPanelProps) {
  const reasonId = useId();
  const queryClient = useQueryClient();
  const operation = useRef<{ fingerprint: string; key: string } | null>(null);
  const submitting = useRef(false);
  const wasTrackingOnly = useRef(trackingOnly);
  const pollCount = useRef(0);
  const handledOperationId = useRef<string | null>(null);
  const [reason, setReason] = useState('');
  const [pendingConfirmation, setPendingConfirmation] =
    useState<ModerationAction | null>(null);
  const decisionMutation = useMutation({
    // Una decisión requiere un intento explícito; nunca se encola al estar offline.
    networkMode: 'always',
    mutationFn: (decision: ModerationDecision) => {
      if (!onlineManager.isOnline() || navigator.onLine === false) {
        throw new Error(moderationErrorMessage(0));
      }
      return adapter.submitDecision(decision);
    },
    retry: false,
  });
  const isSubmitting = decisionMutation.isPending;
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState<string | null>(null);
  const [failureDismissed, setFailureDismissed] = useState(false);
  const [pendingOperation, setPendingOperation] = useState<{
    operationId: string;
    action: ModerationAction;
  } | null>(initialTracking ?? null);
  const [isFollowing, setIsFollowing] = useState(
    initialTracking?.isFollowing ?? true
  );
  const authorized =
    canModerate(role) &&
    typeof accessToken === 'string' &&
    accessToken.trim().length > 0;
  const operationQueryKey = [
    'moderation-operation',
    accessToken,
    pendingOperation?.operationId,
  ];
  const operationQuery = useQuery({
    queryKey: operationQueryKey,
    queryFn: ({ signal }) =>
      adapter.getOperation(
        {
          operationId: pendingOperation!.operationId,
          materialId,
          action: pendingOperation!.action,
          accessToken: accessToken!,
          role: role!,
        },
        signal
      ),
    enabled: (query) =>
      authorized &&
      !!pendingOperation &&
      isFollowing &&
      query.state.data?.state !== 'APPLIED' &&
      query.state.data?.state !== 'FAILED',
    retry: false,
    refetchInterval: (query) => {
      if (
        !isFollowing ||
        query.state.error ||
        query.state.data?.state !== 'PENDING_APPLICATION'
      ) {
        return false;
      }
      return [1000, 2000, 5000][Math.min(pollCount.current, 2)];
    },
  });
  const completedOperation =
    pendingOperation &&
    operationQuery.data &&
    operationQuery.data.state !== 'PENDING_APPLICATION'
      ? operationQuery.data
      : null;
  const unresolvedOperation = !!pendingOperation && !completedOperation;
  const showReviewActions =
    materialStatus === undefined || materialStatus === 'PENDING_REVIEW';
  const showPublishedActions = materialStatus === 'PUBLISHED';
  const reasonLabel =
    pendingConfirmation === 'RETIRE'
      ? 'Motivo del retiro administrativo (obligatorio)'
      : pendingConfirmation === 'REVOKE_VERIFICATION'
        ? 'Motivo para retirar la verificación (obligatorio)'
        : pendingConfirmation === 'VERIFY'
          ? 'Motivo de verificación (opcional)'
          : showPublishedActions
            ? 'Motivo de la acción administrativa (obligatorio para retirar)'
            : 'Motivo del rechazo';
  const { refetch: refetchOperation } = operationQuery;

  useEffect(() => {
    // Consultar al volver a la revisión sin esperar el próximo intervalo.
    if (
      wasTrackingOnly.current &&
      !trackingOnly &&
      isFollowing &&
      unresolvedOperation
    ) {
      void refetchOperation({ cancelRefetch: false });
    }
    wasTrackingOnly.current = trackingOnly;
  }, [trackingOnly, isFollowing, unresolvedOperation, refetchOperation]);

  useEffect(() => {
    if (operationQuery.data?.state === 'PENDING_APPLICATION') {
      pollCount.current = Math.min(pollCount.current + 1, 2);
    }
  }, [operationQuery.dataUpdatedAt, operationQuery.data?.state]);

  useEffect(() => {
    const status = operationQuery.data;
    if (
      !pendingOperation ||
      !isFollowing ||
      !status ||
      status.state === 'PENDING_APPLICATION' ||
      handledOperationId.current === status.operationId
    ) {
      return;
    }

    handledOperationId.current = status.operationId;
    if (status.state === 'APPLIED') {
      onTrackingChange?.(null);
      onDecisionApplied?.(pendingOperation.action);
    }
  }, [
    operationQuery.data,
    operationQuery.dataUpdatedAt,
    pendingOperation,
    isFollowing,
    onDecisionApplied,
    onTrackingChange,
  ]);

  const submit = async (action: ModerationAction) => {
    if (
      !authorized ||
      trackingOnly ||
      actionsDisabled ||
      submitting.current ||
      isSubmitting ||
      unresolvedOperation ||
      !!success ||
      completedOperation?.state === 'APPLIED'
    )
      return;

    const reasonIsRequired = [
      'REJECT',
      'RETIRE',
      'REOPEN',
      'REVOKE_VERIFICATION',
    ].includes(action);
    if (reasonIsRequired && !reason.trim()) {
      setError(
        action === 'REJECT'
          ? 'Indica el motivo obligatorio para rechazar el material.'
          : 'Indica el motivo obligatorio para esta acción.'
      );
      return;
    }

    setPendingConfirmation(null);
    setPendingOperation(null);
    onTrackingChange?.(null);
    setError(null);
    setSuccess(null);
    setFailureDismissed(false);
    const decisionReason = reason.trim() || undefined;
    const fingerprint = JSON.stringify([
      materialId,
      expectedRevision,
      action,
      decisionReason,
      accessToken,
    ]);
    if (operation.current?.fingerprint !== fingerprint) {
      operation.current = {
        fingerprint,
        key: idempotencyKey ?? crypto.randomUUID(),
      };
    }
    submitting.current = true;

    try {
      onDecisionStarted?.();

      const receipt = await decisionMutation.mutateAsync({
        materialId,
        action,
        reason: decisionReason,
        expectedRevision,
        accessToken,
        role,
        idempotencyKey: operation.current.key,
      });
      // Una vez recibido un comprobante, la clave de idempotencia ya fue consumida.
      operation.current = null;

      if (receipt.state === 'FAILED') {
        setError(
          receipt.failure
            ? moderationErrorMessage(
                receipt.failure.statusCode,
                receipt.failure.code
              )
            : 'La decisión fue rechazada definitivamente por el sistema.'
        );
      } else if (receipt.state === 'PENDING_APPLICATION') {
        pollCount.current = 0;
        handledOperationId.current = null;
        setPendingOperation({
          operationId: receipt.operationId,
          action,
        });
        setIsFollowing(true);
        onTrackingChange?.({
          operationId: receipt.operationId,
          action,
          isFollowing: true,
        });
      } else {
        setSuccess(getDecisionSuccessMessage(action));
        onDecisionApplied?.(action);
      }
    } catch (caught) {
      setError(
        caught instanceof Error &&
          'status' in caught &&
          typeof caught.status === 'number'
          ? moderationErrorMessage(
              caught.status,
              'code' in caught && typeof caught.code === 'string'
                ? caught.code
                : undefined
            )
          : caught instanceof TypeError
            ? moderationErrorMessage(0)
            : caught instanceof Error
              ? caught.message
              : 'No se pudo procesar la decisión de moderación.'
      );
    } finally {
      submitting.current = false;
    }
  };

  const requestDecision = (action: ModerationAction) => {
    setError(null);
    setSuccess(null);
    if (
      action === 'VERIFY' ||
      action === 'REVOKE_VERIFICATION' ||
      action === 'RETIRE'
    ) {
      setPendingConfirmation(action);
      return;
    }
    void submit(action);
  };

  const visibleFailure =
    completedOperation?.state === 'FAILED' && !failureDismissed;

  // Mantener la instancia sin mostrar confirmaciones antiguas ni avisos cerrados.
  if (
    trackingOnly &&
    !isSubmitting &&
    !unresolvedOperation &&
    !error &&
    !visibleFailure
  ) {
    return null;
  }

  const materialLabel = `${materialTitle ?? materialId} · revisión ${expectedRevision}`;

  return (
    <section
      aria-label={
        trackingOnly
          ? `Moderación de ${materialLabel}`
          : 'Moderación de materiales'
      }
    >
      {trackingOnly && (
        <p className="mb-2 text-sm font-medium">{materialLabel}</p>
      )}
      {trackingOnly && isSubmitting && <p role="status">Enviando decisión…</p>}
      {!authorized && (
        <Alert
          variant="error"
          message="Solo usuarios MODERATOR o ADMIN pueden moderar materiales."
        />
      )}
      {error && (
        <div className="space-y-2">
          <Alert variant="error" message={error} />
          <Button
            type="button"
            variant="secondary"
            onClick={() => setError(null)}
          >
            Cerrar aviso
          </Button>
        </div>
      )}
      {!trackingOnly && success && !pendingOperation && (
        <Alert variant="success" message={success} />
      )}
      {!trackingOnly && completedOperation?.state === 'APPLIED' && (
        <Alert
          variant="success"
          message={getDecisionSuccessMessage(completedOperation.action)}
        />
      )}
      {visibleFailure && completedOperation && (
        <div className="space-y-2">
          {!trackingOnly && materialTitle && (
            <p className="text-sm font-medium">{materialLabel}</p>
          )}
          <Alert
            variant="error"
            message={
              completedOperation.failure
                ? moderationErrorMessage(
                    completedOperation.failure.statusCode,
                    completedOperation.failure.code
                  )
                : 'La decisión fue rechazada definitivamente por el sistema.'
            }
          />
          <Button
            type="button"
            variant="secondary"
            onClick={() => setFailureDismissed(true)}
          >
            Cerrar aviso
          </Button>
        </div>
      )}
      {unresolvedOperation && operationQuery.isError && (
        <Alert
          variant="error"
          message={`No se pudo consultar el estado de la decisión: ${
            operationQuery.error instanceof Error
              ? operationQuery.error.message
              : 'Error desconocido'
          }`}
        />
      )}
      {unresolvedOperation && (
        <div className="mt-3 flex flex-wrap items-center gap-3">
          <p role="status">
            {isFollowing
              ? 'Seguimiento de la decisión en curso.'
              : 'Seguimiento detenido; la decisión puede seguir procesándose.'}
          </p>
          {isFollowing ? (
            <Button
              type="button"
              variant="secondary"
              onClick={() => {
                setIsFollowing(false);
                onTrackingChange?.({
                  ...pendingOperation!,
                  isFollowing: false,
                });
                setSuccess(null);
                void queryClient.cancelQueries({
                  queryKey: operationQueryKey,
                  exact: true,
                });
              }}
            >
              Detener seguimiento
            </Button>
          ) : (
            <Button
              type="button"
              variant="secondary"
              onClick={() => {
                setError(null);
                setIsFollowing(true);
                onTrackingChange?.({ ...pendingOperation!, isFollowing: true });
                void operationQuery.refetch();
              }}
            >
              Reanudar seguimiento
            </Button>
          )}
          {isFollowing && operationQuery.isError && (
            <Button
              type="button"
              variant="secondary"
              onClick={() => {
                setError(null);
                void operationQuery.refetch();
              }}
            >
              Reintentar seguimiento
            </Button>
          )}
        </div>
      )}

      {authorized && !trackingOnly && (
        <>
          <label className="mt-4 block text-sm" htmlFor={reasonId}>
            {reasonLabel}
          </label>
          <textarea
            id={reasonId}
            value={reason}
            onChange={(event) => setReason(event.target.value)}
            aria-required={
              pendingConfirmation === 'RETIRE' ||
              pendingConfirmation === 'REVOKE_VERIFICATION'
            }
            disabled={
              !authorized ||
              actionsDisabled ||
              isSubmitting ||
              unresolvedOperation ||
              !!success ||
              completedOperation?.state === 'APPLIED'
            }
            maxLength={2000}
            className="mt-1 min-h-24 w-full rounded-xs border px-3 py-2"
          />

          <div className="mt-3 flex gap-3">
            {showReviewActions && (
              <>
                <Button
                  type="button"
                  onClick={() => requestDecision('APPROVE')}
                  disabled={
                    !authorized ||
                    actionsDisabled ||
                    isSubmitting ||
                    unresolvedOperation ||
                    !!success ||
                    completedOperation?.state === 'APPLIED'
                  }
                >
                  {isSubmitting
                    ? 'Procesando...'
                    : unresolvedOperation
                      ? 'Decisión en curso...'
                      : 'Aprobar'}
                </Button>
                <Button
                  type="button"
                  variant="secondary"
                  onClick={() => requestDecision('REJECT')}
                  disabled={
                    !authorized ||
                    actionsDisabled ||
                    isSubmitting ||
                    unresolvedOperation ||
                    !!success ||
                    completedOperation?.state === 'APPLIED'
                  }
                >
                  Rechazar
                </Button>
              </>
            )}
            {showPublishedActions && !verified && (
              <Button
                type="button"
                onClick={() => requestDecision('VERIFY')}
                disabled={
                  !authorized ||
                  actionsDisabled ||
                  isSubmitting ||
                  unresolvedOperation ||
                  !!success ||
                  completedOperation?.state === 'APPLIED'
                }
              >
                Verificar material
              </Button>
            )}
            {showPublishedActions && verified && (
              <Button
                type="button"
                variant="secondary"
                onClick={() => requestDecision('REVOKE_VERIFICATION')}
                disabled={
                  !authorized ||
                  actionsDisabled ||
                  isSubmitting ||
                  unresolvedOperation ||
                  !!success ||
                  completedOperation?.state === 'APPLIED'
                }
              >
                Revocar verificación
              </Button>
            )}
            {showPublishedActions && (
              <Button
                type="button"
                variant="danger"
                onClick={() => requestDecision('RETIRE')}
                disabled={
                  !authorized ||
                  actionsDisabled ||
                  isSubmitting ||
                  unresolvedOperation ||
                  !!success ||
                  completedOperation?.state === 'APPLIED'
                }
              >
                Retirar material
              </Button>
            )}
          </div>
          {pendingConfirmation && (
            <div
              role="alertdialog"
              aria-labelledby={`${reasonId}-confirmation`}
              className="mt-4 space-y-3 rounded border border-uct-border bg-catalog-paperMuted p-4"
            >
              <p
                id={`${reasonId}-confirmation`}
                className="font-medium text-catalog-ink"
              >
                {getDecisionConfirmationMessage(pendingConfirmation)}
              </p>
              <div className="flex flex-wrap gap-2">
                <Button
                  type="button"
                  variant={
                    pendingConfirmation === 'RETIRE' ? 'danger' : 'primary'
                  }
                  disabled={
                    actionsDisabled ||
                    isSubmitting ||
                    unresolvedOperation ||
                    (['RETIRE', 'REVOKE_VERIFICATION'].includes(
                      pendingConfirmation
                    ) &&
                      !reason.trim())
                  }
                  onClick={() => void submit(pendingConfirmation)}
                >
                  {getDecisionConfirmButton(pendingConfirmation)}
                </Button>
                <Button
                  type="button"
                  variant="secondary"
                  disabled={isSubmitting}
                  onClick={() => setPendingConfirmation(null)}
                >
                  Cancelar
                </Button>
              </div>
            </div>
          )}
        </>
      )}
    </section>
  );
}

function getDecisionSuccessMessage(action: ModerationAction): string {
  switch (action) {
    case 'APPROVE':
      return 'Material aprobado.';
    case 'REJECT':
      return 'Material rechazado.';
    case 'VERIFY':
      return 'Material verificado.';
    case 'REVOKE_VERIFICATION':
      return 'Verificación retirada.';
    case 'RETIRE':
      return 'Material retirado administrativamente.';
    case 'REOPEN':
      return 'Material devuelto a revisión.';
  }
}

function getDecisionConfirmationMessage(action: ModerationAction): string {
  if (action === 'VERIFY')
    return '¿Confirmas la verificación administrativa de este material?';
  if (action === 'REVOKE_VERIFICATION')
    return '¿Confirmas retirar la verificación administrativa?';
  return '¿Confirmas retirar administrativamente este material?';
}

function getDecisionConfirmButton(action: ModerationAction): string {
  if (action === 'VERIFY') return 'Confirmar verificación';
  if (action === 'REVOKE_VERIFICATION')
    return 'Confirmar retiro de verificación';
  return 'Confirmar retiro';
}
