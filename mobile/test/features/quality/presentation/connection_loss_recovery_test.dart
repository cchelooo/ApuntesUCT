import 'dart:async';
import 'dart:convert';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/auth_session.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/session/session_storage.dart';
import 'package:apuntesuct_mobile/core/theme/app_theme.dart';
import 'package:apuntesuct_mobile/core/widgets/error_state.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/materials_discovery_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_discovery_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_summary_card.dart';
import 'package:apuntesuct_mobile/features/quality/quality.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/auth_session_fixture.dart';

/// Adaptador HTTP de Gateway que simula pérdida de conectividad (`connectionError`,
/// `connectionTimeout`, `receiveTimeout`) tanto cuando el cambio queda SIN aplicar
/// en el servidor al cortarse la conexión como cuando se alcanzó a aplicar antes del corte,
/// verificando ausencia de confirmaciones falsas y de duplicados (Issue #431 — S3-M44).
class _ResilientGatewayNetworkAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Map<String, Map<String, dynamic>> serverFavorites = {};
  final Map<String, Map<String, dynamic>> serverReportsByIdempotencyKey = {};
  final List<Map<String, dynamic>> serverReports = [];

  DioExceptionType? nextNetworkFailure;

  /// Si es `true`, el servidor procesa y persiste la mutación (`PUT`/`DELETE` favorito o `POST` reporte)
  /// antes de que la conexión se corte con `receiveTimeout`.
  /// Si es `false` (por defecto), el servidor recibe la solicitud pero la conexión se corta
  /// y el cambio queda SIN aplicar en el servidor.
  bool applyServerMutationBeforeTimeout = false;

  static const String userUuid = '00000000-0000-4000-8000-000000000092';
  static const String uniUuid = '11111111-1111-4111-8111-111111111111';
  static const String careerUuid = '22222222-2222-4222-8222-222222222222';
  static const String subjectUuid = '33333333-3333-4333-8333-333333333333';
  static const String professorUuid = '44444444-4444-4444-8444-444444444444';
  static const String matUuid = 'aaaaaaaa-1111-4111-8111-111111111111';
  static const String matPage2Uuid = 'bbbbbbbb-2222-4222-8222-222222222222';
  static const String favUuid = 'f0000001-1111-4111-8111-111111111111';
  static const String favPage2Uuid = 'f0000002-2222-4222-8222-222222222222';
  static const String reportUuid = '88888888-7777-4666-8555-444444444444';
  static const String olderOpenReportUuid =
      '77777777-6666-4555-8444-333333333333';

  ResponseBody _json(Object? body, int status) => ResponseBody.fromString(
    body != null ? jsonEncode(body) : '',
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  void _throwConfiguredFailure(RequestOptions options) {
    final failure = nextNetworkFailure!;
    switch (failure) {
      case DioExceptionType.connectionError:
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Network unreachable / Connection lost',
        );
      case DioExceptionType.connectionTimeout:
        throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 10),
          requestOptions: options,
        );
      case DioExceptionType.receiveTimeout:
        throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 10),
          requestOptions: options,
        );
      default:
        throw DioException(
          requestOptions: options,
          type: failure,
        );
    }
  }

  Map<String, dynamic> _upsertServerFavorite(String materialId) {
    final dto = {
      'id': materialId == matPage2Uuid ? favPage2Uuid : favUuid,
      'materialId': materialId,
      'createdAt': '2026-11-28T15:00:00Z',
      'available': true,
    };
    serverFavorites[materialId] = dto;
    return dto;
  }

  Map<String, dynamic> _createOrReplayServerReport(RequestOptions options) {
    final idempotencyKey =
        options.headers['Idempotency-Key']?.toString() ?? 'no-key';
    final existing = serverReportsByIdempotencyKey[idempotencyKey];
    if (existing != null) {
      return existing;
    }
    final data = options.data is Map<String, dynamic>
        ? options.data as Map<String, dynamic>
        : jsonDecode(options.data.toString()) as Map<String, dynamic>;
    final dto = {
      'id': reportUuid,
      'materialId': matUuid,
      'userId': userUuid,
      'reason': data['reason'] ?? 'BROKEN_RESOURCE',
      'details': data['details'],
      'status': 'OPEN',
      'resolutionNote': null,
      'createdAt': '2026-11-28T15:05:00Z',
      'updatedAt': '2026-11-28T15:05:00Z',
    };
    serverReportsByIdempotencyKey[idempotencyKey] = dto;
    serverReports.add(dto);
    return dto;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    final favMatch = RegExp(
      r'^/quality/materials/([0-9a-fA-F-]+)/favorite$',
    ).firstMatch(options.path);
    final reportMatch = RegExp(
      r'^/quality/materials/([0-9a-fA-F-]+)/reports$',
    ).firstMatch(options.path);

    if (nextNetworkFailure != null) {
      if (applyServerMutationBeforeTimeout &&
          nextNetworkFailure == DioExceptionType.receiveTimeout) {
        if (options.method == 'PUT' && favMatch != null) {
          _upsertServerFavorite(favMatch.group(1)!);
        } else if (options.method == 'DELETE' && favMatch != null) {
          serverFavorites.remove(favMatch.group(1)!);
        } else if (options.method == 'POST' && reportMatch != null) {
          _createOrReplayServerReport(options);
        }
      }
      _throwConfiguredFailure(options);
    }

    // 1. GET /materials
    if (options.method == 'GET' && options.path == '/materials') {
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 5;
      return _json({
        'items': [
          {
            'id': matUuid,
            'title': 'Arquitectura de Computadores',
            'description': 'Apunte oficial de cátedra.',
            'authorName': 'Prof. Carlos Gómez',
            'universityId': uniUuid,
            'universityName': 'Universidad Católica de Temuco',
            'careerId': careerUuid,
            'careerName': 'Ingeniería Civil Informática',
            'subjectId': subjectUuid,
            'subjectName': 'Arquitectura de Sistemas',
            'professorId': professorUuid,
            'professor': 'Prof. Carlos Gómez',
            'fileType': 'PDF',
            'academicYear': 2025,
            'materialType': 'DOCUMENT',
            'status': 'PUBLISHED',
            'verified': true,
            'downloadCount': 9,
            'rating': 4.7,
            'createdAt': '2026-11-25T10:00:00Z',
          },
        ],
        'page': page,
        'pageSize': pageSize,
        'total': 1,
      }, 200);
    }

    // 2. GET /search
    if (options.method == 'GET' && options.path == '/search') {
      final q = options.queryParameters['q'] as String?;
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 5;
      return _json({
        'query': q,
        'page': page,
        'pageSize': pageSize,
        'total': 1,
        'results': [
          {
            'id': matUuid,
            'title': 'Arquitectura de Computadores',
            'description': 'Apunte oficial de cátedra.',
            'materialType': 'DOCUMENT',
            'academicYear': 2025,
            'verified': true,
            'subjectId': subjectUuid,
            'careerId': careerUuid,
            'universityId': uniUuid,
            'professorId': professorUuid,
            'subjectName': 'Arquitectura de Sistemas',
            'careerName': 'Ingeniería Civil Informática',
            'universityName': 'Universidad Católica de Temuco',
            'createdAt': '2026-11-25T10:00:00Z',
            'updatedAt': '2026-11-25T10:00:00Z',
          },
        ],
        'context': const <Object>[],
      }, 200);
    }

    // 3. GET /quality/favorites/me (respeta paginación real)
    if (options.method == 'GET' && options.path == '/quality/favorites/me') {
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 20;
      final allItems = serverFavorites.values.toList();
      final start = (page - 1) * pageSize;
      final end = (start + pageSize) > allItems.length
          ? allItems.length
          : (start + pageSize);
      final slice = start < allItems.length
          ? allItems.sublist(start, end)
          : const <Map<String, dynamic>>[];

      return _json({
        'items': slice,
        'page': page,
        'pageSize': pageSize,
        'total': allItems.length,
      }, 200);
    }

    // 4. PUT /quality/materials/:id/favorite
    if (options.method == 'PUT' && favMatch != null) {
      final dto = _upsertServerFavorite(favMatch.group(1)!);
      return _json(dto, 201);
    }

    // 5. DELETE /quality/materials/:id/favorite
    if (options.method == 'DELETE' && favMatch != null) {
      serverFavorites.remove(favMatch.group(1)!);
      return _json(null, 204);
    }

    // 6. GET /quality/reports/me
    if (options.method == 'GET' && options.path == '/quality/reports/me') {
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 20;
      return _json({
        'items': serverReports,
        'page': page,
        'pageSize': pageSize,
        'total': serverReports.length,
      }, 200);
    }

    // 7. POST /quality/materials/:id/reports
    if (options.method == 'POST' && reportMatch != null) {
      final materialId = reportMatch.group(1)!;
      final idempotencyKey =
          options.headers['Idempotency-Key']?.toString() ?? 'no-key';

      // Si esta misma Idempotency-Key ya fue procesada en el servidor, hace replay idempotente (200 OK)
      if (serverReportsByIdempotencyKey.containsKey(idempotencyKey)) {
        return _json(serverReportsByIdempotencyKey[idempotencyKey], 200);
      }

      // Si ya existía un reporte abierto previo con otra clave para este material, rechaza con 409 REPORT_ALREADY_OPEN
      final hasOtherOpenReport = serverReports.any(
        (r) =>
            r['materialId'] == materialId &&
            (r['status'] == 'OPEN' || r['status'] == 'IN_REVIEW'),
      );
      if (hasOtherOpenReport) {
        return _json({
          'statusCode': 409,
          'code': 'REPORT_ALREADY_OPEN',
          'message': 'Ya tienes un reporte abierto para este material.',
        }, 409);
      }

      final dto = _createOrReplayServerReport(options);
      return _json(dto, 201);
    }

    throw StateError('Ruta no esperada: ${options.method} ${options.path}');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<ProviderContainer> createAuthenticatedContainer(
    _ResilientGatewayNetworkAdapter adapter,
  ) async {
    final storage = MemorySessionStorage();
    final sessionController = SessionController(storage);
    final gen = sessionController.beginLogin();
    await sessionController.accept(
      AuthSession.fromLogin(
        loginFixture(
          id: _ResilientGatewayNetworkAdapter.userUuid,
          email: 'estudiante@alu.uct.cl',
        ),
        DateTime.now().toUtc(),
      ),
      gen,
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

  const sampleSummary = MaterialSummary(
    id: _ResilientGatewayNetworkAdapter.matUuid,
    title: 'Arquitectura de Computadores',
    subjectName: 'Arquitectura de Sistemas',
    careerName: 'Ingeniería Civil Informática',
    authorName: 'Prof. Carlos Gómez',
    academicYear: 2025,
    materialType: 'DOCUMENT',
    status: 'PUBLISHED',
    verified: true,
  );

  group('Issue #431: Pérdida de conexión y recuperación de las operaciones (S3-M44)', () {
    testWidgets(
      'Criterio 1, 2 y 4 en Búsqueda: La pérdida de red muestra ErrorState comprensible sin datos de prueba y permite reintentar al recuperar conexión',
      (WidgetTester tester) async {
        final adapter = _ResilientGatewayNetworkAdapter()
          ..nextNetworkFailure = DioExceptionType.connectionError;
        final container = await createAuthenticatedContainer(adapter);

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

        // 1. Pérdida de red en carga inicial -> muestra ErrorState comprensible sin cerrar la app ni simular datos
        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.byType(MaterialSummaryCard), findsNothing);
        expect(container.read(discoveryMaterialsProvider).items, isEmpty);

        // 2. También durante una búsqueda activa con filtro/texto y caída por timeout
        adapter.nextNetworkFailure = DioExceptionType.receiveTimeout;
        unawaited(
          container
              .read(discoveryMaterialsProvider.notifier)
              .setQuery('arquitectura'),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.byType(MaterialSummaryCard), findsNothing);
        expect(container.read(discoveryMaterialsProvider).items, isEmpty);

        // 3. Recuperar la conexión y pulsar "Reintentar" vuelve a consultar Search con la búsqueda activa
        adapter.nextNetworkFailure = null;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorState), findsNothing);
        expect(find.byType(MaterialSummaryCard), findsOneWidget);
        expect(find.text('Arquitectura de Computadores'), findsOneWidget);
        expect(adapter.requests.last.path, '/search');
        expect(adapter.requests.last.queryParameters['q'], 'arquitectura');

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Criterio 1, 2 y 4 en Listado de Favoritos: La pérdida de red muestra ErrorState sin activar fixtures de demostración y se recupera al reintentar',
      (WidgetTester tester) async {
        final adapter = _ResilientGatewayNetworkAdapter();
        adapter.serverFavorites[_ResilientGatewayNetworkAdapter.matUuid] = {
          'id': _ResilientGatewayNetworkAdapter.favUuid,
          'materialId': _ResilientGatewayNetworkAdapter.matUuid,
          'createdAt': '2026-11-28T15:00:00Z',
          'available': true,
        };
        adapter.nextNetworkFailure = DioExceptionType.connectionError;

        final container = await createAuthenticatedContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.claro,
              home: const FavoritesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Pérdida de red en GET /quality/favorites/me -> muestra ErrorState sin sustituir por FavoritesFixtures
        final failedState = container.read(favoritesProvider);
        expect(failedState.hasError, isTrue);
        expect(failedState.isPreparationMode, isFalse);
        expect(failedState.items, isEmpty);
        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.byType(FavoriteCard), findsNothing);

        // 2. Recuperar conexión y pulsar "Reintentar" carga el favorito real del servidor
        adapter.nextNetworkFailure = null;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorState), findsNothing);
        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(container.read(favoritesProvider).items.length, 1);

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Criterio 1 y 2 en Paginación de Favoritos: Si se corta la red al pulsar "Cargar más favoritos", conserva la primera página, muestra el error junto al botón y permite reintentar esa página',
      (WidgetTester tester) async {
        final adapter = _ResilientGatewayNetworkAdapter();
        adapter.serverFavorites[_ResilientGatewayNetworkAdapter.matUuid] = {
          'id': _ResilientGatewayNetworkAdapter.favUuid,
          'materialId': _ResilientGatewayNetworkAdapter.matUuid,
          'createdAt': '2026-11-28T15:00:00Z',
          'available': true,
        };
        adapter
            .serverFavorites[_ResilientGatewayNetworkAdapter.matPage2Uuid] = {
          'id': _ResilientGatewayNetworkAdapter.favPage2Uuid,
          'materialId': _ResilientGatewayNetworkAdapter.matPage2Uuid,
          'createdAt': '2026-11-28T15:05:00Z',
          'available': true,
        };

        final container = await createAuthenticatedContainer(adapter);
        container
            .read(favoritesProvider.notifier)
            .registerMaterialSummary(sampleSummary);
        container
            .read(favoritesProvider.notifier)
            .registerMaterialSummary(
              const MaterialSummary(
                id: _ResilientGatewayNetworkAdapter.matPage2Uuid,
                title: 'Sistemas Distribuidos Avanzados',
                subjectName: 'Sistemas Distribuidos',
                careerName: 'Ingeniería Civil Informática',
                authorName: 'Prof. Elena Vidal',
                academicYear: 2025,
                materialType: 'DOCUMENT',
                status: 'PUBLISHED',
              ),
            );

        // Cargar primera página con pageSize = 1 (total = 2)
        unawaited(
          container
              .read(favoritesProvider.notifier)
              .loadFavorites(page: 1, pageSize: 1),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.claro,
              home: const FavoritesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(find.text('Arquitectura de Computadores'), findsOneWidget);
        expect(find.text('Cargar más favoritos'), findsOneWidget);

        // 1. Se corta la red al pulsar "Cargar más favoritos" (página 2)
        adapter.nextNetworkFailure = DioExceptionType.connectionError;
        await tester.tap(find.text('Cargar más favoritos'));
        await tester.pumpAndSettle();

        // Conserva la primera página y muestra el mensaje de error junto al botón "Cargar más favoritos"
        final stateAfterPage2Error = container.read(favoritesProvider);
        expect(stateAfterPage2Error.items.length, 1);
        expect(stateAfterPage2Error.errorMessage, isNotNull);
        expect(find.byType(FavoriteCard), findsOneWidget);
        expect(
          find.byKey(const ValueKey('favorites-load-more-error')),
          findsOneWidget,
        );
        expect(
          find.text(stateAfterPage2Error.errorMessage!),
          findsOneWidget,
        );
        expect(find.text('Cargar más favoritos'), findsOneWidget);

        // 2. Se recupera la conexión y el usuario vuelve a pulsar "Cargar más favoritos" para reintentar la página 2
        adapter.nextNetworkFailure = null;
        await tester.tap(find.text('Cargar más favoritos'));
        await tester.pumpAndSettle();

        // El error desaparece y se muestran ambas páginas (2 favoritos)
        expect(
          find.byKey(const ValueKey('favorites-load-more-error')),
          findsNothing,
        );
        expect(find.byType(FavoriteCard), findsNWidgets(2));
        expect(find.text('Arquitectura de Computadores'), findsOneWidget);
        expect(
          find.text('Sistemas Distribuidos Avanzados'),
          findsOneWidget,
        );

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );

    test(
      'Criterio 2, 3 y 4 en Acciones de Favoritos: Cuando el servidor recibe la solicitud, se corta la conexión y el cambio queda SIN aplicar (incluso con el favorito en página 2), repite PUT/DELETE idempotente sin confirmaciones falsas ni duplicados',
      () async {
        final adapter = _ResilientGatewayNetworkAdapter();
        final container = await createAuthenticatedContainer(adapter);
        final actionSub1 = container.listen(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
          (_, _) {},
        );
        final actionSub2 = container.listen(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matPage2Uuid),
          (_, _) {},
        );
        final listSub = container.listen(favoritesProvider, (_, _) {});
        addTearDown(() {
          actionSub1.close();
          actionSub2.close();
          listSub.close();
        });

        final notifierMat1 = container.read(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid)
              .notifier,
        );
        final notifierMat2 = container.read(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matPage2Uuid)
              .notifier,
        );

        // 1. El servidor recibe el PUT de matUuid pero se corta la conexión (receiveTimeout) y el cambio queda SIN aplicar
        adapter.nextNetworkFailure = DioExceptionType.receiveTimeout;
        adapter.applyServerMutationBeforeTimeout = false;

        final firstAdd = await notifierMat1.addFavorite(summary: sampleSummary);
        expect(firstAdd, isFalse);
        expect(adapter.serverFavorites.containsKey(_ResilientGatewayNetworkAdapter.matUuid), isFalse);
        expect(
          container
              .read(
                favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
              )
              .isFavorite,
          isFalse,
        );

        // Al recuperar la conexión y reintentar, repite el PUT idempotente y lo aplica una sola vez
        adapter.nextNetworkFailure = null;
        final retryAdd = await notifierMat1.retry();
        expect(retryAdd, isTrue);
        expect(adapter.serverFavorites.length, 1);

        // Agregamos también matPage2Uuid para que quede en la página 2 (con pageSize = 1)
        expect(await notifierMat2.addFavorite(), isTrue);
        expect(adapter.serverFavorites.length, 2);

        await container
            .read(favoritesProvider.notifier)
            .loadFavorites(page: 1, pageSize: 1);
        await container.read(favoritesProvider.notifier).loadNextPage();
        expect(container.read(favoritesProvider).items.length, 2);

        // 2. El usuario intenta eliminar el favorito de la página 2 (matPage2Uuid),
        // el servidor recibe la solicitud pero la conexión se corta con receiveTimeout y el DELETE queda SIN aplicar
        adapter.nextNetworkFailure = DioExceptionType.receiveTimeout;
        adapter.applyServerMutationBeforeTimeout = false;

        final failedDeletePage2 = await notifierMat2.removeFavorite();
        expect(failedDeletePage2, isFalse);
        expect(
          adapter.serverFavorites.containsKey(
            _ResilientGatewayNetworkAdapter.matPage2Uuid,
          ),
          isTrue,
          reason: 'El cambio quedó sin aplicar en el servidor tras el corte',
        );
        expect(
          container
              .read(
                favoriteActionProvider(
                  _ResilientGatewayNetworkAdapter.matPage2Uuid,
                ),
              )
              .isFavorite,
          isTrue,
        );

        // 3. Al recuperar la conexión y reintentar, NO lo da falsamente por eliminado por no estar en la página 1,
        // sino que repite el DELETE idempotente y efectivamente lo elimina del servidor
        adapter.nextNetworkFailure = null;
        final retryDeletePage2 = await notifierMat2.retry();
        expect(retryDeletePage2, isTrue);

        final deletePage2Requests = adapter.requests
            .where(
              (r) =>
                  r.method == 'DELETE' &&
                  r.path.contains(_ResilientGatewayNetworkAdapter.matPage2Uuid),
            )
            .toList();
        expect(
          deletePage2Requests.length,
          2,
          reason: 'Debe repetir el DELETE idempotente tras el timeout sin aplicar',
        );
        expect(
          adapter.serverFavorites.containsKey(
            _ResilientGatewayNetworkAdapter.matPage2Uuid,
          ),
          isFalse,
        );
        expect(
          container
              .read(
                favoriteActionProvider(
                  _ResilientGatewayNetworkAdapter.matPage2Uuid,
                ),
              )
              .isFavorite,
          isFalse,
        );
      },
    );

    test(
      'Criterio 3 y 4 en Reportes: Si el POST falla por timeout sin aplicarse y ya existía un reporte abierto previo, reintentar con la misma Idempotency-Key NO muestra el reporte anterior como recién enviado',
      () async {
        final adapter = _ResilientGatewayNetworkAdapter();
        // Ya existía un reporte abierto anterior en el servidor para este material
        adapter.serverReports.add({
          'id': _ResilientGatewayNetworkAdapter.olderOpenReportUuid,
          'materialId': _ResilientGatewayNetworkAdapter.matUuid,
          'userId': _ResilientGatewayNetworkAdapter.userUuid,
          'reason': 'COPYRIGHT',
          'details': 'Reporte abierto anterior.',
          'status': 'OPEN',
          'resolutionNote': null,
          'createdAt': '2026-11-20T10:00:00Z',
          'updatedAt': '2026-11-20T10:00:00Z',
        });

        final container = await createAuthenticatedContainer(adapter);
        final sub = container.listen(
          materialReportProvider(_ResilientGatewayNetworkAdapter.matUuid),
          (_, _) {},
        );
        addTearDown(sub.close);

        final notifier = container.read(
          materialReportProvider(_ResilientGatewayNetworkAdapter.matUuid)
              .notifier,
        );

        // 1. El servidor recibe el nuevo POST pero se corta la conexión (receiveTimeout) y el cambio queda SIN aplicar
        adapter.nextNetworkFailure = DioExceptionType.receiveTimeout;
        adapter.applyServerMutationBeforeTimeout = false;

        final firstAttempt = await notifier.submit(
          materialId: _ResilientGatewayNetworkAdapter.matUuid,
          motive: ReportMotive.brokenResource,
          details: 'Nuevo intento interrumpido por corte de red.',
        );
        expect(firstAttempt, isNull);
        expect(
          container
              .read(
                materialReportProvider(_ResilientGatewayNetworkAdapter.matUuid),
              )
              .isSuccess,
          isFalse,
        );

        // 2. Se recupera la conexión y el usuario reintenta:
        // Mobile repite el POST con su misma Idempotency-Key (NO consulta GET /quality/reports/me
        // para adoptar el reporte anterior como si fuera el recién enviado) y expone el 409 real del servidor
        adapter.nextNetworkFailure = null;
        final secondAttempt = await notifier.submit(
          materialId: _ResilientGatewayNetworkAdapter.matUuid,
          motive: ReportMotive.brokenResource,
          details: 'Nuevo intento interrumpido por corte de red.',
        );
        expect(secondAttempt, isNull);

        final postRequests = adapter.requests
            .where((r) => r.method == 'POST' && r.path.endsWith('/reports'))
            .toList();
        expect(postRequests.length, 2);
        expect(
          postRequests[1].headers['Idempotency-Key'],
          equals(postRequests[0].headers['Idempotency-Key']),
        );

        final stateAfterRetry = container.read(
          materialReportProvider(_ResilientGatewayNetworkAdapter.matUuid),
        );
        expect(
          stateAfterRetry.isSuccess,
          isFalse,
          reason:
              'No debe confirmar falsamente el reporte abierto anterior como si fuera el recién enviado',
        );
        expect(stateAfterRetry.statusCode, 409);
        expect(stateAfterRetry.errorCode, 'REPORT_ALREADY_OPEN');
      },
    );

    testWidgets(
      'Criterio 1, 2, 3 y 4 en Reportes UI: Ante timeout repite el POST con la misma Idempotency-Key tanto si el cambio quedó sin aplicar como si se aplicó antes del corte, sin duplicar reportes',
      (WidgetTester tester) async {
        final adapter = _ResilientGatewayNetworkAdapter()
          ..nextNetworkFailure = DioExceptionType.receiveTimeout
          ..applyServerMutationBeforeTimeout = false;

        final container = await createAuthenticatedContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.claro,
              home: Scaffold(
                body: MaterialDetailScreen(
                  detail: MaterialDetail(summary: sampleSummary),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Abrir hoja de reporte desde MaterialDetailScreen
        final reportBtn = find.byKey(
          const ValueKey(
            'report-material-detail-${_ResilientGatewayNetworkAdapter.matUuid}',
          ),
        );
        await tester.ensureVisible(reportBtn);
        await tester.pumpAndSettle();
        await tester.tap(reportBtn);
        await tester.pumpAndSettle();

        // Seleccionar motivo y escribir detalles
        await tester.tap(find.byType(DropdownButtonFormField<ReportMotive>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Recurso dañado o enlace roto').last);
        await tester.pumpAndSettle();

        const reportDetails = 'El PDF se corta en la página 5.';
        await tester.enterText(find.byType(TextFormField), reportDetails);

        // 1. Primer intento: el servidor recibe la solicitud, se corta la conexión (receiveTimeout) y el cambio queda SIN aplicar
        await tester.tap(find.text('Enviar Reporte'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Reporte enviado'), findsNothing);
        expect(
          find.text('Tiempo de espera agotado al conectar con el servidor.'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
        expect(find.text(reportDetails), findsOneWidget);
        expect(adapter.serverReports, isEmpty);

        // 2. Segundo intento: el servidor aplica el POST bajo la misma Idempotency-Key pero la red vuelve a cortarse con receiveTimeout
        adapter.applyServerMutationBeforeTimeout = true;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.text('Reporte enviado'), findsNothing);
        expect(adapter.serverReports.length, 1);

        // 3. Tercer intento con red restablecida: repite el POST con la misma Idempotency-Key,
        // el servidor responde replay idempotente (200 OK) sin duplicar y la UI confirma "Reporte enviado"
        adapter.nextNetworkFailure = null;
        adapter.applyServerMutationBeforeTimeout = false;

        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        final postRequests = adapter.requests
            .where((r) => r.method == 'POST' && r.path.endsWith('/reports'))
            .toList();
        expect(postRequests.length, 3);
        final firstKey = postRequests[0].headers['Idempotency-Key'];
        expect(postRequests[1].headers['Idempotency-Key'], equals(firstKey));
        expect(postRequests[2].headers['Idempotency-Key'], equals(firstKey));
        expect(adapter.serverReports.length, 1);
        expect(find.text('Reporte enviado'), findsOneWidget);

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );
  });
}
