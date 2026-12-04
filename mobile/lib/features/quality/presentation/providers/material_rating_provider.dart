import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/session/session_controller.dart';
import '../../../../core/session/session_revision.dart';
import '../../../../models/user_model.dart';
import '../../../auth/data/mock_auth_repository.dart' show authStateProvider;
import '../../domain/models/quality_error.dart';
import '../../domain/models/rating_model.dart';
import 'favorites_provider.dart' show readActiveQualityUserId;
import 'material_quality_indicators_provider.dart';
import 'quality_repository_provider.dart';

final _qualityUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Valida que un identificador cumpla el formato UUID requerido por el contrato Quality (S3-27).
bool isValidQualityMaterialUuid(String materialId) =>
    _qualityUuidRegex.hasMatch(materialId.trim());

/// Estado de la calificación propia del usuario autenticado para un material (Issue #415 - S3-M28).
///
/// - [myRating] refleja únicamente el último resultado confirmado por el servidor (`null` si no ha calificado).
/// - Nunca confirma localmente una calificación rechazada por el servidor.
/// - Permite reintentar el último puntaje fallido ([lastFailedScore]) o la consulta inicial ([loadFailed]).
class MaterialRatingState {
  const MaterialRatingState({
    this.myRating,
    this.isLoadingMyRating = false,
    this.hasLoadedMyRating = false,
    this.isSubmitting = false,
    this.errorMessage,
    this.statusCode,
    this.errorCode,
    this.lastFailedScore,
    this.loadFailed = false,
    this.activeUserId,
    this.confirmationMessage,
  });

  final Rating? myRating;
  final bool isLoadingMyRating;
  final bool hasLoadedMyRating;
  final bool isSubmitting;
  final String? errorMessage;
  final int? statusCode;
  final String? errorCode;
  final int? lastFailedScore;
  final bool loadFailed;
  final String? activeUserId;
  final String? confirmationMessage;

  int? get confirmedScore => myRating?.score;
  bool get hasError =>
      errorMessage != null && !isSubmitting && !isLoadingMyRating;
  bool get canRetry => hasError && (lastFailedScore != null || loadFailed);
  bool get isSelfRatingForbidden => errorCode == 'SELF_RATING_FORBIDDEN';
  bool get isUnauthenticatedError =>
      statusCode == 401 || errorCode == 'UNAUTHENTICATED';

  MaterialRatingState copyWith({
    Rating? myRating,
    bool clearMyRating = false,
    bool? isLoadingMyRating,
    bool? hasLoadedMyRating,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
    int? statusCode,
    String? errorCode,
    int? lastFailedScore,
    bool clearFailedScore = false,
    bool? loadFailed,
    String? activeUserId,
    bool clearActiveUser = false,
    String? confirmationMessage,
    bool clearConfirmation = false,
  }) {
    return MaterialRatingState(
      myRating: clearMyRating ? null : (myRating ?? this.myRating),
      isLoadingMyRating: isLoadingMyRating ?? this.isLoadingMyRating,
      hasLoadedMyRating: hasLoadedMyRating ?? this.hasLoadedMyRating,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      statusCode: clearError ? null : (statusCode ?? this.statusCode),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      lastFailedScore: clearFailedScore
          ? null
          : (lastFailedScore ?? this.lastFailedScore),
      loadFailed: loadFailed ?? this.loadFailed,
      activeUserId: clearActiveUser
          ? null
          : (activeUserId ?? this.activeUserId),
      confirmationMessage: clearConfirmation
          ? null
          : (confirmationMessage ?? this.confirmationMessage),
    );
  }
}

/// Traduce errores de Quality/Gateway en operaciones de calificación a mensajes claros en español (#415).
String materialRatingErrorMessage(Object error, {bool isLoading = false}) {
  if (error is DioException && error.type == DioExceptionType.cancel) {
    return 'Operación de calificación cancelada.';
  }

  QualityApiException? qualityError;
  ApiException? apiError;
  if (error is QualityApiException) {
    qualityError = error;
    apiError = error;
  } else if (error is DioException && error.error is QualityApiException) {
    qualityError = error.error as QualityApiException;
    apiError = qualityError;
  } else if (error is DioException && error.error is ApiException) {
    apiError = error.error as ApiException;
  } else if (error is ApiException) {
    apiError = error;
  } else if (error is ArgumentError) {
    return 'La calificación debe ser un número entero entre 1 y 5.';
  }

  if (apiError == null) {
    return isLoading
        ? 'No fue posible consultar tu calificación. Verifica tu conexión e intenta nuevamente.'
        : 'No fue posible guardar tu calificación. Verifica tu conexión e intenta nuevamente.';
  }

  final serverMessage = apiError.message.trim();
  final code = qualityError?.errorCode?.trim().toUpperCase();

  if (code == 'SELF_RATING_FORBIDDEN') {
    return 'No puedes calificar tu propio material.';
  }

  switch (apiError.statusCode) {
    case 400:
      return serverMessage.isNotEmpty
          ? serverMessage
          : 'La calificación debe ser un número entero entre 1 y 5.';
    case 401:
      return 'Inicia sesión con una cuenta activa para calificar este material.';
    case 403:
      return serverMessage.isNotEmpty
          ? serverMessage
          : 'Tu cuenta no tiene permisos para calificar este material.';
    case 404:
      return 'El material no está disponible para recibir calificaciones.';
    case 502:
    case 503:
      return 'El servicio de calificaciones no está disponible ahora. Intenta nuevamente.';
    default:
      return serverMessage.isNotEmpty
          ? serverMessage
          : (isLoading
                ? 'No fue posible consultar tu calificación. Intenta nuevamente.'
                : 'No fue posible guardar tu calificación. Intenta nuevamente.');
  }
}

