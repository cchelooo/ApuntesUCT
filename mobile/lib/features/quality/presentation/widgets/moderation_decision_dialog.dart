import 'package:flutter/material.dart';

import '../../domain/models/moderation_model.dart';

/// Resultado confirmado por el moderador en el diálogo de decisión (#411).
class ModerationDecisionConfirmation {
  final ModerationAction action;
  final String? reason;

  const ModerationDecisionConfirmation({required this.action, this.reason});
}

/// Diálogo de confirmación y captura de motivo para aprobar o rechazar (#411).
class ModerationDecisionDialog extends StatefulWidget {
  final ModerationAction action;
  final String materialTitle;

  const ModerationDecisionDialog({
    super.key,
    required this.action,
    required this.materialTitle,
  });

  static Future<ModerationDecisionConfirmation?> show(
    BuildContext context, {
    required ModerationAction action,
    required String materialTitle,
  }) {
    return showDialog<ModerationDecisionConfirmation>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ModerationDecisionDialog(
        action: action,
        materialTitle: materialTitle,
      ),
    );
  }

  @override
  State<ModerationDecisionDialog> createState() =>
      _ModerationDecisionDialogState();
}

class _ModerationDecisionDialogState extends State<ModerationDecisionDialog> {
  final _reasonController = TextEditingController();
  String? _validationError;

  bool get _isReject => widget.action == ModerationAction.reject;

  bool get _canConfirm {
    if (!_isReject) return true;
    return _reasonController.text.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _handleConfirm() {
    final trimmed = _reasonController.text.trim();
    if (_isReject && trimmed.isEmpty) {
      setState(() {
        _validationError = 'El motivo de rechazo es obligatorio.';
      });
      return;
    }
    Navigator.of(context).pop(
      ModerationDecisionConfirmation(
        action: widget.action,
        reason: trimmed.isEmpty ? null : trimmed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Text(
        _isReject
            ? 'Confirmar rechazo de material'
            : 'Confirmar aprobación de material',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isReject
                  ? 'El material "${widget.materialTitle}" quedará marcado como RECHAZADO y no se publicará.'
                  : 'El material "${widget.materialTitle}" pasará a estado PUBLICADO y quedará visible en el catálogo.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('moderation_decision_reason_input'),
              controller: _reasonController,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                labelText: _isReject
                    ? 'Motivo del rechazo *'
                    : 'Observación de aprobación (opcional)',
                hintText: _isReject
                    ? 'Explica por qué se rechaza el material (ej. contenido incompleto o ilegible)'
                    : 'Comentario opcional para registro de auditoría',
                border: const OutlineInputBorder(),
                errorText: _validationError,
              ),
              onChanged: (_) {
                if (_validationError != null && _canConfirm) {
                  setState(() => _validationError = null);
                } else {
                  setState(() {});
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('moderation_decision_cancel_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('moderation_decision_confirm_button'),
          style: _isReject
              ? FilledButton.styleFrom(
                  backgroundColor: colorScheme.error,
                  foregroundColor: colorScheme.onError,
                )
              : null,
          onPressed: _canConfirm ? _handleConfirm : null,
          child: Text(_isReject ? 'Confirmar rechazo' : 'Confirmar aprobación'),
        ),
      ],
    );
  }
}
