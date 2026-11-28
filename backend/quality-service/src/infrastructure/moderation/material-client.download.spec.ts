import { createServer, Server, ServerResponse } from 'node:http';
import { once } from 'node:events';
import { createHash, generateKeyPairSync, randomUUID } from 'node:crypto';
import { pipeline } from 'node:stream/promises';
import { HttpException } from '@nestjs/common';
import { MaterialClient } from './material-client';
import { privateDownload } from './private-download';
import { ModerationController } from '../../presentation/controllers/moderation.controller';
import { ModerationService } from '../../application/moderation.service';
import { Actor } from './service-assertion';

jest.setTimeout(20000);
const actor: Actor = {
  id: randomUUID(),
  role: 'MODERATOR',
  authorizedAt: new Date().toISOString(),
};
const id = randomUUID();
const version = randomUUID();
const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const headers = (res: ServerResponse, length: number) => {
  res.writeHead(200, {
    'Content-Type': 'application/pdf',
    'Content-Length': length,
    'Content-Disposition': 'attachment; filename="review.pdf"',
  });
  res.flushHeaders();
};
const servers: Server[] = [];
async function listen(server: Server) {
  servers.push(server);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  if (!address || typeof address === 'string') throw new Error('Puerto no disponible');
  return `http://127.0.0.1:${address.port}`;
}
async function consume(stream: AsyncIterable<Buffer>): Promise<Buffer> {
  const chunks: Buffer[] = [];
  for await (const chunk of stream) chunks.push(Buffer.from(chunk));
  return Buffer.concat(chunks);
}
function deferred() {
  let resolve!: () => void;
  const promise = new Promise<void>((done) => {
    resolve = done;
  });
  return { promise, resolve };
}
async function bounded(promise: Promise<unknown>) {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error('El origen no fue cancelado')), 2000);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
const prior = {
  QUALITY_SERVICE_PRIVATE_KEY: process.env.QUALITY_SERVICE_PRIVATE_KEY,
  MATERIAL_INTERNAL_URL: process.env.MATERIAL_INTERNAL_URL,
  NODE_ENV: process.env.NODE_ENV,
};
beforeAll(() => {
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  process.env.QUALITY_SERVICE_PRIVATE_KEY = privateKey
    .export({ type: 'pkcs8', format: 'pem' })
    .toString();
  process.env.NODE_ENV = 'test';
});
afterEach(async () => {
  await Promise.all(
    servers.splice(0).map(async (server) => {
      server.closeAllConnections();
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }),
  );
});
afterAll(() => {
  for (const [name, value] of Object.entries(prior)) {
    if (value === undefined) delete process.env[name];
    else process.env[name] = value;
  }
});

// Servidor HTTP de salida que invoca el controlador real. No omite su cancelación.
async function downstream(client: MaterialClient) {
  const controller = new ModerationController({} as ModerationService, client);
  return listen(
    createServer((req, res) => {
      const handle = async () => {
        const input = Object.assign(req, { identity: actor, requestId: randomUUID(), res });
        const file = await controller.download(
          id,
          version,
          input as unknown as Parameters<ModerationController['download']>[2],
        );
        const options = file.getHeaders();
        res.writeHead(200, {
          'Content-Type': options.type,
          'Content-Length': options.length!,
          'Content-Disposition': options.disposition!,
        });
        await pipeline(file.getStream(), res);
      };
      void handle().catch(() => {
        if (!res.destroyed) res.destroy();
      });
    }),
  );
}

