import 'dart:async';

import 'package:apuntesuct_mobile/features/auth/data/mock_auth_repository.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/quality/data/mock_quality_repository.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_material_detail.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/pending_moderation_item.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/quality_models.dart';
import 'package:apuntesuct_mobile/features/quality/domain/repositories/quality_moderation_repository.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_queue_screen.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/screens/moderation_review_screen.dart';
import 'package:apuntesuct_mobile/main.dart';
import 'package:apuntesuct_mobile/models/user_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeQualityModerationRepository implements QualityModerationRepository {
  int queueCalls = 0;
  Future<PendingModerationPage> Function(int page, int pageSize)?
  onListPendingModeration;
  Future<ModerationMaterialDetail> Function(String materialId)?
  onGetPendingMaterialDetail;

  @override
  Future<PendingModerationPage> listPendingModeration({
    int page = 1,
    int pageSize = 10,
  }) async {
    queueCalls++;
    if (onListPendingModeration != null) {
      return onListPendingModeration!(page, pageSize);
    }
    return PendingModerationPage(
      items: const [],
      page: 1,
      pageSize: 10,
      total: 0,
    );
  }

  @override
  Future<ModerationMaterialDetail> getPendingMaterialDetail(
    String materialId,
  ) async {
    if (onGetPendingMaterialDetail != null) {
      return onGetPendingMaterialDetail!(materialId);
    }
    return ModerationMaterialDetail(
      materialId: materialId,
      title: 'Material $materialId',
      status: 'PENDING_REVIEW',
      revision: 2,
    );
  }

  @override
  Future<MaterialDownload> downloadPendingMaterial(
    String materialId, {
    String? versionId,
  }) async {
    return MaterialDownload(
      bytes: const [1, 2, 3],
      fileName: 'archivo.pdf',
      mimeType: 'application/pdf',
    );
  }
}

class _SpyDecisionQualityRepository extends MockQualityRepository {
  final List<(String materialId, ModerationDecisionRequest request)>
  recordedDecisions = [];

  Future<ModerationOperation> Function(
    String materialId,
    ModerationDecisionRequest request,
  )?
  onSubmitDecision;

  @override
  Future<ModerationOperation> submitModerationDecision(
    String materialId,
    ModerationDecisionRequest request, {
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) async {
    recordedDecisions.add((materialId, request));
    if (onSubmitDecision != null) {
      return onSubmitDecision!(materialId, request);
    }
    final now = DateTime.utc(2026, 11, 28);
    final appliedStatus = request.action == ModerationAction.approve
        ? QualityMaterialStatus.published
        : QualityMaterialStatus.rejected;
    return ModerationOperation(
      id: 'op-100',
      materialId: materialId,
      actorId: 'mod-1',
      action: request.action,
      reason: request.reason,
      expectedRevision: request.expectedRevision,
      state: ModerationOperationState.applied,
      result: AppliedMaterial(
        materialId: materialId,
        status: appliedStatus,
        verified: false,
        revision: request.expectedRevision + 1,
      ),
      createdAt: now,
      updatedAt: now,
    );
  }
}

class _FakeAuthStateNotifier extends AuthStateNotifier {
  _FakeAuthStateNotifier(this._user);

  final UserModel? _user;

