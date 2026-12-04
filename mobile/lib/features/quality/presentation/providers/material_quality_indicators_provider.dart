import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/rating_model.dart';
import 'quality_repository_provider.dart';

final materialRatingSummaryProvider = FutureProvider.autoDispose
    .family<RatingSummary, String>((ref, materialId) {
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(qualityRepositoryProvider)
          .getRatingSummary(materialId, cancelToken: token);
    }, retry: (_, _) => null);

final authorReputationScoreProvider = FutureProvider.autoDispose
    .family<double?, String>((ref, authorId) {
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(qualityRepositoryProvider)
          .getAuthorReputationScore(authorId, cancelToken: token);
    }, retry: (_, _) => null);
