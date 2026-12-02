import { createServer } from 'node:http';
import { once } from 'node:events';
import { QualityHttpAdapter } from './quality-http.adapter';

const realSetTimeout = globalThis.setTimeout;
const id = '11111111-1111-4111-8111-111111111111';

const item = {
  materialId: id,
  status: 'PUBLISHED',
  verified: true,
  updatedAt: '2026-01-01T00:00:00.000Z',
  ratingCount: 1,
  ratingAverage: 5,
  authorReputation: 100,
};

describe('Quality HTTP', () => {
  const previous = process.env.QUALITY_SERVICE_URL;

  afterEach(() => {
    jest.restoreAllMocks();

    if (previous === undefined) {
      delete process.env.QUALITY_SERVICE_URL;
    } else {
      process.env.QUALITY_SERVICE_URL = previous;
    }
  });

  it.each([
    'valid',
    'invalid-json',
    'duplicate',
    'hidden',
    'bad-average',
    'wrong-total',
    'wrong-version',
    '503',
    '502',
    'timeout-body',
    'timeout-headers',
    'disconnect-body',
  ])(
    '%s',
    async (mode) => {
      let headersSent = false;

      const server = createServer((_req, res) => {
        if (mode === 'timeout-headers') return;

        res.writeHead(mode === '503' ? 503 : mode === '502' ? 502 : 200, {
          'Content-Type': 'application/json',
        });
        res.flushHeaders();
        headersSent = true;

        if (mode === 'timeout-body') {
          res.write('{');
          return;
        }

        if (mode === 'disconnect-body') {
          res.write('{');
          setImmediate(() => res.destroy());
          return;
        }

        if (mode === 'invalid-json') {
          res.end('{bad');
          return;
        }

        const value = {
          ...item,
          ...(mode === 'hidden' ? { status: 'RETIRED' } : {}),
          ...(mode === 'bad-average' ? { ratingAverage: 6 } : {}),
        };

        res.end(
          JSON.stringify({
            formulaVersion: mode === 'wrong-version' ? 'v2' : 'ratings-verification-v1',
            calculatedAt: item.updatedAt,
            total: mode === 'duplicate' ? 2 : mode === 'wrong-total' ? 9 : 1,
            items: mode === 'duplicate' ? [value, value] : [value],
          }),
        );
      });

      server.listen(0, '127.0.0.1');
      await once(server, 'listening');

      try {
        const address = server.address();

        if (!address || typeof address === 'string') {
          throw new Error('No address');
        }

        process.env.QUALITY_SERVICE_URL = `http://127.0.0.1:${address.port}`;

        const timeoutCase = mode === 'timeout-body' || mode === 'timeout-headers';

        // El adaptador programa su timeout antes del primer await.
        // Solo acortamos ese temporizador; los demás siguen siendo reales.
        const timeoutSpy = timeoutCase
          ? jest
              .spyOn(globalThis, 'setTimeout')
              .mockImplementationOnce((callback, _delay, ...args) =>
                realSetTimeout(callback, 1000, ...args),
              )
          : undefined;

        const operation = new QualityHttpAdapter().signals();

        // Conservamos los argumentos antes de restaurar el espía.
        const timeoutArguments = timeoutSpy?.mock.calls[0];
        timeoutSpy?.mockRestore();

        if (mode === 'valid') {
          expect((await operation).get(id)).toEqual(item);
        } else {
          await expect(operation).rejects.toMatchObject({
            failure: ['503', 'timeout-body', 'timeout-headers', 'disconnect-body'].includes(mode)
              ? 'unavailable'
              : 'invalid-response',
          });
        }

        if (timeoutCase) {
          expect(timeoutArguments).toEqual([expect.any(Function), 10000]);
        }

        if (mode === 'timeout-body') {
          expect(headersSent).toBe(true);
        }
      } finally {
        jest.restoreAllMocks();

        await new Promise<void>((resolve, reject) => {
          server.close((error) => {
            if (error) {
              reject(error);
            } else {
              resolve();
            }
          });

          server.closeAllConnections();
        });
      }
    },
    15000,
  );
});