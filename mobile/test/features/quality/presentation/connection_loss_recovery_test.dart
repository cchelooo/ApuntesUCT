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
/// `connectionTimeout`, `receiveTimeout`) antes o después de procesar la operación en el servidor,
/// permitiendo verificar recuperación controlada, ausencia de duplicados y no confirmación de
/// operaciones inciertas (Issue #431 — S3-M44).
class _ResilientGatewayNetworkAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Map<String, Map<String, dynamic>> serverFavorites = {};
  final Map<String, Map<String, dynamic>> serverReportsByIdempotencyKey = {};
  final List<Map<String, dynamic>> serverReports = [];

  DioExceptionType? nextNetworkFailure;

  /// Si es `true`, el servidor procesa y persiste la mutación (`PUT`/`DELETE` favorito o `POST` reporte)
  /// justo antes de que la conexión se corte con `receiveTimeout`, simulando una operación
  /// que se completó en el servidor pero cuya respuesta no llegó a Mobile.
  bool applyServerMutationBeforeTimeout = false;

  static const String userUuid = '00000000-0000-4000-8000-000000000092';
  static const String uniUuid = '11111111-1111-4111-8111-111111111111';
  static const String careerUuid = '22222222-2222-4222-8222-222222222222';
  static const String subjectUuid = '33333333-3333-4333-8333-333333333333';
  static const String professorUuid = '44444444-4444-4444-8444-444444444444';
  static const String matUuid = 'aaaaaaaa-1111-4111-8111-111111111111';
  static const String favUuid = 'f0000001-1111-4111-8111-111111111111';
  static const String reportUuid = '88888888-7777-4666-8555-444444444444';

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
      'id': favUuid,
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

    // 3. GET /quality/favorites/me
    if (options.method == 'GET' && options.path == '/quality/favorites/me') {
      final page = options.queryParameters['page'] as int? ?? 1;
      final pageSize = options.queryParameters['pageSize'] as int? ?? 20;
      final items = serverFavorites.values.toList();
      return _json({
        'items': items,
        'page': page,
        'pageSize': pageSize,
        'total': items.length,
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
      final idempotencyKey =
          options.headers['Idempotency-Key']?.toString() ?? 'no-key';
      final isReplay = serverReportsByIdempotencyKey.containsKey(idempotencyKey);
      final dto = _createOrReplayServerReport(options);
      return _json(dto, isReplay ? 200 : 201);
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

    test(
      'Criterio 2, 3 y 4 en Acciones de Favoritos: Reconcilia operaciones inciertas (receiveTimeout) comprobando GET /quality/favorites/me antes de repetir PUT/DELETE y evita duplicados',
      () async {
        final adapter = _ResilientGatewayNetworkAdapter()
          ..nextNetworkFailure = DioExceptionType.receiveTimeout
          ..applyServerMutationBeforeTimeout = true;

        final container = await createAuthenticatedContainer(adapter);
        final actionSub = container.listen(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
          (_, _) {},
        );
        final listSub = container.listen(favoritesProvider, (_, _) {});
        addTearDown(() {
          actionSub.close();
          listSub.close();
        });

        final notifier = container.read(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid)
              .notifier,
        );

        // 1. El servidor procesa el PUT pero la red cae con receiveTimeout antes de que llegue la respuesta
        final firstAdd = await notifier.addFavorite(summary: sampleSummary);
        expect(firstAdd, isFalse);

        // Criterio 4: No confirma una operación incierta mientras la red falló
        final uncertainAddState = container.read(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
        );
        expect(uncertainAddState.isFavorite, isFalse);
        expect(uncertainAddState.hasError, isTrue);
        expect(container.read(favoritesProvider).items, isEmpty);

        // 2. La conexión se recupera y el usuario reintenta -> comprueba GET /quality/favorites/me,
        // detecta que el favorito ya está en el servidor y lo confirma sin enviar un segundo PUT
        adapter.nextNetworkFailure = null;
        adapter.applyServerMutationBeforeTimeout = false;

        final retryAdd = await notifier.retry();
        expect(retryAdd, isTrue);

        final putRequests = adapter.requests
            .where((r) => r.method == 'PUT' && r.path.endsWith('/favorite'))
            .toList();
        expect(
          putRequests.length,
          1,
          reason:
              'Al comprobar GET /quality/favorites/me tras receiveTimeout no debe repetir el PUT ya aplicado',
        );

        final confirmedAddState = container.read(
          favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
        );
        expect(confirmedAddState.isFavorite, isTrue);
        expect(confirmedAddState.hasError, isFalse);
        expect(container.read(favoritesProvider).items.length, 1);

        // 3. Ahora probamos eliminar favorito cuando el servidor aplica el DELETE pero cae con receiveTimeout
        adapter.nextNetworkFailure = DioExceptionType.receiveTimeout;
        adapter.applyServerMutationBeforeTimeout = true;

        final firstRemove = await notifier.removeFavorite();
        expect(firstRemove, isFalse);

        // Criterio 4: No confirma la eliminación incierta
        expect(
          container
              .read(
                favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
              )
              .isFavorite,
          isTrue,
        );

        // 4. Al recuperar conexión y reintentar, comprueba GET /quality/favorites/me y reconcilia la baja sin repetir DELETE
        adapter.nextNetworkFailure = null;
        adapter.applyServerMutationBeforeTimeout = false;

        final retryRemove = await notifier.retry();
        expect(retryRemove, isTrue);

        final deleteRequests = adapter.requests
            .where((r) => r.method == 'DELETE' && r.path.endsWith('/favorite'))
            .toList();
        expect(deleteRequests.length, 1);
        expect(
          container
              .read(
                favoriteActionProvider(_ResilientGatewayNetworkAdapter.matUuid),
              )
              .isFavorite,
          isFalse,
        );
        expect(container.read(favoritesProvider).items, isEmpty);
      },
    );

    testWidgets(
      'Criterio 1, 2, 3 y 4 en Reportes: Ante pérdida de red incierta (receiveTimeout) no confirma éxito falso, y al reintentar comprueba GET /quality/reports/me o reutiliza Idempotency-Key sin duplicar',
      (WidgetTester tester) async {
        final adapter = _ResilientGatewayNetworkAdapter()
          ..nextNetworkFailure = DioExceptionType.receiveTimeout
          ..applyServerMutationBeforeTimeout = true;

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

        // 1. Enviar reporte -> el servidor lo crea pero la conexión se pierde con receiveTimeout
        await tester.tap(find.text('Enviar Reporte'));
        await tester.pumpAndSettle();

        // Criterio 1 y 4: Muestra estado de error comprensible, conserva datos y NO confirma la operación incierta
        expect(tester.takeException(), isNull);
        expect(find.text('Reporte enviado'), findsNothing);
        expect(
          find.text('Tiempo de espera agotado al conectar con el servidor.'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
        expect(find.text(reportDetails), findsOneWidget);
        expect(
          container
              .read(
                materialReportProvider(_ResilientGatewayNetworkAdapter.matUuid),
              )
              .isSuccess,
          isFalse,
        );
        expect(adapter.serverReports.length, 1);

        // 2. Se recupera la conexión y el usuario pulsa "Reintentar":
        // MaterialReportNotifier comprueba primero GET /quality/reports/me, encuentra el reporte
        // abierto que ya se había creado en el servidor y muestra la confirmación sin repetir el POST
        adapter.nextNetworkFailure = null;
        adapter.applyServerMutationBeforeTimeout = false;

        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        final postRequests = adapter.requests
            .where((r) => r.method == 'POST' && r.path.endsWith('/reports'))
            .toList();
        final getReportsRequests = adapter.requests
            .where((r) => r.method == 'GET' && r.path == '/quality/reports/me')
            .toList();

        expect(getReportsRequests.length, 1);
        expect(
          postRequests.length,
          1,
          reason:
              'Comprobar GET /quality/reports/me tras receiveTimeout evita enviar un segundo POST duplicado',
        );
        expect(adapter.serverReports.length, 1);
        expect(find.text('Reporte enviado'), findsOneWidget);

        unawaited(container.read(sessionControllerProvider).clear());
        await tester.pumpAndSettle();
      },
    );
  });
}
