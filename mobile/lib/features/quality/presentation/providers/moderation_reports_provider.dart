import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../auth/data/mock_auth_repository.dart';
import '../../domain/models/quality_error.dart';
import '../../domain/models/report_model.dart';
import 'quality_repository_provider.dart';

class ModerationReportsState {
  static const Object _undefined = Object();

  final ReportStatus? statusFilter;
  final List<Report> items;
  final bool isLoading;
  final bool isLoadingMore;
  final int currentPage;
  final int totalPages;
  final int total;
  final String? errorMessage;
  final Object? error;

  const ModerationReportsState({
    this.statusFilter = ReportStatus.open,
    this.items = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.currentPage = 1,
    this.totalPages = 1,
    this.total = 0,
    this.errorMessage,
    this.error,
  });

  bool get hasNextPage => currentPage < totalPages;

  ModerationReportsState copyWith({
    Object? statusFilter = _undefined,
    List<Report>? items,
    bool? isLoading,
    bool? isLoadingMore,
    int? currentPage,
    int? totalPages,
    int? total,
    Object? errorMessage = _undefined,
    Object? error = _undefined,
  }) {
    return ModerationReportsState(
      statusFilter: statusFilter == _undefined
          ? this.statusFilter
          : statusFilter as ReportStatus?,
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      currentPage: currentPage ?? this.currentPage,
      totalPages: totalPages ?? this.totalPages,
      total: total ?? this.total,
      errorMessage: errorMessage == _undefined
          ? this.errorMessage
          : errorMessage as String?,
      error: error == _undefined ? this.error : error,
    );
  }
}

class ModerationReportsNotifier extends Notifier<ModerationReportsState> {
  static const int _defaultPageSize = 20;
  bool _disposed = false;
  int _requestGeneration = 0;

  @override
  ModerationReportsState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.watch(authStateProvider);
    Future.microtask(() => loadInitial(status: ReportStatus.open));
    return const ModerationReportsState(
      statusFilter: ReportStatus.open,
      isLoading: true,
    );
  }

  Future<void> setStatusFilter(ReportStatus? status) async {
    if (state.statusFilter == status && !state.isLoading) return;
    await loadInitial(status: status);
  }

  Future<void> loadInitial({
    ReportStatus? status,
    bool clearStatus = false,
    int pageSize = _defaultPageSize,
  }) async {
    final targetStatus = clearStatus ? null : (status ?? state.statusFilter);
    final requestId = ++_requestGeneration;

    state = state.copyWith(
      statusFilter: targetStatus,
      isLoading: true,
      isLoadingMore: false,
      errorMessage: null,
      error: null,
    );

    try {
      final repo = ref.read(qualityRepositoryProvider);
      final page = await repo.listModerationReports(
        page: 1,
        pageSize: pageSize,
        status: targetStatus,
      );
      if (_disposed || requestId != _requestGeneration) return;

      state = state.copyWith(
        statusFilter: targetStatus,
        items: page.items,
        isLoading: false,
        currentPage: page.page,
        totalPages: page.totalPages,
        total: page.total,
        errorMessage: null,
        error: null,
      );
    } catch (error) {
      if (_disposed || requestId != _requestGeneration) return;
      state = state.copyWith(
        statusFilter: targetStatus,
        isLoading: false,
        errorMessage: _mapError(error),
        error: error,
      );
    }
  }

  Future<void> refresh() => loadInitial(
    status: state.statusFilter,
    clearStatus: state.statusFilter == null,
  );

  Future<void> loadNextPage({int pageSize = _defaultPageSize}) async {
    if (state.isLoading || state.isLoadingMore || !state.hasNextPage) return;

    final targetStatus = state.statusFilter;
    final requestId = _requestGeneration;
    state = state.copyWith(isLoadingMore: true);
    final nextPage = state.currentPage + 1;

    try {
      final repo = ref.read(qualityRepositoryProvider);
      final page = await repo.listModerationReports(
        page: nextPage,
        pageSize: pageSize,
        status: targetStatus,
      );
      if (_disposed || requestId != _requestGeneration) return;

      state = state.copyWith(
        items: [...state.items, ...page.items],
        isLoadingMore: false,
        currentPage: page.page,
        totalPages: page.totalPages,
        total: page.total,
      );
    } catch (_) {
      if (_disposed || requestId != _requestGeneration) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }

  void applyUpdatedReport(Report updated) {
    final filter = state.statusFilter;
    final nextItems = <Report>[];
    var replaced = false;

    for (final item in state.items) {
      if (item.id == updated.id) {
        replaced = true;
        if (filter == null || updated.status == filter) {
          nextItems.add(updated);
        }
      } else {
        nextItems.add(item);
      }
    }

    if (!replaced) return;
    final removedCount = state.items.length - nextItems.length;
    state = state.copyWith(
      items: nextItems,
      total: (state.total - removedCount).clamp(0, 1 << 30),
    );
  }

  String _mapError(Object error) {
    if (error is QualityApiException) {
      if (error.statusCode == 401) {
        return 'Tu sesión venció o no es válida. Vuelve a iniciar sesión.';
      }
      if (error.statusCode == 403) {
        return 'No tienes permisos para consultar los reportes de moderación.';
      }
      return error.message;
    }
    if (error is ApiException) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        return 'No tienes autorización para consultar los reportes.';
      }
      return error.message;
    }
    return 'No se pudieron cargar los reportes de moderación.';
  }
}

