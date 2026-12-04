import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import http from 'node:http';
import https from 'node:https';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { runPublicChecks } from './verify-public.mjs';

const directory = path.dirname(fileURLToPath(import.meta.url));
const internalScript = path.join(directory, 'verify-internal.mjs');
const publicScript = path.join(directory, 'verify-public.mjs');
const EXPECT_MATERIAL_ID = '11111111-1111-4111-8111-111111111111';
const opensslAvailable = (() => {
  try {
    execFileSync('openssl', ['version'], { stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
})();

async function startServer(handler) {
  const server = http.createServer(handler);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return {
    url: `http://127.0.0.1:${server.address().port}`,
    close: () => new Promise((resolve, reject) => {
      server.close((error) => (error ? reject(error) : resolve()));
    }),
  };
}

function text(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'text/plain' });
  response.end(body);
}

function json(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'application/json' });
  response.end(JSON.stringify(body));
}

function publicWebHandler(request, response) {
  const { pathname } = new URL(request.url, 'http://web.test');
  if (pathname === '/health') return text(response, 200, 'ok\n');
  if (pathname === '/api/v1/health') {
    return json(response, 200, { status: 'ok', service: 'API Gateway' });
  }
  if (pathname === '/api/v1/quality/favorites/me') {
    return json(response, 401, { statusCode: 401 });
  }
  return json(response, 404, { statusCode: 404 });
}

function publicGatewayHandler(request, response) {
  const { pathname } = new URL(request.url, 'http://gateway.test');
  if (pathname === '/health' || pathname === '/api/v1/health') {
    return json(response, 200, { status: 'ok', service: 'API Gateway' });
  }
  if (pathname === '/api/v1/auth/health') {
    return json(response, 200, {
      status: 'ok', service: 'auth-service', database: 'connected',
    });
  }
  if (pathname === '/api/v1/catalog') return json(response, 200, []);
  if (pathname === '/api/v1/materials') {
    return json(response, 200, { total: 0, items: [] });
  }
  if (pathname === '/api/v1/search') {
    return json(response, 200, { total: 1, results: [{ id: EXPECT_MATERIAL_ID }] });
  }
  if (pathname === '/api/v1/quality/favorites/me') {
    return json(response, 401, { statusCode: 401 });
  }
  return json(response, 404, { statusCode: 404 });
}

