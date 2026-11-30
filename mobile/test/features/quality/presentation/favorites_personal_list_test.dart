import 'dart:async';
import 'dart:convert';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/auth_session.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/session/session_storage.dart';
import 'package:apuntesuct_mobile/core/theme/app_theme.dart';
import 'package:apuntesuct_mobile/core/widgets/empty_state.dart';
import 'package:apuntesuct_mobile/core/widgets/error_state.dart';
import 'package:apuntesuct_mobile/core/widgets/loading_state.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/quality/quality.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/auth_session_fixture.dart';

class _FavoritesListGatewayAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  Future<ResponseBody> Function(RequestOptions options)? handler;

  void respondJson(Object? data, {int statusCode = 200}) {
    handler = (_) async => ResponseBody.fromString(
      data != null ? jsonEncode(data) : '',
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (handler != null) {
      return handler!(options);
    }
    return ResponseBody.fromString(
      jsonEncode({
        'items': const <Object>[],
        'page': 1,
        'pageSize': 20,
        'total': 0,
      }),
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
  const mat1Uuid = '11111111-1111-4111-8111-111111111111';
  const mat2Uuid = '22222222-2222-4222-8222-222222222222';
  const mat3UnavailableUuid = '33333333-3333-4333-8333-333333333333';
  const fav1Uuid = 'aaaaaaaa-1111-4111-8111-111111111111';
  const fav2Uuid = 'bbbbbbbb-2222-4222-8222-222222222222';
  const fav3Uuid = 'cccccccc-3333-4333-8333-333333333333';

  final mat1Summary = const MaterialSummary(
    id: mat1Uuid,
    title: 'Guía de Arquitectura de Computadores',
    subjectName: 'Arquitectura de Computadores',
    careerName: 'Ingeniería Civil Informática',
    authorName: 'Prof. Martín Soto',
    academicYear: 2025,
    materialType: 'DOCUMENT',
    status: 'PUBLISHED',
  );

  final mat2Summary = const MaterialSummary(
    id: mat2Uuid,
    title: 'Laboratorio de Bases de Datos Relacionales',
    subjectName: 'Bases de Datos',
    careerName: 'Ingeniería Civil Informática',
    authorName: 'Prof. Elena Vidal',
    academicYear: 2025,
    materialType: 'DOCUMENT',
    status: 'PUBLISHED',
  );

  final mat3Summary = const MaterialSummary(
    id: mat3UnavailableUuid,
    title: 'Apuntes Antiguos Retirados',
    subjectName: 'Física General',
    careerName: 'Plan Común Ingeniería',
    authorName: 'Prof. Raúl Mena',
    academicYear: 2023,
    materialType: 'DOCUMENT',
    status: 'WITHDRAWN',
  );

  Future<ProviderContainer> createSessionContainer(
    _FavoritesListGatewayAdapter adapter, {
    String userId = '00000000-0000-4000-8000-000000000092',
    String email = 'estudiante@alu.uct.cl',
  }) async {
    final storage = MemorySessionStorage();
    final sessionController = SessionController(storage);
    final generation = sessionController.beginLogin();
    await sessionController.accept(
      AuthSession.fromLogin(
        loginFixture(id: userId, email: email),
        DateTime.now().toUtc(),
      ),
      generation,
    );

    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://gateway.example.test/api/v1',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    )..httpClientAdapter = adapter;

    final apiClient = ApiClient(
      baseUrl: 'https://gateway.example.test/api/v1',
      customDio: dio,
      session: sessionController,
    );

    final container = ProviderContainer(
      overrides: [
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

  group('Issue #419: Conectar el listado personal de favoritos (S3-M32)', () {
    test('Criterio 1: El listado utiliza la respuesta real del usuario autenticado (GET /quality/favorites/me) y respeta la paginación sin duplicar', () async {
      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          final page = options.queryParameters['page'] as int? ?? 1;
          final pageSize = options.queryParameters['pageSize'] as int? ?? 20;
          if (page == 1) {
            return ResponseBody.fromString(
              jsonEncode({
                'items': [
                  {
                    'id': fav1Uuid,
                    'materialId': mat1Uuid,
                    'createdAt': '2026-11-27T10:00:00Z',
                    'available': true,
                  },
                ],
                'page': 1,
                'pageSize': pageSize,
                'total': 2,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                // Incluye mat1Uuid repetido para comprobar que no se duplica al paginar
                {
                  'id': fav1Uuid,
                  'materialId': mat1Uuid,
                  'createdAt': '2026-11-27T10:00:00Z',
                  'available': true,
                },
                {
                  'id': fav2Uuid,
                  'materialId': mat2Uuid,
                  'createdAt': '2026-11-27T10:05:00Z',
                  'available': true,
                },
              ],
              'page': 2,
              'pageSize': pageSize,
              'total': 2,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        };

      final container = await createSessionContainer(adapter);
      final sub = container.listen(favoritesProvider, (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(favoritesProvider.notifier)
        ..registerMaterialSummary(mat1Summary)
        ..registerMaterialSummary(mat2Summary);

      await notifier.loadFavorites(page: 1, pageSize: 1);

      expect(adapter.requests.length, 1);
      final req1 = adapter.requests.first;
      expect(req1.method, 'GET');
      expect(req1.path, '/quality/favorites/me');
      expect(req1.queryParameters, {'page': 1, 'pageSize': 1});
      expect(req1.headers['Authorization'] as String?, startsWith('Bearer '));

      final page1State = container.read(favoritesProvider);
      expect(page1State.isPreparationMode, isFalse);
      expect(page1State.hasData, isTrue);
      expect(page1State.items.length, 1);
      expect(page1State.items.first.materialId, mat1Uuid);
      expect(
        page1State.items.first.title,
        'Guía de Arquitectura de Computadores',
      );
      expect(page1State.hasNextPage, isTrue);

      // Cargar página 2
      await notifier.loadNextPage();

      expect(adapter.requests.length, 2);
      final req2 = adapter.requests.last;
      expect(req2.method, 'GET');
      expect(req2.path, '/quality/favorites/me');
      expect(req2.queryParameters, {'page': 2, 'pageSize': 1});

      final page2State = container.read(favoritesProvider);
      expect(page2State.items.length, 2);
      expect(page2State.items.map((item) => item.materialId).toList(), [
        mat1Uuid,
        mat2Uuid,
      ]);
      expect(page2State.hasNextPage, isFalse);
    });

    test('Criterio 2: Quitar un favorito actualiza la lista sin duplicar ni conservar entradas obsoletas y recarga la primera página', () async {
      final serverFavorites = <Map<String, dynamic>>[
        {
          'id': fav1Uuid,
          'materialId': mat1Uuid,
          'createdAt': '2026-11-27T11:00:00Z',
          'available': true,
        },
        {
          'id': fav2Uuid,
          'materialId': mat2Uuid,
          'createdAt': '2026-11-27T11:05:00Z',
          'available': true,
        },
      ];

      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            return ResponseBody.fromString(
              jsonEncode({
                'items': serverFavorites,
                'page': 1,
                'pageSize': 20,
                'total': serverFavorites.length,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'DELETE' &&
              options.path == '/quality/materials/$mat1Uuid/favorite') {
            serverFavorites.removeWhere(
              (item) => item['materialId'] == mat1Uuid,
            );
            return ResponseBody.fromString('', 204);
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final subFavs = container.listen(favoritesProvider, (_, _) {});
      final subAct1 = container.listen(
        favoriteActionProvider(mat1Uuid),
        (_, _) {},
      );
      addTearDown(() {
        subAct1.close();
        subFavs.close();
      });

      final notifier = container.read(favoritesProvider.notifier)
        ..registerMaterialSummary(mat1Summary)
        ..registerMaterialSummary(mat2Summary);

      await notifier.loadFavorites();
      expect(container.read(favoritesProvider).items.length, 2);
      expect(
        container.read(favoriteActionProvider(mat1Uuid)).isFavorite,
        isTrue,
      );

      // Quitar mat1Uuid de favoritos
      final removedOk = await notifier.removeFavorite(mat1Uuid);
      expect(removedOk, isTrue);

      final afterRemove = container.read(favoritesProvider);
      expect(afterRemove.items.length, 1);
      expect(afterRemove.containsMaterial(mat1Uuid), isFalse);
      expect(afterRemove.containsMaterial(mat2Uuid), isTrue);
      expect(
        container.read(favoriteActionProvider(mat1Uuid)).isFavorite,
        isFalse,
      );

      // Al refrescar tampoco reaparece la entrada eliminada obsoleta ni se duplica mat2Uuid
      await notifier.refresh();
      final afterRefresh = container.read(favoritesProvider);
      expect(afterRefresh.items.length, 1);
      expect(afterRefresh.items.single.materialId, mat2Uuid);
    });

    testWidgets(
      'Criterio 3: FavoritesScreen mantiene carga, vacío, error y reintento contra el repositorio real',
      (WidgetTester tester) async {
        final loadCompleter = Completer<ResponseBody>();
        final adapter = _FavoritesListGatewayAdapter()
          ..handler = (_) => loadCompleter.future;

        final container = await createSessionContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.claro,
              home: const FavoritesScreen(),
            ),
          ),
        );
        await tester.pump();

        // 1. Estado de carga mientras la petición GET /quality/favorites/me está en vuelo
        expect(find.byType(LoadingState), findsOneWidget);
        expect(find.text('Cargando favoritos guardados...'), findsOneWidget);
        // En sesión real NO muestra el banner de preparación de S3-M09
        expect(find.textContaining('Sprint 3 / S3-M09'), findsNothing);

        // 2. La petición falla con 503 -> muestra ErrorState
        loadCompleter.complete(
          ResponseBody.fromString(
            jsonEncode({
              'statusCode': 503,
              'code': 'DEPENDENCY_UNAVAILABLE',
              'message': 'Servicio de favoritos temporalmente caído.',
            }),
            503,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.text('No pudimos cargar tus favoritos'), findsOneWidget);
        expect(
          find.textContaining('El servicio de favoritos no está disponible'),
          findsOneWidget,
        );

        // 3. El usuario pulsa Reintentar y el servidor devuelve lista vacía -> muestra EmptyState
        adapter.respondJson({
          'items': const <Object>[],
          'page': 1,
          'pageSize': 20,
          'total': 0,
        }, statusCode: 200);

        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.byType(EmptyState), findsOneWidget);
        expect(find.text('Sin favoritos guardados'), findsOneWidget);
        expect(find.text('Explorar materiales'), findsOneWidget);

        await container.read(sessionControllerProvider).clear();
      },
    );

    testWidgets(
      'Criterio 2 y 4: Conserva navegación por ID, maneja material que dejó de estar disponible (available: false) y permite quitarlo',
      (WidgetTester tester) async {
        final serverFavorites = <Map<String, dynamic>>[
          {
            'id': fav1Uuid,
            'materialId': mat1Uuid,
            'createdAt': '2026-11-27T12:00:00Z',
            'available': true,
          },
          {
            'id': fav3Uuid,
            'materialId': mat3UnavailableUuid,
            'createdAt': '2026-11-27T12:05:00Z',
            'available': false,
          },
        ];

        final adapter = _FavoritesListGatewayAdapter()
          ..handler = (options) async {
            if (options.method == 'GET' &&
                options.path == '/quality/favorites/me') {
              return ResponseBody.fromString(
                jsonEncode({
                  'items': serverFavorites,
                  'page': 1,
                  'pageSize': 20,
                  'total': serverFavorites.length,
                }),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            if (options.method == 'DELETE' &&
                options.path ==
                    '/quality/materials/$mat3UnavailableUuid/favorite') {
              serverFavorites.removeWhere(
                (item) => item['materialId'] == mat3UnavailableUuid,
              );
              return ResponseBody.fromString('', 204);
            }
            return ResponseBody.fromString('{}', 200);
          };

        final container = await createSessionContainer(adapter);
        container.read(favoritesProvider.notifier)
          ..registerMaterialSummary(mat1Summary)
          ..registerMaterialSummary(mat3Summary);

        String? lastPushedRoute;
        final router = GoRouter(
          initialLocation: '/favorites',
          routes: [
            GoRoute(
              path: '/favorites',
              builder: (context, state) => const FavoritesScreen(),
            ),
            GoRoute(
              path: '/materials/:id',
              builder: (context, state) {
                lastPushedRoute = '/materials/${state.pathParameters['id']}';
                return Scaffold(
                  appBar: AppBar(
                    title: Text('Detalle ${state.pathParameters['id']}'),
                  ),
                );
              },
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

        // Se muestran ambos favoritos reales (1 disponible y 1 no disponible con badge 'No disponible')
        expect(find.byType(FavoriteCard), findsNWidgets(2));
        expect(
          find.text('Guía de Arquitectura de Computadores'),
          findsOneWidget,
        );
        expect(find.text('Apuntes Antiguos Retirados'), findsOneWidget);
        expect(find.text('No disponible'), findsOneWidget);

        // Tocar el favorito disponible navega por su ID (/materials/<mat1Uuid>)
        await tester.tap(find.text('Guía de Arquitectura de Computadores'));
        await tester.pumpAndSettle();
        expect(lastPushedRoute, '/materials/$mat1Uuid');

        router.pop();
        await tester.pumpAndSettle();

        // Quitar el material que dejó de estar disponible desde la lista de favoritos
        final removeUnavailableBtn = find.byKey(
          const ValueKey('favorite-toggle-compact-$mat3UnavailableUuid'),
        );
        expect(removeUnavailableBtn, findsOneWidget);
        await tester.tap(removeUnavailableBtn);
        await tester.pumpAndSettle();

        // La lista se actualiza sin conservar la entrada obsoleta
        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(find.text('Apuntes Antiguos Retirados'), findsNothing);
        expect(find.text('No disponible'), findsNothing);

        await container.read(sessionControllerProvider).clear();
      },
    );

    test('Regresión cambio de sesión y respuesta tardía: Al cambiar de cuenta recarga el listado de la nueva sesión e ignora respuestas tardías de la sesión anterior', () async {
      const userAId = '00000000-0000-4000-8000-000000000092';
      const userBId = '00000000-0000-4000-8000-000000000093';
      final oldSessionCompleter = Completer<ResponseBody>();
      var callCount = 0;

      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          callCount++;
          if (callCount == 1) {
            return oldSessionCompleter.future;
          }
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                {
                  'id': fav2Uuid,
                  'materialId': mat2Uuid,
                  'createdAt': '2026-11-27T15:00:00Z',
                  'available': true,
                },
              ],
              'page': 1,
              'pageSize': 20,
              'total': 1,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        };

      final container = await createSessionContainer(
        adapter,
        userId: userAId,
        email: 'usuario.a@alu.uct.cl',
      );
      final sub = container.listen(favoritesProvider, (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(favoritesProvider.notifier)
        ..registerMaterialSummary(mat1Summary)
        ..registerMaterialSummary(mat2Summary);

      // 1. Iniciar carga en la sesión de Usuario A (queda pendiente en vuelo)
      final firstLoadFuture = notifier.loadFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(favoritesProvider).isLoading, isTrue);

      // 2. Cambiar a la sesión de Usuario B mientras la carga de Usuario A sigue en vuelo
      final sessionController = container.read(sessionControllerProvider);
      final genB = sessionController.beginLogin();
      await sessionController.accept(
        AuthSession.fromLogin(
          loginFixture(
            id: userBId,
            email: 'usuario.b@alu.uct.cl',
            name: 'Usuario B',
            lifetime: const Duration(hours: 2),
          ),
          DateTime.now().toUtc(),
        ),
        genB,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // La sesión de Usuario B cargó automáticamente su propio favorito (mat2Uuid)
      final stateUserB = container.read(favoritesProvider);
      expect(stateUserB.activeUserId, equals(userBId));
      expect(stateUserB.hasData, isTrue);
      expect(stateUserB.items.length, 1);
      expect(stateUserB.items.single.materialId, mat2Uuid);

      // 3. Llega tarde una respuesta 200 (o 502) de la petición de Usuario A
      oldSessionCompleter.complete(
        ResponseBody.fromString(
          jsonEncode({
            'items': [
              {
                'id': fav1Uuid,
                'materialId': mat1Uuid,
                'createdAt': '2026-11-27T14:00:00Z',
                'available': true,
              },
            ],
            'page': 1,
            'pageSize': 20,
            'total': 1,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await firstLoadFuture;

      // La respuesta tardía de Usuario A fue ignorada y NO contaminó el listado de Usuario B
      final finalState = container.read(favoritesProvider);
      expect(finalState.activeUserId, equals(userBId));
      expect(finalState.items.length, 1);
      expect(finalState.items.single.materialId, mat2Uuid);
    });

    test('Regresión sincronización multi-dispositivo y paginación al borrar: Usa el servidor como fuente de verdad al refrescar y recarga la primera página tras confirmar una baja', () async {
      final serverFavorites = <Map<String, dynamic>>[
        {
          'id': fav1Uuid,
          'materialId': mat1Uuid,
          'createdAt': '2026-11-28T10:00:00Z',
          'available': true,
        },
        {
          'id': fav2Uuid,
          'materialId': mat2Uuid,
          'createdAt': '2026-11-28T10:05:00Z',
          'available': true,
        },
        {
          'id': fav3Uuid,
          'materialId': mat3UnavailableUuid,
          'createdAt': '2026-11-28T10:10:00Z',
          'available': true,
        },
      ];

      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            final page = options.queryParameters['page'] as int? ?? 1;
            final pageSize = options.queryParameters['pageSize'] as int? ?? 2;
            final start = (page - 1) * pageSize;
            final end = (start + pageSize) > serverFavorites.length
                ? serverFavorites.length
                : (start + pageSize);
            final slice = start < serverFavorites.length
                ? serverFavorites.sublist(start, end)
                : const <Map<String, dynamic>>[];

            return ResponseBody.fromString(
              jsonEncode({
                'items': slice,
                'page': page,
                'pageSize': pageSize,
                'total': serverFavorites.length,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'DELETE' &&
              options.path == '/quality/materials/$mat1Uuid/favorite') {
            serverFavorites.removeWhere(
              (item) => item['materialId'] == mat1Uuid,
            );
            return ResponseBody.fromString('', 204);
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final subFavs = container.listen(favoritesProvider, (_, _) {});
      final subAct2 = container.listen(
        favoriteActionProvider(mat2Uuid),
        (_, _) {},
      );
      addTearDown(() {
        subAct2.close();
        subFavs.close();
      });

      final notifier = container.read(favoritesProvider.notifier)
        ..registerMaterialSummary(mat1Summary)
        ..registerMaterialSummary(mat2Summary)
        ..registerMaterialSummary(mat3Summary);

      // 1. Cargar primera página con pageSize = 2 -> contiene [mat1Uuid, mat2Uuid], y mat3 está en página 2
      await notifier.loadFavorites(page: 1, pageSize: 2);
      expect(
        container
            .read(favoritesProvider)
            .items
            .map((e) => e.materialId)
            .toList(),
        [mat1Uuid, mat2Uuid],
      );

      // 2. Borrar mat1Uuid de la primera página -> recarga automáticamente la página 1 desde el servidor,
      // trayendo mat3UnavailableUuid desde la página siguiente sin que quede inaccesible
      final removed = await container
          .read(favoriteActionProvider(mat1Uuid).notifier)
          .removeFavorite();
      expect(removed, isTrue);

      final afterDeleteState = container.read(favoritesProvider);
      expect(afterDeleteState.items.map((e) => e.materialId).toList(), [
        mat2Uuid,
        mat3UnavailableUuid,
      ]);
      expect(afterDeleteState.total, 2);

      // 3. Simular que desde otro dispositivo se eliminan todos los favoritos en el servidor
      // (incluso si mat2Uuid había sido confirmado localmente con syncFavoriteAdded)
      notifier.syncFavoriteAdded(
        Favorite(
          id: fav2Uuid,
          materialId: mat2Uuid,
          createdAt: DateTime.utc(2026, 11, 28, 10, 5),
          available: true,
        ),
        summary: mat2Summary,
      );
      serverFavorites.clear();

      // Al refrescar, el servidor devuelve lista vacía y actúa como fuente de verdad
      await notifier.refresh();
      final afterRemoteClear = container.read(favoritesProvider);
      expect(afterRemoteClear.items, isEmpty);
      expect(afterRemoteClear.isEmpty, isTrue);
      expect(afterRemoteClear.total, 0);
      expect(
        container.read(favoriteActionProvider(mat2Uuid)).isFavorite,
        isFalse,
      );
    });

    test('Regresión carrera refresh vs PUT en vuelo: Si el listado empieza a refrescar y mientras espera un PUT confirma un favorito, la respuesta anterior del listado no borra el favorito ni desmarca la tarjeta', () async {
      final refreshCompleter = Completer<ResponseBody>();
      var getCount = 0;

      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            getCount++;
            if (getCount == 1) {
              return refreshCompleter.future;
            }
            return ResponseBody.fromString(
              jsonEncode({
                'items': const <Object>[],
                'page': 1,
                'pageSize': 20,
                'total': 0,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'PUT' &&
              options.path == '/quality/materials/$mat1Uuid/favorite') {
            return ResponseBody.fromString(
              jsonEncode({
                'id': fav1Uuid,
                'materialId': mat1Uuid,
                'createdAt': '2026-11-28T16:00:00Z',
                'available': true,
              }),
              201,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final subFavs = container.listen(favoritesProvider, (_, _) {});
      final subAct1 = container.listen(
        favoriteActionProvider(mat1Uuid),
        (_, _) {},
      );
      addTearDown(() {
        subAct1.close();
        subFavs.close();
      });

      final notifier = container.read(favoritesProvider.notifier);

      // 1. El listado empieza a refrescar (GET /quality/favorites/me queda esperando respuesta)
      final refreshFuture = notifier.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(favoritesProvider).isLoading, isTrue);

      // 2. Mientras el refresh sigue esperando, un PUT confirma el favorito mat1Uuid
      final addedOk = await container
          .read(favoriteActionProvider(mat1Uuid).notifier)
          .addFavorite(summary: mat1Summary);
      expect(addedOk, isTrue);
      expect(
        container.read(favoriteActionProvider(mat1Uuid)).isFavorite,
        isTrue,
      );
      expect(
        container.read(favoritesProvider).containsMaterial(mat1Uuid),
        isTrue,
      );

      // 3. Llega la respuesta anterior del GET /quality/favorites/me (tomada antes del PUT, vacía)
      refreshCompleter.complete(
        ResponseBody.fromString(
          jsonEncode({
            'items': const <Object>[],
            'page': 1,
            'pageSize': 20,
            'total': 0,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await refreshFuture;

      // La respuesta anterior del listado NO borra el favorito confirmado en vuelo ni desmarca la tarjeta
      expect(
        container.read(favoritesProvider).containsMaterial(mat1Uuid),
        isTrue,
      );
      expect(
        container.read(favoriteActionProvider(mat1Uuid)).isFavorite,
        isTrue,
      );
    });

    test('Regresión carrera página 2 vs PUT en vuelo: Si un PUT se confirma mientras la página 2 está en vuelo, su respuesta tardía no quita el favorito del listado ni desmarca la tarjeta', () async {
      final page2Completer = Completer<ResponseBody>();

      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            final page = options.queryParameters['page'] as int? ?? 1;
            final pageSize = options.queryParameters['pageSize'] as int? ?? 1;
            if (page == 1) {
              return ResponseBody.fromString(
                jsonEncode({
                  'items': [
                    {
                      'id': fav1Uuid,
                      'materialId': mat1Uuid,
                      'createdAt': '2026-11-28T16:00:00Z',
                      'available': true,
                    },
                  ],
                  'page': 1,
                  'pageSize': pageSize,
                  'total': 2,
                }),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            if (page == 2) {
              return page2Completer.future;
            }
          }
          if (options.method == 'PUT' &&
              options.path ==
                  '/quality/materials/$mat3UnavailableUuid/favorite') {
            return ResponseBody.fromString(
              jsonEncode({
                'id': fav3Uuid,
                'materialId': mat3UnavailableUuid,
                'createdAt': '2026-11-28T16:10:00Z',
                'available': true,
              }),
              201,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final subFavs = container.listen(favoritesProvider, (_, _) {});
      final subAct3 = container.listen(
        favoriteActionProvider(mat3UnavailableUuid),
        (_, _) {},
      );
      addTearDown(() {
        subAct3.close();
        subFavs.close();
      });

      final notifier = container.read(favoritesProvider.notifier)
        ..registerMaterialSummary(mat1Summary)
        ..registerMaterialSummary(mat2Summary)
        ..registerMaterialSummary(mat3Summary);

      // 1. Cargar página 1 (pageSize: 1, total: 2)
      await notifier.loadFavorites(page: 1, pageSize: 1);
      expect(container.read(favoritesProvider).items.length, 1);
      expect(container.read(favoritesProvider).hasNextPage, isTrue);

      // 2. Iniciar la carga de la página 2 (queda en vuelo)
      final page2Future = notifier.loadNextPage();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(favoritesProvider).isLoadingMore, isTrue);

      // 3. Mientras la página 2 está en vuelo, un PUT confirma un nuevo favorito (mat3UnavailableUuid)
      final addedOk = await container
          .read(favoriteActionProvider(mat3UnavailableUuid).notifier)
          .addFavorite(summary: mat3Summary);
      expect(addedOk, isTrue);
      expect(
        container.read(favoriteActionProvider(mat3UnavailableUuid)).isFavorite,
        isTrue,
      );
      expect(
        container.read(favoritesProvider).containsMaterial(mat3UnavailableUuid),
        isTrue,
      );

      // 4. Llega la respuesta tardía de la página 2 (con mat2Uuid, anterior al PUT de mat3)
      page2Completer.complete(
        ResponseBody.fromString(
          jsonEncode({
            'items': [
              {
                'id': fav2Uuid,
                'materialId': mat2Uuid,
                'createdAt': '2026-11-28T16:05:00Z',
                'available': true,
              },
            ],
            'page': 2,
            'pageSize': 1,
            'total': 2,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await page2Future;

      // La respuesta tardía de la página 2 NO quita el favorito recién confirmado (mat3) ni desmarca su tarjeta
      final stateAfterPage2 = container.read(favoritesProvider);
      expect(stateAfterPage2.containsMaterial(mat3UnavailableUuid), isTrue);
      expect(stateAfterPage2.containsMaterial(mat1Uuid), isTrue);
      expect(stateAfterPage2.containsMaterial(mat2Uuid), isTrue);
      expect(
        container.read(favoriteActionProvider(mat3UnavailableUuid)).isFavorite,
        isTrue,
      );
    });

    test('Regresión lista incompleta al refrescar y detalle público en sesión nueva: Refrescar tras cargar página 2 conserva marcado el material mientras la lista siga incompleta, y consulta GET /materials/:id para favoritos guardados desde otro dispositivo', () async {
      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            final page = options.queryParameters['page'] as int? ?? 1;
            final pageSize = options.queryParameters['pageSize'] as int? ?? 1;
            if (page == 1) {
              return ResponseBody.fromString(
                jsonEncode({
                  'items': [
                    {
                      'id': fav1Uuid,
                      'materialId': mat1Uuid,
                      'createdAt': '2026-11-28T17:00:00Z',
                      'available': true,
                    },
                  ],
                  'page': 1,
                  'pageSize': pageSize,
                  'total': 2,
                }),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            if (page == 2) {
              return ResponseBody.fromString(
                jsonEncode({
                  'items': [
                    {
                      'id': fav2Uuid,
                      'materialId': mat2Uuid,
                      'createdAt': '2026-11-28T17:05:00Z',
                      'available': true,
                    },
                  ],
                  'page': 2,
                  'pageSize': pageSize,
                  'total': 2,
                }),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
          }

          // Endpoint de detalle público GET /materials/:id para enriquecer favoritos de otro dispositivo
          if (options.method == 'GET' &&
              options.path == '/materials/$mat1Uuid') {
            return ResponseBody.fromString(
              jsonEncode({
                'id': mat1Uuid,
                'title': 'Guía de Arquitectura de Computadores',
                'description': 'Detalle público consultado.',
                'authorName': 'Prof. Martín Soto',
                'subjectId': '33333333-3333-4333-8333-333333333333',
                'subjectName': 'Arquitectura de Computadores',
                'careerName': 'Ingeniería Civil Informática',
                'materialType': 'DOCUMENT',
                'academicYear': 2025,
                'status': 'PUBLISHED',
                'verified': true,
                'createdAt': '2026-11-25T10:00:00Z',
                'currentVersion': {
                  'id': '22222222-2222-4222-8222-222222222222',
                  'versionNumber': 1,
                  'originalFilename': 'guia_arquitectura.pdf',
                  'mimeType': 'application/pdf',
                  'fileSize': '2048',
                  'createdAt': '2026-11-25T10:00:00Z',
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }

          if (options.method == 'GET' &&
              options.path == '/materials/$mat2Uuid') {
            return ResponseBody.fromString(
              jsonEncode({
                'id': mat2Uuid,
                'title': 'Laboratorio de Bases de Datos Relacionales',
                'description': 'Detalle público consultado.',
                'authorName': 'Prof. Elena Vidal',
                'subjectId': '33333333-3333-4333-8333-333333333333',
                'subjectName': 'Bases de Datos',
                'careerName': 'Ingeniería Civil Informática',
                'materialType': 'DOCUMENT',
                'academicYear': 2025,
                'status': 'PUBLISHED',
                'verified': true,
                'createdAt': '2026-11-25T11:00:00Z',
                'currentVersion': {
                  'id': '22222222-2222-4222-8222-222222222223',
                  'versionNumber': 1,
                  'originalFilename': 'lab_bd.pdf',
                  'mimeType': 'application/pdf',
                  'fileSize': '4096',
                  'createdAt': '2026-11-25T11:00:00Z',
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }

          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      // En una sesión nueva (sin llamar a registerMaterialSummary previamente)
      final container = await createSessionContainer(adapter);
      final subFavs = container.listen(favoritesProvider, (_, _) {});
      final subAct1 = container.listen(
        favoriteActionProvider(mat1Uuid),
        (_, _) {},
      );
      final subAct2 = container.listen(
        favoriteActionProvider(mat2Uuid),
        (_, _) {},
      );
      addTearDown(() {
        subAct1.close();
        subAct2.close();
        subFavs.close();
      });

      final notifier = container.read(favoritesProvider.notifier);

      // 1. Cargar página 1 (pageSize: 1, total: 2) -> consulta GET /materials/:id y obtiene el título real
      await notifier.loadFavorites(page: 1, pageSize: 1);
      await notifier.detailEnrichmentDone;
      final page1Item = container.read(favoritesProvider).items.single;
      expect(page1Item.materialId, mat1Uuid);
      expect(page1Item.title, 'Guía de Arquitectura de Computadores');
      expect(page1Item.subjectName, 'Arquitectura de Computadores');
      expect(
        container.read(favoriteActionProvider(mat1Uuid)).isFavorite,
        isTrue,
      );

      // 2. Cargar página 2 -> mat2Uuid queda confirmado y enriquecido con su detalle público
      await notifier.loadNextPage();
      await notifier.detailEnrichmentDone;
      expect(container.read(favoritesProvider).items.length, 2);
      final page2Item = container.read(favoritesProvider).items.last;
      expect(page2Item.materialId, mat2Uuid);
      expect(page2Item.title, 'Laboratorio de Bases de Datos Relacionales');
      expect(
        container.read(favoriteActionProvider(mat2Uuid)).isFavorite,
        isTrue,
      );

      // 3. Refrescar (recarga solo la página 1, quedando la lista incompleta con pageSize: 1 y total: 2):
      // mat2Uuid sigue guardado en el servidor (en página 2) y NO debe desmarcarse por no estar en la página 1
      await notifier.refresh();
      final afterRefreshState = container.read(favoritesProvider);
      expect(afterRefreshState.items.length, 1);
      expect(afterRefreshState.hasNextPage, isTrue);
      expect(
        container.read(favoriteActionProvider(mat2Uuid)).isFavorite,
        isTrue,
        reason: 'Mientras la lista siga incompleta tras refrescar página 1, debe conservar el último estado confirmado de mat2Uuid',
      );
    });

    test('Regresión detalle lento y 404: el listado se muestra sin esperar los detalles y un 404 marca sólo esa tarjeta como no disponible', () async {
      final slowDetail = Completer<ResponseBody>();
      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            return ResponseBody.fromString(
              jsonEncode({
                'items': [
                  {
                    'id': fav1Uuid,
                    'materialId': mat1Uuid,
                    'createdAt': '2026-11-28T18:00:00Z',
                    'available': true,
                  },
                  {
                    'id': fav2Uuid,
                    'materialId': mat2Uuid,
                    'createdAt': '2026-11-28T18:05:00Z',
                    'available': true,
                  },
                ],
                'page': 1,
                'pageSize': 20,
                'total': 2,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          // Detalle lento: queda en vuelo hasta completar el Completer.
          if (options.method == 'GET' &&
              options.path == '/materials/$mat1Uuid') {
            return slowDetail.future;
          }
          // Detalle eliminado o no público.
          if (options.method == 'GET' &&
              options.path == '/materials/$mat2Uuid') {
            return ResponseBody.fromString(
              jsonEncode({
                'statusCode': 404,
                'message': 'Material no encontrado',
              }),
              404,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final sub = container.listen(favoritesProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(favoritesProvider.notifier);

      // 1. El listado se publica aunque el detalle de mat1 siga en vuelo.
      await notifier.loadFavorites();
      final loaded = container.read(favoritesProvider);
      expect(loaded.status, FavoritesStatus.data);
      expect(loaded.isLoading, isFalse);
      expect(loaded.items.map((i) => i.materialId), [mat1Uuid, mat2Uuid]);
      expect(loaded.items.first.title, 'Material guardado');

      // 2. El 404 de mat2 se refleja en su tarjeta sin esperar a mat1.
      for (var i = 0; i < 50; i++) {
        final current = container
            .read(favoritesProvider)
            .items
            .firstWhere((item) => item.materialId == mat2Uuid);
        if (!current.available) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final after404 = container.read(favoritesProvider);
      final item2 = after404.items.firstWhere((i) => i.materialId == mat2Uuid);
      expect(item2.available, isFalse);
      expect(item2.title, 'Material no disponible');
      final item1Pending = after404.items.firstWhere(
        (i) => i.materialId == mat1Uuid,
      );
      expect(item1Pending.available, isTrue);

      // 3. Al llegar el detalle lento, sólo se actualiza la tarjeta de mat1.
      slowDetail.complete(
        ResponseBody.fromString(
          jsonEncode({
            'id': mat1Uuid,
            'title': 'Guía de Arquitectura de Computadores',
            'description': 'Detalle público consultado.',
            'subjectId': '33333333-3333-4333-8333-333333333333',
            'subjectName': 'Arquitectura de Computadores',
            'careerName': 'Ingeniería Civil Informática',
            'materialType': 'DOCUMENT',
            'academicYear': 2025,
            'status': 'PUBLISHED',
            'verified': true,
            'createdAt': '2026-11-25T10:00:00Z',
            'currentVersion': null,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await notifier.detailEnrichmentDone;

      final finalState = container.read(favoritesProvider);
      final item1 = finalState.items.firstWhere(
        (i) => i.materialId == mat1Uuid,
      );
      expect(item1.title, 'Guía de Arquitectura de Computadores');
      expect(item1.available, isTrue);
      final item2Final = finalState.items.firstWhere(
        (i) => i.materialId == mat2Uuid,
      );
      expect(item2Final.available, isFalse);
    });

    test('Regresión recuperación tras 404 al refrescar: si Quality sigue devolviendo available: true y el detalle deja de dar 404, la tarjeta se recupera al refrescar', () async {
      var mat2NotFound = true;
      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            return ResponseBody.fromString(
              jsonEncode({
                'items': [
                  {
                    'id': fav2Uuid,
                    'materialId': mat2Uuid,
                    'createdAt': '2026-11-28T18:05:00Z',
                    'available': true,
                  },
                ],
                'page': 1,
                'pageSize': 20,
                'total': 1,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'GET' &&
              options.path == '/materials/$mat2Uuid') {
            if (mat2NotFound) {
              return ResponseBody.fromString(
                jsonEncode({
                  'statusCode': 404,
                  'message': 'Material no encontrado',
                }),
                404,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString(
              jsonEncode({
                'id': mat2Uuid,
                'title': 'Laboratorio de Bases de Datos Recuperado',
                'description': 'Material republicado.',
                'subjectId': '33333333-3333-4333-8333-333333333333',
                'subjectName': 'Bases de Datos',
                'careerName': 'Ingeniería Civil Informática',
                'materialType': 'DOCUMENT',
                'academicYear': 2025,
                'status': 'PUBLISHED',
                'verified': true,
                'createdAt': '2026-11-25T11:00:00Z',
                'currentVersion': null,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final sub = container.listen(favoritesProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(favoritesProvider.notifier);

      // 1. Primera carga: detalle da 404 y la tarjeta queda marcada como no disponible.
      await notifier.loadFavorites();
      await notifier.detailEnrichmentDone;
      final initialItem = container.read(favoritesProvider).items.single;
      expect(initialItem.available, isFalse);
      expect(initialItem.title, 'Material no disponible');

      // 2. El material vuelve a estar disponible en GET /materials/:id y el usuario refresca.
      mat2NotFound = false;
      await notifier.refresh();
      await notifier.detailEnrichmentDone;

      final recoveredItem = container.read(favoritesProvider).items.single;
      expect(recoveredItem.available, isTrue);
      expect(recoveredItem.title, 'Laboratorio de Bases de Datos Recuperado');
      expect(recoveredItem.subjectName, 'Bases de Datos');
    });

    test('Regresión recuperación tras 404 al refrescar: si Quality sigue devolviendo available: true y el detalle deja de dar 404, la tarjeta se recupera al refrescar', () async {
      var mat2NotFound = true;
      final adapter = _FavoritesListGatewayAdapter()
        ..handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/favorites/me') {
            return ResponseBody.fromString(
              jsonEncode({
                'items': [
                  {
                    'id': fav2Uuid,
                    'materialId': mat2Uuid,
                    'createdAt': '2026-11-28T18:05:00Z',
                    'available': true,
                  },
                ],
                'page': 1,
                'pageSize': 20,
                'total': 1,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'GET' &&
              options.path == '/materials/$mat2Uuid') {
            if (mat2NotFound) {
              return ResponseBody.fromString(
                jsonEncode({
                  'statusCode': 404,
                  'message': 'Material no encontrado',
                }),
                404,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString(
              jsonEncode({
                'id': mat2Uuid,
                'title': 'Laboratorio de Bases de Datos Recuperado',
                'description': 'Material republicado.',
                'subjectId': '33333333-3333-4333-8333-333333333333',
                'subjectName': 'Bases de Datos',
                'careerName': 'Ingeniería Civil Informática',
                'materialType': 'DOCUMENT',
                'academicYear': 2025,
                'status': 'PUBLISHED',
                'verified': true,
                'createdAt': '2026-11-25T11:00:00Z',
                'currentVersion': null,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          throw StateError(
            'Petición inesperada: ${options.method} ${options.path}',
          );
        };

      final container = await createSessionContainer(adapter);
      final sub = container.listen(favoritesProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(favoritesProvider.notifier);

      // 1. Primera carga: detalle da 404 y la tarjeta queda marcada como no disponible.
      await notifier.loadFavorites();
      await notifier.detailEnrichmentDone;
      final initialItem = container.read(favoritesProvider).items.single;
      expect(initialItem.available, isFalse);
      expect(initialItem.title, 'Material no disponible');

      // 2. El material vuelve a estar disponible en GET /materials/:id y el usuario refresca.
      mat2NotFound = false;
      await notifier.refresh();
      await notifier.detailEnrichmentDone;

      final recoveredItem = container.read(favoritesProvider).items.single;
      expect(recoveredItem.available, isTrue);
      expect(recoveredItem.title, 'Laboratorio de Bases de Datos Recuperado');
      expect(recoveredItem.subjectName, 'Bases de Datos');
    });
  });
}
