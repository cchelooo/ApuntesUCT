import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/session/session_controller.dart';
import '../../../../core/session/session_revision.dart';
import '../../data/dio_material_repository.dart';
import '../../data/material_file_handler.dart';
import '../../domain/models/material_requests.dart';
import 'material_download_provider.dart';

/// Categorías de fallo de acceso o lectura en el visor PDF (#403, #404).
enum MaterialPreviewFailureKind {
  /// 401: Sesión o credencial vencida / no válida.
  sessionExpired,

  /// 403: Permisos insuficientes o acceso denegado.
  accessDenied,

  /// 404: Archivo, versión o PDF no disponible.
  notAvailable,

  /// 400 o respuesta no-PDF / corrupta.
  invalidDocument,

  /// 502, 503, 504 o error de red / servidor temporal.
  serviceUnavailable,
}

/// Estado del visor de previsualización PDF (#403, #404).
class MaterialPreviewState {
  final bool isLoading;
  final String? materialId;
  final String? versionId;
  final bool isAdmin;
  final MaterialDownload? document;
  final MaterialPreviewFailureKind? failureKind;
  final int? statusCode;
  final String? errorMessage;
  final String? nativeOpenError;
  final bool isOpeningNative;
  final int attemptCount;

  const MaterialPreviewState({
    this.isLoading = false,
    this.materialId,
    this.versionId,
    this.isAdmin = false,
    this.document,
    this.failureKind,
    this.statusCode,
    this.errorMessage,
    this.nativeOpenError,
    this.isOpeningNative = false,
    this.attemptCount = 0,
  });

  const MaterialPreviewState.idle() : this();

  bool get isReady => !isLoading && document != null && errorMessage == null;
  bool get hasError => !isLoading && errorMessage != null;

  bool get isSessionExpired =>
      failureKind == MaterialPreviewFailureKind.sessionExpired;
  bool get isAccessDenied =>
      failureKind == MaterialPreviewFailureKind.accessDenied;
  bool get isNotAvailable =>
      failureKind == MaterialPreviewFailureKind.notAvailable;

  /// Permite reintento manual cuando el fallo no requiere iniciar sesión de nuevo
  /// ni es un rechazo definitivo de permisos.
  bool get canRetry =>
      hasError &&
      failureKind != MaterialPreviewFailureKind.sessionExpired &&
      failureKind != MaterialPreviewFailureKind.accessDenied;

  MaterialPreviewState copyWith({
    bool? isLoading,
    String? materialId,
    String? versionId,
    bool clearVersionId = false,
    bool? isAdmin,
    MaterialDownload? document,
    bool clearDocument = false,
    MaterialPreviewFailureKind? failureKind,
    bool clearError = false,
    int? statusCode,
    String? errorMessage,
    String? nativeOpenError,
    bool clearNativeOpenError = false,
    bool? isOpeningNative,
    int? attemptCount,
  }) {
    return MaterialPreviewState(
      isLoading: isLoading ?? this.isLoading,
      materialId: materialId ?? this.materialId,
      versionId: clearVersionId ? null : (versionId ?? this.versionId),
      isAdmin: isAdmin ?? this.isAdmin,
      document: clearDocument ? null : (document ?? this.document),
      failureKind: clearError ? null : (failureKind ?? this.failureKind),
      statusCode: clearError ? null : (statusCode ?? this.statusCode),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      nativeOpenError: clearNativeOpenError
          ? null
          : (nativeOpenError ?? this.nativeOpenError),
      isOpeningNative: isOpeningNative ?? this.isOpeningNative,
      attemptCount: attemptCount ?? this.attemptCount,
    );
  }
}

