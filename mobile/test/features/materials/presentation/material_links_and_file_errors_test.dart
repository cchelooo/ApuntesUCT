import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apuntesuct_mobile/core/errors/api_exception.dart';
import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/session/session_storage.dart';
import 'package:apuntesuct_mobile/features/materials/data/dio_material_repository.dart';
import 'package:apuntesuct_mobile/features/materials/data/material_detail_response.dart';
import 'package:apuntesuct_mobile/features/materials/data/material_file_handler.dart';
import 'package:apuntesuct_mobile/features/materials/domain/material_content_policy.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_version.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_download_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_external_link_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_pdf_preview_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_download_actions.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeFileHandler implements MaterialFileHandler {
  Object? saveError;
  Object? openError;
  int saveCalls = 0;
  int openCalls = 0;
  String? lastOpenedPath;
  String? lastOpenedMime;

  @override
  Future<String> save(MaterialDownload download) async {
    saveCalls++;
    if (saveError != null) throw saveError!;
    return '/cache/test/${download.fileName}';
  }

  @override
  Future<void> open(String path, String mimeType) async {
    openCalls++;
    lastOpenedPath = path;
    lastOpenedMime = mimeType;
    if (openError != null) throw openError!;
  }
}

class _StubDownloadRepository extends DioMaterialRepository {
  _StubDownloadRepository(this.onDownload) : super(ApiClient());

  final Future<MaterialDownload> Function(String id, String? versionId)
  onDownload;

