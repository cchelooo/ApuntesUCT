import 'package:dio/dio.dart';

import '../../../core/errors/api_exception.dart';
import '../data/material_file_handler.dart';
import 'models/material_detail.dart';
import 'models/material_version.dart';

/// Clasificación real del tipo de contenido de un material en el detalle (#405).
enum MaterialContentKind {
  /// Archivo descargable confirmado como PDF, elegible para previsualización en la app.
  pdfPreviewable,

  /// Recurso de tipo `LINK` que se abre mediante enlace externo.
  externalLink,

  /// Archivo descargable en un formato sin visor integrado (Word, PowerPoint u otro).
  nonPreviewableFile,

  /// Material no publicado o sin acciones públicas disponibles.
  unavailable,
}

/// Estado de validación de seguridad de un enlace externo según S3-14 / #455.
enum ExternalLinkStatus { absent, safe, unsafe }

/// Resultado de validar un enlace externo antes de permitir abrirlo (#405).
class ExternalLinkValidation {
  const ExternalLinkValidation._({
    required this.status,
    this.uri,
    this.reason,
  });

  const ExternalLinkValidation.absent()
    : this._(status: ExternalLinkStatus.absent);

  const ExternalLinkValidation.safe(Uri uri)
    : this._(status: ExternalLinkStatus.safe, uri: uri);

  const ExternalLinkValidation.unsafe(String reason)
    : this._(status: ExternalLinkStatus.unsafe, reason: reason);

  final ExternalLinkStatus status;
  final Uri? uri;
  final String? reason;

  bool get isAbsent => status == ExternalLinkStatus.absent;
  bool get isSafe => status == ExternalLinkStatus.safe;
  bool get isUnsafe => status == ExternalLinkStatus.unsafe;
}

const Set<String> _blockedPrivateHostsOrTlds = {
  'localhost',
  'local',
  'internal',
  'lan',
  'home',
  'test',
  'invalid',
  'onion',
  'home.arpa',
};

const Set<String> _blockedSignedQueryParams = {
  'awsaccesskeyid',
  'signature',
};

const Set<String> _allowedDownloadableMimeTypes = {
  'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
};

/// Normaliza un encabezado `Content-Type` eliminando parámetros (`; charset=...`).
String normalizeMaterialMimeType(
  String? rawMime, {
  String fallback = 'application/octet-stream',
}) {
  final normalized = (rawMime ?? '').split(';').first.trim().toLowerCase();
  return normalized.isEmpty ? fallback : normalized;
}

/// Indica si el material es de tipo `LINK`.
bool isExternalLinkMaterial(MaterialDetail detail) =>
    detail.summary.materialType.trim().toUpperCase() == 'LINK';

/// Indica si el MIME normalizado pertenece a los formatos de archivo permitidos por S3-14.
bool isAllowedMaterialMimeType(String? rawMime) {
  final normalized = normalizeMaterialMimeType(rawMime, fallback: '');
  return _allowedDownloadableMimeTypes.contains(normalized);
}

/// Determina la categoría real del contenido para decidir la acción principal en el detalle (#405).
MaterialContentKind classifyMaterialContent(MaterialDetail detail) {
  if (!detail.summary.isPublished) {
    return MaterialContentKind.unavailable;
  }
  if (isExternalLinkMaterial(detail)) {
    return MaterialContentKind.externalLink;
  }
  if (detail.isPdfPreviewable) {
    return MaterialContentKind.pdfPreviewable;
  }
  if (detail.summary.canDownload) {
    return MaterialContentKind.nonPreviewableFile;
  }
  return MaterialContentKind.unavailable;
}

