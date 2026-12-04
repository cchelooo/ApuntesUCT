import 'dart:async';
import 'dart:io';

import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/core/session/session_controller.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_material_detail.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/report_model.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/main.dart' as app;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('RUN_ANDROID_MODERATION_E2E');
  const modUsername = String.fromEnvironment('QA_MOD_USERNAME');
  const modPassword = String.fromEnvironment('QA_MOD_PASSWORD');
  const studentUsername = String.fromEnvironment('QA_STUDENT_USERNAME');
  const studentPassword = String.fromEnvironment('QA_STUDENT_PASSWORD');
  const approveMatId = String.fromEnvironment('QA_APPROVE_MAT_ID');
  const rejectMatId = String.fromEnvironment('QA_REJECT_MAT_ID');
  const verifyMatId = String.fromEnvironment('QA_VERIFY_MAT_ID');
  const retireMatId = String.fromEnvironment('QA_RETIRE_MAT_ID');
  const reportId = String.fromEnvironment('QA_REPORT_ID');

  testWidgets(
    'Recorrido del moderador en Android y bloqueo de estudiante (#433)',
    (tester) async {
      expect(Platform.isAndroid, isTrue);
      for (final entry in const {
        'QA_MOD_USERNAME': modUsername,
        'QA_MOD_PASSWORD': modPassword,
        'QA_STUDENT_USERNAME': studentUsername,
        'QA_STUDENT_PASSWORD': studentPassword,
        'QA_APPROVE_MAT_ID': approveMatId,
        'QA_REJECT_MAT_ID': rejectMatId,
        'QA_VERIFY_MAT_ID': verifyMatId,
        'QA_RETIRE_MAT_ID': retireMatId,
        'QA_REPORT_ID': reportId,
      }.entries) {
        expect(entry.value.isNotEmpty, isTrue, reason: entry.key);
      }

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final client = container.read(apiclientProvider);
      final gateway = Uri.parse(client.dio.options.baseUrl);
      expect(gateway.scheme, 'http');
      expect(
        gateway.host,
        '10.0.2.2',
        reason: 'Usar el Gateway desechable de QA',
      );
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
          onError: (error, handler) {
            final req = error.requestOptions;
            responses.add(
              '${req.method} ${req.uri.path} ${error.response?.statusCode ?? 'ERR'}',
            );
            handler.next(error);
          },
        ),
      );

      app.appRouter.go('/login');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const app.MyApp(),
        ),
      );
      await _waitForWidget(tester, find.byType(TextFormField).first);

      Future<void> signIn(String username, String password, String role) async {
        await tester.enterText(find.byType(TextFormField).at(0), username);
        await tester.enterText(find.byType(TextFormField).at(1), password);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Ingresar'));
        await _waitForWidget(tester, find.text('Explorar materiales'));
        expect(
          container.read(sessionControllerProvider).current?.user.role,
          role,
        );
      }

      await signIn(modUsername, modPassword, 'MODERATOR');
      expect(responses, contains('POST /api/v1/auth/login 200'));
      await _tap(tester, find.byKey(const Key('home_moderation_queue_button')));
      await _waitForWidget(tester, find.text('Cola de Moderación'));

      final modRepo = container.read(qualityModerationRepositoryProvider);
      final queue = await modRepo.listPendingModeration(page: 1, pageSize: 20);
      expect(
        queue.items.map((item) => item.materialId),
        containsAll([approveMatId, rejectMatId]),
      );
      final pendingDetail = await modRepo.getPendingMaterialDetail(
        approveMatId,
      );
      expect(pendingDetail.normalizedStatus, 'PENDING_REVIEW');
      final versionId =
          pendingDetail.currentVersion?.id ?? pendingDetail.currentVersionId;
      expect(versionId, isNotNull);
      final pendingDownload = await modRepo.downloadPendingMaterial(
        approveMatId,
        versionId: versionId,
      );
      expect(pendingDownload.mimeType, contains('application/pdf'));
      expect(pendingDownload.bytes.take(5), '%PDF-'.codeUnits);

      Future<ModerationMaterialDetail> decide({
        required String id,
        required String action,
        required String status,
        required bool verified,
        String? note,
      }) async {
        app.appRouter.go('/moderation/materials/$id');
        await _tap(tester, find.byKey(Key('moderation_${action}_button')));
        final confirm = find.byKey(
          const Key('moderation_decision_confirm_button'),
        );
        await _waitForWidget(tester, confirm);
        if (note != null) {
          expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
          final input = find.byKey(
            const Key('moderation_decision_reason_input'),
          );
          await tester.ensureVisible(input);
          await tester.enterText(input, note);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
        }
        await _tap(tester, confirm);
        await _waitFor(
          tester,
          () => responses.contains(
            'POST /api/v1/quality/moderation/materials/$id/decisions 202',
          ),
          reason: 'decisión $action aceptada por Quality',
        );

        var latest = await modRepo.getPendingMaterialDetail(id);
        await _waitFor(tester, () async {
          if (latest.normalizedStatus == status &&
              latest.verified == verified) {
            return true;
          }
          latest = await modRepo.getPendingMaterialDetail(id);
          return false;
        }, reason: 'efecto de $action persistido en Quality');
        return latest;
      }

      final approved = await decide(
        id: approveMatId,
        action: 'approve',
        status: 'PUBLISHED',
        verified: false,
      );
      final rejected = await decide(
        id: rejectMatId,
        action: 'reject',
        status: 'REJECTED',
        verified: false,
        note: 'Documento ilegible en páginas finales',
      );
      final verified = await decide(
        id: verifyMatId,
        action: 'verify',
        status: 'PUBLISHED',
        verified: true,
      );
      final retired = await decide(
        id: retireMatId,
        action: 'retire',
        status: 'RETIRED',
        verified: false,
        note: 'El material ya no está vigente',
      );

      app.appRouter.go('/moderation');
      await _tap(tester, find.text('Reportes'));
      await _tap(tester, find.byKey(Key('moderation_report_card_$reportId')));
      const note = 'Reporte revisado y resuelto en Android QA #433';
      final reportNote = find.byKey(
        const Key('moderation_report_resolution_note_input'),
      );
      await _waitForWidget(tester, reportNote);
      await tester.ensureVisible(reportNote);
      await tester.enterText(reportNote, note);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _tap(
        tester,
        find.byKey(const Key('moderation_report_resolve_button')),
      );
      final closed = find.byKey(const Key('moderation_report_closed_banner'));
      await _waitForWidget(tester, closed);
      final qualityRepo = container.read(qualityRepositoryProvider);
      final resolved = await qualityRepo.getReportById(reportId);
      expect(resolved.status, ReportStatus.resolved);
      expect(resolved.resolutionNote, note);
      expect(
        responses,
        contains('PATCH /api/v1/quality/moderation/reports/$reportId 200'),
      );
      Navigator.of(tester.element(closed)).pop();
      await tester.pumpAndSettle();

      app.appRouter.go('/');
      await _tap(tester, find.byTooltip('Cerrar sesión'));
      await _waitForWidget(tester, find.byType(TextFormField).first);
      await signIn(studentUsername, studentPassword, 'STUDENT');
      expect(
        find.byKey(const Key('home_moderation_queue_button')),
        findsNothing,
      );
      app.appRouter.go('/moderation');
      await _waitForWidget(tester, find.text('Acceso restringido'));
      final forbidden = throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'HTTP', 403),
      );
      const queuePath = '/quality/moderation/materials';
      final decisionPath = '$queuePath/$approveMatId/decisions';
      const apiPrefix = '/api/v1';
      await expectLater(client.dio.get(queuePath), forbidden);
      await expectLater(
        client.dio.post(
          decisionPath,
          data: {'action': 'VERIFY', 'expectedRevision': approved.revision},
          options: Options(
            headers: {
              'Idempotency-Key': '15645c4b-02fe-4cf1-8ea1-b0160f408af4',
            },
          ),
        ),
        forbidden,
      );
      expect(
        responses,
        containsAll([
          'GET $apiPrefix$queuePath 403',
          'POST $apiPrefix$decisionPath 403',
        ]),
      );

      expect(tester.takeException(), isNull);
      binding.reportData = {
        'issue': 433,
        'platform': 'android',
        'osVersion': Platform.operatingSystemVersion,
        'pendingPdf': pendingDownload.mimeType,
        'approved': {
          'id': approved.materialId,
          'status': approved.normalizedStatus,
        },
        'rejected': {
          'id': rejected.materialId,
          'status': rejected.normalizedStatus,
        },
        'verified': {'id': verified.materialId, 'verified': verified.verified},
        'retired': {
          'id': retired.materialId,
          'status': retired.normalizedStatus,
        },
        'report': {'id': resolved.id, 'status': resolved.status.name},
        'responses': responses,
      };
    },
    skip: !enabled,
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _waitForWidget(tester, finder);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _waitForWidget(WidgetTester tester, Finder finder) => _waitFor(
  tester,
  () => finder.evaluate().isNotEmpty,
      reason: finder.describeMatch(Plurality.one),
);

Future<void> _waitFor(
  WidgetTester tester,
  FutureOr<bool> Function() ready, {
  required String reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  do {
    await tester.pump(const Duration(milliseconds: 200));
    if (await ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  } while (DateTime.now().isBefore(deadline));
  fail('No se observó $reason en 30 segundos.');
}
