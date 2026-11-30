// Disposable integration drill: never accepts a production URL or project name.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomUUID, createHash } from 'node:crypto';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const work = mkdtempSync(resolve(root, '.recovery-'));
const project = `apuntes-recovery-${randomUUID().slice(0, 8)}`;
const services = ['auth', 'catalog', 'material', 'quality'];
const password = randomUUID();
const config = { services: {}, volumes: {} };
for (const side of ['source', 'restore']) {
  for (const service of services) {
    const name = `${side}-${service}`;
    config.volumes[name] = {};

    config.services[name] = {
      image: 'postgres:17-alpine',
      environment: {
        POSTGRES_USER: 'drill',
        POSTGRES_PASSWORD: password,
        POSTGRES_DB: `${service}_db`
      },
      volumes: [`${name}:/var/lib/postgresql/data`],
      healthcheck: {
        test: [
          'CMD-SHELL',
          `pg_isready -h 127.0.0.1 -p 5432 -U drill -d ${service}_db`
        ],
        interval: '1s',
        timeout: '3s',
        retries: 60
      },
    };
  }
  const name = `${side}-minio`;
  config.volumes[name] = {};
  config.services[name] = {
    image: 'apuntesuct/kubero-minio:local',
    environment: { MINIO_ROOT_USER: 'drill-user', MINIO_ROOT_PASSWORD: password },
    command: ['server', '/data'], volumes: [`${name}:/data`],
  };
  config.services[`${side}-archive`] = {
    image: 'postgres:17-alpine', user: '0', profiles: ['tools'],
    volumes: [`${name}:/data${side === 'source' ? ':ro' : ''}`],
    entrypoint: ['tar'],
  };
  for (const service of services) {
    config.services[`${side}-migrate-${service}`] = {
      image: `apuntesuct/kubero-${service}-service:local`, profiles: ['tools'],
      environment: { DATABASE_URL: `postgresql://drill:${password}@${side}-${service}:5432/${service}_db`, NODE_ENV: 'production' },
      volumes: [`${root}/backend/${service}-service/prisma:/app/backend/${service}-service/prisma:ro`],
      entrypoint: ['npm'], command: ['run', 'prisma:deploy'],
    };
  }
  config.services[`${side}-s3`] = {
    image: 'apuntesuct/kubero-material-service:local', profiles: ['tools'],
    environment: { ENDPOINT: `${side}-minio`, PASSWORD: password },
    entrypoint: ['node'], command: ['-'],
  };
}
const file = resolve(work, 'compose.json');
writeFileSync(file, JSON.stringify(config), { mode: 0o600 });
const env = { ...process.env };
for (const key of Object.keys(env)) if (key.startsWith('COMPOSE_')) delete env[key];
function dc(args, input) {
  const result = spawnSync('docker', ['compose', '--env-file', '/dev/null', '-p', project, '-f', file, ...args],
    { env, input, maxBuffer: 64 * 1024 * 1024, timeout: 180_000 });
  if (result.error || result.status !== 0) {
    throw new Error(`${args.join(' ')}: ${result.error?.message ?? result.stderr?.toString().replaceAll(password, '[redacted]')}`);
  }
  return result.stdout;
}
function sql(side, service, query) {
  return dc(['exec', '-T', `${side}-${service}`, 'psql', '-X', '-v', 'ON_ERROR_STOP=1', '-U', 'drill', '-d', `${service}_db`, '-At'], query).toString().trim();
}
function migrations(side) {
  for (const service of services) {
    dc(['run', '--rm', '-T', `${side}-migrate-${service}`]);
    dc(['run', '--rm', '-T', `${side}-migrate-${service}`, 'exec', '--', 'prisma', 'migrate', 'status']);
    const rows = sql(side, service, 'SELECT migration_name FROM _prisma_migrations WHERE finished_at IS NOT NULL AND rolled_back_at IS NULL ORDER BY migration_name;').split('\n');
    const expected = readdirSync(resolve(root, `backend/${service}-service/prisma/migrations`), { withFileTypes: true }).filter(e => e.isDirectory()).map(e => e.name).sort();
    assert.deepEqual(rows, expected, `${side}/${service}: migration history`);
  }
}
function snapshot(side, service) {
  const tables = sql(side, service, "SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename;").split('\n');
  return tables.map(table => [table, sql(side, service, `SELECT COALESCE(jsonb_agg(r ORDER BY r::text), '[]'::jsonb) FROM (SELECT to_jsonb(t) AS r FROM "${table}" t) s;`)]);
}
const payload = Buffer.from('ApuntesUCT #468: archivo de prueba\n').toString('base64');
function s3(side, create = false) {
  return dc(['run', '--rm', '-T', `${side}-s3`], `
const { Client } = require('minio');
const { createHash } = require('node:crypto');
const client = new Client({endPoint:process.env.ENDPOINT, port:9000, useSSL:false, accessKey:'drill-user', secretKey:process.env.PASSWORD});
(async()=>{
  for(let i=0;i<60;i++) { try { await client.listBuckets(); break; } catch(e) { if(i===59) throw e; await new Promise(r=>setTimeout(r,1000)); } }
  if (${create}) { await client.makeBucket('materials'); await client.putObject('materials','drill/nested.txt',Buffer.from('${payload}','base64')); }
  const stream = await client.getObject('materials','drill/nested.txt');
  const hash = createHash('sha256'); for await (const chunk of stream) hash.update(chunk);
  process.stdout.write(hash.digest('hex'));
})().catch(e=>{console.error(e.message);process.exitCode=1;});
`).toString().trim();
}
const id = '00000000-0000-4000-8000-000000000468';
try {
  console.log(`Proyecto aislado: ${project}`);
  dc(['up', '-d', '--wait', '--wait-timeout', '90', ...services.map(s => `source-${s}`), 'source-minio']);
  migrations('source');
  console.log('PASS: migrate deploy y status en las cuatro bases vacías');
  sql('source', 'auth', `INSERT INTO users (id,name,email,password_hash,updated_at) VALUES ('${id}','Drill','drill@alu.uct.cl','not-a-real-password',now());`);
  sql('source', 'catalog', `INSERT INTO universities (id,name,code,updated_at) VALUES ('${id}','Drill','DRILL',now());`);
  sql('source', 'material', `INSERT INTO material_types (id,name) VALUES ('${id}','Drill');
    INSERT INTO materials (id,uploader_id,subject_id,material_type_id,title,academic_year,updated_at) VALUES ('${id}','${id}','drill','${id}','Drill',2026,now());
    INSERT INTO material_versions (id,material_id,version_number,storage_key,original_filename,mime_type,file_size,checksum,created_by) VALUES ('${id}','${id}',1,'drill/nested.txt','nested.txt','text/plain',${Buffer.from(payload, 'base64').length},'${createHash('sha256').update(Buffer.from(payload, 'base64')).digest('hex')}','${id}');`);
  sql('source', 'quality', `INSERT INTO favorites (id,material_id,user_id) VALUES ('${id}','${id}','${id}');`);
  const objectHash = s3('source', true);
  const expected = Object.fromEntries(services.map(s => [s, snapshot('source', s)]));
  migrations('source');
  for (const s of services) assert.deepEqual(snapshot('source', s), expected[s]);
  console.log('PASS: segundo deploy conserva datos e historial');
  dc(['up', '-d', '--force-recreate', '--wait', '--wait-timeout', '90', ...services.map(s => `source-${s}`), 'source-minio']);
  for (const s of services) assert.deepEqual(snapshot('source', s), expected[s]);
  assert.equal(s3('source'), objectHash);
  console.log('PASS: recreación conserva cuatro bases y bytes de MinIO');
  // No application writers run in this project. Stop MinIO for a cold volume copy.
  for (const s of services) writeFileSync(resolve(work, `${s}.dump`), dc(['exec', '-T', `source-${s}`, 'pg_dump', '-U', 'drill', '-d', `${s}_db`, '-Fc', '--no-owner', '--no-acl']), { mode: 0o600 });
  dc(['stop', 'source-minio']);
  writeFileSync(resolve(work, 'minio.tar'), dc(['run', '--rm', '-T', 'source-archive', '-C', '/data', '-cf', '-', '.']), { mode: 0o600 });
  dc(['up', '-d', '--wait', '--wait-timeout', '90', ...services.map(s => `restore-${s}`)]);
  for (const s of services) dc(['exec', '-T', `restore-${s}`, 'pg_restore', '-U', 'drill', '-d', `${s}_db`, '--exit-on-error', '--single-transaction', '--no-owner', '--no-acl'], readFileSync(resolve(work, `${s}.dump`)));
  dc(['run', '--rm', '-T', 'restore-archive', '-C', '/data', '-xf', '-'], readFileSync(resolve(work, 'minio.tar')));
  dc(['up', '-d', 'restore-minio']);
  for (const s of services) assert.deepEqual(snapshot('restore', s), expected[s]);
  assert.equal(s3('restore'), objectHash);
  migrations('restore');
  console.log('PASS: restauración en volúmenes nuevos, datos/historial idénticos, SHA-256 de archivo y migrate status');
} finally {
  // Only the random project generated above can be removed. Never production.
  try { dc(['down', '--volumes', '--remove-orphans']); }
  finally { rmSync(work, { recursive: true, force: true }); }
}