/// Etiqueta legible del formato real de un material (PDF, Word, PowerPoint u otro).
String describeMaterialFormat({
  String? mimeType,
  String? fileName,
  String? fileType,
}) {
  final mime = normalizeMaterialMimeType(mimeType, fallback: '');
  final lowerName = (fileName ?? '').trim().toLowerCase();
  final lowerType = (fileType ?? '').trim().toLowerCase();

  if (mime == 'application/pdf' ||
      mime.endsWith('/pdf') ||
      lowerName.endsWith('.pdf') ||
      lowerType == 'pdf') {
    return 'PDF';
  }
  if (mime == 'application/msword' ||
      lowerName.endsWith('.doc') ||
      lowerType == 'doc') {
    return 'Word (.doc)';
  }
  if (mime ==
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document' ||
      lowerName.endsWith('.docx') ||
      lowerType == 'docx') {
    return 'Word (.docx)';
  }
  if (mime == 'application/vnd.ms-powerpoint' ||
      lowerName.endsWith('.ppt') ||
      lowerType == 'ppt') {
    return 'PowerPoint (.ppt)';
  }
  if (mime ==
          'application/vnd.openxmlformats-officedocument.presentationml.presentation' ||
      lowerName.endsWith('.pptx') ||
      lowerType == 'pptx') {
    return 'PowerPoint (.pptx)';
  }

  final extMatch = RegExp(r'\.([a-z0-9]{1,8})$').firstMatch(lowerName);
  if (extMatch != null) {
    return 'archivo .${extMatch.group(1)!.toUpperCase()}';
  }
  if (lowerType.isNotEmpty) {
    return 'archivo ${lowerType.toUpperCase()}';
  }
  return 'este formato de archivo';
}

/// Etiqueta corta de formato para mostrar en detalle.
String materialDetailFormatLabel(MaterialDetail detail) {
  final current = detail.currentVersion;
  return describeMaterialFormat(
    mimeType: current?.mimeType ?? detail.mimeType,
    fileName: current?.originalFileName,
    fileType: detail.summary.fileType,
  );
}

/// Etiqueta corta de formato para una versión concreta.
String materialVersionFormatLabel(MaterialVersion version) {
  return describeMaterialFormat(
    mimeType: version.mimeType,
    fileName: version.originalFileName,
  );
}

/// Valida estrictamente un enlace externo siguiendo la política de seguridad S3-14 / #455:
/// - Solo esquemas `http` y `https` (bloquea `javascript:`, `data:`, `file:`, `ftp:`, etc.).
/// - Rechaza espacios, barras invertidas y caracteres de control ASCII.
/// - Rechaza credenciales incrustadas (`user:pass@host`).
/// - Exige dominio público con punto (bloquea hosts internos, literales IP y TLDs reservados).
/// - Rechaza parámetros de URL firmada de almacenamiento (`x-amz-*`, `x-goog-*`, `signature`, etc.).
ExternalLinkValidation validateMaterialExternalLink(String? rawUrl) {
  if (rawUrl == null || rawUrl.trim().isEmpty) {
    return const ExternalLinkValidation.absent();
  }

  final value = rawUrl.trim();
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(value)) {
    return const ExternalLinkValidation.unsafe(
      'El enlace contiene caracteres no permitidos y se bloqueó por seguridad.',
    );
  }

  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
    return const ExternalLinkValidation.unsafe(
      'El enlace no tiene un formato válido y no se puede abrir.',
    );
  }

  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') {
    return const ExternalLinkValidation.unsafe(
      'Solo se permiten enlaces con esquema http:// o https://. Este enlace fue bloqueado por seguridad.',
    );
  }

  if (uri.userInfo.isNotEmpty) {
    return const ExternalLinkValidation.unsafe(
      'El enlace contiene credenciales incrustadas y se bloqueó por seguridad.',
    );
  }

  final normalizedHost = uri.host.toLowerCase().replaceAll(RegExp(r'\.+$'), '');
  if (normalizedHost.isEmpty ||
      !normalizedHost.contains('.') ||
      _isIpLiteralHost(normalizedHost) ||
      _isBlockedPrivateHost(normalizedHost)) {
    return const ExternalLinkValidation.unsafe(
      'El destino del enlace no corresponde a un dominio público permitido y se bloqueó por seguridad.',
    );
  }

  try {
    if (_hasSignedStorageParams(uri)) {
      return const ExternalLinkValidation.unsafe(
        'El enlace expone parámetros temporales de almacenamiento interno y se bloqueó por seguridad.',
      );
    }
  } on FormatException {
    return const ExternalLinkValidation.unsafe(
      'El enlace no se puede interpretar porque sus parámetros usan una codificación no compatible y no se abrirá.',
    );
  } on ArgumentError {
    return const ExternalLinkValidation.unsafe(
      'El enlace no se puede interpretar porque sus parámetros tienen un formato no válido y no se abrirá.',
    );
  }

  return ExternalLinkValidation.safe(uri);
}

