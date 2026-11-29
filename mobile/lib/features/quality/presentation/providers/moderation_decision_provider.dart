import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_exception.dart';
import '../../domain/models/moderation_model.dart';
import '../../domain/models/quality_error.dart';
import 'moderation_queue_provider.dart';
import 'moderation_review_provider.dart';
import 'quality_repository_provider.dart';

/// Huella de una intención de decisión para conservar `operationId` e `Idempotency-Key` (#411).
class _DecisionAttemptContext {
  final ModerationAction action;
  final int expectedRevision;
  final String? normalizedReason;
  final String idempotencyKey;
  final String? operationId;

  const _DecisionAttemptContext({
    required this.action,
    required this.expectedRevision,
    required this.normalizedReason,
    required this.idempotencyKey,
    this.operationId,
  });

  bool matches({
    required ModerationAction action,
    required int expectedRevision,
    required String? normalizedReason,
  }) {
    return this.action == action &&
        this.expectedRevision == expectedRevision &&
        this.normalizedReason == normalizedReason;
  }

  _DecisionAttemptContext copyWith({String? operationId}) {
    return _DecisionAttemptContext(
      action: action,
      expectedRevision: expectedRevision,
      normalizedReason: normalizedReason,
      idempotencyKey: idempotencyKey,
      operationId: operationId ?? this.operationId,
    );
  }
}

/// Estado de la resolución de moderación sobre un material (#411).
class ModerationDecisionState {
  final bool isSubmitting;
  final ModerationAction? activeAction;
  final AppliedMaterial? resolvedMaterial;
  final String? errorMessage;
  final bool isStaleConflict;
  final String? pendingOperationId;
  final String? pendingIdempotencyKey;

  const ModerationDecisionState({
    this.isSubmitting = false,
    this.activeAction,
    this.resolvedMaterial,
    this.errorMessage,
    this.isStaleConflict = false,
    this.pendingOperationId,
    this.pendingIdempotencyKey,
  });

  bool get isResolved => resolvedMaterial != null;
  bool get hasPendingOperation =>
      pendingOperationId != null && pendingOperationId!.isNotEmpty;
}

/// Gestiona aprobar y rechazar materiales desde la vista de moderación (#411).
class ModerationDecisionNotifier extends Notifier<ModerationDecisionState> {
  static const int _maxPollAttempts = 3;
  static final Random _random = Random.secure();

  _DecisionAttemptContext? _lastAttempt;

  @override
  ModerationDecisionState build() {
    _lastAttempt = null;
    return const ModerationDecisionState();
  }

  /// Envía o continúa la verificación de una decisión (`APPROVE` o `REJECT`).
  ///
  /// - Impide solicitudes simultáneas mientras [state.isSubmitting] es `true`.
  /// - Exige motivo no vacío cuando [action] es [ModerationAction.reject].
  /// - Si una operación previa quedó `PENDING_APPLICATION` con `operationId`,
  ///   continúa consultando `getModerationOperation(operationId)` sin repetir `POST`.
  /// - Si debe repetir el `POST` para la misma decisión, reutiliza la misma `Idempotency-Key`.
  /// - Rechaza como inválida una respuesta `APPLIED` con `result == null` sin fabricar estado local.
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

    final activePending = _lastAttempt;
    if (activePending != null &&
        activePending.operationId != null &&
        activePending.action == action &&
        activePending.expectedRevision == expectedRevision &&
        reason == null) {
      reason = activePending.normalizedReason;
    }

    final trimmedReason = reason?.trim();
    final normalizedReason = (trimmedReason == null || trimmedReason.isEmpty)
        ? null
        : trimmedReason;

    if (action == ModerationAction.reject && normalizedReason == null) {
      state = const ModerationDecisionState(
        errorMessage: 'Debes indicar un motivo para rechazar el material.',
      );
      return null;
    }

    final previousAttempt = _lastAttempt;
    final attempt =
        (previousAttempt != null &&
            previousAttempt.matches(
              action: action,
              expectedRevision: expectedRevision,
              normalizedReason: normalizedReason,
            ))
        ? previousAttempt
        : _DecisionAttemptContext(
            action: action,
            expectedRevision: expectedRevision,
            normalizedReason: normalizedReason,
            idempotencyKey: _generateUuidV4(),
          );
    _lastAttempt = attempt;

