#!/usr/bin/env node
// Se ejecuta dentro de un pod (Gateway, Material, Search o Quality) y usa las
// variables de entorno reales del servicio para comprobar DNS interno y salud.
// No importa archivos locales: admite `node --input-type=module - < archivo`.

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
