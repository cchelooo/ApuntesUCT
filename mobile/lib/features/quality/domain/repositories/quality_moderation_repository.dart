import '../../../materials/domain/models/material_requests.dart';
import '../models/moderation_material_detail.dart';
import '../models/moderation_model.dart';
import '../models/pending_moderation_item.dart';

/// Indica que el material solicitado no existe o ya no está disponible para revisión.
class ModerationMaterialNotFoundException implements Exception {
  const ModerationMaterialNotFoundException(this.materialId);

  final String materialId;

  @override
  String toString() =>
      'ModerationMaterialNotFoundException: material $materialId no encontrado.';
}

/// Contrato de dominio para consultar y revisar materiales en Quality (#409, #410, #421).
abstract class QualityModerationRepository {
  /// Consulta una página de materiales pendientes de moderación.
  Future<PendingModerationPage> listPendingModeration({
    int page = 1,
    int pageSize = 10,
  });

  /// Consulta una página de materiales filtrada por estado en Quality (#421).
  Future<PendingModerationPage> listModerationByStatus({
    required QualityMaterialStatus status,
    int page = 1,
    int pageSize = 10,
  }) {
    return listPendingModeration(page: page, pageSize: pageSize);
  }

  /// Obtiene el detalle privado de un material para moderación (#410 / #421).
  Future<ModerationMaterialDetail> getPendingMaterialDetail(String materialId);

  /// Descarga el binario autorizado del material vía Gateway (#410).
  Future<MaterialDownload> downloadPendingMaterial(
    String materialId, {
    String? versionId,
  });
}
