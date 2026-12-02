import { Test } from '@nestjs/testing';
import { CatalogPort } from '../../application/ports/catalog.port';
import { MaterialPort } from '../../application/ports/material.port';
import { SearchModule } from '../../search.module';
import { setupSwagger } from '../../setup-swagger';

interface DocumentedParameter {
  name: string;
  in?: string;
  required?: boolean;
  schema?: Record<string, unknown>;
}

interface DocumentedResponse {
  content?: {
    'application/json'?: {
      schema?: Record<string, unknown>;
    };
  };
}

interface SwaggerPathItem {
  get?: {
    parameters?: DocumentedParameter[];
    responses?: Record<string, DocumentedResponse>;
    [key: string]: unknown;
  };
  [key: string]: unknown;
}

interface SwaggerDocument {
  paths?: Record<string, SwaggerPathItem>;
  components?: {
    schemas?: Record<string, unknown>;
    [key: string]: unknown;
  };
  [key: string]: unknown;
}

describe('Search Swagger', () => {
  it('documenta los parámetros de consulta, la paginación y los errores', async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [SearchModule],
    })
      .overrideProvider(CatalogPort)
      .useValue({ getAcademicContext: async () => [] })
      .overrideProvider(MaterialPort)
      .useValue({
        findCandidates: async () => ({
          items: [],
          page: 1,
          pageSize: 20,
          total: 0,
        }),
      })
      .compile();

    const app = moduleRef.createNestApplication();
    await app.init();

    try {
      const document = setupSwagger(app) as unknown as SwaggerDocument;
      const operation = document.paths?.['/api/v1/search']?.get;
      const parameters = operation?.parameters ?? [];
      const responses = operation?.responses ?? {};

      expect(operation).toBeDefined();
      expect(parameters.map((parameter) => parameter.name).sort()).toEqual([
        'careerId',
        'order',
        'page',
        'pageSize',
        'professorId',
        'q',
        'sortBy',
        'subjectId',
        'type',
        'universityId',
        'year',
      ]);

      const byName = new Map(parameters.map((parameter) => [parameter.name, parameter]));
      expect(byName.get('page')).toMatchObject({
        in: 'query',
        required: false,
        schema: {
          type: 'number',
          default: 1,
          minimum: 1,
          maximum: 2147483647,
        },
      });
      expect(byName.get('pageSize')).toMatchObject({
        in: 'query',
        required: false,
        schema: {
          type: 'number',
          default: 20,
          minimum: 1,
          maximum: 100,
        },
      });

      expect(Object.keys(responses).sort()).toEqual(['200', '400', '502', '503'].sort());
      expect(responses['200']?.content?.['application/json']?.schema).toEqual({
        $ref: '#/components/schemas/SearchResponseDto',
      });
      expect(document.components?.schemas?.SearchResponseDto).toBeDefined();
      const result = document.components?.schemas?.SearchResultDto as {
        properties: Record<string, unknown>;
        required: string[];
      };
      expect(result.properties.ratingCount).toEqual({ type: 'integer', minimum: 0 });
      expect(result.properties.ratingAverage).toEqual({
        type: 'number',
        nullable: true,
        minimum: 1,
        maximum: 5,
      });
      expect(result.properties.authorReputation).toEqual({
        type: 'number',
        minimum: 0,
        maximum: 100,
      });
      for (const field of ['ratingCount', 'ratingAverage', 'authorReputation']) {
        expect(result.required).not.toContain(field);
      }
    } finally {
      await app.close();
    }
  });
});
