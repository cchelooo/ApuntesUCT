import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/auth_session.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/session/session_storage.dart';
import 'package:apuntesuct_mobile/features/materials/data/material_detail_response.dart';
import 'package:apuntesuct_mobile/features/materials/data/material_file_handler.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_download_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_preview_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_route.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_pdf_preview_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_rating_control.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/report_motive.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/material_report_form.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../helpers/auth_session_fixture.dart';

Uint8List _buildSamplePdf({String text = 'Apuntes de Cálculo UCT'}) {
  final content =
      '%PDF-1.7\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'
      '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'
      '3 0 obj\n<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>\nendobj\n'
      '4 0 obj\n<< /Length ${text.length + 14} >>\nstream\nBT ($text) Tj ET\nendstream\nendobj\n'
      '%%EOF\n';
  return Uint8List.fromList(utf8.encode(content));
}

class _TestPdfDocument extends Fake implements PdfDocument {
  _TestPdfDocument(int pageCount)
    : pages = List.generate(pageCount, (index) => _TestPdfPage(index + 1));

  @override
  final List<PdfPage> pages;

  @override
  Stream<PdfDocumentEvent> get events => const Stream.empty();

  @override
  Future<void> loadPagesProgressively<T>({
    PdfPageLoadingCallback<T>? onPageLoadProgress,
    T? data,
    Duration loadUnitDuration = const Duration(milliseconds: 250),
    int? startPageNumber,
  }) async {}

  @override
  Future<void> dispose() async {}
}

class _TestPdfPage extends Fake implements PdfPage {
  _TestPdfPage(this.pageNumber);

  @override
  final int pageNumber;
  @override
  double get width => 595;
  @override
  double get height => 842;
  @override
  PdfPageRotation get rotation => PdfPageRotation.none;

  @override
  PdfPageRenderCancellationToken createCancellationToken() =>
      _TestRenderCancellationToken();

  @override
  Future<PdfImage?> render({
    int x = 0,
    int y = 0,
    int? width,
    int? height,
    double? fullWidth,
    double? fullHeight,
    int? backgroundColor,
    PdfPageRotation? rotationOverride,
    PdfAnnotationRenderingMode annotationRenderingMode =
        PdfAnnotationRenderingMode.annotationAndForms,
    int flags = PdfPageRenderFlags.none,
    PdfPageRenderCancellationToken? cancellationToken,
    PdfPageRenderPriority? priority,
  }) async => null;
}

class _TestRenderCancellationToken extends Fake
    implements PdfPageRenderCancellationToken {
  @override
  void cancel() {}
}

