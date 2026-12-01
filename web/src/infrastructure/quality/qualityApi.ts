import type {
  FavoriteOperation,
  RatingOperation,
  RatingValue,
} from '../../domain/quality/qualityInteractions';
import type { RatingSummary } from '../../domain/quality/qualityData';
import { getApiBaseUrl } from '../apiBaseUrl';

const FAVORITES_PAGE_SIZE = 100;

interface FavoritePage {
  items: Array<{ materialId: string }>;
  page: number;
  pageSize: number;
  total: number;
}

export class QualityApiError extends Error {
  readonly status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = 'QualityApiError';
    this.status = status;
  }
}

function qualityUrl(path: string): string {
  return `${getApiBaseUrl()}/quality${path}`;
}

function assertAuthenticated(materialId: string, accessToken: string): void {
  if (!materialId.trim()) {
    throw new QualityApiError(
      400,
      'Se requiere el identificador del material.'
    );
  }
  if (!accessToken.trim()) {
    throw new QualityApiError(401, 'Se requiere una sesión autenticada.');
  }
}

async function responseError(response: Response): Promise<QualityApiError> {
  const body = await response.text();
  let message = `La operación de Quality Service falló (HTTP ${response.status}).`;

  if (body) {
    try {
      const parsed: unknown = JSON.parse(body);
      if (
        typeof parsed === 'object' &&
        parsed !== null &&
        'message' in parsed
      ) {
        message = Array.isArray(parsed.message)
          ? parsed.message.join(', ')
          : String(parsed.message);
      }
    } catch {
      message = body;
    }
  }

  return new QualityApiError(response.status, message);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function isRatingValue(value: unknown): value is RatingValue {
  return (
    typeof value === 'number' &&
    Number.isInteger(value) &&
    value >= 1 &&
    value <= 5
  );
}

function isRatingSummary(value: unknown): value is RatingSummary {
  return (
    isRecord(value) &&
    typeof value.materialId === 'string' &&
    typeof value.count === 'number' &&
    Number.isInteger(value.count) &&
    value.count >= 0 &&
    (value.average === null ||
      (typeof value.average === 'number' &&
        Number.isFinite(value.average) &&
        value.average >= 1 &&
        value.average <= 5)) &&
    ((value.count === 0 && value.average === null) ||
      (value.count > 0 && typeof value.average === 'number'))
  );
}

function isFavoritePage(value: unknown): value is FavoritePage {
  return (
    isRecord(value) &&
    Array.isArray(value.items) &&
    value.items.every(
      (item) => isRecord(item) && typeof item.materialId === 'string'
    ) &&
    typeof value.page === 'number' &&
    Number.isInteger(value.page) &&
    value.page >= 1 &&
    typeof value.pageSize === 'number' &&
    Number.isInteger(value.pageSize) &&
    value.pageSize >= 1 &&
    value.pageSize <= FAVORITES_PAGE_SIZE &&
    typeof value.total === 'number' &&
    Number.isInteger(value.total) &&
    value.total >= 0
  );
}

function isFavoriteReceipt(
  value: unknown,
  materialId: string
): value is { id: string; materialId: string; available: true } {
  return (
    isRecord(value) &&
    typeof value.id === 'string' &&
    value.materialId === materialId &&
    value.available === true
  );
}

function isRatingReceipt(
  value: unknown,
  materialId: string,
  rating: RatingValue
): value is { id: string; materialId: string; score: RatingValue } {
  return (
    isRecord(value) &&
    typeof value.id === 'string' &&
    value.materialId === materialId &&
    value.score === rating
  );
}

function invalidResponse(message: string): QualityApiError {
  return new QualityApiError(
    502,
    `Quality Service respondió con datos inválidos: ${message}`
  );
}

export async function fetchRatingSummary(
  materialId: string,
  signal?: AbortSignal
): Promise<RatingSummary> {
  const response = await fetch(
    qualityUrl(`/materials/${encodeURIComponent(materialId)}/ratings/summary`),
    { signal }
  );
  if (!response.ok) throw await responseError(response);

  const body: unknown = await response.json();
  if (!isRatingSummary(body) || body.materialId !== materialId) {
    throw invalidResponse('resumen de calificaciones.');
  }
  return body;
}

async function fetchFavoritePage(
  page: number,
  accessToken: string,
  signal?: AbortSignal
): Promise<FavoritePage> {
  const query = new URLSearchParams({
    page: String(page),
    pageSize: String(FAVORITES_PAGE_SIZE),
  });
  const response = await fetch(qualityUrl(`/favorites/me?${query}`), {
    headers: { Authorization: `Bearer ${accessToken}` },
    signal,
  });
  if (!response.ok) throw await responseError(response);

  const body: unknown = await response.json();
  if (!isFavoritePage(body) || body.page !== page) {
    throw invalidResponse('página de favoritos.');
  }
  return body;
}

export async function fetchMaterialFavorite(
  materialId: string,
  accessToken: string,
  signal?: AbortSignal
): Promise<boolean> {
  assertAuthenticated(materialId, accessToken);

  const firstPage = await fetchFavoritePage(1, accessToken, signal);
  if (firstPage.items.some((favorite) => favorite.materialId === materialId)) {
    return true;
  }

  const pageCount = Math.ceil(firstPage.total / firstPage.pageSize);
  for (let page = 2; page <= pageCount; page += 1) {
    const result = await fetchFavoritePage(page, accessToken, signal);
    if (result.items.some((favorite) => favorite.materialId === materialId)) {
      return true;
    }
  }
  return false;
}

export async function fetchMyRating(
  materialId: string,
  accessToken: string,
  signal?: AbortSignal
): Promise<RatingValue | null> {
  assertAuthenticated(materialId, accessToken);

  const response = await fetch(
    qualityUrl(`/materials/${encodeURIComponent(materialId)}/ratings/me`),
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal,
    }
  );
  if (response.status === 404) return null;
  if (!response.ok) throw await responseError(response);

  const body: unknown = await response.json();
  if (
    !isRecord(body) ||
    body.materialId !== materialId ||
    !isRatingValue(body.score)
  ) {
    throw invalidResponse('calificación propia.');
  }
  return body.score;
}

