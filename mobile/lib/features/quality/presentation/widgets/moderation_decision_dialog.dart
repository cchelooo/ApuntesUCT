import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../models/user_model.dart';
import '../../../auth/data/mock_auth_repository.dart';
import '../../domain/models/moderation_model.dart';

/// Resultado confirmado por el moderador en el diálogo de decisión (#411, #421, #423).
class ModerationDecisionConfirmation {
  final ModerationAction action;
  final String? reason;

  const ModerationDecisionConfirmation({required this.action, this.reason});
}

/// Diálogo de confirmación y captura de motivo para decisiones de moderación (#411, #421, #423).
class ModerationDecisionDialog extends ConsumerStatefulWidget {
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
  ConsumerState<ModerationDecisionDialog> createState() =>
      _ModerationDecisionDialogState();
}

class _ModerationDecisionDialogState
    extends ConsumerState<ModerationDecisionDialog> {
  final _reasonController = TextEditingController();
  String? _validationError;
  bool _autoDismissScheduled = false;
  bool _hadAuthenticatedModerator = false;

  bool _canModerate(UserModel? user) {
    if (user == null) return false;
    final role = user.role.trim().toUpperCase();
    return role == 'MODERATOR' || role == 'ADMIN';
  }

  bool _isUnauthorizedSession(AsyncValue<UserModel?> authAsync) {
    if (authAsync.isLoading) return false;
    final user = authAsync.value;
    if (_canModerate(user)) {
      _hadAuthenticatedModerator = true;
      return false;
    }
    // Bloquea si hay un usuario autenticado sin rol de moderación (ej. STUDENT)
    // o si había un moderador activo y cerró sesión mientras el diálogo estaba abierto.
    return user != null || _hadAuthenticatedModerator;
  }

  bool get _requiresReason =>
      widget.action == ModerationAction.reject ||
      widget.action == ModerationAction.revokeVerification ||
      widget.action == ModerationAction.retire;

  bool get _isDestructive =>
      widget.action == ModerationAction.reject ||
      widget.action == ModerationAction.revokeVerification ||
      widget.action == ModerationAction.retire;

  bool get _canConfirm {
    if (!_requiresReason) return true;
    return _reasonController.text.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _handleConfirm() {
    if (_isUnauthorizedSession(ref.read(authStateProvider))) return;

    final trimmed = _reasonController.text.trim();
    if (_requiresReason && trimmed.isEmpty) {
      setState(() {
        _validationError = widget.action == ModerationAction.revokeVerification
            ? 'El motivo para revocar la verificación es obligatorio.'
            : 'El motivo de rechazo es obligatorio.';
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
    final authAsync = ref.watch(authStateProvider);

    if (_isUnauthorizedSession(authAsync)) {
      if (!_autoDismissScheduled) {
        _autoDismissScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        });
      }
      return const AlertDialog(content: Text('Acceso restringido'));
    }

    final (
      String dialogTitle,
      String description,
      String fieldLabel,
      String fieldHint,
      String confirmLabel,
    ) = switch (widget.action) {
      ModerationAction.reject => (
        'Confirmar rechazo de material',
        'El material "${widget.materialTitle}" quedará marcado como RECHAZADO y no se publicará.',
        'Motivo del rechazo *',
        'Explica por qué se rechaza el material (ej. contenido incompleto o ilegible)',
        'Confirmar rechazo',
      ),
      ModerationAction.verify => (
        'Confirmar verificación de material',
        'El material "${widget.materialTitle}" conservará su estado PUBLICADO y obtendrá el sello de VERIFICADO en Quality.',
        'Nota de verificación (opcional)',
        'Comentario opcional sobre la revisión académica o técnica',
        'Verificar',
      ),
      ModerationAction.retire => (
        'Confirmar retiro de material',
        'El material dejará de estar publicado y pasará a estado RETIRADO. Debes registrar un motivo obligatorio.',
        'Motivo de retiro *',
        'Ej. Material duplicado, con infracción de derechos o contenido incorrecto',
        'Confirmar retiro',
      ),
      ModerationAction.revokeVerification => (
        'Revocar verificación de material',
        'El material "${widget.materialTitle}" seguirá PUBLICADO, pero perderá el sello de VERIFICADO.',
        'Motivo de revocación *',
        'Indica por qué se retira el sello de verificación (ej. contenido desactualizado)',
        'Revocar verificación',
      ),
      _ => (
        'Confirmar aprobación de material',
        'El material "${widget.materialTitle}" pasará a estado PUBLICADO y quedará visible en el catálogo (sin verificación académica aún).',
        'Observación de aprobación (opcional)',
        'Comentario opcional para registro de auditoría',
        'Confirmar aprobación',
      ),
    };

    return AlertDialog(
      scrollable: true,
      title: Text(dialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(description, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          TextField(
            key: const Key('moderation_decision_reason_input'),
            controller: _reasonController,
            maxLines: 3,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: fieldLabel,
              hintText: fieldHint,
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
      actions: [
        TextButton(
          key: const Key('moderation_decision_cancel_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('moderation_decision_confirm_button'),
          style: _isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: colorScheme.error,
                  foregroundColor: colorScheme.onError,
                )
              : null,
          onPressed: _canConfirm ? _handleConfirm : null,
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
