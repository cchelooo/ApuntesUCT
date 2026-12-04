import { Injectable } from '@nestjs/common';
import { isUUID } from 'class-validator';
import { QualityPort, QualitySignal } from '../../application/ports/quality.port';
import { DependencyError } from '../../application/errors/dependency.error';
import { isRecord, isIsoDateString } from './payload-validators';
const service = 'Quality Service';
function invalid(): never {
  throw new DependencyError(
    service,
    'invalid-response',
    'Quality devolvió señales inválidas o incompletas.',
  );
}
function unavailable(): never {
  throw new DependencyError(
    service,
    'unavailable',
    'Quality no está disponible para el orden solicitado.',
  );
}
@Injectable()
export class QualityHttpAdapter extends QualityPort {
  async signals(timeoutMs = 10000): Promise<Map<string, QualitySignal>> {
    let origin: URL;
    try {
      origin = new URL(process.env.QUALITY_SERVICE_URL ?? 'http://127.0.0.1:3004');
    } catch {
      unavailable();
    }
    if (
      !['http:', 'https:'].includes(origin.protocol) ||
      origin.pathname !== '/' ||
      origin.username ||
      origin.password ||
      origin.search ||
      origin.hash ||
      (process.env.NODE_ENV === 'production' && origin.protocol !== 'https:')
    )
      unavailable();
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);

    let text = '';

    try {
      let response: Response;

      try {
        response = await fetch(`${origin.origin}/api/v1/quality/search/signals`, {
          redirect: 'error',
          headers: { accept: 'application/json' },
          signal: controller.signal,
        });
      } catch {
        unavailable();
      }

      if (response.status !== 200) {
        await response.body?.cancel().catch(() => undefined);

        if (response.status === 502) invalid();
        if (response.status >= 500) unavailable();

        invalid();
      }

      try {
        controller.signal.throwIfAborted();

        if (response.body) {
          const decoder = new TextDecoder();

          await response.body.pipeTo(
            new WritableStream({
              write(chunk) {
                text += decoder.decode(chunk, { stream: true });
              },
            }),
            { signal: controller.signal },
          );

          text += decoder.decode();
        }
      } catch {
        unavailable();
      }
    } finally {
      clearTimeout(timer);
    }
    let data: unknown;
    try {
      data = JSON.parse(text);
    } catch {
      invalid();
    }
    if (
      !isRecord(data) ||
      data.formulaVersion !== 'ratings-verification-v1' ||
      !isIsoDateString(data.calculatedAt) ||
      !Array.isArray(data.items) ||
      !Number.isSafeInteger(data.total) ||
      data.total !== data.items.length ||
      data.items.length > 10000
    )
      invalid();
    const result = new Map<string, QualitySignal>();
    for (const item of data.items as unknown[]) {
      if (
        !isRecord(item) ||
        typeof item.materialId !== 'string' ||
        !isUUID(item.materialId) ||
        item.status !== 'PUBLISHED' ||
        typeof item.verified !== 'boolean' ||
        !isIsoDateString(item.updatedAt) ||
        !Number.isSafeInteger(item.ratingCount) ||
        Number(item.ratingCount) < 0 ||
        typeof item.authorReputation !== 'number' ||
        !Number.isFinite(item.authorReputation) ||
        item.authorReputation < 0 ||
        item.authorReputation > 100 ||
        (item.ratingCount === 0
          ? item.ratingAverage !== null
          : typeof item.ratingAverage !== 'number' ||
            !Number.isFinite(item.ratingAverage) ||
            item.ratingAverage < 1 ||
            item.ratingAverage > 5)
      )
        invalid();
      const id = item.materialId.toLowerCase();
      if (result.has(id)) invalid();
      result.set(id, {
        materialId: id,
        status: 'PUBLISHED',
        verified: item.verified,
        updatedAt: item.updatedAt,
        ratingCount: Number(item.ratingCount),
        ratingAverage: item.ratingAverage as number | null,
        authorReputation: item.authorReputation,
      });
    }
    return result;
  }
}
