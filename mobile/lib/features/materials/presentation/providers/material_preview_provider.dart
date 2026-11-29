import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// Representación procesada y renderizable de una página de un documento PDF (#403).
///
/// Soporta:
/// - Streams comprimidos con `/FlateDecode` (zlib).
/// - Páginas escaneadas con imágenes incrustadas (`/Subtype /Image`, JPEG/PNG/DCTDecode).
/// - Elementos vectoriales y de texto decodificados sin mostrar nunca bytes binarios crudos.
class PdfRenderedPage {
  final int pageNumber;
  final double width;
  final double height;
  final List<String> textLines;
  final List<Uint8List> embeddedImages;
  final bool hasScannedImageObject;
  final bool hasVectorContent;

  const PdfRenderedPage({
    required this.pageNumber,
    this.width = 595.0,
    this.height = 842.0,
    this.textLines = const [],
    this.embeddedImages = const [],
    this.hasScannedImageObject = false,
    this.hasVectorContent = false,
  });

  bool get isScannedPage =>
      embeddedImages.isNotEmpty ||
      (hasScannedImageObject && textLines.isEmpty);

  double get aspectRatio => (width > 0 && height > 0) ? width / height : 0.707;
}

/// Estado del visor de previsualización PDF (#403, #404).
class MaterialPreviewState {
  final bool isLoading;
  final String? materialId;
  final String? versionId;
  final bool isAdmin;
  final MaterialDownload? document;
  final List<PdfRenderedPage> renderedPages;
  final List<String> extractedPages;
  final int pageCount;
  final int currentPage;
  final double zoom;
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
    this.renderedPages = const [],
    this.extractedPages = const [],
    this.pageCount = 1,
    this.currentPage = 1,
    this.zoom = 1.0,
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
    List<PdfRenderedPage>? renderedPages,
    List<String>? extractedPages,
    int? pageCount,
    int? currentPage,
    double? zoom,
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
      renderedPages: renderedPages ?? this.renderedPages,
      extractedPages: extractedPages ?? this.extractedPages,
      pageCount: pageCount ?? this.pageCount,
      currentPage: currentPage ?? this.currentPage,
      zoom: zoom ?? this.zoom,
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

/// Parsea y prepara las páginas renderizables de un binario PDF (#403):
/// - Descomprime streams `/FlateDecode` (zlib) antes de interpretar operadores PDF (`BT..ET`, `Tj`, `TJ`).
/// - Detecta y extrae imágenes de páginas escaneadas (`/Subtype /Image`, JPEG `/DCTDecode` o PNG).
/// - Nunca expone flujos binarios comprimidos como si fueran texto.
({
  int pageCount,
  List<String> pages,
  List<PdfRenderedPage> renderedPages,
}) inspectPdfBytes(List<int> bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);

  final pageMatches = RegExp(r'/Type\s*/Page\b(?!s)').allMatches(raw).length;
  final countMatch = RegExp(r'/Count\s+(\d+)').firstMatch(raw);
  final declaredCount = countMatch != null
      ? int.tryParse(countMatch.group(1)!)
      : null;
  final resolvedPageCount = pageMatches > 0
      ? pageMatches
      : (declaredCount != null && declaredCount > 0 ? declaredCount : 1);

  double pageWidth = 595.0;
  double pageHeight = 842.0;
  final mediaBoxMatch = RegExp(
    r'/MediaBox\s*\[\s*([0-9.]+)\s+([0-9.]+)\s+([0-9.]+)\s+([0-9.]+)\s*\]',
  ).firstMatch(raw);
  if (mediaBoxMatch != null) {
    final w = double.tryParse(mediaBoxMatch.group(3)!);
    final h = double.tryParse(mediaBoxMatch.group(4)!);
    if (w != null && w > 0 && h != null && h > 0) {
      pageWidth = w;
      pageHeight = h;
    }
  }

  final hasImageSubtype = RegExp(r'/Subtype\s*/Image\b').hasMatch(raw);
  final extractedTextBlocks = <String>[];
  final embeddedImages = <Uint8List>[];
  var hasVectorOps = false;

  // Analiza cada objeto/stream del PDF de manera estructurada
  final streamRegex = RegExp(
    r'<<([\s\S]*?)>>\s*stream\r?\n([\s\S]*?)\r?\nendstream',
  );
  final streamMatches = streamRegex.allMatches(raw).toList();

