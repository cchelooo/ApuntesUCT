#!/usr/bin/env node
const HELP = `Uso:
  node deploy/kubero/verify-public.mjs [opciones]

Opciones:
  --web URL        URL pública de Web (por defecto WEB_URL o https://apuntesuct.inf.uct.cl)
  --gateway URL    URL pública de API Gateway (por defecto GATEWAY_URL o https://apuntesuct-api.inf.uct.cl)
  --private URL    URL pública que debe estar restringida; se puede repetir o separar por comas
  --expect-material-id ID  Material QA publicado que debe aparecer en la búsqueda y en sortBy=rating (obligatorio)
  --expect-query TEXT    Consulta de búsqueda básica (por defecto el propio ID)
  --timeout MS     Plazo por solicitud (por defecto 15000)
  --allow-http     Permite HTTP; usar solo en Compose local/CI, nunca para validar producción
  --help           Muestra esta ayuda`;

function parseArgs(argv) {
  const options = { privateUrls: [] };
  for (let index = 0; index < argv.length; index += 1) {
    const argument = argv[index];
    if (argument === '--help') {
      options.help = true;
      continue;
    }
    if (!argument.startsWith('--')) {
      throw new Error(`Argumento no reconocido: ${argument}`);
    }
    const separator = argument.indexOf('=');
    const key = argument.slice(2, separator === -1 ? undefined : separator);
    if (key === 'allow-http') {
      options.allowHttp = true;
      continue;
    }
    const value = separator === -1 ? argv[++index] : argument.slice(separator + 1);
    if (!value) {
      throw new Error(`Falta el valor de --${key}`);
    }
    if (key === 'private') {
      options.privateUrls.push(
        ...value.split(',').map((item) => item.trim()).filter(Boolean),
      );
    } else if (key === 'web' || key === 'gateway' || key === 'timeout') {
      options[key] = value;
    } else if (key === 'expect-material-id') {
      options.expectMaterialId = value;
    } else if (key === 'expect-query') {
      options.expectQuery = value;
    } else {
      throw new Error(`Opción no reconocida: --${key}`);
    }
  }
  return options;
}

function normalizeUrl(raw, label, allowHttp) {
  let url;
  try {
    url = new URL(raw);
  } catch {
    throw new Error(`${label}: URL inválida: ${raw}`);
  }
  if (url.username || url.password) {
    throw new Error(`${label}: no incluyas credenciales en la URL`);
  }
  if (url.protocol !== 'https:' && !(allowHttp && url.protocol === 'http:')) {
    throw new Error(`${label}: se requiere HTTPS${allowHttp ? ' o HTTP con --allow-http' : ''}`);
  }
  if (url.search || url.hash) {
    throw new Error(`${label}: la URL base no debe incluir query ni fragmento`);
  }
  return url;
}

