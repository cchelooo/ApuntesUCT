const { test } = require('node:test');
const assert = require('node:assert/strict');
const { summarizeTap, redact, passed } = require('./support.cjs');
test('no acepta TAP incompleto ni omisiones como regresión completa', () => {
  const counts = summarizeTap('# tests 6\n# pass 2\n# fail 1\n# cancelled 1\n# skipped 1\n# todo 1\n');
  assert.deepEqual(counts, { total:6, passed:2, failed:2, skipped:2 });
  assert.throws(() => summarizeTap('ok 1 - fake'), /Falta resumen/);
  assert.equal(passed(0, counts), false);
  for (const counts of [{total:0,failed:0,skipped:0},{total:3,failed:0,skipped:1}]) assert.equal(passed(0, counts),false);
  assert.equal(passed(1),false); assert.equal(passed(0,undefined,true),false);
  assert.equal(passed(0,{total:3,failed:0,skipped:0}),true);
});
test('elimina conexiones, JWT, claves y secretos explícitos de la evidencia', () => {
  const text='postgresql://user:pass@localhost/db eyJhbGci.eyJzdWI.signature -----BEGIN PRIVATE KEY-----\nsecret\n-----END PRIVATE KEY----- minio-secret';
  assert.doesNotMatch(redact(text,['minio-secret']), /user:pass|eyJ|BEGIN|secret/);
});