describe('Descargas privadas de Material: HTTP real', () => {
  it('entrega archivo completo y SHA-256 correcto después de más de cuatro segundos', async () => {
    const chunks = Array.from({ length: 8 }, (_, i) => Buffer.alloc(8192, i + 1));
    const expected = Buffer.concat(chunks);
    process.env.MATERIAL_INTERNAL_URL = await listen(
      createServer((_req, res) => {
        headers(res, expected.length);
        let index = 0;
        res.write(chunks[index++]);
        const timer = setInterval(() => {
          res.write(chunks[index++]);
          if (index === chunks.length) {
            clearInterval(timer);
            res.end();
          }
        }, 700);
        res.once('close', () => clearInterval(timer));
      }),
    );
    const url = await downstream(new MaterialClient());
    const start = performance.now();
    const response = await fetch(url);
    const actual = Buffer.from(await response.arrayBuffer());
    expect(performance.now() - start).toBeGreaterThan(4000);
    expect(response.status).toBe(200);
    expect(response.headers.get('content-length')).toBe(String(expected.length));
    expect(actual).toEqual(expected);
    expect(hash(actual)).toBe(hash(expected));
  });

  it('cancela el origen si no entrega cabeceras dentro del plazo inicial', async () => {
    const closed = deferred();
    const url = await listen(
      createServer((_req, res) => {
        res.once('close', closed.resolve);
      }),
    );
    await expect(
      privateDownload((signal) => fetch(url, { signal }), undefined, {
        initialMs: 150,
        idleMs: 1000,
      }),
    ).rejects.toBeInstanceOf(HttpException);
    await bounded(closed.promise);
  });

  it.each([false, true])(
    'cancela una transferencia estancada (primer bloque enviado: %s)',
    async (sendFirst) => {
      const closed = deferred();
      const url = await listen(
        createServer((_req, res) => {
          res.once('close', closed.resolve);
          headers(res, 20);
          if (sendFirst) res.write(Buffer.alloc(10));
        }),
      );
      const result = await privateDownload((signal) => fetch(url, { signal }), undefined, {
        initialMs: 1000,
        idleMs: 150,
      });
      await expect(consume(result.stream)).rejects.toThrow();
      await bounded(closed.promise);
    },
  );

  it.each([false, true])(
    'desconectar al cliente cancela Material (cabeceras enviadas: %s)',
    async (sendHeaders) => {
      const entered = deferred();
      const closed = deferred();
      process.env.MATERIAL_INTERNAL_URL = await listen(
        createServer((_req, res) => {
          res.once('close', closed.resolve);
          if (sendHeaders) {
            headers(res, 200);
            res.write(Buffer.alloc(10));
          }
          entered.resolve();
        }),
      );
      const url = await downstream(new MaterialClient());
      const abort = new AbortController();
      const pending = fetch(url, { signal: abort.signal })
        .then(async (response) => {
          await response.arrayBuffer();
        })
        .catch(() => undefined);
      await entered.promise;
      if (sendHeaders) await new Promise((resolve) => setTimeout(resolve, 50));
      abort.abort();
      await pending;
      await bounded(closed.promise);
    },
  );

  it('el backpressure local no se considera inactividad remota', async () => {
    const expected = Buffer.alloc(131072, 7);
    const url = await listen(
      createServer((_req, res) => {
        headers(res, expected.length);
        res.end(expected);
      }),
    );
    const signal = new AbortController();
    const result = await privateDownload((s) => fetch(url, { signal: s }), signal.signal, {
      initialMs: 1000,
      idleMs: 100,
    });
    const chunks: Buffer[] = [];
    for await (const chunk of result.stream as AsyncIterable<Uint8Array>) {
      chunks.push(Buffer.from(chunk));
      await new Promise((resolve) => setTimeout(resolve, 150));
    }
    expect(Buffer.concat(chunks)).toEqual(expected);
    // Cancelar después de terminar no debe reactivar listeners ni errores del stream.
    signal.abort();
  });

  it('rechaza un cuerpo truncado y cierra el stream', async () => {
    const url = await listen(
      createServer((_req, res) => {
        headers(res, 20);
        res.write(Buffer.alloc(10));
        setImmediate(() => res.destroy());
      }),
    );
    const result = await privateDownload((signal) => fetch(url, { signal }));
    await expect(consume(result.stream)).rejects.toThrow();
  });

  it('rechaza metadatos inválidos sin dejar abierto el origen', async () => {
    const closed = deferred();
    const url = await listen(
      createServer((_req, res) => {
        res.once('close', closed.resolve);
        res.writeHead(200, { 'Content-Type': 'application/pdf' });
        res.flushHeaders();
      }),
    );
    await expect(privateDownload((signal) => fetch(url, { signal }))).rejects.toBeInstanceOf(
      HttpException,
    );
    await bounded(closed.promise);
  });
});
