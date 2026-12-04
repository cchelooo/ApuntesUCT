import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/auth/data/mock_auth_repository.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_summary_card.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_moderation_repository.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_repository.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/main.dart';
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

class _ControllableAuthNotifier extends AuthStateNotifier {
  UserModel? _current;

  _ControllableAuthNotifier(this._current);

  @override
  Future<UserModel?> build() async => _current;

  void setSession(UserModel? nextUser) {
    _current = nextUser;
    state = AsyncData(nextUser);
  }
}

void main() {
  const moderatorId = '99999999-8888-4777-8666-555555555555';
  const adminId = '88888888-7777-4666-8555-444444444444';
  const studentId = '77777777-6666-4555-8444-333333333333';
  const uploaderId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
  const pendingMatId = '11111111-2222-4333-8444-555555555555';
  const rejectedMatId = '12121212-2323-4343-8484-565656565656';
  const publishedMatId = '22222222-3333-4444-8555-666666666666';
  const reportedMatId = '33333333-4444-4555-8666-777777777777';
  const reportId = '44444444-5555-4666-8777-888888888888';

  void configureMobileViewport(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 920);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Map<String, dynamic> queueItemJson({
    required String id,
    required String title,
    String status = 'PENDING_REVIEW',
    bool verified = false,
  }) {
    return {
      'materialId': id,
      'uploaderId': uploaderId,
      'title': title,
      'description': 'Descripción de $title',
      'materialType': 'DOCUMENT',
      'status': status,
      'verified': verified,
      'subjectName': 'Cálculo II',
      'subjectCode': 'MAT-102',
      'createdAt': '2026-11-20T10:00:00.000Z',
      'updatedAt': '2026-11-20T10:30:00.000Z',
    };
  }

  Map<String, dynamic> materialDetailJson({
    required String id,
    required String title,
    String status = 'PENDING_REVIEW',
    bool verified = false,
    int revision = 1,
  }) {
    return {
      'id': id,
      'uploaderId': uploaderId,
      'title': title,
      'description': 'Contenido detallado para revisión de $title.',
      'materialType': 'DOCUMENT',
      'status': status,
      'verified': verified,
      'revision': revision,
      'currentVersionId': '55555555-6666-4777-8888-999999999999',
      'versions': [
        {
          'id': '55555555-6666-4777-8888-999999999999',
          'versionNumber': 1,
          'originalFilename': 'apuntes_uct.pdf',
          'mimeType': 'application/pdf',
          'fileSize': '102400',
          'createdAt': '2026-11-20T10:00:00.000Z',
        },
      ],
      'createdAt': '2026-11-20T10:00:00.000Z',
      'updatedAt': '2026-11-20T10:30:00.000Z',
    };
  }

  Map<String, dynamic> reportJson({
    String id = reportId,
    String materialId = reportedMatId,
    String status = 'OPEN',
    String? resolutionNote,
    String updatedAt = '2026-11-20T12:00:00.000Z',
  }) {
    return {
      'id': id,
      'materialId': materialId,
      'userId': studentId,
      'reason': 'BROKEN_RESOURCE',
      'details': 'Archivo corrupto reportado por estudiante.',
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
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 20, 'total': 0},
            ),
          );
        },
      ),
    );
    return ApiClient(customDio: dio);
  }

  Widget buildRealRouterApp({
    required ApiClient client,
    required _ControllableAuthNotifier authNotifier,
  }) {
    return ProviderScope(
      overrides: [
        apiclientProvider.overrideWithValue(client),
        qualityRepositoryProvider.overrideWithValue(
          DioQualityRepository(client),
        ),
        qualityModerationRepositoryProvider.overrideWithValue(
          DioQualityModerationRepository(client),
        ),
        authStateProvider.overrideWith(() => authNotifier),
      ],
      child: const MyApp(),
    );
  }

  group('Probar permisos y navegación del panel de moderación (#423)', () {
    tearDown(() {
      appRouter.go('/login');
    });

    testWidgets(
      'Criterio 1: acceso directo al panel con sesiones sin rol, STUDENT, MODERATOR y ADMIN sin filtrar datos',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final authNotifier = _ControllableAuthNotifier(null);

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/materials')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': [
                    queueItemJson(
                      id: pendingMatId,
                      title: 'Material Confidencial Pendiente',
                    ),
                  ],
                  'page': 1,
                  'pageSize': 20,
                  'total': 1,
                },
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$pendingMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: pendingMatId,
                  title: 'Material Confidencial Pendiente',
                ),
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': [
                    reportJson(id: reportId, materialId: reportedMatId),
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
              data: {'items': const [], 'page': 1, 'pageSize': 20, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildRealRouterApp(client: client, authNotifier: authNotifier),
        );
        await tester.pumpAndSettle();

        // 1) Sin sesión: intentar entrar directo a /moderation redirige a /login y no consulta endpoints privados
        appRouter.go('/moderation');
        await tester.pumpAndSettle();
        expect(
          captured.where((r) => r.path.contains('/quality/moderation')),
          isEmpty,
        );
        expect(find.text('Material Confidencial Pendiente'), findsNothing);

        // 2) Sesión STUDENT: en Home no ve botón de moderación y acceso directo a /moderation y /moderation/materials/:id muestra Acceso restringido
        authNotifier.setSession(
          const UserModel(
            id: studentId,
            name: 'Estudiante UCT',
            email: 'estudiante@uct.cl',
            role: 'STUDENT',
            active: true,
          ),
        );
        appRouter.go('/');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('home_moderation_queue_button')),
          findsNothing,
        );

        appRouter.go('/moderation');
        await tester.pumpAndSettle();
        expect(find.text('Acceso restringido'), findsOneWidget);
        expect(
          captured.where((r) => r.path.contains('/quality/moderation')),
          isEmpty,
        );

        appRouter.go('/moderation/materials/$pendingMatId');
        await tester.pumpAndSettle();
        expect(find.text('Acceso restringido'), findsOneWidget);
        expect(
          captured.where((r) => r.path.contains('/quality/moderation')),
          isEmpty,
        );

        // 3) Sesión MODERATOR: accede desde Home, abre reporte privado y pierde permisos mientras está abierto
        authNotifier.setSession(
          const UserModel(
            id: moderatorId,
            name: 'Moderador UCT',
            email: 'mod@uct.cl',
            role: 'MODERATOR',
            active: true,
          ),
        );
        appRouter.go('/');
        await tester.pumpAndSettle();
        final queueBtn = find.byKey(const Key('home_moderation_queue_button'));
        expect(queueBtn, findsOneWidget);
        await tester.tap(queueBtn);
        await tester.pumpAndSettle();

        expect(find.text('Material Confidencial Pendiente'), findsOneWidget);

        // Abre el detalle privado de un reporte como MODERATOR
        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_report_card_$reportId')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Detalle de Reporte'), findsOneWidget);
        expect(
          find.byKey(const Key('moderation_report_resolve_button')),
          findsOneWidget,
        );

        // 4) Cambio de sesión a STUDENT con el detalle de reporte abierto: cierra el modal, oculta datos y bloquea Resolver
        authNotifier.setSession(
          const UserModel(
            id: studentId,
            name: 'Estudiante UCT',
            email: 'estudiante@uct.cl',
            role: 'STUDENT',
            active: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Detalle de Reporte'), findsNothing);
        expect(
          find.text('Archivo corrupto reportado por estudiante.'),
          findsNothing,
        );
        expect(
          find.byKey(const Key('moderation_report_resolve_button')),
          findsNothing,
        );
        expect(find.text('Material Confidencial Pendiente'), findsNothing);
        expect(find.text('Acceso restringido'), findsOneWidget);

        // 5) Sesión ADMIN: accede directamente al detalle /moderation/materials/:id y abre "Confirmar aprobación"
        authNotifier.setSession(
          const UserModel(
            id: adminId,
            name: 'Administrador UCT',
            email: 'admin@uct.cl',
            role: 'ADMIN',
            active: true,
          ),
        );
        appRouter.go('/moderation/materials/$pendingMatId');
        await tester.pumpAndSettle();
        expect(find.text('Material Confidencial Pendiente'), findsOneWidget);

        final approveBtn = find.byKey(const Key('moderation_approve_button'));
        await tester.scrollUntilVisible(
          approveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(approveBtn);
        await tester.pumpAndSettle();
        expect(find.text('Confirmar aprobación de material'), findsOneWidget);
        expect(
          find.byKey(const Key('moderation_decision_confirm_button')),
          findsOneWidget,
        );

        // 6) Cambio de sesión a STUDENT con "Confirmar aprobación" abierto: cierra el diálogo, oculta título y bloquea Confirmar
        authNotifier.setSession(
          const UserModel(
            id: studentId,
            name: 'Estudiante UCT',
            email: 'estudiante@uct.cl',
            role: 'STUDENT',
            active: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Confirmar aprobación de material'), findsNothing);
        expect(find.text('Material Confidencial Pendiente'), findsNothing);
        expect(
          find.byKey(const Key('moderation_decision_confirm_button')),
          findsNothing,
        );
        expect(find.text('Acceso restringido'), findsOneWidget);
        expect(captured.where((r) => r.method == 'POST'), isEmpty);
      },
    );

    testWidgets(
      'Criterio 2: selección y navegación conservan el ID del material o reporte revisado y regresan a la cola',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final authNotifier = _ControllableAuthNotifier(
          const UserModel(
            id: moderatorId,
            name: 'Moderador UCT',
            email: 'mod@uct.cl',
            role: 'MODERATOR',
            active: true,
          ),
        );

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/materials')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': [
                    queueItemJson(
                      id: pendingMatId,
                      title: 'Guía Álgebra Lineal',
                    ),
                  ],
                  'page': 1,
                  'pageSize': 20,
                  'total': 1,
                },
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$pendingMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: pendingMatId,
                  title: 'Guía Álgebra Lineal',
                ),
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$reportedMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: reportedMatId,
                  title: 'Material Reportado en Producción',
                  status: 'PUBLISHED',
                ),
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': [
                    reportJson(id: reportId, materialId: reportedMatId),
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
              data: {'items': const [], 'page': 1, 'pageSize': 20, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildRealRouterApp(client: client, authNotifier: authNotifier),
        );
        appRouter.go('/moderation');
        await tester.pumpAndSettle();

        // Verifica ID en cola y navega al detalle conservando pendingMatId
        expect(
          find.byKey(const Key('pending_material_id_$pendingMatId')),
          findsOneWidget,
        );
        final cardFinder = find.byType(MaterialSummaryCard).first;
        await tester.ensureVisible(cardFinder);
        await tester.tap(cardFinder);
        await tester.pumpAndSettle();

        final backBtn = find.byKey(const Key('moderation_review_back_button'));
        expect(backBtn, findsOneWidget);
        expect(
          GoRouterState.of(tester.element(backBtn)).uri.path,
          '/moderation/materials/$pendingMatId',
        );
        expect(find.textContaining(pendingMatId), findsOneWidget);

        // Regreso explícito a la cola con botón "Volver a la cola"
        await tester.ensureVisible(backBtn);
        await tester.tap(backBtn);
        await tester.pumpAndSettle();
        expect(
          GoRouterState.of(tester.element(find.text('Reportes'))).uri.path,
          '/moderation',
        );

        // En pestaña Reportes, selecciona reporteId y navega al materialId asociado
        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_report_card_$reportId')),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining(reportId), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('moderation_report_open_material_button')),
        );
        await tester.pumpAndSettle();

        final backBtnReported = find.byKey(
          const Key('moderation_review_back_button'),
        );
        expect(
          GoRouterState.of(tester.element(backBtnReported)).uri.path,
          '/moderation/materials/$reportedMatId',
        );
        expect(find.text('Material Reportado en Producción'), findsOneWidget);
      },
    );

    testWidgets(
      'Criterio 3: decisiones confirmadas (aprobar, rechazar, verificar, retirar y resolver reporte) refrescan los listados',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final authNotifier = _ControllableAuthNotifier(
          const UserModel(
            id: adminId,
            name: 'Admin UCT',
            email: 'admin@uct.cl',
            role: 'ADMIN',
            active: true,
          ),
        );

        var pendingItems = [
          queueItemJson(id: pendingMatId, title: 'Material Pendiente Uno'),
          queueItemJson(id: rejectedMatId, title: 'Material a Rechazar'),
        ];
        var publishedItems = [
          queueItemJson(
            id: publishedMatId,
            title: 'Material Publicado Dos',
            status: 'PUBLISHED',
          ),
        ];
        var openReports = [
          reportJson(id: reportId, materialId: publishedMatId, status: 'OPEN'),
        ];

        var pendingStatus = 'PENDING_REVIEW';
        var pendingRev = 1;
        var rejectedStatus = 'PENDING_REVIEW';
        var rejectedRev = 1;
        var publishedStatus = 'PUBLISHED';
        var publishedVerified = false;
        var publishedRev = 2;

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/materials')) {
              final status = options.queryParameters['status'];
              final items = status == 'PUBLISHED'
                  ? publishedItems
                  : pendingItems;
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': items,
                  'page': 1,
                  'pageSize': 20,
                  'total': items.length,
                },
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$pendingMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: pendingMatId,
                  title: 'Material Pendiente Uno',
                  status: pendingStatus,
                  revision: pendingRev,
                ),
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$rejectedMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: rejectedMatId,
                  title: 'Material a Rechazar',
                  status: rejectedStatus,
                  revision: rejectedRev,
                ),
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$publishedMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: publishedMatId,
                  title: 'Material Publicado Dos',
                  status: publishedStatus,
                  verified: publishedVerified,
                  revision: publishedRev,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$pendingMatId/decisions',
                )) {
              pendingStatus = 'PUBLISHED';
              pendingRev = 2;
              pendingItems = pendingItems
                  .where((item) => item['materialId'] != pendingMatId)
                  .toList();
              publishedItems = [
                ...publishedItems,
                queueItemJson(
                  id: pendingMatId,
                  title: 'Material Pendiente Uno',
                  status: 'PUBLISHED',
                ),
              ];
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': '66666666-1111-4111-8111-111111111111',
                  'materialId': pendingMatId,
                  'actorId': adminId,
                  'action': 'APPROVE',
                  'reason': null,
                  'expectedRevision': 1,
                  'state': 'APPLIED',
                  'result': {
                    'materialId': pendingMatId,
                    'status': 'PUBLISHED',
                    'verified': false,
                    'revision': 2,
                  },
                  'failure': null,
                  'createdAt': '2026-11-20T11:00:00.000Z',
                  'updatedAt': '2026-11-20T11:00:01.000Z',
                },
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$rejectedMatId/decisions',
                )) {
              final body = options.data as Map<String, dynamic>;
              rejectedStatus = 'REJECTED';
              rejectedRev = 2;
              pendingItems = pendingItems
                  .where((item) => item['materialId'] != rejectedMatId)
                  .toList();
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': '66666666-3333-4333-8333-111111111111',
                  'materialId': rejectedMatId,
                  'actorId': adminId,
                  'action': 'REJECT',
                  'reason': body['reason'],
                  'expectedRevision': 1,
                  'state': 'APPLIED',
                  'result': {
                    'materialId': rejectedMatId,
                    'status': 'REJECTED',
                    'verified': false,
                    'revision': 2,
                  },
                  'failure': null,
                  'createdAt': '2026-11-20T11:02:00.000Z',
                  'updatedAt': '2026-11-20T11:02:01.000Z',
                },
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$publishedMatId/decisions',
                )) {
              final body = options.data as Map<String, dynamic>;
              final action = body['action'] as String;
              if (action == 'VERIFY') {
                publishedVerified = true;
                publishedRev = 3;
                publishedItems = publishedItems
                    .map(
                      (item) => item['materialId'] == publishedMatId
                          ? queueItemJson(
                              id: publishedMatId,
                              title: 'Material Publicado Dos',
                              status: 'PUBLISHED',
                              verified: true,
                            )
                          : item,
                    )
                    .toList();
              } else if (action == 'RETIRE') {
                publishedStatus = 'RETIRED';
                publishedVerified = false;
                publishedRev = 4;
                publishedItems = publishedItems
                    .where((item) => item['materialId'] != publishedMatId)
                    .toList();
              }
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': '66666666-2222-4222-8222-222222222222',
                  'materialId': publishedMatId,
                  'actorId': adminId,
                  'action': action,
                  'reason': body['reason'],
                  'expectedRevision': body['expectedRevision'],
                  'state': 'APPLIED',
                  'result': {
                    'materialId': publishedMatId,
                    'status': publishedStatus,
                    'verified': publishedVerified,
                    'revision': publishedRev,
                  },
                  'failure': null,
                  'createdAt': '2026-11-20T11:05:00.000Z',
                  'updatedAt': '2026-11-20T11:05:01.000Z',
                },
              );
            }
            if (options.method == 'GET' &&
                options.path.endsWith('/quality/moderation/reports')) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'items': openReports,
                  'page': 1,
                  'pageSize': 20,
                  'total': openReports.length,
                },
              );
            }
            if (options.method == 'PATCH' &&
                options.path.endsWith(
                  '/quality/moderation/reports/$reportId',
                )) {
              final body = options.data as Map<String, dynamic>;
              openReports = [];
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: reportJson(
                  id: reportId,
                  materialId: publishedMatId,
                  status: body['status'] as String,
                  resolutionNote: body['resolutionNote'] as String?,
                  updatedAt: '2026-11-20T12:30:00.000Z',
                ),
              );
            }
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 20, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildRealRouterApp(client: client, authNotifier: authNotifier),
        );
        appRouter.go('/moderation');
        await tester.pumpAndSettle();

        // 1) Aprobar material pendiente y regresar a la cola refrescada
        final pendingCard = find.byType(MaterialSummaryCard).first;
        await tester.ensureVisible(pendingCard);
        await tester.tap(pendingCard);
        await tester.pumpAndSettle();
        final approveBtn = find.byKey(const Key('moderation_approve_button'));
        await tester.scrollUntilVisible(
          approveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(approveBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        final backBtn1 = find.byKey(const Key('moderation_review_back_button'));
        await tester.scrollUntilVisible(
          backBtn1,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(backBtn1);
        await tester.pumpAndSettle();
        expect(find.text('Material Pendiente Uno'), findsNothing);
        expect(find.text('Material a Rechazar'), findsOneWidget);

        // 2) Rechazar material pendiente con motivo obligatorio y comprobar refresco de la cola
        final rejectCard = find.byType(MaterialSummaryCard).first;
        await tester.ensureVisible(rejectCard);
        await tester.tap(rejectCard);
        await tester.pumpAndSettle();
        final rejectBtn = find.byKey(const Key('moderation_reject_button'));
        await tester.scrollUntilVisible(
          rejectBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(rejectBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Contenido ilegible y sin portada.',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          captured.any(
            (r) =>
                r.method == 'POST' &&
                r.path.endsWith(
                  '/quality/moderation/materials/$rejectedMatId/decisions',
                ) &&
                (r.data as Map<String, dynamic>)['action'] == 'REJECT',
          ),
          isTrue,
        );

        final backBtnReject = find.byKey(
          const Key('moderation_review_back_button'),
        );
        await tester.scrollUntilVisible(
          backBtnReject,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(backBtnReject);
        await tester.pumpAndSettle();
        expect(find.text('Material a Rechazar'), findsNothing);
        expect(find.text('Sin materiales pendientes'), findsOneWidget);

        // 3) Cambiar a filtro Publicados, verificar y comprobar cambio de estado a Verificado antes de retirar
        await tester.tap(find.text('Publicados'));
        await tester.pumpAndSettle();
        final publishedCard = find.byType(MaterialSummaryCard).first;
        await tester.ensureVisible(publishedCard);
        await tester.tap(publishedCard);
        await tester.pumpAndSettle();

        final verifyBtn = find.byKey(const Key('moderation_verify_button'));
        await tester.scrollUntilVisible(
          verifyBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(verifyBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Verificación confirmada: material PUBLICADO y VERIFICADO.',
          ),
          findsOneWidget,
        );
        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(find.text('VERIFICADO'), findsOneWidget);

        final retireBtn = find.byKey(const Key('moderation_retire_button'));
        await tester.scrollUntilVisible(
          retireBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(retireBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Retiro administrativo tras verificación.',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        final backBtn2 = find.byKey(const Key('moderation_review_back_button'));
        await tester.scrollUntilVisible(
          backBtn2,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(backBtn2);
        await tester.pumpAndSettle();
        expect(find.text('Material Publicado Dos'), findsNothing);

        // 4) Resolver reporte y comprobar refresco del listado
        await tester.tap(find.text('Reportes'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_report_card_$reportId')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('moderation_report_resolution_note_input')),
          'Reporte cerrado en flujo integral.',
        );
        await tester.tap(
          find.byKey(const Key('moderation_report_resolve_button')),
        );
        await tester.pumpAndSettle();

        Navigator.of(
          tester.element(
            find.byKey(const Key('moderation_report_closed_banner')),
          ),
        ).pop();
        await tester.pumpAndSettle();
        expect(find.text('Sin reportes en este estado'), findsOneWidget);
      },
    );

    testWidgets(
      'Criterio 4: errores 403 de permisos y 409 de concurrencia no dejan la pantalla bloqueada',
      (tester) async {
        configureMobileViewport(tester);
        final captured = <_CapturedRequest>[];
        final authNotifier = _ControllableAuthNotifier(
          const UserModel(
            id: moderatorId,
            name: 'Moderador UCT',
            email: 'mod@uct.cl',
            role: 'MODERATOR',
            active: true,
          ),
        );

        var decisionAttempts = 0;

        final client = buildMockApiClient(
          captured: captured,
          handler: (options) async {
            if (options.method == 'GET' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$pendingMatId',
                )) {
              return Response(
                requestOptions: options,
                statusCode: 200,
                data: materialDetailJson(
                  id: pendingMatId,
                  title: 'Material Concurrente',
                  revision: decisionAttempts == 0 ? 1 : 2,
                ),
              );
            }
            if (options.method == 'POST' &&
                options.path.endsWith(
                  '/quality/moderation/materials/$pendingMatId/decisions',
                )) {
              decisionAttempts++;
              if (decisionAttempts == 1) {
                throw DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response(
                    requestOptions: options,
                    statusCode: 403,
                    data: {
                      'statusCode': 403,
                      'code': 'FORBIDDEN',
                      'message': 'Permisos insuficientes para aprobar.',
                    },
                  ),
                );
              }
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 409,
                  data: {
                    'statusCode': 409,
                    'code': 'STALE_REVISION',
                    'message': 'La revisión cambió por otro moderador.',
                  },
                ),
              );
            }
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': const [], 'page': 1, 'pageSize': 20, 'total': 0},
            );
          },
        );

        await tester.pumpWidget(
          buildRealRouterApp(client: client, authNotifier: authNotifier),
        );
        appRouter.go('/moderation/materials/$pendingMatId');
        await tester.pumpAndSettle();

        // 1) Error 403 al aprobar: muestra error y no bloquea botones ni navegación
        final approveBtn = find.byKey(const Key('moderation_approve_button'));
        await tester.scrollUntilVisible(
          approveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(approveBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_decision_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'No tienes permisos para ejecutar esta acción sobre el material.',
          ),
          findsOneWidget,
        );
        // El botón sigue habilitado para reintentar o ejecutar otra acción
        final approveAfter403 = tester.widget<FilledButton>(approveBtn);
        expect(approveAfter403.onPressed, isNotNull);

        // 2) Error 409 en segundo intento: muestra mensaje de conflicto y permite volver a la cola sin quedar atrapado
        await tester.tap(approveBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_decision_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Otro moderador ya resolvió este material o su revisión cambió en el servidor.',
          ),
          findsOneWidget,
        );
        final backBtn = find.byKey(const Key('moderation_review_back_button'));
        await tester.scrollUntilVisible(
          backBtn,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(backBtn);
        await tester.pumpAndSettle();
        expect(
          GoRouterState.of(tester.element(find.text('Reportes'))).uri.path,
          '/moderation',
        );
      },
    );
  });
}
