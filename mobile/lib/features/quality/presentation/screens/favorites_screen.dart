import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_state.dart';
import '../../../../core/widgets/loading_state.dart';
import '../../domain/models/favorite_item.dart';
import '../providers/favorites_provider.dart';
import '../widgets/favorite_card.dart';

/// Pantalla de Favoritos personales de ApuntesUCT (Issues #396, #418, #419 - S3-M09 / S3-M32).
///
/// - Consulta los materiales guardados reales del usuario activo desde Quality Service (`GET /quality/favorites/me`).
/// - Soporta paginación (`loadNextPage`), pull-to-refresh (`refresh`) y eliminación directa sin duplicados ni entradas obsoletas.
/// - Mantiene estados de carga (`LoadingState`), lista vacía (`EmptyState`), error y reintento (`ErrorState`).
/// - Conserva la navegación por `materialId` y advierte cuando un material dejó de estar disponible (`available == false`).
class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(favoritesProvider);
      final notifier = ref.read(favoritesProvider.notifier);
      if (!current.isPreparationMode &&
          current.activeUserId != null &&
          (current.status == FavoritesStatus.initial ||
              !notifier.hasLoadedFromRepository)) {
        notifier.loadFavorites();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(favoritesProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('Mis Favoritos'),
        backgroundColor: colorScheme.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          if (state.isPreparationMode)
            PopupMenuButton<FavoritesDemoScenario>(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Cambiar escenario de prueba (S3-M09)',
              onSelected: (scenario) {
                ref.read(favoritesProvider.notifier).setScenario(scenario);
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: FavoritesDemoScenario.withData,
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline, size: 20),
                      SizedBox(width: 8),
                      Text('Lista con datos'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: FavoritesDemoScenario.empty,
                  child: Row(
                    children: [
                      Icon(Icons.inbox_outlined, size: 20),
                      SizedBox(width: 8),
                      Text('Lista vacía'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: FavoritesDemoScenario.error,
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 20),
                      SizedBox(width: 8),
                      Text('Error con reintento'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: FavoritesDemoScenario.loading,
                  child: Row(
                    children: [
                      Icon(Icons.hourglass_empty_rounded, size: 20),
                      SizedBox(width: 8),
                      Text('Estado de carga'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          if (state.isPreparationMode)
            _PreparationNoticeBanner(
              noticeText: FavoritesFixtures.preparationNotice,
            ),
          Expanded(
            child: _buildBody(context, state),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, FavoritesState state) {
    switch (state.status) {
      case FavoritesStatus.initial:
      case FavoritesStatus.loading:
        return const LoadingState(
          message: 'Cargando favoritos guardados...',
        );

      case FavoritesStatus.error:
        return ErrorState(
          title: 'No pudimos cargar tus favoritos',
          message: state.errorMessage ??
              'Ocurrió un error inesperado al consultar tus materiales guardados.',
          icon: Icons.bookmark_remove_rounded,
          onRetry: () => ref.read(favoritesProvider.notifier).retry(),
        );

      case FavoritesStatus.empty:
        return Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const EmptyState(
                  title: 'Sin favoritos guardados',
                  subtitle:
                      'Los materiales que marques como favoritos aparecerán aquí para que accedas a ellos rápidamente.',
                  icon: Icons.bookmark_border_rounded,
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: () {
                    try {
                      GoRouter.of(context).push('/materials');
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.explore_outlined),
                  label: const Text('Explorar materiales'),
                ),
              ],
            ),
          ),
        );

      case FavoritesStatus.data:
        if (state.items.isEmpty) {
          return const EmptyState(
            title: 'Sin favoritos guardados',
            subtitle:
                'Los materiales que marques como favoritos aparecerán aquí para que accedas a ellos rápidamente.',
            icon: Icons.bookmark_border_rounded,
          );
        }

        final showFooter = state.hasNextPage || state.isLoadingMore;

        return RefreshIndicator(
          onRefresh: () => ref.read(favoritesProvider.notifier).refresh(),
          child: ListView.builder(
            padding: const EdgeInsets.only(top: 8, bottom: 24),
            itemCount: state.items.length + (showFooter ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= state.items.length) {
                if (state.isLoadingMore) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (state.errorMessage != null) ...[
                        Container(
                          key: const ValueKey('favorites-load-more-error'),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  state.errorMessage!,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onErrorContainer,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      Center(
                        child: OutlinedButton.icon(
                          key: const ValueKey('favorites-load-more-button'),
                          onPressed: () => ref
                              .read(favoritesProvider.notifier)
                              .loadNextPage(),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: const Text('Cargar más favoritos'),
                        ),
                      ),
                    ],
                  ),
                );
              }

              final item = state.items[index];
              return FavoriteCard(
                key: ValueKey(item.id),
                item: item,
                onRemove: () => ref
                    .read(favoritesProvider.notifier)
                    .removeFavorite(item.materialId),
                onTap: () {
                  if (!item.available) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Este material dejó de estar disponible en el catálogo.',
                        ),
                      ),
                    );
                  }
                  try {
                    GoRouter.of(context).push('/materials/${item.materialId}');
                  } catch (_) {}
                },
              );
            },
          ),
        );
    }
  }
}

/// Banner visual explícito que identifica la vista en preparación (Criterio 4 de S3-M09).
class _PreparationNoticeBanner extends StatelessWidget {
  final String noticeText;

  const _PreparationNoticeBanner({required this.noticeText});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              noticeText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
