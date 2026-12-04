import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../auth/data/mock_auth_repository.dart';
import '../../domain/models/moderation_model.dart';
import '../../domain/models/quality_error.dart';
import 'moderation_queue_provider.dart';
import 'moderation_review_provider.dart';
import 'quality_repository_provider.dart';

/// Huella de una intención de decisión para conservar `operationId` e `Idempotency-Key` (#411, #421).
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

/// Estado de la resolución de moderación y verificación sobre un material (#411, #421).
class ModerationDecisionState {
  final bool isSubmitting;
  final ModerationAction? activeAction;
  final AppliedMaterial? resolvedMaterial;
  final ModerationAction? lastAppliedAction;
  final String? errorMessage;
  final bool isStaleConflict;
  final String? pendingOperationId;
  final ModerationAction? pendingAction;
  final String? pendingIdempotencyKey;

  const ModerationDecisionState({
    this.isSubmitting = false,
    this.activeAction,
    this.resolvedMaterial,
    this.lastAppliedAction,
    this.errorMessage,
    this.isStaleConflict = false,
    this.pendingOperationId,
    this.pendingAction,
    this.pendingIdempotencyKey,
  });

  bool get isResolved => resolvedMaterial != null;
  bool get hasPendingOperation =>
      pendingOperationId != null && pendingOperationId!.isNotEmpty;
}

/// Gestiona aprobar, rechazar y verificar materiales desde moderación (#411, #421).
class ModerationDecisionNotifier extends Notifier<ModerationDecisionState> {
  static const int _maxPollAttempts = 3;
  static final Random _random = Random.secure();

  _DecisionAttemptContext? _lastAttempt;
  int _sessionGeneration = 0;

  @override
  ModerationDecisionState build() {
    ref.listen(authStateProvider, (previous, next) {
      if (previous == null || !previous.hasValue || !next.hasValue) return;
      if (previous.value?.id == next.value?.id) return;
      _sessionGeneration++;
      _lastAttempt = null;
      state = const ModerationDecisionState();
    });
    return const ModerationDecisionState();
  }

  bool _isStaleSession(int requestSession) {
    return !ref.mounted || _sessionGeneration != requestSession;
  }

  bool _requiresReason(ModerationAction action) {
    return action == ModerationAction.reject ||
        action == ModerationAction.retire ||
        action == ModerationAction.reopen ||
        action == ModerationAction.revokeVerification;
  }

  /// Envía una decisión autorizada (`APPROVE`, `REJECT`, `VERIFY`, `REVOKE_VERIFICATION`).
  Future<AppliedMaterial?> submitDecision({
    required String materialId,
    required ModerationAction action,
    required int expectedRevision,
    String? reason,
  }) async {
    if (state.isSubmitting) return null;

    if (state.hasPendingOperation) {
      return checkPendingOperationStatus(materialId);
    }

    const supportedActions = {
      ModerationAction.approve,
      ModerationAction.reject,
      ModerationAction.verify,
      ModerationAction.revokeVerification,
      ModerationAction.retire,
    };

    if (!supportedActions.contains(action)) {
      state = ModerationDecisionState(
        resolvedMaterial: state.resolvedMaterial,
        lastAppliedAction: state.lastAppliedAction,
        errorMessage: 'Acción de moderación no soportada en esta vista.',
      );
      return null;
    }

    final trimmedReason = reason?.trim();
    final normalizedReason = (trimmedReason == null || trimmedReason.isEmpty)
        ? null
        : trimmedReason;

    if (_requiresReason(action) && normalizedReason == null) {
      final missingReasonMessage = switch (action) {
        ModerationAction.revokeVerification =>
          'Debes indicar un motivo para revocar la verificación del material.',
        ModerationAction.retire =>
          'Debes indicar un motivo para retirar el material.',
        _ => 'Debes indicar un motivo para rechazar el material.',
      };
      state = ModerationDecisionState(
        resolvedMaterial: state.resolvedMaterial,
        lastAppliedAction: state.lastAppliedAction,
        errorMessage: missingReasonMessage,
      );
      return null;
    }

    final requestSession = _sessionGeneration;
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
      lastAppliedAction: state.lastAppliedAction,
      pendingOperationId: attempt.operationId,
      pendingAction: attempt.operationId != null ? attempt.action : null,
      pendingIdempotencyKey: attempt.idempotencyKey,
    );

