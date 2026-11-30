import 'package:dio/dio.dart';

import '../models/material_detail.dart';
import '../models/material_page.dart';
import '../models/material_requests.dart';
import '../models/material_version.dart';
import 'material_listing_repository.dart';

/// Operaciones de Material Service. Sin búsqueda textual ni filtros de Search.
abstract interface class MaterialRepository
    implements MaterialListingRepository {
  @override
  Future<MaterialPage> list({int page = 1, int pageSize = 10});
  Future<MaterialDetail> getDetail(
    String materialId, {
    CancelToken? cancelToken,
  });
  Future<MaterialDetail> upload(UploadMaterialRequest request);
  Future<MaterialDownload> download(String materialId, {String? versionId});
  Future<MaterialDownload> preview(
    String materialId, {
    String? versionId,
    bool admin = false,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  });
  Future<MaterialVersion> createVersion(
    String materialId,
    MaterialSource source, {
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
  });
}