  @override
  Future<MaterialDownload> download(
    String materialId, {
    String? versionId,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) => onDownload(materialId, versionId);
}

void main() {
  const materialUuid = 'c0bc574d-41a6-4cb6-9b0f-d3c48b216441';
  const versionUuid = '05f1c65a-1f3a-4d8e-8c2d-2f8b1a987654';

  group('Issue #405: Política de enlaces externos y formatos (S3-M18)', () {
    test('permite enlaces http y https con dominio público válido', () {
      final httpsResult = validateMaterialExternalLink(
        'https://docs.uct.cl/apuntes/calculo?unidad=2#teorema',
      );
      expect(httpsResult.isSafe, isTrue);
      expect(
        httpsResult.uri.toString(),
        'https://docs.uct.cl/apuntes/calculo?unidad=2#teorema',
      );

      final httpResult = validateMaterialExternalLink(
        'http://ocw.mit.edu/courses/mathematics',
      );
      expect(httpResult.isSafe, isTrue);
    });

    test('bloquea esquemas no permitidos, credenciales, hosts privados y URLs firmadas', () {
      const unsafeLinks = [
        'javascript:alert(1)',
        'data:text/html,<script>alert(1)</script>',
        'file:///etc/passwd',
        'ftp://files.example.org/apuntes.pdf',
        'intent://scan/#Intent;end',
        '//example.org/relative',
        'https://user:secret@example.org/doc',
        'http://localhost:3000/api',
        'http://minio:9000/apuntes/file.pdf',
        'http://127.0.0.1/doc',
        'http://[::1]/doc',
        'https://service.internal/file',
        'https://printer.local/doc',
        'https://storage.example.org/file.pdf?X-Amz-Signature=abc123',
        'https://storage.example.org/file.pdf?X-Goog-Signature=xyz',
        'https://storage.example.org/file.pdf?AWSAccessKeyId=AKIA',
        'https://example.org/path with spaces',
        r'https://example.org/back\slash',
      ];

      for (final raw in unsafeLinks) {
        final validation = validateMaterialExternalLink(raw);
        expect(
          validation.isUnsafe,
          isTrue,
          reason: 'Debe bloquear enlace inseguro: $raw',
        );
        expect(validation.reason, isNotNull);
        expect(validation.uri, isNull);
      }

      expect(validateMaterialExternalLink(null).isAbsent, isTrue);
      expect(validateMaterialExternalLink('   ').isAbsent, isTrue);
    });

    test(
      'no lanza excepción y bloquea enlaces con query en codificación antigua no interpretable',
      () {
        const legacyQueryLinks = [
          'https://docs.uct.cl/buscar?q=c%E1lculo',
          'https://example.org/search?tema=%F1',
          'https://example.org/search?%E9=1',
          'https://example.org/search?X-Amz-Signature=abc&q=%E1',
          'https://example.org/search?q=%FF',
          'https://example.org/search?q=%80',
        ];

        for (final raw in legacyQueryLinks) {
          final validation = validateMaterialExternalLink(raw);
          expect(
            validation.isUnsafe,
            isTrue,
            reason: 'Debe rechazar sin lanzar excepción: $raw',
          );
          expect(validation.uri, isNull);
          expect(validation.reason, contains('no se puede interpretar'));
        }

        final utf8QueryResult = validateMaterialExternalLink(
          'https://docs.uct.cl/buscar?q=c%C3%A1lculo',
        );
        expect(utf8QueryResult.isSafe, isTrue);
        expect(
          utf8QueryResult.uri.toString(),
          'https://docs.uct.cl/buscar?q=c%C3%A1lculo',
        );
      },
    );

    test('clasifica PDF, LINK, formatos sin visor y falla cerrado cuando falta MIME/nombre', () {
      final pdfDetail = materialDetailFromResponse({
        'id': materialUuid,
        'title': 'Guía PDF',
        'materialType': 'DOCUMENT',
        'status': 'PUBLISHED',
        'currentVersion': {
          'id': versionUuid,
          'versionNumber': 1,
          'originalFilename': 'guia.pdf',
          'mimeType': 'application/pdf; charset=utf-8',
          'fileSize': '1024',
        },
      });
      expect(classifyMaterialContent(pdfDetail), MaterialContentKind.pdfPreviewable);
      expect(pdfDetail.isPdfPreviewable, isTrue);
      expect(pdfDetail.currentVersion!.isPdf, isTrue);

      final docxDetail = materialDetailFromResponse({
        'id': materialUuid,
        'title': 'Informe Word',
        'materialType': 'DOCUMENT',
        'status': 'PUBLISHED',
        'currentVersion': {
          'id': versionUuid,
          'versionNumber': 1,
          'originalFilename': 'informe.docx',
          'mimeType':
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'fileSize': '2048',
        },
      });
      expect(
        classifyMaterialContent(docxDetail),
        MaterialContentKind.nonPreviewableFile,
      );
      expect(docxDetail.isPdfPreviewable, isFalse);
      expect(materialDetailFormatLabel(docxDetail), 'Word (.docx)');

      final pptxDetail = materialDetailFromResponse({
        'id': materialUuid,
        'title': 'Diapositivas',
        'materialType': 'PRESENTATION',
        'status': 'PUBLISHED',
        'currentVersion': {
          'id': versionUuid,
          'versionNumber': 1,
          'originalFilename': 'clase1.pptx',
          'mimeType':
              'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          'fileSize': '4096',
        },
      });
      expect(
        classifyMaterialContent(pptxDetail),
        MaterialContentKind.nonPreviewableFile,
      );
      expect(materialDetailFormatLabel(pptxDetail), 'PowerPoint (.pptx)');

      // Falla cerrado: sin MIME, nombre ni fileType NO ofrece visor PDF
      final unknownDetail = MaterialDetail(
        summary: const MaterialSummary(
          id: materialUuid,
          title: 'Sin metadatos de formato',
          materialType: 'DOCUMENT',
          status: 'PUBLISHED',
          fileType: '',
        ),
        versions: const [
          MaterialVersion(
            id: versionUuid,
            materialId: materialUuid,
            versionNumber: 1,
          ),
        ],
        currentVersionId: versionUuid,
      );
      expect(unknownDetail.isPdfPreviewable, isFalse);
      expect(unknownDetail.currentVersion!.isPdf, isFalse);
      expect(
        classifyMaterialContent(unknownDetail),
        MaterialContentKind.nonPreviewableFile,
      );

      final linkDetail = materialDetailFromResponse({
        'id': materialUuid,
        'title': 'Repositorio externo',
        'materialType': 'LINK',
        'status': 'PUBLISHED',
        'externalLink': 'https://docs.uct.cl/curso',
        'currentVersion': null,
      });
      expect(classifyMaterialContent(linkDetail), MaterialContentKind.externalLink);
    });

    test('sanitiza errores internos de almacenamiento y mapea códigos HTTP completos', () {
      expect(
        materialFileErrorMessage(
          ApiException(
            message: 'connect ECONNREFUSED http://minio:9000/storageKey',
            statusCode: 500,
          ),
        ),
        isNot(contains('minio')),
      );
      expect(
        materialFileErrorMessage(
          ApiException(message: 'Unsupported Media Type', statusCode: 415),
        ),
        contains('formato de archivo no es compatible'),
      );
      expect(
        materialFileErrorMessage(
          ApiException(message: 'Gateway Timeout', statusCode: 504),
        ),
        contains('tardó demasiado'),
      );
      expect(
        materialFileErrorMessage(
          ApiException(message: 'Bad Request', statusCode: 400),
        ),
        contains('no es válida'),
      );
    });
  });

  group('Issue #405: Validación de descargas vacías y MIME normalizado', () {
    test('DioMaterialRepository.download normaliza MIME y rechaza archivos de 0 bytes', () async {
      final emptyAdapter = _StubHttpAdapter(
        (_) async => ResponseBody.fromBytes(
          const [],
          200,
          headers: {
            'content-type': ['application/pdf; charset=utf-8'],
          },
        ),
      );
      final dioEmpty = Dio(BaseOptions(baseUrl: 'https://gw.test/api/v1'))
        ..httpClientAdapter = emptyAdapter;
      addTearDown(() => dioEmpty.close(force: true));

      await expectLater(
        DioMaterialRepository(ApiClient(customDio: dioEmpty)).download(materialUuid),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('vacío o dañado'),
          ),
        ),
      );

      final validAdapter = _StubHttpAdapter(
        (_) async => ResponseBody.fromBytes(
          Uint8List.fromList([1, 2, 3, 4]),
          200,
          headers: {
            'content-type': [
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document; charset=binary',
            ],
            'content-disposition': ['attachment; filename="apunte.docx"'],
          },
        ),
      );
      final dioValid = Dio(BaseOptions(baseUrl: 'https://gw.test/api/v1'))
        ..httpClientAdapter = validAdapter;
      addTearDown(() => dioValid.close(force: true));

      final downloaded = await DioMaterialRepository(
        ApiClient(customDio: dioValid),
      ).download(materialUuid);
      expect(
        downloaded.mimeType,
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(downloaded.fileName, 'apunte.docx');
    });

    test('NativeMaterialFileHandler.save rechaza bytes vacíos sin escribir archivo', () async {
      final cache = await Directory.systemTemp.createTemp('empty-check-');
      addTearDown(() => cache.delete(recursive: true));

      final handler = NativeMaterialFileHandler(
        temporaryDirectory: () async => cache,
      );
      await expectLater(
        handler.save(
          MaterialDownload(
            bytes: const [],
            fileName: 'vacio.docx',
            mimeType:
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          ),
        ),
        throwsA(
          isA<MaterialFileException>().having(
            (e) => e.message,
            'message',
            contains('vacío o dañado'),
          ),
        ),
      );
      expect(cache.listSync(), isEmpty);
    });
  });

