function summarizeTap(text) {
  const read = (key) => {
    const match = text.match(new RegExp('^# ' + key + ' (\\d+)\\s*$', 'm'));
    if (!match) throw new Error('Falta resumen TAP: ' + key);
    return Number(match[1]);
  };
  return { total: read('tests'), passed: read('pass'), failed: read('fail') + read('cancelled'), skipped: read('skipped') + read('todo') };
}
function redact(text, secrets = []) {
  let result = String(text);
  for (const secret of secrets.filter(Boolean).sort((a,b) => b.length-a.length)) result = result.split(secret).join('[REDACTED]');
  return result.replace(/postgres(?:ql)?:\/\/[^\s"'`]+/g, '[DATABASE_URL]')
    .replace(/-----BEGIN [^-]+-----[\s\S]*?-----END [^-]+-----/g, '[KEY]')
    .replace(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g, '[JWT]');
}
function passed(exitCode, tests, timedOut = false) {
  return !timedOut && exitCode === 0 && (!tests || (tests.total > 0 && tests.failed === 0 && tests.skipped === 0));
}
module.exports = { summarizeTap, redact, passed };
