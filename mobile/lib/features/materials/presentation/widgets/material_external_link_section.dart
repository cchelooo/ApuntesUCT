import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/material_content_policy.dart';
import '../providers/material_external_link_provider.dart';

/// Sección de detalle para manejar enlaces externos de materiales `LINK` o
/// enlaces complementarios respetando esquemas permitidos y errores de apertura (#405).
class MaterialExternalLinkSection extends StatefulWidget {
  const MaterialExternalLinkSection({
    super.key,
    required this.materialId,
    required this.externalLink,
    this.isPrimaryLink = true,
  });

  final String materialId;
  final String? externalLink;
  final bool isPrimaryLink;

  @override
  State<MaterialExternalLinkSection> createState() =>
      _MaterialExternalLinkSectionState();
}

class _MaterialExternalLinkSectionState
    extends State<MaterialExternalLinkSection> {
  bool _opening = false;
  String? _openError;

  Future<void> _openExternalLink(Uri uri) async {
    if (_opening) return;
    // Revalidación defensiva antes de abrir externamente.
    final recheck = validateMaterialExternalLink(uri.toString());
    if (!recheck.isSafe || recheck.uri == null) {
      setState(() {
        _openError = recheck.reason ?? 'Este enlace no cumple las reglas de seguridad y no se puede abrir.';
      });
      return;
    }

    setState(() {
      _opening = true;
      _openError = null;
    });

    try {
      MaterialExternalLinkOpener opener;
      try {
        final container = ProviderScope.containerOf(context, listen: false);
        opener = container.read(materialExternalLinkOpenerProvider);
      } catch (_) {
        // Árbol aislado sin ProviderScope: evita cierres inesperados.
        setState(() {
          _openError = 'No fue posible abrir el enlace externo en este momento. Puedes copiar la dirección.';
        });
        return;
      }

      final launched = await opener(recheck.uri!);
      if (!mounted) return;
      if (!launched) {
        setState(() {
          _openError = 'No se encontró un navegador compatible para abrir este enlace. Puedes copiar la dirección y abrirla manualmente.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _openError = 'Ocurrió un error al intentar abrir el enlace externo. Puedes intentarlo nuevamente o copiar la dirección.';
      });
    } finally {
      if (mounted) {
        setState(() => _opening = false);
      }
    }
  }

  Future<void> _copyExternalLink(Uri uri) async {
    try {
      await Clipboard.setData(ClipboardData(text: uri.toString()));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('Enlace copiado al portapapeles.')),
        );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _openError = 'No fue posible copiar el enlace al portapapeles.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final validation = validateMaterialExternalLink(widget.externalLink);
    if (!widget.isPrimaryLink && validation.isAbsent) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (validation.isAbsent) {
      return Card(
        key: ValueKey('external-link-unavailable-${widget.materialId}'),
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
              Icon(Icons.link_off_rounded, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Enlace externo no disponible',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Este recurso no tiene una dirección externa válida disponible para abrir.',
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

    if (validation.isUnsafe) {
      return Card(
        key: ValueKey('external-link-blocked-${widget.materialId}'),
        elevation: 0,
        color: colorScheme.errorContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.gpp_bad_outlined, color: colorScheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Enlace bloqueado por seguridad',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      validation.reason ?? 'Este enlace no usa un esquema permitido y no se abrirá.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer,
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

    final uri = validation.uri!;
    final title = widget.isPrimaryLink
        ? 'Enlace externo'
        : 'Enlace externo de referencia';
    final description = widget.isPrimaryLink
        ? 'Este material se abre fuera de la aplicación en el navegador del dispositivo.'
        : 'Este material también incluye un enlace externo que se abre en el navegador.';

    return Card(
      key: ValueKey('external-link-card-${widget.materialId}'),
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.public_rounded, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                uri.toString(),
                key: ValueKey('external-link-url-${widget.materialId}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: widget.isPrimaryLink
                  ? FilledButton.icon(
                      key: ValueKey('open-external-link-${widget.materialId}'),
                      onPressed: _opening ? null : () => _openExternalLink(uri),
                      icon: _opening
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.open_in_new_rounded),
                      label: Text(
                        _opening
                            ? 'Abriendo enlace...'
                            : 'Abrir enlace externo',
                      ),
                    )
                  : OutlinedButton.icon(
                      key: ValueKey('open-external-link-${widget.materialId}'),
                      onPressed: _opening ? null : () => _openExternalLink(uri),
                      icon: _opening
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.open_in_new_rounded),
                      label: Text(
                        _opening
                            ? 'Abriendo enlace...'
                            : 'Abrir enlace externo',
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: TextButton.icon(
                key: ValueKey('copy-external-link-${widget.materialId}'),
                onPressed: () => _copyExternalLink(uri),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copiar enlace'),
              ),
            ),
            if (_openError != null) ...[
              const SizedBox(height: 8),
              Container(
                key: ValueKey('external-link-error-${widget.materialId}'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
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
                        _openError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