  group('Issue #405: Comportamiento de detalle por tipo de contenido y errores', () {
    testWidgets(
      'Material LINK válido muestra acción "Abrir enlace externo", oculta descarga/PDF y abre URI validada',
      (tester) async {
        final openedUris = <Uri>[];
        final detail = materialDetailFromResponse({
          'id': materialUuid,
          'title': 'Documentación Oficial Dart',
          'materialType': 'LINK',
          'status': 'PUBLISHED',
          'externalLink': 'https://dart.dev/guides',
          'currentVersion': null,
          'versions': <Object>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              materialExternalLinkOpenerProvider.overrideWithValue((uri) async {
                openedUris.add(uri);
                return true;
              }),
            ],
            child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Previsualizar PDF'), findsNothing);
        expect(find.text('Descargar Material'), findsNothing);
        expect(find.text('Enlace'), findsOneWidget);
        expect(find.text('https://dart.dev/guides'), findsOneWidget);

        final openBtn = find.byKey(
          const ValueKey('open-external-link-$materialUuid'),
        );
        await tester.ensureVisible(openBtn);
        await tester.tap(openBtn);
        await tester.pumpAndSettle();

        expect(openedUris, [Uri.parse('https://dart.dev/guides')]);
        expect(
          find.byKey(const ValueKey('external-link-error-$materialUuid')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Fallo al abrir enlace externo (false o excepción) explica el error sin cerrar la app',
      (tester) async {
        final detail = materialDetailFromResponse({
          'id': materialUuid,
          'title': 'Enlace con error de apertura',
          'materialType': 'LINK',
          'status': 'PUBLISHED',
          'externalLink': 'https://docs.uct.cl/guia',
          'currentVersion': null,
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              materialExternalLinkOpenerProvider.overrideWithValue(
                (_) async => false,
              ),
            ],
            child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        final openBtn = find.byKey(
          const ValueKey('open-external-link-$materialUuid'),
        );
        await tester.ensureVisible(openBtn);
        await tester.tap(openBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('external-link-error-$materialUuid')),
          findsOneWidget,
        );
        expect(
          find.textContaining('No se encontró un navegador compatible'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Enlace con esquema inseguro (javascript:) queda bloqueado y nunca se abre',
      (tester) async {
        var openerCalled = false;
        final detail = materialDetailFromResponse({
          'id': materialUuid,
          'title': 'Enlace malicioso',
          'materialType': 'LINK',
          'status': 'PUBLISHED',
          'externalLink': 'javascript:alert(1)',
          'currentVersion': null,
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              materialExternalLinkOpenerProvider.overrideWithValue((_) async {
                openerCalled = true;
                return true;
              }),
            ],
            child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('external-link-blocked-$materialUuid')),
          findsOneWidget,
        );
        expect(find.text('Enlace bloqueado por seguridad'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('open-external-link-$materialUuid')),
          findsNothing,
        );
        expect(openerCalled, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Enlace con texto de búsqueda en codificación antigua no rompe el detalle y muestra aviso',
      (tester) async {
        var openerCalled = false;
        final detail = materialDetailFromResponse({
          'id': materialUuid,
          'title': 'Buscador legado de cálculo',
          'description': 'Recurso externo con query en Latin-1.',
          'materialType': 'LINK',
          'status': 'PUBLISHED',
          'externalLink': 'https://docs.uct.cl/buscar?q=c%E1lculo',
          'currentVersion': null,
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              materialExternalLinkOpenerProvider.overrideWithValue((_) async {
                openerCalled = true;
                return true;
              }),
            ],
            child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Buscador legado de cálculo'), findsOneWidget);
        expect(
          find.text('Recurso externo con query en Latin-1.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('external-link-blocked-$materialUuid')),
          findsOneWidget,
        );
        expect(
          find.textContaining('no se puede interpretar'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('open-external-link-$materialUuid')),
          findsNothing,
        );
        expect(openerCalled, isFalse);
      },
    );

    testWidgets(
      'Material LINK sin externalLink muestra aviso controlado sin acción rota',
      (tester) async {
        final detail = materialDetailFromResponse({
          'id': materialUuid,
          'title': 'Enlace retirado',
          'materialType': 'LINK',
          'status': 'PUBLISHED',
          'externalLink': null,
          'currentVersion': null,
        });

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('external-link-unavailable-$materialUuid')),
          findsOneWidget,
        );
        expect(find.text('Enlace externo no disponible'), findsOneWidget);
        expect(find.text('Abrir enlace externo'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Formato sin previsualización (DOCX) explica por qué no tiene visor y mantiene descarga/apertura externa',
      (tester) async {
        final files = _FakeFileHandler();
        final repo = _StubDownloadRepository(
          (_, _) async => MaterialDownload(
            bytes: Uint8List.fromList([80, 75, 3, 4]),
            fileName: 'taller.docx',
            mimeType:
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          ),
        );
        final detail = materialDetailFromResponse({
          'id': materialUuid,
          'title': 'Taller de Álgebra',
          'materialType': 'DOCUMENT',
          'status': 'PUBLISHED',
          'currentVersion': {
            'id': versionUuid,
            'versionNumber': 1,
            'originalFilename': 'taller.docx',
            'mimeType':
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'fileSize': '8192',
          },
          'versions': [
            {
              'id': versionUuid,
              'versionNumber': 1,
              'originalFilename': 'taller.docx',
              'mimeType':
                  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              'fileSize': '8192',
            },
          ],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dioMaterialRepositoryProvider.overrideWithValue(repo),
              materialFileHandlerProvider.overrideWithValue(files),
            ],
            child: MaterialApp(home: MaterialDetailScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Previsualizar PDF'), findsNothing);
        expect(
          find.byKey(
            const ValueKey('non-previewable-format-notice-$materialUuid'),
          ),
          findsOneWidget,
        );
        expect(
          find.text('Vista previa no disponible para Word (.docx)'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Descargar Material'));
        await tester.tap(find.text('Descargar Material'));
        await tester.pumpAndSettle();

        expect(find.text('Abrir archivo'), findsOneWidget);
        await tester.ensureVisible(find.text('Abrir archivo'));
        await tester.tap(find.text('Abrir archivo'));
        await tester.pumpAndSettle();

        expect(files.openCalls, 1);
        expect(
          files.lastOpenedMime,
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Error HTTP 415 en descarga muestra explicación clara sin cerrar la app',
      (tester) async {
        final files = _FakeFileHandler();
        final repo = _StubDownloadRepository(
          (_, _) async => throw ApiException(
            message: 'Unsupported media type',
            statusCode: 415,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dioMaterialRepositoryProvider.overrideWithValue(repo),
              materialFileHandlerProvider.overrideWithValue(files),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: MaterialDownloadActions(
                  materialId: materialUuid,
                  versionId: versionUuid,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Descargar Material'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Este formato de archivo no es compatible con la operación solicitada.',
          ),
          findsWidgets,
        );
        expect(files.saveCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MaterialPdfPreviewScreen ofrece alternativa de descarga externa cuando el PDF falla al leerse',
      (tester) async {
        final files = _FakeFileHandler();
        final session = SessionController(MemorySessionStorage());
        addTearDown(session.dispose);

        final adapter = _StubHttpAdapter((options) async {
          if (options.path.endsWith('/preview')) {
            return ResponseBody.fromBytes(
              utf8.encode('archivo corrupto no pdf'),
              200,
              headers: {
                'content-type': ['application/pdf'],
              },
            );
          }
          if (options.path.endsWith('/download')) {
            return ResponseBody.fromBytes(
              Uint8List.fromList(utf8.encode('%PDF-1.7\nfallback')),
              200,
              headers: {
                'content-type': ['application/pdf'],
                'content-disposition': ['attachment; filename="respaldo.pdf"'],
              },
            );
          }
          return ResponseBody.fromString('Not found', 404);
        });

        final dio = Dio(
          BaseOptions(baseUrl: 'https://gateway.example.test/api/v1'),
        )..httpClientAdapter = adapter;
        addTearDown(() => dio.close(force: true));

        final apiClient = ApiClient(
          baseUrl: 'https://gateway.example.test/api/v1',
          customDio: dio,
          session: session,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionControllerProvider.overrideWithValue(session),
              apiclientProvider.overrideWithValue(apiClient),
              materialFileHandlerProvider.overrideWithValue(files),
            ],
            child: const MaterialApp(
              home: MaterialPdfPreviewScreen(
                materialId: materialUuid,
                versionId: versionUuid,
                title: 'Guía dañada',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pdf_preview_error_state')),
          findsOneWidget,
        );
        final fallbackBtn = find.byKey(
          const Key('pdf_preview_download_fallback_button'),
        );
        expect(fallbackBtn, findsOneWidget);

        await tester.ensureVisible(fallbackBtn);
        await tester.tap(fallbackBtn);
        await tester.pumpAndSettle();

        expect(files.saveCalls, 1);
        expect(files.openCalls, 1);
        expect(
          find.byKey(const Key('pdf_preview_download_fallback_status')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LINK y DOCX se renderizan sin overflow en 320px en tema claro y oscuro',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final details = [
          materialDetailFromResponse({
            'id': materialUuid,
            'title': 'Enlace externo largo para pantalla angosta',
            'materialType': 'LINK',
            'status': 'PUBLISHED',
            'externalLink':
                'https://repositorio.uct.cl/facultad/ingenieria/calculo/guia-completa-2026',
            'currentVersion': null,
          }),
          materialDetailFromResponse({
            'id': materialUuid,
            'title': 'Presentación PowerPoint de Sistemas Distribuidos',
            'materialType': 'PRESENTATION',
            'status': 'PUBLISHED',
            'currentVersion': {
              'id': versionUuid,
              'versionNumber': 1,
              'originalFilename': 'clase-sistemas-distribuidos.pptx',
              'mimeType':
                  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
              'fileSize': '12000',
            },
          }),
        ];

        for (final theme in [ThemeData.light(), ThemeData.dark()]) {
          for (final detail in details) {
            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: theme,
                  home: MaterialDetailScreen(detail: detail),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });
}
