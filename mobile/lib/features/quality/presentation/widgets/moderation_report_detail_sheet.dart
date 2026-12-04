import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../models/user_model.dart';
import '../../../auth/data/mock_auth_repository.dart';
import '../../domain/models/report_model.dart';
import '../providers/moderation_reports_provider.dart';

/// Detalle y resolución controlada de un reporte en moderación (#422, #423, #435).
class ModerationReportDetailSheet extends ConsumerStatefulWidget {
  final Report initialReport;

  const ModerationReportDetailSheet({super.key, required this.initialReport});

  @override
  ConsumerState<ModerationReportDetailSheet> createState() =>
      _ModerationReportDetailSheetState();
}

class _ModerationReportDetailSheetState
    extends ConsumerState<ModerationReportDetailSheet> {
  final TextEditingController _noteController = TextEditingController();
  String? _localValidationError;
  bool _autoDismissScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialReport.resolutionNote != null) {
      _noteController.text = widget.initialReport.resolutionNote!;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  bool _canModerate(UserModel? user) {
    if (user == null) return false;
    final role = user.role.trim().toUpperCase();
    return role == 'MODERATOR' || role == 'ADMIN';
  }

  bool _isClosed(Report report) =>
      report.status == ReportStatus.resolved ||
      report.status == ReportStatus.dismissed;

  IconData _statusIcon(ReportStatus status) => switch (status) {
    ReportStatus.open => Icons.flag_outlined,
    ReportStatus.inReview => Icons.visibility_outlined,
    ReportStatus.resolved => Icons.check_circle_outline,
    ReportStatus.dismissed => Icons.cancel_outlined,
  };

  Future<void> _submitStatus(Report report, ReportStatus targetStatus) async {
    final user = ref.read(authStateProvider).value;
    if (!_canModerate(user)) return;

    final note = _noteController.text.trim();
    final requiresNote =
        targetStatus == ReportStatus.resolved ||
        targetStatus == ReportStatus.dismissed;

    if (requiresNote && note.isEmpty) {
      setState(() {
        _localValidationError =
            'Debes escribir una nota de resolución para ${targetStatus == ReportStatus.resolved ? 'resolver' : 'desestimar'} el reporte.';
      });
      return;
    }

    setState(() => _localValidationError = null);

    final updated = await ref
        .read(moderationReportResolutionProvider(report.id).notifier)
        .resolveReport(
          report: report,
          targetStatus: targetStatus,
          resolutionNote: note,
        );

    if (!mounted || updated == null) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Reporte actualizado a ${updated.status.label}.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final authAsync = ref.watch(authStateProvider);
    final currentUser = authAsync.value;

    if (!authAsync.isLoading && !_canModerate(currentUser)) {
      if (!_autoDismissScheduled) {
        _autoDismissScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        });
      }
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('Acceso restringido')),
        ),
      );
    }

    final resolutionState = ref.watch(
      moderationReportResolutionProvider(widget.initialReport.id),
    );
    final report = resolutionState.updatedReport ?? widget.initialReport;
    if (resolutionState.isConflict &&
        !resolutionState.hasStaleState &&
        report.resolutionNote != null &&
        report.resolutionNote!.trim().isNotEmpty &&
        _noteController.text.trim() != report.resolutionNote!.trim()) {
      _noteController.text = report.resolutionNote!;
    }
    final closed = _isClosed(report);
    final isSubmitting = resolutionState.isSubmitting;
    final isReloading = resolutionState.isReloading;
    final actionsLocked =
        isSubmitting || isReloading || resolutionState.hasStaleState;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Detalle de Reporte',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Semantics(
                    label: 'Estado del reporte: ${report.status.label}',
                    child: Chip(
                      key: const Key('moderation_report_detail_status'),
                      avatar: Icon(_statusIcon(report.status), size: 16),
                      label: Text(report.status.label),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Reporte ID: ${report.id}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Material ID: ${report.materialId}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('moderation_report_open_material_button'),
                    onPressed: () {
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.push(
                        '/moderation/materials/${Uri.encodeComponent(report.materialId)}',
                      );
                    },
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Revisar material'),
                  ),
                ],
              ),
              const Divider(height: 20),
              Text(
                'Motivo: ${report.reason.label}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (report.details != null &&
                  report.details!.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(report.details!, style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: 16),
              if (resolutionState.errorMessage != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Container(
                    key: const Key('moderation_report_error_banner'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline,
                              size: 18,
                              color: colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                resolutionState.errorMessage!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (resolutionState.hasStaleState) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                key: const Key(
                                  'moderation_report_reload_button',
                                ),
                                onPressed: isReloading
                                    ? null
                                    : () => ref
                                          .read(
                                            moderationReportResolutionProvider(
                                              report.id,
                                            ).notifier,
                                          )
                                          .reloadReport(report.id),
                                icon: const Icon(Icons.refresh, size: 16),
                                label: Text(
                                  isReloading
                                      ? 'Recargando...'
                                      : 'Reintentar recarga',
                                ),
                              ),
                              TextButton(
                                key: const Key(
                                  'moderation_report_close_stale_button',
                                ),
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('Cerrar detalle'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (closed) ...[
                Container(
                  key: const Key('moderation_report_closed_banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _statusIcon(report.status),
                            size: 18,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Reporte cerrado (${report.status.label})',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (report.resolutionNote != null &&
                          report.resolutionNote!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Nota: ${report.resolutionNote}',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
              ] else ...[
                TextField(
                  key: const Key('moderation_report_resolution_note_input'),
                  controller: _noteController,
                  maxLines: 3,
                  maxLength: 500,
                  enabled: !actionsLocked,
                  decoration: InputDecoration(
                    labelText: 'Nota de resolución (obligatoria al cerrar)',
                    hintText: 'Describe la verificación realizada o el motivo de cierre',
                    border: const OutlineInputBorder(),
                    errorText: _localValidationError,
                  ),
                  onChanged: (_) {
                    if (_localValidationError != null) {
                      setState(() => _localValidationError = null);
                    }
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (report.status == ReportStatus.open)
                      OutlinedButton.icon(
                        key: const Key('moderation_report_in_review_button'),
                        onPressed: actionsLocked
                            ? null
                            : () =>
                                  _submitStatus(report, ReportStatus.inReview),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('En revisión'),
                      ),
                    OutlinedButton.icon(
                      key: const Key('moderation_report_dismiss_button'),
                      onPressed: actionsLocked
                          ? null
                          : () => _submitStatus(report, ReportStatus.dismissed),
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      label: const Text('Desestimar'),
                    ),
                    FilledButton.icon(
                      key: const Key('moderation_report_resolve_button'),
                      onPressed: actionsLocked
                          ? null
                          : () => _submitStatus(report, ReportStatus.resolved),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Resolver'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
