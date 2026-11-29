import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
for (const service of ['auth', 'catalog', 'material', 'quality']) {
  test(`${service}: deploy de producción y fallo impide arrancar`, () => {
    const pkg = JSON.parse(readFileSync(resolve(root, `backend/${service}-service/package.json`)));
    assert.equal(pkg.scripts['prisma:deploy'], 'prisma migrate deploy');
    const dir = mkdtempSync(resolve(tmpdir(), 'entrypoint-'));
    try {
      writeFileSync(resolve(dir, 'npm'), '#!/bin/sh\nprintf "npm:%s\\n" "$*"\nexit 42\n', { mode: 0o700 });
      writeFileSync(resolve(dir, 'node'), '#!/bin/sh\necho APP_STARTED\n', { mode: 0o700 });
      const result = spawnSync('/bin/sh', [resolve(root, 'deploy/kubero/backend-entrypoint.sh')], {
        env: { PATH: dir, SERVICE_NAME: `${service}-service`, NODE_ENV: 'production' }, encoding: 'utf8',
      });
      assert.equal(result.status, 42);
      assert.equal(result.stdout.trim(), 'npm:run prisma:deploy');
      assert.equal(result.stderr, '');
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
}
