import { Controller, Get, Header, Req, HttpException, UseFilters } from '@nestjs/common';
import { ApiTags, ApiOperation, ApiResponse } from '@nestjs/swagger';
import type { Request } from 'express';
import { SearchSignalsService } from './search-signals.service';
import { ReputationErrorFilter } from '../reputation/reputation-error.filter';
import { SearchSignalsDto } from './search-signals.openapi';
@ApiTags('Quality search signals')
@Controller('quality/search/signals')
@UseFilters(ReputationErrorFilter)
export class SearchSignalsController {
  constructor(private readonly signals: SearchSignalsService) {}
  @Get()
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Señales públicas completas para ranking Search',
    description:
      'Sólo PUBLISHED; hasta 10000 materiales. Sin caché. Rating usa el resumen S3-52; reputación reutiliza S3-53, con todos los publicados del autor.',
  })
  @ApiResponse({
    status: 200,
    schema: SearchSignalsDto,
    description: 'Conjunto completo. total coincide con items.length.',
  })
  @ApiResponse({ status: 400, description: 'Query o cuerpo no admitido.' })
  @ApiResponse({ status: 502, description: 'Respuesta de Material inválida.' })
  @ApiResponse({
    status: 503,
    description: 'Dependencia no disponible, cambios continuos o límite excedido.',
  })
  get(@Req() req: Request) {
    if (
      Object.keys(req.query).length ||
      req.headers['transfer-encoding'] ||
      (req.headers['content-length'] !== undefined && req.headers['content-length'] !== '0')
    )
      throw new HttpException(
        { code: 'VALIDATION_ERROR', message: 'No se admite query ni cuerpo.' },
        400,
      );
    return this.signals.get();
  }
}
