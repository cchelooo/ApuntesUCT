import 'academic_reference.dart';
export 'search_sort_option.dart';

/// Entradas del dominio, sin archivos de Flutter ni multipart de Dio.
sealed class MaterialSource {
  const MaterialSource();
}

class LocalMaterialFile extends MaterialSource {
  final String fileName;
  final String mimeType;
  final List<int> bytes;

  LocalMaterialFile({
    required this.fileName,
    required this.mimeType,
    required List<int> bytes,
  }) : bytes = List.unmodifiable(bytes);
}

class ExternalMaterialLink extends MaterialSource {
  final Uri url;
  const ExternalMaterialLink(this.url);
}

class UploadMaterialRequest {
  final String title;
  final String? description;
  final AcademicReference university;
  final AcademicReference career;
  final AcademicReference subject;
  final AcademicReference? professor;
  final int year;
  final String type;
  final MaterialSource source;

  /// Enlace de respaldo opcional cuando la fuente es un archivo local.
  /// El backend lo acepta junto al archivo (solo LINK lo exige).
  final Uri? backupLink;

  const UploadMaterialRequest({
    required this.title,
    this.description,
    required this.university,
    required this.career,
    required this.subject,
    this.professor,
    required this.year,
    required this.type,
    required this.source,
    this.backupLink,
  });
}

class MaterialDownload {
  final String fileName;
  final String mimeType;
  final List<int> bytes;

  MaterialDownload({
    required this.fileName,
    required this.mimeType,
    required List<int> bytes,
  }) : bytes = List.unmodifiable(bytes);
}

class MaterialSearchQuery {
  final String text;
  final String? universityId;
  final String? careerId;
  final String? subjectId;
  final String? professorId;
  final int? year;
  final String? type;
  final String? sortBy;
  final String? order;

  const MaterialSearchQuery({
    this.text = '',
    this.universityId,
    this.careerId,
    this.subjectId,
    this.professorId,
    this.year,
    this.type,
    this.sortBy,
    this.order,
  });

  MaterialSearchQuery copyWith({
    String? text,
    String? universityId,
    bool clearUniversityId = false,
    String? careerId,
    bool clearCareerId = false,
    String? subjectId,
    bool clearSubjectId = false,
    String? professorId,
    bool clearProfessorId = false,
    int? year,
    bool clearYear = false,
    String? type,
    bool clearType = false,
    String? sortBy,
    bool clearSortBy = false,
    String? order,
    bool clearOrder = false,
  }) {
    return MaterialSearchQuery(
      text: text ?? this.text,
      universityId: clearUniversityId
          ? null
          : (universityId ?? this.universityId),
      careerId: clearCareerId ? null : (careerId ?? this.careerId),
      subjectId: clearSubjectId ? null : (subjectId ?? this.subjectId),
      professorId: clearProfessorId ? null : (professorId ?? this.professorId),
      year: clearYear ? null : (year ?? this.year),
      type: clearType ? null : (type ?? this.type),
      sortBy: clearSortBy ? null : (sortBy ?? this.sortBy),
      order: clearOrder ? null : (order ?? this.order),
    );
  }
}
