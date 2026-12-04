import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../auth/data/mock_auth_repository.dart';
import '../../domain/models/moderation_material_detail.dart';
import '../../domain/models/moderation_model.dart';
import '../../../materials/data/material_file_handler.dart';
import '../../../materials/domain/models/material_version.dart';
import '../providers/moderation_decision_provider.dart';
import '../providers/moderation_queue_provider.dart';
import '../providers/moderation_review_provider.dart';
import '../widgets/moderation_decision_dialog.dart';

/// Vista de revisión, resolución y verificación de moderación (#410 / #411 / #421 / #435).
class ModerationReviewScreen extends ConsumerStatefulWidget {
  final ModerationMaterialDetail detail;

  const ModerationReviewScreen({super.key, required this.detail});

  @override
  ConsumerState<ModerationReviewScreen> createState() =>
      _ModerationReviewScreenState();
}

class _ModerationReviewScreenState
    extends ConsumerState<ModerationReviewScreen> {
  bool _openingFile = false;
  String? _busyVersionId;
  String? _actionError;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB'];
    var i = 0;
    var value = bytes.toDouble();
    while (value >= 1024 && i < suffixes.length - 1) {
      value /= 1024;
      i++;
    }
    return '${value.toStringAsFixed(1)} ${suffixes[i]}';
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _friendlyError(Object error) {
    if (error is MaterialFileException) return error.message;
    if (error is ApiException) {
      return switch (error.statusCode) {
        401 => 'Tu sesión expiró. Vuelve a iniciar sesión.',
        403 => 'No tienes autorización para descargar este material.',
        404 => 'El archivo pendiente ya no está disponible en Quality.',
        502 || 503 => 'El servicio de moderación no está disponible.',
        _ => error.message,
      };
    }
    return 'No se pudo procesar el recurso del material.';
  }

  Future<void> _downloadFile({String? versionId}) async {
    final targetVersionId = versionId ?? widget.detail.currentVersion?.id;
    if (targetVersionId == null || targetVersionId.trim().isEmpty) {
      setState(() {
        _actionError = 'No hay una versión disponible para descargar.';
      });
      return;
    }

    setState(() {
      _actionError = null;
      _busyVersionId = targetVersionId;
    });
    try {
      final result = await ref
          .read(moderationMaterialDownloadProvider.notifier)
          .download(widget.detail.materialId, versionId: targetVersionId);
      if (!mounted || result == null) return;
      _showSnackBar('Archivo listo para revisión: ${result.download.fileName}');
    } catch (error) {
      if (mounted) setState(() => _actionError = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _busyVersionId = null);
    }
  }

  Future<void> _openDownloadedFile(ModerationDownloadResult result) async {
    if (_openingFile) return;
    setState(() {
      _openingFile = true;
      _actionError = null;
    });
    try {
      await ref
          .read(moderationMaterialDownloadProvider.notifier)
          .openSavedFile(result);
    } catch (error) {
      if (mounted) setState(() => _actionError = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _openingFile = false);
    }
  }

  Future<void> _copyExternalLink(Uri uri) async {
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    _showSnackBar('Enlace copiado al portapapeles.');
  }

  Future<void> _openExternalLink(Uri uri) async {
    try {
      final launched = await ref.read(moderationExternalLinkOpenerProvider)(
        uri,
      );
      if (!mounted) return;
      if (!launched) {
        setState(() {
          _actionError = 'No se pudo abrir el enlace externo en el navegador.';
        });
        return;
      }
      _showSnackBar('Abriendo enlace en el navegador: ${uri.host}');
    } catch (_) {
      if (mounted) {
        setState(() {
          _actionError = 'No se pudo abrir el enlace externo en el navegador.';
        });
      }
    }
  }

  String _successSnackMessage(
    ModerationAction action,
    AppliedMaterial applied,
  ) {
    return switch (action) {
      ModerationAction.verify => 'Material marcado como verificado.',
      ModerationAction.revokeVerification =>
        'Verificación revocada. El material sigue publicado.',
      ModerationAction.retire => 'Material retirado de publicación.',
      ModerationAction.reject => 'Material rechazado correctamente.',
      _ =>
        applied.status == QualityMaterialStatus.published
            ? 'Material aprobado y publicado.'
            : 'Resolución registrada correctamente.',
    };
  }

  Future<void> _handleDecision(
    ModerationAction action,
    ModerationMaterialDetail effectiveDetail,
  ) async {
    final currentDecisionState = ref.read(
      moderationDecisionProvider(effectiveDetail.materialId),
    );
    if (currentDecisionState.isSubmitting ||
        currentDecisionState.hasPendingOperation) {
      return;
    }

    final isAllowedState = switch (action) {
      ModerationAction.approve ||
      ModerationAction.reject => effectiveDetail.isPendingReview,
      ModerationAction.verify => effectiveDetail.canVerify,
      ModerationAction.revokeVerification =>
        effectiveDetail.canRevokeVerification,
      ModerationAction.retire => effectiveDetail.canRetire,
      _ => false,
    };
    if (!isAllowedState) return;

    final confirmation = await ModerationDecisionDialog.show(
      context,
      action: action,
      materialTitle: effectiveDetail.title,
    );
    if (!mounted || confirmation == null) return;

    final applied = await ref
        .read(moderationDecisionProvider(effectiveDetail.materialId).notifier)
        .submitDecision(
          materialId: effectiveDetail.materialId,
          action: confirmation.action,
          expectedRevision: effectiveDetail.revision,
          reason: confirmation.reason,
        );

    if (!mounted || applied == null) return;
    _showSnackBar(_successSnackMessage(confirmation.action, applied));
  }

  Future<void> _handleCheckPendingStatus(
    ModerationMaterialDetail effectiveDetail,
  ) async {
    final currentDecisionState = ref.read(
      moderationDecisionProvider(effectiveDetail.materialId),
    );
    if (currentDecisionState.isSubmitting ||
        !currentDecisionState.hasPendingOperation) {
      return;
    }

    final pendingAction =
        currentDecisionState.pendingAction ?? ModerationAction.approve;
    final applied = await ref
        .read(moderationDecisionProvider(effectiveDetail.materialId).notifier)
        .checkPendingOperationStatus(effectiveDetail.materialId);

    if (!mounted || applied == null) return;
    _showSnackBar(_successSnackMessage(pendingAction, applied));
  }

  void _goBackToQueue(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/moderation');
    }
  }

  bool _isResolvedSnapshotCurrent(
    ModerationMaterialDetail baseDetail,
    AppliedMaterial? resolved,
  ) {
    if (resolved == null) return false;
    if (baseDetail.isPendingReview && baseDetail.revision > resolved.revision) {
      return false;
    }
    return resolved.revision >= baseDetail.revision;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final decisionState = ref.watch(
      moderationDecisionProvider(widget.detail.materialId),
    );
    final resolved = decisionState.resolvedMaterial;
    final applyLocalResolution = _isResolvedSnapshotCurrent(
      widget.detail,
      resolved,
    );
    final detail = applyLocalResolution
        ? widget.detail.copyWith(
            status: resolved!.status.code,
            verified: resolved.verified,
            revision: resolved.revision,
          )
        : widget.detail;

    final currentUser = ref.watch(authStateProvider).asData?.value;
    final effectiveRole = ref.watch(moderationUserRoleProvider);
    final isRoleAuthorized =
        effectiveRole == null || isModeratorRole(effectiveRole);
    final isSelfMaterial =
        currentUser != null &&
        detail.uploaderId != null &&
        detail.uploaderId!.trim().toLowerCase() ==
            currentUser.id.trim().toLowerCase();

    final currentVersion = detail.currentVersion;
    final downloadState = ref.watch(moderationMaterialDownloadProvider);
    final latestDownload = downloadState.asData?.value;
    final hasSavedFileForMaterial =
        latestDownload != null &&
        latestDownload.materialId == detail.materialId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Revisión de Material'),
        centerTitle: true,
        leading: IconButton(
          key: const Key('moderation_review_appbar_back_button'),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver a la cola',
          onPressed: () => _goBackToQueue(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 84),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    detail.subjectName,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (detail.academicYear != null)
                  Chip(
                    label: Text('${detail.academicYear}'),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                if (detail.materialType.isNotEmpty)
                  Chip(
                    label: Text(detail.materialType.toUpperCase()),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                _buildStatusBadge(context, detail.status),
                _buildVerificationBadge(context, verified: detail.verified),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              detail.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'ID: ${detail.materialId}',
              key: Key('moderation_review_material_id_${detail.materialId}'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (detail.reviewId != null) ...[
              const SizedBox(height: 2),
              Text(
                'Ticket de revisión: ${detail.reviewId}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Subido por ${detail.authorName} · ${detail.careerName}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (detail.professor != null && detail.professor!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Docente: ${detail.professor}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (detail.submittedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Enviado el ${_formatDate(detail.submittedAt!)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const Divider(height: 28),
            Text(
              'Descripción',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              detail.description.isNotEmpty
                  ? detail.description
                  : 'Sin descripción proporcionada.',
              style: theme.textTheme.bodyMedium,
            ),
            if (detail.tags.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'Etiquetas',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: detail.tags
                    .map(
                      (tag) => Chip(
                        label: Text(tag),
                        backgroundColor: colorScheme.surfaceContainerHighest,
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 22),
            Text(
              'Inspección del recurso',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            if (detail.isExternalLink || detail.externalLink != null)
              _buildExternalLinkSection(context, detail),
            if (!detail.isExternalLink)
              _buildFileInspectionSection(
                context,
                detail: detail,
                currentVersion: currentVersion,
                downloadState: downloadState,
                latestDownload: latestDownload,
                hasSavedFile: hasSavedFileForMaterial,
              ),
            if (_actionError != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  _actionError!,
                  key: const Key('moderation_review_action_error'),
                  style: TextStyle(color: colorScheme.error),
                ),
              ),
            ],
            if (!detail.isExternalLink &&
                detail.orderedVersions.isNotEmpty) ...[
              const SizedBox(height: 24),
              _buildVersionHistorySection(
                context,
                versions: detail.orderedVersions,
                isDownloading: downloadState.isLoading,
              ),
            ],
            const SizedBox(height: 24),
            _buildDecisionSection(
              context,
              detail: detail,
              decisionState: decisionState,
              showResolvedBanner: applyLocalResolution,
              isRoleAuthorized: isRoleAuthorized,
              isSelfMaterial: isSelfMaterial,
            ),
            if (detail.canVerify || detail.canRevokeVerification) ...[
              const SizedBox(height: 16),
              _buildVerificationSection(
                context,
                detail: detail,
                decisionState: decisionState,
                isRoleAuthorized: isRoleAuthorized,
                isSelfMaterial: isSelfMaterial,
              ),
            ],
            if (detail.canRetire) ...[
              const SizedBox(height: 16),
              _buildRetireSection(
                context,
                detail: detail,
                decisionState: decisionState,
                isRoleAuthorized: isRoleAuthorized,
                isSelfMaterial: isSelfMaterial,
              ),
            ],
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: OutlinedButton.icon(
                key: const Key('moderation_review_back_button'),
                onPressed: () => _goBackToQueue(context),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Volver a la cola'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(BuildContext context, String rawStatus) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final normalized = rawStatus.trim().toUpperCase();

    final (
      String label,
      IconData icon,
      Color bg,
      Color fg,
    ) = switch (normalized) {
      'PUBLISHED' => (
        'PUBLICADO',
        Icons.check_circle_outline,
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
      ),
      'REJECTED' => (
        'RECHAZADO',
        Icons.cancel_outlined,
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      'RETIRED' => (
        'RETIRADO',
        Icons.block_outlined,
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      'PENDING_REVIEW' => (
        'EN REVISIÓN',
        Icons.schedule_outlined,
        colorScheme.tertiaryContainer,
        colorScheme.onTertiaryContainer,
      ),
      _ => (
        normalized,
        Icons.info_outline,
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
    };

    return Semantics(
      label: 'Estado de publicación: $label',
      child: Container(
        key: const Key('moderation_review_status_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVerificationBadge(
    BuildContext context, {
    required bool verified,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final label = verified ? 'VERIFICADO' : 'SIN VERIFICAR';

    return Semantics(
      label: 'Estado de verificación: $label',
      child: Container(
        key: const Key('moderation_review_verification_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: verified
              ? colorScheme.secondaryContainer
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: verified
                ? colorScheme.secondary
                : colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              verified ? Icons.verified_rounded : Icons.verified_outlined,
              size: 14,
              color: verified
                  ? colorScheme.onSecondaryContainer
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: verified
                    ? colorScheme.onSecondaryContainer
                    : colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDecisionSection(
    BuildContext context, {
    required ModerationMaterialDetail detail,
    required ModerationDecisionState decisionState,
    required bool showResolvedBanner,
    required bool isRoleAuthorized,
    required bool isSelfMaterial,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSubmitting = decisionState.isSubmitting;
    final hasPendingOperation = decisionState.hasPendingOperation;
    final isApproveLoading =
        isSubmitting && decisionState.activeAction == ModerationAction.approve;
    final isRejectLoading =
        isSubmitting && decisionState.activeAction == ModerationAction.reject;

    final pendingActionLabel = switch (decisionState.pendingAction) {
      ModerationAction.reject => 'rechazo',
      ModerationAction.verify => 'verificación',
      ModerationAction.retire => 'retiro',
      ModerationAction.revokeVerification => 'revocación de verificación',
      _ => 'aprobación',
    };

    final canMutate = isRoleAuthorized && !isSelfMaterial;

    final String successBannerText = switch (decisionState.lastAppliedAction) {
      ModerationAction.verify =>
        'Verificación confirmada: material PUBLICADO y VERIFICADO.',
      ModerationAction.revokeVerification => 'Verificación revocada: el material continúa PUBLICADO sin sello de verificación.',
      ModerationAction.retire => 'Resolución confirmada: material RETIRADO.',
      ModerationAction.reject => 'Resolución confirmada: material RECHAZADO.',
      _ =>
        detail.status.toUpperCase() == 'PUBLISHED'
            ? 'Resolución confirmada: material PUBLICADO.'
            : 'Resolución confirmada: material RECHAZADO.',
    };

    return Card(
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.gavel_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Resolución de publicación',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              hasPendingOperation
                  ? 'Existe una operación de $pendingActionLabel en curso (${decisionState.pendingOperationId}). Consulta su estado antes de tomar otra acción.'
                  : detail.isPendingReview
                  ? 'Aprobar publica el material en el catálogo. La verificación académica se gestiona por separado una vez publicado.'
                  : 'Este material ya cuenta con una resolución de publicación registrada.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (isSelfMaterial) ...[
              const SizedBox(height: 10),
              Text(
                'No puedes moderar ni verificar un material subido por tu propia cuenta.',
                key: const Key('moderation_self_review_notice'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (decisionState.errorMessage != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Container(
                  key: const Key('moderation_decision_error_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        decisionState.isStaleConflict
                            ? Icons.sync_problem_outlined
                            : Icons.error_outline,
                        size: 18,
                        color: colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          decisionState.errorMessage!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (showResolvedBanner) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Container(
                  key: const Key('moderation_decision_success_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.secondary),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          successBannerText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (hasPendingOperation && !decisionState.isStaleConflict) ...[
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: FilledButton.icon(
                  key: const Key('moderation_check_status_button'),
                  onPressed: isSubmitting
                      ? null
                      : () => _handleCheckPendingStatus(detail),
                  icon: isSubmitting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: Text(
                    isSubmitting ? 'Verificando estado...' : 'Verificar estado',
                  ),
                ),
              ),
            ] else if (detail.isPendingReview &&
                !decisionState.isStaleConflict) ...[
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final stackButtons =
                      constraints.maxWidth < 340 || textScale > 1.3;

                  final rejectButton = ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: OutlinedButton.icon(
                      key: const Key('moderation_reject_button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.error,
                        side: BorderSide(color: colorScheme.error),
                      ),
                      onPressed: isSubmitting || !canMutate
                          ? null
                          : () => _handleDecision(
                              ModerationAction.reject,
                              detail,
                            ),
                      icon: isRejectLoading
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cancel_outlined),
                      label: Text(
                        isRejectLoading ? 'Rechazando...' : 'Rechazar',
                      ),
                    ),
                  );

                  final approveButton = ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: FilledButton.icon(
                      key: const Key('moderation_approve_button'),
                      onPressed: isSubmitting || !canMutate
                          ? null
                          : () => _handleDecision(
                              ModerationAction.approve,
                              detail,
                            ),
                      icon: isApproveLoading
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check_circle_outline),
                      label: Text(
                        isApproveLoading ? 'Aprobando...' : 'Aprobar',
                      ),
                    ),
                  );

                  if (stackButtons) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        approveButton,
                        const SizedBox(height: 10),
                        rejectButton,
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: rejectButton),
                      const SizedBox(width: 12),
                      Expanded(child: approveButton),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVerificationSection(
    BuildContext context, {
    required ModerationMaterialDetail detail,
    required ModerationDecisionState decisionState,
    required bool isRoleAuthorized,
    required bool isSelfMaterial,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSubmitting = decisionState.isSubmitting;
    final hasPendingOperation = decisionState.hasPendingOperation;
    final isVerifyLoading =
        isSubmitting && decisionState.activeAction == ModerationAction.verify;
    final isRevokeLoading =
        isSubmitting &&
        decisionState.activeAction == ModerationAction.revokeVerification;
    final canMutate =
        isRoleAuthorized &&
        !isSelfMaterial &&
        !hasPendingOperation &&
        !decisionState.isStaleConflict;

    return Card(
      key: const Key('moderation_verification_section'),
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: detail.verified
              ? colorScheme.secondary
              : colorScheme.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  detail.verified
                      ? Icons.verified_rounded
                      : Icons.verified_user_outlined,
                  size: 20,
                  color: detail.verified
                      ? colorScheme.secondary
                      : colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    detail.verified
                        ? 'Verificado en Quality'
                        : 'Verificación independiente de publicación',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (detail.canVerify)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: FilledButton.icon(
                  key: const Key('moderation_verify_button'),
                  onPressed: isSubmitting || !canMutate
                      ? null
                      : () => _handleDecision(ModerationAction.verify, detail),
                  icon: isVerifyLoading
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_outlined, size: 18),
                  label: Text(isVerifyLoading ? 'Verificando...' : 'Verificar'),
                ),
              )
            else if (detail.canRevokeVerification)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: OutlinedButton.icon(
                  key: const Key('moderation_revoke_verification_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colorScheme.error,
                    side: BorderSide(color: colorScheme.error),
                  ),
                  onPressed: isSubmitting || !canMutate
                      ? null
                      : () => _handleDecision(
                          ModerationAction.revokeVerification,
                          detail,
                        ),
                  icon: isRevokeLoading
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.remove_moderator_outlined, size: 18),
                  label: Text(isRevokeLoading ? 'Revocando...' : 'Revocar'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildExternalLinkSection(
    BuildContext context,
    ModerationMaterialDetail detail,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final validUri = detail.validatedExternalUri;

    if (detail.hasUnsafeExternalLink) {
      return Card(
        margin: EdgeInsets.zero,
        color: colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.gpp_bad_outlined, color: colorScheme.onErrorContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'El enlace externo usa un esquema no permitido y fue bloqueado por seguridad.',
                  key: const Key('moderation_unsafe_link_warning'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (validUri == null) {
      return const Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'Este material de tipo enlace no incluye URL registrada.',
          ),
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.link_rounded, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    validUri.toString(),
                    key: const Key('moderation_external_link_url'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: FilledButton.icon(
                    key: const Key('moderation_open_link_button'),
                    onPressed: () => _openExternalLink(validUri),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Abrir enlace externo'),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: OutlinedButton.icon(
                    key: const Key('moderation_copy_link_button'),
                    onPressed: () => _copyExternalLink(validUri),
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copiar enlace'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileInspectionSection(
    BuildContext context, {
    required ModerationMaterialDetail detail,
    required MaterialVersion? currentVersion,
    required AsyncValue<ModerationDownloadResult?> downloadState,
    required ModerationDownloadResult? latestDownload,
    required bool hasSavedFile,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final effectiveSize = currentVersion?.fileSizeBytes ?? detail.fileSizeBytes;
    final effectiveMime =
        currentVersion?.mimeType ??
        (detail.mimeType?.isNotEmpty == true
            ? detail.mimeType!
            : detail.fileType);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.description_outlined, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentVersion?.originalFileName ??
                            'Archivo adjunto pendiente',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (effectiveMime.isNotEmpty) effectiveMime,
                          if (effectiveSize > 0) _formatBytes(effectiveSize),
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FilledButton.icon(
                key: const Key('moderation_download_file_button'),
                onPressed: downloadState.isLoading || _openingFile
                    ? null
                    : () => _downloadFile(versionId: currentVersion?.id),
                icon:
                    downloadState.isLoading &&
                        _busyVersionId == currentVersion?.id
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded),
                label: Text(
                  downloadState.isLoading &&
                          _busyVersionId == currentVersion?.id
                      ? 'Descargando para revisión...'
                      : 'Descargar archivo para revisión',
                ),
              ),
            ),
            if (hasSavedFile && latestDownload != null) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: OutlinedButton.icon(
                  key: const Key('moderation_open_file_button'),
                  onPressed: _openingFile
                      ? null
                      : () => _openDownloadedFile(latestDownload),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(
                    _openingFile ? 'Abriendo archivo...' : 'Abrir archivo',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRetireSection(
    BuildContext context, {
    required ModerationMaterialDetail detail,
    required ModerationDecisionState decisionState,
    required bool isRoleAuthorized,
    required bool isSelfMaterial,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSubmitting = decisionState.isSubmitting;
    final isRetireLoading =
        isSubmitting && decisionState.activeAction == ModerationAction.retire;
    final canMutate = isRoleAuthorized && !isSelfMaterial;

    return Card(
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.block_outlined, size: 20, color: colorScheme.error),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Retiro definitivo de publicación',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: OutlinedButton.icon(
                key: const Key('moderation_retire_button'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  side: BorderSide(color: colorScheme.error),
                ),
                onPressed: isSubmitting || !canMutate
                    ? null
                    : () => _handleDecision(ModerationAction.retire, detail),
                icon: isRetireLoading
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.block_outlined, size: 18),
                label: Text(isRetireLoading ? 'Retirando...' : 'Retirar'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionHistorySection(
    BuildContext context, {
    required List<MaterialVersion> versions,
    required bool isDownloading,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Versiones registradas',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < versions.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: i == 0
                              ? colorScheme.primaryContainer
                              : colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'v${versions[i].versionNumber}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: i == 0
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              versions[i].originalFileName ??
                                  'Versión ${versions[i].versionNumber}',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (versions[i].fileSizeBytes != null &&
                                versions[i].fileSizeBytes! > 0)
                              Text(
                                _formatBytes(versions[i].fileSizeBytes!),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: Key(
                          'moderation_download_version_${versions[i].id}',
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        tooltip:
                            'Descargar versión ${versions[i].versionNumber}',
                        onPressed: isDownloading || _openingFile
                            ? null
                            : () => _downloadFile(versionId: versions[i].id),
                        icon: const Icon(Icons.download_outlined),
                      ),
                    ],
                  ),
                ),
                if (i < versions.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