/// Notifier que coordina lectura (`GET /ratings/me`) y registro/actualización
/// (`PUT /ratings/me`) de la calificación propia del usuario autenticado (#415).
class MaterialRatingNotifier extends Notifier<MaterialRatingState> {
  MaterialRatingNotifier(this.materialId);

  final String materialId;
  CancelToken? _cancelToken;
  int _activeOperationId = 0;
  int? _inFlightOperationId;
  int? _submittingRevision;
  String? _submittingUserId;
  String? _submittingAccessToken;

  @override
  MaterialRatingState build() {
    ref.onDispose(() => _cancelToken?.cancel());

    ref.listen<int>(sessionRevisionProvider, (previous, next) {
      _handleSessionChange();
    });
    ref.listen<AsyncValue<UserModel?>>(authStateProvider, (previous, next) {
      _handleSessionChange();
    });

    final activeUserId = readActiveQualityUserId(ref);
    return MaterialRatingState(activeUserId: activeUserId);
  }

  bool _isSameUser(String? uploaderId, String? userId) {
    if (uploaderId == null || userId == null) return false;
    final a = uploaderId.trim().toLowerCase();
    final b = userId.trim().toLowerCase();
    return a.isNotEmpty && b.isNotEmpty && a == b;
  }

  void _handleSessionChange() {
    final currentUserId = readActiveQualityUserId(ref);
    final currentRevision = ref.read(sessionRevisionProvider);
    final currentToken = ref
        .read(sessionControllerProvider)
        .current
        ?.accessToken;
    final inFlightOpId = _inFlightOperationId;

    final sessionChangedDuringInFlight =
        inFlightOpId != null &&
        (currentRevision != _submittingRevision ||
            currentUserId != _submittingUserId ||
            currentToken != _submittingAccessToken);

    if (sessionChangedDuringInFlight) {
      if (currentUserId != null ||
          (_submittingRevision != null &&
              currentRevision > _submittingRevision! + 1)) {
        if (_activeOperationId == inFlightOpId) {
          ++_activeOperationId;
        }
        _cancelToken?.cancel();
        _cancelToken = null;
        _inFlightOperationId = null;
        _submittingRevision = null;
      }
    }

    // Al cerrar sesión se limpia inmediatamente la calificación privada del usuario anterior.
    if (currentUserId == null) {
      if (state.activeUserId != null ||
          state.myRating != null ||
          state.isSubmitting ||
          state.isLoadingMyRating ||
          sessionChangedDuringInFlight) {
        state = const MaterialRatingState(activeUserId: null);
      }
      return;
    }

    // Si hay una operación en vuelo de esta misma sesión sin cambios, no interrumpirla.
    if (inFlightOpId != null && !sessionChangedDuringInFlight) {
      return;
    }

    // Si cambió de usuario o se recuperó tras un 401, restablecer al estado limpio del nuevo usuario.
    if (currentUserId != state.activeUserId ||
        sessionChangedDuringInFlight ||
        state.statusCode == 401) {
      state = MaterialRatingState(activeUserId: currentUserId);
    }
  }

