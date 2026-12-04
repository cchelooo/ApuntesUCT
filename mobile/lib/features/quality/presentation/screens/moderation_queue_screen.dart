import 'package:apuntesuct_mobile/core/widgets/empty_state.dart';
import 'package:apuntesuct_mobile/core/widgets/error_state.dart';
import 'package:apuntesuct_mobile/core/widgets/loading_state.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_summary_card.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/moderation_model.dart';
import 'package:apuntesuct_mobile/features/quality/domain/models/report_model.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_queue_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/moderation_reports_provider.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/moderation_report_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _ModerationPanelTab { materials, reports }

/// Vista privada para que personas moderadoras revisen materiales y reportes (#409, #421, #422, #435).
class ModerationQueueScreen extends ConsumerStatefulWidget {
  final String? userRole;

  const ModerationQueueScreen({super.key, this.userRole});

  @override
  ConsumerState<ModerationQueueScreen> createState() =>
      _ModerationQueueScreenState();
}

class _ModerationQueueScreenState extends ConsumerState<ModerationQueueScreen> {
  final ScrollController _scrollController = ScrollController();
  _ModerationPanelTab _activeTab = _ModerationPanelTab.materials;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 150) {
      if (_activeTab == _ModerationPanelTab.materials) {
        ref.read(moderationQueueProvider.notifier).loadNextPage();
      } else {
        ref.read(moderationReportsProvider.notifier).loadNextPage();
      }
    }
  }

  void _openReportDetail(Report report) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ModerationReportDetailSheet(initialReport: report),
    );
  }

  IconData _reportStatusIcon(ReportStatus status) => switch (status) {
    ReportStatus.open => Icons.flag_outlined,
    ReportStatus.inReview => Icons.visibility_outlined,
    ReportStatus.resolved => Icons.check_circle_outline,
    ReportStatus.dismissed => Icons.cancel_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final effectiveRole =
        widget.userRole ?? ref.watch(moderationUserRoleProvider);
    final isAuthorized = isModeratorRole(effectiveRole);

    if (!isAuthorized) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Cola de Moderación'),
          centerTitle: true,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  'Acceso restringido',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'No cuentas con permisos de moderación para visualizar esta sección.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (Navigator.of(context).canPop()) ...[
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Volver'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final isMaterialsTab = _activeTab == _ModerationPanelTab.materials;
    final state = ref.watch(moderationQueueProvider);
    final reportsState = ref.watch(moderationReportsProvider);
    final isPendingFilter =
        state.statusFilter == QualityMaterialStatus.pendingReview;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cola de Moderación'),
        centerTitle: true,
        actions: [
          IconButton(
            key: const Key('moderation_refresh_button'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualizar cola',
            onPressed:
                (isMaterialsTab ? state.isLoading : reportsState.isLoading)
                ? null
                : () {
                    if (isMaterialsTab) {
                      ref.read(moderationQueueProvider.notifier).refresh();
                    } else {
                      ref.read(moderationReportsProvider.notifier).refresh();
                    }
                  },
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: SegmentedButton<_ModerationPanelTab>(
              key: const Key('moderation_panel_section_tabs'),
              segments: const [
                ButtonSegment<_ModerationPanelTab>(
                  value: _ModerationPanelTab.materials,
                  icon: Icon(Icons.folder_open_outlined),
                  label: Text('Materiales'),
                ),
                ButtonSegment<_ModerationPanelTab>(
                  value: _ModerationPanelTab.reports,
                  icon: Icon(Icons.flag_outlined),
                  label: Text('Reportes'),
                ),
              ],
              selected: {_activeTab},
              onSelectionChanged: (selection) {
                if (selection.isEmpty) return;
                setState(() => _activeTab = selection.first);
              },
            ),
          ),
          if (isMaterialsTab) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: SegmentedButton<QualityMaterialStatus>(
                key: const Key('moderation_status_filter'),
                segments: const [
                  ButtonSegment<QualityMaterialStatus>(
                    value: QualityMaterialStatus.pendingReview,
                    icon: Icon(Icons.pending_actions_outlined),
                    label: Text('Pendientes'),
                  ),
                  ButtonSegment<QualityMaterialStatus>(
                    value: QualityMaterialStatus.published,
                    icon: Icon(Icons.verified_outlined),
                    label: Text('Publicados'),
                  ),
                ],
                selected: {state.statusFilter},
                onSelectionChanged: state.isLoading
                    ? null
                    : (selection) {
                        if (selection.isEmpty) return;
                        ref
                            .read(moderationQueueProvider.notifier)
                            .setStatusFilter(selection.first);
                      },
              ),
            ),
            if (!state.isLoading &&
                state.errorMessage == null &&
                state.items.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Text(
                  isPendingFilter
                      ? 'Pendientes por revisar: ${state.total}'
                      : 'Publicados disponibles para verificación: ${state.total}',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () =>
                    ref.read(moderationQueueProvider.notifier).refresh(),
                child: _buildBody(context, state),
              ),
            ),
          ] else ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: SegmentedButton<ReportStatus>(
                key: const Key('moderation_reports_status_filter'),
                segments: const [
                  ButtonSegment<ReportStatus>(
                    value: ReportStatus.open,
                    label: Text('Abiertos'),
                  ),
                  ButtonSegment<ReportStatus>(
                    value: ReportStatus.inReview,
                    label: Text('En revisión'),
                  ),
                  ButtonSegment<ReportStatus>(
                    value: ReportStatus.resolved,
                    label: Text('Resueltos'),
                  ),
                  ButtonSegment<ReportStatus>(
                    value: ReportStatus.dismissed,
                    label: Text('Desestimados'),
                  ),
                ],
                selected: {reportsState.statusFilter ?? ReportStatus.open},
                onSelectionChanged: reportsState.isLoading
                    ? null
                    : (selection) {
                        if (selection.isEmpty) return;
                        ref
                            .read(moderationReportsProvider.notifier)
                            .setStatusFilter(selection.first);
                      },
              ),
            ),
            if (!reportsState.isLoading &&
                reportsState.errorMessage == null &&
                reportsState.items.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Text(
                  'Reportes en estado ${(reportsState.statusFilter ?? ReportStatus.open).label.toLowerCase()}: ${reportsState.total}',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () =>
                    ref.read(moderationReportsProvider.notifier).refresh(),
                child: _buildReportsBody(context, reportsState),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, ModerationQueueState state) {
    if (state.isLoading) {
      return const LoadingState(message: 'Cargando cola de revisión...');
    }

    if (state.errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ErrorState.fromMessage(
            error: state.error,
            message: state.errorMessage!,
            onRetry: () => ref.read(moderationQueueProvider.notifier).refresh(),
          ),
        ),
      );
    }

    if (state.items.isEmpty) {
      final isPendingFilter =
          state.statusFilter == QualityMaterialStatus.pendingReview;
      return Center(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: EmptyState(
              title: isPendingFilter
                  ? 'Sin materiales pendientes'
                  : 'Sin materiales publicados',
              subtitle: isPendingFilter
                  ? 'No hay materiales esperando revisión en este momento.'
                  : 'No hay materiales publicados para gestionar su verificación.',
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: state.items.length + (state.isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          );
        }

        final item = state.items[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(
                'ID: ${item.materialId}',
                key: Key('pending_material_id_${item.materialId}'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontFamily: 'monospace',
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            MaterialSummaryCard(
              material: item.toMaterialSummary(),
              onTap: () => context.push(
                '/moderation/materials/${Uri.encodeComponent(item.materialId)}',
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildReportsBody(BuildContext context, ModerationReportsState state) {
    if (state.isLoading) {
      return const LoadingState(message: 'Cargando reportes...');
    }

    if (state.errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ErrorState.fromMessage(
            error: state.error,
            message: state.errorMessage!,
            onRetry: () =>
                ref.read(moderationReportsProvider.notifier).refresh(),
          ),
        ),
      );
    }

    if (state.items.isEmpty) {
      return const Center(
        child: SingleChildScrollView(
          physics: AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.all(24),
            child: EmptyState(
              title: 'Sin reportes en este estado',
              subtitle:
                  'No hay reportes registrados bajo el filtro seleccionado.',
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: state.items.length + (state.isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          );
        }

        final report = state.items[index];
        return Card(
          key: Key('moderation_report_card_${report.id}'),
          margin: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openReportDetail(report),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        report.reason.label,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Semantics(
                        label: 'Estado del reporte: ${report.status.label}',
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            _reportStatusIcon(report.status),
                            size: 15,
                          ),
                          label: Text(report.status.label),
                        ),
                      ),
                    ],
                  ),
                  if (report.details != null &&
                      report.details!.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      report.details!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    'Material: ${report.materialId}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
