import type { SchemaObject } from '@nestjs/swagger';
export const SearchSignalsDto: SchemaObject = {
  type: 'object',
  additionalProperties: false,
  required: ['formulaVersion', 'calculatedAt', 'total', 'items'],
  properties: {
    formulaVersion: { type: 'string', enum: ['ratings-verification-v1'] },
    calculatedAt: { type: 'string', format: 'date-time' },
    total: { type: 'integer', minimum: 0, maximum: 10000 },
    items: {
      type: 'array',
      maxItems: 10000,
      items: {
        type: 'object',
        additionalProperties: false,
        required: [
          'materialId',
          'status',
          'verified',
          'updatedAt',
          'ratingCount',
          'ratingAverage',
          'authorReputation',
        ],
        properties: {
          materialId: { type: 'string', format: 'uuid' },
          status: { type: 'string', enum: ['PUBLISHED'] },
          verified: { type: 'boolean' },
          updatedAt: { type: 'string', format: 'date-time' },
          ratingCount: { type: 'integer', minimum: 0 },
          ratingAverage: { type: 'number', nullable: true, minimum: 1, maximum: 5 },
          authorReputation: { type: 'number', minimum: 0, maximum: 100 },
        },
      },
    },
  },
};
