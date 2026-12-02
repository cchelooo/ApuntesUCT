import {
  Controller,
  Get,
  Header,
  Query,
  BadRequestException,
  ServiceUnavailableException,
} from '@nestjs/common';
import { ApiTags, ApiOperation, ApiOkResponse, ApiResponse } from '@nestjs/swagger';
import { PrismaService } from '../../infrastructure/prisma/prisma.service';
@ApiTags('materials')
@Controller('materials/quality-signals')
export class SearchQualityController {
  constructor(private readonly prisma: PrismaService) {}
  @Get()
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Proyección pública completa para señales de búsqueda',
    description:
      'Una consulta, sólo PUBLISHED, hasta 10000 materiales. Nunca entrega un conjunto truncado.',
  })
  @ApiOkResponse({
    schema: {
      type: 'object',
      required: ['materials'],
      properties: {
        materials: {
          type: 'array',
          maxItems: 10000,
          items: {
            type: 'object',
            required: ['id', 'uploaderId', 'status', 'verified', 'revision', 'updatedAt'],
            properties: {
              id: { type: 'string', format: 'uuid' },
              uploaderId: { type: 'string', format: 'uuid' },
              status: { type: 'string', enum: ['PUBLISHED'] },
              verified: { type: 'boolean' },
              revision: { type: 'integer', minimum: 1 },
              updatedAt: { type: 'string', format: 'date-time' },
            },
          },
        },
      },
    },
  })
  @ApiResponse({ status: 400, description: 'Query no admitida.' })
  @ApiResponse({ status: 503, description: 'Base no disponible o más de 10000 publicados.' })
  async get(@Query() query: Record<string, unknown>) {
    if (Object.keys(query).length) throw new BadRequestException('Parámetro desconocido.');
    const materials = await this.prisma.material
      .findMany({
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
      })
      .catch(() => {
        throw new ServiceUnavailableException('No se pudo obtener la proyección pública.');
      });
    if (materials.length > 10000)
      throw new ServiceUnavailableException('Se supera el límite de 10000 publicados.');
    return {
      materials: materials.map((item) => ({ ...item, updatedAt: item.updatedAt.toISOString() })),
    };
  }
}
