import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/session_revision.dart';
import '../../../../models/user_model.dart';
import '../../../auth/data/mock_auth_repository.dart' show authStateProvider;
import '../../../materials/presentation/widgets/material_rating_control.dart';
import '../providers/material_rating_provider.dart';

/// Sección conectada de calificación propia en el detalle del material (Issue #415, #435).
class MaterialRatingSection extends StatelessWidget {
  const MaterialRatingSection({
    super.key,
    required this.materialId,
    this.uploaderId,
    this.isPublished = true,
  });

  final String materialId;
  final String? uploaderId;
  final bool isPublished;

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
    return _ConnectedMaterialRatingSection(
      materialId: materialId,
      uploaderId: uploaderId,
      isPublished: isPublished,
    );
  }
}

class _ConnectedMaterialRatingSection extends ConsumerStatefulWidget {
  const _ConnectedMaterialRatingSection({
    required this.materialId,
    required this.uploaderId,
    required this.isPublished,
  });

  final String materialId;
  final String? uploaderId;
  final bool isPublished;

  @override
  ConsumerState<_ConnectedMaterialRatingSection> createState() =>
      _ConnectedMaterialRatingSectionState();
}

class _ConnectedMaterialRatingSectionState
    extends ConsumerState<_ConnectedMaterialRatingSection> {
  @override
  void initState() {
    super.initState();
    _scheduleLoadIfEligible(force: true);
  }

  @override
  void didUpdateWidget(covariant _ConnectedMaterialRatingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.materialId != widget.materialId ||
        oldWidget.isPublished != widget.isPublished ||
        oldWidget.uploaderId != widget.uploaderId) {
      _scheduleLoadIfEligible(
        force:
            oldWidget.materialId != widget.materialId ||
            (!oldWidget.isPublished && widget.isPublished),
      );
    }
  }

  void _scheduleLoadIfEligible({bool force = false}) {
    if (!widget.isPublished) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadIfEligible(force: force);
    });
  }

  void _loadIfEligible({bool force = false}) {
    if (!widget.isPublished) return;
    final state = ref.read(materialRatingProvider(widget.materialId));
    if (state.activeUserId == null ||
        state.isLoadingMyRating ||
        state.isSubmitting) {
      return;
    }
    if (!force && (state.hasLoadedMyRating || state.loadFailed)) {
      return;
    }
    ref
        .read(materialRatingProvider(widget.materialId).notifier)
        .loadMyRating(force: force, uploaderId: widget.uploaderId);
  }

  bool _isAuthor(String? activeUserId) {
    final uploader = widget.uploaderId?.trim().toLowerCase();
    final current = activeUserId?.trim().toLowerCase();
    return uploader != null &&
        uploader.isNotEmpty &&
        current != null &&
        current.isNotEmpty &&
        uploader == current;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(sessionRevisionProvider, (previous, next) {
      _scheduleLoadIfEligible();
    });
    ref.listen<AsyncValue<UserModel?>>(authStateProvider, (previous, next) {
      _scheduleLoadIfEligible();
    });

    final state = ref.watch(materialRatingProvider(widget.materialId));
    final notifier = ref.read(
      materialRatingProvider(widget.materialId).notifier,
    );
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final activeUserId = state.activeUserId;
    final isAuthenticated = activeUserId != null;
    final isAuthor = _isAuthor(activeUserId) || state.isSelfRatingForbidden;
    final canInteract =
        widget.isPublished &&
        isAuthenticated &&
        !isAuthor &&
        !state.isLoadingMyRating &&
        !state.isSubmitting &&
        !state.loadFailed;

    return Card(
      key: ValueKey('material-rating-section-${widget.materialId}'),
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.star_rounded,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Tu calificación',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (state.confirmedScore != null)
                  Container(
                    key: ValueKey(
                      'rating-confirmed-badge-${widget.materialId}',
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${state.confirmedScore} / 5',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (state.isLoadingMyRating && !state.hasLoadedMyRating)
              Row(
                key: ValueKey('rating-loading-${widget.materialId}'),
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Cargando tu calificación...',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              )
            else ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: MaterialRatingControl(
                  key: ValueKey('rating-control-${widget.materialId}'),
                  rating: isAuthor ? null : state.confirmedScore,
                  isEnabled: canInteract,
                  isSubmitting: state.isSubmitting,
                  onRatingSelected: canInteract
                      ? (score) => notifier.submitRating(
                          score,
                          uploaderId: widget.uploaderId,
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              _buildHelperText(
                context: context,
                state: state,
                isAuthenticated: isAuthenticated,
                isAuthor: isAuthor,
              ),
            ],
            if (state.hasError) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Container(
                  key: ValueKey('rating-error-banner-${widget.materialId}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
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
                      if (state.canRetry)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: ValueKey('rating-retry-${widget.materialId}'),
                            onPressed: state.isSubmitting
                                ? null
                                : () => notifier.retry(
                                    uploaderId: widget.uploaderId,
                                  ),
                            child: Text(
                              'Reintentar',
                              style: TextStyle(
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHelperText({
    required BuildContext context,
    required MaterialRatingState state,
    required bool isAuthenticated,
    required bool isAuthor,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (!widget.isPublished) {
      return Text(
        'Solo los materiales publicados pueden recibir calificaciones.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    if (!isAuthenticated) {
      return Text(
        'Inicia sesión con una cuenta activa para calificar este material.',
        key: ValueKey('rating-unauthenticated-hint-${widget.materialId}'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    if (isAuthor) {
      return Text(
        'No puedes calificar tu propio material.',
        key: ValueKey('rating-author-notice-${widget.materialId}'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    if (state.confirmationMessage != null) {
      return Text(
        '${state.confirmationMessage!} Toca otra estrella si deseas cambiarla.',
        key: ValueKey('rating-confirmation-${widget.materialId}'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.w500,
        ),
      );
    }

    if (state.confirmedScore != null) {
      final starWord = state.confirmedScore == 1 ? 'estrella' : 'estrellas';
      return Text(
        'Tu calificación actual es ${state.confirmedScore} de 5 $starWord. Selecciona otra estrella para actualizarla.',
        key: ValueKey('rating-current-status-${widget.materialId}'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Text(
      'Selecciona de 1 a 5 estrellas para calificar este material.',
      style: theme.textTheme.bodySmall?.copyWith(
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}
