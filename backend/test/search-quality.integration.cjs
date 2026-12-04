// PostgreSQL + HTTP reales. Esquemas desechables; no usa las tablas habituales del entorno.
require('reflect-metadata');
const { test } = require('node:test');
const { createServer } = require('node:http');
const { once } = require('node:events');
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
  'Search + Quality: ranking global, filtros, visibilidad y fallos',
  { timeout: 180000 },
  async (t) => {
    const env = { ...process.env },
      apps = [],
      clients = [];
    const schema = 'search_quality_test_' + randomUUID().replaceAll('-', '');
    const dir = mkdtempSync(join(tmpdir(), 'quality-ratings-'));
    const configs = ['QUALITY', 'AUTH', 'MATERIAL'].map((name) => {
      const raw = process.env[`SEARCH_QUALITY_TEST_${name}_DATABASE_URL`];
      assert.ok(
        raw,
        `Falta SEARCH_QUALITY_TEST_${name}_DATABASE_URL (usar conexión real, no marcadores)`,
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
    const ids = {
      university: randomUUID(),
      career: randomUUID(),
      subject: randomUUID(),
      professor: randomUUID(),
    };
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
          subjectId: ids.subject,
          universityId: ids.university,
          careerId: ids.career,
          professorId: ids.professor,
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
          load('material-service', 'presentation/materials/search-quality.controller')
            .SearchQualityController,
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
        load('material-service', 'setup-app').setupApp(app);
        app.use((req, _res, next) => {
          materialReads.push(req.url);
          next();
        });
      });
      process.env.QUALITY_RATINGS_MATERIAL_URL = await matApp.getUrl();
      process.env.QUALITY_REPUTATION_MATERIAL_URL = await matApp.getUrl();
      process.env.QUALITY_SEARCH_MATERIAL_URL = await matApp.getUrl();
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
      process.env.MATERIAL_SERVICE_URL = await matApp.getUrl();
      const catalog = createServer((req, res) => {
        assert.equal(req.url, '/api/v1/catalog/filter');
        res.setHeader('Content-Type', 'application/json');
        res.end(
          JSON.stringify([
            {
              id: ids.subject,
              name: 'Álgebra',
              code: 'MAT101',
              semester: 1,
              careerId: ids.career,
              career: {
                id: ids.career,
                name: 'Informática',
                universityId: ids.university,
                university: { id: ids.university, name: 'UCT' },
              },
              professors: [{ id: ids.professor, name: 'Docente' }],
            },
          ]),
        );
      });
      catalog.listen(0, '127.0.0.1');
      await once(catalog, 'listening');
      apps.push({
        close: async () => {
          catalog.closeAllConnections();
          await new Promise((resolve) => catalog.close(resolve));
        },
      });
      process.env.CATALOG_SERVICE_URL = `http://127.0.0.1:${catalog.address().port}`;
      const searchModule = await Test.createTestingModule({
        imports: [load('search-service', 'app.module').AppModule],
      }).compile();
      const searchApp = await start(searchModule, load('search-service', 'setup-app').setupApp);
      process.env.SEARCH_SERVICE_URL = await searchApp.getUrl();
      const gm = await Test.createTestingModule({
        imports: [load('api-gateway', 'app.module').AppModule],
      }).compile();
      const gateway = await start(gm, load('api-gateway', 'configure-routes').configureRoutes);
      base = await gateway.getUrl();

      const search = async (query = {}) => {
        const response = await fetch(
          base +
            '/api/v1/search?' +
            new URLSearchParams(Object.entries(query).map(([k, v]) => [k, String(v)])),
        );
        return { status: response.status, body: await response.json(), headers: response.headers };
      };
      const signalList = () => http('/search/signals');
      const descending = (list) => [...list].sort((a, b) => (a < b ? 1 : a > b ? -1 : 0));
      let high, unrated;
      await t.test('señales en bloque coinciden con resumen y reputación existentes', async () => {
        await m.material.update({ where: { id: material.id }, data: { title: 'Álgebra baja' } });
        high = await newMaterial(users.other.id);
        unrated = await newMaterial(users.admin.id);
        await m.material.update({
          where: { id: high.id },
          data: { title: 'Álgebra alta', createdAt: new Date('2000-01-01'), verified: true },
        });
        await m.material.update({
          where: { id: unrated.id },
          data: { title: 'Álgebra sin notas' },
        });
        assert.equal((await put(material.id, student, 2)).status, 201);
        assert.equal((await put(high.id, student, 5)).status, 201);
        const result = await signalList();
        assert.equal(result.status, 200, JSON.stringify(result.body));
        assert.equal(result.body.total, 3);
        for (const entry of result.body.items) {
          const rating = (await summary(entry.materialId)).body;
          const mat = await m.material.findUniqueOrThrow({ where: { id: entry.materialId } });
          const reputation = (await http(`/users/${mat.uploaderId}/reputation`)).body;
          assert.equal(entry.ratingAverage, rating.average);
          assert.equal(entry.ratingCount, rating.count);
          assert.equal(entry.authorReputation, reputation.score);
          assert.equal(entry.verified, mat.verified);
        }
      });
      const assertMetrics = async (result) => {
        assert.equal(result.status, 200, JSON.stringify(result.body));
        assert.ok(result.body.results.length > 0);
        for (const entry of result.body.results) {
          const rating = await summary(entry.id);
          const mat = await m.material.findUniqueOrThrow({ where: { id: entry.id } });
          const reputation = await http(`/users/${mat.uploaderId}/reputation`);
          assert.equal(rating.status, 200);
          assert.equal(reputation.status, 200);
          assert.equal(entry.ratingCount, rating.body.count);
          assert.equal(entry.ratingAverage, rating.body.average);
          assert.equal(entry.authorReputation, reputation.body.score);
          assert.equal(entry.updatedAt, mat.updatedAt.toISOString());
          assert.equal(entry.verified, mat.verified);
        }
      };
      const assertNoMetrics = (result) => {
        assert.equal(result.status, 200, JSON.stringify(result.body));
        assert.ok(result.body.results.length > 0);
        for (const entry of result.body.results)
          for (const field of ['ratingCount', 'ratingAverage', 'authorReputation'])
            assert.ok(!Object.hasOwn(entry, field), field);
      };
      await t.test('Gateway entrega métricas reales en todos los órdenes y páginas', async () => {
        await assertMetrics(await search());
        for (const sortBy of ['createdAt', 'title', 'year', 'rating', 'verified', 'reputation'])
          for (const order of ['asc', 'desc'])
            for (const page of [1, 2, 3])
              await assertMetrics(await search({ q: 'algebra', sortBy, order, page, pageSize: 1 }));
      });
      await t.test(
        'ordena globalmente más de una página Material, no sólo la página de salida',
        async () => {
          await m.material.createMany({
            data: Array.from({ length: 102 }, () => ({
              id: randomUUID(),
              uploaderId: users.admin.id,
              subjectId: ids.subject,
              careerId: ids.career,
              universityId: ids.university,
              professorId: ids.professor,
              materialTypeId: material.materialTypeId,
              title: 'Relleno',
              academicYear: 2024,
              status: 'PUBLISHED',
              externalLink: 'https://example.invalid',
            })),
          });
          materialReads.length = 0;
          const result = await search({ sortBy: 'rating', pageSize: 1 });
          assert.equal(result.status, 200, JSON.stringify(result.body));
          assert.equal(result.body.total, 105);
          assert.equal(result.body.results[0].id, high.id);
          assert.equal(
            materialReads.filter((path) => path.startsWith('/api/v1/materials?')).length,
            2,
          );
          assert.equal(
            materialReads.filter((path) => path === '/api/v1/materials/quality-signals').length,
            2,
          );
        },
      );
      await t.test(
        'asc/desc, nulos al final y desempate ID DESC en los tres criterios',
        async () => {
          const cases = [
            ['rating', 'desc', [high.id, material.id, unrated.id]],
            ['rating', 'asc', [material.id, high.id, unrated.id]],
            ['verified', 'desc', [high.id, ...descending([material.id, unrated.id])]],
            ['verified', 'asc', [...descending([material.id, unrated.id]), high.id]],
            ['reputation', 'desc', [high.id, material.id, unrated.id]],
            ['reputation', 'asc', [unrated.id, material.id, high.id]],
          ];
          for (const [sortBy, order, expected] of cases) {
            const result = await search({ q: 'ALGEBRA', sortBy, order });
            assert.equal(result.status, 200, JSON.stringify(result.body));
            assert.deepEqual(
              result.body.results.map((x) => x.id),
              expected,
            );
          }
        },
      );
      await t.test(
        'filtros jerárquicos/texto/año/tipo se conservan y paginan sin duplicados',
        async () => {
          const query = {
            q: ' álgebra ',
            universityId: ids.university,
            careerId: ids.career,
            subjectId: ids.subject,
            professorId: ids.professor,
            year: 2026,
            type: 'LINK',
            sortBy: 'rating',
            pageSize: 1,
          };
          const all = [];
          for (const page of [1, 2, 3, 4]) {
            const result = await search({ ...query, page });
            assert.equal(result.status, 200, JSON.stringify(result.body));
            assert.equal(result.body.total, 3);
            all.push(...result.body.results.map((x) => x.id));
            if (page === 4) {
              assert.deepEqual(result.body.results, []);
              assert.deepEqual(result.body.context, []);
            }
          }
          assert.deepEqual(all, [high.id, material.id, unrated.id]);
          assert.equal(new Set(all).size, 3);
          assert.equal((await search({ sortBy: 'rating', careerId: ids.career })).status, 400);
          assert.equal((await search({ ...query, professorId: randomUUID() })).body.total, 0);
        },
      );
      await t.test(
        'reputación usa todos los publicados del autor fuera del filtro Search',
        async () => {
          const outside = await newMaterial(users.author.id);
          await m.material.update({
            where: { id: outside.id },
            data: { title: 'Otro tema', academicYear: 2024, verified: true },
          });
          await put(outside.id, student, 5);
          const result = (await signalList()).body.items.find((x) => x.materialId === material.id);
          assert.equal(result.authorReputation, 60);
          const list = await search({ q: 'algebra', sortBy: 'reputation' });
          assert.deepEqual(
            list.body.results.map((x) => x.id),
            [high.id, material.id, unrated.id],
          );
          await assertMetrics(list);
          await assertMetrics(await search({ q: 'algebra' }));
          await m.material.delete({ where: { id: outside.id } });
        },
      );
      await t.test(
        'cambiar/eliminar notas y revocar verificación modifica el orden siguiente',
        async () => {
          await put(high.id, student, 1);
          assert.equal(
            (await search({ q: 'algebra', sortBy: 'rating' })).body.results[0].id,
            material.id,
          );
          await assertMetrics(await search({ q: 'algebra' }));
          await del(high.id, student);
          await assertMetrics(await search({ q: 'algebra', sortBy: 'rating' }));
          assert.equal(
            (await signalList()).body.items.find((x) => x.materialId === high.id).ratingAverage,
            null,
          );
          await m.material.update({
            where: { id: high.id },
            data: { verified: false, revision: { increment: 1 } },
          });
          assert.deepEqual(
            (await search({ q: 'algebra', sortBy: 'verified' })).body.results.map((x) => x.id),
            descending([high.id, material.id, unrated.id]),
          );
          await put(high.id, student, 5);
        },
      );
      await t.test(
        'PENDING_REVIEW, REJECTED y RETIRED no aparecen en ninguno de los órdenes',
        async () => {
          for (const status of ['PENDING_REVIEW', 'REJECTED', 'RETIRED']) {
            await m.material.update({
              where: { id: high.id },
              data: { status, verified: true, revision: { increment: 1 } },
            });
            for (const sortBy of [
              'createdAt',
              'title',
              'year',
              'rating',
              'verified',
              'reputation',
            ]) {
              const result = await search({ q: 'algebra', sortBy });
              assert.equal(result.status, 200, JSON.stringify(result.body));
              assert.equal(result.body.total, 2);
              assert.ok(!result.body.results.some((x) => x.id === high.id));
            }
          }
          await m.material.update({
            where: { id: high.id },
            data: { status: 'PUBLISHED', verified: false, revision: { increment: 1 } },
          });
          assert.equal((await search({ q: 'algebra', sortBy: 'rating' })).body.total, 3);
        },
      );
      await t.test(
        'payload/error Quality inválido no produce ranking parcial ni fallback',
        async () => {
          const original = process.env.QUALITY_SERVICE_URL;
          const valid = (await signalList()).body;
          for (const mode of ['json', 'duplicate', 'hidden', 'total', '502', '503']) {
            const server = createServer((_req, res) => {
              res.writeHead(mode === '502' ? 502 : mode === '503' ? 503 : 200, {
                'Content-Type': 'application/json',
              });
              if (mode === 'json') {
                res.end('{bad');
                return;
              }
              const body = structuredClone(valid);
              if (mode === 'duplicate') {
                body.items.push(body.items[0]);
                body.total++;
              }
              if (mode === 'hidden') body.items[0].status = 'RETIRED';
              if (mode === 'total') body.total++;
              res.end(JSON.stringify(body));
            });
            server.listen(0, '127.0.0.1');
            await once(server, 'listening');
            try {
              process.env.QUALITY_SERVICE_URL = `http://127.0.0.1:${server.address().port}`;
              const result = await search({ q: 'algebra', sortBy: 'rating' });
              assert.equal(result.status, mode === '503' ? 503 : 502);
              assert.ok(!('results' in result.body));
              assertNoMetrics(await search({ q: 'algebra' }));
            } finally {
              process.env.QUALITY_SERVICE_URL = original;
              server.closeAllConnections();
              await new Promise((resolve) => server.close(resolve));
            }
          }
        },
      );
      await t.test(
        'Quality lento vía Gateway: éxito tras 5 s y timeout 503 en cabeceras/cuerpo',
        async () => {
          const original = process.env.QUALITY_SERVICE_URL;
          const valid = (await signalList()).body;
          for (const mode of ['slow-success', 'timeout-headers', 'timeout-body']) {
            let received = false;
            let headersSent = false;
            const timers = new Set();
            const server = createServer((_req, res) => {
              received = true;
              if (mode === 'timeout-headers') return;
              if (mode === 'timeout-body') {
                res.writeHead(200, { 'Content-Type': 'application/json' });
                res.flushHeaders();
                headersSent = true;
                res.write('{');
                return;
              }
              const timer = setTimeout(() => {
                timers.delete(timer);
                res.writeHead(200, { 'Content-Type': 'application/json' });
                res.end(JSON.stringify(valid));
              }, 5500);
              timers.add(timer);
            });
            server.listen(0, '127.0.0.1');
            await once(server, 'listening');
            try {
              process.env.QUALITY_SERVICE_URL = `http://127.0.0.1:${server.address().port}`;
              const started = performance.now();
              // search() usa base del Gateway real, no el puerto de Search.
              const result = await search({ q: 'algebra', sortBy: 'rating' });
              const elapsed = performance.now() - started;
              assert.ok(received);
              assert.equal(
                result.status,
                mode === 'slow-success' ? 200 : 503,
                JSON.stringify(result.body),
              );
              assert.ok(elapsed >= (mode === 'slow-success' ? 5400 : 9500));
              if (mode === 'slow-success') assert.ok(result.body.results.length > 0);
              else assert.ok(!('results' in result.body));
              if (mode === 'timeout-body') assert.ok(headersSent);
              const classicStarted = performance.now();
              assertNoMetrics(await search({ q: 'algebra' }));
              const classicElapsed = performance.now() - classicStarted;
              assert.ok(classicElapsed >= 1400 && classicElapsed < 5000, String(classicElapsed));
            } finally {
              if (original === undefined) delete process.env.QUALITY_SERVICE_URL;
              else process.env.QUALITY_SERVICE_URL = original;
              for (const timer of timers) clearTimeout(timer);
              server.closeAllConnections();
              await new Promise((resolve) => server.close(resolve));
            }
          }
        },
      );
      await t.test('Swagger conserva filtros y documenta seis opciones', async () => {
        const spec = await (await fetch((await searchApp.getUrl()) + '/api/docs-json')).json();
        const op = spec.paths['/api/v1/search'].get;
        const sort = op.parameters.find((x) => x.name === 'sortBy');
        assert.deepEqual(sort.schema.enum, [
          'createdAt',
          'title',
          'year',
          'rating',
          'verified',
          'reputation',
        ]);
        const contract = require('../../docs/api/search-quality.openapi.json');
        const qualitySpec = await (
          await fetch((await qualityApp.getUrl()) + '/api/docs-json')
        ).json();
        assert.deepEqual(
          qualitySpec.paths['/api/v1/quality/search/signals'].get.responses['200'].content[
            'application/json'
          ].schema,
          contract.paths['/api/v1/quality/search/signals'].get.responses['200'].content[
            'application/json'
          ].schema,
        );
        assert.deepEqual(op.parameters, contract.paths['/api/v1/search'].get.parameters);
        for (const snapshot of [contract, require('../../docs/api/apuntesuct.openapi.json')])
          assert.deepEqual(
            spec.components.schemas.SearchResultDto,
            snapshot.components.schemas.SearchResultDto ??
              snapshot.components.schemas.SearchService_SearchResultDto,
          );
        assert.equal(
          (await search({ q: 'algebra', sortBy: 'rating' })).headers.get('cache-control'),
          'no-store',
        );
      });
      await t.test(
        'Quality caído: nuevos órdenes 503; Sprint 2 y consultas vacías funcionan',
        async () => {
          await qualityApp.close();
          for (const sortBy of ['rating', 'verified', 'reputation'])
            assert.equal((await search({ q: 'algebra', sortBy })).status, 503);
          for (const sortBy of ['createdAt', 'title', 'year'])
            assertNoMetrics(await search({ q: 'algebra', sortBy }));
          assertNoMetrics(await search());
          const empty = await search({ q: 'sin coincidencias', sortBy: 'rating' });
          assert.equal(empty.status, 200);
          assert.equal(empty.body.total, 0);
        },
      );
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
