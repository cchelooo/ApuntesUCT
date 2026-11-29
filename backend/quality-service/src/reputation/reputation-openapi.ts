import type { SchemaObject } from '@nestjs/swagger';
export const ReputationDto: SchemaObject = {
  type: 'object',
  additionalProperties: false,
  required: [
    'authorId',
    'formulaVersion',
    'score',
    'publishedMaterialCount',
    'ratedMaterialCount',
    'verifiedRatedMaterialCount',
    'ratingCount',
    'averageRating',
    'calculatedAt',
  ],
  properties: {
    authorId: { type: 'string', format: 'uuid' },
    formulaVersion: { type: 'string', enum: ['ratings-verification-v1'] },
    score: { type: 'number', minimum: 0, maximum: 100 },
    publishedMaterialCount: { type: 'integer', minimum: 0 },
    ratedMaterialCount: { type: 'integer', minimum: 0 },
    verifiedRatedMaterialCount: { type: 'integer', minimum: 0 },
    ratingCount: { type: 'integer', minimum: 0 },
    averageRating: { type: 'number', nullable: true, minimum: 1, maximum: 5 },
    calculatedAt: { type: 'string', format: 'date-time' },
  },
};