  @override
  Future<UserModel?> build() async => _user;
}

void main() {
  group('Conectar aprobación y rechazo desde Mobile (#411)', () {
    testWidgets(
      'Criterio 1, 2 y 3: aprobar pide confirmación, envía contrato INT2 y actualiza estado y cola solo tras éxito',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          appRouter.go('/login');
        });

        var pendingItems = <PendingModerationItem>[
          const PendingModerationItem(
            reviewId: 'rev-1',
            materialId: '11111111-2222-4333-8444-555555555555',
            title: 'Apuntes de Algoritmos',
            status: 'PENDING_REVIEW',
          ),
        ];

        final modRepo = _FakeQualityModerationRepository();
        modRepo.onListPendingModeration = (_, _) async => PendingModerationPage(
          items: pendingItems,
          page: 1,
          pageSize: 10,
          total: pendingItems.length,
        );
        modRepo.onGetPendingMaterialDetail = (id) async =>
            ModerationMaterialDetail(
              materialId: id,
              title: 'Apuntes de Algoritmos',
              status: 'PENDING_REVIEW',
              revision: 3,
            );

        final decisionCompleter = Completer<ModerationOperation>();
        final qualityRepo = _SpyDecisionQualityRepository()
          ..onSubmitDecision = (_, _) => decisionCompleter.future;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qualityModerationRepositoryProvider.overrideWithValue(modRepo),
              qualityRepositoryProvider.overrideWithValue(qualityRepo),
              authStateProvider.overrideWith(
                () => _FakeAuthStateNotifier(UserModel.mock(role: 'MODERATOR')),
              ),
            ],
            child: const MyApp(),
          ),
        );
        await tester.pumpAndSettle();

        appRouter.go('/moderation');
        await tester.pumpAndSettle();

        expect(find.text('Apuntes de Algoritmos'), findsOneWidget);
        await tester.tap(find.text('Apuntes de Algoritmos'));
        await tester.pumpAndSettle();

        expect(find.byType(ModerationReviewScreen), findsOneWidget);
        expect(find.text('EN REVISIÓN'), findsOneWidget);

        // Abre diálogo de confirmación para Aprobar
        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_approve_button')),
          200,
        );
        await tester.tap(find.byKey(const Key('moderation_approve_button')));
        await tester.pumpAndSettle();

        expect(find.text('Confirmar aprobación de material'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Contenido completo y verificable',
        );
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pump();

        // Mientras está en vuelo: no cambia el badge ni permite doble envío
        expect(find.text('EN REVISIÓN'), findsOneWidget);
        expect(find.text('PUBLICADO'), findsNothing);
        expect(qualityRepo.recordedDecisions, hasLength(1));
        expect(
          qualityRepo.recordedDecisions.single.$2.action,
          ModerationAction.approve,
        );
        expect(qualityRepo.recordedDecisions.single.$2.expectedRevision, 3);
        expect(
          qualityRepo.recordedDecisions.single.$2.reason,
          'Contenido completo y verificable',
        );

        final approveButton = tester.widget<FilledButton>(
          find.byKey(const Key('moderation_approve_button')),
        );
        expect(approveButton.onPressed, isNull);

        // Simula actualización de cola tras confirmar éxito en backend
        pendingItems = const [];
        final now = DateTime.utc(2026, 11, 28);
        decisionCompleter.complete(
          ModerationOperation(
            id: 'op-201',
            materialId: '11111111-2222-4333-8444-555555555555',
            actorId: 'mod-1',
            action: ModerationAction.approve,
            reason: 'Contenido completo y verificable',
            expectedRevision: 3,
            state: ModerationOperationState.applied,
            result: const AppliedMaterial(
              materialId: '11111111-2222-4333-8444-555555555555',
              status: QualityMaterialStatus.published,
              verified: false,
              revision: 4,
            ),
            createdAt: now,
            updatedAt: now,
          ),
        );
        await tester.pumpAndSettle();

        // Cambia estado en pantalla solo tras confirmación exitosa
        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(
          find.byKey(const Key('moderation_decision_success_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('moderation_approve_button')),
          findsNothing,
        );

        // Regresa a la cola y comprueba que se refrescó sin el ítem resuelto
        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_review_back_button')),
          200,
        );
        await tester.tap(
          find.byKey(const Key('moderation_review_back_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ModerationQueueScreen), findsOneWidget);
        expect(find.text('Sin materiales pendientes'), findsOneWidget);
      },
    );

    testWidgets(
      'Criterio 2: rechazar exige motivo obligatorio y no envía si está vacío',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final qualityRepo = _SpyDecisionQualityRepository();
        final detail = ModerationMaterialDetail(
          materialId: '22222222-3333-4444-8555-666666666666',
          title: 'Guía incompleta',
          status: 'PENDING_REVIEW',
          revision: 1,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qualityRepositoryProvider.overrideWithValue(qualityRepo),
            ],
            child: MaterialApp(home: ModerationReviewScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_reject_button')),
          200,
        );
        await tester.tap(find.byKey(const Key('moderation_reject_button')));
        await tester.pumpAndSettle();

        // El botón confirmar empieza deshabilitado mientras el motivo esté vacío
        final confirmBtnBefore = tester.widget<FilledButton>(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        expect(confirmBtnBefore.onPressed, isNull);
        expect(qualityRepo.recordedDecisions, isEmpty);

        // Al ingresar motivo válido se habilita y envía REJECT con reason
        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Archivo corrupto en páginas 4 a 10',
        );
        await tester.pump();

        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(qualityRepo.recordedDecisions, hasLength(1));
        expect(
          qualityRepo.recordedDecisions.single.$2.action,
          ModerationAction.reject,
        );
        expect(
          qualityRepo.recordedDecisions.single.$2.reason,
          'Archivo corrupto en páginas 4 a 10',
        );
        expect(find.text('RECHAZADO'), findsOneWidget);
      },
    );

    testWidgets(
      'Criterio 3 y 4: maneja conflicto 409 STALE_REVISION cuando otro moderador ya decidió y refresca la cola',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final modRepo = _FakeQualityModerationRepository();
        final qualityRepo = _SpyDecisionQualityRepository()
          ..onSubmitDecision = (_, _) async {
            throw QualityApiException(
              statusCode: 409,
              errorCode: 'STALE_REVISION',
              message: 'La revisión del material ya fue actualizada.',
            );
          };

        final detail = ModerationMaterialDetail(
          materialId: '33333333-4444-4555-8666-777777777777',
          title: 'Resumen Cálculo II',
          status: 'PENDING_REVIEW',
          revision: 0,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qualityModerationRepositoryProvider.overrideWithValue(modRepo),
              qualityRepositoryProvider.overrideWithValue(qualityRepo),
            ],
            child: MaterialApp(home: ModerationReviewScreen(detail: detail)),
          ),
        );
        await tester.pumpAndSettle();

        // Inicializamos cola para verificar invalidación tras conflicto 409
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ModerationReviewScreen)),
        );
        container.read(moderationQueueProvider);
        await tester.pumpAndSettle();
        expect(modRepo.queueCalls, 1);

        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_approve_button')),
          200,
        );
        await tester.tap(find.byKey(const Key('moderation_approve_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        // No simula éxito: mantiene EN REVISIÓN y muestra alerta de conflicto
        expect(find.text('EN REVISIÓN'), findsOneWidget);
        expect(find.text('PUBLICADO'), findsNothing);
        expect(
          find.byKey(const Key('moderation_decision_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Otro moderador ya resolvió este material'),
          findsOneWidget,
        );

        // Verifica que la cola invalidada vuelve a consultar al volver a leerse
        container.read(moderationQueueProvider);
        await tester.pumpAndSettle();
        expect(modRepo.queueCalls, 2);
      },
    );
  });
}
