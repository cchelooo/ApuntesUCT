import 'dart:convert';
import 'dart:typed_data';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/core/widgets/app_text_field.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_status.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_upload_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_detail_route.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_upload_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/validation/material_upload_validation.dart';
import 'package:apuntesuct_mobile/main.dart' as app;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('RUN_ANDROID_PUBLICATION_QA');
  const fixtureId = String.fromEnvironment('EXPECTED_MATERIAL_ID');
  const pdfBase64 = String.fromEnvironment('QA_PDF_BASE64');

  testWidgets('Android publica un PDF, agrega una versión y cierra sesión', (
    tester,
  ) async {
    expect(fixtureId, isNotEmpty);
    expect(pdfBase64, isNotEmpty);
    final pdf = base64Decode(pdfBase64);
    // Esta cuenta y este PDF pertenecen al stack desechable start_gateway_smoke.
    final container = ProviderContainer();
    final client = container.read(apiclientProvider);
    final session = container.read(sessionControllerProvider);
    final gateway = Uri.parse(client.dio.options.baseUrl);
    expect(gateway.host, '10.0.2.2');
    final responses = <String>[];
    const versionPath = '/api/v1/materials/$fixtureId/versions';
    Map<String, dynamic>? createdVersion;
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          final request = response.requestOptions;
          if (request.uri.origin == gateway.origin) {
            responses.add(
              '${request.method} ${request.uri.path} ${response.statusCode}',
            );
          }
          if (request.method == 'POST' && request.uri.path == versionPath) {
            createdVersion = response.data as Map<String, dynamic>;
          }
          handler.next(response);
        },
      ),
    );
    addTearDown(container.dispose);

    Widget scoped(Widget child) =>
        UncontrolledProviderScope(container: container, child: child);

    await tester.pumpWidget(scoped(const app.MyApp()));
    app.appRouter.go('/login');
    await _waitFor(tester, () => find.text('Ingresar').evaluate().isNotEmpty);
    await tester.enterText(find.byType(TextFormField).at(0), 'qa278');
    await tester.enterText(find.byType(TextFormField).at(1), 'ApuntesQA2026!');
    await _tap(tester, find.text('Ingresar'));
    await _waitFor(
      tester,
      () => responses.contains('POST /api/v1/auth/login 200'),
    );
    await _waitFor(tester, () => session.current?.user.role == 'STUDENT');

    MaterialPickedFile file(String name, Uint8List bytes) => MaterialPickedFile(
      fileName: name,
      sizeBytes: bytes.length,
      mimeType: 'application/pdf',
      bytes: bytes,
    );

    const selectFile = 'Seleccionar archivo (PDF, Word, PPT · máx. 15 MB)';
    const title = 'Publicación Android QA 427';
    await tester.pumpWidget(
      scoped(
        MaterialApp(
          home: MaterialUploadScreen(
            pickFile: () async => file('qa427.pdf', pdf),
          ),
        ),
      ),
    );
    await _tap(tester, find.text(selectFile));
    await _enter(tester, 'Título', title);
    await _select(tester, 'upload-university-', 'Universidad QA278');
    await _select(tester, 'upload-career-', 'Carrera QA278');
    await _select(tester, 'upload-subject-', 'Asignatura QA278');
    await _enter(tester, 'Año', '2026');
    await _tap(tester, find.byType(DropdownButtonFormField<String>));
    await _tap(tester, find.text('Documento').last);
    await _tap(tester, find.text('Subir material'));
    await _waitFor(
      tester,
      () => container.read(materialUploadProvider).isSuccess,
    );
    final created = container.read(materialUploadProvider).created!;
    expect(created.summary.title, title);
    expect(created.summary.reviewStatus, MaterialStatus.pendingReview);
    expect(created.summary.id, isNotEmpty);
    expect(created.summary.id, isNot(fixtureId));
    expect(responses, contains('POST /api/v1/materials 201'));

    // El detalle público solo abre publicados. La versión se agrega al PDF
    // publicado de la misma cuenta que preparó el stack desechable.
    final versionBytes = Uint8List.fromList([...pdf, 10]);
    await tester.pumpWidget(
      scoped(
        MaterialApp(
          home: MaterialDetailRoute(
            materialId: fixtureId,
            versionPickFile: () async => file('qa427-v2.pdf', versionBytes),
          ),
        ),
      ),
    );
    final uploadVersion = find.text('Subir nueva versión');
    await _waitFor(tester, () => uploadVersion.evaluate().isNotEmpty);
    await _tap(tester, uploadVersion);
    await _tap(tester, find.text(selectFile));
    final confirmVersion = find.text('Confirmar subida de v2');
    await tester.ensureVisible(confirmVersion);
    await tester.tap(confirmVersion);
    final versionCreated = find.text('Versión v2 creada');
    await _waitFor(tester, () => versionCreated.evaluate().isNotEmpty);
    expect(
      responses,
      contains('POST /api/v1/materials/$fixtureId/versions 201'),
    );
    expect(createdVersion?['materialId'], fixtureId);
    expect(createdVersion?['versionNumber'], 2);
    expect(createdVersion?['originalFilename'], 'qa427-v2.pdf');

    // Retira el detalle del árbol antes de consultar el estado público. El
    // refresco automático del detalle puede estar esperando su propio retry.
    await tester.pumpWidget(scoped(const app.MyApp()));
    await tester.pump();
    final publicDetail = await client.dio.get<dynamic>(
      '/materials/$fixtureId',
      options: Options(
        validateStatus: (code) => code == 200 || code == 404,
        receiveTimeout: const Duration(seconds: 8),
      ),
    );
    // Material vuelve a PENDING_REVIEW y el contrato público exige PUBLISHED.
    expect(publicDetail.statusCode, 404);

    app.appRouter.go('/profile');
    final settings = find.byTooltip('Ajustes');
    await _waitFor(tester, () => settings.evaluate().isNotEmpty);
    await _tap(tester, settings);
    final logout = find.text('Cerrar sesión');
    await _waitFor(tester, () => logout.evaluate().isNotEmpty);
    await _tap(tester, logout);
    await _waitFor(
      tester,
      () =>
          session.current == null &&
          app.appRouter.routeInformationProvider.value.uri.path == '/login',
    );
    expect(find.text('Ingresar'), findsOneWidget);

    binding.reportData = {
      'gateway': gateway.toString(),
      'responses': responses,
      'uploadedMaterialId': created.summary.id,
      'uploadedStatus': 'PENDING_REVIEW',
      'versionedMaterialId': fixtureId,
      'versionNumber': createdVersion?['versionNumber'],
      'publicVersionedMaterialStatus': publicDetail.statusCode,
      'sessionClosed': true,
    };
    expect(tester.takeException(), isNull);
  }, skip: !enabled);
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  final end = DateTime.now().add(const Duration(seconds: 25));
  while (!condition() && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  expect(condition(), isTrue);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = find.descendant(
    of: find.byWidgetPredicate(
      (widget) => widget is AppTextField && widget.label == label,
    ),
    matching: find.byType(TextFormField),
  );
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> _select(
  WidgetTester tester,
  String keyPrefix,
  String option,
) async {
  final field = find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> &&
        key.value.startsWith(keyPrefix) &&
        key.value.endsWith('true');
  });
  await _waitFor(tester, () => field.evaluate().isNotEmpty);
  await _tap(tester, field);
  await _tap(tester, find.text(option).last);
}
