// Ejecutar con npm run test:migration:catalog. Requiere Docker y postgres:17-alpine.
// Usa un contenedor desechable sin puertos ni volúmenes del entorno.
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { readFileSync, readdirSync } = require('node:fs');
const { join } = require('node:path');
const { randomUUID } = require('node:crypto');

const container = `catalog-migration-test-${randomUUID()}`;
const migrations = join(__dirname, '../prisma/migrations');
const catalog = '20261202093000_populate_real_catalog';
const professors = '20261202130000_populate_real_professors';
const readMigration = (name) =>
  readFileSync(join(migrations, name, 'migration.sql'), 'utf8');
const baseline = readdirSync(migrations)
  .filter((name) => name < catalog)
  .sort()
  .map(readMigration)
  .join('\n');
const docker = (args, input) =>
  execFileSync('docker', args, {
    input,
    encoding: 'utf8',
    stdio: ['pipe', 'pipe', 'pipe'],
    timeout: 60000,
  });
const sql = (db, input) =>
  docker(
    [
      'exec',
      '-i',
      container,
      'psql',
      '-X',
      '-qAt',
      '-v',
      'ON_ERROR_STOP=1',
      '-h',
      '127.0.0.1',
      '-U',
      'postgres',
      '-d',
      db,
    ],
    input,
  ).trim();
const rows = (db, query) =>
  JSON.parse(
    sql(db, `SELECT coalesce(json_agg(r), '[]'::json) FROM (${query}) r;`),
  );

before(async () => {
  docker([
    'run',
    '--rm',
    '-d',
    '--name',
    container,
    '-e',
    'POSTGRES_HOST_AUTH_METHOD=trust',
    'postgres:17-alpine',
  ]);
  for (let attempt = 0; attempt < 60; attempt++) {
    try {
      sql('postgres', 'SELECT 1;');
      return;
    } catch {
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
  }
  throw new Error('PostgreSQL de prueba no inició');
});
after(() => docker(['rm', '-f', container]));

const scenarios = [
  { name: 'base limpia' },
  {
    name: 'INFO1171 con nombre previo',
    subjectName: 'Nombre anterior',
    subjectActive: true,
  },
  {
    name: 'INFO1171 inactiva',
    subjectName: 'Taller de Integración II',
    subjectActive: false,
  },
  {
    name: 'INFO1171 renombrada e inactiva',
    subjectName: 'Nombre anterior',
    subjectActive: false,
  },
  {
    name: 'universidad inactiva',
    subjectName: 'Nombre anterior',
    subjectActive: true,
    universityActive: false,
  },
  {
    name: 'carrera inactiva',
    subjectName: 'Nombre anterior',
    subjectActive: true,
    careerActive: false,
  },
];

for (const [index, scenario] of scenarios.entries()) {
  test(`actualización del catálogo: ${scenario.name}`, () => {
    const db = `scenario_${index}`;
    sql('postgres', `CREATE DATABASE ${db};`);
    sql(db, baseline);
    if (scenario.subjectName) {
      sql(
        db,
        `
        INSERT INTO universities VALUES ('legacy-u', 'Universidad previa', 'UCT',
          ${scenario.universityActive ?? true}, '2020-01-01', '2020-01-02');
        INSERT INTO careers VALUES ('legacy-c', 'legacy-u', 'Carrera previa', 'ICI',
          ${scenario.careerActive ?? true}, '2020-01-01', '2020-01-02');
        INSERT INTO subjects (id, career_id, code, name, description, active, semester, created_at, updated_at)
          VALUES ('legacy-s', 'legacy-c', 'INFO1171', '${scenario.subjectName}',
            'Descripción previa', ${scenario.subjectActive}, 8, '2020-01-01', '2020-01-02');
        INSERT INTO professors VALUES ('legacy-p', 'Docente previo', 'ilincolao@uct.cl',
          false, '2020-01-01', '2020-01-02');
        INSERT INTO subjects (id, career_id, code, name, updated_at)
          VALUES ('legacy-extra', 'legacy-c', 'LEGACY', 'Asignatura previa', '2020-01-02');
        INSERT INTO "_ProfessorToSubject" VALUES ('legacy-p', 'legacy-extra');
        INSERT INTO resources (id, subject_id, professor_id, title, file_url, year, type, updated_at)
          VALUES ('legacy-r', 'legacy-s', 'legacy-p', 'Recurso previo', '/previo.pdf', 2020, 'GUIDE', '2020-01-02');
      `,
      );
    }
    const tables = [
      'universities',
      'careers',
      'subjects',
      'professors',
      'resources',
      '_ProfessorToSubject',
    ];
    const previous = tables.map((table) =>
      rows(db, `SELECT * FROM "${table}"`),
    );
    sql(db, readMigration(catalog));
    sql(db, readMigration(professors));
    for (const [i, table] of tables.entries()) {
      const current = rows(db, `SELECT * FROM "${table}"`);
      for (const row of previous[i]) {
        assert.ok(
          current.some(
            (value) => JSON.stringify(value) === JSON.stringify(row),
          ),
          `Se modificó o eliminó una fila previa de ${table}`,
        );
      }
    }
    const associations = rows(
      db,
      `
      SELECT u.code AS university, c.code AS career, s.code AS subject, p.email
      FROM "_ProfessorToSubject" ps
      JOIN professors p ON p.id = ps."A"
      JOIN subjects s ON s.id = ps."B"
      JOIN careers c ON c.id = s.career_id
      JOIN universities u ON u.id = c.university_id
    `,
    );
    assert.equal(associations.length, scenario.subjectName ? 39 : 38);
    assert.ok(
      associations.some(
        (row) =>
          row.university === 'UCT' &&
          row.career === 'ICI' &&
          row.subject === 'INFO1171' &&
          row.email === 'ilincolao@uct.cl',
      ),
    );
    assert.ok(
      associations.some(
        (row) =>
          row.university === 'UFRO' &&
          row.career === 'ICI' &&
          row.subject === 'LOCAL-S05-05' &&
          row.email === 'ccares@ufro.cl',
      ),
    );
    assert.equal(
      associations.filter((row) => row.email === 'ccares@ufro.cl').length,
      1,
    );
    const snapshot = () =>
      tables.map((table) => rows(db, `SELECT * FROM "${table}" ORDER BY 1, 2`));
    const loaded = snapshot();
    sql(db, readMigration(catalog));
    sql(db, readMigration(professors));
    assert.deepEqual(
      snapshot(),
      loaded,
      'Reaplicar las cargas debe ser idempotente',
    );
  });
}

test('una clave ausente todavía aborta la carga sin insertar profesores', () => {
  const db = 'missing_key';
  sql('postgres', `CREATE DATABASE ${db};`);
  sql(db, baseline);
  sql(db, readMigration(catalog));
  sql(db, "DELETE FROM subjects WHERE code = 'INFO1171';");
  assert.throws(() => sql(db, readMigration(professors)), /UCT\/ICI\/INFO1171/);
  assert.equal(sql(db, 'SELECT count(*) FROM professors;'), '0');
  assert.equal(sql(db, 'SELECT count(*) FROM "_ProfessorToSubject";'), '0');
});
