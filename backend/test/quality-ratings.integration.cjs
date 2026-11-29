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
  'Calificaciones: identidad, promedio, visibilidad e idempotencia',
  { timeout: 180000 },
  async (t) => {
    const env = { ...process.env },
      apps = [],
      clients = [];
    const schema = 'ratings_test_' + randomUUID().replaceAll('-', '');
    const dir = mkdtempSync(join(tmpdir(), 'quality-ratings-'));
    const configs = ['QUALITY', 'AUTH', 'MATERIAL'].map((name) => {
      const raw = process.env[`RATINGS_TEST_${name}_DATABASE_URL`];
      assert.ok(raw, `Falta RATINGS_TEST_${name}_DATABASE_URL (usar conexión real, no marcadores)`);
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

      await t.test(
        '401 antes de recursos para GET propio/PUT/DELETE; firma, mock, vencimiento y headers falsos',
        async () => {
          for (const method of ['GET', 'PUT', 'DELETE'])
            for (const token of [undefined, 'broken'])
              assert.equal(
                (
                  await http(
                    `/materials/${material.id}/ratings/me`,
                    token,
                    method,
                    method === 'PUT' ? { score: 5 } : undefined,
                  )
                ).status,
                401,
              );
          for (const payload of [{ mock: true }, { exp: 1 }]) {
            const token = sign(
              { sub: users.student.id, email: users.student.email, role: 'STUDENT', ...payload },
              keys.privateKey,
              {
                algorithm: 'RS256',
                issuer: 'ratings-auth',
                audience: 'ratings-api',
                ...(payload.exp ? {} : { expiresIn: 60 }),
              },
            );
            assert.equal((await own(material.id, token)).status, 401);
          }
          const foreign = generateKeyPairSync('rsa', { modulusLength: 2048 });
          const token = sign(
            { sub: users.student.id, email: users.student.email, role: 'STUDENT' },
            foreign.privateKey,
            { algorithm: 'RS256', issuer: 'ratings-auth', audience: 'ratings-api', expiresIn: 60 },
          );
          assert.equal((await own(material.id, token)).status, 401);
          const response = await fetch(
            base + `/api/v1/quality/materials/${material.id}/ratings/me`,
            { headers: { 'x-user-id': users.admin.id, 'x-role': 'ADMIN' } },
          );
          assert.equal(response.status, 401);
          assert.equal(response.headers.get('www-authenticate'), 'Bearer');
        },
      );
      await t.test(
        'Quality directo exige identidad y el resumen es público sin confiar en headers',
        async () => {
          const directBase = await qualityApp.getUrl();
          const path = directBase + `/api/v1/quality/materials/${material.id}/ratings`;
          for (const method of ['GET', 'PUT', 'DELETE']) {
            const response = await fetch(path + '/me', {
              method,
              headers: { 'x-user-id': users.admin.id, 'x-role': 'ADMIN' },
            });
            assert.equal(response.status, 401);
          }
          const response = await fetch(path + '/summary', {
            headers: { Authorization: 'Bearer broken' },
          });
          assert.equal(response.status, 200);
        },
      );
      await t.test('resumen público vacío: count=0 average=null y no-store', async () => {
        const result = await summary(material.id);
        assert.equal(result.status, 200);
        assert.deepEqual(result.body, { materialId: material.id, count: 0, average: null });
        assert.equal(result.headers.get('cache-control'), 'no-store');
        assert.equal((await own(material.id, student)).status, 404);
      });
      let rating;
      await t.test(
        'PUT crea 201 con identidad autenticada; repetición 200 conserva fechas y Material',
        async () => {
          const before = await m.material.findUnique({ where: { id: material.id } });
          const created = await put(material.id, student, 1, 'Primera');
          assert.equal(created.status, 201);
          rating = created.body;
          assert.deepEqual(Object.keys(rating).sort(), [
            'comment',
            'createdAt',
            'id',
            'materialId',
            'score',
            'updatedAt',
            'userId',
          ]);
          assert.equal(rating.userId, users.student.id);
          assert.equal(created.headers.get('cache-control'), 'no-store');
          const repeated = await put(material.id, student, 1, 'Primera');
          assert.equal(repeated.status, 200);
          assert.deepEqual(repeated.body, rating);
          assert.deepEqual(await m.material.findUnique({ where: { id: material.id } }), before);
          assert.deepEqual((await own(material.id, student)).body, rating);
        },
      );
      await t.test(
        'PUT actualiza misma fila, omisión/null elimina comentario y no duplica',
        async () => {
          let result = await put(material.id, student, 5);
          assert.equal(result.status, 200);
          assert.equal(result.body.id, rating.id);
          assert.equal(result.body.createdAt, rating.createdAt);
          assert.ok(result.body.updatedAt > rating.updatedAt);
          assert.equal(result.body.comment, null);
          const replay = await put(material.id, student, 5, null);
          assert.deepEqual(replay.body, result.body);
          assert.equal(
            await q.rating.count({ where: { materialId: material.id, userId: users.student.id } }),
            1,
          );
          rating = result.body;
        },
      );
      await t.test(
        'promedio público a dos decimales, conteo por usuario, extremos 1 y 5',
        async () => {
          assert.equal((await put(material.id, other, 1)).status, 201);
          assert.equal((await put(material.id, moderator, 2)).status, 201);
          assert.deepEqual((await summary(material.id)).body, {
            materialId: material.id,
            count: 3,
            average: 2.67,
          });
          await put(material.id, moderator, 3);
          assert.equal((await summary(material.id)).body.average, 3);
          assert.equal((await put(material.id, admin, 5)).status, 201);
          assert.equal((await summary(material.id)).body.count, 4);
        },
      );
      await t.test('prohíbe autocalificar a STUDENT/MODERATOR/ADMIN', async () => {
        for (const [user, token] of [
          [users.student, student],
          [users.moderator, moderator],
          [users.admin, admin],
        ]) {
          const mat = await newMaterial(user.id);
          const result = await put(mat.id, token);
          assert.equal(result.status, 403);
          assert.equal(result.body.code, 'SELF_RATING_FORBIDDEN');
          assert.equal(await q.rating.count({ where: { materialId: mat.id } }), 0);
        }
      });
      await t.test(
        'validación estricta de score, comentario, identidad libre, UUID y query',
        async () => {
          for (const score of [0, 6, -1, 1.5, '5', null, true]) {
            const result = await put(material.id, student, score);
            assert.equal(result.status, 400);
            assert.equal(result.body.field, 'score');
          }
          for (const body of [
            {},
            { score: 2, userId: users.other.id },
            { score: 2, comment: 3 },
            { score: 2, comment: 'a'.repeat(2001) },
            [],
            null,
          ])
            assert.equal(
              (await http(`/materials/${material.id}/ratings/me`, student, 'PUT', body)).status,
              400,
            );
          assert.equal((await put(material.id, student, 4, 'a'.repeat(2000))).status, 200);
          assert.equal((await put('bad', student)).status, 400);
          assert.equal((await summary('bad')).status, 400);
          for (const suffix of ['me', 'summary'])
            assert.equal(
              (
                await http(
                  `/materials/${material.id}/ratings/${suffix}?userId=${users.other.id}`,
                  student,
                )
              ).status,
              400,
            );
          const raw = await fetch(base + `/api/v1/quality/materials/${material.id}/ratings/me`, {
            method: 'PUT',
            headers: { Authorization: 'Bearer ' + student, 'Content-Type': 'application/json' },
            body: '{"score":',
          });
          assert.equal(raw.status, 400);
          // Gateway conserva su sobre general; Quality debe emitir su propio ErrorDto.
          const gatewayError = await raw.json();
          assert.equal(gatewayError.statusCode, 400);
          const direct = await fetch(
            (await qualityApp.getUrl()) + `/api/v1/quality/materials/${material.id}/ratings/me`,
            {
              method: 'PUT',
              headers: { Authorization: 'Bearer ' + student, 'Content-Type': 'application/json' },
              body: '{"score":',
            },
          );
          assert.equal(direct.status, 400);
          const error = await direct.json();
          assert.equal(error.code, 'VALIDATION_ERROR');
          assert.ok(error.requestId);
        },
      );
      await t.test(
        'GET y DELETE siempre propios; DELETE repetido 204 sin tocar ajenos',
        async () => {
          const mat = await newMaterial();
          await put(mat.id, student, 5);
          assert.equal((await own(mat.id, other)).status, 404);
          assert.equal((await del(mat.id, other)).status, 204);
          assert.equal((await own(mat.id, student)).status, 200);
          for (let i = 0; i < 2; i++) {
            const result = await del(mat.id, student);
            assert.equal(result.status, 204);
            assert.equal(result.body, null);
          }
          assert.deepEqual((await summary(mat.id)).body, {
            materialId: mat.id,
            count: 0,
            average: null,
          });
        },
      );
      await t.test('material inexistente o no publicado: PUT/GET/resumen 404', async () => {
        const ids = [randomUUID()];
        for (const status of ['PENDING_REVIEW', 'REJECTED', 'RETIRED'])
          ids.push((await newMaterial(users.author.id, status)).id);
        for (const id of ids) {
          assert.equal((await put(id, student)).status, 404);
          assert.equal((await own(id, student)).status, 404);
          assert.equal((await summary(id)).status, 404);
        }
      });
      await t.test(
        'ocultar conserva notas; no expone resumen ni nota propia; republicar restaura resumen',
        async () => {
          const before = await summary(material.id);
          const stored = await q.rating.findMany({ where: { materialId: material.id } });
          await m.material.update({ where: { id: material.id }, data: { status: 'RETIRED' } });
          assert.equal((await summary(material.id)).status, 404);
          assert.equal((await own(material.id, student)).status, 404);
          assert.equal((await put(material.id, student, 4, 'a'.repeat(2000))).status, 404);
          assert.deepEqual(await q.rating.findMany({ where: { materialId: material.id } }), stored);
          await m.material.update({ where: { id: material.id }, data: { status: 'PUBLISHED' } });
          assert.deepEqual((await summary(material.id)).body, before.body);
        },
      );
      await t.test('DELETE permite material oculto, eliminado o ausente', async () => {
        const mat = await newMaterial();
        await put(mat.id, student);
        await m.material.update({ where: { id: mat.id }, data: { status: 'REJECTED' } });
        assert.equal((await del(mat.id, student)).status, 204);
        const missing = randomUUID();
        await q.rating.create({
          data: { userId: users.student.id, materialId: missing, score: 2 },
        });
        assert.equal((await del(missing, student)).status, 204);
        assert.equal((await del(randomUUID(), student)).status, 204);
      });
      await t.test(
        'cinco PUT idénticos concurrentes: un 201, cuatro 200 y misma fila/fechas',
        async () => {
          const mat = await newMaterial();
          const results = await Promise.all(
            Array.from({ length: 5 }, () => put(mat.id, student, 3, 'Concurrente')),
          );
          assert.equal(results.filter((x) => x.status === 201).length, 1);
          assert.equal(results.filter((x) => x.status === 200).length, 4);
          for (const result of results) assert.deepEqual(result.body, results[0].body);
          await assert.rejects(
            q.rating.create({ data: { materialId: mat.id, userId: users.student.id, score: 4 } }),
            { code: 'P2002' },
          );
        },
      );
      await t.test(
        'PUT distintos concurrentes y DELETE serializan sin afectar a otro usuario',
        async () => {
          const mat = await newMaterial();
          await put(mat.id, other, 1);
          const results = await Promise.all([
            put(mat.id, student, 2),
            put(mat.id, student, 5),
            del(mat.id, student),
          ]);
          assert.ok(results.every((x) => [200, 201, 204].includes(x.status)));
          assert.ok(
            (await q.rating.count({ where: { materialId: mat.id, userId: users.student.id } })) <=
              1,
          );
          assert.equal((await own(mat.id, other)).body.score, 1);
          await put(mat.id, student, 4);
          assert.equal((await own(mat.id, student)).body.score, 4);
          assert.deepEqual((await summary(mat.id)).body, {
            materialId: mat.id,
            count: 2,
            average: 2.5,
          });
        },
      );
      await t.test('CHECK SQL rechaza 0 y 6 aunque se omita HTTP', async () => {
        for (const score of [0, 6])
          await assert.rejects(
            q.rating.create({ data: { userId: randomUUID(), materialId: material.id, score } }),
            /ratings_score_range/,
          );
      });
      await t.test(
        'cuenta inactiva y revocación se comprueban incluso en PUT idéntico',
        async () => {
          await a.user.update({ where: { id: users.student.id }, data: { active: false } });
          for (const result of [
            await own(material.id, student),
            await put(material.id, student, 4, 'a'.repeat(2000)),
            await del(material.id, student),
          ])
            assert.equal(result.status, 403);
          await a.user.update({
            where: { id: users.student.id },
            data: { active: true, tokenVersion: 1 },
          });
          assert.equal((await own(material.id, student)).status, 401);
          student = tokens.issue({ ...users.student, tokenVersion: 1 });
          assert.equal((await own(material.id, student)).status, 200);
          await a.user.update({ where: { id: users.admin.id }, data: { role: 'STUDENT' } });
          assert.equal((await own(material.id, admin)).status, 200);
        },
      );
      await t.test('Material inconsistente: 502 sin escritura', async () => {
        const { createServer } = require('node:http');
        const server = createServer((_req, res) => {
          res.setHeader('Content-Type', 'application/json');
          res.end(JSON.stringify({ id: material.id, status: 'PUBLISHED' }));
        });
        await new Promise((r) => server.listen(0, '127.0.0.1', r));
        const previous = process.env.QUALITY_RATINGS_MATERIAL_URL;
        process.env.QUALITY_RATINGS_MATERIAL_URL = `http://127.0.0.1:${server.address().port}`;
        try {
          const before = await q.rating.findMany();
          assert.equal((await put(material.id, student, 1)).status, 502);
          assert.equal((await summary(material.id)).status, 502);
          assert.deepEqual(await q.rating.findMany(), before);
        } finally {
          process.env.QUALITY_RATINGS_MATERIAL_URL = previous;
          await new Promise((r) => server.close(r));
        }
      });
      await t.test(
        'Material caído: PUT/lecturas 503, DELETE 204 sin consultar Material',
        async () => {
          await matApp.close();
          const before = await q.rating.count();
          assert.equal((await put(material.id, student)).status, 503);
          assert.equal((await own(material.id, student)).status, 503);
          assert.equal((await summary(material.id)).status, 503);
          assert.equal(await q.rating.count(), before);
          assert.equal((await del(material.id, student)).status, 204);
        },
      );
      await t.test('Auth caído: operaciones protegidas fallan cerrado', async () => {
        await authApp.close();
        for (const result of [
          await own(material.id, student),
          await put(material.id, student),
          await del(material.id, student),
        ])
          assert.equal(result.status, 503);
      });
      await t.test(
        'Swagger documenta cuatro operaciones, resumen público y deploy conserva registros',
        async () => {
          const spec = await (await fetch((await qualityApp.getUrl()) + '/api/docs-json')).json();
          const ownPath = spec.paths['/api/v1/quality/materials/{materialId}/ratings/me'];
          assert.ok(ownPath.put.responses['201']);
          assert.ok(ownPath.get.security);
          assert.ok(ownPath.delete.responses['204']);
          const publicPath =
            spec.paths['/api/v1/quality/materials/{materialId}/ratings/summary'].get;
          assert.ok(!publicPath.security || publicPath.security.length === 0);
          assert.equal(
            publicPath.responses['200'].content['application/json'].schema.properties.average
              .nullable,
            true,
          );
          const before = await q.rating.findMany();
          execFileSync(
            process.execPath,
            [require.resolve('prisma/build/index.js'), 'migrate', 'deploy'],
            {
              cwd: resolve(root, 'quality-service'),
              env: { ...process.env, DATABASE_URL: configs[0].url },
              stdio: 'pipe',
            },
          );
          assert.deepEqual(await q.rating.findMany(), before);
        },
      );
    } finally {
      for (const app of apps.reverse()) await app.close();
      for (const client of clients) {
        try {
          await client.$executeRawUnsafe(`DROP SCHEMA IF EXISTS "${schema}" CASCADE`);
        } finally {
          await client.$disconnect();
        }
      }
      rmSync(dir, { recursive: true, force: true });
      for (const k of Object.keys(process.env)) if (!(k in env)) delete process.env[k];
      Object.assign(process.env, env);
    }
  },
);