bool _isBlockedPrivateHost(String host) {
  for (final blocked in _blockedPrivateHostsOrTlds) {
    if (host == blocked || host.endsWith('.$blocked')) {
      return true;
    }
  }
  return false;
}

bool _isIpLiteralHost(String host) {
  if (host.contains(':')) return true; // IPv6 literal
  final labels = host.split('.');
  if (labels.isEmpty) return false;
  // Rechaza IPv4 estándar, decimal entera, octal o hexadecimal (p. ej. 127.0.0.1, 0x7f000001, 0177.0.0.1)
  final numericPattern = RegExp(r'^(?:0x[0-9a-f]+|\d+)$', caseSensitive: false);
  return labels.every((label) => label.isNotEmpty && numericPattern.hasMatch(label));
}

bool _hasSignedStorageParams(Uri uri) {
  for (final key in uri.queryParametersAll.keys) {
    final lower = key.toLowerCase();
    if (lower.startsWith('x-amz-') ||
        lower.startsWith('x-goog-') ||
        _blockedSignedQueryParams.contains(lower)) {
      return true;
    }
  }
  return false;
}

/// Sanitiza mensajes técnicos para nunca exponer rutas internas de MinIO/storage al usuario.
String sanitizeMaterialErrorMessage(String raw, String fallback) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return fallback;
  final lower = trimmed.toLowerCase();
  if (lower.contains('minio') ||
      lower.contains('storagekey') ||
      lower.contains('internal-key') ||
      lower.contains('x-amz-') ||
      lower.contains('9000')) {
    return fallback;
  }
  return trimmed;
}

/// Traduce errores de descarga, archivo vacío/corrupto, red o apertura nativa
/// a mensajes claros y seguros para el usuario (#405).
String materialFileErrorMessage(Object error, {bool isVersion = false}) {
  if (error is MaterialFileException) {
    return sanitizeMaterialErrorMessage(
      error.message,
      'No se pudo procesar el archivo. Intenta nuevamente.',
    );
  }

  if (error is FormatException) {
    return sanitizeMaterialErrorMessage(
      error.message,
      'El archivo recibido está dañado o incompleto. Intenta descargarlo nuevamente.',
    );
  }

  ApiException? apiError;
  if (error is ApiException) {
    apiError = error;
  } else if (error is DioException) {
    if (error.error is MaterialFileException) {
      return sanitizeMaterialErrorMessage(
        (error.error as MaterialFileException).message,
        'No se pudo procesar el archivo. Intenta nuevamente.',
      );
    }
    if (error.error is ApiException) {
      apiError = error.error as ApiException;
    } else if (error.type == DioExceptionType.cancel) {
      return 'La descarga fue cancelada.';
    } else if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return 'Tiempo de espera agotado al descargar el archivo. Verifica tu conexión e intenta nuevamente.';
    } else if (error.type == DioExceptionType.connectionError) {
      return 'No se pudo conectar con el servidor. Verifica tu conexión e intenta nuevamente.';
    }
  }

  if (apiError != null) {
    final fallback = isVersion
        ? 'No se pudo descargar la versión. Intenta nuevamente.'
        : 'No se pudo descargar el material. Intenta nuevamente.';
    return switch (apiError.statusCode) {
      400 =>
        'La solicitud del archivo no es válida. Verifica el recurso e intenta nuevamente.',
      401 => 'Tu sesión no es válida. Vuelve a iniciar sesión.',
      403 => isVersion
          ? 'No tienes permisos para descargar esta versión.'
          : 'No tienes permisos para descargar este material.',
      404 => isVersion
          ? 'Esa versión ya no está disponible.'
          : 'El archivo ya no está disponible.',
      415 =>
        'Este formato de archivo no es compatible con la operación solicitada.',
      500 =>
        'Ocurrió un error en el servidor al entregar el archivo. Intenta nuevamente.',
      502 || 503 => 'El servicio no está disponible. Intenta nuevamente.',
      504 =>
        'El servidor tardó demasiado en responder al descargar el archivo. Intenta nuevamente.',
      _ => sanitizeMaterialErrorMessage(apiError.message, fallback),
    };
  }

  return isVersion
      ? 'No se pudo descargar la versión. Intenta nuevamente.'
      : 'No se pudo descargar el material. Intenta nuevamente.';
}
