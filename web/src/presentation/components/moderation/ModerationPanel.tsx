import type { ModerationAction } from '../../../domain/quality/moderation';
import { Button } from '../Button';

interface ModerationPanelProps {
  rejectReason: string;
  isSubmitting: boolean;
  submittingAction?: ModerationAction;
  onRejectReasonChange: (reason: string) => void;
  onSubmit: (action: ModerationAction) => void;
}

export function ModerationPanel({
  rejectReason,
  isSubmitting,
  submittingAction,
  onRejectReasonChange,
  onSubmit,
}: ModerationPanelProps) {
  return (
    <div className="space-y-4">
      <Button disabled={isSubmitting} onClick={() => onSubmit('APPROVE')}>
        {isSubmitting && submittingAction === 'APPROVE'
          ? 'Enviando aprobación…'
          : 'Aprobar material'}
      </Button>
      <div className="space-y-2">
        <label
          htmlFor="moderation-reason"
          className="block text-sm font-medium text-catalog-ink"
        >
          Motivo del rechazo (obligatorio)
        </label>
        <textarea
          id="moderation-reason"
          value={rejectReason}
          maxLength={2000}
          disabled={isSubmitting}
          onChange={(event) => onRejectReasonChange(event.target.value)}
          rows={3}
          className="w-full rounded-md border border-uct-border bg-white p-3 text-sm focus:outline-hidden focus:ring-2 focus:ring-uct-blue"
        />
        <Button
          variant="danger"
          disabled={isSubmitting || rejectReason.trim().length === 0}
          onClick={() => onSubmit('REJECT')}
        >
          {isSubmitting && submittingAction === 'REJECT'
            ? 'Enviando rechazo…'
            : 'Rechazar material'}
        </Button>
      </div>
    </div>
  );
}
