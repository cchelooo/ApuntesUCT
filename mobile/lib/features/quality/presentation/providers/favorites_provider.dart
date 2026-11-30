import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/session/session_controller.dart';
import '../../../../core/session/session_revision.dart';
import '../../../../models/user_model.dart';
import '../../../auth/data/mock_auth_repository.dart'
    show AuthStateNotifier, authStateProvider;
import '../../../materials/data/dio_material_repository.dart';
import '../../../materials/domain/models/material_detail.dart';
import '../../../materials/domain/models/material_summary.dart';
import '../../../materials/domain/repositories/material_repository.dart';
import '../../domain/models/favorite_item.dart';
import '../../domain/models/favorite_model.dart';
import '../../domain/models/quality_error.dart';
import 'quality_repository_provider.dart';

/// Estados posibles de la pantalla de favoritos (Criterio 1 y 3: carga, datos, vacío, error).
enum FavoritesStatus { initial, loading, data, empty, error }

/// Escenarios de prueba explícitos para verificación visual en fase de preparación (S3-M09).
enum FavoritesDemoScenario { withData, empty, error, loading }

/// Traduce errores de API/red al consultar el listado personal de favoritos a mensajes en español.
String favoritesListErrorMessage(Object error) {
  if (error is DioException && error.type == DioExceptionType.cancel) {
    return 'Consulta de favoritos cancelada.';
  }

  ApiException? apiError;
  if (error is QualityApiException) {
    apiError = error;
  } else if (error is DioException && error.error is QualityApiException) {
    apiError = error.error as QualityApiException;
  } else if (error is DioException && error.error is ApiException) {
    apiError = error.error as ApiException;
  } else if (error is ApiException) {
    apiError = error;
  }

  if (apiError == null) {
    return 'No fue posible conectar con el servicio de favoritos. Verifica tu conexión e intenta nuevamente.';
  }

  final serverMessage = apiError.message.trim();
  switch (apiError.statusCode) {
    case 401:
      return 'Tu sesión expiró o no es válida. Inicia sesión nuevamente para ver tus favoritos.';
    case 403:
      return serverMessage.isNotEmpty
          ? serverMessage
          : 'Tu cuenta no tiene permisos para consultar favoritos.';
    case 502:
    case 503:
      return 'El servicio de favoritos no está disponible en este momento. Intenta nuevamente.';
    default:
      return serverMessage.isNotEmpty
          ? serverMessage
          : 'No fue posible cargar tus favoritos. Intenta nuevamente.';
  }
}

/// Estado inmutable de la pantalla de favoritos (#396, #418, #419).
class FavoritesState {
  final FavoritesStatus status;
  final List<FavoriteItem> items;
  final String? errorMessage;
  final int? statusCode;
  final String? errorCode;
  final String? activeUserId;
  final bool isPreparationMode;
  final FavoritesDemoScenario currentScenario;
  final int page;
  final int pageSize;
  final int total;
  final bool isLoadingMore;

  const FavoritesState({
    this.status = FavoritesStatus.initial,
    this.items = const [],
    this.errorMessage,
    this.statusCode,
    this.errorCode,
    this.activeUserId,
    this.isPreparationMode = true,
    this.currentScenario = FavoritesDemoScenario.withData,
    this.page = 1,
    this.pageSize = 20,
    this.total = 0,
    this.isLoadingMore = false,
  });

  bool get isLoading => status == FavoritesStatus.loading;
  bool get hasData => status == FavoritesStatus.data && items.isNotEmpty;
  bool get isEmpty =>
      status == FavoritesStatus.empty ||
      (status == FavoritesStatus.data && items.isEmpty);
  bool get hasError => status == FavoritesStatus.error;
  bool get hasNextPage => total > items.length && page * pageSize < total;

  bool containsMaterial(String materialId) =>
      items.any((item) => item.materialId == materialId);

