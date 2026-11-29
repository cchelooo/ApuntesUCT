import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/form_error_banner.dart';
import '../../../../core/widgets/loading_state.dart';
import '../../../auth/presentation/login_screen.dart';
import '../providers/material_preview_provider.dart';

/// Pantalla de previsualización de PDF en Mobile (#403, #404).
///
/// - Consulta el PDF autorizado a través del Gateway sin exigir descarga manual previa.
/// - Permite regresar a la pantalla anterior (Detalle o Revisión) en todo momento.
/// - Maneja carga y fallos de lectura, acceso denegado (403), sesión o acceso
///   vencido (401) y archivo no disponible (404) sin bloquear el visor ni
///   realizar reintentos automáticos infinitos ni accesos a MinIO.
class MaterialPdfPreviewScreen extends ConsumerStatefulWidget {
  const MaterialPdfPreviewScreen({
    required this.materialId,
    this.versionId,
    this.title,
    this.fileName,
    this.isAdmin = false,
    this.onSignInRecovery,
    super.key,
  });

  final String materialId;
  final String? versionId;
  final String? title;
  final String? fileName;
  final bool isAdmin;

  /// Callback opcional para personalizar el retorno o recuperación de sesión en pruebas o rutas.
  final VoidCallback? onSignInRecovery;

  @override
  ConsumerState<MaterialPdfPreviewScreen> createState() =>
      _MaterialPdfPreviewScreenState();
}

