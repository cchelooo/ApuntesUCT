import { request, expectStatus, checkUnauthorizedMaterial } from './smoke-http.mjs';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const directory = fileURLToPath(new URL('.', import.meta.url));
const envFile = process.env.KUBERO_ENV_FILE ??
  `${directory}${existsSync(`${directory}.env`) ? '.env' : '.env.example'}`;
const compose = ['compose', '--env-file', envFile, '-f', `${directory}compose.yaml`];
const web = `http://127.0.0.1:${process.env.WEB_PORT ?? 18080}`;
const gateway = `http://127.0.0.1:${process.env.GATEWAY_PORT ?? 13000}`;

async function checkFavorites(base, accessToken, materialId) {
  const options = { headers: { Authorization: `Bearer ${accessToken}` } };
  const favoritePath = `/api/v1/quality/materials/${materialId}/favorite`;
  const listPath = '/api/v1/quality/favorites/me?page=1&pageSize=20';

  const before = await (await request(base, listPath, 200, options)).json();
  assert.equal(before.total, 0);
  assert.deepEqual(before.items, []);

  try {
    const created = await (await request(base, favoritePath, 201, { ...options, method: 'PUT' })).json();
    assert.equal(created.materialId, materialId);
    assert.equal(created.available, true);
    const after = await (await request(base, listPath, 200, options)).json();
    assert.equal(after.total, 1);
    assert.deepEqual(after.items, [created]);
  } finally {
    await expectStatus(base, favoritePath, 204, { ...options, method: 'DELETE' });
  }

  const removed = await (await request(base, listPath, 200, options)).json();
  assert.equal(removed.total, 0);
  assert.deepEqual(removed.items, []);
}

// Tokens for container assertions travel over stdin, never command arguments or logs.
async function checkAuth(base, materialId) {
  const credentials = { email: `smoke-${randomUUID()}@alu.uct.cl`, password: randomUUID() };
  const registered = await (await request(base, '/api/v1/auth/register', 201, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'Kubero smoke', ...credentials }),
  })).json();
  try {
    assert.deepEqual(Object.keys(registered), ['user']);
    assert.deepEqual(Object.keys(registered.user).sort(), ['active', 'email', 'id', 'name', 'role']);
    assert.equal(registered.user.role, 'STUDENT');
    assert.equal(registered.user.active, true);
    const login = await (await request(base, '/api/v1/auth/login', 200, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(credentials),
    })).json();
    assert.deepEqual(login.user, registered.user);
    assert.equal(login.tokenType, 'Bearer');
    assert.equal(login.expiresIn, 3600);
    execFileSync('docker', [...compose, 'exec', '-T', 'gateway', 'node', '-e', `
      const assert = require('node:assert/strict');
      const { readFileSync } = require('node:fs');
      const { verify } = require('jsonwebtoken');
      const input = JSON.parse(readFileSync(0, 'utf8'));
      const key = readFileSync(process.env.JWT_ACCESS_PUBLIC_KEY_PATH);
      const claims = verify(input.token, key, {
        algorithms: ['RS256'], issuer: process.env.JWT_ISSUER, audience: process.env.JWT_AUDIENCE,
      });
      assert.equal(claims.sub, input.user.id);
      assert.equal(claims.email, input.user.email);
      assert.equal(claims.role, input.user.role);
      assert.equal(claims.exp - claims.iat, 3600);
      assert.equal(Object.hasOwn(claims, 'mock'), false);
    `], { input: JSON.stringify({ token: login.accessToken, user: registered.user }), stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000 });
    // A signed student token must reach role validation, not fail JWT verification.
    await expectStatus(base, '/api/v1/catalog', 403, {
      method: 'POST', headers: { Authorization: `Bearer ${login.accessToken}` },
    });
    await expectStatus(base, '/api/v1/auth/login', 401, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...credentials, password: 'incorrecta' }),
    });
    await checkFavorites(base, login.accessToken, materialId);
  } finally {
    execFileSync('docker', [...compose, 'exec', '-T', 'auth', 'node', '-e', `
      const { PrismaClient } = require('.prisma/auth-client');
      const prisma = new PrismaClient();
      const email = require('node:fs').readFileSync(0, 'utf8');
      prisma.user.deleteMany({ where: { email } }).finally(() => prisma.$disconnect())
        .catch(error => { console.error(error.message); process.exitCode = 1; });
    `], { input: credentials.email, stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000 });
  }
}