class _PreviewGatewayAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  Future<ResponseBody> Function(RequestOptions options)? handler;

  void respondPdf({
    Uint8List? bytes,
    String fileName = 'apuntes-calculo.pdf',
  }) {
    final pdfBytes = bytes ?? _buildSamplePdf();
    handler = (_) async => ResponseBody.fromBytes(
      pdfBytes,
      200,
      headers: {
        'content-type': ['application/pdf'],
        'content-disposition': [
          "inline; filename=\"$fileName\"; filename*=UTF-8''${Uri.encodeComponent(fileName)}",
        ],
        'cache-control': ['no-store'],
        'x-content-type-options': ['nosniff'],
      },
    );
  }

  void respondError(int statusCode, {String message = 'Error de acceso'}) {
    final body = utf8.encode(
      jsonEncode({'statusCode': statusCode, 'message': message}),
    );
    handler = (_) async => ResponseBody.fromBytes(
      body,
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
    return ResponseBody.fromBytes(_buildSamplePdf(), 200, headers: {
      'content-type': ['application/pdf'],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _FakeFileHandler implements MaterialFileHandler {
  int saveCalls = 0;
  int openCalls = 0;
  String? openedPath;
  String? openedMime;

  @override
  Future<String> save(MaterialDownload download) async {
    saveCalls++;
    return '/cache/test/${download.fileName}';
  }

  @override
  Future<void> open(String path, String mimeType) async {
    openCalls++;
    openedPath = path;
    openedMime = mimeType;
  }
}

void main() {
  const materialId = 'c0bc574d-41a6-4cb6-9b0f-d3c48b216441';
  const versionId = '05f1c65a-1f3a-4d8e-8c2d-2f8b1a987654';

  Map<String, dynamic> samplePdfDetailJson({
    String mimeType = 'application/pdf',
    String originalFilename = 'apuntes-calculo.pdf',
    String type = 'DOCUMENT',
  }) => {
    'id': materialId,
    'title': 'Guía de Integrales Definidas',
    'description': 'Ejercicios y demostraciones de cálculo integral.',
    'authorName': 'Dra. Sofía Rojas',
    'subjectId': '44444444-4444-4444-8444-444444444444',
    'subjectName': 'Cálculo II',
    'careerName': 'Ingeniería Civil Informática',
    'materialType': type,
    'academicYear': 2026,
    'status': 'PUBLISHED',
    'currentVersion': type == 'LINK'
        ? null
        : {
            'id': versionId,
            'versionNumber': 2,
            'originalFilename': originalFilename,
            'mimeType': mimeType,
            'fileSize': '2048',
            'createdAt': '2026-10-05T14:00:00.000Z',
          },
    'versions': type == 'LINK'
        ? <Object>[]
        : [
            {
              'id': versionId,
              'versionNumber': 2,
              'originalFilename': originalFilename,
              'mimeType': mimeType,
              'fileSize': '2048',
              'createdAt': '2026-10-05T14:00:00.000Z',
            },
          ],
  };

  ProviderContainer createContainer({
    required _PreviewGatewayAdapter adapter,
    _FakeFileHandler? files,
    SessionController? session,
    int pageCount = 1,
  }) {
    final sessionController =
        session ?? SessionController(MemorySessionStorage());
    final dio = Dio(BaseOptions(baseUrl: 'https://gateway.example.test/api/v1'))
      ..httpClientAdapter = adapter;
    final apiClient = ApiClient(
      baseUrl: 'https://gateway.example.test/api/v1',
      customDio: dio,
      session: sessionController,
    );
    final fileHandler = files ?? _FakeFileHandler();

    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWithValue(sessionController),
        apiclientProvider.overrideWithValue(apiClient),
        materialFileHandlerProvider.overrideWithValue(fileHandler),
        materialPdfDocumentRefProvider.overrideWith((ref, download) {
          return PdfDocumentRefDirect(
            _TestPdfDocument(pageCount),
            key: PdfDocumentRefKey(download.fileName, [download]),
          );
        }),
      ],
    );
    addTearDown(() {
      container.dispose();
      dio.close(force: true);
      if (session == null) {
        sessionController.dispose();
      }
    });
    return container;
  }

  group('Issue #417: PDF y acciones de calidad en el mismo detalle', () {
    testWidgets('vuelve del PDF, confirma nota y reporta el mismo material', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 920);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final session = SessionController(MemorySessionStorage());
      addTearDown(session.dispose);
      final fixture = loginFixture();
      await session.accept(
        AuthSession.fromLogin(fixture, DateTime.now().toUtc()),
        session.beginLogin(),
      );

      ResponseBody json(Object body, int status) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

      const ratingPath = '/api/v1/quality/materials/$materialId/ratings/me';
      const reportPath = '/api/v1/quality/materials/$materialId/reports';
      const previewPath = '/api/v1/materials/$materialId/preview';
      var rejectedRating = true;
      final adapter = _PreviewGatewayAdapter()
        ..handler = (options) async {
          final path = options.uri.path;
          if (options.method == 'GET' &&
              path == '/api/v1/materials/$materialId') {
            return json({
              ...samplePdfDetailJson(),
              'createdAt': '2026-10-05T14:00:00.000Z',
            }, 200);
          }
          if (options.method == 'GET' && path == previewPath) {
            return ResponseBody.fromBytes(
              _buildSamplePdf(),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/pdf'],
              },
            );
          }
          if (options.method == 'GET' && path == ratingPath) {
            return json({'message': 'Sin calificación personal'}, 404);
          }
          if (options.method == 'PUT' && path == ratingPath) {
            if (rejectedRating) return json({'message': 'Error temporal'}, 503);
            return json({
              'id': '44444444-1111-4111-8111-444444444444',
              'materialId': materialId,
              'userId': (fixture['user'] as Map)['id'],
              'score': (options.data as Map)['score'],
              'createdAt': '2026-11-21T16:00:00.000Z',
              'updatedAt': '2026-11-21T16:00:00.000Z',
            }, 201);
          }
          if (options.method == 'POST' && path == reportPath) {
            return json({
              'code': 'FORBIDDEN',
              'message': 'Acceso prohibido',
            }, 403);
          }
          if (path.endsWith('/ratings/summary')) {
            return json({
              'materialId': materialId,
              'count': 0,
              'average': null,
            }, 200);
          }
          return json({'message': 'Ruta sin respuesta configurada'}, 404);
        };
      final container = createContainer(adapter: adapter, session: session);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MaterialDetailRoute(materialId: materialId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final preview = find.text('Previsualizar PDF');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.byType(MaterialPdfPreviewScreen), findsOneWidget);
      final previewRequest = adapter.requests.singleWhere(
        (r) => r.uri.path == previewPath,
      );
      expect(
        previewRequest.uri,
        Uri.parse(
          'https://gateway.example.test$previewPath?versionId=$versionId',
        ),
      );
      await tester.tap(find.byKey(const Key('pdf_preview_back_button')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MaterialDetailScreen>(find.byType(MaterialDetailScreen))
            .materialId,
        materialId,
      );

      final controlFinder = find.byType(MaterialRatingControl);
      await tester.ensureVisible(controlFinder);
      expect(
        tester.widget<MaterialRatingControl>(controlFinder).rating,
        isNull,
      );
      await tester.tap(find.byTooltip('4 estrellas'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialRatingControl>(controlFinder).rating,
        isNull,
      );
      expect(
        find.byKey(const ValueKey('rating-error-banner-$materialId')),
        findsOneWidget,
      );

      rejectedRating = false;
      final retry = find.byKey(const ValueKey('rating-retry-$materialId'));
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(tester.widget<MaterialRatingControl>(controlFinder).rating, 4);
      expect(
        adapter.requests.where(
          (r) => r.method == 'PUT' && r.uri.path == ratingPath,
        ),
        hasLength(2),
      );

      final report = find.byKey(
        const ValueKey('report-material-detail-$materialId'),
      );
      await tester.ensureVisible(report);
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MaterialReportForm>(find.byType(MaterialReportForm))
            .materialId,
        materialId,
      );

      final motive = find.byType(DropdownButtonFormField<ReportMotive>);
      await tester.ensureVisible(motive);
      await tester.tap(motive);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recurso dañado o enlace roto').last);
      await tester.pumpAndSettle();
      final send = find.text('Enviar Reporte');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(
        adapter.requests.where(
          (r) => r.method == 'POST' && r.uri.path == reportPath,
        ),
        hasLength(1),
      );
      expect(find.text('Acceso prohibido'), findsOneWidget);
      expect(find.text('Reporte enviado'), findsNothing);
      expect(find.byType(MaterialReportForm), findsOneWidget);

      await session.clear();
      await tester.pumpAndSettle();
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      final signIn = find.text('Inicia sesión para enviar');
      expect(signIn, findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.ancestor(of: signIn, matching: find.byType(ElevatedButton)),
            )
            .onPressed,
        isNull,
      );
      expect(
        adapter.requests.where(
          (r) => r.method == 'POST' && r.uri.path == reportPath,
        ),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });

  group(
    'Issue #403: Integrar la previsualización de PDF en el detalle (S3-M16)',
    () {
      testWidgets(
        'Criterio 1 y 3: Un PDF autorizado se abre desde el detalle vía contrato público del Gateway (sin exponer MinIO) y vuelve a la pantalla anterior',
        (tester) async {
          final adapter = _PreviewGatewayAdapter()
            ..respondPdf(
              bytes: _buildSamplePdf(
                text: 'Teorema Fundamental del Calculo Integral',
              ),
              fileName: 'apuntes-calculo.pdf',
            );
          final files = _FakeFileHandler();
          final container = createContainer(adapter: adapter, files: files);
          final detail = materialDetailFromResponse(samplePdfDetailJson());

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
            ),
          );
          await tester.pumpAndSettle();

          // El botón "Previsualizar PDF" está visible junto con "Descargar Material"
          final previewBtn = find.text('Previsualizar PDF');
          await tester.ensureVisible(previewBtn);
          expect(previewBtn, findsOneWidget);
          expect(find.text('Descargar Material'), findsOneWidget);

          // Abrir el visor de PDF sin exigir descarga manual previa
          await tester.tap(previewBtn);
          await tester.pumpAndSettle();

          expect(find.byType(MaterialPdfPreviewScreen), findsOneWidget);
          expect(adapter.requests, hasLength(1));

          // Verifica que utiliza exclusivamente el contrato público del Gateway y no expone MinIO
          final request = adapter.requests.single;
          expect(request.method, 'GET');
          expect(
            request.uri.toString(),
            'https://gateway.example.test/api/v1/materials/$materialId/preview?versionId=$versionId',
          );
          expect(request.uri.toString().toLowerCase(), isNot(contains('minio')));
          expect(request.uri.toString(), isNot(contains('9000')));

          // El visor muestra el documento cargado sin haber disparado guardado de descarga
          expect(files.saveCalls, 0);
          expect(
            find.byKey(const Key('pdf_preview_document_canvas')),
            findsOneWidget,
          );
          expect(find.text('apuntes-calculo.pdf'), findsOneWidget);
          expect(
            tester.widget<PdfPageView>(find.byType(PdfPageView)).pageNumber,
            1,
          );

          // Volver a la pantalla anterior (Detalle)
          await tester.tap(find.byKey(const Key('pdf_preview_back_button')));
          await tester.pumpAndSettle();

          expect(find.byType(MaterialPdfPreviewScreen), findsNothing);
          expect(find.byType(MaterialDetailScreen), findsOneWidget);
          expect(find.text('Guía de Integrales Definidas'), findsOneWidget);
        },
      );

      testWidgets(
        'Criterio 2: El visor muestra estado de carga mientras recibe el stream y controla fallos de lectura o PDF inválido',
        (tester) async {
          final completer = Completer<ResponseBody>();
          final adapter = _PreviewGatewayAdapter()
            ..handler = (_) => completer.future;
          final container = createContainer(adapter: adapter);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                home: MaterialPdfPreviewScreen(
                  materialId: materialId,
                  versionId: versionId,
                  title: 'Apuntes en Carga',
                ),
              ),
            ),
          );
          await tester.pump();

          // Muestra indicador y mensaje de carga controlado
          expect(
            find.byKey(const Key('pdf_preview_loading_state')),
            findsOneWidget,
          );
          expect(
            find.text('Cargando previsualización del PDF...'),
            findsOneWidget,
          );

          // Si el servidor devuelve bytes corruptos (no PDF), muestra fallo de lectura controlado
          completer.complete(
            ResponseBody.fromBytes(
              Uint8List.fromList(utf8.encode('<html>No es un PDF</html>')),
              200,
              headers: {
                'content-type': ['application/pdf'],
              },
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('pdf_preview_error_state')),
            findsOneWidget,
          );
          expect(find.text('No se pudo leer el PDF'), findsOneWidget);
          expect(
            find.text(
              'El contenido recibido no corresponde a un documento PDF válido.',
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('pdf_preview_retry_button')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('pdf_preview_exit_button')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'Criterio 4: La previsualización no elimina ni altera el flujo de descarga existente (y no se muestra para LINK o formatos no-PDF)',
        (tester) async {
          final adapter = _PreviewGatewayAdapter()..respondPdf();
          final files = _FakeFileHandler();
          final container = createContainer(adapter: adapter, files: files);

          // 1. Para un material PDF publicado, previsualizar no altera materialDownloadProvider
          final pdfDetail = materialDetailFromResponse(samplePdfDetailJson());
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(home: MaterialDetailScreen(detail: pdfDetail)),
            ),
          );
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('Previsualizar PDF'));
          await tester.tap(find.text('Previsualizar PDF'));
          await tester.pumpAndSettle();

          // El estado de descarga permanece intacto (null) y sin archivos guardados
          expect(container.read(materialDownloadProvider).value, isNull);
          expect(files.saveCalls, 0);

          // Regresar al detalle y ejecutar la descarga independiente
          await tester.tap(find.byKey(const Key('pdf_preview_back_button')));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('Descargar Material'));
          await tester.tap(find.text('Descargar Material'));
          await tester.pumpAndSettle();

          expect(
            adapter.requests.last.uri.path,
            '/api/v1/materials/$materialId/download',
          );
          expect(files.saveCalls, 1);
          expect(find.text('Abrir archivo'), findsOneWidget);

          // 2. Para un documento Word (no PDF), conserva la descarga pero no ofrece Previsualizar PDF
          final wordDetail = materialDetailFromResponse(
            samplePdfDetailJson(
              mimeType:
                  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              originalFilename: 'informe.docx',
            ),
          );
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(home: MaterialDetailScreen(detail: wordDetail)),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Previsualizar PDF'), findsNothing);
          expect(find.text('Descargar Material'), findsOneWidget);
        },
      );

      testWidgets(
        'Muestra una página completa del motor PDF a la vez y permite cambiar de página sin otra solicitud',
        (tester) async {
          final adapter = _PreviewGatewayAdapter()..respondPdf();
          final container = createContainer(adapter: adapter, pageCount: 2);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                home: MaterialPdfPreviewScreen(materialId: materialId),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final pageView = find.byType(PdfPageView);
          expect(pageView, findsOneWidget);
          expect(tester.widget<PdfPageView>(pageView).pageNumber, 1);
          expect(find.text('1 / 2'), findsOneWidget);

          await tester.tap(find.byKey(const Key('pdf_preview_next_page_button')));
          await tester.pumpAndSettle();

          expect(pageView, findsOneWidget);
          expect(tester.widget<PdfPageView>(pageView).pageNumber, 2);
          expect(find.text('2 / 2'), findsOneWidget);
          expect(adapter.requests, hasLength(1));

          await tester.tap(find.byKey(const Key('pdf_preview_prev_page_button')));
          await tester.pumpAndSettle();

          expect(tester.widget<PdfPageView>(pageView).pageNumber, 1);
          expect(adapter.requests, hasLength(1));
        },
      );
    },
  );

  group(
    'Issue #404: Manejar acceso denegado y vencimiento del acceso al archivo (S3-M17)',
    () {
      testWidgets(
        'Criterio 1 y 4 (Acceso denegado - 403): Muestra mensaje controlado de permisos insuficientes, no reintenta automáticamente y permite salir del visor',
        (tester) async {
          final adapter = _PreviewGatewayAdapter()
            ..respondError(
              403,
              message: 'Permisos insuficientes para previsualizar.',
            );
          final container = createContainer(adapter: adapter);
          final detail = materialDetailFromResponse(samplePdfDetailJson());

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
            ),
          );
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('Previsualizar PDF'));
          await tester.tap(find.text('Previsualizar PDF'));
          await tester.pumpAndSettle();

          // Solo 1 petición realizada (sin reintentos automáticos ni rutas internas de MinIO)
          expect(adapter.requests, hasLength(1));
          expect(
            find.byKey(const Key('pdf_preview_error_state')),
            findsOneWidget,
          );
          expect(find.text('Acceso denegado'), findsOneWidget);
          expect(
            find.text(
              'Acceso denegado. No tienes permisos suficientes para previsualizar este archivo.',
            ),
            findsOneWidget,
          );

          // Permite salir del visor y regresar al detalle
          final exitBtn = find.byKey(const Key('pdf_preview_exit_button'));
          expect(exitBtn, findsOneWidget);
          await tester.tap(exitBtn);
          await tester.pumpAndSettle();

          expect(find.byType(MaterialPdfPreviewScreen), findsNothing);
          expect(find.byType(MaterialDetailScreen), findsOneWidget);
        },
      );

      testWidgets(
        'Criterio 2 y 3 (Sesión o acceso vencido - 401): Invalida la credencial vencida, ofrece retorno al login sin bucle infinito y se recupera tras iniciar sesión',
        (tester) async {
          final storage = MemorySessionStorage();
          final sessionController = SessionController(storage);
          final gen = sessionController.beginLogin();
          final activeSession = AuthSession.fromLogin(
            loginFixture(),
            DateTime.now().toUtc(),
          );
          await sessionController.accept(activeSession, gen);

          final adapter = _PreviewGatewayAdapter()
            ..respondError(401, message: 'JWT expirado o inválido');
          final container = createContainer(
            adapter: adapter,
            session: sessionController,
          );
          addTearDown(sessionController.dispose);

          var navigatedToLogin = false;
          final router = GoRouter(
            initialLocation: '/preview',
            routes: [
              GoRoute(
                path: '/preview',
                builder: (context, state) => const MaterialPdfPreviewScreen(
                  materialId: materialId,
                  versionId: versionId,
                  isAdmin: true,
                ),
              ),
              GoRoute(
                path: '/login',
                builder: (context, state) {
                  navigatedToLogin = true;
                  return const Scaffold(body: Text('Pantalla de Login'));
                },
              ),
            ],
          );
          addTearDown(router.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(routerConfig: router),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Se envió el token Bearer por Gateway (/materials/admin/:id/preview) y recibió 401
          expect(adapter.requests, hasLength(1));
          expect(
            adapter.requests.single.uri.path,
            '/api/v1/materials/admin/$materialId/preview',
          );
          expect(
            adapter.requests.single.headers['Authorization'],
            'Bearer ${activeSession.accessToken}',
          );

          // 2. El interceptor revocó la sesión local y el visor muestra estado de sesión vencida sin reintentar
          expect(sessionController.current, isNull);
          expect(sessionController.needsSignIn, isTrue);
          expect(find.text('Sesión o acceso vencido'), findsOneWidget);
          expect(
            find.text(
              'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
            ),
            findsOneWidget,
          );

          // 3. El botón "Iniciar sesión" redirige al acceso según el contrato disponible
          final loginBtn = find.byKey(
            const Key('pdf_preview_login_recovery_button'),
          );
          expect(loginBtn, findsOneWidget);
          await tester.tap(loginBtn);
          await tester.pumpAndSettle();

          expect(navigatedToLogin, isTrue);
          expect(find.text('Pantalla de Login'), findsOneWidget);
          expect(adapter.requests, hasLength(1));
        },
      );

      testWidgets(
        'Criterio 3 y 4 (Recurso no disponible - 404 y recuperación controlada): Muestra archivo no disponible sin consultar MinIO y permite reintento manual único o salir',
        (tester) async {
          final adapter = _PreviewGatewayAdapter()
            ..respondError(
              404,
              message:
                  ' ObjectNotFoundError: storageKey materials/internal-key-2 in MinIO:9000 ',
            );
          final container = createContainer(adapter: adapter);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                home: MaterialPdfPreviewScreen(
                  materialId: materialId,
                  versionId: versionId,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Verifica que se hizo 1 sola petición y no se filtraron términos internos de MinIO
          expect(adapter.requests, hasLength(1));
          expect(find.text('Archivo no disponible'), findsOneWidget);
          expect(
            find.text(
              'El archivo PDF solicitado no está disponible para previsualización.',
            ),
            findsOneWidget,
          );
          expect(find.textContaining('MinIO'), findsNothing);
          expect(find.textContaining('internal-key'), findsNothing);

          // 2. Si el archivo vuelve a estar disponible, el usuario puede reintentar manualmente
          adapter.respondPdf(
            bytes: _buildSamplePdf(text: 'Documento recuperado tras reintento'),
            fileName: 'recuperado.pdf',
          );

          await tester.tap(find.byKey(const Key('pdf_preview_retry_button')));
          await tester.pumpAndSettle();

          expect(adapter.requests, hasLength(2));
          expect(
            find.byKey(const Key('pdf_preview_document_canvas')),
            findsOneWidget,
          );
          expect(find.text('recuperado.pdf'), findsOneWidget);
          expect(
            tester.widget<PdfPageView>(find.byType(PdfPageView)).pageNumber,
            1,
          );
        },
      );

      testWidgets(
        'Mapeo exhaustivo de códigos HTTP (400, 401, 403, 404, 415, 502, 503, 504): cada código muestra su alerta y mensaje correspondiente',
        (tester) async {
          final cases = <({int code, String title, String message})>[
            (
              code: 400,
              title: 'No se pudo leer el PDF',
              message:
                  'La solicitud de previsualización es inválida (verifica el identificador del material o versión).',
            ),
            (
              code: 401,
              title: 'Sesión o acceso vencido',
              message:
                  'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
            ),
            (
              code: 403,
              title: 'Acceso denegado',
              message:
                  'Acceso denegado. No tienes permisos suficientes para previsualizar este archivo.',
            ),
            (
              code: 404,
              title: 'Archivo no disponible',
              message:
                  'El archivo PDF solicitado no está disponible para previsualización.',
            ),
            (
              code: 415,
              title: 'No se pudo leer el PDF',
              message:
                  'El formato del archivo no es compatible con el visor de PDF.',
            ),
            (
              code: 502,
              title: 'Previsualización no disponible',
              message:
                  'El servicio de materiales no está disponible a través del Gateway. Intenta nuevamente.',
            ),
            (
              code: 503,
              title: 'Previsualización no disponible',
              message:
                  'El almacenamiento de archivos no está disponible temporalmente. Intenta nuevamente.',
            ),
            (
              code: 504,
              title: 'Previsualización no disponible',
              message:
                  'El servidor tardó demasiado en responder al cargar el PDF. Intenta nuevamente.',
            ),
          ];

          for (final c in cases) {
            final adapter = _PreviewGatewayAdapter()..respondError(c.code);
            final container = createContainer(adapter: adapter);

            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  home: MaterialPdfPreviewScreen(
                    key: ValueKey('preview-${c.code}'),
                    materialId: materialId,
                    versionId: versionId,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              find.text(c.title),
              findsOneWidget,
              reason: 'Falta título para HTTP ${c.code}',
            );
            expect(
              find.text('Código HTTP ${c.code}'),
              findsOneWidget,
              reason: 'Falta badge de código para HTTP ${c.code}',
            );
            expect(
              find.text(c.message),
              findsOneWidget,
              reason: 'Falta mensaje de alerta para HTTP ${c.code}',
            );
            expect(
              find.byKey(const Key('pdf_preview_exit_button')),
              findsOneWidget,
            );
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          }
        },
      );

      testWidgets(
        'Regresión expiración en vuelo: si la sesión expira durante la carga, cancela el CancelToken y un 200 tardío NO abre el documento ni borra el aviso',
        (tester) async {
          final now = DateTime.now().toUtc();
          var clock = now;
          final storage = MemorySessionStorage();
          final sessionController = SessionController(
            storage,
            now: () => clock,
          );
          final activeSession = AuthSession.fromLogin(
            loginFixture(now: now),
            now,
          );
          final accepted = await sessionController.accept(
            activeSession,
            sessionController.beginLogin(),
          );
          expect(accepted, isTrue);

          final late200Completer = Completer<ResponseBody>();
          CancelToken? observedCancelToken;

          final adapter = _PreviewGatewayAdapter()
            ..handler = (options) async {
              observedCancelToken = options.cancelToken;
              return late200Completer.future;
            };

          final container = createContainer(
            adapter: adapter,
            session: sessionController,
          );
          addTearDown(sessionController.dispose);

          // Iniciamos la carga directamente en el notifier y montamos la pantalla
          final loadFuture = container
              .read(materialPreviewProvider.notifier)
              .loadPreview(
                materialId,
                versionId: versionId,
                admin: true,
              );

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                home: MaterialPdfPreviewScreen(
                  key: ValueKey('expiry-in-flight'),
                  materialId: materialId,
                  versionId: versionId,
                  isAdmin: true,
                ),
              ),
            ),
          );
          for (var i = 0; i < 10 && adapter.requests.isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
          }

          // 1. La petición está en vuelo y recibió el CancelToken del notifier
          expect(adapter.requests, hasLength(1));
          expect(observedCancelToken, isNotNull);
          expect(observedCancelToken!.isCancelled, isFalse);
          expect(
            find.byKey(const Key('pdf_preview_loading_state')),
            findsOneWidget,
          );

          // 2. La sesión expira mientras la carga sigue pendiente
          clock = activeSession.expiresAt;
          expect(sessionController.current, isNull);
          await tester.pump();
          await tester.pump();

          // El visor pasa de inmediato al aviso de sesión vencida y cancela el CancelToken
          expect(observedCancelToken!.isCancelled, isTrue);
          expect(find.text('Sesión o acceso vencido'), findsOneWidget);
          expect(
            find.text(
              'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('pdf_preview_document_canvas')),
            findsNothing,
          );

          // 3. Llega un 200 tardío del servidor con un PDF válido
          late200Completer.complete(
            ResponseBody.fromBytes(
              _buildSamplePdf(text: 'Contenido privado que no debe mostrarse'),
              200,
              headers: {
                'content-type': ['application/pdf'],
              },
            ),
          );
          expect(await loadFuture, isNull);
          await tester.pumpAndSettle();

          // El 200 tardío fue descartado: el documento NO se abre y el aviso de sesión vencida permanece intacto
          expect(
            find.byKey(const Key('pdf_preview_document_canvas')),
            findsNothing,
          );
          expect(
            find.textContaining('Contenido privado que no debe mostrarse'),
            findsNothing,
          );
          expect(find.text('Sesión o acceso vencido'), findsOneWidget);
          expect(
            find.text(
              'Tu sesión o el acceso al archivo ha expirado. Inicia sesión nuevamente para continuar.',
            ),
            findsOneWidget,
          );
        },
      );
    },
  );
}
