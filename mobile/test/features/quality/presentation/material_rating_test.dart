import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/auth_session.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/session/session_storage.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_route.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_rating_control.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/material_rating_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/material_rating_section.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/auth_session_fixture.dart';

class _RatingGatewayAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  Future<ResponseBody> Function(RequestOptions options)? handler;

  ResponseBody jsonResponse(Object? body, int statusCode) {
    return ResponseBody.fromString(
      body != null ? jsonEncode(body) : '',
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (handler != null) {
      return handler!(options);
    }
    return jsonResponse({
      'statusCode': 404,
      'code': 'NOT_FOUND',
      'message': 'Sin calificación previa.',
      'requestId': '00000000-0000-4000-8000-000000000001',
    }, 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const materialUuid = '11111111-1111-4111-8111-111111111111';
  const ratingUuid = '22222222-2222-4222-8222-222222222222';
  const studentUuid = '00000000-0000-4000-8000-000000000042';
  const otherUserUuid = '00000000-0000-4000-8000-000000000099';
  const authorUuid = '00000000-0000-4000-8000-000000000077';

  Map<String, dynamic> ratingJson({
    required int score,
    String? comment,
    String userId = studentUuid,
    String updatedAt = '2026-12-01T15:00:00.000Z',
  }) => {
    'id': ratingUuid,
    'materialId': materialUuid,
    'userId': userId,
    'score': score,
    'comment': comment,
    'createdAt': '2026-12-01T14:00:00.000Z',
    'updatedAt': updatedAt,
  };

  Future<ProviderContainer> createContainer(
    _RatingGatewayAdapter adapter, {
    bool authenticated = true,
    String userId = studentUuid,
    String email = 'estudiante@alu.uct.cl',
  }) async {
    final session = SessionController(MemorySessionStorage());
    if (authenticated) {
      final gen = session.beginLogin();
      await session.accept(
        AuthSession.fromLogin(
          loginFixture(id: userId, email: email),
          DateTime.now().toUtc(),
        ),
        gen,
      );
    }

    final dio = Dio(BaseOptions(baseUrl: 'https://gateway.example.test/api/v1'))
      ..httpClientAdapter = adapter;
    final apiClient = ApiClient(
      baseUrl: 'https://gateway.example.test/api/v1',
      customDio: dio,
      session: session,
    );

    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWithValue(session),
        apiclientProvider.overrideWithValue(apiClient),
      ],
    );
    addTearDown(() {
      container.dispose();
      dio.close(force: true);
      session.dispose();
    });
    return container;
  }

  testWidgets(
    'Issue #416: el detalle muestra indicadores confirmados por Quality',
    (tester) async {
      const summaryPath =
          '/api/v1/quality/materials/$materialUuid/ratings/summary';
      const ratingPath = '/api/v1/quality/materials/$materialUuid/ratings/me';
      const reputationPath = '/api/v1/quality/users/$authorUuid/reputation';
      var rated = false;
      final adapter = _RatingGatewayAdapter();
      adapter.handler = (options) async {
        expect(options.uri.origin, 'https://gateway.example.test');
        final path = options.uri.path;
        if (path == '/api/v1/materials/$materialUuid') {
          return adapter.jsonResponse({
            'id': materialUuid,
            'title': 'Material con indicadores',
            'status': 'PUBLISHED',
            'materialType': 'LINK',
            'uploaderId': authorUuid,
            'subjectId': '55555555-5555-4555-8555-555555555555',
            'academicYear': 2026,
            'createdAt': '2026-12-01T15:00:00.000Z',
            'currentVersion': null,
            'rating': 1,
          }, 200);
        }
        if (path == summaryPath) {
          return adapter.jsonResponse({
            'materialId': materialUuid,
            'count': rated ? 2 : 0,
            'average': rated ? 3.75 : null,
          }, 200);
        }
        if (path == reputationPath) {
          if (!rated) {
            return adapter.jsonResponse({'message': 'No disponible'}, 503);
          }
          return adapter.jsonResponse({
            'authorId': authorUuid,
            'score': 73.25,
          }, 200);
        }
        if (options.method == 'PUT' && path == ratingPath) {
          rated = true;
          return adapter.jsonResponse(ratingJson(score: 5), 201);
        }
        return adapter.jsonResponse({'message': 'No encontrado'}, 404);
      };

      final container = await createContainer(adapter);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MaterialDetailRoute(materialId: materialUuid),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aún sin calificaciones'), findsOneWidget);
      expect(find.textContaining('Reputación del autor'), findsNothing);

      final star = find.byTooltip('5 estrellas');
      await tester.ensureVisible(star);
      await tester.tap(star);
      await tester.pumpAndSettle();
      expect(find.text('3.75 de 5 · 2 calificaciones'), findsOneWidget);
      expect(find.text('Reputación del autor: 73.25 de 100'), findsOneWidget);
      expect(
        adapter.requests.where((request) => request.uri.path == summaryPath),
        hasLength(2),
      );
      expect(
        adapter.requests.where((request) => request.uri.path == reputationPath),
        hasLength(2),
      );

      await container.read(sessionControllerProvider).clear();
    },
  );

  group('Issue #415: Provider de calificación propia vía Gateway (S3-M28)', () {
    test(
      'Criterio 1 y 2: Envía calificación válida (1..5) mediante PUT Gateway y permite actualizarla',
      () async {
        var currentScore = 0;
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          if (options.method == 'PUT' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            final body = options.data as Map<String, dynamic>;
            final score = body['score'] as int;
            final isCreate = currentScore == 0;
            currentScore = score;
            return adapter.jsonResponse(
              ratingJson(score: score),
              isCreate ? 201 : 200,
            );
          }
          throw StateError('Ruta inesperada: ${options.method} ${options.path}');
        };

        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );

        // Registrar calificación inicial (4 estrellas -> 201 Created)
        final created = await notifier.submitRating(4, uploaderId: authorUuid);
        expect(created, isTrue);

        var state = container.read(materialRatingProvider(materialUuid));
        expect(state.confirmedScore, 4);
        expect(state.hasError, isFalse);
        expect(state.confirmationMessage, contains('Calificación registrada'));
        expect(adapter.requests, hasLength(1));
        expect(adapter.requests.first.method, 'PUT');
        expect(
          adapter.requests.first.headers['Authorization'],
          startsWith('Bearer '),
        );
        expect(adapter.requests.first.data, {'score': 4});

        // Cambiar calificación propia (5 estrellas -> 200 OK)
        final updated = await notifier.submitRating(5, uploaderId: authorUuid);
        expect(updated, isTrue);

        state = container.read(materialRatingProvider(materialUuid));
        expect(state.confirmedScore, 5);
        expect(state.confirmationMessage, contains('Calificación actualizada'));
        expect(adapter.requests, hasLength(2));
        expect(adapter.requests.last.data, {'score': 5});
      },
    );

    test(
      'Al cambiar las estrellas conserva el comentario existente en PUT /ratings/me',
      () async {
        const existingComment = 'Muy buenos ejercicios resueltos para el certamen.';
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            return adapter.jsonResponse(
              ratingJson(score: 3, comment: existingComment),
              200,
            );
          }
          if (options.method == 'PUT' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            final body = options.data as Map<String, dynamic>;
            return adapter.jsonResponse(
              ratingJson(
                score: body['score'] as int,
                comment: body['comment'] as String?,
              ),
              200,
            );
          }
          throw StateError('Ruta inesperada: ${options.method} ${options.path}');
        };

        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );

        await notifier.loadMyRating(uploaderId: authorUuid);
        expect(
          container.read(materialRatingProvider(materialUuid)).myRating?.comment,
          existingComment,
        );

        final updated = await notifier.submitRating(5, uploaderId: authorUuid);
        expect(updated, isTrue);

        final putRequest = adapter.requests.last;
        expect(putRequest.method, 'PUT');
        expect(putRequest.data, {
          'score': 5,
          'comment': existingComment,
        });

        final state = container.read(materialRatingProvider(materialUuid));
        expect(state.confirmedScore, 5);
        expect(state.myRating?.comment, existingComment);
      },
    );

    test(
      'Criterio 2: Consulta GET /ratings/me refleja calificación previa y trata 404 como sin calificar',
      () async {
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          expect(options.method, 'GET');
          expect(options.path, '/quality/materials/$materialUuid/ratings/me');
          return adapter.jsonResponse(ratingJson(score: 3), 200);
        };

        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );
        await notifier.loadMyRating(uploaderId: authorUuid);

        final state = container.read(materialRatingProvider(materialUuid));
        expect(state.confirmedScore, 3);
        expect(state.hasLoadedMyRating, isTrue);
        expect(state.hasError, isFalse);

        // Caso 404: usuario aún no calificó
        final adapter404 = _RatingGatewayAdapter();
        final container404 = await createContainer(adapter404);
        await container404
            .read(materialRatingProvider(materialUuid).notifier)
            .loadMyRating(uploaderId: authorUuid);
        final state404 = container404.read(
          materialRatingProvider(materialUuid),
        );
        expect(state404.confirmedScore, isNull);
        expect(state404.hasLoadedMyRating, isTrue);
        expect(state404.hasError, isFalse);
      },
    );

    test(
      'Criterio 3: Evita envíos simultáneos mientras hay una calificación en curso',
      () async {
        final requestArrived = Completer<void>();
        final pending = Completer<ResponseBody>();
        final adapter = _RatingGatewayAdapter()
          ..handler = (_) {
            if (!requestArrived.isCompleted) {
              requestArrived.complete();
            }
            return pending.future;
          };

        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );

        final first = notifier.submitRating(4, uploaderId: authorUuid);
        expect(
          container.read(materialRatingProvider(materialUuid)).isSubmitting,
          isTrue,
        );

        // Segundo envío simultáneo debe ignorarse
        final second = await notifier.submitRating(5, uploaderId: authorUuid);
        expect(second, isFalse);
        await requestArrived.future;
        expect(adapter.requests, hasLength(1));

        pending.complete(adapter.jsonResponse(ratingJson(score: 4), 201));
        expect(await first, isTrue);
        expect(
          container.read(materialRatingProvider(materialUuid)).confirmedScore,
          4,
        );
      },
    );

    test(
      'Criterio 3: Valida escala 1..5, falta de sesión y prohibición de autocalificación (403 SELF_RATING_FORBIDDEN)',
      () async {
        final adapter = _RatingGatewayAdapter();
        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );

        // Fuera de escala (0 y 6)
        expect(await notifier.submitRating(0), isFalse);
        expect(
          container.read(materialRatingProvider(materialUuid)).statusCode,
          400,
        );
        expect(await notifier.submitRating(6), isFalse);
        expect(adapter.requests, isEmpty);

        // Autocalificación detectada por uploaderId
        expect(
          await notifier.submitRating(5, uploaderId: studentUuid),
          isFalse,
        );
        var state = container.read(materialRatingProvider(materialUuid));
        expect(state.isSelfRatingForbidden, isTrue);
        expect(state.confirmedScore, isNull);
        expect(adapter.requests, isEmpty);

        // Autocalificación rechazada por servidor (cuando uploaderId no vino en cliente)
        adapter.handler = (_) async => adapter.jsonResponse({
          'statusCode': 403,
          'code': 'SELF_RATING_FORBIDDEN',
          'message': 'No puedes calificar material propio.',
          'requestId': '00000000-0000-4000-8000-000000000002',
        }, 403);
        expect(await notifier.submitRating(5), isFalse);
        state = container.read(materialRatingProvider(materialUuid));
        expect(state.isSelfRatingForbidden, isTrue);
        expect(state.confirmedScore, isNull);
        expect(state.errorMessage, 'No puedes calificar tu propio material.');

        // Sin sesión activa
        final unauthAdapter = _RatingGatewayAdapter();
        final unauthContainer = await createContainer(
          unauthAdapter,
          authenticated: false,
        );
        final unauthResult = await unauthContainer
            .read(materialRatingProvider(materialUuid).notifier)
            .submitRating(4);
        expect(unauthResult, isFalse);
        expect(
          unauthContainer
              .read(materialRatingProvider(materialUuid))
              .isUnauthenticatedError,
          isTrue,
        );
        expect(unauthAdapter.requests, isEmpty);
      },
    );

    test(
      'Criterio 4: Un error del servidor permite reintentar y NO confirma la calificación rechazada',
      () async {
        var shouldFail = false;
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          if (shouldFail) {
            return adapter.jsonResponse({
              'statusCode': 503,
              'code': 'DEPENDENCY_UNAVAILABLE',
              'message': 'Quality Service no disponible.',
              'requestId': '00000000-0000-4000-8000-000000000003',
            }, 503);
          }
          final body = options.data as Map<String, dynamic>;
          return adapter.jsonResponse(
            ratingJson(score: body['score'] as int),
            200,
          );
        };

        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );

        // Calificación inicial confirmada = 3
        expect(await notifier.submitRating(3, uploaderId: authorUuid), isTrue);
        expect(
          container.read(materialRatingProvider(materialUuid)).confirmedScore,
          3,
        );

        // Intento de cambio a 5 falla con 503 -> debe conservar 3 y permitir reintento
        shouldFail = true;
        expect(await notifier.submitRating(5, uploaderId: authorUuid), isFalse);
        var state = container.read(materialRatingProvider(materialUuid));
        expect(state.confirmedScore, 3);
        expect(state.hasError, isTrue);
        expect(state.canRetry, isTrue);
        expect(state.lastFailedScore, 5);

        // Reintentar cuando el servidor se recupera -> confirma 5
        shouldFail = false;
        expect(await notifier.retry(uploaderId: authorUuid), isTrue);
        state = container.read(materialRatingProvider(materialUuid));
        expect(state.confirmedScore, 5);
        expect(state.hasError, isFalse);
        expect(state.lastFailedScore, isNull);
      },
    );

    test(
      'Al cerrar sesión o cambiar de cuenta limpia la calificación privada del usuario anterior',
      () async {
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (_) async =>
            adapter.jsonResponse(ratingJson(score: 4), 201);

        final container = await createContainer(adapter);
        final notifier = container.read(
          materialRatingProvider(materialUuid).notifier,
        );

        expect(await notifier.submitRating(4, uploaderId: authorUuid), isTrue);
        expect(
          container.read(materialRatingProvider(materialUuid)).confirmedScore,
          4,
        );

        // Cerrar sesión -> limpia de inmediato
        await container.read(sessionControllerProvider).clear();
        expect(
          container.read(materialRatingProvider(materialUuid)).confirmedScore,
          isNull,
        );
        expect(
          container.read(materialRatingProvider(materialUuid)).activeUserId,
          isNull,
        );

        // Iniciar sesión con otra cuenta -> no hereda la calificación previa
        final session = container.read(sessionControllerProvider);
        final gen = session.beginLogin();
        await session.accept(
          AuthSession.fromLogin(
            loginFixture(
              id: otherUserUuid,
              email: 'otro@alu.uct.cl',
            ),
            DateTime.now().toUtc(),
          ),
          gen,
        );
        final nextState = container.read(materialRatingProvider(materialUuid));
        expect(nextState.activeUserId, otherUserUuid);
        expect(nextState.confirmedScore, isNull);
      },
    );
  });

  group('Issue #415: Integración UI de MaterialRatingControl en MaterialDetailScreen', () {
    MaterialDetail sampleDetail({String uploaderId = authorUuid}) =>
        MaterialDetail(
          summary: MaterialSummary(
            id: materialUuid,
            title: 'Apuntes de Algoritmos Avanzados',
            subjectName: 'Algoritmos',
            careerName: 'Ingeniería Civil Informática',
            authorName: 'Prof. Elena Vargas',
            uploaderId: uploaderId,
            academicYear: 2026,
            materialType: 'DOCUMENT',
            status: 'PUBLISHED',
          ),
        );

    testWidgets(
      'Usuario no autenticado ve MaterialRatingControl deshabilitado y aviso de inicio de sesión sin disparar HTTP',
      (tester) async {
        final adapter = _RatingGatewayAdapter();
        final container = await createContainer(adapter, authenticated: false);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MaterialDetailScreen(detail: sampleDetail()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final control = tester.widget<MaterialRatingControl>(
          find.byType(MaterialRatingControl),
        );
        expect(control.isEnabled, isFalse);
        expect(control.rating, isNull);
        expect(
          find.byKey(const ValueKey('rating-unauthenticated-hint-$materialUuid')),
          findsOneWidget,
        );
        expect(adapter.requests, isEmpty);
      },
    );

    testWidgets(
      'Autor del material ve control deshabilitado y aviso de inelegibilidad',
      (tester) async {
        final adapter = _RatingGatewayAdapter();
        final container = await createContainer(
          adapter,
          authenticated: true,
          userId: authorUuid,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MaterialDetailScreen(
                detail: sampleDetail(uploaderId: authorUuid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final control = tester.widget<MaterialRatingControl>(
          find.byType(MaterialRatingControl),
        );
        expect(control.isEnabled, isFalse);
        expect(
          find.byKey(const ValueKey('rating-author-notice-$materialUuid')),
          findsOneWidget,
        );
        expect(adapter.requests, isEmpty);
        await container.read(sessionControllerProvider).clear();
      },
    );

    testWidgets(
      'Flujo completo en UI: carga calificación previa, actualiza estrella, maneja error 503 y reintenta',
      (tester) async {
        var failNextPut = false;
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            return adapter.jsonResponse(ratingJson(score: 3), 200);
          }
          if (options.method == 'PUT' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            if (failNextPut) {
              return adapter.jsonResponse({
                'statusCode': 503,
                'code': 'DEPENDENCY_UNAVAILABLE',
                'message': 'Servicio temporalmente caído.',
                'requestId': '00000000-0000-4000-8000-000000000004',
              }, 503);
            }
            final body = options.data as Map<String, dynamic>;
            return adapter.jsonResponse(
              ratingJson(score: body['score'] as int),
              200,
            );
          }
          throw StateError('Ruta inesperada: ${options.method} ${options.path}');
        };

        final container = await createContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MaterialDetailScreen(detail: sampleDetail()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Calificación previa (3) cargada y visible
        expect(find.text('3 / 5'), findsOneWidget);
        expect(
          tester
              .widget<MaterialRatingControl>(find.byType(MaterialRatingControl))
              .rating,
          3,
        );

        // Simular fallo 503 al intentar cambiar a 5 estrellas
        failNextPut = true;
        final star5 = find.byTooltip('5 estrellas');
        await tester.ensureVisible(star5);
        await tester.tap(star5);
        await tester.pumpAndSettle();

        // No confirma 5; mantiene 3 y muestra error con Reintentar
        expect(find.text('3 / 5'), findsOneWidget);
        expect(find.text('5 / 5'), findsNothing);
        final retryBtn = find.byKey(
          const ValueKey('rating-retry-$materialUuid'),
        );
        expect(retryBtn, findsOneWidget);

        // Reintentar con éxito -> actualiza y confirma 5 / 5
        failNextPut = false;
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();

        expect(find.text('5 / 5'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('rating-confirmation-$materialUuid')),
          findsOneWidget,
        );
        expect(retryBtn, findsNothing);
        expect(tester.takeException(), isNull);
        await container.read(sessionControllerProvider).clear();
      },
    );

    testWidgets(
      'Si falla el GET /ratings/me inicial deshabilita las estrellas hasta reintentar para no sobrescribir comentario',
      (tester) async {
        const existingComment = 'Comentario que no debe perderse.';
        var failGet = true;
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            if (failGet) {
              return adapter.jsonResponse({
                'statusCode': 503,
                'code': 'DEPENDENCY_UNAVAILABLE',
                'message': 'Servicio temporalmente caído.',
                'requestId': '00000000-0000-4000-8000-000000000006',
              }, 503);
            }
            return adapter.jsonResponse(
              ratingJson(score: 3, comment: existingComment),
              200,
            );
          }
          if (options.method == 'PUT' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            final body = options.data as Map<String, dynamic>;
            return adapter.jsonResponse(
              ratingJson(
                score: body['score'] as int,
                comment: body['comment'] as String?,
              ),
              200,
            );
          }
          throw StateError('Ruta inesperada: ${options.method} ${options.path}');
        };

        final container = await createContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MaterialDetailScreen(detail: sampleDetail()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Con fallo de carga inicial, el control queda deshabilitado y ofrece Reintentar
        expect(
          tester
              .widget<MaterialRatingControl>(find.byType(MaterialRatingControl))
              .isEnabled,
          isFalse,
        );
        final retryBtn = find.byKey(
          const ValueKey('rating-retry-$materialUuid'),
        );
        expect(retryBtn, findsOneWidget);

        // Al reintentar y cargar la calificación previa, habilita el control y conserva el comentario al actualizar
        failGet = false;
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();

        expect(find.text('3 / 5'), findsOneWidget);
        expect(
          tester
              .widget<MaterialRatingControl>(find.byType(MaterialRatingControl))
              .isEnabled,
          isTrue,
        );

        final star5 = find.byTooltip('5 estrellas');
        await tester.ensureVisible(star5);
        await tester.tap(star5);
        await tester.pumpAndSettle();

        expect(adapter.requests.last.method, 'PUT');
        expect(adapter.requests.last.data, {
          'score': 5,
          'comment': existingComment,
        });
        expect(find.text('5 / 5'), findsOneWidget);
        await container.read(sessionControllerProvider).clear();
      },
    );

    testWidgets(
      'Al salir y volver a entrar al detalle con la misma sesión vuelve a consultar GET /ratings/me y actualiza la calificación',
      (tester) async {
        int? serverScore = 3;
        var getCount = 0;
        final adapter = _RatingGatewayAdapter();
        adapter.handler = (options) async {
          if (options.method == 'GET' &&
              options.path == '/quality/materials/$materialUuid/ratings/me') {
            getCount++;
            if (serverScore == null) {
              return adapter.jsonResponse({
                'statusCode': 404,
                'code': 'NOT_FOUND',
                'message': 'Sin calificación previa.',
                'requestId': '00000000-0000-4000-8000-000000000005',
              }, 404);
            }
            return adapter.jsonResponse(ratingJson(score: serverScore), 200);
          }
          throw StateError('Ruta inesperada: ${options.method} ${options.path}');
        };

        final container = await createContainer(adapter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                MaterialDetailScreen(detail: sampleDetail()),
                          ),
                        );
                      },
                      child: const Text('Abrir material'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // 1. Primera entrada al detalle: carga 3/5
        await tester.tap(find.text('Abrir material'));
        await tester.pumpAndSettle();

        expect(getCount, 1);
        expect(find.text('3 / 5'), findsOneWidget);
        expect(
          tester
              .widget<MaterialRatingControl>(find.byType(MaterialRatingControl))
              .rating,
          3,
        );

        // 2. Salir del detalle manteniendo la misma sesión y cambiar respuesta en el servidor a 5/5
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Abrir material'), findsOneWidget);

        serverScore = 5;

        // 3. Volver a abrir el material: debe hacer otro GET y mostrar 5/5
        await tester.tap(find.text('Abrir material'));
        await tester.pumpAndSettle();

        expect(getCount, 2);
        expect(find.text('5 / 5'), findsOneWidget);
        expect(find.text('3 / 5'), findsNothing);
        expect(
          tester
              .widget<MaterialRatingControl>(find.byType(MaterialRatingControl))
              .rating,
          5,
        );

        // 4. Salir y volver cuando el servidor ya no tiene calificación (404): limpia el estado
        await tester.pageBack();
        await tester.pumpAndSettle();
        serverScore = null;

        await tester.tap(find.text('Abrir material'));
        await tester.pumpAndSettle();

        expect(getCount, 3);
        expect(find.text('5 / 5'), findsNothing);
        expect(
          tester
              .widget<MaterialRatingControl>(find.byType(MaterialRatingControl))
              .rating,
          isNull,
        );
        expect(tester.takeException(), isNull);
        await container.read(sessionControllerProvider).clear();
      },
    );

    testWidgets(
      'MaterialRatingSection no produce overflow en 320px en tema claro y oscuro',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final adapter = _RatingGatewayAdapter();
        final container = await createContainer(adapter);

        for (final theme in [ThemeData.light(), ThemeData.dark()]) {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: theme,
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(16),
                    child: MaterialRatingSection(
                      materialId: materialUuid,
                      uploaderId: authorUuid,
                      isPublished: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await container.read(sessionControllerProvider).clear();
      },
    );
  });
}
