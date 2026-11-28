/// Opciones de ordenamiento y capacidades de calidad de Search Service (Issue #420 — S3-M33).
///
/// Refleja estrictamente el contrato publicado en `SearchQueryDto` (`/api/v1/search`):
/// - `sortBy` publicados: `createdAt`, `title`, `year`.
/// - `order` publicados: `asc`, `desc`.
/// - Señal de calidad publicada en `SearchResultDto`: `verified` (`bool`).
///
/// Las opciones de ordenamiento o filtrado por `rating` (valoración), `verified` (filtro)
/// o `reputation` (reputación) dependen de `S3-28` (#472) en INT2 y aún no están publicadas
/// en `SearchQueryDto` ("No se admite valoración"). Por ello se marcan explícitamente como
/// `isPublished: false`, no se muestran como controles funcionales y jamás se sustituyen
/// por un ordenamiento o filtrado calculado localmente en Mobile (Criterio 4).
enum SearchSortOption {
  newest(
    sortBy: 'createdAt',
    order: 'desc',
    label: 'Más recientes',
    isPublished: true,
  ),
  oldest(
    sortBy: 'createdAt',
    order: 'asc',
    label: 'Más antiguos',
    isPublished: true,
  ),
  titleAsc(
    sortBy: 'title',
    order: 'asc',
    label: 'Título (A-Z)',
    isPublished: true,
  ),
  titleDesc(
    sortBy: 'title',
    order: 'desc',
    label: 'Título (Z-A)',
    isPublished: true,
  ),
  yearDesc(
    sortBy: 'year',
    order: 'desc',
    label: 'Año (más reciente)',
    isPublished: true,
  ),
  yearAsc(
    sortBy: 'year',
    order: 'asc',
    label: 'Año (más antiguo)',
    isPublished: true,
  ),

  // Opciones aún NO publicadas por Search Service (bloqueadas por INT2 S3-28 / #472).
  // No deben mostrarse como funcionales ni simularse en cliente.
  ratingDesc(
    sortBy: 'rating',
    order: 'desc',
    label: 'Mejor calificados',
    isPublished: false,
  ),
  verifiedFirst(
    sortBy: 'verified',
    order: 'desc',
    label: 'Verificados primero',
    isPublished: false,
  ),
  reputationDesc(
    sortBy: 'reputation',
    order: 'desc',
    label: 'Mayor reputación',
    isPublished: false,
  );

  final String sortBy;
  final String order;
  final String label;
  final bool isPublished;

  const SearchSortOption({
    required this.sortBy,
    required this.order,
    required this.label,
    required this.isPublished,
  });

  /// Campos `sortBy` publicados oficialmente por Search Service en `SearchQueryDto`.
  static const Set<String> publishedSortByValues = {
    'createdAt',
    'title',
    'year',
  };

  /// Direcciones `order` publicadas oficialmente por Search Service en `SearchQueryDto`.
  static const Set<String> publishedOrderValues = {
    'asc',
    'desc',
  };

  /// Lista exclusiva de opciones publicadas por Search Service aptas para mostrarse en la UI.
  static List<SearchSortOption> get publishedOptions =>
      values.where((option) => option.isPublished).toList(growable: false);

  /// Verifica si un valor de `sortBy` está publicado en el contrato actual de Search.
  static bool isPublishedSortBy(String? value) {
    if (value == null) return false;
    return publishedSortByValues.contains(value.trim());
  }

  /// Verifica si un valor de `order` está publicado en el contrato actual de Search.
  static bool isPublishedOrder(String? value) {
    if (value == null) return false;
    return publishedOrderValues.contains(value.trim());
  }

  /// Resuelve la opción publicada correspondiente a los parámetros `sortBy` y `order`.
  static SearchSortOption? fromQueryParameters({
    String? sortBy,
    String? order,
  }) {
    final cleanSort = sortBy?.trim();
    final cleanOrder = order?.trim();
    if ((cleanSort == null || cleanSort.isEmpty) &&
        (cleanOrder == null || cleanOrder.isEmpty)) {
      return null;
    }
    final effectiveSort = (cleanSort != null && cleanSort.isNotEmpty)
        ? cleanSort
        : 'createdAt';
    final effectiveOrder = (cleanOrder != null && cleanOrder.isNotEmpty)
        ? cleanOrder
        : 'desc';
    for (final option in publishedOptions) {
      if (option.sortBy == effectiveSort && option.order == effectiveOrder) {
        return option;
      }
    }
    return null;
  }
}