  for (final match in streamMatches) {
    final dict = match.group(1) ?? '';
    final bodyLatin1 = match.group(2) ?? '';
    final rawStreamBytes = Uint8List.fromList(latin1.encode(bodyLatin1));

    final isImage = RegExp(r'/Subtype\s*/Image\b').hasMatch(dict);
    final isFlate = RegExp(r'/Filter\s*(?:\[\s*)?/FlateDecode\b').hasMatch(dict);
    final isDct = RegExp(r'/Filter\s*(?:\[\s*)?/DCTDecode\b').hasMatch(dict);

    if (isImage) {
      var candidateImage = rawStreamBytes;
      if (isFlate && !isDct) {
        final decompressed = _tryZlibDecode(rawStreamBytes);
        if (decompressed != null) {
          candidateImage = Uint8List.fromList(decompressed);
        }
      }
      if (_isValidRasterFormat(candidateImage)) {
        embeddedImages.add(candidateImage);
      }
      continue;
    }

    // Stream de contenido de página
    List<int>? contentBytes;
    if (isFlate) {
      contentBytes = _tryZlibDecode(rawStreamBytes);
      // Si un stream FlateDecode no se puede descomprimir, nunca se interpreta como texto ASCII crudo
      if (contentBytes == null) continue;
    } else {
      contentBytes = rawStreamBytes;
    }

    final contentStr = latin1.decode(contentBytes, allowInvalid: true);
    if (RegExp(r'\b(re|m|l|S|f|cm|Do)\b').hasMatch(contentStr)) {
      hasVectorOps = true;
    }
    extractedTextBlocks.addAll(_extractPdfTextOperators(contentStr));
  }

  // Si el PDF no tenía streams emparejados o tenía texto fuera de stream en fixtures simples sin compresión
  if (streamMatches.isEmpty && !raw.contains('/FlateDecode')) {
    extractedTextBlocks.addAll(_extractPdfTextOperators(raw));
  }

  final renderedPages = <PdfRenderedPage>[];
  final pageSummaries = <String>[];

  final perPageText = extractedTextBlocks.isEmpty
      ? 0
      : (extractedTextBlocks.length / resolvedPageCount).ceil();

  for (var i = 0; i < resolvedPageCount; i++) {
    final pageLines = <String>[];
    if (perPageText > 0) {
      final start = i * perPageText;
      if (start < extractedTextBlocks.length) {
        final end = (start + perPageText < extractedTextBlocks.length)
            ? start + perPageText
            : extractedTextBlocks.length;
        pageLines.addAll(extractedTextBlocks.sublist(start, end));
      }
    }

    final pageImages = <Uint8List>[];
    if (embeddedImages.isNotEmpty) {
      if (i < embeddedImages.length) {
        pageImages.add(embeddedImages[i]);
      } else if (resolvedPageCount == 1) {
        pageImages.addAll(embeddedImages);
      }
    }

    final page = PdfRenderedPage(
      pageNumber: i + 1,
      width: pageWidth,
      height: pageHeight,
      textLines: pageLines,
      embeddedImages: pageImages,
      hasScannedImageObject: hasImageSubtype || pageImages.isNotEmpty,
      hasVectorContent: hasVectorOps,
    );
    renderedPages.add(page);

    if (pageLines.isNotEmpty) {
      pageSummaries.add(pageLines.join('\n'));
    } else if (page.isScannedPage) {
      pageSummaries.add('Página ${i + 1} (documento escaneado)');
    } else {
      pageSummaries.add('Página ${i + 1}');
    }
  }

  return (
    pageCount: resolvedPageCount,
    pages: pageSummaries,
    renderedPages: renderedPages,
  );
}

List<int>? _tryZlibDecode(Uint8List compressed) {
  try {
    return zlib.decode(compressed);
  } catch (_) {
    try {
      return ZLibCodec(raw: true).decode(compressed);
    } catch (_) {
      return null;
    }
  }
}

bool _isValidRasterFormat(Uint8List bytes) {
  if (bytes.length < 4) return false;
  // JPEG: FF D8 FF
  if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
  // PNG: 89 50 4E 47
  if (bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return true;
  }
  return false;
}

/// Extrae únicamente cadenas de operadores de texto PDF (`Tj`, `TJ`, `'`, `"`) limpios y imprimibles.
List<String> _extractPdfTextOperators(String content) {
  final results = <String>[];

  // 1. Cadenas literales seguidas de Tj o ' o " o dentro de arreglos TJ
  final textBlocks = RegExp(r'BT([\s\S]*?)ET').allMatches(content).toList();
  final targetScopes = textBlocks.isNotEmpty
      ? textBlocks.map((m) => m.group(1) ?? '').toList()
      : [content];

  for (final scope in targetScopes) {
    for (final match in RegExp(r'\((?:\\.|[^()\\])*\)').allMatches(scope)) {
      final rawLiteral = match.group(0)!;
      final inner = rawLiteral.substring(1, rawLiteral.length - 1);
      final unescaped = _unescapePdfLiteral(inner).trim();
      if (_isCleanPrintableText(unescaped)) {
        results.add(unescaped);
      }
    }
  }

  return results;
}

String _unescapePdfLiteral(String input) {
  return input
      .replaceAll(r'\(', '(')
      .replaceAll(r'\)', ')')
      .replaceAll(r'\\', '\\')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\r')
      .replaceAll(r'\t', ' ');
}