class _MaterialPdfPreviewScreenState
    extends ConsumerState<MaterialPdfPreviewScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(materialPreviewProvider.notifier)
          .loadPreview(
            widget.materialId,
            versionId: widget.versionId,
            admin: widget.isAdmin,
          );
    });
  }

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

  void _exitViewer(BuildContext context) {
    final navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
      return;
    }
    try {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/materials/${Uri.encodeComponent(widget.materialId)}');
        }
      }
    } catch (_) {}
  }

  void _recoverSession(BuildContext context) {
    if (widget.onSignInRecovery != null) {
      widget.onSignInRecovery!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/login');
      return;
    }
    final navigator = Navigator.maybeOf(context);
    if (navigator != null) {
      navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(materialPreviewProvider);
    final notifier = ref.read(materialPreviewProvider.notifier);
    final displayTitle = (widget.title != null && widget.title!.trim().isNotEmpty)
        ? widget.title!.trim()
        : 'Vista previa de PDF';

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('pdf_preview_back_button'),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver al detalle',
          onPressed: () => _exitViewer(context),
        ),
        title: Text(
          displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          if (state.isReady) ...[
            IconButton(
              key: const Key('pdf_preview_zoom_out_button'),
              tooltip: 'Reducir zoom',
              onPressed: state.zoom <= 0.75 ? null : notifier.zoomOut,
              icon: const Icon(Icons.zoom_out_rounded),
            ),
            IconButton(
              key: const Key('pdf_preview_zoom_in_button'),
              tooltip: 'Aumentar zoom',
              onPressed: state.zoom >= 2.5 ? null : notifier.zoomIn,
              icon: const Icon(Icons.zoom_in_rounded),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: _buildContent(context, state, notifier),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    MaterialPreviewState state,
    MaterialPreviewNotifier notifier,
  ) {
    if (state.isLoading) {
      return const Center(
        child: LoadingState(
          key: Key('pdf_preview_loading_state'),
          message: 'Cargando previsualización del PDF...',
        ),
      );
    }

    if (state.hasError) {
      return _buildErrorView(context, state, notifier);
    }

    final doc = state.document;
    if (doc == null) {
      return const Center(
        child: LoadingState(
          key: Key('pdf_preview_loading_state'),
          message: 'Preparando visor de PDF...',
        ),
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentPageIndex = (state.currentPage - 1).clamp(
      0,
      state.extractedPages.isEmpty ? 0 : state.extractedPages.length - 1,
    );
    final pageText = state.extractedPages.isEmpty
        ? 'Documento PDF listo para consulta.'
        : state.extractedPages[currentPageIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Barra informativa del documento autorizado
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            border: Border(
              bottom: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.picture_as_pdf_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      doc.fileName.isNotEmpty
                          ? doc.fileName
                          : (widget.fileName ?? 'documento.pdf'),
                      key: const Key('pdf_preview_filename'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Text(
                '${_formatBytes(doc.bytes.length)} · Página ${state.currentPage} de ${state.pageCount}',
                key: const Key('pdf_preview_metadata'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),

        // Lienzo de lectura del PDF
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Card(
                  key: const Key('pdf_preview_document_canvas'),
                  elevation: 1,
                  color: colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: colorScheme.outlineVariant),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'PDF · Página ${state.currentPage}/${state.pageCount}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Text(
                              'Zoom ${(state.zoom * 100).round()}%',
                              key: const Key('pdf_preview_zoom_label'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        SelectableText(
                          pageText,
                          key: const Key('pdf_preview_page_content'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14 * state.zoom,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        if (state.nativeOpenError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: FormErrorBanner(
              key: const Key('pdf_preview_native_error'),
              message: state.nativeOpenError,
            ),
          ),

        // Controles inferiores de paginación, lector externo opcional y retorno
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            border: Border(
              top: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (state.pageCount > 1)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('pdf_preview_prev_page_button'),
                      tooltip: 'Página anterior',
                      onPressed:
                          state.currentPage > 1 ? notifier.previousPage : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text(
                      '${state.currentPage} / ${state.pageCount}',
                      key: const Key('pdf_preview_page_indicator'),
                      style: theme.textTheme.labelLarge,
                    ),
                    IconButton(
                      key: const Key('pdf_preview_next_page_button'),
                      tooltip: 'Página siguiente',
                      onPressed: state.currentPage < state.pageCount
                          ? notifier.nextPage
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
              OutlinedButton.icon(
                key: const Key('pdf_preview_open_external_button'),
                onPressed:
                    state.isOpeningNative ? null : notifier.openInSystemViewer,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(
                  state.isOpeningNative
                      ? 'Abriendo lector...'
                      : 'Abrir en lector del sistema',
                ),
              ),
              TextButton.icon(
                key: const Key('pdf_preview_close_button'),
                onPressed: () => _exitViewer(context),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Volver al detalle'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView(
    BuildContext context,
    MaterialPreviewState state,
    MaterialPreviewNotifier notifier,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (IconData icon, String title) = switch (state.failureKind) {
      MaterialPreviewFailureKind.sessionExpired => (
        Icons.lock_clock_outlined,
        'Sesión o acceso vencido',
      ),
      MaterialPreviewFailureKind.accessDenied => (
        Icons.gpp_bad_outlined,
        'Acceso denegado',
      ),
      MaterialPreviewFailureKind.notAvailable => (
        Icons.find_in_page_outlined,
        'Archivo no disponible',
      ),
      MaterialPreviewFailureKind.invalidDocument => (
        Icons.broken_image_outlined,
        'No se pudo leer el PDF',
      ),
      _ => (
        Icons.cloud_off_rounded,
        'Previsualización no disponible',
      ),
    };

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            key: const Key('pdf_preview_error_state'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(icon, size: 56, color: colorScheme.error),
              const SizedBox(height: 16),
              Text(
                title,
                key: const Key('pdf_preview_error_title'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              if (state.statusCode != null) ...[
                const SizedBox(height: 6),
                Center(
                  child: Container(
                    key: Key('pdf_preview_error_code_${state.statusCode}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Código HTTP ${state.statusCode}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FormErrorBanner(
                key: const Key('pdf_preview_error_message'),
                message: state.errorMessage ??
                    'No fue posible abrir la previsualización del archivo.',
              ),
              const SizedBox(height: 8),
              if (state.isSessionExpired) ...[
                FilledButton.icon(
                  key: const Key('pdf_preview_login_recovery_button'),
                  onPressed: () => _recoverSession(context),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Iniciar sesión'),
                ),
                const SizedBox(height: 10),
              ],
              if (state.canRetry) ...[
                FilledButton.tonalIcon(
                  key: const Key('pdf_preview_retry_button'),
                  onPressed: notifier.retry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reintentar previsualización'),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                key: const Key('pdf_preview_exit_button'),
                onPressed: () => _exitViewer(context),
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Salir del visor'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
