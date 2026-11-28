import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/materials/data/dio_catalog_selector_repository.dart';
import 'package:apuntesuct_mobile/features/materials/data/dio_material_repository.dart';
import 'package:apuntesuct_mobile/features/materials/data/dio_search_repository.dart'
    show DioSearchRepository;
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_search_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/materials_discovery_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_discovery_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide MaterialPage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingSortableDiscoveryRepository
    implements SortableMaterialsRepository {
  final List<Map<String, dynamic>> calls = [];
  Future<List<MaterialSummary>> Function(Map<String, dynamic> params)? handler;

  _CapturingSortableDiscoveryRepository({this.handler});

  @override
  Future<List<MaterialSummary>> getMaterials({
    String? query,
    String? subject,
    String? universityId,
    String? careerId,
    String? subjectId,
    String? professorId,
    int? year,
    String? type,
    String? sortBy,
    String? order,
    int page = 1,
    int pageSize = 10,
  }) async {
    final params = <String, dynamic>{
      'query': query,
      'subject': subject,
      'universityId': universityId,
      'careerId': careerId,
      'subjectId': subjectId,
      'professorId': professorId,
      'year': year,
      'type': type,
      'sortBy': sortBy,
      'order': order,
      'page': page,
      'pageSize': pageSize,
    };
    calls.add(params);
    if (handler != null) {
      return handler!(params);
    }
    return const [
      MaterialSummary(
        id: '11111111-1111-4111-8111-111111111111',
        title: 'Resultado Ordenado 1',
        verified: true,
        status: 'PUBLISHED',
      ),
    ];
  }

  @override
  Future<List<String>> getAvailableSubjects() async => const ['Cálculo I'];

  @override
  Future<MaterialDetail> getMaterialDetail(String id) =>
      throw UnimplementedError();
}

