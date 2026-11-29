import { HttpException } from '@nestjs/common';
import { isUUID } from 'class-validator';
import { isValidRatingScore } from '../domain/rating-policy';
export type RatingActor = { id: string; role: 'STUDENT' | 'MODERATOR' | 'ADMIN' };
export function fail(status: number, code: string, message: string, field?: string): never {
  throw new HttpException({ code, message, ...(field ? { field } : {}) }, status);
}
export function materialId(value: unknown): string {
  if (typeof value !== 'string' || !isUUID(value))
    fail(400, 'VALIDATION_ERROR', 'materialId debe ser UUID.', 'materialId');
  return value.toLowerCase();
}
export function noQuery(query: Record<string, unknown>) {
  if (Object.keys(query).length) fail(400, 'VALIDATION_ERROR', 'Parámetro desconocido.');
}
export function input(body: unknown): { score: number; comment: string | null } {
  if (!body || typeof body !== 'object' || Array.isArray(body))
    fail(400, 'VALIDATION_ERROR', 'Se requiere un objeto JSON.');
  const data = body as Record<string, unknown>;
  if (Object.keys(data).some((k) => !['score', 'comment'].includes(k)))
    fail(400, 'VALIDATION_ERROR', 'Propiedad desconocida.');
  if (typeof data.score !== 'number' || !isValidRatingScore(data.score))
    fail(400, 'VALIDATION_ERROR', 'score debe ser entero entre 1 y 5.', 'score');
  if (
    data.comment !== undefined &&
    data.comment !== null &&
    (typeof data.comment !== 'string' || [...data.comment].length > 2000)
  )
    fail(
      400,
      'VALIDATION_ERROR',
      'comment debe ser texto de hasta 2000 caracteres o null.',
      'comment',
    );
  return { score: data.score, comment: data.comment ?? null };
}
export function noPayload(
  body: unknown,
  query: Record<string, unknown>,
  length?: string,
  encoding?: string,
) {
  noQuery(query);
  if (
    (length !== undefined && length !== '0') ||
    encoding ||
    (body !== undefined &&
      body !== null &&
      !(typeof body === 'object' && !Array.isArray(body) && Object.keys(body).length === 0))
  )
    fail(400, 'VALIDATION_ERROR', 'Esta operación no admite cuerpo.');
}
