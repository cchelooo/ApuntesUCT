import { Injectable } from '@nestjs/common';
import { PrismaService } from '../infrastructure/prisma/prisma.service';
import { ReputationMaterialClient, unavailable } from './reputation-material.client';
import { calculateReputation } from './reputation-policy';
@Injectable()
export class ReputationService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly material: ReputationMaterialClient,
  ) {}
  async get(authorId: string) {
    // Revalidate public state after aggregating; retry once if it changed.
    for (let attempt = 0; attempt < 2; attempt++) {
      const before = await this.material.published(authorId);
      const groups = before.length
        ? await this.prisma.rating.groupBy({
            by: ['materialId'],
            where: { materialId: { in: before.map((item) => item.id) }, userId: { not: authorId } },
            _count: { _all: true },
            _sum: { score: true },
          })
        : [];
      const after = await this.material.published(authorId);
      if (JSON.stringify(before) !== JSON.stringify(after)) continue;
      return {
        ...calculateReputation(
          authorId,
          before,
          groups.map((item) => ({
            materialId: item.materialId,
            count: item._count._all,
            sum: item._sum.score ?? 0,
          })),
        ),
        calculatedAt: new Date().toISOString(),
      };
    }
    unavailable();
  }
}