  FavoritesState copyWith({
    FavoritesStatus? status,
    List<FavoriteItem>? items,
    String? errorMessage,
    bool clearError = false,
    int? statusCode,
    String? errorCode,
    String? activeUserId,
    bool? isPreparationMode,
    FavoritesDemoScenario? currentScenario,
    int? page,
    int? pageSize,
    int? total,
    bool? isLoadingMore,
  }) {
    return FavoritesState(
      status: status ?? this.status,
      items: items ?? this.items,
      errorMessage: clearError ? null : errorMessage,
      statusCode: clearError ? null : (statusCode ?? this.statusCode),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      activeUserId: activeUserId ?? this.activeUserId,
      isPreparationMode: isPreparationMode ?? this.isPreparationMode,
      currentScenario: currentScenario ?? this.currentScenario,
      page: page ?? this.page,
      pageSize: pageSize ?? this.pageSize,
      total: total ?? this.total,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FavoritesState &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          items.length == other.items.length &&
          errorMessage == other.errorMessage &&
          statusCode == other.statusCode &&
          errorCode == other.errorCode &&
          activeUserId == other.activeUserId &&
          isPreparationMode == other.isPreparationMode &&
          currentScenario == other.currentScenario &&
          page == other.page &&
          pageSize == other.pageSize &&
          total == other.total &&
          isLoadingMore == other.isLoadingMore;

  @override
  int get hashCode => Object.hash(
    status,
    items.length,
    errorMessage,
    statusCode,
    errorCode,
    activeUserId,
    isPreparationMode,
    currentScenario,
    page,
    pageSize,
    total,
    isLoadingMore,
  );
}

bool _isMockAuthOverrideActive(Ref ref) {
  return ref.read(authStateProvider.notifier).runtimeType != AuthStateNotifier;
}

/// Resuelve el identificador del usuario autenticado activo desde `SessionController` o `authStateProvider`.
String? resolveActiveQualityUserId(Ref ref) {
  ref.watch(sessionRevisionProvider);
  final sessionUser = ref.watch(sessionControllerProvider).current?.user;
  if (sessionUser != null && sessionUser.active) {
    return sessionUser.id;
  }
  if (_isMockAuthOverrideActive(ref)) {
    final authState = ref.watch(authStateProvider);
    final currentUser = authState.value;
    if (currentUser != null && currentUser.active) {
      return currentUser.id.isNotEmpty ? currentUser.id : currentUser.email;
    }
  }
  return null;
}

/// Lectura puntual sin suscripción del usuario autenticado activo.
String? readActiveQualityUserId(Ref ref) {
  final sessionUser = ref.read(sessionControllerProvider).current?.user;
  if (sessionUser != null && sessionUser.active) {
    return sessionUser.id;
  }
  if (_isMockAuthOverrideActive(ref)) {
    final authState = ref.read(authStateProvider);
    final currentUser = authState.value;
    if (currentUser != null && currentUser.active) {
      return currentUser.id.isNotEmpty ? currentUser.id : currentUser.email;
    }
  }
  return null;
}

/// Notifier responsable de gestionar el listado personal de favoritos (#396, #418, #419).
///
/// - En sesiones reales (`SessionController`), consulta `GET /quality/favorites/me` a través
///   de `qualityRepositoryProvider.getFavorites(page, pageSize)` respetando la paginación.
/// - Al quitar un favorito, actualiza la lista inmediatamente sin duplicar ni conservar entradas obsoletas.
/// - Al cerrar o cambiar de sesión, limpia de inmediato los favoritos del usuario anterior
///   e invalida cualquier petición en vuelo de la sesión previa.
class FavoritesNotifier extends Notifier<FavoritesState> {
  String? _trackedUserId;
  final Map<String, FavoriteItem> _confirmedAdded = {};
  final Set<String> _confirmedRemoved = {};
  final Set<String> _sessionRemovedMaterialIds = {};
  final Map<String, MaterialSummary> _knownSummaries = {};

  /// Materiales cuyo detalle público respondió `404`: se muestran como no disponibles.
  final Set<String> _unavailableMaterialIds = {};

  /// Detalles públicos en vuelo, para no repetir la misma consulta.
  final Set<String> _detailRequestsInFlight = {};

  /// Última entrada del servidor por material, para recomponer su tarjeta al llegar el detalle.
  final Map<String, Favorite> _serverFavoritesByMaterialId = {};

  /// Cancela los detalles en vuelo al cerrar o cambiar de sesión.
  CancelToken? _detailCancelToken;
  Future<void> _detailEnrichment = Future<void>.value();

  CancelToken? _cancelToken;
  int _activeOperationId = 0;
  int? _inFlightOperationId;
  int? _submittingRevision;
  String? _submittingUserId;
  String? _submittingAccessToken;
  bool _hasRequestedRepositoryLoad = false;

  /// Indica si el listado ya fue consultado al menos una vez contra el repositorio en la sesión actual.
  bool get hasLoadedFromRepository => _hasRequestedRepositoryLoad;

  /// Indica si un material fue eliminado explícitamente de favoritos durante la sesión activa.
  bool wasRemovedInSession(String materialId) =>
      _sessionRemovedMaterialIds.contains(materialId);

  @override
  FavoritesState build() {
    ref.onDispose(() {
      _cancelToken?.cancel();
      _detailCancelToken?.cancel();
    });

    ref.listen<int>(sessionRevisionProvider, (previous, next) {
      _handleSessionChange();
    });
    ref.listen<AsyncValue<UserModel?>>(authStateProvider, (previous, next) {
      _handleSessionChange();
    });

    final session = ref.read(sessionControllerProvider).current;
    final authState = ref.read(authStateProvider);
    final currentUserId = readActiveQualityUserId(ref);

    if (_trackedUserId != currentUserId) {
      _confirmedAdded.clear();
      _confirmedRemoved.clear();
      _sessionRemovedMaterialIds.clear();
      _resetDetailEnrichment();
      _hasRequestedRepositoryLoad = false;
      _trackedUserId = currentUserId;
    }

    if (session != null && session.user.active) {
      return FavoritesState(
        status: FavoritesStatus.initial,
        items: const [],
        activeUserId: session.user.id,
        isPreparationMode: false,
      );
    }

    if (authState.isLoading && currentUserId == null) {
      return const FavoritesState(
        status: FavoritesStatus.loading,
        items: [],
        activeUserId: null,
      );
    }

    if (currentUserId == null) {
      return const FavoritesState(
        status: FavoritesStatus.empty,
        items: [],
        activeUserId: null,
        isPreparationMode: false,
      );
    }

    final items = _composeConfirmedItems();
    return FavoritesState(
      status: items.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
      items: items,
      activeUserId: currentUserId,
      isPreparationMode: true,
      currentScenario: FavoritesDemoScenario.withData,
    );
  }

  void _handleSessionChange() {
    final session = ref.read(sessionControllerProvider).current;
    final currentUserId = readActiveQualityUserId(ref);
    final currentRevision = ref.read(sessionRevisionProvider);
    final currentToken = session?.accessToken;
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
        _cancelToken?.cancel();
        _cancelToken = null;
        if (_activeOperationId == inFlightOpId) {
          ++_activeOperationId;
        }
        _inFlightOperationId = null;
        _submittingRevision = null;
      }
    }

    if (currentUserId == null) {
      _confirmedAdded.clear();
      _confirmedRemoved.clear();
      _sessionRemovedMaterialIds.clear();
      _resetDetailEnrichment();
      _trackedUserId = null;
      state = const FavoritesState(
        status: FavoritesStatus.empty,
        items: [],
        activeUserId: null,
        isPreparationMode: false,
      );
      return;
    }

    if (inFlightOpId != null && !sessionChangedDuringInFlight) {
      return;
    }

    final userChanged = _trackedUserId != currentUserId;
    if (userChanged) {
      _confirmedAdded.clear();
      _confirmedRemoved.clear();
      _sessionRemovedMaterialIds.clear();
      _resetDetailEnrichment();
      _trackedUserId = currentUserId;
    }

    if (session == null) {
      // Modo legacy S3-M09 (authStateProvider mock sin SessionController)
      final items = _composeConfirmedItems();
      state = FavoritesState(
        status: items.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
        items: items,
        activeUserId: currentUserId,
        isPreparationMode: true,
        currentScenario: FavoritesDemoScenario.withData,
      );
      return;
    }

    if (userChanged ||
        state.activeUserId != currentUserId ||
        sessionChangedDuringInFlight ||
        state.statusCode == 401) {
      final shouldAutoReload = _hasRequestedRepositoryLoad;
      state = FavoritesState(
        status: shouldAutoReload
            ? FavoritesStatus.loading
            : FavoritesStatus.initial,
        items: const [],
        activeUserId: currentUserId,
        isPreparationMode: false,
      );
      if (shouldAutoReload) {
        unawaited(loadFavorites());
      }
    }
  }

