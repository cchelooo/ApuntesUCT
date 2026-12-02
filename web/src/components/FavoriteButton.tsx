import { useEffect, useId, useRef, useState } from 'react';
import type { QualityInteractionsAdapter } from '../domain/quality/qualityInteractions';
import {
  getOperationFeedback,
  hasValidAccessToken,
} from '../domain/quality/qualityInteractions';
import { localQualityAdapter } from '../adapters/localQualityAdapter';

export interface FavoriteButtonProps {
  materialId: string;
  accessToken?: string;
  initialFavorite?: boolean;
  initialFavoriteVersion?: number;
  adapter?: QualityInteractionsAdapter;
}

export function FavoriteButton({ accessToken, ...props }: FavoriteButtonProps) {
  return (
    <FavoriteButtonForSession
      key={accessToken ?? ''}
      accessToken={accessToken}
      {...props}
    />
  );
}

function FavoriteButtonForSession({
  materialId,
  accessToken,
  initialFavorite = false,
  initialFavoriteVersion,
  adapter = localQualityAdapter,
}: FavoriteButtonProps) {
  const messageId = useId();
  const [isSaving, setIsSaving] = useState(false);
  const [favoriteState, setFavoriteState] = useState(() => ({
    value: initialFavorite,
    lastInitial: initialFavorite,
    lastInitialVersion: initialFavoriteVersion,
    pendingExternal: null as boolean | null,
  }));
  const isFavorite = favoriteState.value;
  const [feedback, setFeedback] = useState('');
  const [error, setError] = useState('');
  const isAuthenticated = hasValidAccessToken(accessToken);
  const idleMessage =
    adapter === localQualityAdapter
      ? 'Demostración local: no se sincroniza con el servidor.'
      : 'Tus cambios se guardarán en tu cuenta.';
  const operationIdRef = useRef(0);

  if (
    favoriteState.lastInitial !== initialFavorite ||
    favoriteState.lastInitialVersion !== initialFavoriteVersion
  ) {
    setFavoriteState((current) => ({
      ...current,
      value: isSaving ? current.value : initialFavorite,
      lastInitial: initialFavorite,
      lastInitialVersion: initialFavoriteVersion,
      pendingExternal: isSaving ? initialFavorite : null,
    }));
  }

  useEffect(
    () => () => {
      operationIdRef.current += 1;
    },
    []
  );

  async function toggleFavorite() {
    if (!hasValidAccessToken(accessToken) || isSaving) return;

    const nextFavorite = !isFavorite;
    const operationId = ++operationIdRef.current;
    setIsSaving(true);
    setFeedback('');
    setError('');

    try {
      const receipt = await adapter.setFavorite({
        materialId,
        isFavorite: nextFavorite,
        accessToken,
      });
      if (operationId !== operationIdRef.current) return;
      setFavoriteState((current) => ({
        ...current,
        value: nextFavorite,
      }));
      setFeedback(
        getOperationFeedback(
          receipt,
          nextFavorite
            ? 'Favorito actualizado localmente; no se envió al servidor.'
            : 'Favorito quitado localmente; no se envió al servidor.',
          nextFavorite
            ? 'Material agregado a favoritos.'
            : 'Material quitado de favoritos.'
        )
      );
    } catch {
      if (operationId !== operationIdRef.current) return;
      setFavoriteState((current) => ({
        ...current,
        value: current.pendingExternal ?? current.value,
        pendingExternal: null,
      }));
      setError(
        'No se pudo actualizar favoritos. Inténtalo nuevamente más tarde.'
      );
    } finally {
      if (operationId === operationIdRef.current) {
        setFavoriteState((current) => ({
          ...current,
          value: current.pendingExternal ?? current.value,
          pendingExternal: null,
        }));
        setIsSaving(false);
      }
    }
  }

  return (
    <div className="flex flex-col items-start gap-1">
      <button
        type="button"
        aria-pressed={isFavorite}
        aria-describedby={messageId}
        aria-busy={isSaving}
        disabled={!isAuthenticated || isSaving}
        onClick={toggleFavorite}
        className="inline-flex min-h-11 items-center gap-2 rounded-xs border border-catalog-line bg-catalog-paper px-3 py-2 text-sm font-medium text-catalog-ink hover:bg-catalog-paperMuted focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-catalog-primary disabled:cursor-not-allowed disabled:opacity-60"
      >
        <svg
          aria-hidden="true"
          viewBox="0 0 24 24"
          className="h-5 w-5"
          fill={isFavorite ? 'currentColor' : 'none'}
          stroke="currentColor"
          strokeWidth="1.8"
        >
          <path d="M6 4.75A1.75 1.75 0 0 1 7.75 3h8.5A1.75 1.75 0 0 1 18 4.75V21l-6-4-6 4V4.75Z" />
        </svg>
        <span>
          {isSaving
            ? 'Guardando…'
            : isFavorite
              ? 'Quitar de favoritos'
              : 'Agregar a favoritos'}
        </span>
      </button>
      <p
        id={messageId}
        className="text-xs text-catalog-ink/70"
        aria-live="polite"
      >
        {!isAuthenticated
          ? 'Inicia sesión para guardar favoritos.'
          : isSaving
            ? 'Actualizando favoritos…'
            : feedback || idleMessage}
      </p>
      {error && (
        <p role="alert" className="text-sm text-red-700">
          {error}
        </p>
      )}
    </div>
  );
}
