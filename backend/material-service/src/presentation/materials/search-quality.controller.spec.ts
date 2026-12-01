import { SearchQualityController } from './search-quality.controller';
import { PrismaService } from '../../infrastructure/prisma/prisma.service';
describe('Proyección pública para ranking', () => {
  it('filtra PUBLISHED y expone únicamente indicadores', async () => {
    const findMany = jest.fn().mockResolvedValue([]);
    const controller = new SearchQualityController({
      material: { findMany },
    } as unknown as PrismaService);
    expect(await controller.get({})).toEqual({ materials: [] });
    expect(findMany).toHaveBeenCalledWith({
      where: { status: 'PUBLISHED' },
      orderBy: { id: 'asc' },
      take: 10001,
      select: {
        id: true,
        uploaderId: true,
        status: true,
        verified: true,
        revision: true,
        updatedAt: true,
      },
    });
  });
  it('nunca trunca más de 10000; rechaza query', async () => {
    const findMany = jest.fn().mockResolvedValue(Array.from({ length: 10001 }, () => ({})));
    const controller = new SearchQualityController({
      material: { findMany },
    } as unknown as PrismaService);
    await expect(controller.get({})).rejects.toMatchObject({ status: 503 });
    await expect(controller.get({ page: 1 })).rejects.toMatchObject({ status: 400 });
  });
});
