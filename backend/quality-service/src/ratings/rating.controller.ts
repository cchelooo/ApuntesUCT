import {
  Controller,
  Delete,
  Get,
  Put,
  Header,
  HttpCode,
  Param,
  Req,
  Res,
  UseFilters,
  UseGuards,
} from '@nestjs/common';
import { ApiBearerAuth, ApiBody, ApiOperation, ApiResponse, ApiTags } from '@nestjs/swagger';
import type { Response, Request } from 'express';
import { RatingService } from './rating.service';
import { RatingGuard, type RatingRequest } from './rating.guard';
import { RatingErrorFilter } from './rating-error.filter';
import { RatingDto, RatingUpsertDto, RatingSummaryDto, ErrorDto } from './rating-openapi';
import { materialId, input, noQuery, noPayload } from './rating-contract';
@ApiTags('Quality ratings')
@ApiResponse({ status: 400, schema: ErrorDto, description: 'Solicitud inválida.' })
@ApiResponse({ status: 404, schema: ErrorDto, description: 'Recurso no disponible.' })
@ApiResponse({ status: 502, schema: ErrorDto, description: 'Respuesta de dependencia inválida.' })
@ApiResponse({ status: 503, schema: ErrorDto, description: 'Dependencia no disponible.' })
@UseFilters(RatingErrorFilter)
@Controller('quality/materials/:materialId/ratings')
export class RatingController {
  constructor(private readonly ratings: RatingService) {}
  @Put('me')
  @UseGuards(RatingGuard)
  @ApiBearerAuth()
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Crear o reemplazar calificación propia',
    description:
      'Sólo PUBLISHED de otro autor. PUT idéntico conserva fechas. comment omitido/null elimina el comentario.',
  })
  @ApiBody({ schema: RatingUpsertDto })
  @ApiResponse({ status: 201, schema: RatingDto, description: 'Creada.' })
  @ApiResponse({ status: 200, schema: RatingDto, description: 'Actualizada o repetida.' })
  @ApiResponse({
    status: 401,
    schema: ErrorDto,
    description: 'Identidad inválida; WWW-Authenticate: Bearer.',
  })
  @ApiResponse({ status: 403, schema: ErrorDto, description: 'Cuenta inactiva o material propio.' })
  async put(
    @Req() req: RatingRequest,
    @Param('materialId') id: string,
    @Res({ passthrough: true }) res: Response,
  ) {
    noQuery(req.query);
    const result = await this.ratings.put(req.actor.id, materialId(id), input(req.body));
    res.status(result.created ? 201 : 200);
    return result.body;
  }
  @Get('me')
  @UseGuards(RatingGuard)
  @ApiBearerAuth()
  @Header('Cache-Control', 'no-store')
  @ApiOperation({ summary: 'Consultar calificación propia' })
  @ApiResponse({ status: 200, schema: RatingDto, description: 'Calificación propia.' })
  @ApiResponse({
    status: 401,
    schema: ErrorDto,
    description: 'Identidad inválida; WWW-Authenticate: Bearer.',
  })
  @ApiResponse({ status: 403, schema: ErrorDto, description: 'Cuenta inactiva.' })
  own(@Req() req: RatingRequest, @Param('materialId') id: string) {
    noPayload(req.body, req.query, req.headers['content-length'], req.headers['transfer-encoding']);
    return this.ratings.own(req.actor.id, materialId(id));
  }
  @Delete('me')
  @UseGuards(RatingGuard)
  @ApiBearerAuth()
  @HttpCode(204)
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Eliminar calificación propia',
    description: '204 aunque no exista o Material esté oculto/eliminado. No consulta Material.',
  })
  @ApiResponse({ status: 204, description: 'Eliminada o ausente.' })
  @ApiResponse({
    status: 401,
    schema: ErrorDto,
    description: 'Identidad inválida; WWW-Authenticate: Bearer.',
  })
  @ApiResponse({ status: 403, schema: ErrorDto, description: 'Cuenta inactiva.' })
  async remove(@Req() req: RatingRequest, @Param('materialId') id: string) {
    noPayload(req.body, req.query, req.headers['content-length'], req.headers['transfer-encoding']);
    await this.ratings.remove(req.actor.id, materialId(id));
  }
  @Get('summary')
  @Header('Cache-Control', 'no-store')
  @ApiOperation({
    summary: 'Resumen público de calificaciones',
    description:
      'Sin token. count=0 implica average=null. Promedio a dos decimales. No expone identidades.',
  })
  @ApiResponse({
    status: 200,
    schema: RatingSummaryDto,
    description: 'Resumen de material publicado.',
  })
  summary(@Req() req: Request, @Param('materialId') id: string) {
    noPayload(req.body, req.query, req.headers['content-length'], req.headers['transfer-encoding']);
    return this.ratings.summary(materialId(id));
  }
}
