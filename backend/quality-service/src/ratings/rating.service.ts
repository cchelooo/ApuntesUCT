import { Injectable } from '@nestjs/common';
import { Prisma, Rating } from '.prisma/quality-client';
import { PrismaService } from '../infrastructure/prisma/prisma.service';
import { RatingDependencies } from './rating-dependencies';
import { fail } from './rating-contract';
function dto(r: Rating) {
  return {
    id: r.id,
    materialId: r.materialId,
    userId: r.userId,
    score: r.score,
    comment: r.comment,
    createdAt: r.createdAt.toISOString(),
    updatedAt: r.updatedAt.toISOString(),
  };
}
@Injectable()
export class RatingService {
  constructor(
    private readonly db: PrismaService,
    private readonly dependencies: RatingDependencies,
  ) {}
  private async lock(tx: Prisma.TransactionClient, userId: string, materialId: string) {
    await tx.$queryRaw`SELECT 1 FROM pg_advisory_xact_lock(hashtextextended(${'rating:' + userId + ':' + materialId},0))`;
  }
  async put(userId: string, materialId: string, input: { score: number; comment: string | null }) {
    const material = await this.dependencies.published(materialId);
    if (material.uploaderId === userId)
      fail(403, 'SELF_RATING_FORBIDDEN', 'No puedes calificar material propio.');
    return this.db.$transaction(
      async (tx) => {
        await this.lock(tx, userId, materialId);
        const existing = await tx.rating.findUnique({
          where: { materialId_userId: { materialId, userId } },
        });
        if (existing && existing.score === input.score && existing.comment === input.comment)
          return { created: false, body: dto(existing) };
        const rating = existing
          ? await tx.rating.update({
              where: { id: existing.id },
              data: {
                ...input,
                updatedAt: new Date(Math.max(Date.now(), existing.updatedAt.getTime() + 1)),
              },
            })
          : await tx.rating.create({ data: { userId, materialId, ...input } });
        return { created: !existing, body: dto(rating) };
      },
      { maxWait: 2000, timeout: 2500 },
    );
  }
  async own(userId: string, materialId: string) {
    await this.dependencies.published(materialId);
    const rating = await this.db.rating.findUnique({
      where: { materialId_userId: { materialId, userId } },
    });
    if (!rating) fail(404, 'NOT_FOUND', 'Calificación no encontrada.');
    return dto(rating);
  }
  async remove(userId: string, materialId: string) {
    await this.db.$transaction(
      async (tx) => {
        await this.lock(tx, userId, materialId);
        await tx.rating.deleteMany({ where: { materialId, userId } });
      },
      { maxWait: 2000, timeout: 2500 },
    );
  }
  async summary(materialId: string) {
    await this.dependencies.published(materialId);
    // Una consulta SQL: conteo y promedio pertenecen a la misma instantánea.
    const result = await this.db.rating.aggregate({
      where: { materialId },
      _count: { _all: true },
      _avg: { score: true },
    });
    return {
      materialId,
      count: result._count._all,
      average: result._avg.score === null ? null : Math.round(result._avg.score * 100) / 100,
    };
  }
}
