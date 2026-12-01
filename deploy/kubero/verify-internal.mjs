#!/usr/bin/env node
// Se ejecuta dentro de un pod (Gateway, Material, Search o Quality) y usa las
// variables de entorno reales del servicio para comprobar DNS interno y salud.
// No importa archivos locales: admite `node --input-type=module - < archivo`.

const timeoutMs = Number(process.env.VERIFY_TIMEOUT_MS ?? 15000);
if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
  throw new Error('VERIFY_TIMEOUT_MS debe ser un número positivo');
}

const checks = [];
const seen = new Set();

function origin(raw, label, { requireHttps = false } = {}) {
  let url;
  try {
    url = new URL(raw);
  } catch {
    throw new Error(`${label}: URL inválida: ${raw}`);
  }
  if (url.username || url.password) {
    throw new Error(`${label}: no incluyas credenciales en la URL`);
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    throw new Error(`${label}: protocolo no soportado: ${url.protocol}`);
  }
  if (requireHttps && url.protocol !== 'https:') {
    throw new Error(`${label}: se requiere HTTPS para el proxy interno`);
  }
  if (url.search || url.hash) {
    throw new Error(`${label}: la URL base no debe incluir query ni fragmento`);
  }
  return url.origin;
}

function add(label, base, path, validate) {
  const key = `${label}|${base}|${path}`;
  if (seen.has(key)) return;
  seen.add(key);
  checks.push({ label, url: new URL(path, base).href, validate });
}

function addJson(label, base, path, predicate) {
  add(label, base, path, async (response) => {
    const body = await response.text();
    let parsed;
    try {
      parsed = JSON.parse(body);
    } catch {
      return `respuesta no JSON: ${body.slice(0, 160)}`;
    }
    return predicate(parsed) ? null : `cuerpo inesperado: ${body.slice(0, 160)}`;
  });
}

function addText(label, base, path, predicate) {
  add(label, base, path, async (response) => {
    const body = await response.text();
    return predicate(body) ? null : `cuerpo inesperado: ${body.slice(0, 160)}`;
  });
}

const service = (name) => (body) =>
  body.status === 'ok' && body.service === name;

if (process.env.AUTH_SERVICE_URL) {
  addJson(
    'Auth',
    origin(process.env.AUTH_SERVICE_URL, 'AUTH_SERVICE_URL'),
    '/api/v1/health',
    (body) => service('auth-service')(body) && body.database === 'connected',
  );
}
if (process.env.CATALOG_SERVICE_URL) {
  addJson(
    'Catalog',
    origin(process.env.CATALOG_SERVICE_URL, 'CATALOG_SERVICE_URL'),
    '/health',
    service('catalog-service'),
  );
}
if (process.env.MATERIAL_SERVICE_URL) {
  addJson(
    'Material',
    origin(process.env.MATERIAL_SERVICE_URL, 'MATERIAL_SERVICE_URL'),
    '/api/v1/health',
    service('material-service'),
  );
}
if (process.env.SEARCH_SERVICE_URL) {
  addJson(
    'Search',
    origin(process.env.SEARCH_SERVICE_URL, 'SEARCH_SERVICE_URL'),
    '/api/v1/health',
    (body) => body.status === 'ok',
  );
}
if (process.env.QUALITY_SERVICE_URL) {
  addJson(
    'Quality',
    origin(process.env.QUALITY_SERVICE_URL, 'QUALITY_SERVICE_URL'),
    '/health',
    (body) => service('quality-service')(body) && body.database === 'up',
  );
}

const authTlsVariables = [
  'AUTH_INTERNAL_URL',
  'QUALITY_FAVORITES_AUTH_URL',
  'QUALITY_REPORTS_AUTH_URL',
  'QUALITY_RATINGS_AUTH_URL',
];
for (const variable of authTlsVariables) {
  if (process.env[variable]) {
    addJson(
      `Auth TLS (${variable})`,
      origin(process.env[variable], variable, { requireHttps: true }),
      '/api/v1/health',
      (body) => service('auth-service')(body) && body.database === 'connected',
    );
  }
}

const materialTlsVariables = [
  'MATERIAL_INTERNAL_URL',
  'QUALITY_FAVORITES_MATERIAL_URL',
  'QUALITY_REPORTS_MATERIAL_URL',
  'QUALITY_RATINGS_MATERIAL_URL',
  'QUALITY_REPUTATION_MATERIAL_URL',
];
for (const variable of materialTlsVariables) {
  if (process.env[variable]) {
    addJson(
      `Material TLS (${variable})`,
      origin(process.env[variable], variable, { requireHttps: true }),
      '/api/v1/health',
      service('material-service'),
    );
  }
}

if (process.env.MINIO_ENDPOINT) {
  const endpoint = process.env.MINIO_ENDPOINT.replace(/^https?:\/\//, '').replace(/\/.*$/, '');
  const port = process.env.MINIO_PORT || '9000';
  const protocol = process.env.MINIO_USE_SSL === 'true' ? 'https:' : 'http:';
  addText(
    'MinIO',
    `${protocol}//${endpoint}:${port}`,
    '/minio/health/live',
    (body) => body.trim() === '',
  );
}

if (checks.length === 0) {
  throw new Error(
    'No hay variables de red interna para verificar. Ejecuta este script dentro de Gateway, Material, Search o Quality.',
  );
}

async function runCheck(check) {
  let response;
  try {
    response = await fetch(check.url, {
      redirect: 'follow',
      headers: { Connection: 'close' },
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (error) {
    const code = error.cause?.code ?? error.name;
    throw new Error(`${check.label}: fallo de transporte (${code}) al consultar ${check.url}`);
  }
  if (response.status !== 200) {
    const body = await response.text().catch(() => '');
    throw new Error(
      `${check.label}: HTTP ${response.status} al consultar ${check.url}` +
        `${body ? `; cuerpo: ${body.slice(0, 160)}` : ''}`,
    );
  }
  const problem = await check.validate(response);
  if (problem) {
    throw new Error(`${check.label}: ${problem} (${check.url})`);
  }
  console.log(`PASS ${check.label} -> ${check.url}`);
}

for (const check of checks) {
  await runCheck(check);
}

console.log(`PASS: ${checks.length} destinos internos respondieron por su DNS de servicio.`);