final moderationReportsProvider =
    NotifierProvider.autoDispose<
      ModerationReportsNotifier,
      ModerationReportsState
    >(ModerationReportsNotifier.new);

class _ReportResolutionAttempt {
  final String reportId;
  final ReportStatus targetStatus;
  final String expectedUpdatedAtIso;
  final String? normalizedNote;
  final String idempotencyKey;

  const _ReportResolutionAttempt({
    required this.reportId,
    required this.targetStatus,
    required this.expectedUpdatedAtIso,
    required this.normalizedNote,
    required this.idempotencyKey,
  });

  bool matches({
    required String reportId,
    required ReportStatus targetStatus,
    required String expectedUpdatedAtIso,
    required String? normalizedNote,
  }) {
    return this.reportId == reportId &&
        this.targetStatus == targetStatus &&
        this.expectedUpdatedAtIso == expectedUpdatedAtIso &&
        this.normalizedNote == normalizedNote;
  }
}

class ModerationReportResolutionState {
  final bool isSubmitting;
  final bool isReloading;
  final ReportStatus? activeTargetStatus;
  final Report? updatedReport;
  final String? errorMessage;
  final bool isConflict;
  final bool hasStaleState;

  const ModerationReportResolutionState({
    this.isSubmitting = false,
    this.isReloading = false,
    this.activeTargetStatus,
    this.updatedReport,
    this.errorMessage,
    this.isConflict = false,
    this.hasStaleState = false,
  });
}

