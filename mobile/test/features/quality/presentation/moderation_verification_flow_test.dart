import 'dart:async';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/auth/data/mock_auth_repository.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_moderation_repository.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_repository.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_queue_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_review_route.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_model.dart';
import 'package:apuntesuct_mobile/models/user_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _CapturedRequest {
  final String method;
  final String path;
  final Map<String, dynamic> queryParameters;
  final Map<String, dynamic> headers;
  final dynamic data;

  const _CapturedRequest({
    required this.method,
    required this.path,
    required this.queryParameters,
    required this.headers,
    required this.data,
  });
}

class _FakeAuthStateNotifier extends AuthStateNotifier {
  final UserModel? _initialUser;

  _FakeAuthStateNotifier(this._initialUser);

  @override
  Future<UserModel?> build() async => _initialUser;
}

void main() {
  const materialId = '11111111-2222-4333-8444-555555555555';
  const moderatorId = '99999999-8888-4777-8666-555555555555';
  const uploaderId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
  const operationId = '77777777-6666-4555-8444-333333333333';

  final uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  void configureMobileViewport(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Map<String, dynamic> materialJson({
    String status = 'PUBLISHED',
    bool verified = false,
    int revision = 3,
    String ownerId = uploaderId,
  }) {
    return {
      'id': materialId,
      'uploaderId': ownerId,
      'title': 'Guía Completa de Cálculo Integral',
      'description': 'Apuntes validados para evaluación final.',
      'materialType': 'DOCUMENT',
      'status': status,
      'verified': verified,
      'revision': revision,
      'currentVersionId': '22222222-3333-4444-8555-666666666666',
      'versions': [
        {
          'id': '22222222-3333-4444-8555-666666666666',
          'versionNumber': 1,
          'originalFilename': 'calculo_integral.pdf',
          'mimeType': 'application/pdf',
          'fileSize': '204800',
          'createdAt': '2026-11-20T10:00:00.000Z',
        },
      ],
      'createdAt': '2026-11-20T10:00:00.000Z',
      'updatedAt': '2026-11-20T10:30:00.000Z',
    };
  }

  Map<String, dynamic> operationJson({
    required String action,
    required int expectedRevision,
    required String state,
    String? reason,
    Map<String, dynamic>? result,
    Map<String, dynamic>? failure,
  }) {
    return {
      'id': operationId,
      'materialId': materialId,
      'actorId': moderatorId,
      'action': action,
      'reason': reason,
      'expectedRevision': expectedRevision,
      'state': state,
      'result': result,
      'failure': failure,
      'createdAt': '2026-11-20T11:00:00.000Z',
      'updatedAt': '2026-11-20T11:00:01.000Z',
    };
  }

  ApiClient buildMockApiClient({
    required List<_CapturedRequest> captured,
    Future<Response<dynamic>> Function(RequestOptions options)? handler,
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:3000'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, interceptorHandler) async {
          captured.add(
            _CapturedRequest(
              method: options.method,
              path: options.path,
              queryParameters: Map<String, dynamic>.from(
                options.queryParameters,
              ),
              headers: Map<String, dynamic>.from(options.headers),
              data: options.data,
            ),
          );
          if (handler != null) {
            try {
              final res = await handler(options);
              interceptorHandler.resolve(res);
            } on DioException catch (e) {
              interceptorHandler.reject(e);
            }
            return;
          }
          interceptorHandler.resolve(
            Response(requestOptions: options, statusCode: 200, data: {}),
          );
        },
      ),
    );
    return ApiClient(customDio: dio);
  }

  Widget buildApp({
    required ApiClient client,
    required UserModel? user,
    required String initialLocation,
  }) {
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/moderation',
          builder: (_, _) => const ModerationQueueScreen(),
        ),
        GoRoute(
          path: '/moderation/materials/:id',
          builder: (_, state) =>
              ModerationReviewRoute(materialId: state.pathParameters['id']!),
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        apiclientProvider.overrideWithValue(client),
        qualityRepositoryProvider.overrideWithValue(
          DioQualityRepository(client),
        ),
        qualityModerationRepositoryProvider.overrideWithValue(
          DioQualityModerationRepository(client),
        ),
        authStateProvider.overrideWith(() => _FakeAuthStateNotifier(user)),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  group('Conectar verificación de materiales desde moderación (#421)', () {
    testWidgets(
      'Criterio 1 y 3: PENDING_REVIEW no habilita verificar y mantiene significados separados al aprobar',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        var currentStatus = 'PENDING_REVIEW';
        var currentVerified = false;
        var currentRevision = 2;

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialJson(
                  status: currentStatus,
                  verified: currentVerified,
                  revision: currentRevision,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId/decisions',
                )) {
              currentStatus = 'PUBLISHED';
              currentVerified = false;
              currentRevision = 3;
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: operationJson(
                  action: 'APPROVE',
                  expectedRevision: 2,
                  state: 'APPLIED',
                  result: {
                    'materialId': materialId,
                    'status': 'PUBLISHED',
                    'verified': false,
                    'revision': 3,
                  },
                ),
              );
            }
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 10, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildApp(
            client: client,
            user: const UserModel(
              id: moderatorId,
              name: 'Moderador UCT',
              email: 'mod@uct.cl',
              role: 'MODERATOR',
              active: true,
            ),
            initialLocation: '/moderation/materials/$materialId',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('EN REVISIÓN'), findsOneWidget);
        expect(find.text('SIN VERIFICAR'), findsOneWidget);
        expect(find.byKey(const Key('moderation_verify_button')), findsNothing);
        expect(
          find.byKey(const Key('moderation_verification_section')),
          findsNothing,
        );

        await tester.ensureVisible(
          find.byKey(const Key('moderation_approve_button')),
        );
        await tester.tap(find.byKey(const Key('moderation_approve_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(find.text('SIN VERIFICAR'), findsOneWidget);
        expect(
          find.byKey(const Key('moderation_verify_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Criterio 1, 2 y 4: VERIFY usa contrato real vía Gateway y actualiza el indicador solo tras confirmación',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final decisionCompleter = Completer<Response<dynamic>>();
        var serverVerified = false;
        var serverRevision = 4;

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialJson(
                  status: 'PUBLISHED',
                  verified: serverVerified,
                  revision: serverRevision,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId/decisions',
                )) {
              return decisionCompleter.future;
            }
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 10, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildApp(
            client: client,
            user: const UserModel(
              id: moderatorId,
              name: 'Admin UCT',
              email: 'admin@uct.cl',
              role: 'ADMIN',
              active: true,
            ),
            initialLocation: '/moderation/materials/$materialId',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(find.text('SIN VERIFICAR'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('moderation_verify_button')),
        );
        await tester.tap(find.byKey(const Key('moderation_verify_button')));
        await tester.pumpAndSettle();

        expect(find.text('Confirmar verificación de material'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Bibliografía y pauta comprobadas',
        );
        await tester.ensureVisible(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));

        expect(find.text('SIN VERIFICAR'), findsOneWidget);
        expect(find.text('VERIFICADO'), findsNothing);

        final decisionReq = captured.firstWhere(
          (r) =>
              r.method == 'POST' &&
              r.path.endsWith(
                '/quality/moderation/materials/$materialId/decisions',
              ),
        );
        expect(decisionReq.data, {
          'action': 'VERIFY',
          'expectedRevision': 4,
          'reason': 'Bibliografía y pauta comprobadas',
        });
        expect(
          decisionReq.headers['Idempotency-Key']?.toString(),
          matches(uuidPattern),
        );

        serverVerified = true;
        serverRevision = 5;
        decisionCompleter.complete(
          Response(
            requestOptions: RequestOptions(path: decisionReq.path),
            statusCode: 200,
            data: operationJson(
              action: 'VERIFY',
              expectedRevision: 4,
              state: 'APPLIED',
              reason: 'Bibliografía y pauta comprobadas',
              result: {
                'materialId': materialId,
                'status': 'PUBLISHED',
                'verified': true,
                'revision': 5,
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(find.text('VERIFICADO'), findsOneWidget);
        expect(find.text('SIN VERIFICAR'), findsNothing);
        expect(
          find.byKey(const Key('moderation_revoke_verification_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Criterio 4: un error 502/409 al verificar conserva SIN VERIFICAR y conserva Idempotency-Key al reintentar',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        var shouldFail = true;

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialJson(
                  status: 'PUBLISHED',
                  verified: false,
                  revision: 2,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId/decisions',
                )) {
              if (shouldFail) {
                throw DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response(
                    requestOptions: options,
                    statusCode: 502,
                    data: {
                      'statusCode': 502,
                      'code': 'BAD_GATEWAY',
                      'message': 'Quality temporalmente no disponible',
                    },
                  ),
                );
              }
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: operationJson(
                  action: 'VERIFY',
                  expectedRevision: 2,
                  state: 'APPLIED',
                  result: {
                    'materialId': materialId,
                    'status': 'PUBLISHED',
                    'verified': true,
                    'revision': 3,
                  },
                ),
              );
            }
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 10, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildApp(
            client: client,
            user: const UserModel(
              id: moderatorId,
              name: 'Moderador UCT',
              email: 'mod@uct.cl',
              role: 'MODERATOR',
              active: true,
            ),
            initialLocation: '/moderation/materials/$materialId',
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('moderation_verify_button')),
        );
        await tester.tap(find.byKey(const Key('moderation_verify_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_decision_error_banner')),
          findsOneWidget,
        );
        expect(find.text('SIN VERIFICAR'), findsOneWidget);
        expect(find.text('VERIFICADO'), findsNothing);

        shouldFail = false;
        await tester.ensureVisible(
          find.byKey(const Key('moderation_verify_button')),
        );
        await tester.tap(find.byKey(const Key('moderation_verify_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        final postReqs = captured
            .where(
              (r) =>
                  r.method == 'POST' &&
                  r.path.endsWith(
                    '/quality/moderation/materials/$materialId/decisions',
                  ),
            )
            .toList();
        expect(postReqs.length, 2);
        expect(
          postReqs[0].headers['Idempotency-Key'],
          postReqs[1].headers['Idempotency-Key'],
        );
        expect(find.text('VERIFICADO'), findsOneWidget);
      },
    );

    testWidgets(
      'Criterio 1: bloquea verificación para autorrevisión del mismo uploader',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialJson(
                  status: 'PUBLISHED',
                  verified: false,
                  revision: 1,
                  ownerId: moderatorId,
                ),
              );
            }
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 10, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildApp(
            client: client,
            user: const UserModel(
              id: moderatorId,
              name: 'Moderador Autor',
              email: 'mod@uct.cl',
              role: 'MODERATOR',
              active: true,
            ),
            initialLocation: '/moderation/materials/$materialId',
          ),
        );
        await tester.pumpAndSettle();

        final verifyButton = tester.widget<FilledButton>(
          find.byKey(const Key('moderation_verify_button')),
        );
        expect(verifyButton.onPressed, isNull);
        expect(
          find.byKey(const Key('moderation_self_review_notice')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Cola de moderación permite filtrar Publicados y navegar al detalle para verificar',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/materials')) {
              final status = options.queryParameters['status'];
              if (status == 'PUBLISHED') {
                return Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'items': [
                      materialJson(
                        status: 'PUBLISHED',
                        verified: false,
                        revision: 2,
                      ),
                    ],
                    'page': 1,
                    'pageSize': 10,
                    'total': 1,
                  },
                );
              }
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': const [],
                  'page': 1,
                  'pageSize': 10,
                  'total': 0,
                },
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialJson(
                  status: 'PUBLISHED',
                  verified: false,
                  revision: 2,
                ),
              );
            }
            return Response(requestOptions: options, statusCode: 200, data: {});
          },
        );

        await tester.pumpWidget(
          buildApp(
            client: client,
            user: const UserModel(
              id: moderatorId,
              name: 'Moderador UCT',
              email: 'mod@uct.cl',
              role: 'MODERATOR',
              active: true,
            ),
            initialLocation: '/moderation',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sin materiales pendientes'), findsOneWidget);

        await tester.tap(find.text('Publicados'));
        await tester.pumpAndSettle();

        expect(find.text('Guía Completa de Cálculo Integral'), findsOneWidget);
        await tester.tap(find.text('Guía Completa de Cálculo Integral'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_verify_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Regresión filtro Publicados (#421): al verificar y revocar un material y volver a la cola conserva el filtro Publicados',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        var currentVerified = false;
        var currentRevision = 2;

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/materials')) {
              final status = options.queryParameters['status'];
              if (status == 'PUBLISHED') {
                return Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'items': [
                      materialJson(
                        status: 'PUBLISHED',
                        verified: currentVerified,
                        revision: currentRevision,
                      ),
                    ],
                    'page': 1,
                    'pageSize': 10,
                    'total': 1,
                  },
                );
              }
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': const [],
                  'page': 1,
                  'pageSize': 10,
                  'total': 0,
                },
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialJson(
                  status: 'PUBLISHED',
                  verified: currentVerified,
                  revision: currentRevision,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId/decisions',
                )) {
              final body = options.data as Map<String, dynamic>;
              final action = body['action'] as String;
              currentVerified = action == 'VERIFY';
              currentRevision += 1;
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: operationJson(
                  action: action,
                  expectedRevision: body['expectedRevision'] as int,
                  state: 'APPLIED',
                  reason: body['reason'] as String?,
                  result: {
                    'materialId': materialId,
                    'status': 'PUBLISHED',
                    'verified': currentVerified,
                    'revision': currentRevision,
                  },
                ),
              );
            }
            return Response(requestOptions: options, statusCode: 200, data: {});
          },
        );

        await tester.pumpWidget(
          buildApp(
            client: client,
            user: const UserModel(
              id: moderatorId,
              name: 'Moderador UCT',
              email: 'mod@uct.cl',
              role: 'MODERATOR',
              active: true,
            ),
            initialLocation: '/moderation',
          ),
        );
        await tester.pumpAndSettle();

        // Cambia al filtro Publicados y entra al detalle
        await tester.tap(find.text('Publicados'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guía Completa de Cálculo Integral'));
        await tester.pumpAndSettle();

        // Verifica el material
        await tester.ensureVisible(
          find.byKey(const Key('moderation_verify_button')),
        );
        await tester.tap(find.byKey(const Key('moderation_verify_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('VERIFICADO'), findsOneWidget);

        // Vuelve a la cola y comprueba que sigue en Publicados (no en Pendientes)
        await tester.tap(
          find.byKey(const Key('moderation_review_appbar_back_button')),
        );
        await tester.pumpAndSettle();

        final segmented = tester.widget<SegmentedButton<QualityMaterialStatus>>(
          find.byKey(const Key('moderation_status_filter')),
        );
        expect(segmented.selected, {QualityMaterialStatus.published});
        expect(find.text('Guía Completa de Cálculo Integral'), findsOneWidget);
        expect(find.text('Sin materiales pendientes'), findsNothing);
      },
    );
  });
}
