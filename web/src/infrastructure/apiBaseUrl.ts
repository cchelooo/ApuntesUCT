type RuntimeWindow = Window & { __API_URL__?: unknown };

function getRuntimeApiUrl(): string | undefined {
  if (typeof window === 'undefined') return undefined;

  const value = (window as RuntimeWindow).__API_URL__;
  return typeof value === 'string' && value.trim() ? value.trim() : undefined;
}

/**
 * El contenedor Web sirve `/config.js` con la URL configurada al iniciar, de
 * modo que una misma imagen puede apuntar al Gateway público en producción o
 * al proxy `/api/v1` en Compose sin recompilar React. La variable de Vite queda
 * como respaldo para desarrollo y para despliegues estáticos.
 */
export function getApiBaseUrl(): string {
  const baseUrl = getRuntimeApiUrl() ?? import.meta.env.VITE_API_URL?.trim();
  if (!baseUrl) {
    throw new Error('VITE_API_URL no está configurada');
  }

  return baseUrl.replace(/\/+$/, '');
}