export async function setMaterialFavorite(
  operation: FavoriteOperation
): Promise<void> {
  assertAuthenticated(operation.materialId, operation.accessToken);

  const response = await fetch(
    qualityUrl(
      `/materials/${encodeURIComponent(operation.materialId)}/favorite`
    ),
    {
      method: operation.isFavorite ? 'PUT' : 'DELETE',
      headers: { Authorization: `Bearer ${operation.accessToken}` },
    }
  );

  if (!operation.isFavorite) {
    if (response.status === 204) return;
    if (!response.ok) throw await responseError(response);
    throw invalidResponse('respuesta de eliminación de favorito.');
  }

  if (response.status !== 200 && response.status !== 201) {
    if (!response.ok) throw await responseError(response);
    throw invalidResponse('estado HTTP al guardar favorito.');
  }
  const body: unknown = await response.json();
  if (!isFavoriteReceipt(body, operation.materialId)) {
    throw invalidResponse('confirmación del favorito.');
  }
}

export async function upsertMaterialRating(
  operation: RatingOperation
): Promise<void> {
  assertAuthenticated(operation.materialId, operation.accessToken);

  const response = await fetch(
    qualityUrl(
      `/materials/${encodeURIComponent(operation.materialId)}/ratings/me`
    ),
    {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${operation.accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ score: operation.rating }),
    }
  );
  if (response.status !== 200 && response.status !== 201) {
    if (!response.ok) throw await responseError(response);
    throw invalidResponse('estado HTTP al guardar calificación.');
  }

  const body: unknown = await response.json();
  if (!isRatingReceipt(body, operation.materialId, operation.rating)) {
    throw invalidResponse('confirmación de la calificación.');
  }
}
