import { Controller, Get, Header, Param, Req, UseFilters, HttpException } from '@nestjs/common';
import { ApiTags, ApiOperation, ApiResponse, ApiParam } from '@nestjs/swagger';
import { isUUID } from 'class-validator';
import type { Request } from 'express';
import { ReputationService } from './reputation.service';
import { ReputationErrorFilter } from './reputation-error.filter';
import { ReputationDto } from './reputation-openapi';
@ApiTags('Quality reputation')
@Controller('quality/users')
@UseFilters(ReputationErrorFilter)
export class ReputationController {
  constructor(private readonly reputation: ReputationService) {}
  @Get(':authorId/reputation')
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Reputación pública calculada del autor',
    description:
      'Sin token. Sólo materiales PUBLISHED. Fórmula ratings-verification-v1, escala 0..100. Sin notas: score=0, averageRating=null. Un UUID sin contribuciones recibe 200; no confirma existencia en Auth.',
  })
  @ApiParam({ name: 'authorId', format: 'uuid' })
  @ApiResponse({
    status: 200,
    schema: ReputationDto,
    description: 'Cálculo vigente; no se almacena ni cachea.',
  })
  @ApiResponse({ status: 400, description: 'UUID, query o cuerpo inválidos.' })
  @ApiResponse({ status: 502, description: 'Respuesta de Material inválida.' })
  @ApiResponse({ status: 503, description: 'Dependencia no disponible o cambios continuos.' })
  get(@Param('authorId') authorId: string, @Req() req: Request) {
    if (
      !isUUID(authorId) ||
      Object.keys(req.query).length ||
      req.headers['transfer-encoding'] ||
      (req.headers['content-length'] !== undefined && req.headers['content-length'] !== '0')
    )
      throw new HttpException(
        { code: 'VALIDATION_ERROR', message: 'Se requiere UUID válido, sin query ni cuerpo.' },
        400,
      );
    return this.reputation.get(authorId.toLowerCase());
  }
}