// Fixtures are written only to this Compose project's Material database and bucket.
// The public creation endpoint remains protected; this does not simulate Auth.
const id = randomUUID();
const title = `Kubero smoke ${id}`;
const content = '%PDF-1.4\nKubero deployment smoke\n%%EOF\n';
const fixture = `
const { PrismaClient } = require('.prisma/material-client');
const { Client } = require('minio');
const { createHash } = require('node:crypto');
const prisma = new PrismaClient();
const storage = new Client({
  endPoint: process.env.MINIO_ENDPOINT, port: Number(process.env.MINIO_PORT),
  useSSL: process.env.MINIO_USE_SSL === 'true',
  accessKey: process.env.MINIO_ACCESS_KEY, secretKey: process.env.MINIO_SECRET_KEY,
});
const id = ${JSON.stringify(id)};
const key = 'smoke/' + id;
const bucket = process.env.MINIO_BUCKET;
async function run() {
  if (process.argv[1] === 'cleanup') {
    await prisma.materialVersion.deleteMany({ where: { materialId: id } });
    await prisma.material.deleteMany({ where: { id } });
    await storage.removeObject(bucket, key);
    return;
  }
  const body = Buffer.from(${JSON.stringify(content)});
  await storage.putObject(bucket, key, body, body.length, { 'Content-Type': 'application/pdf' });
  const type = await prisma.materialType.findUniqueOrThrow({ where: { name: 'DOCUMENT' } });
  await prisma.material.create({ data: {
    id, uploaderId: id, subjectId: id, materialTypeId: type.id,
    title: ${JSON.stringify(title)}, academicYear: 2026, status: 'PUBLISHED',
    versions: { create: {
      versionNumber: 1, storageKey: key, originalFilename: 'kubero-smoke.pdf',
      mimeType: 'application/pdf', fileSize: BigInt(body.length),
      checksum: createHash('sha256').update(body).digest('hex'), createdBy: id,
    } },
  } });
}
run().finally(() => prisma.$disconnect()).catch(error => { console.error(error); process.exitCode = 1; });
`;
function materialFixture(action) {
  execFileSync('docker', [...compose, 'exec', '-T', 'material', 'node', '-e', fixture, action], {
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 30000,
  });
}