/// Clasifica un error en [MaterialPreviewFailureKind] y redacta su mensaje sin exponer MinIO (#403, #404).
({MaterialPreviewFailureKind kind, int? statusCode, String message})
classifyPreviewError(Object error) {
  if (error is MaterialFileException) {
    return (
      kind: MaterialPreviewFailureKind.invalidDocument,
      statusCode: null,
      message: error.message,
    );
  }

  ApiException? api;
  if (error is ApiException) {
    api = error;
  } else if (error is DioException && error.error is ApiException) {
    api = error.error as ApiException;
  } else if (error is DioException) {
    api = ApiException.fromDioException(error);
  }

  final statusCode = api?.statusCode;
  switch (statusCode) {
    case 401:
      return (
        kind: MaterialPreviewFailureKind.sessionExpired,
        statusCode: 401,
        message: 'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
      );
    case 403:
      return (
        kind: MaterialPreviewFailureKind.accessDenied,
        statusCode: 403,
        message: 'Acceso denegado. No tienes permisos suficientes para previsualizar este archivo.',
      );
    case 404:
      return (
        kind: MaterialPreviewFailureKind.notAvailable,
        statusCode: 404,
        message: 'El archivo PDF solicitado no está disponible para previsualización.',
      );
    case 400:
      return (
        kind: MaterialPreviewFailureKind.invalidDocument,
        statusCode: 400,
        message: 'La solicitud de previsualización es inválida (verifica el identificador del material o versión).',
      );
    case 415:
      return (
        kind: MaterialPreviewFailureKind.invalidDocument,
        statusCode: 415,
        message: 'El formato del archivo no es compatible con el visor de PDF.',
      );
    case 502:
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: 502,
        message: 'El servicio de materiales no está disponible a través del Gateway. Intenta nuevamente.',
      );
    case 503:
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: 503,
        message: 'El almacenamiento de archivos no está disponible temporalmente. Intenta nuevamente.',
      );
    case 504:
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: 504,
        message: 'El servidor tardó demasiado en responder al cargar el PDF. Intenta nuevamente.',
      );
    default:
      final rawMessage = api?.message.trim() ?? '';
      if (rawMessage.contains('respuesta de previsualización inválida') ||
          rawMessage.contains('PDF válido')) {
        return (
          kind: MaterialPreviewFailureKind.invalidDocument,
          statusCode: statusCode,
          message:
              'El contenido recibido no corresponde a un documento PDF válido.',
        );
      }
      final safeMessage = _sanitizeInternalStorageTerms(rawMessage);
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: statusCode,
        message: safeMessage.isNotEmpty ? safeMessage : 'No se pudo cargar la previsualización del PDF. Verifica tu conexión e intenta nuevamente.',
      );
  }
}

String _sanitizeInternalStorageTerms(String message) {
  if (message.isEmpty) return '';
  final lower = message.toLowerCase();
  if (lower.contains('minio') ||
      lower.contains('storagekey') ||
      lower.contains('internal-key') ||
      lower.contains('9000')) {
    return 'No se pudo acceder al archivo desde el servicio de materiales.';
  }
  return message;
}

/// Controlador de estado para la previsualización de PDF (#403, #404).
///
/// - Utiliza exclusivamente el contrato público del Gateway (`GET /materials/:id/preview`
///   o `GET /materials/admin/:id/preview` en modo administrativo).
/// - Pasa `CancelToken` al repositorio e invalida inmediatamente cualquier solicitud
///   en vuelo si la sesión cambia o expira (`sessionRevisionProvider`), impidiendo que
///   un `200` tardío abra el documento o borre el aviso de sesión vencida.
/// - Es completamente independiente de `materialDownloadProvider` para no alterar
///   el flujo ni el estado de descarga existente.
class MaterialPreviewNotifier extends Notifier<MaterialPreviewState> {
  CancelToken? _cancelToken;
  int _activeRequestId = 0;

  @override
  MaterialPreviewState build() {
    ref.onDispose(() => _cancelToken?.cancel());
    ref.listen<int>(sessionRevisionProvider, (previous, next) {
      // Cualquier cambio o expiración de sesión invalida la solicitud en vuelo
      ++_activeRequestId;
      final tokenToCancel = _cancelToken;
      _cancelToken = null;
      tokenToCancel?.cancel('Sesión modificada o expirada');

      final session = ref.read(sessionControllerProvider);
      if (session.needsSignIn ||
          session.current == null ||
          state.isLoading ||
          state.isReady ||
          state.isAdmin) {
        state = state.copyWith(
          isLoading: false,
          clearDocument: true,
          failureKind: MaterialPreviewFailureKind.sessionExpired,
          statusCode: 401,
          errorMessage: 'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
        );
      }
    });
    return const MaterialPreviewState.idle();
  }

