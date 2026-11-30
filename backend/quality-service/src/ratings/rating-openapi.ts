import type { SchemaObject } from '@nestjs/swagger';
export const RatingDto: SchemaObject = {
  type: 'object',
  additionalProperties: false,
  required: ['id', 'materialId', 'userId', 'score', 'comment', 'createdAt', 'updatedAt'],
  properties: {
    id: {
      type: 'string',
      format: 'uuid',
    },
    materialId: {
      type: 'string',
      format: 'uuid',
    },
    userId: {
      type: 'string',
      format: 'uuid',
    },
    score: {
      type: 'integer',
      minimum: 1,
      maximum: 5,
    },
    comment: {
      type: 'string',
      nullable: true,
    },
    createdAt: {
      type: 'string',
      format: 'date-time',
    },
    updatedAt: {
      type: 'string',
      format: 'date-time',
    },
  },
};
export const RatingUpsertDto: SchemaObject = {
  type: 'object',
  additionalProperties: false,
  required: ['score'],
  properties: {
    score: {
      type: 'integer',
      minimum: 1,
      maximum: 5,
    },
    comment: {
      type: 'string',
      nullable: true,
      maxLength: 2000,
    },
  },
  description:
    'score es entero JSON, no cadena. PUT reemplaza: comment omitido o null elimina el comentario anterior. Solo sobre PUBLISHED y no sobre material propio.',
  example: {
    score: 5,
    comment: 'Explicación clara y ejercicios útiles.',
  },
};
export const RatingSummaryDto: SchemaObject = {
  type: 'object',
  additionalProperties: false,
  required: ['materialId', 'count', 'average'],
  properties: {
    materialId: {
      type: 'string',
      format: 'uuid',
    },
    count: {
      type: 'integer',
      minimum: 0,
    },
    average: {
      type: 'number',
      minimum: 1,
      maximum: 5,
      nullable: true,
      description: 'null si count=0; en otro caso promedio redondeado a dos decimales.',
    },
  },
};
export const ErrorDto: SchemaObject = {
  type: 'object',
  additionalProperties: false,
  required: ['statusCode', 'code', 'message', 'requestId'],
  properties: {
    statusCode: {
      type: 'integer',
      minimum: 400,
      maximum: 599,
    },
    code: {
      type: 'string',
    },
    message: {
      type: 'string',
    },
    field: {
      type: 'string',
    },
    requestId: {
      type: 'string',
      format: 'uuid',
    },
  },
  example: {
    statusCode: 409,
    code: 'STALE_REVISION',
    message: 'El material cambió. Vuelve a consultar antes de decidir.',
    requestId: '11111111-1111-4111-8111-111111111111',
  },
};