// Moderated publication (#474): a MODERATOR approves a PENDING_REVIEW material
// through the Gateway, the Quality worker applies the decision, and the document
// becomes public (searchable and downloadable) only after APPLIED.
async function checkModeratedPublication(base) {
  const moderatorEmail = `smoke-moderator-${randomUUID()}@alu.uct.cl`;
  const pendingId = randomUUID();
  const pendingTitle = `Kubero smoke moderation ${pendingId}`;
  const uploaderId = randomUUID();
  let moderatorId;
  try {
    moderatorId = execFileSync('docker', [...compose, 'exec', '-T', 'auth', 'node', '-e', `
      const { PrismaClient } = require('.prisma/auth-client');
      const prisma = new PrismaClient();
      const email = require('node:fs').readFileSync(0, 'utf8');
      prisma.user.create({ data: {
        name: 'Kubero smoke moderator', email, passwordHash: 'unused-smoke-hash', role: 'MODERATOR',
      } })
        .then(user => { process.stdout.write(user.id); return prisma.$disconnect(); })
        .catch(error => { console.error(error.message); process.exitCode = 1; });
    `], { input: moderatorEmail, stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000 }).toString().trim();
    assert.ok(moderatorId, 'Moderator user created in Auth');

    execFileSync('docker', [...compose, 'exec', '-T', 'material', 'node', '-e', `
      const { PrismaClient } = require('.prisma/material-client');
      const { Client } = require('minio');
      const { createHash } = require('node:crypto');
      const prisma = new PrismaClient();
      const storage = new Client({
        endPoint: process.env.MINIO_ENDPOINT, port: Number(process.env.MINIO_PORT),
        useSSL: process.env.MINIO_USE_SSL === 'true',
        accessKey: process.env.MINIO_ACCESS_KEY, secretKey: process.env.MINIO_SECRET_KEY,
      });
      const id = ${JSON.stringify(pendingId)};
      const key = 'smoke/' + id;
      const bucket = process.env.MINIO_BUCKET;
      const body = Buffer.from(${JSON.stringify(content)});
      (async () => {
        await storage.putObject(bucket, key, body, body.length, { 'Content-Type': 'application/pdf' });
        const type = await prisma.materialType.findUniqueOrThrow({ where: { name: 'DOCUMENT' } });
        await prisma.material.create({ data: {
          id, uploaderId: ${JSON.stringify(uploaderId)}, subjectId: id, materialTypeId: type.id,
          title: ${JSON.stringify(pendingTitle)}, academicYear: 2026,
          versions: { create: {
            versionNumber: 1, storageKey: key, originalFilename: 'kubero-smoke.pdf',
            mimeType: 'application/pdf', fileSize: BigInt(body.length),
            checksum: createHash('sha256').update(body).digest('hex'), createdBy: id,
          } },
        } });
      })().finally(() => prisma.$disconnect()).catch(error => { console.error(error); process.exitCode = 1; });
    `], { stdio: ['ignore', 'pipe', 'pipe'], timeout: 30000 });
    // PENDING_REVIEW is not public until the decision is applied.
    await expectStatus(base, `/api/v1/materials/${pendingId}`, 404);

    const accessToken = execFileSync('docker', [...compose, 'exec', '-T', 'auth', 'node', '-e', `
      const { sign } = require('jsonwebtoken');
      const { readFileSync } = require('node:fs');
      const key = readFileSync(process.env.JWT_PRIVATE_KEY_PATH);
      process.stdout.write(sign(
        { email: ${JSON.stringify(moderatorEmail)}, role: 'MODERATOR', tokenVersion: 0 },
        key,
        { algorithm: 'RS256', subject: ${JSON.stringify(moderatorId)},
          issuer: process.env.JWT_ISSUER, audience: process.env.JWT_AUDIENCE, expiresIn: 3600 },
      ));
    `], { stdio: ['ignore', 'pipe', 'pipe'], timeout: 30000 }).toString().trim();
    assert.ok(accessToken, 'Signed MODERATOR access token issued by Auth');

    const accepted = await (await request(base, `/api/v1/quality/moderation/materials/${pendingId}/decisions`, 202, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': randomUUID(),
      },
      body: JSON.stringify({ action: 'APPROVE', expectedRevision: 1 }),
    })).json();
    assert.equal(accepted.state, 'PENDING_APPLICATION');

    const deadline = Date.now() + 30000;
    let operation;
    for (;;) {
      operation = await (await request(base, `/api/v1/quality/moderation/operations/${accepted.id}`, 200, {
        headers: { Authorization: `Bearer ${accessToken}` },
      })).json();
      if (operation.state === 'APPLIED' || operation.state === 'FAILED' || Date.now() > deadline) break;
      await new Promise(resolve => setTimeout(resolve, 1000));
    }
    assert.equal(operation.state, 'APPLIED', JSON.stringify(operation));
    assert.equal(operation.result.status, 'PUBLISHED');
    assert.equal(operation.result.revision, 2);

    const detail = await (await request(base, `/api/v1/materials/${pendingId}`, 200)).json();
    assert.equal(detail.status, 'PUBLISHED');
    const search = await (await request(base, `/api/v1/search?q=${encodeURIComponent(pendingTitle)}`, 200)).json();
    assert.ok(search.results.some(item => item.id === pendingId), 'Moderated material is searchable once published');
    const download = await request(base, `/api/v1/materials/${pendingId}/download`, 200);
    assert.equal(await download.text(), content, 'Moderated material downloads through the Gateway');
  } finally {
    execFileSync('docker', [...compose, 'exec', '-T', 'material', 'node', '-e', `
      const { PrismaClient } = require('.prisma/material-client');
      const { Client } = require('minio');
      const prisma = new PrismaClient();
      const storage = new Client({
        endPoint: process.env.MINIO_ENDPOINT, port: Number(process.env.MINIO_PORT),
        useSSL: process.env.MINIO_USE_SSL === 'true',
        accessKey: process.env.MINIO_ACCESS_KEY, secretKey: process.env.MINIO_SECRET_KEY,
      });
      const id = ${JSON.stringify(pendingId)};
      const key = 'smoke/' + id;
      const bucket = process.env.MINIO_BUCKET;
      (async () => {
        await prisma.materialVersion.deleteMany({ where: { materialId: id } });
        await prisma.material.deleteMany({ where: { id } });
        await storage.removeObject(bucket, key);
      })().finally(() => prisma.$disconnect()).catch(error => { console.error(error.message); process.exitCode = 1; });
    `], { stdio: ['ignore', 'pipe', 'pipe'], timeout: 30000 });
    if (moderatorId) {
      execFileSync('docker', [...compose, 'exec', '-T', 'auth', 'node', '-e', `
        const { PrismaClient } = require('.prisma/auth-client');
        const prisma = new PrismaClient();
        const email = require('node:fs').readFileSync(0, 'utf8');
        prisma.user.deleteMany({ where: { email } }).finally(() => prisma.$disconnect())
          .catch(error => { console.error(error.message); process.exitCode = 1; });
      `], { input: moderatorEmail, stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000 });
    }
  }
}

