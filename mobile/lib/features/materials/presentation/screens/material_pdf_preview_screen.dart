import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/widgets/form_error_banner.dart';
import '../../../../core/widgets/loading_state.dart';
import '../../../auth/presentation/login_screen.dart';
import '../../domain/material_content_policy.dart';
import '../providers/material_download_provider.dart';
import '../providers/material_preview_provider.dart';

/// Pantalla de previsualización de PDF en Mobile (#403, #404).
///
/// - Consulta el PDF autorizado a través del Gateway sin exigir descarga manual previa.
/// - Renderiza la página completa con PDFium, manteniendo el diseño del archivo.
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
  bool _downloadingFallback = false;
  String? _fallbackError;
  String? _fallbackSavedMessage;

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

  Future<void> _downloadAndOpenFallback() async {
    if (_downloadingFallback) return;
    setState(() {
      _downloadingFallback = true;
      _fallbackError = null;
      _fallbackSavedMessage = null;
    });
    try {
      final result = await ref
          .read(materialDownloadProvider.notifier)
          .download(widget.materialId, versionId: widget.versionId);
      if (!mounted || result == null) return;
      try {
        await ref
            .read(materialFileHandlerProvider)
            .open(result.savedPath, result.download.mimeType);
        if (!mounted) return;
        setState(() {
          _fallbackSavedMessage =
              'Archivo descargado: ${result.download.fileName}';
        });
      } catch (openError) {
        if (!mounted) return;
        setState(() {
          _fallbackSavedMessage =
              'Archivo descargado: ${result.download.fileName}';
          _fallbackError = materialFileErrorMessage(openError);
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _fallbackError = materialFileErrorMessage(error);
      });
    } finally {
      if (mounted) {
        setState(() => _downloadingFallback = false);
      }
    }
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
    final title = widget.title?.trim();
    final displayTitle = title != null && title.isNotEmpty
        ? title
        : 'Vista previa de PDF';

    Widget scaffold(Widget body) => _PdfPreviewScaffold(
      title: displayTitle,
      onExit: () => _exitViewer(context),
      body: body,
    );

    if (state.hasError) {
      return scaffold(_buildErrorView(context, state, notifier));
    }

    const loading = Center(
      child: LoadingState(
        key: Key('pdf_preview_loading_state'),
        message: 'Cargando previsualización del PDF...',
      ),
    );
    final download = state.document;
    if (download == null) return scaffold(loading);

    Widget unreadableDocument() => scaffold(
      _buildErrorView(
        context,
        state.copyWith(
          failureKind: MaterialPreviewFailureKind.invalidDocument,
          errorMessage: 'No se pudo leer el archivo con el visor de PDF.',
        ),
        notifier,
      ),
    );

    return PdfDocumentViewBuilder(
      documentRef: ref.watch(materialPdfDocumentRefProvider(download)),
      loadingBuilder: (_) => scaffold(loading),
      errorBuilder: (_, _, _) => unreadableDocument(),
      builder: (_, document) {
        if (document == null || document.pages.isEmpty) {
          return unreadableDocument();
        }
        return _LoadedPdfPreview(
          key: ObjectKey(download),
          document: document,
          title: displayTitle,
          fileName: download.fileName.isNotEmpty
              ? download.fileName
              : (widget.fileName ?? 'documento.pdf'),
          byteCount: download.bytes.length,
          onExit: () => _exitViewer(context),
          onOpenExternal: notifier.openInSystemViewer,
          isOpeningNative: state.isOpeningNative,
          nativeOpenError: state.nativeOpenError,
        );
      },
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
      _ => (Icons.cloud_off_rounded, 'Previsualización no disponible'),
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
                message:
                    state.errorMessage ??
                    'No fue posible abrir la previsualización del archivo.',
              ),
              const SizedBox(height: 8),
              if (state.document != null) ...[
                if (state.nativeOpenError case final error?)
                  FormErrorBanner(message: error),
                _PdfExternalButton(
                  onPressed: notifier.openInSystemViewer,
                  isOpening: state.isOpeningNative,
                ),
              ],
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
                  onPressed: _downloadingFallback ? null : notifier.retry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reintentar previsualización'),
                ),
                const SizedBox(height: 10),
              ],
              if (!widget.isAdmin &&
                  (state.failureKind ==
                          MaterialPreviewFailureKind.invalidDocument ||
                      state.failureKind ==
                          MaterialPreviewFailureKind.serviceUnavailable)) ...[
                FilledButton.icon(
                  key: const Key('pdf_preview_download_fallback_button'),
                  onPressed: _downloadingFallback
                      ? null
                      : _downloadAndOpenFallback,
                  icon: _downloadingFallback
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded),
                  label: Text(
                    _downloadingFallback
                        ? 'Descargando archivo...'
                        : 'Descargar y abrir externamente',
                  ),
                ),
                if (_fallbackSavedMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _fallbackSavedMessage!,
                    key: const Key('pdf_preview_download_fallback_status'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_fallbackError != null) ...[
                  const SizedBox(height: 8),
                  FormErrorBanner(
                    key: const Key('pdf_preview_download_fallback_error'),
                    message: _fallbackError,
                  ),
                ],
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

class _PdfPreviewScaffold extends StatelessWidget {
  const _PdfPreviewScaffold({
    required this.title,
    required this.onExit,
    required this.body,
    this.actions = const [],
  });

  final String title;
  final VoidCallback onExit;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('pdf_preview_back_button'),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver al detalle',
          onPressed: onExit,
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        centerTitle: true,
        actions: actions,
      ),
      body: SafeArea(child: body),
    );
  }
}