  /// Solicita el PDF autorizado al Gateway una sola vez por acción del usuario.
  Future<MaterialDownload?> loadPreview(
    String materialId, {
    String? versionId,
    bool admin = false,
  }) async {
    if (state.isLoading &&
        state.materialId == materialId &&
        state.versionId == versionId &&
        state.isAdmin == admin) {
      return null;
    }

    _cancelToken?.cancel();
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    final requestId = ++_activeRequestId;
    final revision = ref.read(sessionRevisionProvider);
    final nextAttempt =
        (state.materialId == materialId &&
            state.versionId == versionId &&
            state.isAdmin == admin)
        ? state.attemptCount + 1
        : 1;

    state = MaterialPreviewState(
      isLoading: true,
      materialId: materialId,
      versionId: versionId,
      isAdmin: admin,
      attemptCount: nextAttempt,
    );

    // Si la sesión ya estaba marcada como expirada antes de iniciar la consulta
    final session = ref.read(sessionControllerProvider);
    if (session.needsSignIn && session.current == null) {
      state = state.copyWith(
        isLoading: false,
        clearDocument: true,
        failureKind: MaterialPreviewFailureKind.sessionExpired,
        statusCode: 401,
        errorMessage: 'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
      );
      return null;
    }

    try {
      final repository = ref.read(dioMaterialRepositoryProvider);
      final previewData = await repository.preview(
        materialId,
        versionId: versionId,
        admin: admin,
        cancelToken: cancelToken,
      );

      // Si cambió o expiró la sesión mientras la petición estaba en vuelo,
      // descarta el 200 tardío y conserva el aviso de sesión vencida.
      if (!ref.mounted ||
          requestId != _activeRequestId ||
          cancelToken.isCancelled ||
          ref.read(sessionRevisionProvider) != revision) {
        return null;
      }

      state = MaterialPreviewState(
        isLoading: false,
        materialId: materialId,
        versionId: versionId,
        isAdmin: admin,
        document: previewData,
        attemptCount: nextAttempt,
      );
      return previewData;
    } catch (error) {
      if (!ref.mounted ||
          requestId != _activeRequestId ||
          cancelToken.isCancelled ||
          ref.read(sessionRevisionProvider) != revision) {
        return null;
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        return null;
      }

      final classified = classifyPreviewError(error);
      state = MaterialPreviewState(
        isLoading: false,
        materialId: materialId,
        versionId: versionId,
        isAdmin: admin,
        failureKind: classified.kind,
        statusCode: classified.statusCode,
        errorMessage: classified.message,
        attemptCount: nextAttempt,
      );
      return null;
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
      }
    }
  }

  /// Reintenta manualmente la carga del PDF actual (1 petición por toque del usuario).
  Future<MaterialDownload?> retry() {
    final id = state.materialId;
    if (id == null || id.isEmpty || state.isLoading) {
      return Future.value(null);
    }
    return loadPreview(id, versionId: state.versionId, admin: state.isAdmin);
  }

  /// Abre opcionalmente el PDF ya cargado en el visor del sistema sin tocar `materialDownloadProvider`.
  Future<void> openInSystemViewer() async {
    final doc = state.document;
    if (doc == null || state.isOpeningNative) return;
    state = state.copyWith(isOpeningNative: true, clearNativeOpenError: true);
    try {
      final handler = ref.read(materialFileHandlerProvider);
      final path = await handler.save(doc);
      await handler.open(path, doc.mimeType);
      if (ref.mounted) {
        state = state.copyWith(isOpeningNative: false);
      }
    } catch (error) {
      if (!ref.mounted) return;
      final message = error is MaterialFileException
          ? error.message
          : 'No se pudo abrir el lector externo del dispositivo.';
      state = state.copyWith(isOpeningNative: false, nativeOpenError: message);
    }
  }
}

final materialPreviewProvider =
    NotifierProvider.autoDispose<MaterialPreviewNotifier, MaterialPreviewState>(
      MaterialPreviewNotifier.new,
    );

// Each response owns its PDF reference, even when another material has the same filename.
final materialPdfDocumentRefProvider = Provider.autoDispose
    .family<PdfDocumentRef, MaterialDownload>((ref, document) {
      return PdfDocumentRefData(
        Uint8List.fromList(document.bytes),
        sourceName: document.fileName,
        key: PdfDocumentRefKey(document.fileName, [document]),
      );
    });
