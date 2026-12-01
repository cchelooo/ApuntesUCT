import { useState } from 'react';
import type {
  ModerationFileDownload,
  ModerationVersion,
} from '../../../domain/moderation/moderation';
import { Alert } from '../Alert';
import { Button } from '../Button';

interface ModerationVersionDownloadButtonProps {
  version: ModerationVersion;
  download: (version: ModerationVersion) => Promise<ModerationFileDownload>;
  disabled?: boolean;
}

export function ModerationVersionDownloadButton({
  version,
  download,
  disabled = false,
}: ModerationVersionDownloadButtonProps) {
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleDownload = async () => {
    setIsLoading(true);
    setError(null);
    try {
      const file = await download(version);
      const url = window.URL.createObjectURL(file.blob);
      const link = document.createElement('a');
      link.href = url;
      link.download = file.filename;
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.URL.revokeObjectURL(url);
    } catch (caught) {
      setError(
        caught instanceof Error
          ? caught.message
          : 'No fue posible descargar el archivo de revisión.'
      );
    } finally {
      setIsLoading(false);
    }
  };

  return (
    <div className="space-y-2">
      {error && <Alert variant="error" message={error} />}
      <Button
        type="button"
        size="sm"
        variant="secondary"
        onClick={() => void handleDownload()}
        disabled={disabled || isLoading}
      >
        {isLoading ? 'Descargando…' : `Descargar ${version.originalFilename}`}
      </Button>
    </div>
  );
}
