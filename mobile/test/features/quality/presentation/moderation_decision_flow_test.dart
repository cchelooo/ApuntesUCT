import 'dart:async';

import 'package:apuntesuct_mobile/features/auth/data/mock_auth_repository.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/quality/data/mock_quality_repository.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_material_detail.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/pending_moderation_item.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/quality_models.dart';
import 'package:apuntesuct_mobile/features/quality/domain/repositories/quality_moderation_repository.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_decision_provider.dart';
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

  @override
  Future<PendingModerationPage> listModerationByStatus({
    required QualityMaterialStatus status,
    int page = 1,
    int pageSize = 10,
  }) {
    return listPendingModeration(page: page, pageSize: pageSize);
  }
}

class _SpyDecisionQualityRepository extends MockQualityRepository {
  final List<
    (String materialId, ModerationDecisionRequest request, String? key)
  >
  recordedDecisions = [];
  final List<String> polledOperationIds = [];

  Future<ModerationOperation> Function(
    String materialId,
    ModerationDecisionRequest request,
    String? idempotencyKey,
  )?
  onSubmitDecision;

  Future<ModerationOperation> Function(String operationId)? onGetOperation;

  @override
  Future<ModerationOperation> submitModerationDecision(
    String materialId,
    ModerationDecisionRequest request, {
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) async {
    recordedDecisions.add((materialId, request, idempotencyKey));
    if (onSubmitDecision != null) {
      return onSubmitDecision!(materialId, request, idempotencyKey);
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

  @override
  Future<ModerationOperation> getModerationOperation(
    String operationId, {
    CancelToken? cancelToken,
  }) async {
    polledOperationIds.add(operationId);
    if (onGetOperation != null) {
      return onGetOperation!(operationId);
    }
    throw UnimplementedError();
  }
}

class _FakeAuthStateNotifier extends AuthStateNotifier {
  _FakeAuthStateNotifier(this._user);

  final UserModel? _user;

  @override
  Future<UserModel?> build() async => _user;

  void setUser(UserModel? user) {
    state = AsyncValue.data(user);
  }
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
        final qualityRepo = _SpyDecisionQualityRepository();
        qualityRepo.onSubmitDecision = (_, _, _) => decisionCompleter.future;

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
        final qualityRepo = _SpyDecisionQualityRepository();
        qualityRepo.onSubmitDecision = (_, _, _) async {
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

    testWidgets(
      'rechaza como inválida una respuesta APPLIED con result: null sin inventar revisión local',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.utc(2026, 11, 28);
        final qualityRepo = _SpyDecisionQualityRepository();
        qualityRepo.onSubmitDecision = (materialId, request, _) async =>
            ModerationOperation(
              id: 'op-invalid-1',
              materialId: materialId,
              actorId: 'mod-1',
              action: request.action,
              reason: request.reason,
              expectedRevision: request.expectedRevision,
              state: ModerationOperationState.applied,
              result: null,
              createdAt: now,
              updatedAt: now,
            );

        final detail = ModerationMaterialDetail(
          materialId: '44444444-5555-4666-8777-888888888888',
          title: 'Apuntes Bases de Datos',
          status: 'PENDING_REVIEW',
          revision: 5,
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
          find.byKey(const Key('moderation_approve_button')),
          200,
        );
        await tester.tap(find.byKey(const Key('moderation_approve_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('EN REVISIÓN'), findsOneWidget);
        expect(find.text('PUBLICADO'), findsNothing);
        expect(
          find.byKey(const Key('moderation_decision_error_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Respuesta inválida'), findsOneWidget);
      },
    );

    test('conserva operationId al reintentar tras PENDING_APPLICATION sin enviar otro POST, y reutiliza Idempotency-Key si falla el POST', () async {
      final now = DateTime.utc(2026, 11, 28);
      const matId = '55555555-6666-4777-8888-999999999999';
      var pollCount = 0;

      final qualityRepo = _SpyDecisionQualityRepository();
      qualityRepo.onSubmitDecision = (materialId, request, _) async =>
          ModerationOperation(
            id: 'op-pending-77',
            materialId: materialId,
            actorId: 'mod-1',
            action: request.action,
            reason: request.reason,
            expectedRevision: request.expectedRevision,
            state: ModerationOperationState.pendingApplication,
            createdAt: now,
            updatedAt: now,
          );
      qualityRepo.onGetOperation = (operationId) async {
        pollCount++;
        if (pollCount <= 3) {
          return ModerationOperation(
            id: operationId,
            materialId: matId,
            actorId: 'mod-1',
            action: ModerationAction.reject,
            reason: 'Falta bibliografía',
            expectedRevision: 2,
            state: ModerationOperationState.pendingApplication,
            createdAt: now,
            updatedAt: now,
          );
        }
        return ModerationOperation(
          id: operationId,
          materialId: matId,
          actorId: 'mod-1',
          action: ModerationAction.reject,
          reason: 'Falta bibliografía',
          expectedRevision: 2,
          state: ModerationOperationState.applied,
          result: const AppliedMaterial(
            materialId: matId,
            status: QualityMaterialStatus.rejected,
            verified: false,
            revision: 3,
          ),
          createdAt: now,
          updatedAt: now,
        );
      };

      final container = ProviderContainer(
        overrides: [qualityRepositoryProvider.overrideWithValue(qualityRepo)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(
        moderationDecisionProvider(matId).notifier,
      );

      // Primer intento: 1 POST + 3 GET, queda pendiente conservando operationId
      final firstResult = await notifier.submitDecision(
        materialId: matId,
        action: ModerationAction.reject,
        expectedRevision: 2,
        reason: 'Falta bibliografía',
      );
      expect(firstResult, isNull);
      expect(qualityRepo.recordedDecisions, hasLength(1));
      expect(qualityRepo.polledOperationIds, [
        'op-pending-77',
        'op-pending-77',
        'op-pending-77',
      ]);
      expect(
        container.read(moderationDecisionProvider(matId)).pendingOperationId,
        'op-pending-77',
      );

      // Reintento: consulta el mismo operationId sin emitir segundo POST
      final secondResult = await notifier.checkPendingOperationStatus(matId);
      expect(secondResult, isNotNull);
      expect(secondResult!.status, QualityMaterialStatus.rejected);
      expect(secondResult.revision, 3);
      expect(qualityRepo.recordedDecisions, hasLength(1));
      expect(qualityRepo.polledOperationIds, [
        'op-pending-77',
        'op-pending-77',
        'op-pending-77',
        'op-pending-77',
      ]);
    });

    test('reutiliza exactamente la misma Idempotency-Key si el POST inicial falla por red y se reintenta', () async {
      final now = DateTime.utc(2026, 11, 28);
      const matId = '66666666-7777-4888-9999-000000000000';
      var attempts = 0;

      final qualityRepo = _SpyDecisionQualityRepository();
      qualityRepo.onSubmitDecision = (materialId, request, _) async {
        attempts++;
        if (attempts == 1) {
          throw QualityApiException(
            statusCode: 503,
            message: 'Gateway timeout',
          );
        }
        return ModerationOperation(
          id: 'op-retry-88',
          materialId: materialId,
          actorId: 'mod-1',
          action: request.action,
          reason: request.reason,
          expectedRevision: request.expectedRevision,
          state: ModerationOperationState.applied,
          result: const AppliedMaterial(
            materialId: matId,
            status: QualityMaterialStatus.published,
            verified: false,
            revision: 5,
          ),
          createdAt: now,
          updatedAt: now,
        );
      };

      final container = ProviderContainer(
        overrides: [qualityRepositoryProvider.overrideWithValue(qualityRepo)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(
        moderationDecisionProvider(matId).notifier,
      );

      final first = await notifier.submitDecision(
        materialId: matId,
        action: ModerationAction.approve,
        expectedRevision: 4,
        reason: 'Aprobado',
      );
      expect(first, isNull);

      final second = await notifier.submitDecision(
        materialId: matId,
        action: ModerationAction.approve,
        expectedRevision: 4,
        reason: 'Aprobado',
      );
      expect(second, isNotNull);
      expect(qualityRepo.recordedDecisions, hasLength(2));
      final firstKey = qualityRepo.recordedDecisions[0].$3;
      final secondKey = qualityRepo.recordedDecisions[1].$3;
      expect(firstKey, isNotNull);
      expect(secondKey, equals(firstKey));
    });

    testWidgets(
      'cuando una decisión queda pendiente, oculta Aprobar/Rechazar y solo permite Verificar estado; al fallar rehabilita ambos botones',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.utc(2026, 11, 28);
        const matId = '77777777-8888-4999-8000-111111111111';
        var getCalls = 0;

        final qualityRepo = _SpyDecisionQualityRepository();
        qualityRepo.onSubmitDecision = (materialId, request, _) async =>
            ModerationOperation(
              id: 'op-pending-ui-1',
              materialId: materialId,
              actorId: 'mod-1',
              action: request.action,
              reason: request.reason,
              expectedRevision: request.expectedRevision,
              state: ModerationOperationState.pendingApplication,
              createdAt: now,
              updatedAt: now,
            );
        qualityRepo.onGetOperation = (operationId) async {
          getCalls++;
          if (getCalls <= 3) {
            return ModerationOperation(
              id: operationId,
              materialId: matId,
              actorId: 'mod-1',
              action: ModerationAction.reject,
              reason: 'Contenido duplicado',
              expectedRevision: 1,
              state: ModerationOperationState.pendingApplication,
              createdAt: now,
              updatedAt: now,
            );
          }
          return ModerationOperation(
            id: operationId,
            materialId: matId,
            actorId: 'mod-1',
            action: ModerationAction.reject,
            reason: 'Contenido duplicado',
            expectedRevision: 1,
            state: ModerationOperationState.failed,
            failure: const OperationFailure(
              statusCode: 500,
              code: 'APPLY_FAILED',
              message: 'No se pudo completar el rechazo.',
            ),
            createdAt: now,
            updatedAt: now,
          );
        };

        final detail = ModerationMaterialDetail(
          materialId: matId,
          title: 'Apuntes Redundantes',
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

        // Confirma rechazo que queda pendiente
        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_reject_button')),
          200,
        );
        await tester.tap(find.byKey(const Key('moderation_reject_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Contenido duplicado',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        // Solo debe estar visible "Verificar estado", ocultando Aprobar y Rechazar
        expect(
          find.byKey(const Key('moderation_check_status_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('moderation_approve_button')),
          findsNothing,
        );
        expect(find.byKey(const Key('moderation_reject_button')), findsNothing);
        expect(qualityRepo.recordedDecisions, hasLength(1));

        // Al pulsar "Verificar estado", consulta el mismo operationId sin repetir POST;
        // al fallar la operación, rehabilita Aprobar y Rechazar
        await tester.tap(
          find.byKey(const Key('moderation_check_status_button')),
        );
        await tester.pumpAndSettle();

        expect(qualityRepo.recordedDecisions, hasLength(1));
        expect(qualityRepo.polledOperationIds.last, 'op-pending-ui-1');
        expect(
          find.byKey(const Key('moderation_check_status_button')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('moderation_approve_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('moderation_reject_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'conserva operationId al volver a la cola y reabrir el mismo material mientras la operación sigue pendiente',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          appRouter.go('/login');
        });

        const matId = '88888888-9999-4000-8111-222222222222';
        final now = DateTime.utc(2026, 11, 28);
        var pollCount = 0;

        final modRepo = _FakeQualityModerationRepository();
        modRepo.onListPendingModeration = (_, _) async => PendingModerationPage(
          items: const [
            PendingModerationItem(
              reviewId: 'rev-nav-1',
              materialId: matId,
              title: 'Guía Laboratorio Redes',
              status: 'PENDING_REVIEW',
            ),
          ],
          page: 1,
          pageSize: 10,
          total: 1,
        );
        modRepo.onGetPendingMaterialDetail = (_) async =>
            ModerationMaterialDetail(
              materialId: matId,
              title: 'Guía Laboratorio Redes',
              status: 'PENDING_REVIEW',
              revision: 2,
            );

        final qualityRepo = _SpyDecisionQualityRepository();
        qualityRepo.onSubmitDecision = (materialId, request, _) async =>
            ModerationOperation(
              id: 'op-nav-persist-99',
              materialId: materialId,
              actorId: 'mod-1',
              action: request.action,
              reason: request.reason,
              expectedRevision: request.expectedRevision,
              state: ModerationOperationState.pendingApplication,
              createdAt: now,
              updatedAt: now,
            );
        qualityRepo.onGetOperation = (operationId) async {
          pollCount++;
          // Las primeras 3 consultas tras el POST siguen pendientes;
          // la 4.ª consulta (al volver a abrir el material) confirma APPLIED.
          if (pollCount <= 3) {
            return ModerationOperation(
              id: operationId,
              materialId: matId,
              actorId: 'mod-1',
              action: ModerationAction.approve,
              reason: 'Material revisado',
              expectedRevision: 2,
              state: ModerationOperationState.pendingApplication,
              createdAt: now,
              updatedAt: now,
            );
          }
          return ModerationOperation(
            id: operationId,
            materialId: matId,
            actorId: 'mod-1',
            action: ModerationAction.approve,
            reason: 'Material revisado',
            expectedRevision: 2,
            state: ModerationOperationState.applied,
            result: const AppliedMaterial(
              materialId: matId,
              status: QualityMaterialStatus.published,
              verified: false,
              revision: 3,
            ),
            createdAt: now,
            updatedAt: now,
          );
        };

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

        // 1. Entra a la cola y abre el material
        appRouter.go('/moderation');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guía Laboratorio Redes'));
        await tester.pumpAndSettle();

        // 2. Confirma aprobación que queda pendiente
        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_approve_button')),
          200,
        );
        await tester.tap(find.byKey(const Key('moderation_approve_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('moderation_decision_reason_input')),
          'Material revisado',
        );
        await tester.tap(
          find.byKey(const Key('moderation_decision_confirm_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('moderation_check_status_button')),
          findsOneWidget,
        );
        expect(qualityRepo.recordedDecisions, hasLength(1));

        // 3. Vuelve a la cola de moderación
        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_review_back_button')),
          200,
        );
        await tester.tap(
          find.byKey(const Key('moderation_review_back_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ModerationQueueScreen), findsOneWidget);
        expect(find.text('Guía Laboratorio Redes'), findsOneWidget);

        // 4. Vuelve a abrir el mismo material: debe seguir mostrando solo "Verificar estado"
        await tester.tap(find.text('Guía Laboratorio Redes'));
        await tester.pumpAndSettle();

        expect(find.byType(ModerationReviewScreen), findsOneWidget);
        expect(
          find.byKey(const Key('moderation_check_status_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('moderation_approve_button')),
          findsNothing,
        );
        expect(find.byKey(const Key('moderation_reject_button')), findsNothing);

        // 5. Hace scroll hasta "Verificar estado" y pulsa: consulta el mismo operationId sin repetir POST
        await tester.scrollUntilVisible(
          find.byKey(const Key('moderation_check_status_button')),
          200,
        );
        await tester.tap(
          find.byKey(const Key('moderation_check_status_button')),
        );
        await tester.pumpAndSettle();

        expect(qualityRepo.recordedDecisions, hasLength(1));
        expect(qualityRepo.polledOperationIds, [
          'op-nav-persist-99',
          'op-nav-persist-99',
          'op-nav-persist-99',
          'op-nav-persist-99',
        ]);
        expect(find.text('PUBLICADO'), findsOneWidget);
      },
    );

    test('regresión cambio de cuenta en vuelo: una respuesta tardía de la cuenta A NO contamina la sesión de la cuenta B', () async {
      const matId = '99999999-0000-4111-8222-333333333333';
      final now = DateTime.utc(2026, 11, 28);
      final inFlightCompleter = Completer<ModerationOperation>();

      final authNotifier = _FakeAuthStateNotifier(
        const UserModel(
          id: 'mod-account-A',
          name: 'Moderador A',
          email: 'moda@uct.cl',
          role: 'MODERATOR',
          active: true,
        ),
      );
      final qualityRepo = _SpyDecisionQualityRepository();
      qualityRepo.onSubmitDecision = (_, _, _) => inFlightCompleter.future;

      final container = ProviderContainer(
        overrides: [
          qualityRepositoryProvider.overrideWithValue(qualityRepo),
          authStateProvider.overrideWith(() => authNotifier),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authStateProvider.future);
      final notifier = container.read(
        moderationDecisionProvider(matId).notifier,
      );

      // Cuenta A inicia aprobación que queda en vuelo
      final futureDecision = notifier.submitDecision(
        materialId: matId,
        action: ModerationAction.approve,
        expectedRevision: 1,
        reason: 'Aprobado por A',
      );
      expect(
        container.read(moderationDecisionProvider(matId)).isSubmitting,
        isTrue,
      );

      // Cambia la cuenta activa a B mientras la respuesta de A aún no llega
      authNotifier.setUser(
        const UserModel(
          id: 'mod-account-B',
          name: 'Moderador B',
          email: 'modb@uct.cl',
          role: 'MODERATOR',
          active: true,
        ),
      );
      await container.read(authStateProvider.future);

      // Llega tardíamente la respuesta de la cuenta A
      inFlightCompleter.complete(
        ModerationOperation(
          id: 'op-stale-account-a',
          materialId: matId,
          actorId: 'mod-account-A',
          action: ModerationAction.approve,
          reason: 'Aprobado por A',
          expectedRevision: 1,
          state: ModerationOperationState.applied,
          result: const AppliedMaterial(
            materialId: matId,
            status: QualityMaterialStatus.published,
            verified: false,
            revision: 2,
          ),
          createdAt: now,
          updatedAt: now,
        ),
      );
      final result = await futureDecision;

      expect(result, isNull);
      final stateB = container.read(moderationDecisionProvider(matId));
      expect(stateB.resolvedMaterial, isNull);
      expect(stateB.pendingOperationId, isNull);
      expect(stateB.isSubmitting, isFalse);
    });

    testWidgets(
      'regresión material reabierto: si el material vuelve a PENDING_REVIEW en servidor, muestra EN REVISIÓN y habilita Aprobar y Rechazar de nuevo',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const matId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
        final qualityRepo = _SpyDecisionQualityRepository();

        final initialDetail = ModerationMaterialDetail(
          materialId: matId,
          title: 'Taller de Sistemas Operativos',
          status: 'PENDING_REVIEW',
          revision: 1,
        );

        final container = ProviderContainer(
          overrides: [qualityRepositoryProvider.overrideWithValue(qualityRepo)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: ModerationReviewScreen(detail: initialDetail),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Moderador aprueba inicialmente -> pasa a PUBLICADO (revisión 2)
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

        expect(find.text('PUBLICADO'), findsOneWidget);
        expect(
          find.byKey(const Key('moderation_approve_button')),
          findsNothing,
        );

        // 2. El material vuelve a revisión en el backend (status PENDING_REVIEW, revisión 3)
        final reopenedDetail = ModerationMaterialDetail(
          materialId: matId,
          title: 'Taller de Sistemas Operativos',
          status: 'PENDING_REVIEW',
          revision: 3,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: ModerationReviewScreen(detail: reopenedDetail),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('EN REVISIÓN'), findsOneWidget);
        expect(find.text('PUBLICADO'), findsNothing);
        expect(
          find.byKey(const Key('moderation_approve_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('moderation_reject_button')),
          findsOneWidget,
        );
      },
    );
  });
}
