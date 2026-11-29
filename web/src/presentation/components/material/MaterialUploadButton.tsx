import React, { useContext, useState, useRef } from 'react';
import { SessionContext } from '../../../application/auth/session';
import { Button } from '../Button';
import { Alert } from '../Alert';
import { Spinner } from '../Spinner';
import { mapMaterialUploadError } from '../../../infrastructure/material/materialErrorHandler';
import { uploadMaterial } from '../../../infrastructure/material/materialApi';

export interface MaterialUploadButtonProps {
  onSuccess?: (result?: unknown) => void;
  onError?: (error: unknown) => void;
  uploadFn?: (file: File) => Promise<unknown>;
  accessToken?: string;
  subjectId?: string;
  title?: string;
  year?: string;
  type?: 'DOCUMENT' | 'PRESENTATION' | 'EXAM' | 'SUMMARY';
  disabled?: boolean;
  className?: string;
}

function UploadIcon() {
  return (
    <svg
      viewBox="0 0 20 20"
      className="mr-2 h-4 w-4"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.5"
      aria-hidden="true"
    >
      <path d="M10 14V5m0 0-3.5 3.5M10 5l3.5 3.5M4 16h12" />
    </svg>
  );
}

export function MaterialUploadButton({
  onSuccess,
  onError,
  uploadFn,
  accessToken,
  subjectId = '',
  title,
  year = '2026',
  type = 'DOCUMENT',
  disabled = false,
  className = '',
}: MaterialUploadButtonProps) {
  const sessionContext = useContext(SessionContext);
  const resolvedAccessToken =
    accessToken ?? sessionContext?.session?.accessToken;
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState<string | null>(null);
  const [isUploading, setIsUploading] = useState(false);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const handleFileChange = async (
    event: React.ChangeEvent<HTMLInputElement>
  ) => {
    const file = event.target.files?.[0];
    if (!file) return;

    if (isUploading) return; // Prevenir doble envío
    if (!uploadFn && !subjectId.trim()) {
      setError('Selecciona una asignatura antes de subir el material.');
      event.target.value = '';
      return;
    }

    setIsUploading(true);
    setError(null);
    setSuccess(null);

    try {
      let result: unknown;
      if (uploadFn) {
        result = await uploadFn(file);
      } else {
        const formData = new FormData();
        formData.append('file', file);
        formData.append('title', title || file.name);
        formData.append('year', year);
        formData.append('type', type);
        formData.append('subjectId', subjectId);
        result = await uploadMaterial(formData, {
          accessToken: resolvedAccessToken,
        });
      }

      const directId =
        typeof result === 'object' &&
        result !== null &&
        'id' in result &&
        typeof (result as { id?: unknown }).id === 'string' &&
        (result as { id: string }).id.trim().length > 0;
      const wrappedData =
        typeof result === 'object' && result !== null && 'data' in result
          ? (result as { data?: { id?: unknown; status?: unknown } }).data
          : undefined;
      const hasValidData =
        typeof wrappedData === 'object' &&
        wrappedData !== null &&
        typeof wrappedData.id === 'string' &&
        wrappedData.id.trim().length > 0 &&
        typeof wrappedData.status === 'string' &&
        wrappedData.status.trim().length > 0;

      if (!directId && !hasValidData) {
        throw new Error(
          'La respuesta del servidor no incluye el identificador o estado del material.'
        );
      }

      const uploadedStatus = hasValidData
        ? (wrappedData as { status: string }).status
        : 'PENDING_REVIEW';

      setError(null);
      setSuccess(
        `Material enviado a revisión (estado: ${uploadedStatus}). Aún no está publicado.`
      );

      // Callback onSuccess separado: si el material ya fue creado con éxito pero el callback
      // posterior falla, la confirmación de subida exitosa se conserva y se trata el fallo
      // del callback por separado (notificando a onError) sin reemplazar el estado por un error de subida.
      try {
        await Promise.resolve(onSuccess?.(result));
      } catch (callbackErr: unknown) {
        onError?.(callbackErr);
      }
    } catch (err: unknown) {
      setSuccess(null);
      const errorMsg = mapMaterialUploadError(err);
      setError(errorMsg);
      onError?.(err);
    } finally {
      setIsUploading(false);
      // Limpieza o reseteo del selector tanto en éxito como en error
      // para permitir volver a seleccionar el mismo archivo si se desea.
      if (fileInputRef.current) {
        fileInputRef.current.value = '';
      }
    }
  };

  const handleButtonClick = () => {
    if (isUploading || disabled) return;
    fileInputRef.current?.click();
  };

  return (
    <div className={`flex flex-col gap-2 ${className}`.trim()}>
      {error && (
        <Alert
          variant="error"
          message={error}
          data-testid="upload-button-error-alert"
        />
      )}
      {!error && success && (
        <Alert
          variant="success"
          message={success}
          data-testid="upload-button-success-alert"
        />
      )}
      <input
        type="file"
        ref={fileInputRef}
        onChange={handleFileChange}
        className="hidden"
        aria-label="Seleccionar archivo para subir"
        data-testid="file-upload-input"
        accept=".pdf,.doc,.docx,.ppt,.pptx,application/pdf,application/msword,application/vnd.openxmlformats-officedocument.wordprocessingml.document,application/vnd.ms-powerpoint,application/vnd.openxmlformats-officedocument.presentationml.presentation"
      />
      <Button
        type="button"
        onClick={handleButtonClick}
        disabled={isUploading || disabled}
        aria-busy={isUploading}
        className="w-full"
        data-testid="material-upload-button"
      >
        {isUploading ? (
          <span className="flex items-center gap-2">
            <Spinner size="sm" color="white" />
            Subiendo material...
          </span>
        ) : (
          <>
            <UploadIcon />
            {error ? 'Reintentar subida' : 'Subir material'}
          </>
        )}
      </Button>
    </div>
  );
}
