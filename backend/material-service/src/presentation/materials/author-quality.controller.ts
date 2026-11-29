import {
  Controller,
  Get,
  Header,
  Param,
  ParseUUIDPipe,
  Query,
  BadRequestException,
  ServiceUnavailableException,
} from '@nestjs/common';
import {
  ApiTags,
  ApiOperation,
  ApiOkResponse,
  ApiBadRequestResponse,
  ApiServiceUnavailableResponse,
} from '@nestjs/swagger';
import { PrismaService } from '../../infrastructure/prisma/prisma.service';

/** Public projection: no private material or reviewer data. One database statement. */
@ApiTags('materials')
@Controller('materials/authors')
export class AuthorQualityController {
  constructor(private readonly prisma: PrismaService) {}

  @Get(':authorId/quality-indicators')
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Indicadores públicos vigentes de un autor',
    description: 'Sólo PUBLISHED. Máximo 10000 materiales; nunca devuelve un resultado parcial.',
  })
  @ApiOkResponse({
    schema: {
      type: 'object',
      required: ['authorId', 'materials'],
      properties: {
        authorId: { type: 'string', format: 'uuid' },
        materials: {
          type: 'array',
          maxItems: 10000,
          items: {
            type: 'object',
            required: ['id', 'verified', 'revision'],
            properties: {
              id: { type: 'string', format: 'uuid' },
              verified: { type: 'boolean' },
              revision: { type: 'integer', minimum: 1 },
            },
          },
        },
      },
    },
  })
  @ApiBadRequestResponse({ description: 'UUID o parámetros inválidos.' })
  @ApiServiceUnavailableResponse({ description: 'No es posible obtener el conjunto completo.' })
  async get(
    @Param('authorId', new ParseUUIDPipe()) authorId: string,
    @Query() query: Record<string, unknown>,
  ) {
    if (Object.keys(query).length) throw new BadRequestException('Parámetro desconocido.');
    const materials = await this.prisma.material
      .findMany({
        where: { uploaderId: authorId, status: 'PUBLISHED' },
        select: { id: true, verified: true, revision: true },
        orderBy: { id: 'asc' },
        take: 10001,
      })
      .catch(() => {
        throw new ServiceUnavailableException('No se pudieron consultar los indicadores.');
      });
    if (materials.length > 10000)
      throw new ServiceUnavailableException('Demasiados materiales para un cálculo completo.');
    return { authorId: authorId.toLowerCase(), materials };
  }
}
