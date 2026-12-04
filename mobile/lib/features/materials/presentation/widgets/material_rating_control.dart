import 'package:flutter/material.dart';

class MaterialRatingControl extends StatelessWidget {
  final int? rating;
  final bool isEnabled;
  final bool isSubmitting;
  final ValueChanged<int>? onRatingSelected;

  const MaterialRatingControl({
    super.key,
    this.rating,
    this.isEnabled = true,
    this.isSubmitting = false,
    this.onRatingSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeColor = theme.colorScheme.primary;
    final disabledColor = theme.disabledColor;

    if (isSubmitting) {
      return Semantics(
        container: true,
        label: 'Enviando calificación, por favor espere.',
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: 12),
            Text('Enviando calificación...'),
          ],
        ),
      );
    }

    return Semantics(
      container: true,
      label: 'Control de calificación. Escala de 1 a 5 estrellas.',
      value: rating != null ? '$rating de 5 estrellas' : 'Sin calificar',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(5, (index) {
          final starValue = index + 1;
          final isSelected = rating != null && starValue <= rating!;

          return Semantics(
            button: true,
            selected: isSelected,
            label: '$starValue de 5 estrellas',
            child: IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              icon: Icon(
                isSelected ? Icons.star_rounded : Icons.star_border_rounded,
                size: 32,
              ),
              color: isEnabled
                  ? (isSelected ? activeColor : theme.iconTheme.color)
                  : disabledColor,
              tooltip: '$starValue estrellas',
              onPressed: isEnabled
                  ? () => onRatingSelected?.call(starValue)
                  : null,
            ),
          );
        }),
      ),
    );
  }
}