class ModerationReportResolutionNotifier
    extends Notifier<ModerationReportResolutionState> {
  static final Random _random = Random.secure();
  _ReportResolutionAttempt? _lastAttempt;
  int _sessionGeneration = 0;

  @override
  ModerationReportResolutionState build() {
    ref.listen(authStateProvider, (previous, next) {
      if (previous == null || !previous.hasValue || !next.hasValue) return;
      if (previous.value?.id == next.value?.id) return;
      _sessionGeneration++;
      _lastAttempt = null;
      state = const ModerationReportResolutionState();
    });
    return const ModerationReportResolutionState();
  }

  Future<Report?> reloadReport(String reportId) async {
    if (state.isSubmitting || state.isReloading) return null;

    final requestSession = _sessionGeneration;
    state = ModerationReportResolutionState(
      isReloading: true,
      updatedReport: state.updatedReport,
      errorMessage: state.errorMessage,
      isConflict: state.isConflict,
      hasStaleState: state.hasStaleState,
    );

    try {
      final repo = ref.read(qualityRepositoryProvider);
      final latestReport = await repo.getReportById(reportId);
      if (!ref.mounted || requestSession != _sessionGeneration) return null;

      await ref.read(moderationReportsProvider.notifier).refresh();
      if (!ref.mounted || requestSession != _sessionGeneration) return null;

      _lastAttempt = null;
      state = ModerationReportResolutionState(
        updatedReport: latestReport,
        errorMessage: 'Se cargó el estado vigente del reporte. Revisa los datos antes de continuar.',
        isConflict: true,
        hasStaleState: false,
      );
      return latestReport;
    } catch (error) {
      if (!ref.mounted || requestSession != _sessionGeneration) return null;
      final detailError =
          error is QualityApiException && error.statusCode == 404
          ? 'El reporte ya no existe o no está disponible.'
          : 'No se pudo recuperar el estado vigente del reporte. Las acciones siguen bloqueadas hasta recargarlo.';
      state = ModerationReportResolutionState(
        updatedReport: state.updatedReport,
        errorMessage: detailError,
        isConflict: true,
        hasStaleState: true,
      );
      return null;
    }
  }

  Future<Report?> resolveReport({
    required Report report,
    required ReportStatus targetStatus,
    String? resolutionNote,
  }) async {
    if (state.isSubmitting || state.isReloading || state.hasStaleState) {
      return null;
    }

    if (targetStatus != ReportStatus.inReview &&
        targetStatus != ReportStatus.resolved &&
        targetStatus != ReportStatus.dismissed) {
      state = const ModerationReportResolutionState(
        errorMessage: 'Estado de resolución no permitido.',
      );
      return null;
    }

    final trimmedNote = resolutionNote?.trim();
    final normalizedNote = (trimmedNote == null || trimmedNote.isEmpty)
        ? null
        : trimmedNote;

    final requiresNote =
        targetStatus == ReportStatus.resolved ||
        targetStatus == ReportStatus.dismissed;
    if (requiresNote && normalizedNote == null) {
      state = ModerationReportResolutionState(
        updatedReport: state.updatedReport,
        errorMessage:
            'Indica una nota de resolución obligatoria para cerrar el reporte.',
      );
      return null;
    }

    final effectiveReport = state.updatedReport ?? report;
    final expectedUpdatedAtIso = effectiveReport.updatedAt
        .toUtc()
        .toIso8601String();
    final previousAttempt = _lastAttempt;
    final attempt =
        (previousAttempt != null &&
            previousAttempt.matches(
              reportId: effectiveReport.id,
              targetStatus: targetStatus,
              expectedUpdatedAtIso: expectedUpdatedAtIso,
              normalizedNote: normalizedNote,
            ))
        ? previousAttempt
        : _ReportResolutionAttempt(
            reportId: effectiveReport.id,
            targetStatus: targetStatus,
            expectedUpdatedAtIso: expectedUpdatedAtIso,
            normalizedNote: normalizedNote,
            idempotencyKey: _generateUuidV4(),
          );
    _lastAttempt = attempt;

    final requestSession = _sessionGeneration;
    state = ModerationReportResolutionState(
      isSubmitting: true,
      activeTargetStatus: targetStatus,
      updatedReport: state.updatedReport,
    );

    try {
      final repo = ref.read(qualityRepositoryProvider);
      final updated = await repo.updateReportStatus(
        effectiveReport.id,
        ReportUpdate(
          status: targetStatus,
          expectedUpdatedAt: effectiveReport.updatedAt,
          resolutionNote: normalizedNote,
        ),
        idempotencyKey: attempt.idempotencyKey,
      );

      if (!ref.mounted || requestSession != _sessionGeneration) return null;
      _lastAttempt = null;

      final reportsNotifier = ref.read(moderationReportsProvider.notifier);
      final currentFilter = ref.read(moderationReportsProvider).statusFilter;
      final removedFromFilteredList =
          currentFilter != null && updated.status != currentFilter;

      if (removedFromFilteredList) {
        await reportsNotifier.refresh();
      } else {
        reportsNotifier.applyUpdatedReport(updated);
      }

      if (!ref.mounted || requestSession != _sessionGeneration) return null;
      state = ModerationReportResolutionState(updatedReport: updated);
      return updated;
    } catch (error) {
      if (!ref.mounted || requestSession != _sessionGeneration) return null;
      return _handleError(
        error,
        report: effectiveReport,
        requestSession: requestSession,
      );
    }
  }

  Future<Report?> _handleError(
    Object error, {
    required Report report,
    required int requestSession,
  }) async {
    if (error is QualityApiException) {
      final code = error.errorCode?.trim().toUpperCase();
      final isConflict =
          error.statusCode == 409 ||
          code == 'STALE_REVISION' ||
          code == 'INVALID_TRANSITION' ||
          code == 'REPORT_ALREADY_RESOLVED' ||
          code == 'IDEMPOTENCY_CONFLICT';

      if (isConflict) {
        _lastAttempt = null;
        Report? latestReport;
        var reloadSucceeded = false;
        try {
          final repo = ref.read(qualityRepositoryProvider);
          latestReport = await repo.getReportById(report.id);
          reloadSucceeded = true;
        } catch (_) {
          reloadSucceeded = false;
        }
        if (!ref.mounted || requestSession != _sessionGeneration) return null;
        await ref.read(moderationReportsProvider.notifier).refresh();
        if (!ref.mounted || requestSession != _sessionGeneration) return null;

        if (reloadSucceeded && latestReport != null) {
          state = ModerationReportResolutionState(
            updatedReport: latestReport,
            errorMessage: 'El reporte ya fue actualizado o resuelto previamente. Se cargó su estado vigente.',
            isConflict: true,
            hasStaleState: false,
          );
        } else {
          state = ModerationReportResolutionState(
            updatedReport: state.updatedReport,
            errorMessage: 'El reporte cambió por otro moderador y no se pudo cargar su estado vigente. Las acciones están bloqueadas hasta recargarlo.',
            isConflict: true,
            hasStaleState: true,
          );
        }
        return null;
      }

      final message = switch (error.statusCode) {
        401 => 'Tu sesión venció o no es válida. Vuelve a iniciar sesión para resolver el reporte.',
        403 => 'No tienes permisos para resolver reportes de moderación.',
        404 => 'El reporte ya no existe o no está disponible.',
        _ => error.message,
      };
      state = ModerationReportResolutionState(
        updatedReport: state.updatedReport,
        errorMessage: message,
      );
      return null;
    }
    if (error is ApiException) {
      state = ModerationReportResolutionState(
        updatedReport: state.updatedReport,
        errorMessage: error.message,
      );
      return null;
    }
    state = ModerationReportResolutionState(
      updatedReport: state.updatedReport,
      errorMessage: 'No se pudo actualizar el estado del reporte.',
    );
    return null;
  }

  static String _generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
        '${hex(bytes[4])}${hex(bytes[5])}-'
        '${hex(bytes[6])}${hex(bytes[7])}-'
        '${hex(bytes[8])}${hex(bytes[9])}-'
        '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
  }
}

final moderationReportResolutionProvider = NotifierProvider.autoDispose
    .family<
      ModerationReportResolutionNotifier,
      ModerationReportResolutionState,
      String
    >((_) => ModerationReportResolutionNotifier());
