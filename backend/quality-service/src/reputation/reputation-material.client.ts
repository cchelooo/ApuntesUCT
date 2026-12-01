import { Injectable, HttpException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { isUUID } from 'class-validator';
import { readDependencyBody, withDependencyDeadline } from '../infrastructure/dependency-deadline';
import type { Indicator } from './reputation-policy';
export function unavailable(): never {
  throw new HttpException(
    { code: 'DEPENDENCY_UNAVAILABLE', message: 'No se pudo calcular una reputación vigente.' },
    503,
  );
}
function invalid(): never {
  throw new HttpException(
    { code: 'DEPENDENCY_INVALID_RESPONSE', message: 'Respuesta de Material inválida.' },
    502,
  );
}
@Injectable()
export class ReputationMaterialClient {
  constructor(private readonly config: ConfigService) {}
  async published(authorId: string): Promise<Indicator[]> {
    let origin: URL;
    try {
      origin = new URL(this.config.get<string>('QUALITY_REPUTATION_MATERIAL_URL') ?? '');
    } catch {
      unavailable();
    }
    if (
      !['http:', 'https:'].includes(origin.protocol) ||
      origin.username ||
      origin.password ||
      origin.search ||
      origin.hash ||
      origin.pathname !== '/' ||
      (this.config.get('NODE_ENV') === 'production' && origin.protocol !== 'https:')
    )
      unavailable();
    const text = await withDependencyDeadline(async (signal) => {
      let response: Response;
      try {
        response = await fetch(
          `${origin.origin}/api/v1/materials/authors/${authorId}/quality-indicators`,
          { redirect: 'error', signal },
        );
      } catch {
        unavailable();
      }
      if (response.status !== 200) {
        await response.body?.cancel().catch(() => undefined);
        if (response.status >= 500) unavailable();
        invalid();
      }
      try {
        return await readDependencyBody(response, signal);
      } catch {
        unavailable();
      }
    });
    let data: { authorId?: unknown; materials?: unknown };
    try {
      data = JSON.parse(text) as typeof data;
    } catch {
      invalid();
    }
    if (
      !data ||
      data.authorId !== authorId ||
      !Array.isArray(data.materials) ||
      data.materials.length > 10000
    )
      invalid();
    const seen = new Set<string>();
    const result: Indicator[] = [];
    for (const value of data.materials as unknown[]) {
      if (!value || typeof value !== 'object') invalid();
      const item = value as Record<string, unknown>;
      if (
        typeof item.id !== 'string' ||
        !isUUID(item.id) ||
        typeof item.verified !== 'boolean' ||
        !Number.isSafeInteger(item.revision) ||
        Number(item.revision) < 1
      )
        invalid();
      const id = item.id.toLowerCase();
      if (seen.has(id)) invalid();
      seen.add(id);
      result.push({ id, verified: item.verified, revision: Number(item.revision) });
    }
    return result.sort((a, b) => a.id.localeCompare(b.id));
  }
}
