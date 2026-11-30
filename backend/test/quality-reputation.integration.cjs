// PostgreSQL + HTTP reales. Esquemas desechables; no usa las tablas habituales del entorno.
require('reflect-metadata');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID, generateKeyPairSync } = require('node:crypto');
const { mkdtempSync, writeFileSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { resolve, join } = require('node:path');
const { execFileSync } = require('node:child_process');
const { Test } = require('@nestjs/testing');
const { sign } = require('jsonwebtoken');
const root = resolve(__dirname, '..');
const load = (s, p) => require(resolve(root, s, 'dist', s === 'auth-service' ? 'src' : '', p));
const { PrismaClient: Q } = require('../quality-service/node_modules/.prisma/quality-client');
const { PrismaClient: M } = require('../material-service/node_modules/.prisma/material-client');
const { PrismaClient: A } = require('../node_modules/.prisma/auth-client');
test(
  'Reputación: fórmula, actualización, visibilidad y separación REST',
  { timeout: 180000 },
  async (t) => {
    const env = { ...process.env },
      apps = [],
      clients = [];
    const schema = 'reputation_test_' + randomUUID().replaceAll('-', '');
    const dir = mkdtempSync(join(tmpdir(), 'quality-ratings-'));
    const configs = ['QUALITY', 'AUTH', 'MATERIAL'].map((name) => {
      const raw = process.env[`REPUTATION_TEST_${name}_DATABASE_URL`];
      assert.ok(
        raw,
        `Falta REPUTATION_TEST_${name}_DATABASE_URL (usar conexión real, no marcadores)`,
      );
      const url = new URL(raw);
      assert.equal(url.pathname, `/${name.toLowerCase()}_db`);
      assert.ok(['postgres:', 'postgresql:'].includes(url.protocol));
      url.searchParams.set('schema', schema);
      return { name, url: url.toString() };
    });
    const keys = generateKeyPairSync('rsa', { modulusLength: 2048 });
    writeFileSync(join(dir, 'auth.pem'), keys.privateKey.export({ type: 'pkcs8', format: 'pem' }), {
      mode: 0o600,
    });
    Object.assign(process.env, {
      NODE_ENV: 'test',
      JWT_PRIVATE_KEY_PATH: join(dir, 'auth.pem'),
      JWT_ISSUER: 'ratings-auth',
      JWT_AUDIENCE: 'ratings-api',
    });
    async function start(module, setup) {
      const app = module.createNestApplication({ logger: false });
      if (setup) setup(app);
      await app.listen(0, '127.0.0.1');
      apps.push(app);
      return app;
    }
    let base, q, m, a, tokens, users, material, authApp, matApp, qualityApp;
    const materialReads = [];
    async function http(path, token, method = 'GET', body, key) {
      const response = await fetch(base + '/api/v1/quality' + path, {
        method,
        headers: {
          ...(token ? { Authorization: 'Bearer ' + token } : {}),
          ...(key ? { 'Idempotency-Key': key } : {}),
          ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        },
        ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
      });
      return {
        status: response.status,
        body: response.status === 204 ? null : await response.json(),
        headers: response.headers,
      };
    }
    const put = (id, token, score = 5, comment) =>
      http(`/materials/${id}/ratings/me`, token, 'PUT', {
        score,
        ...(comment !== undefined ? { comment } : {}),
      });
    const del = (id, token) => http(`/materials/${id}/ratings/me`, token, 'DELETE');
    const own = (id, token) => http(`/materials/${id}/ratings/me`, token);
    const summary = (id) => http(`/materials/${id}/ratings/summary`);
    let student, other, moderator, admin, author;
    async function newMaterial(owner = users.author.id, status = 'PUBLISHED') {
      return m.material.create({
        data: {
          uploaderId: owner,
          subjectId: 'subject-test',
          materialTypeId: material.materialTypeId,
          title: 'Recurso',
          academicYear: 2026,
          status,
          externalLink: 'https://example.invalid/resource',
        },
      });
    }
    try {
      for (const c of configs)
        execFileSync(
          process.execPath,
          [require.resolve('prisma/build/index.js'), 'migrate', 'deploy'],
          {
            cwd: resolve(root, c.name.toLowerCase() + '-service'),
            env: { ...process.env, DATABASE_URL: c.url },
            stdio: 'pipe',
            timeout: 60000,
          },
        );
      q = new Q({ datasources: { db: { url: configs[0].url } } });
      a = new A({ datasources: { db: { url: configs[1].url } } });
      m = new M({ datasources: { db: { url: configs[2].url } } });
      clients.push(q, a, m);
      users = {};
      for (const [name, role] of [
        ['student', 'STUDENT'],
        ['other', 'STUDENT'],
        ['moderator', 'MODERATOR'],
        ['admin', 'ADMIN'],
        ['author', 'MODERATOR'],
      ])
        users[name] = await a.user.create({
          data: { name, email: randomUUID() + '@uct.cl', role, passwordHash: 'unused' },
        });
      const authModule = await Test.createTestingModule({
        controllers: [
          load('auth-service', 'presentation/auth/access-context.controller')
            .AccessContextController,
        ],
        providers: [
          load('auth-service', 'infrastructure/security/access-token.service').AccessTokenService,
          {
            provide: load('auth-service', 'infrastructure/prisma/prisma.service').PrismaService,
            useValue: a,
          },
        ],
      }).compile();
      authApp = await start(authModule, (app) => app.setGlobalPrefix('api/v1'));
      process.env.QUALITY_RATINGS_AUTH_URL = await authApp.getUrl();
      tokens = authApp.get(
        load('auth-service', 'infrastructure/security/access-token.service').AccessTokenService,
      );
      [student, other, moderator, admin, author] = [
        'student',
        'other',
        'moderator',
        'admin',
        'author',
      ].map((n) => tokens.issue(users[n]));
      const matModule = await Test.createTestingModule({
        controllers: [
          load('material-service', 'presentation/materials/author-quality.controller')
            .AuthorQualityController,
          load('material-service', 'presentation/materials/materials.controller')
            .MaterialsController,
        ],
        providers: [
          load('material-service', 'application/services/materials.service').MaterialsService,
          {
            provide: load('material-service', 'infrastructure/prisma/prisma.service').PrismaService,
            useValue: m,
          },
          {
            provide: load('material-service', 'application/ports/object-storage.port')
              .ObjectStorage,
            useValue: {},
          },
        ],
      }).compile();
      matApp = await start(matModule, (app) => {
        app.setGlobalPrefix('api/v1');
        app.use((req, _res, next) => {
          materialReads.push(req.url);
          next();
        });
      });
      process.env.QUALITY_RATINGS_MATERIAL_URL = await matApp.getUrl();
      process.env.QUALITY_REPUTATION_MATERIAL_URL = await matApp.getUrl();
      const type = await m.materialType.findUniqueOrThrow({ where: { name: 'LINK' } });
      material = { materialTypeId: type.id };
      material = await newMaterial();
      process.env.DATABASE_URL = configs[0].url;
      const qm = await Test.createTestingModule({
        imports: [load('quality-service', 'app.module').AppModule],
      })
        .overrideProvider(
          load('quality-service', 'infrastructure/prisma/prisma.service').PrismaService,
        )
        .useValue(q)
        .compile();
      qualityApp = await start(qm, load('quality-service', 'setup-app').setupApp);
      process.env.QUALITY_SERVICE_URL = await qualityApp.getUrl();
      const gm = await Test.createTestingModule({
        imports: [load('api-gateway', 'app.module').AppModule],
      }).compile();
      const gateway = await start(gm, load('api-gateway', 'configure-routes').configureRoutes);
      base = await gateway.getUrl();

      const reputation = (id = users.author.id) => http(`/users/${id}/reputation`);
      await t.test(
        'público, sin calificaciones y sin usuario conocido: cero definido',
        async () => {
          const result = await reputation();
          assert.equal(result.status, 200);
          assert.equal(result.headers.get('cache-control'), 'no-store');
          assert.equal(result.body.score, 0);
          assert.equal(result.body.averageRating, null);
          assert.equal(result.body.publishedMaterialCount, 1);
          assert.equal((await reputation(randomUUID())).body.score, 0);
          assert.equal((await reputation('invalid')).status, 400);
          assert.equal(
            (await http(`/users/${users.author.id}/reputation?userId=other`)).status,
            400,
          );
        },
      );
      await t.test('creación y reemplazo HTTP actualizan reputación sin duplicar', async () => {
        assert.equal((await put(material.id, student, 5)).status, 201);
        assert.equal((await reputation()).body.score, 80);
        assert.equal((await put(material.id, student, 3)).status, 200);
        const result = (await reputation()).body;
        assert.equal(result.score, 40);
        assert.equal(result.ratingCount, 1);
        assert.equal(result.averageRating, 3);
      });
      let second;
      await t.test('promedio ponderado por votos y verificación actual de Material', async () => {
        await put(material.id, student, 5);
        await put(material.id, other, 5);
        second = await newMaterial();
        await put(second.id, student, 1);
        await m.material.update({
          where: { id: second.id },
          data: { verified: true, revision: { increment: 1 } },
        });
        const result = (await reputation()).body;
        assert.equal(result.score, 63.33);
        assert.equal(result.averageRating, 3.67);
        assert.equal(result.ratedMaterialCount, 2);
        assert.equal(result.verifiedRatedMaterialCount, 1);
        assert.equal(result.ratingCount, 3);
      });
      await t.test('revocar verificación cambia el puntaje sin tocar calificaciones', async () => {
        await m.material.update({
          where: { id: second.id },
          data: { verified: false, revision: { increment: 1 } },
        });
        assert.equal((await reputation()).body.score, 53.33);
      });
      await t.test('evidencia Quality duplicada no sustituye verified vigente', async () => {
        for (let i = 0; i < 2; i++)
          await q.review.create({
            data: {
              materialId: second.id,
              userId: users.moderator.id,
              purpose: 'VERIFICATION',
              decision: 'ACCEPT',
            },
          });
        assert.equal((await reputation()).body.score, 53.33);
      });
      await t.test('RETIRED, REJECTED y PENDING_REVIEW excluyen notas y verificación', async () => {
        for (const status of ['RETIRED', 'REJECTED', 'PENDING_REVIEW']) {
          await m.material.update({
            where: { id: second.id },
            data: { status, verified: true, revision: { increment: 1 } },
          });
          const result = (await reputation()).body;
          assert.equal(result.score, 80);
          assert.equal(result.ratingCount, 2);
          assert.equal(result.publishedMaterialCount, 1);
        }
        await m.material.update({
          where: { id: second.id },
          data: { status: 'PUBLISHED', verified: false, revision: { increment: 1 } },
        });
        assert.equal((await reputation()).body.score, 53.33);
      });
      await t.test(
        'otro autor, material eliminado y autocalificación histórica no contribuyen',
        async () => {
          const third = await newMaterial(users.other.id);
          await q.rating.createMany({
            data: [
              { materialId: third.id, userId: users.student.id, score: 1 },
              { materialId: material.id, userId: users.author.id, score: 1 },
              { materialId: randomUUID(), userId: users.student.id, score: 1 },
            ],
          });
          assert.equal((await reputation()).body.score, 53.33);
          assert.equal((await reputation(users.other.id)).body.score, 0);
          await m.material.delete({ where: { id: second.id } });
          assert.equal((await reputation()).body.score, 80);
        },
      );
      await t.test(
        'DELETE de calificaciones recalcula hasta cero, sin división por cero',
        async () => {
          assert.equal((await del(material.id, student)).status, 204);
          assert.equal((await reputation()).body.ratingCount, 1);
          assert.equal((await del(material.id, other)).status, 204);
          const result = (await reputation()).body;
          assert.equal(result.score, 0);
          assert.equal(result.averageRating, null);
        },
      );
      await t.test(
        'proyección Material no expone privados y Swagger documenta fórmula',
        async () => {
          const result = await fetch(
            (await matApp.getUrl()) +
              `/api/v1/materials/authors/${users.author.id}/quality-indicators`,
          );
          const body = await result.json();
          assert.equal(result.status, 200);
          assert.deepEqual(Object.keys(body.materials[0]).sort(), ['id', 'revision', 'verified']);
          const spec = await (await fetch((await qualityApp.getUrl()) + '/api/docs-json')).json();
          const contract = require('../../docs/api/quality-reputation.openapi.json');
          assert.deepEqual(
            spec.paths['/api/v1/quality/users/{authorId}/reputation'].get.responses['200'].content[
              'application/json'
            ].schema,
            contract.components.schemas.ReputationDto,
          );
        },
      );
      await t.test('Auth caído no impide una consulta pública; Material caído da 503', async () => {
        await authApp.close();
        assert.equal((await reputation()).status, 200);
        await matApp.close();
        const result = await reputation();
        assert.equal(result.status, 503);
        assert.equal(result.body.code, 'DEPENDENCY_UNAVAILABLE');
        assert.ok(!('score' in result.body));
      });
    } finally {
      const cleanupErrors = [];
      for (const app of apps.reverse()) {
        try {
          await app.close();
        } catch (error) {
          cleanupErrors.push(error);
        }
      }
      for (const client of clients) {
        try {
          await client.$executeRawUnsafe(`DROP SCHEMA IF EXISTS "${schema}" CASCADE`);
        } catch (error) {
          cleanupErrors.push(error);
        }
        try {
          await client.$disconnect();
        } catch (error) {
          cleanupErrors.push(error);
        }
      }
      rmSync(dir, { recursive: true, force: true });
      for (const k of Object.keys(process.env)) if (!(k in env)) delete process.env[k];
      Object.assign(process.env, env);
      if (cleanupErrors.length)
        throw new AggregateError(cleanupErrors, 'Falló la limpieza de recursos de prueba');
    }
  },
);