    final repo = ref.read(qualityRepositoryProvider);

    try {
      var trackedAttempt = attempt;
      var operation = await repo.submitModerationDecision(
        materialId,
        ModerationDecisionRequest(
          action: action,
          expectedRevision: expectedRevision,
          reason: normalizedReason,
        ),
        idempotencyKey: trackedAttempt.idempotencyKey,
      );

      if (_isStaleSession(requestSession)) return null;

      trackedAttempt = trackedAttempt.copyWith(operationId: operation.id);
      _lastAttempt = trackedAttempt;

      return await _resolveOrPollOperation(
        materialId: materialId,
        initialOperation: operation,
        trackedAttempt: trackedAttempt,
        requestSession: requestSession,
      );
    } catch (error) {
      if (_isStaleSession(requestSession)) return null;
      return _handleExecutionError(
        error: error,
        materialId: materialId,
        requestSession: requestSession,
      );
    }
  }

  /// Consulta únicamente el estado del `operationId` pendiente sin enviar un nuevo POST.
  Future<AppliedMaterial?> checkPendingOperationStatus(
    String materialId,
  ) async {
    if (state.isSubmitting) return null;

    final operationId = state.pendingOperationId ?? _lastAttempt?.operationId;
    if (operationId == null || operationId.isEmpty) return null;

    final requestSession = _sessionGeneration;
    final trackedAttempt =
        _lastAttempt ??
        _DecisionAttemptContext(
          action: state.pendingAction ?? ModerationAction.approve,
          expectedRevision: 0,
          normalizedReason: null,
          idempotencyKey: state.pendingIdempotencyKey ?? _generateUuidV4(),
          operationId: operationId,
        );

    state = ModerationDecisionState(
      isSubmitting: true,
      activeAction: trackedAttempt.action,
      resolvedMaterial: state.resolvedMaterial,
      lastAppliedAction: state.lastAppliedAction,
      pendingOperationId: operationId,
      pendingAction: trackedAttempt.action,
      pendingIdempotencyKey: trackedAttempt.idempotencyKey,
    );

    final repo = ref.read(qualityRepositoryProvider);

    try {
      final operation = await repo.getModerationOperation(operationId);

      if (_isStaleSession(requestSession)) return null;

      final updatedAttempt = trackedAttempt.copyWith(operationId: operation.id);
      _lastAttempt = updatedAttempt;

      return await _resolveOrPollOperation(
        materialId: materialId,
        initialOperation: operation,
        trackedAttempt: updatedAttempt,
        requestSession: requestSession,
      );
    } catch (error) {
      if (_isStaleSession(requestSession)) return null;
      return _handleExecutionError(
        error: error,
        materialId: materialId,
        requestSession: requestSession,
      );
    }
  }

  Future<AppliedMaterial?> _resolveOrPollOperation({
    required String materialId,
    required ModerationOperation initialOperation,
    required _DecisionAttemptContext trackedAttempt,
    required int requestSession,
  }) async {
    final repo = ref.read(qualityRepositoryProvider);
    var operation = initialOperation;
    var currentAttempt = trackedAttempt;

    var attempts = 0;
    while (operation.state == ModerationOperationState.pendingApplication &&
        attempts < _maxPollAttempts) {
      attempts++;
      operation = await repo.getModerationOperation(operation.id);
      if (_isStaleSession(requestSession)) return null;

      currentAttempt = currentAttempt.copyWith(operationId: operation.id);
      _lastAttempt = currentAttempt;
    }

    if (_isStaleSession(requestSession)) return null;

    if (operation.state == ModerationOperationState.failed) {
      final failure = operation.failure;
      final normalizedCode = failure?.code.trim().toUpperCase();
      final isConflict =
          failure?.statusCode == 409 ||
          normalizedCode == 'STALE_REVISION' ||
          normalizedCode == 'INVALID_TRANSITION';
      _lastAttempt = null;
      _refreshQueueAndDetail(materialId);
      state = ModerationDecisionState(
        resolvedMaterial: state.resolvedMaterial,
        lastAppliedAction: state.lastAppliedAction,
        errorMessage: isConflict
            ? 'Otro moderador ya resolvió este material o su revisión cambió. Se actualizó su estado.'
            : (failure?.message ??
                  'La operación falló. Puedes revisar nuevamente y decidir.'),
        isStaleConflict: isConflict,
      );
      return null;
    }

    if (operation.state != ModerationOperationState.applied) {
      state = ModerationDecisionState(
        resolvedMaterial: state.resolvedMaterial,
        lastAppliedAction: state.lastAppliedAction,
        errorMessage:
            'La operación sigue pendiente de aplicación (${operation.id}). Pulsa "Verificar estado" para consultar su progreso.',
        pendingOperationId: currentAttempt.operationId,
        pendingAction: currentAttempt.action,
        pendingIdempotencyKey: currentAttempt.idempotencyKey,
      );
      return null;
    }

    final applied = operation.result;
    if (applied == null) {
      _lastAttempt = null;
      state = ModerationDecisionState(
        resolvedMaterial: state.resolvedMaterial,
        lastAppliedAction: state.lastAppliedAction,
        errorMessage: 'Respuesta inválida de Quality: la operación figura aplicada pero no incluye el estado resultante del material.',
      );
      return null;
    }

    _lastAttempt = null;
    _refreshQueueAndDetail(materialId);

    if (_isStaleSession(requestSession)) return null;

    state = ModerationDecisionState(
      resolvedMaterial: applied,
      lastAppliedAction: operation.action,
    );
    return applied;
  }

  AppliedMaterial? _handleExecutionError({
    required Object error,
    required String materialId,
    required int requestSession,
  }) {
    if (_isStaleSession(requestSession)) return null;

    final isStale = _isStaleRevisionError(error);
    if (isStale) {
      _lastAttempt = null;
      _refreshQueueAndDetail(materialId);
    }
    if (_isStaleSession(requestSession)) return null;

    final keptOperationId = isStale ? null : _lastAttempt?.operationId;
    state = ModerationDecisionState(
      resolvedMaterial: state.resolvedMaterial,
      lastAppliedAction: state.lastAppliedAction,
      errorMessage: _mapErrorMessage(error, isStale: isStale),
      isStaleConflict: isStale,
      pendingOperationId: keptOperationId,
      pendingAction: keptOperationId != null ? _lastAttempt?.action : null,
      pendingIdempotencyKey: isStale ? null : _lastAttempt?.idempotencyKey,
    );
    return null;
  }

  void clearError() {
    if (state.isSubmitting) return;
    state = ModerationDecisionState(
      resolvedMaterial: state.resolvedMaterial,
      lastAppliedAction: state.lastAppliedAction,
      pendingOperationId: state.pendingOperationId,
      pendingAction: state.pendingAction,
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
          normalizedCode == 'INVALID_TRANSITION' ||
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
      return 'Otro moderador ya resolvió este material o su revisión cambió en el servidor. Se refrescó la información.';
    }
    if (error is QualityApiException) {
      final normalizedCode = error.errorCode?.trim().toUpperCase();
      if (normalizedCode == 'SELF_REVIEW_FORBIDDEN') {
        return 'No puedes moderar ni verificar un material subido por tu propia cuenta.';
      }
      return switch (error.statusCode) {
        400 => error.message,
        401 => 'Tu sesión expiró. Vuelve a iniciar sesión para moderar.',
        403 =>
          'No tienes permisos para ejecutar esta acción sobre el material.',
        404 => 'El material ya no está disponible para moderación.',
        502 || 503 =>
          'El servicio de moderación no está disponible. Intenta nuevamente.',
        _ => error.message,
      };
    }
    if (error is ApiException) {
      return switch (error.statusCode) {
        401 => 'Tu sesión expiró. Vuelve a iniciar sesión para moderar.',
        403 =>
          'No tienes permisos para ejecutar esta acción sobre el material.',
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

final moderationDecisionProvider =
    NotifierProvider.family<
      ModerationDecisionNotifier,
      ModerationDecisionState,
      String
    >((_) => ModerationDecisionNotifier());
