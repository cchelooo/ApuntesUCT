import { PdfPreview } from '../components/material/PdfPreview';
import { MaterialQualityControls } from '../components/quality/MaterialQualityControls';
import { getApiBaseUrl } from '../../infrastructure/apiBaseUrl';
import { useContext, useState } from 'react';
import { useParams } from 'react-router-dom';
import { SessionContext } from '../../application/auth/session';
import { useCatalogNamesQuery } from '../../application/catalog/useCatalogNamesQuery';
import { useMaterialQuery } from '../../application/material/useMaterialQueries';
import { useQualityInteractionsAdapter } from '../../application/quality/useQualityQueries';
import type { MaterialViewStatus } from '../../domain/material/material';
import { mapMaterialDetail } from '../../infrastructure/material/mapMaterialDetail';
import {
  isMaterialForbidden,
  isMaterialNotFound,
} from '../../infrastructure/material/materialApi';
import { MaterialVersionUpload } from '../components/material/MaterialVersionUpload';
import { MaterialDetailPage } from './MaterialDetailPage';

export function MaterialDetailRoute() {
  const [showPreview, setShowPreview] = useState(false);
  const { materialId } = useParams<{ materialId: string }>();
  const { data, isPending, isError, error } = useMaterialQuery(
    materialId ?? ''
  );

  const { data: names } = useCatalogNamesQuery();

  const material = data ? mapMaterialDetail(data, names) : null;

  const sessionContext = useContext(SessionContext);
  const session = sessionContext?.session ?? null;
  const qualityAdapter = useQualityInteractionsAdapter();

  let status: MaterialViewStatus = 'ready';
  if (!materialId) status = 'not-found';
  else if (isError) {
    status = isMaterialNotFound(error)
      ? 'not-found'
      : isMaterialForbidden(error)
        ? 'forbidden'
        : 'unavailable';
  } else if (isPending) status = 'loading';

  const canUploadVersion = Boolean(
    session &&
    material &&
    material.type !== 'LINK' &&
    data?.uploaderId === session.user.id
  );

  return (
    <MaterialDetailPage
      interactions={
        status === 'ready' && material ? (
          <div className="space-y-4">
            {data?.currentVersion?.mimeType === 'application/pdf' &&
              (showPreview ? (
                <PdfPreview
                  previewUrl={`${getApiBaseUrl()}/materials/${encodeURIComponent(material.id)}/preview?${new URLSearchParams({ versionId: data.currentVersion.id })}`}
                  downloadUrl={material.downloadUrl}
                />
              ) : (
                <button type="button" onClick={() => setShowPreview(true)}>
                  Previsualizar PDF
                </button>
              ))}
            <MaterialQualityControls
              key={material.id}
              materialId={material.id}
              accessToken={session?.accessToken}
              isAuthor={data?.uploaderId === session?.user.id}
              adapter={qualityAdapter}
            />
          </div>
        ) : undefined
      }
      versionUpload={
        canUploadVersion && session && material ? (
          <MaterialVersionUpload
            key={material.id}
            materialId={material.id}
            accessToken={session.accessToken}
          />
        ) : undefined
      }
      materialId={materialId}
      material={material}
      status={status}
    />
  );
}
