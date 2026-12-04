import 'package:apuntesuct_mobile/core/errors/api_exception.dart';
import 'package:apuntesuct_mobile/core/network/api_client.dart';
import 'package:apuntesuct_mobile/features/materials/data/dio_material_repository.dart';
import 'package:apuntesuct_mobile/features/materials/data/dio_search_repository.dart';
import 'package:apuntesuct_mobile/features/materials/domain/models/material_requests.dart';
import 'package:apuntesuct_mobile/features/quality/presentation/providers/quality_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opt-in: consume servicios reales del Gateway HTTPS desplegado en modo de
/// solo lectura para acreditar la regresión de búsqueda, filtros, orden,
/// paginación, detalle y disponibilidad de Quality (#430 — S3-M43).
/// Nunca crea, modifica ni elimina registros en producción.
void main() {
  const enabled = bool.fromEnvironment('RUN_GATEWAY_SMOKE');
  const expectedMaterial = String.fromEnvironment('EXPECTED_MATERIAL_ID');
  late ProviderContainer container;

  setUp(
    () => container = ProviderContainer(retry: (retryCount, error) => null),
  );
  tearDown(() {
    container.read(apiclientProvider).dio.close(force: true);
    container.dispose();
  });

  test('Search real responde a texto, filtros, 6 órdenes publicados y paginación sin duplicados (#430)', () async {
    final searchRepo = container.read(searchRepositoryProvider);

    // 1. Consulta inicial y paginación sin duplicados
    final page1 = await searchRepo.search(
      const MaterialSearchQuery(sortBy: 'year', order: 'desc'),
      page: 1,
      pageSize: 1,
    );
    expect(page1.page, 1);
    expect(page1.pageSize, 1);
    if (page1.total >= 2) {
      final page2 = await searchRepo.search(
        const MaterialSearchQuery(sortBy: 'year', order: 'desc'),
        page: 2,
        pageSize: 1,
      );
      expect(page2.page, 2);
      expect(page2.items.single.id, isNot(equals(page1.items.single.id)));
    }

    // 2. Las 6 opciones de orden publicadas responden 200 OK de forma coherente
    for (final option in SearchSortOption.publishedOptions) {
      final sorted = await searchRepo.search(
        MaterialSearchQuery(sortBy: option.sortBy, order: option.order),
        page: 1,
        pageSize: 10,
      );
      expect(sorted.page, 1);
      if (expectedMaterial.isNotEmpty) {
        expect(sorted.items.map((m) => m.id), contains(expectedMaterial));
      }
    }

    // 3. Búsqueda por texto y combinación de filtros reales del primer material publicado
    if (page1.items.isNotEmpty) {
      final sample = page1.items.first;
      final textPage = await searchRepo.search(
        MaterialSearchQuery(text: sample.title),
        page: 1,
        pageSize: 10,
      );
      expect(textPage.items.map((m) => m.id), contains(sample.id));

      final filteredPage = await searchRepo.search(
        MaterialSearchQuery(
          universityId: sample.university?.id,
          careerId: sample.career?.id,
          subjectId: sample.subject?.id,
          year: sample.academicYear,
          type: sample.materialType,
        ),
        page: 1,
        pageSize: 10,
      );
      expect(filteredPage.items.map((m) => m.id), contains(sample.id));
    }
  }, skip: !enabled);

  test('Detalle público y rutas desplegadas de Quality responden coherentemente por Gateway (#430)', () async {
    final searchRepo = container.read(searchRepositoryProvider);
    final materialRepo = container.read(dioMaterialRepositoryProvider);
    final qualityRepo = container.read(qualityRepositoryProvider);

    final targetId = expectedMaterial.isNotEmpty
        ? expectedMaterial
        : (await searchRepo.search(
            const MaterialSearchQuery(),
            page: 1,
            pageSize: 1,
          )).items.first.id;

    // 1. Entrada al detalle público GET /materials/:id
    final detail = await materialRepo.getDetail(targetId);
    expect(detail.summary.id, targetId);

    // 2. Resumen público de calificaciones en Quality GET /quality/materials/:id/ratings/summary
    final summary = await qualityRepo.getRatingSummary(targetId);
    expect(summary.materialId, targetId);

    // 3. Listado de favoritos GET /quality/favorites/me desplegado y protegido por JWT (401 sin token, nunca 404)
    await expectLater(
      qualityRepo.getFavorites(),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
      ),
    );
  }, skip: !enabled);
}