// Check Quality and its own database from the Gateway container's network.
execFileSync('docker', [...compose, 'exec', '-T', 'gateway', 'node', '-e', `
  const assert = require('node:assert/strict');
  fetch(process.env.QUALITY_SERVICE_URL + '/health').then(async response => {
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), {
      status: 'ok', service: 'quality-service', database: 'up',
    });
  }).catch(() => { console.error('Quality health failed from Gateway'); process.exitCode = 1; });
`], { stdio: ['ignore', 'pipe', 'pipe'], timeout: 30000 });

await expectStatus(web, '/health');
const html = await (await request(web, '/materials/upload')).text();
assert.match(html, /<div id="root">/);
const asset = html.match(/src="(\/assets\/[^\"]+\.js)"/);
assert.ok(asset, 'Web serves the built React application');
const javascript = await (await request(web, asset[1])).text();
assert.ok(javascript.includes('/api/v1'), 'Web includes the relative Gateway URL');
assert.ok(!javascript.includes('http://localhost:3000'), 'No localhost API fallback in bundle');
await expectStatus(web, '/assets/missing-file.js', 404);
await expectStatus(web, '/api/v1/not-a-route', 404);

for (const base of [gateway, web]) {
  await expectStatus(base, '/api/v1/health');
  await expectStatus(base, '/api/v1/auth/health');
  const catalog = await (await request(base, '/api/v1/catalog')).json();
  assert.ok(Array.isArray(catalog));
  await checkUnauthorizedMaterial(base);
  await expectStatus(base, '/api/v1/quality/favorites/me', 401);
  await expectStatus(base, '/api/v1/quality/favorites/me', 401, {
    headers: { Authorization: 'Basic invalid-credentials' },
  });
}

try {
  materialFixture('create');
  // Recreate the storage containers while keeping their named volumes. This
  // verifies disk persistence rather than merely reconnecting to a live process.
  execFileSync('docker', [...compose, 'up', '-d', '--force-recreate', '--no-deps', 'db-material', 'minio'], {
    stdio: ['ignore', 'pipe', 'pipe'], timeout: 60000,
  });
  execFileSync('docker', [...compose, 'up', '--wait', '--wait-timeout', '180'], {
    stdio: ['ignore', 'pipe', 'pipe'], timeout: 240000,
  });
  for (const base of [gateway, web]) {
    await checkAuth(base, id);
    const list = await (await request(base, '/api/v1/materials?page=1&pageSize=100')).json();
    assert.ok(list.items.some(item => item.id === id), 'List returns the persisted material');
    const search = await (await request(base, `/api/v1/search?q=${encodeURIComponent(title)}`)).json();
    assert.ok(search.results.some(item => item.id === id), 'Search queries Catalog and Material');
    // El orden por calidad necesita Search -> Quality por HTTPS (QUALITY_SERVICE_URL).
    const byRating = await (await request(base, '/api/v1/search?sortBy=rating')).json();
    assert.ok(byRating.results.some(item => item.id === id), 'Rating sort reaches Quality over HTTPS and returns the fixture');
    const absent = await (await request(base, `/api/v1/search?q=${randomUUID()}`)).json();
    assert.equal(absent.total, 0, 'An unrelated query does not return the fixture');
    const detail = await (await request(base, `/api/v1/materials/${id}`)).json();
    assert.equal(detail.id, id);
    assert.equal(detail.versions.length, 1);
    const download = await request(base, `/api/v1/materials/${id}/download`);
    assert.match(download.headers.get('content-disposition'), /kubero-smoke.pdf/);
    assert.equal(await download.text(), content, 'Download streams the actual MinIO object');
  }
  await checkModeratedPublication(gateway);
  console.log('PASS: Web routes/assets, Gateway, real registration/login and RS256 verification, moderated publication (approve -> APPLIED -> PUBLISHED), authenticated Quality favorites over HTTPS upstreams, Catalog, list/search (text and sortBy=rating)/detail/download after PostgreSQL and MinIO recreation, production creation guard.');
} finally {
  materialFixture('cleanup');
}