async function request(url, expectedStatuses, label, timeoutMs) {
  let response;
  try {
    response = await fetch(url, {
      redirect: 'follow',
      headers: { Connection: 'close' },
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (error) {
    const code = error.cause?.code ?? error.name;
    throw new Error(`${label}: fallo de transporte (${code}); esperado HTTP ${expectedStatuses.join('/')}`);
  }
  if (!expectedStatuses.includes(response.status)) {
    const body = await response.text().catch(() => '');
    throw new Error(
      `${label}: HTTP ${response.status}; esperado ${expectedStatuses.join('/')}` +
        `${body ? `; cuerpo: ${body.slice(0, 160)}` : ''}`,
    );
  }
  return response;
}

async function expectText(url, expectedStatuses, label, predicate, timeoutMs) {
  const response = await request(url, expectedStatuses, label, timeoutMs);
  const body = await response.text();
  if (!predicate(body)) {
    throw new Error(`${label}: cuerpo inesperado: ${body.slice(0, 160)}`);
  }
  console.log(`PASS ${label} -> HTTP ${response.status}`);
  return body;
}

async function expectJson(url, expectedStatuses, label, predicate, timeoutMs) {
  const response = await request(url, expectedStatuses, label, timeoutMs);
  const body = await response.text();
  let parsed;
  try {
    parsed = JSON.parse(body);
  } catch {
    throw new Error(`${label}: respuesta no JSON: ${body.slice(0, 160)}`);
  }
  if (!predicate(parsed)) {
    throw new Error(`${label}: cuerpo inesperado: ${body.slice(0, 160)}`);
  }
  console.log(`PASS ${label} -> HTTP ${response.status}`);
  return parsed;
}

async function expectStatus(url, expectedStatuses, label, timeoutMs) {
  const response = await request(url, expectedStatuses, label, timeoutMs);
  await response.arrayBuffer();
  console.log(`PASS ${label} -> HTTP ${response.status}`);
}

export async function runPublicChecks({
  web = process.env.WEB_URL ?? 'https://apuntesuct.inf.uct.cl',
  gateway = process.env.GATEWAY_URL ?? 'https://apuntesuct-api.inf.uct.cl',
  privateUrls = [],
  timeoutMs = 15000,
  allowHttp = false,
  expectMaterialId,
  expectQuery,
} = {}) {
  if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
    throw new Error('timeout debe ser un número positivo');
  }
  const webUrl = normalizeUrl(web, 'Web', allowHttp);
  const gatewayUrl = normalizeUrl(gateway, 'Gateway', allowHttp);
  const privateTargets = privateUrls.map((value) => normalizeUrl(value, 'Servicio privado', allowHttp));
  if (!expectMaterialId) {
    throw new Error(
      'Se requiere --expect-material-id: un PASS con 200 y cero resultados no prueba que Search consulte Quality.',
    );
  }
  const query = expectQuery ?? expectMaterialId;

  console.log(`Validando Web: ${webUrl.origin}`);
  console.log(`Validando Gateway: ${gatewayUrl.origin}`);
  if (allowHttp) {
    console.log('AVISO: --allow-http activo; esta ejecución no valida TLS de producción.');
  }

  await expectText(
    new URL('/health', webUrl).href,
    [200],
    'Web /health',
    (body) => body.trim() === 'ok',
    timeoutMs,
  );
  await expectJson(
    new URL('/api/v1/health', webUrl).href,
    [200],
    'Web -> Gateway /api/v1/health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    timeoutMs,
  );
  await expectJson(
    new URL('/health', gatewayUrl).href,
    [200],
    'Gateway /health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    timeoutMs,
  );
  await expectJson(
    new URL('/api/v1/health', gatewayUrl).href,
    [200],
    'Gateway /api/v1/health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    timeoutMs,
  );
  await expectJson(
    new URL('/api/v1/auth/health', gatewayUrl).href,
    [200],
    'Gateway -> Auth',
    (body) => body.status === 'ok' && body.service === 'auth-service' && body.database === 'connected',
    timeoutMs,
  );
  await expectJson(
    new URL('/api/v1/catalog', gatewayUrl).href,
    [200],
    'Gateway -> Catalog',
    (body) => Array.isArray(body),
    timeoutMs,
  );
  await expectJson(
    new URL('/api/v1/materials?page=1&pageSize=1', gatewayUrl).href,
    [200],
    'Gateway -> Material',
    (body) => typeof body.total === 'number' && Array.isArray(body.items),
    timeoutMs,
  );
  // El material QA conocido debe aparecer: un 200 con cero resultados no prueba
  // que Search consulte Quality (puede omitir la llamada si no hay candidatos).
  await expectJson(
    new URL(`/api/v1/search?q=${encodeURIComponent(query)}`, gatewayUrl).href,
    [200],
    'Gateway -> Search',
    (body) =>
      typeof body.total === 'number' &&
      Array.isArray(body.results) &&
      body.results.some((item) => item.id === expectMaterialId),
    timeoutMs,
  );
  // El orden por calidad exige QUALITY_SERVICE_URL con HTTPS en Search. Un 400/502/503
  // significa que Search no alcanza Quality o que la URL no es HTTPS en producción.
  // Se usa la MISMA búsqueda por texto: sin `q`, el material QA podría quedar en la
  // página 2+ (p. ej. puesto 21) y el fallo sería de paginación, no de Quality.
  await expectJson(
    new URL(`/api/v1/search?q=${encodeURIComponent(query)}&sortBy=rating`, gatewayUrl).href,
    [200],
    'Gateway -> Search (sortBy=rating)',
    (body) =>
      typeof body.total === 'number' &&
      Array.isArray(body.results) &&
      body.results.some((item) => item.id === expectMaterialId),
    timeoutMs,
  );

  // Sin token, Quality debe responder 401. Un 404 significa que falta el proxy
  // y un 502 que Gateway no alcanza Quality.
  await expectStatus(
    new URL('/api/v1/quality/favorites/me', gatewayUrl).href,
    [401],
    'Gateway -> Quality (sin token)',
    timeoutMs,
  );
  await expectStatus(
    new URL('/api/v1/quality/favorites/me', webUrl).href,
    [401],
    'Web -> Gateway -> Quality (sin token)',
    timeoutMs,
  );

  for (const target of privateTargets) {
    await expectStatus(
      target.href,
      [403, 404],
      `Servicio interno no público ${target.origin}`,
      timeoutMs,
    );
  }
  if (privateTargets.length === 0) {
    console.log('SKIP servicios internos: no se indicó --private');
  }

  console.log('PASS: borde público HTTPS, Gateway, Auth, Catalog, Search (básica y sortBy=rating con material QA) y Quality verificados.');
}

async function main() {
  const options = parseArgs(process.argv.slice(2));
  if (options.help) {
    console.log(HELP);
    return;
  }
  await runPublicChecks({
    web: options.web,
    gateway: options.gateway,
    privateUrls: options.privateUrls,
    timeoutMs: options.timeout ? Number(options.timeout) : undefined,
    allowHttp: options.allowHttp,
    expectMaterialId: options.expectMaterialId,
    expectQuery: options.expectQuery,
  });
}

if (process.argv[1] && process.argv[1].endsWith('verify-public.mjs')) {
  main().catch((error) => {
    console.error(`FAIL ${error.message}`);
    process.exitCode = 1;
  });
}
