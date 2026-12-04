import '../widgets/material_publication_badges.dart';
import '../../../auth/data/mock_auth_repository.dart';

import 'package:apuntesuct_mobile/core/widgets/empty_state.dart';
import 'package:apuntesuct_mobile/core/errors/api_exception.dart';
import 'package:apuntesuct_mobile/core/widgets/error_state.dart';
import 'package:apuntesuct_mobile/core/widgets/loading_state.dart';
import 'package:apuntesuct_mobile/features/materials/domain/material_content_policy.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_detail.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_status.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_summary.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/providers/material_detail_provider.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/validation/material_upload_validation.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_download_actions.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_external_link_section.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/screens/material_pdf_preview_screen.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_version_history.dart';
import 'package:apuntesuct_mobile/features/materials/presentation/widgets/material_version_upload_sheet.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/material_favorite_button.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/material_rating_section.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/widgets/material_report_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class MaterialDetailScreen extends StatelessWidget {
  final MaterialDetail? _detail;
  final String? _explicitId;

  /// Seam para tests: reemplaza el selector nativo de la hoja de subida
  /// sin usar MethodChannels.
  final Future<MaterialPickedFile?> Function()? versionPickFile;

  const MaterialDetailScreen({
    super.key,
    required MaterialDetail detail,
    this.versionPickFile,
  }) : _detail = detail, // ignore: prefer_initializing_formals
       _explicitId = null;

  MaterialDetailScreen.byId({
    super.key,
    required String materialId,
    MaterialSummary? initialSummary,
    this.versionPickFile,
  }) : _explicitId = materialId,
       _detail = initialSummary != null
           ? MaterialDetail(summary: initialSummary)
           : null;

  String get materialId => _explicitId ?? _detail?.summary.id ?? '';

  MaterialDetail get detail =>
      _detail ??
      MaterialDetail(
        summary: MaterialSummary(id: materialId, title: ''),
      );

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB'];
    var i = 0;
    double d = bytes.toDouble();
    while (d >= 1024 && i < suffixes.length - 1) {
      d /= 1024;
      i++;
    }
    return '${d.toStringAsFixed(1)} ${suffixes[i]}';
  }

  @override
  Widget build(BuildContext context) {
    final localDetail = _detail;

    // Si se pasa un ID explícito, delegamos a Riverpod para fetching
    if (_explicitId != null) {
      return Consumer(
        builder: (context, ref, child) {
          final detailAsync = ref.watch(materialDetailProvider(materialId));

          return Scaffold(
            appBar: AppBar(
              title: const Text('Detalle del Material'),
              centerTitle: true,
            ),
            body: Builder(
              builder: (context) {
                // 1. Si la petición falló, mostramos el error sin importar si había resumen previo
                if (detailAsync.hasError) {
                  final error = detailAsync.error;
                  if (error.isNotFound) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const EmptyState(
                              title: 'Material no encontrado',
                              subtitle: 'El material solicitado no existe o fue eliminado del catálogo.',
                            ),
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.arrow_back),
                              label: const Text('Volver al catálogo'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return Center(
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ErrorState.fromMessage(
                        message: apiErrorMessage(
                          error,
                          fallback: 'No fue posible cargar el material. Verifica tu conexión.',
                        ),
                        onRetry: () =>
                            ref.invalidate(materialDetailProvider(materialId)),
                      ),
                    ),
                  );
                }

                // 2. Si está cargando y hay un resumen local disponible, lo muestra como placeholder
                if (detailAsync.isLoading) {
                  if (localDetail != null &&
                      localDetail.summary.title.isNotEmpty) {
                    return _buildBody(context, localDetail);
                  }
                  return const LoadingState(
                    message: 'Cargando información del material...',
                  );
                }

                // 3. Cuando los datos llegan con éxito
                final loadedDetail = detailAsync.value;
                if (loadedDetail != null) {
                  return _buildBody(context, loadedDetail);
                }

                return _buildBody(context, localDetail ?? detail);
              },
            ),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle del Material'),
        centerTitle: true,
      ),
      body: _buildBody(context, localDetail ?? detail),
    );
  }

  Widget _buildBody(BuildContext context, MaterialDetail data) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final summary = data.summary;
    final currentVersion = data.currentVersion;
    final contentKind = classifyMaterialContent(data);
    final isLink = isExternalLinkMaterial(data);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                  summary.subjectName,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Chip(
                label: Text(
                  summary.academicYear != null
                      ? '${summary.academicYear}'
                      : 'Sin año',
                ),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              Chip(
                label: Text(summary.materialType.toUpperCase()),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              MaterialPublicationBadges(material: summary),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            summary.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Subido por ${summary.authorName}\n${summary.careerName}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.outline,
            ),
          ),
          if (summary.professor != null && summary.professor!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              summary.professor!.startsWith('Docente:')
                  ? summary.professor!
                  : 'Docente: ${summary.professor}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (currentVersion != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Versión actual: v${currentVersion.versionNumber}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (currentVersion.originalFileName != null)
                    Text(
                      '(${currentVersion.originalFileName})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.outline,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
          const Divider(height: 32),
          Text(
            'Descripción',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            summary.description.isNotEmpty
                ? summary.description
                : 'Sin descripción proporcionada.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          if (data.tags.isNotEmpty) ...[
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
              children: data.tags
                  .map(
                    (tag) => Chip(
                      label: Text(tag),
                      backgroundColor: colorScheme.surfaceContainerHighest,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 20),
          ],
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              child: Row(
                children: [
                  Expanded(
                    child: _buildStatColumn(
                      context,
                      'Descargas',
                      '${summary.downloadCount}',
                      Icons.download,
                      colorScheme.primary,
                    ),
                  ),
                  Expanded(
                    child: _buildStatColumn(
                      context,
                      'Calificación',
                      summary.rating.toStringAsFixed(1),
                      Icons.star,
                      Colors.amber.shade700,
                    ),
                  ),
                  Expanded(
                    child: isLink
                        ? _buildStatColumn(
                            context,
                            'Recurso',
                            'Enlace',
                            Icons.link_rounded,
                            colorScheme.secondary,
                          )
                        : _buildStatColumn(
                            context,
                            'Tamaño',
                            _formatBytes(
                              currentVersion?.fileSizeBytes ??
                                  data.fileSizeBytes,
                            ),
                            Icons.folder_zip,
                            colorScheme.secondary,
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          if (summary.isPublished ||
              summary.reviewStatus == MaterialStatus.approved) ...[
            MaterialFavoriteButton(
              materialId: materialId,
              materialSummary: summary,
              compact: false,
            ),
            const SizedBox(height: 12),
          ],
          if (summary.isPublished) ...[
            MaterialRatingSection(
              materialId: materialId,
              uploaderId: summary.uploaderId,
              isPublished: summary.isPublished,
            ),
            const SizedBox(height: 16),
          ],
          if (contentKind == MaterialContentKind.externalLink) ...[
            MaterialExternalLinkSection(
              materialId: materialId,
              externalLink: data.externalLink,
              isPrimaryLink: true,
            ),
            const SizedBox(height: 12),
          ],
          if (summary.canDownload) ...[
            if (contentKind == MaterialContentKind.pdfPreviewable) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 48,
                ),
                child: OutlinedButton.icon(
                  key: ValueKey('preview-pdf-detail-$materialId'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MaterialPdfPreviewScreen(
                        materialId: materialId,
                        versionId: currentVersion?.id,
                        title: summary.title,
                        fileName: currentVersion?.originalFileName,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Previsualizar PDF'),
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              _buildNonPreviewableFormatNotice(
                context: context,
                formatLabel: materialDetailFormatLabel(data),
              ),
              const SizedBox(height: 12),
            ],
            MaterialDownloadActions(
              materialId: materialId,
              versionId: currentVersion?.id,
            ),
            if (data.externalLink != null &&
                data.externalLink!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              MaterialExternalLinkSection(
                materialId: materialId,
                externalLink: data.externalLink,
                isPrimaryLink: false,
              ),
            ],
            const SizedBox(height: 12),
            Consumer(
              builder: (context, ref, _) {
                final user = ref.watch(authStateProvider).asData?.value;
                if (user == null ||
                    !user.active ||
                    user.id != summary.uploaderId) {
                  return const SizedBox.shrink();
                }
                return OutlinedButton.icon(
                  onPressed: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => MaterialVersionUploadSheet(
                      materialId: materialId,
                      currentVersionNumber: currentVersion?.versionNumber,
                      pickFile: versionPickFile,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('Subir nueva versión'),
                );
              },
            ),
          ],
          const SizedBox(height: 28),
          if (summary.isPublished)
            MaterialVersionHistory(materialId: materialId, detail: data),
          if (summary.id.isNotEmpty || materialId.isNotEmpty) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: ValueKey(
                'report-material-detail-${summary.id.isNotEmpty ? summary.id : materialId}',
              ),
              onPressed: () => _openReportSheet(context, summary),
              icon: const Icon(Icons.flag_outlined),
              label: const Text('Reportar material'),
            ),
          ],
        ],
      ),
    );
  }

  void _openReportSheet(BuildContext context, MaterialSummary summary) {
    final resolvedId = summary.id.isNotEmpty ? summary.id : materialId;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: MaterialReportForm(
            materialId: resolvedId,
            materialTitle: summary.title.isNotEmpty
                ? summary.title
                : 'Material #$resolvedId',
          ),
        ),
      ),
    );
  }

  Widget _buildNonPreviewableFormatNotice({
    required BuildContext context,
    required String formatLabel,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      key: ValueKey('non-previewable-format-notice-$materialId'),
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.description_outlined, color: colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vista previa no disponible para $formatLabel',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'La previsualización dentro de la app solo está disponible para archivos PDF. Descarga este material para abrirlo con una aplicación externa compatible.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatColumn(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color iconColor,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: iconColor, size: 20),
        const SizedBox(height: 4),
        Text(
          value,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
