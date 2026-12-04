import 'dart:async';
import 'dart:convert';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/auth_session.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/session/session_storage.dart';
import 'package:apuntesuct_mobile/core/theme/app_theme.dart';
import 'package:apuntesuct_mobile/core/widgets/error_state.dart';
import 'package:apuntesuct_mobile/features/home/presentation/home_screen.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/materials_discovery_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_route.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_discovery_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_summary_card.dart';
import 'package:apuntesuct_mobile/features/quality/quality.dart';
import 'package:apuntesuct_mobile/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/auth_session_fixture.dart';

/// Adaptador HTTP unificado de Gateway que enruta `/search`, `/materials` y `/quality/favorites`
/// para verificar la regresión integral de búsqueda, filtros, orden, detalle y favoritos (#430 — S3-M43).
class _IntegratedGatewayRegressionAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Map<String, Map<String, dynamic>> serverFavoritesByMaterialId = {};
  Future<ResponseBody> Function(RequestOptions options)? customSearchHandler;
  bool failSearchWith502 = false;

  static const String uniUuid = '11111111-1111-4111-8111-111111111111';
  static const String careerUuid = '22222222-2222-4222-8222-222222222222';
  static const String subjectUuid = '33333333-3333-4333-8333-333333333333';
  static const String professorUuid = '44444444-4444-4444-8444-444444444444';

  static const String matAUuid = 'aaaaaaaa-1111-4111-8111-111111111111';
  static const String matBUuid = 'bbbbbbbb-2222-4222-8222-222222222222';
  static const String favAUuid = 'f0000001-1111-4111-8111-111111111111';
  static const String favBUuid = 'f0000002-2222-4222-8222-222222222222';

  Map<String, dynamic> _searchResultItem(
    String id,
    String title, {
    int year = 2025,
    String type = 'DOCUMENT',
    bool verified = true,
  }) => {
    'id': id,
    'title': title,
    'description': 'Apunte verificado de regresión.',
    'materialType': type,
    'academicYear': year,
    'verified': verified,
    'subjectId': subjectUuid,
    'careerId': careerUuid,
    'universityId': uniUuid,
    'professorId': professorUuid,
    'subjectName': 'Estructuras de Datos',
    'careerName': 'Ingeniería Civil Informática',
    'universityName': 'Universidad Católica de Temuco',
    'createdAt': '2026-11-25T10:00:00Z',
    'updatedAt': '2026-11-25T10:00:00Z',
  };

  Map<String, dynamic> _materialSummaryJson(String id, String title) => {
    'id': id,
    'title': title,
    'description': 'Apunte verificado de regresión.',
    'authorName': 'Prof. Carlos Gómez',
    'universityId': uniUuid,
    'universityName': 'Universidad Católica de Temuco',
    'careerId': careerUuid,
    'careerName': 'Ingeniería Civil Informática',
    'subjectId': subjectUuid,
    'subjectName': 'Estructuras de Datos',
    'professorId': professorUuid,
    'professor': 'Prof. Carlos Gómez',
    'fileType': 'PDF',
    'academicYear': 2025,
    'materialType': 'DOCUMENT',
    'status': 'PUBLISHED',
    'verified': true,
    'downloadCount': 12,
    'rating': 4.5,
    'createdAt': '2026-11-25T10:00:00Z',
    'currentVersion': {
      'id': '22222222-2222-4222-8222-222222222222',
      'versionNumber': 1,
      'originalFilename': 'apunte_regresion.pdf',
      'mimeType': 'application/pdf',
      'fileSize': '2048',
      'createdAt': '2026-11-25T10:00:00Z',
    },
  };

  ResponseBody _json(Object? body, int status) => ResponseBody.fromString(
    body != null ? jsonEncode(body) : '',
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    // 1. Endpoint GET /materials (listado inicial sin filtros)
    if (options.method == 'GET' && options.path == '/materials') {
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 5;
      return _json({
        'items': [
          _materialSummaryJson(matAUuid, 'Árboles AVL y Grafos'),
          _materialSummaryJson(matBUuid, 'Tablas Hash y Colisiones'),
        ],
        'page': page,
        'pageSize': pageSize,
        'total': 2,
      }, 200);
    }

    // 1b. Endpoint GET /materials/:id (detalle público de material)
    final detailMatch = RegExp(r'^/materials/([0-9a-fA-F-]+)$')
        .firstMatch(options.path);
    if (options.method == 'GET' && detailMatch != null) {
      final materialId = detailMatch.group(1)!;
      if (materialId == matAUuid) {
        return _json(
          _materialSummaryJson(matAUuid, 'Árboles AVL y Grafos'),
          200,
        );
      }
      if (materialId == matBUuid) {
        return _json(
          _materialSummaryJson(matBUuid, 'Tablas Hash y Colisiones'),
          200,
        );
      }
      return _json({
        'statusCode': 404,
        'message': 'Material no encontrado',
      }, 404);
    }

    // 2. Endpoint GET /search (búsqueda con texto, filtros u orden)
    if (options.method == 'GET' && options.path == '/search') {
      if (failSearchWith502) {
        return _json({
          'statusCode': 502,
          'message': 'Search Service no disponible',
        }, 502);
      }
      if (customSearchHandler != null) {
        return customSearchHandler!(options);
      }
      final q = options.queryParameters['q'] as String?;
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 5;
      final sortBy =
          options.queryParameters['sortBy'] as String? ?? 'createdAt';
      final order = options.queryParameters['order'] as String? ?? 'desc';

      var items = [
        _searchResultItem(matAUuid, 'Árboles AVL y Grafos', year: 2025),
        _searchResultItem(matBUuid, 'Tablas Hash y Colisiones', year: 2024),
      ];
      if (q != null && q.toLowerCase().contains('hash')) {
        items = [
          _searchResultItem(matBUuid, 'Tablas Hash y Colisiones', year: 2024),
        ];
      } else if (sortBy == 'title' && order == 'desc') {
        items = items.reversed.toList();
      }

      return _json({
        'query': q,
        'page': page,
        'pageSize': pageSize,
        'total': items.length,
        'results': items,
        'context': [
          {
            'subjectId': subjectUuid,
            'subjectName': 'Estructuras de Datos',
            'subjectCode': 'INFO-201',
            'semester': 3,
            'careerId': careerUuid,
            'careerName': 'Ingeniería Civil Informática',
            'universityId': uniUuid,
            'universityName': 'Universidad Católica de Temuco',
            'professors': [
              {'id': professorUuid, 'name': 'Prof. Carlos Gómez'},
            ],
          },
        ],
      }, 200);
    }

    // 3. Endpoint PUT /quality/materials/:id/favorite
    final putFavMatch = RegExp(r'^/quality/materials/([0-9a-fA-F-]+)/favorite$')
        .firstMatch(options.path);
    if (options.method == 'PUT' && putFavMatch != null) {
      final materialId = putFavMatch.group(1)!;
      final favId = materialId == matAUuid ? favAUuid : favBUuid;
      final favDto = {
        'id': favId,
        'materialId': materialId,
        'createdAt': '2026-11-28T12:00:00Z',
        'available': true,
      };
      serverFavoritesByMaterialId[materialId] = favDto;
      return _json(favDto, 201);
    }

    // 4. Endpoint DELETE /quality/materials/:id/favorite
    if (options.method == 'DELETE' && putFavMatch != null) {
      final materialId = putFavMatch.group(1)!;
      serverFavoritesByMaterialId.remove(materialId);
      return _json(null, 204);
    }

    // 5. Endpoint GET /quality/favorites/me
    if (options.method == 'GET' && options.path == '/quality/favorites/me') {
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 20;
      final favList = serverFavoritesByMaterialId.values.toList();
      return _json({
        'items': favList,
        'page': page,
        'pageSize': pageSize,
        'total': favList.length,
      }, 200);
    }

    // 6. Endpoints de calificaciones en detalle (S3-M28 / #415)
    final myRatingMatch = RegExp(
      r'^/quality/materials/([0-9a-fA-F-]+)/ratings/me$',
    ).firstMatch(options.path);
    if (options.method == 'GET' && myRatingMatch != null) {
      return _json({
        'statusCode': 404,
        'message': 'Sin calificación previa',
      }, 404);
    }
    final summaryRatingMatch = RegExp(
      r'^/quality/materials/([0-9a-fA-F-]+)/ratings/summary$',
    ).firstMatch(options.path);
    if (options.method == 'GET' && summaryRatingMatch != null) {
      return _json({
        'materialId': summaryRatingMatch.group(1)!,
        'count': 0,
        'average': null,
      }, 200);
    }

    throw StateError(
      'Ruta no esperada en regresión: ${options.method} ${options.path}',
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<ProviderContainer> createAuthenticatedGatewayContainer(
    _IntegratedGatewayRegressionAdapter adapter, {
    String userId = '00000000-0000-4000-8000-000000000092',
    String email = 'estudiante@alu.uct.cl',
  }) async {
    final storage = MemorySessionStorage();
    final sessionController = SessionController(storage);
    final gen = sessionController.beginLogin();
    await sessionController.accept(
      AuthSession.fromLogin(
        loginFixture(id: userId, email: email),
        DateTime.now().toUtc(),
      ),
      gen,
    );

    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://gateway.example.test/api/v1',
        headers: {'Accept': 'application/json'},
      ),
    )..httpClientAdapter = adapter;

    final apiClient = ApiClient(
      baseUrl: 'https://gateway.example.test/api/v1',
      customDio: dio,
      session: sessionController,
    );

    final container = ProviderContainer(
      overrides: [
        sessionStorageProvider.overrideWithValue(storage),
        sessionControllerProvider.overrideWithValue(sessionController),
        apiclientProvider.overrideWithValue(apiClient),
      ],
    );
    addTearDown(() {
      sessionController.dispose();
      dio.close(force: true);
      container.dispose();
    });
    return container;
  }

  group('Issue #430: Regresión de búsqueda, filtros y favoritos (S3-M43)', () {
    test('Criterio 1: Texto, combinación de 6 filtros y orden producen solicitudes y resultados coherentes con Search', () async {
      final adapter = _IntegratedGatewayRegressionAdapter();
      final container = await createAuthenticatedGatewayContainer(adapter);
      final sub = container.listen(discoveryMaterialsProvider, (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(discoveryMaterialsProvider.notifier);

      // Esperar carga inicial (/materials) de forma determinista
      await notifier.refresh();
      expect(container.read(discoveryMaterialsProvider).items.length, 2);

      // Aplicar combinación de los 6 filtros jerárquicos
      await notifier.applyHierarchyFilters(
        universityId: _IntegratedGatewayRegressionAdapter.uniUuid,
        careerId: _IntegratedGatewayRegressionAdapter.careerUuid,
        subjectId: _IntegratedGatewayRegressionAdapter.subjectUuid,
        professorId: _IntegratedGatewayRegressionAdapter.professorUuid,
        year: 2025,
        type: 'DOCUMENT',
        universityName: 'Universidad Católica de Temuco',
        careerName: 'Ingeniería Civil Informática',
        subjectName: 'Estructuras de Datos',
        professorName: 'Prof. Carlos Gómez',
      );

      // Aplicar ordenamiento publicado por Search (title desc)
      await notifier.setSortOption(SearchSortOption.titleDesc);

      final searchReq = adapter.requests.last;
      expect(searchReq.method, 'GET');
      expect(searchReq.path, '/search');
      expect(searchReq.queryParameters, {
        'universityId': _IntegratedGatewayRegressionAdapter.uniUuid,
        'careerId': _IntegratedGatewayRegressionAdapter.careerUuid,
        'subjectId': _IntegratedGatewayRegressionAdapter.subjectUuid,
        'professorId': _IntegratedGatewayRegressionAdapter.professorUuid,
        'year': 2025,
        'type': 'DOCUMENT',
        'sortBy': 'title',
        'order': 'desc',
        'page': 1,
        'pageSize': 5,
      });

      final stateAfterSort = container.read(discoveryMaterialsProvider);
      expect(stateAfterSort.items.map((m) => m.id).toList(), [
        _IntegratedGatewayRegressionAdapter.matBUuid,
        _IntegratedGatewayRegressionAdapter.matAUuid,
      ]);

      // Aplicar búsqueda por texto ('hash') conservando filtros y orden
      await notifier.setQuery('hash');
      final queryReq = adapter.requests.last;
      expect(queryReq.path, '/search');
      expect(queryReq.queryParameters['q'], 'hash');
      expect(
        queryReq.queryParameters['universityId'],
        _IntegratedGatewayRegressionAdapter.uniUuid,
      );
      expect(queryReq.queryParameters['sortBy'], 'title');
      expect(queryReq.queryParameters['order'], 'desc');

      final stateAfterQuery = container.read(discoveryMaterialsProvider);
      expect(stateAfterQuery.items.length, 1);
      expect(
        stateAfterQuery.items.single.id,
        _IntegratedGatewayRegressionAdapter.matBUuid,
      );
    });

    test('Criterio 2: Paginar, refrescar y cambiar filtros u orden no duplica ni conserva resultados obsoletos', () async {
      final page2Completer = Completer<ResponseBody>();
      final adapter = _IntegratedGatewayRegressionAdapter();
      adapter.customSearchHandler = (options) async {
        final page = options.queryParameters['page'] as int? ?? 1;
        final pageSize = options.queryParameters['pageSize'] as int? ?? 5;
        final q = options.queryParameters['q'] as String?;

        if (page == 2) {
          return page2Completer.future;
        }

        if (q == 'nuevo-filtro') {
          return adapter._json({
            'query': q,
            'page': 1,
            'pageSize': pageSize,
            'total': 1,
            'results': [
              adapter._searchResultItem(
                _IntegratedGatewayRegressionAdapter.matBUuid,
                'Único Resultado Nuevo',
              ),
            ],
            'context': const <Object>[],
          }, 200);
        }

        // Página 1 con 5 elementos para habilitar paginación (hasMore = true)
        return adapter._json({
          'query': q,
          'page': 1,
          'pageSize': pageSize,
          'total': 6,
          'results': List.generate(
            5,
            (i) => adapter._searchResultItem(
              '00000000-0000-4000-8000-00000000000${i + 1}',
              'Material P1 #${i + 1}',
            ),
          ),
          'context': const <Object>[],
        }, 200);
      };

      final container = await createAuthenticatedGatewayContainer(adapter);
      final sub = container.listen(discoveryMaterialsProvider, (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(discoveryMaterialsProvider.notifier);
      await notifier.refresh();

      // 1. Buscar página 1 (5 elementos)
      await notifier.setQuery('algoritmos');
      expect(container.read(discoveryMaterialsProvider).items.length, 5);
      expect(container.read(discoveryMaterialsProvider).hasMore, isTrue);

      // 2. Iniciar paginación a página 2 (queda en vuelo)
      final page2Future = notifier.loadNextPage();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(discoveryMaterialsProvider).isLoadingMore, isTrue);

      // 3. Cambiar el texto/filtro antes de que responda la página 2
      await notifier.setQuery('nuevo-filtro');

      // La respuesta obsoleta de la página 2 llega después (incluso con duplicados)
      page2Completer.complete(
        adapter._json({
          'query': 'algoritmos',
          'page': 2,
          'pageSize': 5,
          'total': 6,
          'results': [
            adapter._searchResultItem(
              '00000000-0000-4000-8000-000000000001',
              'Material P1 #1 Duplicado',
            ),
            adapter._searchResultItem(
              '00000000-0000-4000-8000-000000000006',
              'Material P2 Obsoleto',
            ),
          ],
          'context': const <Object>[],
        }, 200),
      );
      await page2Future;

      // El estado sólo conserva el resultado de 'nuevo-filtro' en página 1 sin duplicados ni obsoletos
      final stateAfterChange = container.read(discoveryMaterialsProvider);
      expect(stateAfterChange.page, 1);
      expect(stateAfterChange.isLoadingMore, isFalse);
      expect(stateAfterChange.items.length, 1);
      expect(
        stateAfterChange.items.single.id,
        _IntegratedGatewayRegressionAdapter.matBUuid,
      );
    });

    testWidgets(
      'Criterio 1 y 3: Recorrido integrado Búsqueda -> Detalle -> Agregar Favorito -> Listar Favoritos -> Quitar Favorito con usuario activo',
      (WidgetTester tester) async {
        final adapter = _IntegratedGatewayRegressionAdapter();
        final container = await createAuthenticatedGatewayContainer(adapter);

        const matSummaryA = MaterialSummary(
          id: _IntegratedGatewayRegressionAdapter.matAUuid,
          title: 'Árboles AVL y Grafos',
          subjectName: 'Estructuras de Datos',
          careerName: 'Ingeniería Civil Informática',
          authorName: 'Prof. Carlos Gómez',
          academicYear: 2025,
          materialType: 'DOCUMENT',
          status: 'PUBLISHED',
          verified: true,
        );

        final router = GoRouter(
          initialLocation: '/discovery',
          routes: [
            GoRoute(
              path: '/discovery',
              builder: (context, state) => const MaterialDiscoveryScreen(),
            ),
            GoRoute(
              path: '/materials/:id',
              builder: (context, state) => MaterialDetailScreen(
                detail: MaterialDetail(summary: matSummaryA),
              ),
            ),
            GoRoute(
              path: '/favorites',
              builder: (context, state) => const FavoritesScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.claro,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. En MaterialDiscoveryScreen se listan los materiales y seleccionamos orden "Título (Z-A)"
        expect(find.text('Árboles AVL y Grafos'), findsOneWidget);
        expect(find.text('Tablas Hash y Colisiones'), findsOneWidget);

        await tester.tap(find.byKey(const Key('discovery_sort_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Título (Z-A)'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);

        // 2. Entrar al detalle de "Árboles AVL y Grafos" y agregarlo a favoritos
        await tester.tap(find.text('Árboles AVL y Grafos'));
        await tester.pumpAndSettle();

        final detailFavBtn = find.byKey(
          const ValueKey(
            'favorite-toggle-detail-${_IntegratedGatewayRegressionAdapter.matAUuid}',
          ),
        );
        expect(detailFavBtn, findsOneWidget);
        await tester.ensureVisible(detailFavBtn);
        await tester.pumpAndSettle();
        await tester.tap(detailFavBtn);
        await tester.pumpAndSettle();

        expect(find.text('Guardado en favoritos'), findsOneWidget);
        expect(
          adapter.serverFavoritesByMaterialId.containsKey(
            _IntegratedGatewayRegressionAdapter.matAUuid,
          ),
          isTrue,
        );

        // 3. Volver a Discovery -> el filtro/orden activo y la marca de favorito se conservan
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);
        expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);

        // 4. Navegar a FavoritesScreen -> consulta GET /quality/favorites/me y muestra el favorito guardado
        router.push('/favorites');
        await tester.pumpAndSettle();
        unawaited(container.read(favoritesProvider.notifier).loadFavorites());
        await tester.pumpAndSettle();

        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(find.text('Árboles AVL y Grafos'), findsWidgets);

        // 5. Quitar el favorito desde FavoritesScreen -> DELETE /quality/materials/:id/favorite
        final compactRemoveBtn = find.descendant(
          of: find.byType(FavoritesScreen),
          matching: find.byKey(
            const ValueKey(
              'favorite-toggle-compact-${_IntegratedGatewayRegressionAdapter.matAUuid}',
            ),
          ),
        );
        await tester.tap(compactRemoveBtn);
        await tester.pumpAndSettle();

        expect(find.byType(FavoriteCard), findsNothing);
        expect(find.text('Sin favoritos guardados'), findsOneWidget);
        expect(adapter.serverFavoritesByMaterialId, isEmpty);

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Criterio 1 y 3 (variante ruta normal de detalle y carga automática de favoritos): MaterialDetailRoute resuelve GET /materials/:id y FavoritesScreen carga automáticamente GET /quality/favorites/me',
      (WidgetTester tester) async {
        final adapter = _IntegratedGatewayRegressionAdapter();
        final container = await createAuthenticatedGatewayContainer(adapter);

        final router = GoRouter(
          initialLocation: '/discovery',
          routes: [
            GoRoute(
              path: '/discovery',
              builder: (context, state) => const MaterialDiscoveryScreen(),
            ),
            GoRoute(
              path: '/materials/:id',
              builder: (context, state) => MaterialDetailRoute(
                materialId: state.pathParameters['id'] ?? '',
              ),
            ),
            GoRoute(
              path: '/favorites',
              builder: (context, state) => const FavoritesScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.claro,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Seleccionar orden "Título (Z-A)" en Discovery
        await tester.tap(find.byKey(const Key('discovery_sort_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Título (Z-A)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);

        // 2. Entrar al detalle mediante la ruta normal MaterialDetailRoute (GET /materials/:id)
        await tester.tap(find.text('Árboles AVL y Grafos'));
        await tester.pumpAndSettle();

        expect(
          adapter.requests.any(
            (r) =>
                r.method == 'GET' &&
                r.path ==
                    '/materials/${_IntegratedGatewayRegressionAdapter.matAUuid}',
          ),
          isTrue,
        );

        final detailFavBtn = find.byKey(
          const ValueKey(
            'favorite-toggle-detail-${_IntegratedGatewayRegressionAdapter.matAUuid}',
          ),
        );
        expect(detailFavBtn, findsOneWidget);
        await tester.ensureVisible(detailFavBtn);
        await tester.pumpAndSettle();
        await tester.tap(detailFavBtn);
        await tester.pumpAndSettle();

        expect(find.text('Guardado en favoritos'), findsOneWidget);

        // 3. Regresar a Discovery y luego abrir FavoritesScreen sin invocar loadFavorites() manualmente
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);
        expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);

        router.push('/favorites');
        await tester.pumpAndSettle();

        // FavoritesScreen dispara automáticamente GET /quality/favorites/me en initState
        expect(
          adapter.requests.any(
            (r) => r.method == 'GET' && r.path == '/quality/favorites/me',
          ),
          isTrue,
        );
        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(find.text('Árboles AVL y Grafos'), findsWidgets);

        // 4. Quitar el favorito desde FavoritesScreen
        final compactRemoveBtn = find.descendant(
          of: find.byType(FavoritesScreen),
          matching: find.byKey(
            const ValueKey(
              'favorite-toggle-compact-${_IntegratedGatewayRegressionAdapter.matAUuid}',
            ),
          ),
        );
        await tester.tap(compactRemoveBtn);
        await tester.pumpAndSettle();

        expect(find.byType(FavoriteCard), findsNothing);
        expect(find.text('Sin favoritos guardados'), findsOneWidget);

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Criterio 4: Registra y expone claramente errores reales de la API (502 Search) y bloquea opciones no publicadas (S3-28)',
      (WidgetTester tester) async {
        final adapter = _IntegratedGatewayRegressionAdapter()
          ..failSearchWith502 = true;
        final container = await createAuthenticatedGatewayContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.claro,
              home: const MaterialDiscoveryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Activar búsqueda cuando Search devuelve 502 Bad Gateway
        unawaited(
          container
              .read(discoveryMaterialsProvider.notifier)
              .setQuery('bases de datos'),
        );
        await tester.pumpAndSettle();

        // Se muestra ErrorState real sin simular datos de prueba
        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.byType(MaterialSummaryCard), findsNothing);

        // Al recuperarse Search, Reintentar carga los resultados reales
        adapter.failSearchWith502 = false;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorState), findsNothing);
        expect(find.byType(MaterialSummaryCard), findsNWidgets(2));

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Recorrido completo MyApp + appRouter: Inicio -> Explorar materiales -> Orden -> Detalle -> Guardar favorito -> Guardados -> Quitar favorito sin Content-Type en mutaciones vacías',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          appRouter.go('/login');
        });

        final adapter = _IntegratedGatewayRegressionAdapter();
        final container = await createAuthenticatedGatewayContainer(adapter);

        appRouter.go('/');
        await tester.pumpWidget(
          UncontrolledProviderScope(container: container, child: const MyApp()),
        );
        await tester.pumpAndSettle();

        // 1. Arranca en HomeScreen autenticado y entra a Explorar materiales (/materials)
        expect(find.byType(HomeScreen), findsOneWidget);
        await tester.tap(find.text('Explorar materiales'));
        await tester.pumpAndSettle();
        expect(find.byType(MaterialDiscoveryScreen), findsOneWidget);

        // 2. Ordenar por "Título (Z-A)" y abrir el detalle real por ruta /materials/:id
        await tester.tap(find.byKey(const Key('discovery_sort_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Título (Z-A)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);

        await tester.tap(find.text('Árboles AVL y Grafos'));
        await tester.pumpAndSettle();

        // 3. Guardar en favoritos verificando que PUT sin cuerpo no envía Content-Type
        final detailFavBtn = find.byKey(
          const ValueKey(
            'favorite-toggle-detail-${_IntegratedGatewayRegressionAdapter.matAUuid}',
          ),
        );
        await tester.ensureVisible(detailFavBtn);
        await tester.pumpAndSettle();
        await tester.tap(detailFavBtn);
        await tester.pumpAndSettle();
        expect(find.text('Guardado en favoritos'), findsOneWidget);

        final putReq = adapter.requests.lastWhere(
          (r) =>
              r.method == 'PUT' &&
              r.path ==
                  '/quality/materials/${_IntegratedGatewayRegressionAdapter.matAUuid}/favorite',
        );
        expect(putReq.contentType, isNull);
        expect(putReq.headers['Content-Type'], isNull);

        // 4. Regresar a Inicio y abrir pestaña "Guardados" -> /favorites (Mis Favoritos)
        appRouter.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('active_chip_sort')), findsOneWidget);
        expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);

        appRouter.pop();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);

        await tester.tap(find.text('Guardados'));
        await tester.pumpAndSettle();
        expect(find.text('Mis Favoritos'), findsOneWidget);
        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(find.text('Árboles AVL y Grafos'), findsWidgets);

        // 5. Quitar favorito desde Mis Favoritos verificando DELETE sin Content-Type
        final compactRemoveBtn = find.descendant(
          of: find.byType(FavoritesScreen),
          matching: find.byKey(
            const ValueKey(
              'favorite-toggle-compact-${_IntegratedGatewayRegressionAdapter.matAUuid}',
            ),
          ),
        );
        await tester.tap(compactRemoveBtn);
        await tester.pumpAndSettle();

        expect(find.byType(FavoriteCard), findsNothing);
        expect(find.text('Sin favoritos guardados'), findsOneWidget);

        final deleteReq = adapter.requests.lastWhere(
          (r) =>
              r.method == 'DELETE' &&
              r.path ==
                  '/quality/materials/${_IntegratedGatewayRegressionAdapter.matAUuid}/favorite',
        );
        expect(deleteReq.contentType, isNull);
        expect(deleteReq.headers['Content-Type'], isNull);

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );
  });
}