  /// Registra metadatos de presentación de un material para enriquecer las entradas de favoritos.
  void registerMaterialSummary(MaterialSummary summary) {
    if (summary.id.trim().isNotEmpty) {
      _knownSummaries[summary.id] = summary;
    }
  }

  String _resolveFileTypeFromDetail(MaterialDetail detail) {
    final summary = detail.summary;
    if (summary.fileType.trim().isNotEmpty) {
      return summary.fileType.trim();
    }
    final mime = detail.currentVersion?.mimeType?.toLowerCase() ?? '';
    if (mime.contains('pdf')) return 'PDF';
    if (mime.contains('word') || mime.contains('document')) return 'DOCX';
    if (mime.contains('presentation') || mime.contains('powerpoint')) {
      return 'PPTX';
    }
    if (summary.materialType.trim().isNotEmpty) {
      return summary.materialType.trim().toUpperCase();
    }
    return 'PDF';
  }

  bool _hasKnownPresentationMetadata(String materialId) {
    final summary = _knownSummaries[materialId];
    if (summary != null && summary.title.trim().isNotEmpty) {
      return true;
    }
    for (final item in state.items) {
      if (item.materialId == materialId &&
          item.title.trim().isNotEmpty &&
          item.title != 'Material guardado' &&
          item.title != 'Material no disponible') {
        return true;
      }
    }
    final added = _confirmedAdded[materialId];
    if (added != null &&
        added.title.trim().isNotEmpty &&
        added.title != 'Material guardado' &&
        added.title != 'Material no disponible') {
      return true;
    }
    for (final fixture in FavoritesFixtures.defaultFavorites) {
      if (fixture.materialId == materialId && fixture.title.trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// Completa cuando terminan los detalles públicos lanzados hasta ahora (uso en pruebas).
  @visibleForTesting
  Future<void> get detailEnrichmentDone => _detailEnrichment;

  void _resetDetailEnrichment() {
    _detailCancelToken?.cancel();
    _detailCancelToken = null;
    _detailRequestsInFlight.clear();
    _unavailableMaterialIds.clear();
    _serverFavoritesByMaterialId.clear();
    _detailEnrichment = Future<void>.value();
  }

  bool _isNotFoundError(Object error) {
    if (error is ApiException) return error.statusCode == 404;
    if (error is DioException) {
      final inner = error.error;
      if (inner is ApiException) return inner.statusCode == 404;
      return error.response?.statusCode == 404;
    }
    return false;
  }

  /// Consulta en segundo plano el detalle público (`GET /materials/:id`) de los favoritos
  /// disponibles cuyos metadatos aún no se conocen (p. ej. guardados desde otro dispositivo).
  ///
  /// No bloquea el listado: cada tarjeta se actualiza al llegar su detalle, y un `404`
  /// marca sólo esa tarjeta como no disponible.
  void _startDetailEnrichment(
    List<Favorite> favorites, {
    required String userId,
  }) {
    for (final fav in favorites) {
      _serverFavoritesByMaterialId[fav.materialId] = fav;
    }

    final missingIds = <String>[];
    for (final fav in favorites) {
      if (!fav.available) continue;
      if (_unavailableMaterialIds.contains(fav.materialId)) continue;
      if (_hasKnownPresentationMetadata(fav.materialId)) continue;
      if (_detailRequestsInFlight.add(fav.materialId)) {
        missingIds.add(fav.materialId);
      }
    }
    if (missingIds.isEmpty) return;

    final cancelToken = _detailCancelToken ??= CancelToken();
    final materialRepo = ref.read(dioMaterialRepositoryProvider);
    final pending = [
      _detailEnrichment,
      for (final materialId in missingIds)
        _loadDetailFor(
          materialId,
          materialRepo,
          cancelToken: cancelToken,
          userId: userId,
        ),
    ];
    _detailEnrichment = Future.wait(pending).then((_) {});
  }

  Future<void> _loadDetailFor(
    String materialId,
    MaterialRepository materialRepo, {
    required CancelToken cancelToken,
    required String userId,
  }) async {
    bool isCurrent() =>
        ref.mounted &&
        !cancelToken.isCancelled &&
        readActiveQualityUserId(ref) == userId;

    try {
      final detail = await materialRepo.getDetail(
        materialId,
        cancelToken: cancelToken,
      );
      if (!isCurrent()) return;
      final summary = detail.summary;
      _knownSummaries[materialId] = MaterialSummary(
        id: summary.id,
        title: summary.title,
        description: summary.description,
        authorName: summary.authorName,
        uploaderId: summary.uploaderId,
        university: summary.university,
        career: summary.career,
        subject: summary.subject,
        professorReference: summary.professorReference,
        subjectName: summary.subjectName,
        careerName: summary.careerName,
        professor: summary.professor,
        fileType: _resolveFileTypeFromDetail(detail),
        academicYear: summary.academicYear,
        materialType: summary.materialType,
        status: summary.status,
        verified: summary.verified,
        downloadCount: summary.downloadCount,
        rating: summary.rating,
        createdAt: summary.createdAt,
      );
      _unavailableMaterialIds.remove(materialId);
      _refreshItemFor(materialId);
    } catch (error) {
      if (!isCurrent()) return;
      if (_isNotFoundError(error)) {
        // El material ya no existe o dejó de ser público: reflejarlo en su tarjeta.
        _knownSummaries.remove(materialId);
        _unavailableMaterialIds.add(materialId);
        _refreshItemFor(materialId);
      }
      // Otros fallos (red, 5xx) conservan el fallback y se reintentan en la próxima carga.
    } finally {
      if (identical(_detailCancelToken, cancelToken)) {
        _detailRequestsInFlight.remove(materialId);
      }
    }
  }

  /// Recompone la tarjeta de un material ya presente en el listado.
  void _refreshItemFor(String materialId) {
    final favorite = _serverFavoritesByMaterialId[materialId];
    if (favorite == null) return;
    final index = state.items.indexWhere(
      (item) => item.materialId == materialId,
    );
    if (index < 0) return;
    final updated = _mapFavoriteToItem(favorite);
    if (_confirmedAdded.containsKey(materialId)) {
      _confirmedAdded[materialId] = updated;
    }
    final items = [...state.items]..[index] = updated;
    state = state.copyWith(
      items: List<FavoriteItem>.unmodifiable(items),
      errorMessage: state.errorMessage,
    );
  }

  static bool _isGenericTitle(String title) =>
      title.trim().isEmpty ||
      title == 'Material guardado' ||
      title == 'Material no disponible';

  FavoriteItem _mapFavoriteToItem(Favorite favorite) {
    final summary = _knownSummaries[favorite.materialId];
    FavoriteItem? existing;
    for (final item in state.items) {
      if (item.materialId == favorite.materialId) {
        existing = item;
        break;
      }
    }
    existing ??= _confirmedAdded[favorite.materialId];
    if (existing == null) {
      for (final fixture in FavoritesFixtures.defaultFavorites) {
        if (fixture.materialId == favorite.materialId) {
          existing = fixture;
          break;
        }
      }
    }

    final isAvailable =
        favorite.available &&
        !_unavailableMaterialIds.contains(favorite.materialId);

    final resolvedTitle = (summary != null && summary.title.trim().isNotEmpty)
        ? summary.title
        : (existing != null && !_isGenericTitle(existing.title))
        ? existing.title
        : (isAvailable ? 'Material guardado' : 'Material no disponible');

    return FavoriteItem(
      id: favorite.id,
      materialId: favorite.materialId,
      title: resolvedTitle,
      subjectName: summary?.subjectName ?? existing?.subjectName ?? 'General',
      careerName: summary?.careerName ?? existing?.careerName ?? 'UCT',
      authorName: summary?.authorName ?? existing?.authorName ?? 'Anónimo',
      academicYear: summary?.academicYear ?? existing?.academicYear,
      fileType: (summary != null && summary.fileType.isNotEmpty)
          ? summary.fileType
          : (existing?.fileType ?? 'PDF'),
      rating: summary?.rating ?? existing?.rating ?? 0.0,
      downloadCount: summary?.downloadCount ?? existing?.downloadCount ?? 0,
      createdAt: favorite.createdAt,
      available: isAvailable,
    );
  }

  List<FavoriteItem> _composeConfirmedItems() {
    final baseItems = FavoritesFixtures.defaultFavorites
        .where((item) => !_confirmedRemoved.contains(item.materialId))
        .map((item) => _confirmedAdded[item.materialId] ?? item)
        .toList();

    final baseIds = baseItems.map((item) => item.materialId).toSet();
    final newlyAdded = _confirmedAdded.values
        .where(
          (item) =>
              !baseIds.contains(item.materialId) &&
              !_confirmedRemoved.contains(item.materialId),
        )
        .toList()
        .reversed;

    return List<FavoriteItem>.unmodifiable([...newlyAdded, ...baseItems]);
  }

  List<FavoriteItem> _composeServerPageItems(
    List<Favorite> serverFavorites, {
    List<FavoriteItem> existingPrefix = const [],
  }) {
    final seenMaterialIds = <String>{};
    final result = <FavoriteItem>[];

    final mappedServerItems = <FavoriteItem>[];
    final serverMaterialIds = <String>{};
    for (final fav in serverFavorites) {
      if (_confirmedRemoved.contains(fav.materialId)) continue;
      _sessionRemovedMaterialIds.remove(fav.materialId);
      serverMaterialIds.add(fav.materialId);
      final item = _mapFavoriteToItem(fav);
      if (_confirmedAdded.containsKey(fav.materialId)) {
        _confirmedAdded[fav.materialId] = item;
      }
      mappedServerItems.add(item);
    }

    // Conserva los favoritos cuyo PUT se confirmó mientras esta consulta
    // (de cualquier página) estaba en vuelo y cuya respuesta del servidor es anterior al PUT.
    if (_confirmedAdded.isNotEmpty) {
      final inFlightAdditions = _confirmedAdded.values
          .where(
            (item) =>
                !serverMaterialIds.contains(item.materialId) &&
                !_confirmedRemoved.contains(item.materialId) &&
                seenMaterialIds.add(item.materialId),
          )
          .toList()
          .reversed;
      result.addAll(inFlightAdditions);
    }

    for (final prev in existingPrefix) {
      if (_confirmedRemoved.contains(prev.materialId)) continue;
      if (seenMaterialIds.add(prev.materialId)) {
        result.add(prev);
      }
    }

    for (final item in mappedServerItems) {
      if (seenMaterialIds.add(item.materialId)) {
        result.add(item);
      }
    }

    return List<FavoriteItem>.unmodifiable(result);
  }

  /// Consulta la primera página del listado personal de favoritos del usuario autenticado (`GET /quality/favorites/me`).
  Future<void> loadFavorites({int page = 1, int? pageSize}) async {
    final effectivePageSize = pageSize ?? state.pageSize;
    final session = ref.read(sessionControllerProvider).current;
    final userId = readActiveQualityUserId(ref);

    if (userId == null) {
      state = const FavoritesState(
        status: FavoritesStatus.empty,
        items: [],
        activeUserId: null,
        isPreparationMode: false,
      );
      return;
    }

    // Modo de preparación legacy (S3-M09) cuando sólo existe authStateProvider mock sin SessionController
    if (session == null) {
      await _applyScenario(state.currentScenario, userId: userId);
      return;
    }

    _hasRequestedRepositoryLoad = true;
    final operationId = ++_activeOperationId;
    final revision = ref.read(sessionRevisionProvider);
    final submittingToken = session.accessToken;
    _inFlightOperationId = operationId;
    _submittingRevision = revision;
    _submittingUserId = userId;
    _submittingAccessToken = submittingToken;

    _cancelToken?.cancel();
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    // Al iniciar cualquier consulta de página, el servidor es la fuente de verdad
    // respecto de operaciones previas; sólo se registrarán en _confirmedAdded / _confirmedRemoved
    // las mutaciones que se confirmen mientras este GET esté en vuelo.
    _confirmedAdded.clear();
    _confirmedRemoved.clear();
    // Al recargar o refrescar el listado, limpiar 404 previos para reconsultar detalles si Quality indica available: true.
    _detailCancelToken?.cancel();
    _detailCancelToken = null;
    _detailRequestsInFlight.clear();
    _unavailableMaterialIds.clear();
    _detailEnrichment = Future<void>.value();

    state = state.copyWith(
      status: FavoritesStatus.loading,
      activeUserId: userId,
      isPreparationMode: false,
      clearError: true,
      isLoadingMore: false,
    );

    try {
      final repository = ref.read(qualityRepositoryProvider);
      final pageResult = await repository.getFavorites(
        page: page,
        pageSize: effectivePageSize,
        cancelToken: cancelToken,
      );

      if (!ref.mounted ||
          _activeOperationId != operationId ||
          ref.read(sessionRevisionProvider) != revision ||
          readActiveQualityUserId(ref) != userId) {
        return;
      }

      final items = _composeServerPageItems(pageResult.items);
      final effectiveTotal = pageResult.total < items.length
          ? items.length
          : pageResult.total;

      state = FavoritesState(
        status: items.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
        items: items,
        activeUserId: userId,
        isPreparationMode: false,
        page: pageResult.page,
        pageSize: pageResult.pageSize,
        total: effectiveTotal,
        isLoadingMore: false,
      );
      _startDetailEnrichment(pageResult.items, userId: userId);
    } catch (error) {
      if (!ref.mounted || _activeOperationId != operationId) {
        return;
      }

      QualityApiException? qualityErr;
      ApiException? apiErr;
      if (error is QualityApiException) {
        qualityErr = error;
        apiErr = error;
      } else if (error is DioException && error.error is QualityApiException) {
        qualityErr = error.error as QualityApiException;
        apiErr = qualityErr;
      } else if (error is DioException && error.error is ApiException) {
        apiErr = error.error as ApiException;
      } else if (error is ApiException) {
        apiErr = error;
      }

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
      } else {
        if (currentRevision != revision || currentUserId != userId) {
          return;
        }
      }

      state = FavoritesState(
        status: FavoritesStatus.error,
        items: const [],
        errorMessage: favoritesListErrorMessage(error),
        statusCode: apiErr?.statusCode,
        errorCode:
            qualityErr?.errorCode ??
            (isUnauthorized ? 'UNAUTHENTICATED' : null),
        activeUserId: isUnauthorized ? null : currentUserId,
        isPreparationMode: false,
        page: page,
        pageSize: effectivePageSize,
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

  /// Carga la siguiente página del listado de favoritos respetando la paginación contractual (#419).
  Future<void> loadNextPage() async {
    if (state.isLoading || state.isLoadingMore || !state.hasNextPage) {
      return;
    }

    final session = ref.read(sessionControllerProvider).current;
    final userId = readActiveQualityUserId(ref);
    if (session == null || userId == null) {
      return;
    }

    final nextPage = state.page + 1;
    final pageSize = state.pageSize;
    final previousItems = state.items;

    final operationId = ++_activeOperationId;
    final revision = ref.read(sessionRevisionProvider);
    final submittingToken = session.accessToken;
    _inFlightOperationId = operationId;
    _submittingRevision = revision;
    _submittingUserId = userId;
    _submittingAccessToken = submittingToken;

    _cancelToken?.cancel();
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    // Al iniciar la carga de la siguiente página, sólo se registrarán en
    // _confirmedAdded / _confirmedRemoved las mutaciones que se confirmen mientras
    // esta consulta esté en vuelo, evitando que su respuesta tardía las sobrescriba.
    _confirmedAdded.clear();
    _confirmedRemoved.clear();

    state = state.copyWith(isLoadingMore: true, clearError: true);

    try {
      final repository = ref.read(qualityRepositoryProvider);
      final pageResult = await repository.getFavorites(
        page: nextPage,
        pageSize: pageSize,
        cancelToken: cancelToken,
      );

      if (!ref.mounted ||
          _activeOperationId != operationId ||
          ref.read(sessionRevisionProvider) != revision ||
          readActiveQualityUserId(ref) != userId) {
        return;
      }

      for (final fav in pageResult.items) {
        if (fav.available) {
          _unavailableMaterialIds.remove(fav.materialId);
        }
      }

      final mergedItems = _composeServerPageItems(
        pageResult.items,
        existingPrefix: previousItems,
      );
      final effectiveTotal = pageResult.total < mergedItems.length
          ? mergedItems.length
          : pageResult.total;

      state = FavoritesState(
        status: mergedItems.isEmpty
            ? FavoritesStatus.empty
            : FavoritesStatus.data,
        items: mergedItems,
        activeUserId: userId,
        isPreparationMode: false,
        page: pageResult.page,
        pageSize: pageResult.pageSize,
        total: effectiveTotal,
        isLoadingMore: false,
      );
      _startDetailEnrichment(pageResult.items, userId: userId);
    } catch (error) {
      if (!ref.mounted || _activeOperationId != operationId) {
        return;
      }

      final currentUserId = readActiveQualityUserId(ref);
      final currentRevision = ref.read(sessionRevisionProvider);
      if (currentRevision != revision || currentUserId != userId) {
        return;
      }

      state = state.copyWith(
        isLoadingMore: false,
        errorMessage: favoritesListErrorMessage(error),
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

  /// Quita un material de favoritos a través del repositorio de Quality y recarga la primera página (#418, #419).
  Future<bool> removeFavorite(String materialId) async {
    final userId = readActiveQualityUserId(ref);
    if (userId == null) {
      return false;
    }
    final revision = ref.read(sessionRevisionProvider);
    try {
      final repository = ref.read(qualityRepositoryProvider);
      await repository.removeFavorite(materialId);
      if (!ref.mounted ||
          ref.read(sessionRevisionProvider) != revision ||
          readActiveQualityUserId(ref) != userId) {
        return false;
      }
      await syncFavoriteRemoved(materialId, reloadFirstPage: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Reintenta la carga ante un error previo (Criterio 1 y 3).
  Future<void> retry() async {
    final session = ref.read(sessionControllerProvider).current;
    if (session == null &&
        state.isPreparationMode &&
        state.currentScenario == FavoritesDemoScenario.error) {
      await setScenario(FavoritesDemoScenario.withData);
    } else {
      await loadFavorites();
    }
  }

  /// Recarga los datos mediante pull-to-refresh conservando los favoritos confirmados de la sesión.
  Future<void> refresh() async {
    await loadFavorites(page: 1, pageSize: state.pageSize);
  }

  /// Cambia explícitamente el escenario visual para propósitos de prueba / QA.
  Future<void> setScenario(FavoritesDemoScenario scenario) async {
    await _applyScenario(scenario, userId: state.activeUserId);
  }

  /// Sincroniza un favorito confirmado por el servidor en el listado activo (#418, #419).
  void syncFavoriteAdded(Favorite favorite, {MaterialSummary? summary}) {
    final userId = state.activeUserId ?? readActiveQualityUserId(ref);
    if (userId == null) return;

    if (summary != null) {
      registerMaterialSummary(summary);
    }

    _confirmedRemoved.remove(favorite.materialId);
    _sessionRemovedMaterialIds.remove(favorite.materialId);
    final newItem = _mapFavoriteToItem(favorite);
    _confirmedAdded[favorite.materialId] = newItem;

    if (state.isPreparationMode &&
        ref.read(sessionControllerProvider).current == null) {
      final updated = _composeConfirmedItems();
      state = state.copyWith(
        items: updated,
        status: updated.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
        clearError: true,
      );
      return;
    }

    final existingIndex = state.items.indexWhere(
      (item) => item.materialId == favorite.materialId,
    );
    final List<FavoriteItem> updated;
    int updatedTotal = state.total;
    if (existingIndex >= 0) {
      final copy = List<FavoriteItem>.of(state.items);
      copy[existingIndex] = newItem;
      updated = List<FavoriteItem>.unmodifiable(copy);
    } else {
      updated = List<FavoriteItem>.unmodifiable([newItem, ...state.items]);
      updatedTotal = updatedTotal + 1;
    }

    state = state.copyWith(
      items: updated,
      status: updated.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
      activeUserId: userId,
      isPreparationMode: false,
      total: updatedTotal < updated.length ? updated.length : updatedTotal,
      clearError: true,
    );
  }

  /// Sincroniza la eliminación confirmada de un favorito sin duplicar ni dejar entradas obsoletas,
  /// y vuelve a cargar la primera página del servidor cuando el listado está activo para mantener
  /// accesibles los elementos de las páginas siguientes (#418, #419).
  Future<void> syncFavoriteRemoved(
    String materialId, {
    bool reloadFirstPage = false,
  }) async {
    removeLocalFavorite(materialId);
    final session = ref.read(sessionControllerProvider).current;
    if (session != null && (reloadFirstPage || _hasRequestedRepositoryLoad)) {
      await loadFavorites(page: 1, pageSize: state.pageSize);
    }
  }

  /// Elimina un favorito localmente y registra la baja confirmada en la sesión activa.
  void removeLocalFavorite(String materialId) {
    _confirmedAdded.remove(materialId);
    _confirmedRemoved.add(materialId);
    _sessionRemovedMaterialIds.add(materialId);
    final hadItem = state.items.any((item) => item.materialId == materialId);
    final updated = state.items
        .where((item) => item.materialId != materialId)
        .toList();
    final updatedTotal = hadItem && state.total > 0
        ? state.total - 1
        : state.total;
    state = state.copyWith(
      items: List<FavoriteItem>.unmodifiable(updated),
      status: updated.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
      total: updatedTotal < updated.length ? updated.length : updatedTotal,
    );
  }

  /// Limpia los favoritos cuando se cierra sesión explícitamente.
  void clearForLogout() {
    _cancelToken?.cancel();
    _cancelToken = null;
    ++_activeOperationId;
    _inFlightOperationId = null;
    _submittingRevision = null;
    _confirmedAdded.clear();
    _confirmedRemoved.clear();
    _resetDetailEnrichment();
    _sessionRemovedMaterialIds.clear();
    _trackedUserId = null;
    state = const FavoritesState(
      status: FavoritesStatus.empty,
      items: [],
      activeUserId: null,
      isPreparationMode: false,
    );
  }

  Future<void> _applyScenario(
    FavoritesDemoScenario scenario, {
    required String? userId,
  }) async {
    state = state.copyWith(
      status: FavoritesStatus.loading,
      currentScenario: scenario,
      clearError: true,
    );

    await Future<void>.microtask(() {});
    if (!ref.mounted || state.activeUserId != userId) {
      return;
    }

    switch (scenario) {
      case FavoritesDemoScenario.loading:
        state = state.copyWith(status: FavoritesStatus.loading);
        break;
      case FavoritesDemoScenario.withData:
        final items = _composeConfirmedItems();
        state = state.copyWith(
          status: items.isEmpty ? FavoritesStatus.empty : FavoritesStatus.data,
          items: items,
          clearError: true,
        );
        break;
      case FavoritesDemoScenario.empty:
        state = state.copyWith(
          status: FavoritesStatus.empty,
          items: const [],
          clearError: true,
        );
        break;
      case FavoritesDemoScenario.error:
        state = state.copyWith(
          status: FavoritesStatus.error,
          items: const [],
          errorMessage: 'No fue posible conectar con el servicio de favoritos. Verifica tu conexión e intenta nuevamente.',
        );
        break;
    }
  }
}

/// Provider global de estado para la pantalla de favoritos.
final favoritesProvider = NotifierProvider<FavoritesNotifier, FavoritesState>(
  FavoritesNotifier.new,
);
