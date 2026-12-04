#!/usr/bin/env node
// Se ejecuta dentro de un pod (Gateway, Material, Search o Quality) y usa las
// variables de entorno reales del servicio para comprobar DNS interno y salud.
// El pod declara en VERIFY_REQUIRED las conexiones obligatorias; si falta alguna
// el verificador falla, no la omite. VERIFY_HTTPS_REQUIRED declara conexiones que
// deben usar HTTPS (p. ej. Search -> Quality en producción). No importa archivos
// locales: admite `node --input-type=module - < archivo`.

import { readFileSync } from 'node:fs';
import http from 'node:http';
import https from 'node:https';

const timeoutMs = Number(process.env.VERIFY_TIMEOUT_MS ?? 15000);
if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
  throw new Error('VERIFY_TIMEOUT_MS debe ser un número positivo');
}

const checks = [];
const seen = new Set();

// El servicio Quality confía en su CA interna desde QUALITY_TLS_CA_B64 (el
// entrypoint la exporta como NODE_EXTRA_CA_CERTS) o desde el archivo ya
// montado. Al ejecutar este verificador con `exec` no heredamos ese export,
// así que la cargamos explícitamente para validar la cadena y el hostname.
function loadInternalCa() {
  if (process.env.QUALITY_TLS_CA_B64) {
    return Buffer.from(process.env.QUALITY_TLS_CA_B64, 'base64');
  }
  if (process.env.NODE_EXTRA_CA_CERTS) {
    try {
      return readFileSync(process.env.NODE_EXTRA_CA_CERTS);
    } catch {
      return undefined;
    }
  }
  return undefined;
}

const internalCa = loadInternalCa();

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
  add(label, base, path, (response) => {
    let parsed;
    try {
      parsed = JSON.parse(response.text);
    } catch {
      return `respuesta no JSON: ${response.text.slice(0, 160)}`;
    }
    return predicate(parsed) ? null : `cuerpo inesperado: ${response.text.slice(0, 160)}`;
  });
}

function addText(label, base, path, predicate) {
  add(label, base, path, (response) =>
    predicate(response.text) ? null : `cuerpo inesperado: ${response.text.slice(0, 160)}`,
  );
}

const service = (name) => (body) =>
  body.status === 'ok' && body.service === name;

// Cada conexión que este verificador sabe comprobar. `variable` es la variable
// de entorno que declara el destino y `path`/`validate` describen la sonda.
// El pod declara en VERIFY_REQUIRED cuáles de estas conexiones son obligatorias;
// si falta alguna, el verificador falla en lugar de omitirla y dar PASS.
const connections = [
  {
    variable: 'AUTH_SERVICE_URL',
    label: 'Auth',
    path: '/api/v1/health',
    validate: (body) => service('auth-service')(body) && body.database === 'connected',
  },
  {
    variable: 'CATALOG_SERVICE_URL',
    label: 'Catalog',
    path: '/health',
    validate: service('catalog-service'),
  },
  {
    variable: 'MATERIAL_SERVICE_URL',
    label: 'Material',
    path: '/api/v1/health',
    validate: service('material-service'),
  },
  {
    variable: 'SEARCH_SERVICE_URL',
    label: 'Search',
    path: '/api/v1/health',
    validate: (body) => body.status === 'ok',
  },
  {
    variable: 'QUALITY_SERVICE_URL',
    label: 'Quality',
    path: '/health',
    validate: (body) => service('quality-service')(body) && body.database === 'up',
  },
  ...[
    'AUTH_INTERNAL_URL',
    'QUALITY_FAVORITES_AUTH_URL',
    'QUALITY_REPORTS_AUTH_URL',
    'QUALITY_RATINGS_AUTH_URL',
  ].map((variable) => ({
    variable,
    label: `Auth TLS (${variable})`,
    path: '/api/v1/health',
    requireHttps: true,
    validate: (body) => service('auth-service')(body) && body.database === 'connected',
  })),
  ...[
    'MATERIAL_INTERNAL_URL',
    'QUALITY_FAVORITES_MATERIAL_URL',
    'QUALITY_REPORTS_MATERIAL_URL',
    'QUALITY_RATINGS_MATERIAL_URL',
    'QUALITY_REPUTATION_MATERIAL_URL',
    'QUALITY_SEARCH_MATERIAL_URL',
  ].map((variable) => ({
    variable,
    label: `Material TLS (${variable})`,
    path: '/api/v1/health',
    requireHttps: true,
    validate: service('material-service'),
  })),
];

