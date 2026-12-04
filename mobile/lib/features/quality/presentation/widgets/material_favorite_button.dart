import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../materials/domain/models/material_summary.dart';
import '../providers/favorite_action_provider.dart';

/// Control reutilizable para agregar y quitar un material de favoritos (Issue #418, #435).
class MaterialFavoriteButton extends StatelessWidget {
  final String materialId;
  final MaterialSummary? materialSummary;
  final bool compact;

  const MaterialFavoriteButton({
    super.key,
    required this.materialId,
    this.materialSummary,
    this.compact = true,
  });

  bool _hasProviderScope(BuildContext context) {
    try {
      ProviderScope.containerOf(context, listen: false);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (materialId.trim().isEmpty || !_hasProviderScope(context)) {
      return const SizedBox.shrink();
    }
    return _ConnectedMaterialFavoriteButton(
      materialId: materialId,
      materialSummary: materialSummary,
      compact: compact,
    );
  }
}

class _ConnectedMaterialFavoriteButton extends ConsumerWidget {
  final String materialId;
  final MaterialSummary? materialSummary;
  final bool compact;

  const _ConnectedMaterialFavoriteButton({
    required this.materialId,
    required this.materialSummary,
    required this.compact,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoriteActionProvider(materialId));
    final notifier = ref.read(favoriteActionProvider(materialId).notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final actionLabel = state.isFavorite
        ? 'Quitar de favoritos'
        : 'Guardar en favoritos';

    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.hasError)
            Semantics(
              button: true,
              label: 'Reintentar favorito',
              child: IconButton(
                key: ValueKey('favorite-retry-compact-$materialId'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: 'Reintentar favorito: ${state.errorMessage}',
                onPressed: state.isPending ? null : () => notifier.retry(),
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: colorScheme.error,
                ),
              ),
            ),
          Semantics(
            button: true,
            toggled: state.isFavorite,
            label: actionLabel,
            child: IconButton(
              key: ValueKey('favorite-toggle-compact-$materialId'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: actionLabel,
              onPressed: state.isPending
                  ? null
                  : () => notifier.toggleFavorite(summary: materialSummary),
              icon: state.isPending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      state.isFavorite
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      color: state.isFavorite
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          toggled: state.isFavorite,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: OutlinedButton.icon(
              key: ValueKey('favorite-toggle-detail-$materialId'),
              onPressed: state.isPending
                  ? null
                  : () => notifier.toggleFavorite(summary: materialSummary),
              icon: state.isPending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      state.isFavorite
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                    ),
              label: Text(
                state.isFavorite
                    ? 'Guardado en favoritos'
                    : 'Guardar en favoritos',
              ),
            ),
          ),
        ),
        if (state.hasError) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                          state.errorMessage!,
                          style: TextStyle(
                            color: colorScheme.onErrorContainer,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: ValueKey('favorite-retry-detail-$materialId'),
                      onPressed: state.isPending
                          ? null
                          : () => notifier.retry(),
                      child: Text(
                        'Reintentar',
                        style: TextStyle(color: colorScheme.onErrorContainer),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
