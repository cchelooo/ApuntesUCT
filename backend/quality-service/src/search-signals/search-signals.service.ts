import { Injectable } from '@nestjs/common';
import { PrismaService } from '../infrastructure/prisma/prisma.service';
import { calculateReputation, FORMULA_VERSION, RatingGroup } from '../reputation/reputation-policy';
import {
  PublishedSignal,
  PublishedSignalsClient,
  signalsFailure,
} from './published-signals.client';
interface Group {
  materialId: string;
  count: bigint;
  sum: bigint;
  eligibleCount: bigint;
  eligibleSum: bigint | null;
}
@Injectable()
export class SearchSignalsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly material: PublishedSignalsClient,
  ) {}
  async get() {
    for (let attempt = 0; attempt < 2; attempt++) {
      const before = await this.material.get();
      // Arrays contain only validated public IDs from REST, not tables in another database.
      // Both all-rating and reputation-eligible aggregates use the same SQL snapshot.
      const groups = before.length
        ? await this.prisma.$queryRaw<Group[]>`
        SELECT r.material_id AS "materialId", COUNT(*) AS count, SUM(r.score)::bigint AS sum,
          COUNT(*) FILTER (WHERE r.user_id <> m.author_id) AS "eligibleCount",
          SUM(r.score) FILTER (WHERE r.user_id <> m.author_id)::bigint AS "eligibleSum"
        FROM ratings r
        JOIN unnest(${before.map((item) => item.id)}::uuid[], ${before.map((item) => item.uploaderId)}::uuid[]) AS m(material_id, author_id)
          ON r.material_id = m.material_id
        GROUP BY r.material_id
      `
        : [];
      const after = await this.material.get();
      if (JSON.stringify(before) !== JSON.stringify(after)) continue;
      return this.combine(before, groups);
    }
    signalsFailure(503);
  }
  private combine(materials: PublishedSignal[], groups: Group[]) {
    const byId = new Map(groups.map((item) => [item.materialId, item]));
    const authors = new Map<string, { materials: PublishedSignal[]; groups: RatingGroup[] }>();
    for (const material of materials) {
      const author = authors.get(material.uploaderId) ?? { materials: [], groups: [] };
      author.materials.push(material);
      const group = byId.get(material.id);
      if (group) {
        for (const value of [group.count, group.sum, group.eligibleCount, group.eligibleSum ?? 0n])
          if (!Number.isSafeInteger(Number(value))) signalsFailure(503);
        author.groups.push({
          materialId: material.id,
          count: Number(group.eligibleCount),
          sum: Number(group.eligibleSum ?? 0n),
        });
      }
      authors.set(material.uploaderId, author);
    }
    const scores = new Map(
      [...authors].map(([id, author]) => [
        id,
        calculateReputation(id, author.materials, author.groups).score,
      ]),
    );
    return {
      formulaVersion: FORMULA_VERSION,
      calculatedAt: new Date().toISOString(),
      total: materials.length,
      items: materials.map((material) => {
        const group = byId.get(material.id);
        const count = Number(group?.count ?? 0n);
        return {
          materialId: material.id,
          status: 'PUBLISHED' as const,
          verified: material.verified,
          updatedAt: material.updatedAt,
          ratingCount: count,
          ratingAverage: count ? Math.round((Number(group!.sum) / count) * 100) / 100 : null,
          authorReputation: scores.get(material.uploaderId)!,
        };
      }),
    };
  }
}
