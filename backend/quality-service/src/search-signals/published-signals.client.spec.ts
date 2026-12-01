import { createServer } from 'node:http';
import { once } from 'node:events';
import { ConfigService } from '@nestjs/config';
import { PublishedSignalsClient } from './published-signals.client';
const id = '11111111-1111-4111-8111-111111111111';
describe('Material projection transport', () => {
  it.each(['valid', 'json', 'timeout', 'hidden', 'duplicate'])(
    '%s',
    async (mode) => {
      const server = createServer((_req, res) => {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.flushHeaders();
        if (mode === 'timeout') {
          res.write('{');
          return;
        }
        if (mode === 'json') {
          res.end('{invalid');
          return;
        }
        const item = {
          id,
          uploaderId: id,
          status: mode === 'hidden' ? 'RETIRED' : 'PUBLISHED',
          verified: true,
          revision: 1,
          updatedAt: '2026-01-01T00:00:00.000Z',
        };
        res.end(JSON.stringify({ materials: mode === 'duplicate' ? [item, item] : [item] }));
      });
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
      try {
        const address = server.address();
        if (!address || typeof address === 'string') throw new Error('No address');
        const client = new PublishedSignalsClient(
          new ConfigService({ QUALITY_SEARCH_MATERIAL_URL: `http://127.0.0.1:${address.port}` }),
        );
        if (mode === 'valid') expect(await client.get()).toHaveLength(1);
        else
          await expect(client.get()).rejects.toMatchObject({
            status: mode === 'timeout' ? 503 : 502,
          });
      } finally {
        server.closeAllConnections();
        await new Promise<void>((resolve) => server.close(() => resolve()));
      }
    },
    10000,
  );
});
