import { createServer } from 'node:http';
import { once } from 'node:events';
import { ConfigService } from '@nestjs/config';
import { FavoriteDependencies } from './favorite-dependencies';

const id = '11111111-1111-4111-8111-111111111111';

describe('Lectura del cuerpo de Auth y Material', () => {
  it.each(['Auth', 'Material'])(
    '%s: timeout después de cabeceras devuelve 503',
    async (service) => {
      let headersSent = false;
      const server = createServer((_req, res) => {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.flushHeaders();
        headersSent = true;
        res.write('{'); // Cuerpo incompleto: fetch recibe cabeceras, pero no termina la lectura.
      });
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
      try {
        const address = server.address();
        if (!address || typeof address === 'string') throw new Error('Sin puerto');
        const origin = `http://127.0.0.1:${address.port}`;
        const dependency = new FavoriteDependencies(
          new ConfigService({
            QUALITY_FAVORITES_AUTH_URL: origin,
            QUALITY_FAVORITES_MATERIAL_URL: origin,
          }),
        );
        const operation =
          service === 'Auth' ? dependency.identity('Bearer test') : dependency.available(id);
        await expect(operation).rejects.toMatchObject({
          response: { code: 'DEPENDENCY_UNAVAILABLE' },
          status: 503,
        });
        expect(headersSent).toBe(true);
      } finally {
        server.closeAllConnections();
        await new Promise<void>((resolve) => server.close(() => resolve()));
      }
    },
    10000,
  );

  it.each(['Auth', 'Material'])('%s: JSON completo inválido devuelve 502', async (service) => {
    const server = createServer((_req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end('{invalid}');
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    try {
      const address = server.address();
      if (!address || typeof address === 'string') throw new Error('Sin puerto');
      const origin = `http://127.0.0.1:${address.port}`;
      const dependency = new FavoriteDependencies(
        new ConfigService({
          QUALITY_FAVORITES_AUTH_URL: origin,
          QUALITY_FAVORITES_MATERIAL_URL: origin,
        }),
      );
      const operation =
        service === 'Auth' ? dependency.identity('Bearer test') : dependency.available(id);
      await expect(operation).rejects.toMatchObject({
        response: { code: 'DEPENDENCY_INVALID_RESPONSE' },
        status: 502,
      });
    } finally {
      server.closeAllConnections();
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }
  });
});