async function runInternal(env) {
  const source = await readFile(internalScript, 'utf8');
  const baseEnv = { ...process.env };
  delete baseEnv.VERIFY_REQUIRED;
  const child = spawn(process.execPath, ['--input-type=module', '-'], {
    env: { ...baseEnv, ...env, VERIFY_TIMEOUT_MS: '5000' },
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  let stdout = '';
  let stderr = '';
  child.stdout.setEncoding('utf8');
  child.stderr.setEncoding('utf8');
  child.stdout.on('data', (chunk) => { stdout += chunk; });
  child.stderr.on('data', (chunk) => { stderr += chunk; });
  child.stdin.end(source);
  const [code] = await once(child, 'close');
  return { code, stdout, stderr };
}

async function runPublicCli(args) {
  const child = spawn(process.execPath, [publicScript, ...args], {
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let stdout = '';
  let stderr = '';
  child.stdout.setEncoding('utf8');
  child.stderr.setEncoding('utf8');
  child.stdout.on('data', (chunk) => { stdout += chunk; });
  child.stderr.on('data', (chunk) => { stderr += chunk; });
  const [code] = await once(child, 'close');
  return { code, stdout, stderr };
}

test('verify-public CLI acepta --expect-material-id y --expect-query', async () => {
  const web = await startServer(publicWebHandler);
  const gateway = await startServer(publicGatewayHandler);
  try {
    const result = await runPublicCli([
      '--web', web.url,
      '--gateway', gateway.url,
      '--expect-material-id', EXPECT_MATERIAL_ID,
      '--expect-query', 'qa',
      '--allow-http',
    ]);
    assert.equal(result.code, 0, result.stderr);
    assert.match(result.stdout, /PASS: borde público/);
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-public CLI falla si falta --expect-material-id', async () => {
  const web = await startServer(publicWebHandler);
  const gateway = await startServer(publicGatewayHandler);
  try {
    const result = await runPublicCli([
      '--web', web.url,
      '--gateway', gateway.url,
      '--allow-http',
    ]);
    assert.equal(result.code, 1);
    assert.match(result.stderr, /Se requiere --expect-material-id/);
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-public valida HTTPS/HTTP, Gateway, Quality e ingress privado', async () => {
  const web = await startServer(publicWebHandler);
  const gateway = await startServer(publicGatewayHandler);
  const restricted = await startServer((_request, response) => text(response, 403, 'Forbidden'));
  try {
    await runPublicChecks({
      web: web.url,
      gateway: gateway.url,
      privateUrls: [`${restricted.url}/health`],
      allowHttp: true,
      expectMaterialId: EXPECT_MATERIAL_ID,
    });
  } finally {
    await Promise.all([web.close(), gateway.close(), restricted.close()]);
  }
});

test('verify-public exige HTTPS cuando no se habilita HTTP local', async () => {
  await assert.rejects(
    runPublicChecks({
      web: 'http://127.0.0.1:1',
      gateway: 'http://127.0.0.1:2',
      allowHttp: false,
    }),
    /se requiere HTTPS/,
  );
});

test('verify-public falla si un servicio interno responde 200', async () => {
  const web = await startServer(publicWebHandler);
  const gateway = await startServer(publicGatewayHandler);
  const exposed = await startServer((_request, response) => text(response, 200, 'ok'));
  try {
    await assert.rejects(
      runPublicChecks({
        web: web.url,
        gateway: gateway.url,
        privateUrls: [`${exposed.url}/health`],
        allowHttp: true,
        expectMaterialId: EXPECT_MATERIAL_ID,
      }),
      /HTTP 200; esperado 403\/404/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close(), exposed.close()]);
  }
});

test('verify-public exige un material QA conocido (--expect-material-id)', async () => {
  const web = await startServer(publicWebHandler);
  const gateway = await startServer(publicGatewayHandler);
  try {
    await assert.rejects(
      runPublicChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /Se requiere --expect-material-id/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-public falla si la búsqueda no devuelve el material QA', async () => {
  const web = await startServer(publicWebHandler);
  const gateway = await startServer((request, response) => {
    const { pathname } = new URL(request.url, 'http://gateway.test');
    if (pathname === '/health' || pathname === '/api/v1/health') {
      return json(response, 200, { status: 'ok', service: 'API Gateway' });
    }
    if (pathname === '/api/v1/auth/health') {
      return json(response, 200, { status: 'ok', service: 'auth-service', database: 'connected' });
    }
    if (pathname === '/api/v1/catalog') return json(response, 200, []);
    if (pathname === '/api/v1/materials') return json(response, 200, { total: 0, items: [] });
    if (pathname === '/api/v1/search') return json(response, 200, { total: 0, results: [] });
    if (pathname === '/api/v1/quality/favorites/me') return json(response, 401, { statusCode: 401 });
    return json(response, 404, { statusCode: 404 });
  });
  try {
    await assert.rejects(
      runPublicChecks({
        web: web.url,
        gateway: gateway.url,
        allowHttp: true,
        expectMaterialId: EXPECT_MATERIAL_ID,
      }),
      /Gateway -> Search: cuerpo inesperado/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-internal comprueba los destinos de Gateway, Material, Search y Quality', async () => {
  const auth = await startServer((_request, response) => json(response, 200, {
    status: 'ok', service: 'auth-service', database: 'connected',
  }));
  const catalog = await startServer((_request, response) => json(response, 200, {
    status: 'ok', service: 'catalog-service',
  }));
  const material = await startServer((_request, response) => json(response, 200, {
    status: 'ok', service: 'material-service',
  }));
  const search = await startServer((_request, response) => json(response, 200, {
    status: 'ok', info: {}, error: {}, details: {},
  }));
  const quality = await startServer((_request, response) => json(response, 200, {
    status: 'ok', service: 'quality-service', database: 'up',
  }));
  const minio = await startServer((_request, response) => text(response, 200, ''));
  try {
    const minioUrl = new URL(minio.url);
    const result = await runInternal({
      AUTH_SERVICE_URL: auth.url,
      CATALOG_SERVICE_URL: catalog.url,
      MATERIAL_SERVICE_URL: material.url,
      SEARCH_SERVICE_URL: search.url,
      QUALITY_SERVICE_URL: quality.url,
      MINIO_ENDPOINT: minioUrl.hostname,
      MINIO_PORT: minioUrl.port,
      MINIO_USE_SSL: 'false',
      VERIFY_REQUIRED: 'AUTH_SERVICE_URL,CATALOG_SERVICE_URL,MATERIAL_SERVICE_URL,SEARCH_SERVICE_URL,QUALITY_SERVICE_URL,MINIO_ENDPOINT',
    });
    assert.equal(result.code, 0, result.stderr);
    assert.match(result.stdout, /PASS Auth/);
    assert.match(result.stdout, /PASS Quality/);
    assert.match(result.stdout, /PASS MinIO/);
    assert.match(result.stdout, /6 destinos internos/);
  } finally {
    await Promise.all([auth.close(), catalog.close(), material.close(), search.close(), quality.close(), minio.close()]);
  }
});

test('verify-internal usa la CA interna para los proxies HTTPS de Quality', { skip: !opensslAvailable }, async () => {
  const directory = mkdtempSync(path.join(os.tmpdir(), 'verify-internal-tls-'));
  const keyPath = path.join(directory, 'server.key');
  const certPath = path.join(directory, 'server.crt');
  execFileSync(
    'openssl',
    [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
      '-subj', '/CN=127.0.0.1', '-addext', 'subjectAltName=IP:127.0.0.1',
      '-keyout', keyPath, '-out', certPath,
    ],
    { stdio: 'ignore' },
  );
  const server = https.createServer(
    { key: readFileSync(keyPath), cert: readFileSync(certPath) },
    (_request, response) => json(response, 200, {
      status: 'ok', service: 'auth-service', database: 'connected',
    }),
  );
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const url = `https://127.0.0.1:${server.address().port}`;
  try {
    const ca = readFileSync(certPath).toString('base64');
    const trusted = await runInternal({
      QUALITY_FAVORITES_AUTH_URL: url,
      QUALITY_TLS_CA_B64: ca,
      VERIFY_REQUIRED: 'QUALITY_FAVORITES_AUTH_URL',
    });
    assert.equal(trusted.code, 0, trusted.stderr);
    assert.match(trusted.stdout, /PASS Auth TLS \(QUALITY_FAVORITES_AUTH_URL\)/);

    // Sin la CA interna el certificado de prueba no debe ser aceptado.
    const untrusted = await runInternal({
      QUALITY_FAVORITES_AUTH_URL: url,
      QUALITY_TLS_CA_B64: '',
      NODE_EXTRA_CA_CERTS: '',
      VERIFY_REQUIRED: 'QUALITY_FAVORITES_AUTH_URL',
    });
    assert.equal(untrusted.code, 1);
    assert.match(untrusted.stderr, /Auth TLS \(QUALITY_FAVORITES_AUTH_URL\): fallo de transporte/);
  } finally {
    server.closeAllConnections?.();
    await new Promise((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
    rmSync(directory, { recursive: true, force: true });
  }
});

test('verify-internal falla cuando un health interno no responde 200', async () => {
  const auth = await startServer((_request, response) => json(response, 200, {
    status: 'ok', service: 'auth-service', database: 'connected',
  }));
  const quality = await startServer((_request, response) => json(response, 503, {
    status: 'error', service: 'quality-service', database: 'down',
  }));
  try {
    const result = await runInternal({
      AUTH_SERVICE_URL: auth.url,
      QUALITY_SERVICE_URL: quality.url,
      VERIFY_REQUIRED: 'AUTH_SERVICE_URL,QUALITY_SERVICE_URL',
    });
    assert.equal(result.code, 1);
    assert.match(result.stderr, /Quality: HTTP 503/);
  } finally {
    await Promise.all([auth.close(), quality.close()]);
  }
});

test('verify-internal falla si falta una conexión declarada en VERIFY_REQUIRED', async () => {
  const auth = await startServer((_request, response) => json(response, 200, {
    status: 'ok', service: 'auth-service', database: 'connected',
  }));
  try {
    // Auth está disponible, pero Quality falta: el verificador debe fallar, no dar PASS.
    const result = await runInternal({
      AUTH_SERVICE_URL: auth.url,
      VERIFY_REQUIRED: 'AUTH_SERVICE_URL,QUALITY_SERVICE_URL',
    });
    assert.equal(result.code, 1);
    assert.match(result.stderr, /Faltan conexiones obligatorias declaradas en VERIFY_REQUIRED: QUALITY_SERVICE_URL/);
    assert.doesNotMatch(result.stdout, /PASS Auth/);
  } finally {
    await auth.close();
  }
});

test('verify-internal exige VERIFY_REQUIRED y rechaza variables desconocidas', async () => {
  const withoutDeclaration = await runInternal({ AUTH_SERVICE_URL: 'http://127.0.0.1:1' });
  assert.equal(withoutDeclaration.code, 1);
  assert.match(withoutDeclaration.stderr, /VERIFY_REQUIRED debe declarar/);

  const unknown = await runInternal({
    AUTH_SERVICE_URL: 'http://127.0.0.1:1',
    VERIFY_REQUIRED: 'AUTH_SERVICE_URL,UNKNOWN_SERVICE_URL',
  });
  assert.equal(unknown.code, 1);
  assert.match(unknown.stderr, /variable desconocida: UNKNOWN_SERVICE_URL/);
});

test('verify-internal exige HTTPS para conexiones declaradas en VERIFY_HTTPS_REQUIRED', async () => {
  // Search en producción apunta Quality por HTTP: el adaptador lo rechaza, el verificador también.
  const result = await runInternal({
    NODE_ENV: 'production',
    QUALITY_SERVICE_URL: 'http://127.0.0.1:1',
    VERIFY_REQUIRED: 'QUALITY_SERVICE_URL',
    VERIFY_HTTPS_REQUIRED: 'QUALITY_SERVICE_URL',
  });
  assert.equal(result.code, 1);
  assert.match(result.stderr, /QUALITY_SERVICE_URL: se requiere HTTPS/);

  const unknown = await runInternal({
    QUALITY_SERVICE_URL: 'https://127.0.0.1:1',
    VERIFY_REQUIRED: 'QUALITY_SERVICE_URL',
    VERIFY_HTTPS_REQUIRED: 'UNKNOWN_SERVICE_URL',
  });
  assert.equal(unknown.code, 1);
  assert.match(unknown.stderr, /VERIFY_HTTPS_REQUIRED incluye una variable desconocida: UNKNOWN_SERVICE_URL/);
});