class _CapturingSearchAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final page = options.queryParameters['page'] as int? ?? 1;
    final pageSize = options.queryParameters['pageSize'] as int? ?? 10;
    final fixture = jsonDecode(
      File('test/fixtures/materials/gateway_search_page.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final response = <String, dynamic>{
      ...fixture,
      'query': options.queryParameters['q'],
      'page': page,
      'pageSize': pageSize,
      'total': 1,
    };
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const universityUuid = '11111111-1111-4111-8111-111111111111';
  const careerUuid = '22222222-2222-4222-8222-222222222222';
  const subjectUuid = '33333333-3333-4333-8333-333333333333';
  const professorUuid = '44444444-4444-4444-8444-444444444444';

  group(
    'Issue #420: Adaptar la búsqueda a los filtros y órdenes de calidad disponibles (S3-M33)',
    () {
      test(
        'Criterio 1 y 3: Las opciones publicadas envían nombres y valores de Search conservando texto, jerarquía académica, año y tipo',
        () async {
          final adapter = _CapturingSearchAdapter();
          final dio = Dio(
            BaseOptions(baseUrl: 'https://gateway.example.test/api/v1'),
          )..httpClientAdapter = adapter;
          addTearDown(() => dio.close(force: true));

          final apiClient = ApiClient(customDio: dio);
          final discoveryRepo = DioMaterialsDiscoveryRepository(
            searchRepo: DioSearchRepository(apiClient),
            materialRepo: DioMaterialRepository(apiClient),
            catalogRepo: CatalogSelectorRepository(apiClient),
          );

          for (final option in SearchSortOption.publishedOptions) {
            await discoveryRepo.getMaterials(
              query: 'estructuras',
              universityId: universityUuid,
              careerId: careerUuid,
              subjectId: subjectUuid,
              professorId: professorUuid,
              year: 2025,
              type: 'DOCUMENT',
              sortBy: option.sortBy,
              order: option.order,
              page: 1,
              pageSize: 10,
            );

            final lastReq = adapter.requests.last;
            expect(lastReq.method, 'GET');
            expect(lastReq.uri.path, '/api/v1/search');
            expect(lastReq.queryParameters, {
              'q': 'estructuras',
              'universityId': universityUuid,
              'careerId': careerUuid,
              'subjectId': subjectUuid,
              'professorId': professorUuid,
              'year': 2025,
              'type': 'DOCUMENT',
              'sortBy': option.sortBy,
              'order': option.order,
              'page': 1,
              'pageSize': 10,
            });
          }
        },
      );

      test(
        'Criterio 2 y 3: Cambiar el orden reinicia la paginación a 1, conserva filtros previos e ignora respuestas anteriores en vuelo',
        () async {
          final completers = <Completer<List<MaterialSummary>>>[];
          final repo = _CapturingSortableDiscoveryRepository(
            handler: (_) {
              final c = Completer<List<MaterialSummary>>();
              completers.add(c);
              return c.future;
            },
          );

          final container = ProviderContainer(
            overrides: [
              materialsRepositoryProvider.overrideWithValue(repo),
            ],
          );
          addTearDown(container.dispose);

          final notifier = container.read(discoveryMaterialsProvider.notifier);

          // 1. Completar carga inicial (5 elementos para habilitar hasMore)
          completers[0].complete(
            List.generate(
              5,
              (i) => MaterialSummary(id: 'init-$i', title: 'Inicial $i'),
            ),
          );
          await Future<void>.delayed(Duration.zero);

          // 2. Aplicar filtros académicos, año, tipo y texto
          final applyFuture = notifier.applyHierarchyFilters(
            universityId: universityUuid,
            careerId: careerUuid,
            subjectId: subjectUuid,
            professorId: professorUuid,
            year: 2025,
            type: 'EXAM',
            universityName: 'UCT',
            careerName: 'Informática',
            subjectName: 'Estructuras',
            professorName: 'Prof. Demo',
          );
          completers[1].complete(
            List.generate(
              5,
              (i) => MaterialSummary(id: 'p1-$i', title: 'Página 1 - $i'),
            ),
          );
          await applyFuture;

          // 3. Iniciar carga de página 2 (queda pendiente en vuelo)
          final page2Future = notifier.loadNextPage();
          expect(
            container.read(discoveryMaterialsProvider).isLoadingMore,
            isTrue,
          );

          // 4. Cambiar el orden mientras la página 2 anterior sigue pendiente
          final sortFuture = notifier.setSortOption(SearchSortOption.titleAsc);

          // Inmediatamente reinicia paginación y desactiva isLoadingMore
          final midState = container.read(discoveryMaterialsProvider);
          expect(midState.page, 1);
          expect(midState.isLoadingMore, isFalse);
          expect(midState.selectedSortBy, 'title');
          expect(midState.selectedOrder, 'asc');
          // Conserva los 6 filtros académicos previamente seleccionados
          expect(midState.selectedUniversityId, universityUuid);
          expect(midState.selectedCareerId, careerUuid);
          expect(midState.selectedSubjectId, subjectUuid);
          expect(midState.selectedProfessorId, professorUuid);
          expect(midState.selectedYear, 2025);
          expect(midState.selectedType, 'EXAM');

          // 5. Responde tarde la página 2 del orden anterior -> debe ser ignorada
          completers[2].complete([
            const MaterialSummary(id: 'stale-p2', title: 'Página 2 Obsoleta'),
          ]);
          await page2Future;

          // 6. Responde la página 1 del nuevo orden (title asc)
          completers[3].complete([
            const MaterialSummary(id: 'sorted-z', title: 'Zeta'),
            const MaterialSummary(id: 'sorted-a', title: 'Alfa'),
          ]);
          await sortFuture;

          final finalState = container.read(discoveryMaterialsProvider);
          expect(finalState.page, 1);
          // Respeta exactamente el orden entregado por el servidor sin reordenar localmente ni mezclar la página obsoleta
          expect(
            finalState.items.map((item) => item.id).toList(),
            ['sorted-z', 'sorted-a'],
          );
          expect(repo.calls.last['sortBy'], 'title');
          expect(repo.calls.last['order'], 'asc');
          expect(repo.calls.last['page'], 1);
          expect(repo.calls.last['universityId'], universityUuid);
          expect(repo.calls.last['year'], 2025);
          expect(repo.calls.last['type'], 'EXAM');
        },
      );

      test(
        'Criterio 4: Opciones no publicadas por Search (rating, verified, reputation) son rechazadas sin emitir HTTP ni simular ranking local',
        () async {
          final adapter = _CapturingSearchAdapter();
          final dio = Dio(
            BaseOptions(baseUrl: 'https://gateway.example.test/api/v1'),
          )..httpClientAdapter = adapter;
          addTearDown(() => dio.close(force: true));

          final searchRepo = DioSearchRepository(ApiClient(customDio: dio));

          // 1. SearchSortOption.publishedOptions solo expone opciones publicadas
          expect(
            SearchSortOption.publishedOptions.every((o) => o.isPublished),
            isTrue,
          );
          expect(
            SearchSortOption.publishedOptions.map((o) => o.sortBy).toSet(),
            equals({'createdAt', 'title', 'year'}),
          );
          expect(
            SearchSortOption.publishedOptions.contains(
              SearchSortOption.ratingDesc,
            ),
            isFalse,
          );
          expect(
            SearchSortOption.publishedOptions.contains(
              SearchSortOption.verifiedFirst,
            ),
            isFalse,
          );
          expect(
            SearchSortOption.publishedOptions.contains(
              SearchSortOption.reputationDesc,
            ),
            isFalse,
          );

          // 2. DioSearchRepository rechaza sortBy u order no publicados sin emitir petición HTTP
          for (final unpublishedSort in [
            'rating',
            'verified',
            'reputation',
            'downloads',
          ]) {
            await expectLater(
              searchRepo.search(MaterialSearchQuery(sortBy: unpublishedSort)),
              throwsArgumentError,
            );
          }
          await expectLater(
            searchRepo.search(
              const MaterialSearchQuery(sortBy: 'title', order: 'random'),
            ),
            throwsArgumentError,
          );
          expect(adapter.requests, isEmpty);

          // 3. DiscoveryMaterialsNotifier y MaterialSearchController rechazan opciones no publicadas sin alterar el orden local
          final repo = _CapturingSortableDiscoveryRepository(
            handler: (_) async => const [
              MaterialSummary(
                id: 'low-rating-first',
                title: 'B',
                rating: 1.5,
                verified: false,
              ),
              MaterialSummary(
                id: 'high-rating-second',
                title: 'A',
                rating: 5.0,
                verified: true,
              ),
            ],
          );

          final container = ProviderContainer(
            overrides: [
              materialsRepositoryProvider.overrideWithValue(repo),
              searchRepositoryProvider.overrideWithValue(searchRepo),
            ],
          );
          addTearDown(container.dispose);

          await Future<void>.delayed(Duration.zero);
          final notifier = container.read(discoveryMaterialsProvider.notifier);

          await expectLater(
            notifier.setSortOption(SearchSortOption.ratingDesc),
            throwsArgumentError,
          );
          await expectLater(
            notifier.setSort(sortBy: 'rating', order: 'desc'),
            throwsArgumentError,
          );
          await expectLater(
            container
                .read(materialSearchControllerProvider.notifier)
                .setSortOption(SearchSortOption.reputationDesc),
            throwsArgumentError,
          );

          // Los elementos conservan el orden exacto devuelto por el servidor sin ordenamiento local por rating
          final currentItems = container.read(discoveryMaterialsProvider).items;
          expect(
            currentItems.map((e) => e.id).toList(),
            ['low-rating-first', 'high-rating-second'],
          );
        },
      );

      testWidgets(
        'Criterio 1, 3 y 4 en UI: MaterialDiscoveryScreen muestra únicamente órdenes publicados, aplica chip de orden y permite limpiarlo',
        (WidgetTester tester) async {
          final repo = _CapturingSortableDiscoveryRepository();

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                materialsRepositoryProvider.overrideWithValue(repo),
              ],
              child: const MaterialApp(home: MaterialDiscoveryScreen()),
            ),
          );
          await tester.pumpAndSettle();

          // Abrir el menú de ordenamiento en MaterialDiscoveryScreen
          final sortButton = find.byKey(const Key('discovery_sort_button'));
          expect(sortButton, findsOneWidget);
          await tester.tap(sortButton);
          await tester.pumpAndSettle();

          // Se muestran las opciones publicadas por Search
          expect(find.text('Más recientes'), findsOneWidget);
          expect(find.text('Más antiguos'), findsOneWidget);
          expect(find.text('Título (A-Z)'), findsOneWidget);
          expect(find.text('Título (Z-A)'), findsOneWidget);
          expect(find.text('Año (más reciente)'), findsOneWidget);
          expect(find.text('Año (más antiguo)'), findsOneWidget);

          // NO se muestran opciones no publicadas como funcionales
          expect(find.text('Mejor calificados'), findsNothing);
          expect(find.text('Verificados primero'), findsNothing);
          expect(find.text('Mayor reputación'), findsNothing);

          // Seleccionar "Título (A-Z)" (sortBy: title, order: asc)
          await tester.tap(find.text('Título (A-Z)'));
          await tester.pumpAndSettle();

          expect(repo.calls.last['sortBy'], 'title');
          expect(repo.calls.last['order'], 'asc');
          expect(repo.calls.last['page'], 1);

          // Se muestra el chip activo de orden y se puede quitar
          expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);
          expect(find.text('Orden: Título (A-Z)'), findsOneWidget);

          await tester.tap(find.byKey(const Key('clear_all_filters_button')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('active_chip_sort')), findsNothing);
          expect(repo.calls.last['sortBy'], isNull);
          expect(repo.calls.last['order'], isNull);
        },
      );
    },
  );
}
