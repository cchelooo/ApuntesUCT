import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/auth/data/mock_auth_repository.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_screen.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_moderation_repository.dart';
import 'package:apuntesuct_mobile/features/quality/data/dio_quality_repository.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/favorite_item.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_material_detail.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/report_model.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/favorites_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/favorites_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_queue_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_review_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/material_report_sheet.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/moderation_report_detail_sheet.dart';
import 'package:apuntesuct_mobile/models/user_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  final UserModel? user;
  _TestAuthNotifier(this.user);

  @override
  Future<UserModel?> build() async => user;
}

class _TestFavoritesNotifier extends FavoritesNotifier {
  final FavoritesState initial;
  _TestFavoritesNotifier(this.initial);

  @override
  FavoritesState build() => initial;
}

void main() {
  const moderatorUser = UserModel(
    id: '99999999-8888-4777-8666-555555555555',
    name: 'Moderador UCT',
    email: 'mod@uct.cl',
    role: 'MODERATOR',
    active: true,
  );

  const studentUser = UserModel(
    id: '77777777-6666-4555-8444-333333333333',
    name: 'Estudiante UCT',
    email: 'estudiante@uct.cl',
    role: 'STUDENT',
    active: true,
  );

  ApiClient buildNoopApiClient() {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:3000'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path.endsWith('/ratings/me')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'rating': 4},
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'items': [
                  {
                    'materialId': '11111111-2222-4333-8444-555555555555',
                    'uploaderId': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
                    'title': 'Apuntes extensos de Cálculo Multivariable UCT',
                    'description':
                        'Material de prueba para pantallas pequeñas.',
                    'materialType': 'DOCUMENT',
                    'status': 'PENDING_REVIEW',
                    'verified': false,
                    'subjectName': 'Cálculo III',
                    'subjectCode': 'MAT-201',
                    'createdAt': '2026-11-20T10:00:00.000Z',
                    'updatedAt': '2026-11-20T10:30:00.000Z',
                  },
                ],
                'page': 1,
                'pageSize': 20,
                'total': 1,
              },
            ),
          );
        },
      ),
    );
    return ApiClient(customDio: dio);
  }

  Widget wrapWithViewportAndTheme({
    required Widget child,
    required double width,
    required Brightness brightness,
    double textScale = 1.0,
    double bottomInset = 0.0,
    UserModel? user = moderatorUser,
    FavoritesState? favoritesState,
  }) {
    final client = buildNoopApiClient();
    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF0055A5),
        brightness: brightness,
      ),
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
        authStateProvider.overrideWith(() => _TestAuthNotifier(user)),
        if (favoritesState != null)
          favoritesProvider.overrideWith(
            () => _TestFavoritesNotifier(favoritesState),
          ),
      ],
      child: MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 844),
            textScaler: TextScaler.linear(textScale),
            viewInsets: EdgeInsets.only(bottom: bottomInset),
          ),
          child: child,
        ),
      ),
    );
  }

  group('Accesibilidad, contraste y tamaños de pantalla (#435)', () {
    for (final width in [320.0, 390.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        testWidgets(
          'Cola y revisión de moderación sin desbordes en ${width.toInt()}px (${brightness.name}) con texto ampliado 1.6x',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = Size(width, 844);
            addTearDown(() {
              tester.view.resetPhysicalSize();
              tester.view.resetDevicePixelRatio();
            });

            await tester.pumpWidget(
              wrapWithViewportAndTheme(
                width: width,
                brightness: brightness,
                textScale: 1.6,
                child: const ModerationQueueScreen(userRole: 'MODERATOR'),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.text('Cola de Moderación'), findsOneWidget);
            expect(find.byTooltip('Actualizar cola'), findsOneWidget);

            final detail = ModerationMaterialDetail(
              materialId: '11111111-2222-4333-8444-555555555555',
              title: 'Guía de Estudio Avanzada con Título Largo para Prueba Responsive',
              description: 'Contenido técnico completo para validar lectura y botones de decisión.',
              subjectName: 'Ingeniería de Software II',
              careerName: 'Ingeniería Civil Informática',
              authorName: 'Docente UCT',
              status: 'PENDING_REVIEW',
              verified: false,
              revision: 1,
              materialType: 'DOCUMENT',
              fileType: 'PDF',
              fileSizeBytes: 204800,
            );

            await tester.pumpWidget(
              wrapWithViewportAndTheme(
                width: width,
                brightness: brightness,
                textScale: 1.6,
                child: ModerationReviewScreen(detail: detail),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.text('EN REVISIÓN'), findsOneWidget);
            expect(find.text('SIN VERIFICAR'), findsOneWidget);
            expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);
            expect(find.byIcon(Icons.verified_outlined), findsOneWidget);

            final approveBtn = find.byKey(
              const Key('moderation_approve_button'),
            );
            await tester.scrollUntilVisible(
              approveBtn,
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(approveBtn, findsOneWidget);
            expect(
              find.byKey(const Key('moderation_reject_button')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'Detalle de material y Favoritos funcionan en 320px (tema oscuro) con texto ampliado y controles etiquetados',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const summary = MaterialSummary(
          id: '22222222-3333-4444-8555-666666666666',
          title: 'Resumen Completo de Estructuras de Datos y Algoritmos',
          subjectName: 'Estructuras de Datos',
          careerName: 'Ingeniería Civil Informática',
          authorName: 'Autor UCT',
          description: 'Apuntes verificados para estudio.',
          materialType: 'DOCUMENT',
          status: 'PUBLISHED',
          verified: true,
          rating: 4.8,
          downloadCount: 42,
        );

        final favState = FavoritesState(
          status: FavoritesStatus.data,
          activeUserId: studentUser.id,
          items: [
            FavoriteItem.fromJson({
              'id': '33333333-4444-4555-8666-777777777777',
              'materialId': summary.id,
              'title': summary.title,
              'subjectName': summary.subjectName,
              'careerName': summary.careerName,
              'authorName': summary.authorName,
              'description': summary.description,
              'createdAt': '2026-11-20T10:00:00.000Z',
              'available': false,
            }),
          ],
        );

        await tester.pumpWidget(
          wrapWithViewportAndTheme(
            width: 320,
            brightness: Brightness.dark,
            textScale: 1.5,
            user: studentUser,
            favoritesState: favState,
            child: MaterialDetailScreen(
              detail: MaterialDetail(summary: summary),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(find.text('Verificado'), findsOneWidget);
        expect(find.byTooltip('1 estrellas'), findsOneWidget);
        expect(find.byTooltip('5 estrellas'), findsOneWidget);

        await tester.pumpWidget(
          wrapWithViewportAndTheme(
            width: 320,
            brightness: Brightness.dark,
            textScale: 1.5,
            user: studentUser,
            favoritesState: favState,
            child: const FavoritesScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Mis Favoritos'), findsOneWidget);
        expect(find.text('No disponible'), findsOneWidget);
      },
    );

    testWidgets(
      'Formularios de reporte y resolución con texto ampliado y teclado abierto (300px) permiten completar y enviar',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          wrapWithViewportAndTheme(
            width: 320,
            brightness: Brightness.light,
            textScale: 1.5,
            bottomInset: 300,
            user: studentUser,
            child: const Scaffold(
              body: MaterialReportSheet(
                materialId: '22222222-3333-4444-8555-666666666666',
                materialTitle: 'Material con Problema de Formato',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final report = Report(
          id: '44444444-5555-4666-8777-888888888888',
          materialId: '22222222-3333-4444-8555-666666666666',
          userId: studentUser.id,
          reason: ReportReason.brokenResource,
          details: 'El archivo PDF está dañado en la página 3.',
          status: ReportStatus.open,
          createdAt: DateTime(2026, 11, 20),
          updatedAt: DateTime(2026, 11, 20),
        );

        await tester.pumpWidget(
          wrapWithViewportAndTheme(
            width: 320,
            brightness: Brightness.dark,
            textScale: 1.5,
            bottomInset: 300,
            user: moderatorUser,
            child: Scaffold(
              body: ModerationReportDetailSheet(initialReport: report),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final noteField = find.byKey(
          const Key('moderation_report_resolution_note_input'),
        );
        await tester.ensureVisible(noteField);
        await tester.enterText(noteField, 'Verificado y resuelto.');
        await tester.pumpAndSettle();

        final resolveBtn = find.byKey(
          const Key('moderation_report_resolve_button'),
        );
        await tester.ensureVisible(resolveBtn);
        expect(resolveBtn, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
