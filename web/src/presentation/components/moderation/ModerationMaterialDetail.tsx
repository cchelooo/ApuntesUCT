import type {
  ModerationFileDownload,
  ModerationMaterial,
  ModerationVersion,
} from '../../../domain/moderation/moderation';
import { ModerationVersionDownloadButton } from './ModerationVersionDownloadButton';

interface ModerationMaterialDetailProps {
  material: ModerationMaterial;
  downloadVersion: (
    version: ModerationVersion
  ) => Promise<ModerationFileDownload>;
  actionsDisabled?: boolean;
}

function formatDate(value: string): string {
  const date = new Date(value);
  return Number.isNaN(date.getTime())
    ? value
    : date.toLocaleString('es-CL', { dateStyle: 'medium', timeStyle: 'short' });
}

function isHttpLink(value: string): boolean {
  try {
    const url = new URL(value);
    return url.protocol === 'http:' || url.protocol === 'https:';
  } catch {
    return false;
  }
}

export function ModerationMaterialDetail({
  material,
  downloadVersion,
  actionsDisabled = false,
}: ModerationMaterialDetailProps) {
  return (
    <section
      aria-label="Detalle del material pendiente"
      className="min-w-0 [overflow-wrap:anywhere] space-y-5 rounded-md border border-catalog-line bg-catalog-paper p-5"
    >
      <div>
        <h2 className="font-display text-2xl">{material.title}</h2>
        <p className="mt-1 text-sm text-catalog-ink/70">
          {material.description || 'Sin descripción.'}
        </p>
      </div>

      <dl className="grid gap-3 text-sm sm:grid-cols-2">
        <div>
          <dt className="font-semibold">Tipo</dt>
          <dd>{material.materialType}</dd>
        </div>
        <div>
          <dt className="font-semibold">Estado</dt>
          <dd>{material.status}</dd>
        </div>
        <div>
          <dt className="font-semibold">Subido por (ID)</dt>
          <dd className="break-all">{material.uploaderId}</dd>
        </div>
        <div>
          <dt className="font-semibold">Verificado</dt>
          <dd>{material.verified ? 'Sí' : 'No'}</dd>
        </div>
        <div>
          <dt className="font-semibold">Revisión</dt>
          <dd>{material.revision}</dd>
        </div>
        <div>
          <dt className="font-semibold">Creado</dt>
          <dd>{formatDate(material.createdAt)}</dd>
        </div>
        {material.externalLink && (
          <div className="sm:col-span-2">
            <dt className="font-semibold">Enlace externo</dt>
            <dd className="break-all">
              {isHttpLink(material.externalLink) ? (
                <a
                  href={material.externalLink}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="text-catalog-primary underline"
                >
                  {material.externalLink}
                </a>
              ) : (
                material.externalLink
              )}
            </dd>
          </div>
        )}
      </dl>

      <section aria-label="Archivos para revisión" className="space-y-3">
        <h3 className="font-display text-lg">Versiones del archivo</h3>
        {material.versions.length === 0 ? (
          <p className="text-sm text-catalog-ink/70">
            Este material no tiene un archivo asociado.
          </p>
        ) : (
          <ul className="space-y-3">
            {material.versions.map((version) => (
              <li
                key={version.id}
                className="flex flex-col justify-between gap-3 rounded border border-catalog-line p-3 sm:flex-row sm:items-center"
              >
                <div>
                  <p className="font-medium">
                    v{version.versionNumber} · {version.originalFilename}
                    {version.id === material.currentVersionId
                      ? ' (actual)'
                      : ''}
                  </p>
                  <p className="text-xs text-catalog-ink/70">
                    {version.mimeType} · {version.fileSize} bytes ·{' '}
                    {formatDate(version.createdAt)}
                  </p>
                </div>
                <ModerationVersionDownloadButton
                  version={version}
                  download={downloadVersion}
                  disabled={actionsDisabled}
                />
              </li>
            ))}
          </ul>
        )}
      </section>
    </section>
  );
}
