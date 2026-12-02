import { useEffect, useState } from 'react';
import type { ReactNode } from 'react';
import { Alert } from '../Alert';
import { Button } from '../Button';

interface PdfPreviewProps {
  previewUrl?: string | null;
  downloadUrl?: string | null;
  title?: string;
  resourceKey?: string;
  loadPdf?: (signal: AbortSignal) => Promise<Blob>;
  downloadFallback?: ReactNode;
}

export function PdfPreview(props: PdfPreviewProps) {
  return (
    <PdfPreviewResource
      key={props.resourceKey ?? props.previewUrl ?? 'none'}
      {...props}
    />
  );
}

function PdfPreviewResource({
  previewUrl,
  downloadUrl,
  title = 'Previsualización del material',
  loadPdf,
  downloadFallback,
}: PdfPreviewProps) {
  const [objectUrl, setObjectUrl] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    let createdUrl: string | null = null;

    if (!previewUrl && !loadPdf) return;

    const controller = new AbortController();

    async function fetchPdf(): Promise<Blob> {
      if (loadPdf) {
        return loadPdf(controller.signal);
      }

      const response = await fetch(previewUrl!, {
        signal: controller.signal,
      });

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }

      return response.blob();
    }

    void fetchPdf()
      .then((blob) => {
        if (!active) return;

        if (blob.type !== 'application/pdf') {
          throw new Error('Formato PDF inválido');
        }

        createdUrl = URL.createObjectURL(blob);

        if (active) {
          setObjectUrl(createdUrl);
        }
      })
      .catch((caught) => {
        if (!active) return;

        setObjectUrl(null);

        const status =
          caught instanceof Error && 'status' in caught
            ? caught.status
            : undefined;

        const accessError =
          status === 401 ||
          status === 403 ||
          status === 404 ||
          (caught instanceof Error &&
            /HTTP (403|404|401)/.test(caught.message));

        setError(
          accessError
            ? 'La previsualización no está disponible por permisos o acceso al archivo.'
            : 'No fue posible cargar la previsualización del PDF.'
        );
      });

    return () => {
      active = false;
      controller.abort();

      if (createdUrl) {
        URL.revokeObjectURL(createdUrl);
      }
    };
  }, [previewUrl, loadPdf]);

  const hasPreview = Boolean(previewUrl || loadPdf);
  const isLoading = hasPreview && !objectUrl && !error;

  return (
    <section aria-label={title}>
      {isLoading && <p role="status">Cargando previsualización…</p>}

      {error && <Alert variant="error" message={error} />}

      {objectUrl && (
        <iframe title={title} src={objectUrl} className="h-[36rem] w-full" />
      )}

      {(error || (!isLoading && !objectUrl)) &&
        (downloadFallback ??
          (downloadUrl ? (
            <a
              href={downloadUrl}
              className="inline-flex rounded-xs border px-4 py-2"
            >
              Descargar PDF
            </a>
          ) : (
            <Button type="button" disabled>
              Descargar PDF
            </Button>
          )))}
    </section>
  );
}
