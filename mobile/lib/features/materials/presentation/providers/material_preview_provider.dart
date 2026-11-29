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

/// Primitiva vectorial extraída del flujo de contenido de una página PDF (#403).
/// Las coordenadas `x`, `y`, `width`, `height`, `x2`, `y2` están en el sistema de usuario PDF
/// (origen en la esquina inferior izquierda del `MediaBox`).
enum PdfVectorOpKind {
  fillRect,
  strokeRect,
  fillAndStrokeRect,
  line,
}

class PdfVectorPrimitive {
  final PdfVectorOpKind kind;
  final double x;
  final double y;
  final double width;
  final double height;
  final double x2;
  final double y2;
  final int fillArgb;
  final int strokeArgb;
  final double lineWidth;

  const PdfVectorPrimitive.rect({
    required this.kind,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.fillArgb,
    required this.strokeArgb,
    this.lineWidth = 1.0,
  }) : x2 = 0,
       y2 = 0;

  const PdfVectorPrimitive.line({
    required double x1,
    required double y1,
    required this.x2,
    required this.y2,
    required this.strokeArgb,
    this.lineWidth = 1.0,
  }) : kind = PdfVectorOpKind.line,
       x = x1,
       y = y1,
       width = 0,
       height = 0,
       fillArgb = 0xFF000000;
}

/// Representación procesada y renderizable de una página de un documento PDF (#403).
///
/// Soporta:
/// - Streams comprimidos con `/FlateDecode` (zlib).
/// - Páginas escaneadas con imágenes incrustadas (`/Subtype /Image`, JPEG/PNG/DCTDecode/FlateDecode).
/// - Primitivas vectoriales PDF (`rg`, `RG`, `g`, `G`, `k`, `K`, `w`, `re`, `m`, `l`, `h`, `f`, `F`, `S`, `s`, `B`, `b`)
///   y de texto decodificados sin mostrar nunca bytes binarios crudos.
class PdfRenderedPage {
  final int pageNumber;
  final double width;
  final double height;
  final List<String> textLines;
  final List<Uint8List> embeddedImages;
  final List<PdfVectorPrimitive> vectorPrimitives;
  final bool hasScannedImageObject;
  final bool hasVectorContent;

  const PdfRenderedPage({
    required this.pageNumber,
    this.width = 595.0,
    this.height = 842.0,
    this.textLines = const [],
    this.embeddedImages = const [],
    this.vectorPrimitives = const [],
    this.hasScannedImageObject = false,
    this.hasVectorContent = false,
  });

  bool get isScannedPage =>
      embeddedImages.isNotEmpty ||
      (hasScannedImageObject && textLines.isEmpty && vectorPrimitives.isEmpty);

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

/// Objeto indirecto parseado del grafo de un archivo PDF (`N G obj ... endobj`).
class _ParsedPdfObject {
  final int id;
  final String dict;
  final Uint8List? streamBytes;
  final String rawBody;

