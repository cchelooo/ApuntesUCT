import { HttpException, Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { isUUID } from 'class-validator';
export interface PublishedSignal {
  id: string;
  uploaderId: string;
  verified: boolean;
  revision: number;
  updatedAt: string;
  status: 'PUBLISHED';
}
export function signalsFailure(status: 502 | 503): never {
  throw new HttpException(
    {
      code: status === 503 ? 'DEPENDENCY_UNAVAILABLE' : 'DEPENDENCY_INVALID_RESPONSE',
      message: 'No se pudieron obtener señales completas y vigentes.',
    },
    status,
  );
}
@Injectable()
export class PublishedSignalsClient {
  constructor(private readonly config: ConfigService) {}
  async get(): Promise<PublishedSignal[]> {
    let origin: URL;
    try {
      origin = new URL(this.config.get<string>('QUALITY_SEARCH_MATERIAL_URL') ?? '');
    } catch {
      signalsFailure(503);
    }
    if (
      !['http:', 'https:'].includes(origin.protocol) ||
      origin.pathname !== '/' ||
      origin.username ||
      origin.password ||
      origin.search ||
      origin.hash ||
      (this.config.get('NODE_ENV') === 'production' && origin.protocol !== 'https:')
    )
      signalsFailure(503);
    let response: Response;
    try {
      response = await fetch(`${origin.origin}/api/v1/materials/quality-signals`, {
        redirect: 'error',
        signal: AbortSignal.timeout(1500),
      });
    } catch {
      signalsFailure(503);
    }
    if (response.status !== 200) {
      await response.body?.cancel().catch(() => undefined);
      signalsFailure(response.status >= 500 ? 503 : 502);
    }
    let text: string;
    try {
      text = await response.text();
    } catch {
      signalsFailure(503);
    }
    let data: unknown;
    try {
      data = JSON.parse(text);
    } catch {
      signalsFailure(502);
    }
    if (
      !data ||
      typeof data !== 'object' ||
      !('materials' in data) ||
      !Array.isArray(data.materials) ||
      data.materials.length > 10000
    )
      signalsFailure(502);
    const seen = new Set<string>();
    const result: PublishedSignal[] = [];
    for (const value of data.materials as unknown[]) {
      if (!value || typeof value !== 'object') signalsFailure(502);
      const item = value as Record<string, unknown>;
      if (
        typeof item.id !== 'string' ||
        !isUUID(item.id) ||
        typeof item.uploaderId !== 'string' ||
        !isUUID(item.uploaderId) ||
        item.status !== 'PUBLISHED' ||
        typeof item.verified !== 'boolean' ||
        !Number.isSafeInteger(item.revision) ||
        Number(item.revision) < 1 ||
        typeof item.updatedAt !== 'string' ||
        !Number.isFinite(Date.parse(item.updatedAt))
      )
        signalsFailure(502);
      const id = item.id.toLowerCase();
      if (seen.has(id)) signalsFailure(502);
      seen.add(id);
      result.push({
        id,
        uploaderId: item.uploaderId.toLowerCase(),
        status: 'PUBLISHED',
        verified: item.verified,
        revision: Number(item.revision),
        updatedAt: new Date(item.updatedAt).toISOString(),
      });
    }
    return result.sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  }
}
