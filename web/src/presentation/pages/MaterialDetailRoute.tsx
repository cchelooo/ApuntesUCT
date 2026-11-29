import { useContext, useMemo } from 'react';
import { useParams } from 'react-router-dom';
import { SessionContext } from '../../application/auth/session';
import { useCatalogNamesQuery } from '../../application/catalog/useCatalogNamesQuery';
import { useMaterialQuery } from '../../application/material/useMaterialQueries';
import type { MaterialViewStatus } from '../../domain/material/material';
import { mapMaterialDetail } from '../../infrastructure/material/mapMaterialDetail';
import { isMaterialNotFound } from '../../infrastructure/material/materialApi';
import { MaterialVersionUpload } from '../components/material/MaterialVersionUpload';
import { MaterialDetailPage } from './MaterialDetailPage';

export function MaterialDetailRoute() {
  const { materialId } = useParams<{ materialId: string }>();
  const { data, isPending, isError, error } = useMaterialQuery(
    materialId ?? ''
  );

  const { data: names } = useCatalogNamesQuery();

  const material = useMemo(
    () => (data ? mapMaterialDetail(data, names) : null),
    [data, names]
  );

  const sessionContext = useContext(SessionContext);
  const session = sessionContext?.session ?? null;

  let status: MaterialViewStatus = 'ready';
  if (!materialId) status = 'not-found';
  else if (isError)
    status = isMaterialNotFound(error) ? 'not-found' : 'unavailable';
  else if (isPending) status = 'loading';

  const canUploadVersion = Boolean(
    session &&
      material &&
      material.type !== 'LINK' &&
      data?.uploaderId === session.user.id
  );

  return (
    <MaterialDetailPage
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
