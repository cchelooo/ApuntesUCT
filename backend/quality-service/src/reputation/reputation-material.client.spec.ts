import { createServer } from 'node:http';
import { once } from 'node:events';
import { ConfigService } from '@nestjs/config';
import { ReputationMaterialClient } from './reputation-material.client';
const id = '11111111-1111-4111-8111-111111111111';
describe('Transporte de reputación', () => {
  it.each(['timeout', 'json', 'duplicate', 'wrong-author', 'bad-verified', 'unavailable', 'valid'])(
    '%s',
    async (mode) => {
      const server = createServer((_req, res) => {
        res.writeHead(mode === 'unavailable' ? 503 : 200, { 'Content-Type': 'application/json' });
        res.flushHeaders();
        if (mode === 'timeout') {
          res.write('{');
          return;
        }
        if (mode === 'json') {
          res.end('{invalid');
          return;
        }
        const item = { id, verified: mode === 'bad-verified' ? 'true' : true, revision: 1 };
        res.end(
          JSON.stringify({
            authorId: mode === 'wrong-author' ? 'wrong' : id,
            materials: mode === 'duplicate' ? [item, item] : [item],
          }),
        );
      });
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
      try {
        const address = server.address();
        if (!address || typeof address === 'string') throw new Error('Sin puerto');
        const client = new ReputationMaterialClient(
          new ConfigService({
            QUALITY_REPUTATION_MATERIAL_URL: `http://127.0.0.1:${address.port}`,
          }),
        );
        if (mode === 'valid')
          expect(await client.published(id)).toEqual([{ id, verified: true, revision: 1 }]);
        else
          await expect(client.published(id)).rejects.toMatchObject({
            status: ['timeout', 'unavailable'].includes(mode) ? 503 : 502,
          });
      } finally {
        server.closeAllConnections();
        await new Promise<void>((resolve) => server.close(() => resolve()));
      }
    },
    10000,
  );
  it('origen sin configurar falla cerrado', async () => {
    await expect(
      new ReputationMaterialClient(new ConfigService({})).published(id),
    ).rejects.toMatchObject({ status: 503 });
  });
});