class _LoadedPdfPreview extends StatefulWidget {
  const _LoadedPdfPreview({
    super.key,
    required this.document,
    required this.title,
    required this.fileName,
    required this.byteCount,
    required this.onExit,
    required this.onOpenExternal,
    required this.isOpeningNative,
    required this.nativeOpenError,
  });

  final PdfDocument document;
  final String title;
  final String fileName;
  final int byteCount;
  final VoidCallback onExit;
  final VoidCallback onOpenExternal;
  final bool isOpeningNative;
  final String? nativeOpenError;

  @override
  State<_LoadedPdfPreview> createState() => _LoadedPdfPreviewState();
}

class _LoadedPdfPreviewState extends State<_LoadedPdfPreview> {
  final _transform = TransformationController();
  int _page = 1;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _goToPage(int number) {
    _transform.value = Matrix4.identity();
    setState(() => _page = number);
  }

  void _zoomBy(double step) {
    final scale = (_transform.value.getMaxScaleOnAxis() + step).clamp(1.0, 3.0);
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final pageCount = widget.document.pages.length;

    return _PdfPreviewScaffold(
      title: widget.title,
      onExit: widget.onExit,
      actions: [
        ValueListenableBuilder<Matrix4>(
          valueListenable: _transform,
          builder: (_, matrix, _) {
            final scale = matrix.getMaxScaleOnAxis();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('pdf_preview_zoom_out_button'),
                  tooltip: 'Reducir zoom',
                  onPressed: scale > 1.0 ? () => _zoomBy(-0.25) : null,
                  icon: const Icon(Icons.zoom_out_rounded),
                ),
                IconButton(
                  key: const Key('pdf_preview_zoom_in_button'),
                  tooltip: 'Aumentar zoom',
                  onPressed: scale < 3.0 ? () => _zoomBy(0.25) : null,
                  icon: const Icon(Icons.zoom_in_rounded),
                ),
              ],
            );
          },
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            tileColor: colors.surfaceContainerLow,
            leading: Icon(Icons.picture_as_pdf_rounded, color: colors.primary),
            title: Text(
              widget.fileName,
              key: const Key('pdf_preview_filename'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${_formatBytes(widget.byteCount)} · Página $_page de $pageCount',
              key: const Key('pdf_preview_metadata'),
            ),
          ),
          Expanded(
            child: ColoredBox(
              color: colors.surfaceContainer,
              child: InteractiveViewer(
                key: const Key('pdf_preview_document_canvas'),
                transformationController: _transform,
                alignment: Alignment.center,
                maxScale: 3.0,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: PdfPageView(
                    key: ValueKey('pdf_preview_page_$_page'),
                    document: widget.document,
                    pageNumber: _page,
                  ),
                ),
              ),
            ),
          ),
          if (widget.nativeOpenError case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: FormErrorBanner(
                key: const Key('pdf_preview_native_error'),
                message: error,
              ),
            ),
          Container(
            color: colors.surfaceContainerLow,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (pageCount > 1)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const Key('pdf_preview_prev_page_button'),
                        tooltip: 'Página anterior',
                        onPressed: _page > 1
                            ? () => _goToPage(_page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        '$_page / $pageCount',
                        key: const Key('pdf_preview_page_indicator'),
                      ),
                      IconButton(
                        key: const Key('pdf_preview_next_page_button'),
                        tooltip: 'Página siguiente',
                        onPressed: _page < pageCount
                            ? () => _goToPage(_page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                _PdfExternalButton(
                  onPressed: widget.onOpenExternal,
                  isOpening: widget.isOpeningNative,
                ),
                TextButton.icon(
                  key: const Key('pdf_preview_close_button'),
                  onPressed: widget.onExit,
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Volver al detalle'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PdfExternalButton extends StatelessWidget {
  const _PdfExternalButton({required this.onPressed, required this.isOpening});

  final VoidCallback onPressed;
  final bool isOpening;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('pdf_preview_open_external_button'),
      onPressed: isOpening ? null : onPressed,
      icon: const Icon(Icons.open_in_new_rounded, size: 18),
      label: Text(
        isOpening ? 'Abriendo lector...' : 'Abrir en lector del sistema',
      ),
    );
  }
}