  const _ParsedPdfObject({
    required this.id,
    required this.dict,
    this.streamBytes,
    required this.rawBody,
  });
}

/// Parsea el grafo de objetos y páginas de un binario PDF (#403):
/// - Asocia cada página (`/Type /Page`) exactamente con sus propios streams de contenido (`/Contents`)
///   y sus propios recursos de imagen (`/Resources /XObject`), sin mezclar líneas entre páginas.
/// - Descomprime streams `/FlateDecode` (zlib) tanto en flujos de texto/vectores como en
///   objetos `/Subtype /Image`.
/// - Convierte imágenes escaneadas crudas (`/DeviceRGB`, `/DeviceGray`, `/DeviceCMYK` comprimidas
///   con `/FlateDecode`) en PNG válidos en memoria para que `Image.memory` renderice la imagen real.
/// - Nunca expone flujos binarios comprimidos como si fueran texto.
({
  int pageCount,
  List<String> pages,
  List<PdfRenderedPage> renderedPages,
}) inspectPdfBytes(List<int> bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  final objects = _parsePdfObjects(raw);

  // 1. Identificar los objetos de página (/Type /Page) en el orden del árbol /Pages (/Kids) o de aparición
  final pageObjects = _resolveOrderedPageObjects(objects);

  double defaultWidth = 595.0;
  double defaultHeight = 842.0;
  final globalBox = _parseMediaBox(raw);
  if (globalBox != null) {
    defaultWidth = globalBox.$1;
    defaultHeight = globalBox.$2;
  }

  // Si el PDF tiene objetos /Type /Page estructurados, procesamos cada página con sus propios objetos
  if (pageObjects.isNotEmpty) {
    final renderedPages = <PdfRenderedPage>[];
    final pageSummaries = <String>[];

    for (var i = 0; i < pageObjects.length; i++) {
      final pageObj = pageObjects[i];
      final box = _parseMediaBox(pageObj.dict) ??
          _resolveInheritedMediaBox(pageObj.dict, objects) ??
          (defaultWidth, defaultHeight);

      final contentIds = _resolvePageContentObjectIds(pageObj, objects);
      final imageXObjectMap = _resolvePageImageXObjects(pageObj, objects);

      final pageLines = <String>[];
      final pageImages = <Uint8List>[];
      final pageVectors = <PdfVectorPrimitive>[];
      final referencedXNames = <String>{};
      var hasVectorOps = false;
      var hasScannedImageObj = false;

      // Procesar únicamente los streams /Contents que pertenecen a ESTA página
      for (final cid in contentIds) {
        final contentObj = objects[cid];
        if (contentObj == null) continue;
        final decodedStream = _decodeObjectStreamText(contentObj);
        if (decodedStream == null) continue;

        final extractedVectors = _extractPdfVectorPrimitives(decodedStream);
        if (extractedVectors.isNotEmpty ||
            RegExp(r'\b(re|m|l|S|f|cm|Do)\b').hasMatch(decodedStream)) {
          hasVectorOps = true;
          pageVectors.addAll(extractedVectors);
        }
        for (final doMatch in RegExp(r'/([A-Za-z0-9_.-]+)\s+Do\b')
            .allMatches(decodedStream)) {
          referencedXNames.add(doMatch.group(1)!);
        }
        pageLines.addAll(_extractPdfTextOperators(decodedStream));
      }

      // Si el contenido se definió inline en el propio objeto de página
      if (contentIds.isEmpty && pageObj.streamBytes != null) {
        final decodedInline = _decodeObjectStreamText(pageObj);
        if (decodedInline != null) {
          pageVectors.addAll(_extractPdfVectorPrimitives(decodedInline));
          pageLines.addAll(_extractPdfTextOperators(decodedInline));
        }
      }

      // Resolver las imágenes (/Subtype /Image) asociadas a ESTA página
      final candidateImageIds = <int>[];
      if (referencedXNames.isNotEmpty) {
        for (final name in referencedXNames) {
          final targetId = imageXObjectMap[name];
          if (targetId != null && !candidateImageIds.contains(targetId)) {
            candidateImageIds.add(targetId);
          }
        }
      }
      for (final targetId in imageXObjectMap.values) {
        if (!candidateImageIds.contains(targetId)) {
          candidateImageIds.add(targetId);
        }
      }

      // Si el PDF solo tiene 1 página y hay un objeto /Subtype /Image global no listado en XObject
      if (candidateImageIds.isEmpty && pageObjects.length == 1) {
        for (final obj in objects.values) {
          if (RegExp(r'/Subtype\s*/Image\b').hasMatch(obj.dict)) {
            candidateImageIds.add(obj.id);
          }
        }
      }

      for (final imgId in candidateImageIds) {
        final imgObj = objects[imgId];
        if (imgObj == null) continue;
        if (!RegExp(r'/Subtype\s*/Image\b').hasMatch(imgObj.dict)) continue;
        hasScannedImageObj = true;
        final rasterBytes = _decodePdfImageObjectToDisplayableBytes(imgObj);
        if (rasterBytes != null) {
          pageImages.add(rasterBytes);
        }
      }

      final page = PdfRenderedPage(
        pageNumber: i + 1,
        width: box.$1,
        height: box.$2,
        textLines: pageLines,
        embeddedImages: pageImages,
        vectorPrimitives: pageVectors,
        hasScannedImageObject: hasScannedImageObj || pageImages.isNotEmpty,
        hasVectorContent: hasVectorOps || pageVectors.isNotEmpty,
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
      pageCount: renderedPages.length,
      pages: pageSummaries,
      renderedPages: renderedPages,
    );
  }

  // Fallback para fixtures mínimos sin árbol /Type /Page explícito
  final fallbackText = <String>[];
  final fallbackImages = <Uint8List>[];
  for (final obj in objects.values) {
    if (RegExp(r'/Subtype\s*/Image\b').hasMatch(obj.dict)) {
      final img = _decodePdfImageObjectToDisplayableBytes(obj);
      if (img != null) fallbackImages.add(img);
    } else if (obj.streamBytes != null) {
      final txt = _decodeObjectStreamText(obj);
      if (txt != null) fallbackText.addAll(_extractPdfTextOperators(txt));
    }
  }
  if (fallbackText.isEmpty && !raw.contains('/FlateDecode')) {
    fallbackText.addAll(_extractPdfTextOperators(raw));
  }

  final page = PdfRenderedPage(
    pageNumber: 1,
    width: defaultWidth,
    height: defaultHeight,
    textLines: fallbackText,
    embeddedImages: fallbackImages,
    hasScannedImageObject: fallbackImages.isNotEmpty,
  );
  return (
    pageCount: 1,
    pages: [
      fallbackText.isNotEmpty ? fallbackText.join('\n') : 'Página 1',
    ],
    renderedPages: [page],
  );
}

Map<int, _ParsedPdfObject> _parsePdfObjects(String raw) {
  final map = <int, _ParsedPdfObject>{};
  final objRegex = RegExp(r'(\d+)\s+\d+\s+obj\b([\s\S]*?)endobj');

  for (final match in objRegex.allMatches(raw)) {
    final id = int.tryParse(match.group(1)!);
    if (id == null) continue;
    final body = match.group(2) ?? '';

    final streamStart = RegExp(r'stream\r?\n').firstMatch(body);
    final streamEnd = body.lastIndexOf('endstream');
    if (streamStart != null &&
        streamEnd != -1 &&
        streamEnd >= streamStart.end) {
      final headerPart = body.substring(0, streamStart.start);
      var streamContent = body.substring(streamStart.end, streamEnd);
      if (streamContent.endsWith('\r\n')) {
        streamContent = streamContent.substring(0, streamContent.length - 2);
      } else if (streamContent.endsWith('\n') || streamContent.endsWith('\r')) {
        streamContent = streamContent.substring(0, streamContent.length - 1);
      }
      map[id] = _ParsedPdfObject(
        id: id,
        dict: headerPart,
        streamBytes: Uint8List.fromList(latin1.encode(streamContent)),
        rawBody: body,
      );
    } else {
      map[id] = _ParsedPdfObject(
        id: id,
        dict: body,
        streamBytes: null,
        rawBody: body,
      );
    }
  }

  // Si algún objeto se comprimió dentro de un Object Stream (/Type /ObjStm), lo expandimos
  final objStms = map.values
      .where((o) => RegExp(r'/Type\s*/ObjStm\b').hasMatch(o.dict))
      .toList();
  for (final stm in objStms) {
    final expanded = _decodeObjectStreamText(stm);
    if (expanded == null) continue;
    final firstMatch = RegExp(r'/First\s+(\d+)').firstMatch(stm.dict);
    final firstOffset =
        firstMatch != null ? int.tryParse(firstMatch.group(1)!) : null;
    if (firstOffset == null ||
        firstOffset <= 0 ||
        firstOffset >= expanded.length) {
      continue;
    }
    final headerTokens = expanded
        .substring(0, firstOffset)
        .trim()
        .split(RegExp(r'\s+'))
        .map(int.tryParse)
        .whereType<int>()
        .toList();
    final contentSection = expanded.substring(firstOffset);
    for (var i = 0; i + 1 < headerTokens.length; i += 2) {
      final objId = headerTokens[i];
      final relOffset = headerTokens[i + 1];
      if (relOffset < 0 || relOffset >= contentSection.length) continue;
      final nextOffset = (i + 3 < headerTokens.length)
          ? headerTokens[i + 3].clamp(relOffset, contentSection.length)
          : contentSection.length;
      final subBody = contentSection.substring(relOffset, nextOffset);
      map.putIfAbsent(
        objId,
        () => _ParsedPdfObject(
          id: objId,
          dict: subBody,
          streamBytes: null,
          rawBody: subBody,
        ),
      );
    }
  }

  return map;
}

List<_ParsedPdfObject> _resolveOrderedPageObjects(
  Map<int, _ParsedPdfObject> objects,
) {
  bool isPageObject(_ParsedPdfObject obj) =>
      RegExp(r'/Type\s*/Page\b(?!s)').hasMatch(obj.dict);

  bool isPagesNode(_ParsedPdfObject obj) =>
      RegExp(r'/Type\s*/Pages\b').hasMatch(obj.dict);

  final ordered = <_ParsedPdfObject>[];
  final visited = <int>{};

  void traverseKids(int nodeId) {
    if (!visited.add(nodeId)) return;
    final node = objects[nodeId];
    if (node == null) return;
    if (isPageObject(node)) {
      ordered.add(node);
      return;
    }
    final kidsMatch = RegExp(r'/Kids\s*\[([\s\S]*?)\]').firstMatch(node.dict);
    if (kidsMatch == null) return;
    for (final refMatch
        in RegExp(r'(\d+)\s+\d+\s+R').allMatches(kidsMatch.group(1)!)) {
      final childId = int.tryParse(refMatch.group(1)!);
      if (childId != null) traverseKids(childId);
    }
  }

  // Buscar el nodo raíz /Pages desde /Catalog o el primer /Type /Pages
  for (final obj in objects.values) {
    if (RegExp(r'/Type\s*/Catalog\b').hasMatch(obj.dict)) {
      final pagesRef =
          RegExp(r'/Pages\s+(\d+)\s+\d+\s+R').firstMatch(obj.dict);
      if (pagesRef != null) {
        final rootPagesId = int.tryParse(pagesRef.group(1)!);
        if (rootPagesId != null) traverseKids(rootPagesId);
      }
    }
  }

  if (ordered.isEmpty) {
    for (final obj in objects.values.where(isPagesNode)) {
      traverseKids(obj.id);
    }
  }

  // Añadir cualquier objeto /Type /Page restante en orden de ID
  final remainingIds = objects.keys.toList()..sort();
  for (final id in remainingIds) {
    final obj = objects[id]!;
    if (isPageObject(obj) && !ordered.any((p) => p.id == obj.id)) {
      ordered.add(obj);
    }
  }

  return ordered;
}

(double, double)? _parseMediaBox(String dict) {
  final match = RegExp(
    r'/MediaBox\s*\[\s*([0-9.-]+)\s+([0-9.-]+)\s+([0-9.-]+)\s+([0-9.-]+)\s*\]',
  ).firstMatch(dict);
  if (match == null) return null;
  final x0 = double.tryParse(match.group(1)!) ?? 0;
  final y0 = double.tryParse(match.group(2)!) ?? 0;
  final x1 = double.tryParse(match.group(3)!);
  final y1 = double.tryParse(match.group(4)!);
  if (x1 == null || y1 == null) return null;
  final w = (x1 - x0).abs();
  final h = (y1 - y0).abs();
  return (w > 0 && h > 0) ? (w, h) : null;
}

(double, double)? _resolveInheritedMediaBox(
  String pageDict,
  Map<int, _ParsedPdfObject> objects,
) {
  final parentMatch = RegExp(r'/Parent\s+(\d+)\s+\d+\s+R').firstMatch(pageDict);
  if (parentMatch == null) return null;
  final parentId = int.tryParse(parentMatch.group(1)!);
  if (parentId == null) return null;
  final parent = objects[parentId];
  if (parent == null) return null;
  return _parseMediaBox(parent.dict);
}

List<int> _resolvePageContentObjectIds(
  _ParsedPdfObject pageObj,
  Map<int, _ParsedPdfObject> objects,
) {
  final result = <int>[];

  // 1. /Contents [ 4 0 R 5 0 R ]
  final arrayMatch =
      RegExp(r'/Contents\s*\[([\s\S]*?)\]').firstMatch(pageObj.dict);
  if (arrayMatch != null) {
    for (final ref
        in RegExp(r'(\d+)\s+\d+\s+R').allMatches(arrayMatch.group(1)!)) {
      final id = int.tryParse(ref.group(1)!);
      if (id != null) result.add(id);
    }
    return result;
  }

  // 2. /Contents 4 0 R (que a su vez puede ser un stream o un array indirecto de referencias)
  final singleMatch =
      RegExp(r'/Contents\s+(\d+)\s+\d+\s+R').firstMatch(pageObj.dict);
  if (singleMatch != null) {
    final targetId = int.tryParse(singleMatch.group(1)!);
    if (targetId != null) {
      final targetObj = objects[targetId];
      if (targetObj != null &&
          targetObj.streamBytes == null &&
          targetObj.dict.trim().startsWith('[')) {
        for (final ref in RegExp(r'(\d+)\s+\d+\s+R').allMatches(targetObj.dict)) {
          final subId = int.tryParse(ref.group(1)!);
          if (subId != null) result.add(subId);
        }
      } else {
        result.add(targetId);
      }
    }
  }

  return result;
}

Map<String, int> _resolvePageImageXObjects(
  _ParsedPdfObject pageObj,
  Map<int, _ParsedPdfObject> objects,
) {
  final xObjects = <String, int>{};

  void extractFromText(String text) {
    // Pares /ImName 5 0 R
    for (final m
        in RegExp(r'/([A-Za-z0-9_.-]+)\s+(\d+)\s+\d+\s+R').allMatches(text)) {
      final name = m.group(1)!;
      final id = int.tryParse(m.group(2)!);
      if (id == null) continue;
      final target = objects[id];
      if (target != null &&
          RegExp(r'/Subtype\s*/Image\b').hasMatch(target.dict)) {
        xObjects[name] = id;
      }
    }
  }

  extractFromText(pageObj.dict);

  // Si /Resources o /XObject son referencias indirectas
  for (final resMatch in RegExp(r'/(?:Resources|XObject)\s+(\d+)\s+\d+\s+R')
      .allMatches(pageObj.dict)) {
    final resId = int.tryParse(resMatch.group(1)!);
    final resObj = resId != null ? objects[resId] : null;
    if (resObj != null) {
      extractFromText(resObj.dict);
      for (final subMatch
          in RegExp(r'/XObject\s+(\d+)\s+\d+\s+R').allMatches(resObj.dict)) {
        final subId = int.tryParse(subMatch.group(1)!);
        final subObj = subId != null ? objects[subId] : null;
        if (subObj != null) extractFromText(subObj.dict);
      }
    }
  }

  return xObjects;
}

String? _decodeObjectStreamText(_ParsedPdfObject obj) {
  final rawBytes = obj.streamBytes;
  if (rawBytes == null) return null;
  final isFlate = RegExp(r'/Filter\s*(?:\[\s*)?/FlateDecode\b').hasMatch(
    obj.dict,
  );
  if (isFlate) {
    final decompressed = _tryZlibDecode(rawBytes);
    if (decompressed == null) return null;
    return latin1.decode(decompressed, allowInvalid: true);
  }
  return latin1.decode(rawBytes, allowInvalid: true);
}

/// Convierte un objeto `/Subtype /Image` de PDF en un binario de imagen renderizable (`PNG` o `JPEG`):
/// - Si ya es un JPEG (`/DCTDecode`) o PNG directo, lo devuelve tal cual.
/// - Si es un mapa de píxeles crudos comprimido con `/FlateDecode` (o sin comprimir) en
///   `/DeviceRGB`, `/DeviceGray` o `/DeviceCMYK`, deshace predictores PNG si existen y
///   codifica un archivo PNG válido en memoria para que Flutter lo renderice como imagen real.
Uint8List? _decodePdfImageObjectToDisplayableBytes(_ParsedPdfObject imgObj) {
  final streamBytes = imgObj.streamBytes;
  if (streamBytes == null || streamBytes.isEmpty) return null;

  if (_isValidRasterFormat(streamBytes)) {
    return streamBytes;
  }

  final isFlate = RegExp(r'/Filter\s*(?:\[\s*)?/FlateDecode\b').hasMatch(
    imgObj.dict,
  );
  final isDct = RegExp(r'/Filter\s*(?:\[\s*)?/DCTDecode\b').hasMatch(
    imgObj.dict,
  );

  Uint8List decodedBytes = streamBytes;
  if (isFlate && !isDct) {
    final decompressed = _tryZlibDecode(streamBytes);
    if (decompressed == null) return null;
    decodedBytes = Uint8List.fromList(decompressed);
    if (_isValidRasterFormat(decodedBytes)) {
      return decodedBytes;
    }
  }

  // Extraer metadatos del diccionario de la imagen (/Width, /Height, /ColorSpace, /BitsPerComponent)
  final widthMatch =
      RegExp(r'(?:/Width|/W)\s+(\d+)').firstMatch(imgObj.dict);
  final heightMatch =
      RegExp(r'(?:/Height|/H)\s+(\d+)').firstMatch(imgObj.dict);
  final width =
      widthMatch != null ? int.tryParse(widthMatch.group(1)!) : null;
  final height =
      heightMatch != null ? int.tryParse(heightMatch.group(1)!) : null;
  if (width == null ||
      height == null ||
      width <= 0 ||
      height <= 0 ||
      width > 4096 ||
      height > 4096) {
    return null;
  }

  final bpcMatch =
      RegExp(r'(?:/BitsPerComponent|/BPC)\s+(\d+)').firstMatch(imgObj.dict);
  final bitsPerComponent =
      bpcMatch != null ? (int.tryParse(bpcMatch.group(1)!) ?? 8) : 8;

  final isGray =
      RegExp(r'(?:/ColorSpace|/CS)\s*(?:\[\s*)?(?:/DeviceGray|/G|/CalGray)\b')
          .hasMatch(imgObj.dict);
  final isCmyk =
      RegExp(r'(?:/ColorSpace|/CS)\s*(?:\[\s*)?(?:/DeviceCMYK|/CMYK)\b')
          .hasMatch(imgObj.dict);
  final channels = isCmyk ? 4 : (isGray ? 1 : 3);

  return _encodeRawPixelsToPng(
    rawPixels: decodedBytes,
    width: width,
    height: height,
    channels: channels,
    bitsPerComponent: bitsPerComponent,
  );
}

/// Codifica un buffer de píxeles crudos PDF (RGB, Grayscale o CMYK) en un PNG estándar (RGBA de 8 bits).
Uint8List? _encodeRawPixelsToPng({
  required Uint8List rawPixels,
  required int width,
  required int height,
  required int channels,
  required int bitsPerComponent,
}) {
  if (bitsPerComponent != 8 && bitsPerComponent != 1) return null;

  final rowBytes = bitsPerComponent == 1
      ? ((width * channels + 7) >> 3)
      : width * channels;

  // Soporte tanto para filas crudas (height * rowBytes) como para filas con byte de filtro PNG Predictor (height * (rowBytes + 1))
  Uint8List unpackedRows;
  if (rawPixels.length == height * (rowBytes + 1)) {
    unpackedRows = _unfilterPngPredictorRows(rawPixels, rowBytes, height, channels);
  } else if (rawPixels.length >= height * rowBytes) {
    unpackedRows = rawPixels;
  } else {
    return null;
  }

  // Construir scanlines PNG en formato ColorType 6 (RGBA, 8 bits por canal):
  // Cada fila lleva 1 byte de filtro (0 = None) seguido de width * 4 bytes (R, G, B, A).
  final scanlines = BytesBuilder(copy: false);
  for (var y = 0; y < height; y++) {
    scanlines.addByte(0); // Filtro PNG: None
    final rowStart = y * rowBytes;
    for (var x = 0; x < width; x++) {
      if (bitsPerComponent == 1) {
        final byteIndex = rowStart + (x >> 3);
        final bitOffset = 7 - (x & 7);
        final bit = (unpackedRows[byteIndex] >> bitOffset) & 1;
        final v = bit == 1 ? 255 : 0;
        scanlines
          ..addByte(v)
          ..addByte(v)
          ..addByte(v)
          ..addByte(255);
      } else if (channels == 1) {
        final g = unpackedRows[rowStart + x];
        scanlines
          ..addByte(g)
          ..addByte(g)
          ..addByte(g)
          ..addByte(255);
      } else if (channels == 3) {
        final idx = rowStart + x * 3;
        scanlines
          ..addByte(unpackedRows[idx])
          ..addByte(unpackedRows[idx + 1])
          ..addByte(unpackedRows[idx + 2])
          ..addByte(255);
      } else {
        // CMYK -> RGB
        final idx = rowStart + x * 4;
        final c = unpackedRows[idx];
        final m = unpackedRows[idx + 1];
        final yCh = unpackedRows[idx + 2];
        final k = unpackedRows[idx + 3];
        final r = ((255 - c) * (255 - k)) ~/ 255;
        final g = ((255 - m) * (255 - k)) ~/ 255;
        final b = ((255 - yCh) * (255 - k)) ~/ 255;
        scanlines
          ..addByte(r.clamp(0, 255))
          ..addByte(g.clamp(0, 255))
          ..addByte(b.clamp(0, 255))
          ..addByte(255);
      }
    }
  }

  final compressedIdat = Uint8List.fromList(zlib.encode(scanlines.toBytes()));
  final png = BytesBuilder(copy: false);

  // Firma PNG
  png.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

  // Chunk IHDR (13 bytes): width(4), height(4), bitDepth=8, colorType=6 (RGBA), compression=0, filter=0, interlace=0
  final ihdr = ByteData(13)
    ..setUint32(0, width, Endian.big)
    ..setUint32(4, height, Endian.big)
    ..setUint8(8, 8)
    ..setUint8(9, 6)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  _writePngChunk(png, 'IHDR', ihdr.buffer.asUint8List());
  _writePngChunk(png, 'IDAT', compressedIdat);
  _writePngChunk(png, 'IEND', Uint8List(0));

  return png.toBytes();
}

Uint8List _unfilterPngPredictorRows(
  Uint8List src,
  int rowBytes,
  int height,
  int bpp,
) {
  final out = Uint8List(height * rowBytes);
  final stride = rowBytes + 1;
  for (var y = 0; y < height; y++) {
    final filterType = src[y * stride];
    final srcRowOffset = y * stride + 1;
    final dstRowOffset = y * rowBytes;
    final prevRowOffset = (y - 1) * rowBytes;

    for (var i = 0; i < rowBytes; i++) {
      final rawByte = src[srcRowOffset + i];
      final left = i >= bpp ? out[dstRowOffset + i - bpp] : 0;
      final up = y > 0 ? out[prevRowOffset + i] : 0;
      final upLeft = (y > 0 && i >= bpp) ? out[prevRowOffset + i - bpp] : 0;

      final recon = switch (filterType) {
        1 => (rawByte + left) & 0xFF,
        2 => (rawByte + up) & 0xFF,
        3 => (rawByte + ((left + up) >> 1)) & 0xFF,
        4 => (rawByte + _paethPredictor(left, up, upLeft)) & 0xFF,
        _ => rawByte,
      };
      out[dstRowOffset + i] = recon;
    }
  }
  return out;
}

int _paethPredictor(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

void _writePngChunk(BytesBuilder builder, String type, Uint8List data) {
  final lenData = ByteData(4)..setUint32(0, data.length, Endian.big);
  builder.add(lenData.buffer.asUint8List());

  final typeBytes = ascii.encode(type);
  builder.add(typeBytes);
  builder.add(data);

  final crc = _crc32([...typeBytes, ...data]);
  final crcData = ByteData(4)..setUint32(0, crc, Endian.big);
  builder.add(crcData.buffer.asUint8List());
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b & 0xFF;
    for (var i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc = crc >>> 1;
      }
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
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

/// Extrae primitivas vectoriales reales (`rg`, `RG`, `g`, `G`, `k`, `K`, `w`, `re`, `m`, `l`, `h`, `f`, `F`, `S`, `s`, `B`, `b`, `n`)
/// de un flujo de contenido PDF para renderizarlas con exactitud geométrica y cromática sobre el lienzo.
List<PdfVectorPrimitive> _extractPdfVectorPrimitives(String content) {
  final primitives = <PdfVectorPrimitive>[];

  // Quitar bloques BT...ET y cadenas literales (...) para no confundir texto con operadores gráficos
  final stripped = content
      .replaceAll(RegExp(r'BT[\s\S]*?ET'), ' ')
      .replaceAll(RegExp(r'\((?:\\.|[^()\\])*\)'), ' ');

  final tokens = stripped
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);

  final numStack = <double>[];
  var fillArgb = 0xFF000000;
  var strokeArgb = 0xFF000000;
  var lineWidth = 1.0;

  final pendingRects = <(double, double, double, double)>[];
  final pendingSegments = <(double, double, double, double)>[];
  double? currentX;
  double? currentY;
  double? subpathStartX;
  double? subpathStartY;

  int rgbToArgb(double r, double g, double b) {
    final ri = (r.clamp(0.0, 1.0) * 255).round();
    final gi = (g.clamp(0.0, 1.0) * 255).round();
    final bi = (b.clamp(0.0, 1.0) * 255).round();
    return 0xFF000000 | (ri << 16) | (gi << 8) | bi;
  }

  int cmykToArgb(double c, double m, double y, double k) {
    final r = (1.0 - c.clamp(0.0, 1.0)) * (1.0 - k.clamp(0.0, 1.0));
    final g = (1.0 - m.clamp(0.0, 1.0)) * (1.0 - k.clamp(0.0, 1.0));
    final b = (1.0 - y.clamp(0.0, 1.0)) * (1.0 - k.clamp(0.0, 1.0));
    return rgbToArgb(r, g, b);
  }

  void clearPath() {
    pendingRects.clear();
    pendingSegments.clear();
    currentX = null;
    currentY = null;
    subpathStartX = null;
    subpathStartY = null;
  }

  for (final token in tokens) {
    final numeric = double.tryParse(token);
    if (numeric != null) {
      numStack.add(numeric);
      continue;
    }

    switch (token) {
      case 'rg':
        if (numStack.length >= 3) {
          final b = numStack.removeLast();
          final g = numStack.removeLast();
          final r = numStack.removeLast();
          fillArgb = rgbToArgb(r, g, b);
        }
        numStack.clear();
      case 'RG':
        if (numStack.length >= 3) {
          final b = numStack.removeLast();
          final g = numStack.removeLast();
          final r = numStack.removeLast();
          strokeArgb = rgbToArgb(r, g, b);
        }
        numStack.clear();
      case 'g':
        if (numStack.isNotEmpty) {
          final gray = numStack.removeLast();
          fillArgb = rgbToArgb(gray, gray, gray);
        }
        numStack.clear();
      case 'G':
        if (numStack.isNotEmpty) {
          final gray = numStack.removeLast();
          strokeArgb = rgbToArgb(gray, gray, gray);
        }
        numStack.clear();
      case 'k':
        if (numStack.length >= 4) {
          final k = numStack.removeLast();
          final y = numStack.removeLast();
          final m = numStack.removeLast();
          final c = numStack.removeLast();
          fillArgb = cmykToArgb(c, m, y, k);
        }
        numStack.clear();
      case 'K':
        if (numStack.length >= 4) {
          final k = numStack.removeLast();
          final y = numStack.removeLast();
          final m = numStack.removeLast();
          final c = numStack.removeLast();
          strokeArgb = cmykToArgb(c, m, y, k);
        }
        numStack.clear();
      case 'w':
        if (numStack.isNotEmpty) {
          final w = numStack.removeLast();
          lineWidth = w > 0 ? w : 1.0;
        }
        numStack.clear();
      case 're':
        if (numStack.length >= 4) {
          final h = numStack.removeLast();
          final w = numStack.removeLast();
          final y = numStack.removeLast();
          final x = numStack.removeLast();
          pendingRects.add((x, y, w, h));
        }
        numStack.clear();
      case 'm':
        if (numStack.length >= 2) {
          final y = numStack.removeLast();
          final x = numStack.removeLast();
          currentX = x;
          currentY = y;
          subpathStartX = x;
          subpathStartY = y;
        }
        numStack.clear();
      case 'l':
        if (numStack.length >= 2) {
          final y = numStack.removeLast();
          final x = numStack.removeLast();
          if (currentX != null && currentY != null) {
            pendingSegments.add((currentX!, currentY!, x, y));
          }
          currentX = x;
          currentY = y;
        }
        numStack.clear();
      case 'h':
        if (currentX != null &&
            currentY != null &&
            subpathStartX != null &&
            subpathStartY != null &&
            (currentX != subpathStartX || currentY != subpathStartY)) {
          pendingSegments.add((
            currentX!,
            currentY!,
            subpathStartX!,
            subpathStartY!,
          ));
          currentX = subpathStartX;
          currentY = subpathStartY;
        }
        numStack.clear();
      case 'f':
      case 'F':
      case 'f*':
        for (final r in pendingRects) {
          primitives.add(
            PdfVectorPrimitive.rect(
              kind: PdfVectorOpKind.fillRect,
              x: r.$1,
              y: r.$2,
              width: r.$3,
              height: r.$4,
              fillArgb: fillArgb,
              strokeArgb: strokeArgb,
              lineWidth: lineWidth,
            ),
          );
        }
        clearPath();
        numStack.clear();
      case 'S':
      case 's':
        if (token == 's' &&
            currentX != null &&
            currentY != null &&
            subpathStartX != null &&
            subpathStartY != null &&
            (currentX != subpathStartX || currentY != subpathStartY)) {
          pendingSegments.add((
            currentX!,
            currentY!,
            subpathStartX!,
            subpathStartY!,
          ));
        }
        for (final r in pendingRects) {
          primitives.add(
            PdfVectorPrimitive.rect(
              kind: PdfVectorOpKind.strokeRect,
              x: r.$1,
              y: r.$2,
              width: r.$3,
              height: r.$4,
              fillArgb: fillArgb,
              strokeArgb: strokeArgb,
              lineWidth: lineWidth,
            ),
          );
        }
        for (final seg in pendingSegments) {
          primitives.add(
            PdfVectorPrimitive.line(
              x1: seg.$1,
              y1: seg.$2,
              x2: seg.$3,
              y2: seg.$4,
              strokeArgb: strokeArgb,
              lineWidth: lineWidth,
            ),
          );
        }
        clearPath();
        numStack.clear();
      case 'B':
      case 'B*':
      case 'b':
      case 'b*':
        for (final r in pendingRects) {
          primitives.add(
            PdfVectorPrimitive.rect(
              kind: PdfVectorOpKind.fillAndStrokeRect,
              x: r.$1,
              y: r.$2,
              width: r.$3,
              height: r.$4,
              fillArgb: fillArgb,
              strokeArgb: strokeArgb,
              lineWidth: lineWidth,
            ),
          );
        }
        for (final seg in pendingSegments) {
          primitives.add(
            PdfVectorPrimitive.line(
              x1: seg.$1,
              y1: seg.$2,
              x2: seg.$3,
              y2: seg.$4,
              strokeArgb: strokeArgb,
              lineWidth: lineWidth,
            ),
          );
        }
        clearPath();
        numStack.clear();
      case 'n':
        clearPath();
        numStack.clear();
      default:
        numStack.clear();
    }
  }

  return primitives;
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