const knownVariables = new Set(connections.map((connection) => connection.variable));
knownVariables.add('MINIO_ENDPOINT');

const required = (process.env.VERIFY_REQUIRED ?? '')
  .split(',')
  .map((value) => value.trim())
  .filter(Boolean);
if (required.length === 0) {
  throw new Error(
    'VERIFY_REQUIRED debe declarar las conexiones obligatorias del pod (por ejemplo VERIFY_REQUIRED=AUTH_SERVICE_URL,QUALITY_SERVICE_URL).',
  );
}
const missing = [];
for (const variable of required) {
  if (!knownVariables.has(variable)) {
    throw new Error(`VERIFY_REQUIRED incluye una variable desconocida: ${variable}`);
  }
  if (!process.env[variable]) missing.push(variable);
}
if (missing.length) {
  throw new Error(
    `Faltan conexiones obligatorias declaradas en VERIFY_REQUIRED: ${missing.join(', ')}`,
  );
}

// VERIFY_HTTPS_REQUIRED declara conexiones que, además de existir, deben usar
// HTTPS. Search lo usa para QUALITY_SERVICE_URL: el adaptador de Search rechaza
// http en producción, así que el verificador debe aplicar la misma regla.
const httpsRequired = new Set(
  (process.env.VERIFY_HTTPS_REQUIRED ?? '')
    .split(',')
    .map((value) => value.trim())
    .filter(Boolean),
);
for (const variable of httpsRequired) {
  if (!knownVariables.has(variable)) {
    throw new Error(`VERIFY_HTTPS_REQUIRED incluye una variable desconocida: ${variable}`);
  }
}

for (const connection of connections) {
  const raw = process.env[connection.variable];
  if (!raw) continue;
  const requireHttps = connection.requireHttps === true || httpsRequired.has(connection.variable);
  addJson(
    connection.label,
    origin(raw, connection.variable, { requireHttps }),
    connection.path,
    connection.validate,
  );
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
    'No hay destinos que verificar. Revisa VERIFY_REQUIRED y las variables de red interna del pod.',
  );
}

function request(url) {
  const parsed = new URL(url);
  const client = parsed.protocol === 'https:' ? https : http;
  return new Promise((resolve, reject) => {
    const options = {
      headers: { connection: 'close' },
      timeout: timeoutMs,
    };
    if (parsed.protocol === 'https:' && internalCa) {
      options.ca = internalCa;
    }
    const request = client.get(parsed, options, (response) => {
      const chunks = [];
      response.on('data', (chunk) => chunks.push(chunk));
      response.on('end', () =>
        resolve({
          status: response.statusCode ?? 0,
          text: Buffer.concat(chunks).toString('utf8'),
        }),
      );
      response.on('error', reject);
    });
    request.on('timeout', () => {
      const error = new Error('tiempo de espera agotado');
      error.code = 'ETIMEDOUT';
      request.destroy(error);
    });
    request.on('error', reject);
  });
}

async function runCheck(check) {
  let response;
  try {
    response = await request(check.url);
  } catch (error) {
    const code = error.code ?? error.name;
    throw new Error(`${check.label}: fallo de transporte (${code}) al consultar ${check.url}`);
  }
  if (response.status !== 200) {
    throw new Error(
      `${check.label}: HTTP ${response.status} al consultar ${check.url}` +
        `${response.text ? `; cuerpo: ${response.text.slice(0, 160)}` : ''}`,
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
