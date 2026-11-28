import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_exception.dart';
import '../../domain/models/moderation_model.dart';
import '../../domain/models/quality_error.dart';
import 'moderation_queue_provider.dart';
import 'moderation_review_provider.dart';
import 'quality_repository_provider.dart';

/// Estado de la resolución de moderación sobre un material (#411).
class ModerationDecisionState {
  final bool isSubmitting;
  final ModerationAction? activeAction;
  final AppliedMaterial? resolvedMaterial;
  final String? errorMessage;
  final bool isStaleConflict;

  const ModerationDecisionState({
    this.isSubmitting = false,
    this.activeAction,
    this.resolvedMaterial,
    this.errorMessage,
    this.isStaleConflict = false,
  });

  bool get isResolved => resolvedMaterial != null;
}

/// Gestiona aprobar y rechazar materiales desde la vista de moderación (#411).
class ModerationDecisionNotifier extends Notifier<ModerationDecisionState> {
  static const int _maxPollAttempts = 3;

  @override
  ModerationDecisionState build() => const ModerationDecisionState();

  /// Envía la decisión (`APPROVE` o `REJECT`) cumpliendo el contrato INT2.
  ///
  /// - Impide solicitudes simultáneas mientras [state.isSubmitting] es `true`.
  /// - Exige motivo no vacío cuando [action] es [ModerationAction.reject].
  /// - Cambia el estado confirmado solo cuando la operación termina aplicada.
  /// - Refresca la cola (`moderationQueueProvider`) y maneja conflictos `409`.
  Future<AppliedMaterial?> submitDecision({
    required String materialId,
    required ModerationAction action,
    required int expectedRevision,
    String? reason,
  }) async {
    if (state.isSubmitting) return null;

    if (action != ModerationAction.approve &&
        action != ModerationAction.reject) {
      state = const ModerationDecisionState(
        errorMessage: 'Acción de moderación no soportada en revisión inicial.',
      );
      return null;
    }

    final normalizedReason = reason?.trim();
    if (action == ModerationAction.reject &&
        (normalizedReason == null || normalizedReason.isEmpty)) {
      state = const ModerationDecisionState(
        errorMessage: 'Debes indicar un motivo para rechazar el material.',
      );
      return null;
    }

    state = ModerationDecisionState(
      isSubmitting: true,
      activeAction: action,
      resolvedMaterial: state.resolvedMaterial,
    );

    final repo = ref.read(qualityRepositoryProvider);

    try {
      var operation = await repo.submitModerationDecision(
        materialId,
        ModerationDecisionRequest(
          action: action,
          expectedRevision: expectedRevision,
          reason: normalizedReason,
        ),
      );

      var attempts = 0;
      while (operation.state == ModerationOperationState.pendingApplication &&
          attempts < _maxPollAttempts) {
        attempts++;
        operation = await repo.getModerationOperation(operation.id);
      }

      if (operation.state == ModerationOperationState.failed) {
        final failure = operation.failure;
        final isConflict =
            failure?.statusCode == 409 ||
            failure?.code.toUpperCase() == 'STALE_REVISION';
        if (isConflict) {
          _refreshQueueAndDetail(materialId);
        }
        if (ref.mounted) {
          state = ModerationDecisionState(
            errorMessage: isConflict
                ? 'Otro moderador ya resolvió este material. Se actualizó su estado.'
                : (failure?.message ??
                      'No se pudo aplicar la decisión de moderación.'),
            isStaleConflict: isConflict,
          );
        }
        return null;
      }

      if (operation.state != ModerationOperationState.applied) {
        if (ref.mounted) {
          state = const ModerationDecisionState(
            errorMessage: 'La decisión quedó pendiente de confirmación. Actualiza el detalle antes de reintentar.',
          );
        }
        return null;
      }

      final fallbackStatus = action == ModerationAction.approve
          ? QualityMaterialStatus.published
          : QualityMaterialStatus.rejected;

      final applied =
          operation.result ??
          AppliedMaterial(
            materialId: materialId,
            status: fallbackStatus,
            verified: false,
            revision: expectedRevision + 1,
          );

      _refreshQueueAndDetail(materialId);

      if (ref.mounted) {
        state = ModerationDecisionState(resolvedMaterial: applied);
      }
      return applied;
    } catch (error) {
      final isStale = _isStaleRevisionError(error);
      if (isStale) {
        _refreshQueueAndDetail(materialId);
      }
      if (ref.mounted) {
        state = ModerationDecisionState(
          errorMessage: _mapErrorMessage(error, isStale: isStale),
          isStaleConflict: isStale,
        );
      }
      return null;
    }
  }

  void clearError() {
    if (state.isSubmitting) return;
    state = ModerationDecisionState(resolvedMaterial: state.resolvedMaterial);
  }

  void _refreshQueueAndDetail(String materialId) {
    ref.invalidate(moderationQueueProvider);
    ref.invalidate(moderationMaterialDetailProvider(materialId));
  }

  bool _isStaleRevisionError(Object error) {
    if (error is QualityApiException) {
      final normalizedCode = error.errorCode?.trim().toUpperCase();
      return error.statusCode == 409 ||
          normalizedCode == 'STALE_REVISION' ||
          normalizedCode == 'CONFLICT' ||
          normalizedCode == 'ALREADY_RESOLVED';
    }
    if (error is ApiException) {
      return error.statusCode == 409;
    }
    return false;
  }

  String _mapErrorMessage(Object error, {required bool isStale}) {
    if (isStale) {
      return 'Otro moderador ya resolvió este material. Se refrescó la información.';
    }
    if (error is QualityApiException) {
      return switch (error.statusCode) {
        400 => error.message,
        401 => 'Tu sesión expiró. Vuelve a iniciar sesión para moderar.',
        403 => 'No tienes permisos para resolver este material.',
        404 => 'El material ya no está disponible para moderación.',
        502 || 503 =>
          'El servicio de moderación no está disponible. Intenta nuevamente.',
        _ => error.message,
      };
    }
    if (error is ApiException) {
      return switch (error.statusCode) {
        401 => 'Tu sesión expiró. Vuelve a iniciar sesión para moderar.',
        403 => 'No tienes permisos para resolver este material.',
        404 => 'El material ya no está disponible para moderación.',
        502 || 503 =>
          'El servicio de moderación no está disponible. Intenta nuevamente.',
        _ => error.message,
      };
    }
    return 'No se pudo registrar la decisión de moderación.';
  }
}

final moderationDecisionProvider = NotifierProvider.autoDispose
    .family<ModerationDecisionNotifier, ModerationDecisionState, String>(
      (_) => ModerationDecisionNotifier(),
    );