    state = ModerationDecisionState(
      isSubmitting: true,
      activeAction: action,
      resolvedMaterial: state.resolvedMaterial,
      pendingOperationId: attempt.operationId,
      pendingIdempotencyKey: attempt.idempotencyKey,
    );

    final repo = ref.read(qualityRepositoryProvider);

    try {
      ModerationOperation operation;
      var trackedAttempt = attempt;

      if (trackedAttempt.operationId != null) {
        operation = await repo.getModerationOperation(
          trackedAttempt.operationId!,
        );
      } else {
        operation = await repo.submitModerationDecision(
          materialId,
          ModerationDecisionRequest(
            action: action,
            expectedRevision: expectedRevision,
            reason: normalizedReason,
          ),
          idempotencyKey: trackedAttempt.idempotencyKey,
        );
        trackedAttempt = trackedAttempt.copyWith(operationId: operation.id);
        _lastAttempt = trackedAttempt;
      }

      var attempts = 0;
      while (operation.state == ModerationOperationState.pendingApplication &&
          attempts < _maxPollAttempts) {
        attempts++;
        operation = await repo.getModerationOperation(operation.id);
        trackedAttempt = trackedAttempt.copyWith(operationId: operation.id);
        _lastAttempt = trackedAttempt;
      }

      if (operation.state == ModerationOperationState.failed) {
        final failure = operation.failure;
        final isConflict =
            failure?.statusCode == 409 ||
            failure?.code.toUpperCase() == 'STALE_REVISION';
        _lastAttempt = null;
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
          state = ModerationDecisionState(
            errorMessage:
                'La operación sigue pendiente de aplicación (${operation.id}). Pulsa nuevamente para verificar su estado sin duplicar la solicitud.',
            pendingOperationId: trackedAttempt.operationId,
            pendingIdempotencyKey: trackedAttempt.idempotencyKey,
          );
        }
        return null;
      }

      final applied = operation.result;
      if (applied == null) {
        _lastAttempt = null;
        if (ref.mounted) {
          state = const ModerationDecisionState(
            errorMessage: 'Respuesta inválida de Quality: la operación figura aplicada pero no incluye el estado resultante del material.',
          );
        }
        return null;
      }

      _lastAttempt = null;
      _refreshQueueAndDetail(materialId);

      if (ref.mounted) {
        state = ModerationDecisionState(resolvedMaterial: applied);
      }
      return applied;
    } catch (error) {
      final isStale = _isStaleRevisionError(error);
      if (isStale) {
        _lastAttempt = null;
        _refreshQueueAndDetail(materialId);
      }
      if (ref.mounted) {
        state = ModerationDecisionState(
          errorMessage: _mapErrorMessage(error, isStale: isStale),
          isStaleConflict: isStale,
          pendingOperationId: isStale ? null : _lastAttempt?.operationId,
          pendingIdempotencyKey: isStale ? null : _lastAttempt?.idempotencyKey,
        );
      }
      return null;
    }
  }

  void clearError() {
    if (state.isSubmitting) return;
    state = ModerationDecisionState(
      resolvedMaterial: state.resolvedMaterial,
      pendingOperationId: state.pendingOperationId,
      pendingIdempotencyKey: state.pendingIdempotencyKey,
    );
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

  static String _generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    String hex(int value) => value.toRadixString(16).padLeft(2, '0');
    final b = bytes.map(hex).toList(growable: false);
    return '${b[0]}${b[1]}${b[2]}${b[3]}-'
        '${b[4]}${b[5]}-'
        '${b[6]}${b[7]}-'
        '${b[8]}${b[9]}-'
        '${b[10]}${b[11]}${b[12]}${b[13]}${b[14]}${b[15]}';
  }
}

final moderationDecisionProvider = NotifierProvider.autoDispose
    .family<ModerationDecisionNotifier, ModerationDecisionState, String>(
      (_) => ModerationDecisionNotifier(),
    );