  /// Consulta la calificación previa del usuario autenticado (`GET /quality/materials/:id/ratings/me`).
  ///
  /// Un `404` del repositorio se interpreta como `null` (sin calificación previa) según S3-27.
  Future<void> loadMyRating({bool force = false, String? uploaderId}) async {
    if (state.isLoadingMyRating || state.isSubmitting) return;

    final userId = readActiveQualityUserId(ref);
    if (userId == null) {
      state = const MaterialRatingState(activeUserId: null);
      return;
    }

    if (!isValidQualityMaterialUuid(materialId)) {
      state = state.copyWith(
        hasLoadedMyRating: true,
        isLoadingMyRating: false,
        activeUserId: userId,
      );
      return;
    }

    if (_isSameUser(uploaderId, userId)) {
      state = MaterialRatingState(
        hasLoadedMyRating: true,
        activeUserId: userId,
      );
      return;
    }

    if (!force && state.hasLoadedMyRating && state.activeUserId == userId) {
      return;
    }

    final operationId = ++_activeOperationId;
    final revision = ref.read(sessionRevisionProvider);
    final submittingToken = ref
        .read(sessionControllerProvider)
        .current
        ?.accessToken;
    _inFlightOperationId = operationId;
    _submittingRevision = revision;
    _submittingUserId = userId;
    _submittingAccessToken = submittingToken;
    final previousRating = state.myRating;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    state = state.copyWith(
      isLoadingMyRating: true,
      clearError: true,
      clearConfirmation: true,
      loadFailed: false,
      activeUserId: userId,
    );

    try {
      final repository = ref.read(qualityRepositoryProvider);
      final rating = await repository.getMyRating(
        materialId,
        cancelToken: cancelToken,
      );

      if (!ref.mounted ||
          _activeOperationId != operationId ||
          ref.read(sessionRevisionProvider) != revision ||
          readActiveQualityUserId(ref) != userId) {
        return;
      }

      state = MaterialRatingState(
        myRating: rating,
        isLoadingMyRating: false,
        hasLoadedMyRating: true,
        activeUserId: userId,
      );
    } catch (error) {
      if (!ref.mounted || _activeOperationId != operationId) {
        return;
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        return;
      }

      final (qualityErr, apiErr) = _extractApiError(error);
      final currentUserId = readActiveQualityUserId(ref);
      final activeSession = ref.read(sessionControllerProvider).current;
      final currentRevision = ref.read(sessionRevisionProvider);
      final isUnauthorized = apiErr?.statusCode == 401;

      if (isUnauthorized) {
        if (activeSession != null ||
            currentUserId != null ||
            currentRevision > revision + 1) {
          return;
        }
      } else if (currentRevision != revision || currentUserId != userId) {
        return;
      }

      state = MaterialRatingState(
        myRating: isUnauthorized ? null : previousRating,
        isLoadingMyRating: false,
        hasLoadedMyRating: false,
        errorMessage: materialRatingErrorMessage(error, isLoading: true),
        statusCode: apiErr?.statusCode,
        errorCode:
            qualityErr?.errorCode ??
            (isUnauthorized ? 'UNAUTHENTICATED' : null),
        loadFailed: !isUnauthorized,
        activeUserId: isUnauthorized ? null : currentUserId,
      );
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
      }
      if (_inFlightOperationId == operationId) {
        _inFlightOperationId = null;
      }
      if (_activeOperationId == operationId) {
        _submittingRevision = null;
      }
    }
  }

  /// Registra o actualiza la calificación propia (`PUT /quality/materials/:id/ratings/me`).
  ///
  /// - Valida escala 1..5, sesión activa y elegibilidad de autor antes de enviar.
  /// - Evita envíos simultáneos mientras [MaterialRatingState.isSubmitting] es `true`.
  /// - Si el servidor rechaza o falla la petición, conserva la última calificación confirmada
  ///   y habilita reintento cuando corresponde.
  Future<bool> submitRating(int score, {String? uploaderId}) async {
    if (state.isSubmitting) return false;

    if (score < 1 || score > 5) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'La calificación debe ser un número entero entre 1 y 5.',
        statusCode: 400,
        errorCode: 'VALIDATION_ERROR',
        clearFailedScore: true,
        loadFailed: false,
        clearConfirmation: true,
      );
      return false;
    }

    final userId = readActiveQualityUserId(ref);
    if (userId == null) {
      state = state.copyWith(
        clearMyRating: true,
        isSubmitting: false,
        errorMessage:
            'Inicia sesión con una cuenta activa para calificar este material.',
        statusCode: 401,
        errorCode: 'UNAUTHENTICATED',
        clearFailedScore: true,
        loadFailed: false,
        clearActiveUser: true,
        clearConfirmation: true,
      );
      return false;
    }

    if (_isSameUser(uploaderId, userId)) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'No puedes calificar tu propio material.',
        statusCode: 403,
        errorCode: 'SELF_RATING_FORBIDDEN',
        clearFailedScore: true,
        loadFailed: false,
        activeUserId: userId,
        clearConfirmation: true,
      );
      return false;
    }

    if (!isValidQualityMaterialUuid(materialId)) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage:
            'El identificador del material no es válido para calificar.',
        statusCode: 400,
        errorCode: 'VALIDATION_ERROR',
        clearFailedScore: true,
        loadFailed: false,
        activeUserId: userId,
        clearConfirmation: true,
      );
      return false;
    }

    final operationId = ++_activeOperationId;
    final revision = ref.read(sessionRevisionProvider);
    final submittingToken = ref
        .read(sessionControllerProvider)
        .current
        ?.accessToken;
    _inFlightOperationId = operationId;
    _submittingRevision = revision;
    _submittingUserId = userId;
    _submittingAccessToken = submittingToken;

    final previousRating = state.myRating;
    final previousLoaded = state.hasLoadedMyRating;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    state = state.copyWith(
      isSubmitting: true,
      isLoadingMyRating: false,
      clearError: true,
      clearFailedScore: true,
      loadFailed: false,
      clearConfirmation: true,
      activeUserId: userId,
    );

    try {
      final repository = ref.read(qualityRepositoryProvider);
      final confirmed = await repository.upsertRating(
        materialId,
        RatingUpsert(score: score, comment: previousRating?.comment),
        cancelToken: cancelToken,
      );

      if (!ref.mounted ||
          _activeOperationId != operationId ||
          ref.read(sessionRevisionProvider) != revision ||
          readActiveQualityUserId(ref) != userId) {
        return false;
      }

      ref.invalidate(materialRatingSummaryProvider(materialId));
      final authorId = uploaderId?.trim();
      if (authorId != null && authorId.isNotEmpty) {
        ref.invalidate(authorReputationScoreProvider(authorId));
      }

      final wasUpdate = previousRating != null;
      final starLabel = confirmed.score == 1 ? 'estrella' : 'estrellas';
      state = MaterialRatingState(
        myRating: confirmed,
        isLoadingMyRating: false,
        hasLoadedMyRating: true,
        isSubmitting: false,
        activeUserId: userId,
        confirmationMessage: wasUpdate
            ? 'Calificación actualizada: ${confirmed.score} de 5 $starLabel.'
            : 'Calificación registrada: ${confirmed.score} de 5 $starLabel.',
      );
      return true;
    } catch (error) {
      if (!ref.mounted || _activeOperationId != operationId) {
        return false;
      }

      final (qualityErr, apiErr) = _extractApiError(error);
      final currentUserId = readActiveQualityUserId(ref);
      final activeSession = ref.read(sessionControllerProvider).current;
      final currentRevision = ref.read(sessionRevisionProvider);
      final isUnauthorized = apiErr?.statusCode == 401;

      if (isUnauthorized) {
        if (activeSession != null ||
            currentUserId != null ||
            currentRevision > revision + 1) {
          return false;
        }
      } else if (currentRevision != revision || currentUserId != userId) {
        return false;
      }

      final errorCode =
          qualityErr?.errorCode ?? (isUnauthorized ? 'UNAUTHENTICATED' : null);
      final nonRetryablePermission =
          errorCode == 'SELF_RATING_FORBIDDEN' ||
          apiErr?.statusCode == 403 ||
          apiErr?.statusCode == 400 ||
          isUnauthorized;

      // Conserva siempre el último valor confirmado; nunca confirma un rechazo del servidor.
      state = MaterialRatingState(
        myRating: isUnauthorized ? null : previousRating,
        isLoadingMyRating: false,
        hasLoadedMyRating: isUnauthorized ? false : previousLoaded,
        isSubmitting: false,
        errorMessage: materialRatingErrorMessage(error),
        statusCode: apiErr?.statusCode,
        errorCode: errorCode,
        lastFailedScore: nonRetryablePermission ? null : score,
        loadFailed: false,
        activeUserId: isUnauthorized ? null : currentUserId,
      );
      return false;
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
      }
      if (_inFlightOperationId == operationId) {
        _inFlightOperationId = null;
      }
      if (_activeOperationId == operationId) {
        _submittingRevision = null;
      }
    }
  }

  /// Reintenta el último envío o consulta de calificación fallida.
  Future<bool> retry({String? uploaderId}) async {
    final failedScore = state.lastFailedScore;
    if (failedScore != null) {
      return submitRating(failedScore, uploaderId: uploaderId);
    }
    if (state.loadFailed) {
      await loadMyRating(force: true, uploaderId: uploaderId);
      return !state.hasError;
    }
    return false;
  }

  void clearError() {
    state = state.copyWith(
      clearError: true,
      clearFailedScore: true,
      loadFailed: false,
    );
  }

  (QualityApiException?, ApiException?) _extractApiError(Object error) {
    if (error is QualityApiException) {
      return (error, error);
    }
    if (error is DioException) {
      if (error.error is QualityApiException) {
        final q = error.error as QualityApiException;
        return (q, q);
      }
      if (error.error is ApiException) {
        return (null, error.error as ApiException);
      }
    }
    if (error is ApiException) {
      return (null, error);
    }
    return (null, null);
  }
}

/// Provider familiar por `materialId` para registrar y actualizar la calificación propia (#415).
final materialRatingProvider =
    NotifierProvider.family<
      MaterialRatingNotifier,
      MaterialRatingState,
      String
    >(MaterialRatingNotifier.new);
