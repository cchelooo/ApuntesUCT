import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/auth/data/mock_auth_repository.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_moderation_repository.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_repository.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_queue_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_review_route.dart';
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
  const reportId = '33333333-4444-4555-8666-777777777777';
  const operationId = '77777777-6666-4555-8444-333333333333';

  final uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  void configureMobileViewport(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 920);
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

  Map<String, dynamic> reportJson({
    String status = 'OPEN',
    String? resolutionNote,
    String updatedAt = '2026-11-20T12:00:00.000Z',
  }) {
    return {
      'id': reportId,
      'materialId': materialId,
      'userId': uploaderId,
      'reason': 'BROKEN_RESOURCE',
      'details': 'El PDF adjunto aparece dañado al descargar.',
      'status': status,
      'resolutionNote': resolutionNote,
      'createdAt': '2026-11-20T12:00:00.000Z',
      'updatedAt': updatedAt,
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

  group('Conectar retiro de materiales y resolución de reportes (#422)', () {
    testWidgets(
      'Criterio 1 y 3: consulta reportes reales, exige nota al resolver y actualiza el estado',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        var currentStatus = 'OPEN';
        String? currentNote;
        var currentUpdatedAt = '2026-11-20T12:00:00.000Z';

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              final status = options.queryParameters['status'];
              if (status == currentStatus) {
                return Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'items': [
                      reportJson(
                        status: currentStatus,
                        resolutionNote: currentNote,
                        updatedAt: currentUpdatedAt,
                      ),
                    ],
                    'page': 1,
                    'pageSize': 20,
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
                  'pageSize': 20,
                  'total': 0,
                },
              );
            }
            if (options.method == 'PATCH' &&
                options.path.endsWith(
                  '/quality/moderation/reports/$reportId',
                )) {
              final body = options.data as Map<String, dynamic>;
              currentStatus = body['status'] as String;
              currentNote = body['resolutionNote'] as String?;
              currentUpdatedAt = '2026-11-20T12:15:00.000Z';
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: reportJson(
                  status: currentStatus,
                  resolutionNote: currentNote,
                  updatedAt: currentUpdatedAt,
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
            initialLocation: '/moderation',
          ),
        );
        await tester.pumpAndSettle();

        // Cambia a la pestaña Reportes
        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();

        expect(find.text('Recurso dañado o enlace roto'), findsOneWidget);

        // Abre detalle del reporte
        await tester.tap(
          find.byKey(const Key('moderation_report_card_$reportId')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Detalle de Reporte'), findsOneWidget);

        // Intentar resolver sin nota debe bloquear antes de llamar a red
        await tester.tap(
          find.byKey(const Key('moderation_report_resolve_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Debes escribir una nota de resolución'),
          findsOneWidget,
        );
        expect(captured.where((r) => r.method == 'PATCH'), isEmpty);

        // Ingresa nota y confirma resolución
        await tester.enterText(
          find.byKey(const Key('moderation_report_resolution_note_input')),
          'Se reemplazó la versión dañada por el archivo íntegro.',
        );
        await tester.tap(
          find.byKey(const Key('moderation_report_resolve_button')),
        );
        await tester.pumpAndSettle();

        final patchReq = captured.firstWhere(
          (r) =>
              r.method == 'PATCH' &&
              r.path.endsWith('/quality/moderation/reports/$reportId'),
        );
        expect(patchReq.data, {
          'status': 'RESOLVED',
          'expectedUpdatedAt': '2026-11-20T12:00:00.000Z',
          'resolutionNote':
              'Se reemplazó la versión dañada por el archivo íntegro.',
        });
        expect(
          patchReq.headers['Idempotency-Key']?.toString(),
          matches(uuidPattern),
        );
        expect(
          find.byKey(const Key('moderation_report_closed_banner')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Criterio 2 y 3: retirar un material publicado exige confirmación con motivo y actualiza a RETIRADO',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        var currentStatus = 'PUBLISHED';
        var currentRevision = 4;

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
                  verified: true,
                  revision: currentRevision,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$materialId/decisions',
                )) {
              currentStatus = 'RETIRED';
              currentRevision = 5;
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': operationId,
                  'materialId': materialId,
                  'actorId': moderatorId,
                  'action': 'RETIRE',
                  'reason': 'Infracción de derechos de autor comprobada',
                  'expectedRevision': 4,
                  'state': 'APPLIED',
                  'result': {
                    'materialId': materialId,
                    'status': 'RETIRED',
                    'verified': false,
                    'revision': 5,
                  },
                  'failure': null,
                  'createdAt': '2026-11-20T11:00:00.000Z',
                  'updatedAt': '2026-11-20T11:00:01.000Z',
                },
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
              name: 'Admin UCT',
              email: 'admin@uct.cl',
              role: 'ADMIN',
              active: true,
            ),
            initialLocation: '/moderation/materials/$materialId',
          ),
        );
        await tester.pumpAndSettle();

        final retireButton = find.byKey(const Key('moderation_retire_button'));
        await tester.scrollUntilVisible(
          retireButton,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(retireButton);
        await tester.pumpAndSettle();

        expect(find.text('Confirmar retiro de material'), findsOneWidget);

        // El botón de confirmación está deshabilitado hasta ingresar el motivo obligatorio
        final confirmBtn = tester.widget<FilledButton>(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        expect(confirmBtn.onPressed, isNull);

        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Infracción de derechos de autor comprobada',
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        final postReq = captured.firstWhere(
          (r) =>
              r.method == 'POST' &&
              r.path.endsWith(
                '/quality/moderation/materials/$materialId/decisions',
              ),
        );
        expect(postReq.data, {
          'action': 'RETIRE',
          'expectedRevision': 4,
          'reason': 'Infracción de derechos de autor comprobada',
        });
        expect(
          postReq.headers['Idempotency-Key']?.toString(),
          matches(uuidPattern),
        );
        expect(find.text('RETIRADO'), findsOneWidget);
      },
    );

    testWidgets(
      'Criterio 4: maneja conflictos 409 en reportes y accesos rechazados 403 de forma controlada',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': [reportJson(status: 'OPEN')],
                  'page': 1,
                  'pageSize': 20,
                  'total': 1,
                },
              );
            }
            if (options.method == 'PATCH' &&
                options.path.endsWith(
                  '/quality/moderation/reports/$reportId',
                )) {
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 409,
                  data: {
                    'statusCode': 409,
                    'code': 'REPORT_ALREADY_RESOLVED',
                    'message': 'El reporte ya fue resuelto por otro moderador.',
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
            initialLocation: '/moderation',
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_report_card_$reportId')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('moderation_report_resolution_note_input')),
          'Intento de cierre sobre reporte ya atendido',
        );
        await tester.tap(
          find.byKey(const Key('moderation_report_resolve_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_report_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('ya fue actualizado o resuelto previamente'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Criterio 4: tras 409 recarga el detalle vigente y deshabilita Resolver si otro moderador ya lo cerró',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        var remoteStatus = 'OPEN';
        String? remoteNote;
        var remoteUpdatedAt = '2026-11-20T12:00:00.000Z';

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': remoteStatus == 'OPEN'
                      ? [
                          reportJson(
                            status: remoteStatus,
                            resolutionNote: remoteNote,
                            updatedAt: remoteUpdatedAt,
                          ),
                        ]
                      : const [],
                  'page': 1,
                  'pageSize': 20,
                  'total': remoteStatus == 'OPEN' ? 1 : 0,
                },
              );
            }

            if (options.method == 'GET' &&
                options.path.endsWith('/quality/reports/$reportId')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: reportJson(
                  status: remoteStatus,
                  resolutionNote: remoteNote,
                  updatedAt: remoteUpdatedAt,
                ),
              );
            }
            if (options.method == 'PATCH' &&
                options.path.endsWith(
                  '/quality/moderation/reports/$reportId',
                )) {
              // Otro moderador cerró el reporte justo antes
              remoteStatus = 'RESOLVED';
              remoteNote = 'Cerrado por otro moderador.';
              remoteUpdatedAt = '2026-11-20T12:05:00.000Z';
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 409,
                  data: {
                    'statusCode': 409,
                    'code': 'REPORT_ALREADY_RESOLVED',
                    'message': 'El reporte ya fue resuelto por otro moderador.',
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
            initialLocation: '/moderation',
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_report_card_$reportId')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('moderation_report_resolution_note_input')),
          'Intento de cierre sobre reporte ya atendido',
        );
        await tester.tap(
          find.byKey(const Key('moderation_report_resolve_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_report_error_banner')),
          findsOneWidget,
        );
        // El detalle recargó el estado cerrado y ya no permite volver a pulsar Resolver
        expect(
          find.byKey(const Key('moderation_report_closed_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('moderation_report_resolve_button')),
          findsNothing,
        );
        expect(
          find.textContaining('Cerrado por otro moderador.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Regresión paginación: cerrar un reporte de página 1 refresca desde página 1 sin saltarse el ítem 21',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];

        String idFor(int n) =>
            '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

        final openReports = List.generate(
          22,
          (i) => {
            'id': idFor(i + 1),
            'materialId': materialId,
            'userId': uploaderId,
            'reason': 'BROKEN_RESOURCE',
            'details': 'Detalle reporte #${i + 1}',
            'status': 'OPEN',
            'resolutionNote': null,
            'createdAt': '2026-11-20T12:00:00.000Z',
            'updatedAt': '2026-11-20T12:00:00.000Z',
          },
        );

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              final page = options.queryParameters['page'] as int? ?? 1;
              final pageSize =
                  options.queryParameters['pageSize'] as int? ?? 20;
              final start = (page - 1) * pageSize;
              final slice = start >= openReports.length
                  ? const []
                  : openReports.sublist(
                      start,
                      (start + pageSize).clamp(0, openReports.length),
                    );
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': slice,
                  'page': page,
                  'pageSize': pageSize,
                  'total': openReports.length,
                },
              );
            }
            if (options.method == 'PATCH' &&
                options.path.contains('/quality/moderation/reports/')) {
              final targetId = options.path.split('/').last;
              final body = options.data as Map<String, dynamic>;
              openReports.removeWhere((r) => r['id'] == targetId);
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': targetId,
                  'materialId': materialId,
                  'userId': uploaderId,
                  'reason': 'BROKEN_RESOURCE',
                  'details': 'Detalle reporte #1',
                  'status': body['status'],
                  'resolutionNote': body['resolutionNote'],
                  'createdAt': '2026-11-20T12:00:00.000Z',
                  'updatedAt': '2026-11-20T12:20:00.000Z',
                },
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
            initialLocation: '/moderation',
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();
        expect(find.text('Reportes en estado abierto: 22'), findsOneWidget);

        // Abre y resuelve el reporte #1
        await tester.tap(find.byKey(Key('moderation_report_card_${idFor(1)}')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('moderation_report_resolution_note_input')),
          'Reporte #1 atendido.',
        );
        await tester.tap(
          find.byKey(const Key('moderation_report_resolve_button')),
        );
        await tester.pumpAndSettle();

        // Cierra el bottom sheet
        Navigator.of(
          tester.element(
            find.byKey(const Key('moderation_report_closed_banner')),
          ),
        ).pop();
        await tester.pumpAndSettle();

        // Verifica que el contador bajó a 21 y se recargó página 1 (trayendo el #21 sin saltárselo)
        expect(find.text('Reportes en estado abierto: 21'), findsOneWidget);
        final page1CallsAfterResolve = captured
            .where(
              (r) =>
                  r.method == 'GET' &&
                  r.path.endsWith('/quality/moderation/reports') &&
                  r.queryParameters['page'] == 1,
            )
            .length;
        expect(page1CallsAfterResolve, greaterThanOrEqualTo(2));

        // Desplaza el ListView hasta el final para disparar _onScroll -> loadNextPage() (página 2)
        final card21 = find.byKey(Key('moderation_report_card_${idFor(21)}'));
        await tester.scrollUntilVisible(
          card21,
          400,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(card21, findsOneWidget);

        // Sigue bajando para que _onScroll cargue página 2 y muestre el ítem #22
        final card22 = find.byKey(Key('moderation_report_card_${idFor(22)}'));
        await tester.scrollUntilVisible(
          card22,
          400,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(card22, findsOneWidget);
      },
    );
  });
}
