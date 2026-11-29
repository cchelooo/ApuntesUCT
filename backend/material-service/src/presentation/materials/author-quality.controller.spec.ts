import { AuthorQualityController } from './author-quality.controller';
import { PrismaService } from '../../infrastructure/prisma/prisma.service';
describe('Proyección pública por autor', () => {
  it('filtra autor y PUBLISHED con una consulta y sólo campos públicos', async () => {
    const findMany = jest.fn().mockResolvedValue([]);
    const controller = new AuthorQualityController({
      material: { findMany },
    } as unknown as PrismaService);
    expect(await controller.get('author', {})).toEqual({ authorId: 'author', materials: [] });
    expect(findMany).toHaveBeenCalledWith({
      where: { uploaderId: 'author', status: 'PUBLISHED' },
      select: { id: true, verified: true, revision: true },
      orderBy: { id: 'asc' },
      take: 10001,
    });
  });
  it('base no disponible devuelve 503', async () => {
    const controller = new AuthorQualityController({
      material: { findMany: jest.fn().mockRejectedValue(new Error('offline')) },
    } as unknown as PrismaService);
    await expect(controller.get('author', {})).rejects.toMatchObject({ status: 503 });
  });
  it('rechaza resultados incompletos por límite y query desconocida', async () => {
    const findMany = jest
      .fn()
      .mockResolvedValue(Array.from({ length: 10001 }, () => ({ id: 'a' })));
    const controller = new AuthorQualityController({
      material: { findMany },
    } as unknown as PrismaService);
    await expect(controller.get('author', {})).rejects.toMatchObject({ status: 503 });
    await expect(controller.get('author', { page: '1' })).rejects.toMatchObject({ status: 400 });
    expect(findMany).toHaveBeenCalledTimes(1);
  });
});
