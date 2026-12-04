import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/material_quality_indicators_provider.dart';

class MaterialQualityIndicators extends ConsumerWidget {
  const MaterialQualityIndicators({
    super.key,
    required this.materialId,
    this.authorId,
  });

  final String materialId;
  final String? authorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(materialRatingSummaryProvider(materialId));
    final normalizedAuthor = authorId?.trim();
    final reputation = normalizedAuthor == null || normalizedAuthor.isEmpty
        ? null
        : ref.watch(authorReputationScoreProvider(normalizedAuthor)).value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Calificaciones del material',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        summary.when(
          data: (data) {
            final average = data.average;
            if (average == null) return const Text('Aún sin calificaciones');
            final count = data.count == 1
                ? '1 calificación'
                : '${data.count} calificaciones';
            return Text('${average.toStringAsFixed(2)} de 5 · $count');
          },
          loading: () => const Text('Cargando calificaciones…'),
          error: (_, _) => TextButton(
            onPressed: () =>
                ref.invalidate(materialRatingSummaryProvider(materialId)),
            child: const Text('Reintentar resumen de calificaciones'),
          ),
        ),
        if (reputation != null) ...[
          const SizedBox(height: 8),
          Text('Reputación del autor: ${reputation.toStringAsFixed(2)} de 100'),
        ],
      ],
    );
  }
}
