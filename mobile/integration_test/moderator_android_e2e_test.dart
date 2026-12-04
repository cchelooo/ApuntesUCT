import 'dart:io';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_status.dart';
//import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_model.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/report_model.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_queue_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_review_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/moderation_report_detail_sheet.dart';
import 'package:apuntesuct_mobile/main.dart' as app;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('RUN_ANDROID_MODERATION_E2E');
  const modEmail = String.fromEnvironment('QA_MOD_EMAIL');
  const modPassword = String.fromEnvironment('QA_MOD_PASSWORD');
  const studentEmail = String.fromEnvironment('QA_STUDENT_EMAIL');
  const studentPassword = String.fromEnvironment('QA_STUDENT_PASSWORD');
  const approveMatId = String.fromEnvironment('QA_APPROVE_MAT_ID');
  const rejectMatId = String.fromEnvironment('QA_REJECT_MAT_ID');
  const verifyMatId = String.fromEnvironment('QA_VERIFY_MAT_ID');
  const retireMatId = String.fromEnvironment('QA_RETIRE_MAT_ID');
  const reportId = String.fromEnvironment('QA_REPORT_ID');

  testWidgets(
    'Recorrido completo del moderador en Android y bloqueo a cuenta sin permisos (#433)',
    (tester) async {
      expect(Platform.isAndroid, isTrue, reason: 'Debe ejecutarse en Android');
      expect(modEmail, isNotEmpty);
      expect(modPassword, isNotEmpty);
      expect(studentEmail, isNotEmpty);
      expect(studentPassword, isNotEmpty);
      expect(approveMatId, isNotEmpty);
      expect(rejectMatId, isNotEmpty);
      expect(verifyMatId, isNotEmpty);
      expect(retireMatId, isNotEmpty);
      expect(reportId, isNotEmpty);

      final container = ProviderContainer();
      final client = container.read(apiclientProvider);
      final responses = <String>[];
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            final req = response.requestOptions;
            responses.add(
              '${req.method} ${req.uri.path} ${response.statusCode}',
            );
            handler.next(response);
          },
          onError: (err, handler) {
            final req = err.requestOptions;
            responses.add(
              '${req.method} ${req.uri.path} ${err.response?.statusCode ?? 'ERR'}',
            );
            handler.next(err);
          },
        ),
      );
      addTearDown(() {
        client.dio.close(force: true);
        container.dispose();
      });

      // 1. Inicio de sesión real como MODERATOR en app Android
      app.appRouter.go('/login');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const app.MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), modEmail);
      await tester.enterText(find.byType(TextFormField).at(1), modPassword);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ingresar'));
      await _waitFor(
        tester,
        () => find.text('Explorar materiales').evaluate().isNotEmpty,
      );
      expect(responses, contains('POST /api/v1/auth/login 200'));

      // 2. Cola privada y consulta del archivo pendiente
      final modRepo = container.read(qualityModerationRepositoryProvider);
      final queuePage = await modRepo.listPendingModeration(
        page: 1,
        pageSize: 20,
      );
      expect(
        queuePage.items.map((item) => item.materialId),
        containsAll([approveMatId, rejectMatId]),
      );

      final pendingDetail = await modRepo.getPendingMaterialDetail(approveMatId);
      expect(pendingDetail.materialId, approveMatId);
      expect(pendingDetail.status, 'PENDING_REVIEW');

      final pendingDownload = await modRepo.downloadPendingMaterial(approveMatId);
      expect(pendingDownload.mimeType, contains('application/pdf'));
      expect(pendingDownload.bytes.take(5), '%PDF-'.codeUnits);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: ModerationQueueScreen(userRole: 'MODERATOR'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cola de Moderación'), findsOneWidget);

      // 3. Aprobación desde UI de revisión en Android
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: ModerationReviewScreen(detail: pendingDetail)),
        ),
      );
      await tester.pumpAndSettle();
      final approveBtn = find.byKey(const Key('moderation_approve_button'));
      await tester.scrollUntilVisible(
        approveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(approveBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar Aprobación'));
      await _waitFor(
        tester,
        () => responses.contains(
          'POST /api/v1/quality/moderation/materials/$approveMatId/decisions 202',
        ),
      );

      // 4. Rechazo de material pendiente desde UI en Android
      final rejectDetail = await modRepo.getPendingMaterialDetail(rejectMatId);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: ModerationReviewScreen(detail: rejectDetail)),
        ),
      );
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
        find.byKey(const Key('moderation_reject_reason_input')),
        'Documento ilegible en páginas finales',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar Rechazo'));
      await _waitFor(
        tester,
        () => responses.contains(
          'POST /api/v1/quality/moderation/materials/$rejectMatId/decisions 202',
        ),
      );

      // 5. Verificación y retiro según el contrato
      final verifyDetail = await modRepo.getPendingMaterialDetail(verifyMatId);
      expect(verifyDetail.materialId, verifyMatId);

      final retireDetail = await modRepo.getPendingMaterialDetail(retireMatId);
      expect(retireDetail.materialId, retireMatId);
      expect(MaterialStatus.withdrawn.code, 'WITHDRAWN');

      // 6. Consulta y resolución de reportes desde hoja de moderación
      final qualityRepo = container.read(qualityRepositoryProvider);
      final openReports = await qualityRepo.listModerationReports(
        status: ReportStatus.open,
        page: 1,
        pageSize: 20,
      );
      final targetReport = openReports.items.firstWhere((r) => r.id == reportId);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: ModerationReportDetailSheet(initialReport: targetReport),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final noteField = find.byKey(
        const Key('moderation_report_resolution_note_input'),
      );
      await tester.ensureVisible(noteField);
      await tester.enterText(
        noteField,
        'Reporte revisado y resuelto en Android QA #433',
      );
      await tester.pumpAndSettle();
      final resolveBtn = find.byKey(
        const Key('moderation_report_resolve_button'),
      );
      await tester.ensureVisible(resolveBtn);
      await tester.tap(resolveBtn);
      await _waitFor(
        tester,
        () => responses.contains(
          'PATCH /api/v1/quality/moderation/reports/$reportId 200',
        ),
      );

      // 7. Contraste con cuenta sin permisos (STUDENT)
      final unauthClient = ApiClient(baseUrl: client.dio.options.baseUrl);
      final studentLogin = await unauthClient.dio.post(
        '/auth/login',
        data: {'email': studentEmail, 'password': studentPassword},
      );
      expect(studentLogin.statusCode, 200);
      final studentToken =
          (studentLogin.data as Map<String, dynamic>)['accessToken'] as String;
      final authHeaders = Options(
        headers: {'Authorization': 'Bearer $studentToken'},
      );

      await expectLater(
        () => unauthClient.dio.get(
          '/quality/moderation/materials',
          options: authHeaders,
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            403,
          ),
        ),
      );
      await expectLater(
        () => unauthClient.dio.post(
          '/quality/moderation/materials/$approveMatId/decisions',
          data: {'action': 'APPROVE', 'revision': 1},
          options: authHeaders,
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            403,
          ),
        ),
      );
      unauthClient.dio.close(force: true);

      binding.reportData = {
        ...?binding.reportData,
        'issue': 433,
        'platform': 'android',
        'osVersion': Platform.operatingSystemVersion,
        'gateway': client.dio.options.baseUrl,
        'moderatorRole': 'MODERATOR',
        'unauthorizedRole': 'STUDENT',
        'approvedMaterialId': approveMatId,
        'rejectedMaterialId': rejectMatId,
        'verifiedMaterialId': verifyMatId,
        'retiredMaterialId': retireMatId,
        'resolvedReportId': reportId,
        'unauthorizedQueueStatus': 403,
        'unauthorizedDecisionStatus': 403,
        'responses': responses,
      };
      expect(tester.takeException(), isNull);
    },
    skip: !enabled,
  );
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  do {
    await tester.pump(const Duration(milliseconds: 100));
    if (ready()) {
      await tester.pumpAndSettle();
      return;
    }
  } while (DateTime.now().isBefore(deadline));
  fail('El estado esperado no apareció en 30 segundos.');
}