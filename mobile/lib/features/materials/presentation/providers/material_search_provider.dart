import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../data/dio_search_repository.dart';
import '../../domain/models/material_page.dart';
import '../../domain/models/material_requests.dart';
import '../../domain/models/material_summary.dart';
import '../../domain/repositories/search_repository.dart';

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return DioSearchRepository(ref.watch(apiclientProvider));
});

class MaterialSearchState {
  final MaterialSearchQuery query;
  final AsyncValue<MaterialPage>? result;
  final bool isLoadingMore;
  final Object? pageError;
  final List<MaterialSummary> items;

  const MaterialSearchState({
    this.query = const MaterialSearchQuery(),
    this.result,
    this.isLoadingMore = false,
    this.pageError,
    this.items = const [],
  });
}

/// Búsqueda paginada mediante el contrato público de Search por Gateway.
class MaterialSearchController extends Notifier<MaterialSearchState> {
  int _generation = 0;

  @override
  MaterialSearchState build() {
    ref.onDispose(() => _generation++);
    return const MaterialSearchState();
  }

  Future<void> search(MaterialSearchQuery query) async {
    final generation = ++_generation;
    final repository = ref.read(searchRepositoryProvider);
    state = MaterialSearchState(query: query, result: const AsyncLoading());
    final result = await AsyncValue.guard(() => repository.search(query));
    if (generation != _generation) return;
    state = MaterialSearchState(
      query: query,
      result: result,
      items: result.asData?.value.items ?? const [],
    );
  }

  /// Actualiza el ordenamiento conservando texto y filtros existentes, reiniciando paginación a 1 (#420).
  Future<void> setSortOption(SearchSortOption option) async {
    if (!option.isPublished) {
      throw ArgumentError(
        'La opción "${option.label}" (${option.sortBy}) no está publicada por Search Service.',
      );
    }
    await search(
      state.query.copyWith(
        sortBy: option.sortBy,
        order: option.order,
      ),
    );
  }

  /// Actualiza `sortBy` y `order` conservando los filtros académicos, texto, año y tipo (#420).
  Future<void> setSort({String? sortBy, String? order}) async {
    final cleanSort = sortBy?.trim();
    final cleanOrder = order?.trim();
    if (cleanSort != null &&
        cleanSort.isNotEmpty &&
        !SearchSortOption.isPublishedSortBy(cleanSort)) {
      throw ArgumentError(
        'El criterio sortBy "$cleanSort" no está publicado por Search Service.',
      );
    }
    if (cleanOrder != null &&
        cleanOrder.isNotEmpty &&
        !SearchSortOption.isPublishedOrder(cleanOrder)) {
      throw ArgumentError(
        'La dirección order "$cleanOrder" no está publicada por Search Service.',
      );
    }
    await search(
      state.query.copyWith(
        sortBy: cleanSort,
        clearSortBy: cleanSort == null || cleanSort.isEmpty,
        order: cleanOrder,
        clearOrder: cleanOrder == null || cleanOrder.isEmpty,
      ),
    );
  }

  Future<void> loadMore() async {
    final current = state.result?.asData?.value;
    if (current == null || !current.hasNextPage || state.isLoadingMore) return;
    final generation = _generation;
    final previousItems = state.items;
    final query = state.query;
    final repository = ref.read(searchRepositoryProvider);
    state = MaterialSearchState(
      query: query,
      result: state.result,
      isLoadingMore: true,
      items: previousItems,
    );
    try {
      final next = await repository.search(
        query,
        page: current.page + 1,
        pageSize: current.pageSize,
      );
      if (generation != _generation) return;
      if (next.page != current.page + 1 || next.pageSize != current.pageSize) {
        throw const FormatException(
          'La página recibida no corresponde a la solicitud.',
        );
      }
      final seen = previousItems.map((item) => item.id).toSet();
      final items = List<MaterialSummary>.unmodifiable([
        ...previousItems,
        ...next.items.where((item) => seen.add(item.id)),
      ]);
      state = MaterialSearchState(
        query: query,
        result: AsyncData(next),
        items: items,
      );
    } catch (error) {
      if (generation != _generation) return;
      state = MaterialSearchState(
        query: query,
        result: AsyncData(current),
        pageError: error,
        items: previousItems,
      );
    }
  }
}

final materialSearchControllerProvider =
    NotifierProvider<MaterialSearchController, MaterialSearchState>(
      MaterialSearchController.new,
    );