/// Verifica que una cadena extraída sea texto humano legible y NO contenga bytes basura binarios.
bool _isCleanPrintableText(String value) {
  if (value.length < 2) return false;
  const pdfStructureTokens = {
    'PDF',
    'Catalog',
    'Pages',
    'Page',
    'MediaBox',
    'Resources',
    'Font',
    'Helv',
    'Type1',
    'Identity-H',
    'FlateDecode',
    'DCTDecode',
  };
  if (pdfStructureTokens.contains(value)) return false;

  // Rechazar inmediatamente si contiene caracteres de control o alta proporción de símbolos no imprimibles
  var printableChars = 0;
  var alphaNumChars = 0;
  for (final rune in value.runes) {
    final isControl = (rune < 32 && rune != 9 && rune != 10 && rune != 13) ||
        (rune >= 127 && rune < 160);
    if (isControl) return false;
    printableChars++;
    if ((rune >= 48 && rune <= 57) ||
        (rune >= 65 && rune <= 90) ||
        (rune >= 97 && rune <= 122) ||
        (rune >= 192 && rune <= 255)) {
      alphaNumChars++;
    }
  }
  if (printableChars == 0) return false;
  // Al menos la mitad de los caracteres deben ser alfanuméricos o espacios normales
  return alphaNumChars >= 2 && (alphaNumChars / printableChars) >= 0.4;
}

/// Clasifica un error en [MaterialPreviewFailureKind] y redacta su mensaje sin exponer MinIO (#403, #404).
({
  MaterialPreviewFailureKind kind,
  int? statusCode,
  String message,
}) classifyPreviewError(Object error) {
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
        message:
            'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
      );
    case 403:
      return (
        kind: MaterialPreviewFailureKind.accessDenied,
        statusCode: 403,
        message:
            'Acceso denegado. No tienes permisos suficientes para previsualizar este archivo.',
      );
    case 404:
      return (
        kind: MaterialPreviewFailureKind.notAvailable,
        statusCode: 404,
        message:
            'El archivo PDF solicitado no está disponible para previsualización.',
      );
    case 400:
      return (
        kind: MaterialPreviewFailureKind.invalidDocument,
        statusCode: 400,
        message:
            'La solicitud de previsualización es inválida (verifica el identificador del material o versión).',
      );
    case 415:
      return (
        kind: MaterialPreviewFailureKind.invalidDocument,
        statusCode: 415,
        message:
            'El formato del archivo no es compatible con el visor de PDF.',
      );
    case 502:
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: 502,
        message:
            'El servicio de materiales no está disponible a través del Gateway. Intenta nuevamente.',
      );
    case 503:
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: 503,
        message:
            'El almacenamiento de archivos no está disponible temporalmente. Intenta nuevamente.',
      );
    case 504:
      return (
        kind: MaterialPreviewFailureKind.serviceUnavailable,
        statusCode: 504,
        message:
            'El servidor tardó demasiado en responder al cargar el PDF. Intenta nuevamente.',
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
        message: safeMessage.isNotEmpty
            ? safeMessage
            : 'No se pudo cargar la previsualización del PDF. Verifica tu conexión e intenta nuevamente.',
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
          renderedPages: const [],
          extractedPages: const [],
          failureKind: MaterialPreviewFailureKind.sessionExpired,
          statusCode: 401,
          errorMessage:
              'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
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
    final nextAttempt = (state.materialId == materialId &&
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
        errorMessage:
            'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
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

      final inspected = inspectPdfBytes(previewData.bytes);
      state = MaterialPreviewState(
        isLoading: false,
        materialId: materialId,
        versionId: versionId,
        isAdmin: admin,
        document: previewData,
        renderedPages: inspected.renderedPages,
        extractedPages: inspected.pages,
        pageCount: inspected.pageCount,
        currentPage: 1,
        zoom: 1.0,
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
    return loadPreview(
      id,
      versionId: state.versionId,
      admin: state.isAdmin,
    );
  }

  void goToPage(int page) {
    if (!state.isReady) return;
    final clamped = page.clamp(1, state.pageCount);
    if (clamped == state.currentPage) return;
    state = state.copyWith(currentPage: clamped);
  }

  void nextPage() => goToPage(state.currentPage + 1);
  void previousPage() => goToPage(state.currentPage - 1);

  void zoomIn() {
    if (!state.isReady) return;
    final next = (state.zoom + 0.25).clamp(0.75, 2.5);
    state = state.copyWith(zoom: next);
  }

  void zoomOut() {
    if (!state.isReady) return;
    final next = (state.zoom - 0.25).clamp(0.75, 2.5);
    state = state.copyWith(zoom: next);
  }

  void resetZoom() {
    if (!state.isReady) return;
    state = state.copyWith(zoom: 1.0);
  }

  /// Abre opcionalmente el PDF ya cargado en el visor del sistema sin tocar `materialDownloadProvider`.
  Future<void> openInSystemViewer() async {
    final doc = state.document;
    if (doc == null || state.isOpeningNative) return;
    state = state.copyWith(
      isOpeningNative: true,
      clearNativeOpenError: true,
    );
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
      state = state.copyWith(
        isOpeningNative: false,
        nativeOpenError: message,
      );
    }
  }

  void reset() {
    _cancelToken?.cancel();
    _cancelToken = null;
    ++_activeRequestId;
    state = const MaterialPreviewState.idle();
  }
}

final materialPreviewProvider =
    NotifierProvider<MaterialPreviewNotifier, MaterialPreviewState>(
      MaterialPreviewNotifier.new,
    );
