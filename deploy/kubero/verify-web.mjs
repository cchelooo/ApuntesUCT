#!/usr/bin/env node
// Verifica la Web desplegada (#475) sin crear una aplicación ni un pipeline
// paralelo: rutas SPA, configuración runtime, Gateway HTTPS, CORS, rutas de los
// cinco servicios y operaciones protegidas.
//
// En producción exige que /config.js apunte a la URL HTTPS pública de Gateway.
// Con --allow-http acepta el proxy same-origin /api/v1 de Compose/CI.

const HELP = `Uso:
  node deploy/kubero/verify-web.mjs [opciones]

Opciones:
  --web URL        URL pública de Web (por defecto WEB_URL o https://apuntesuct.inf.uct.cl)
  --gateway URL    URL pública de API Gateway (por defecto GATEWAY_URL o https://apuntesuct-api.inf.uct.cl)
  --timeout MS     Plazo por solicitud (por defecto 15000)
  --allow-http     Permite HTTP; usar solo en Compose local/CI, nunca para validar producción
  --help           Muestra esta ayuda`;

const DEFAULT_ROUTES = [
  '/',
  '/catalog',
  '/search',
  '/login',
  '/register',
  '/materials/upload',
  '/material/00000000-0000-4000-8000-000000000000',
];

function parseArgs(argv) {
  const options = {};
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
    if (key === 'web' || key === 'gateway' || key === 'timeout') {
      options[key] = value;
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

function apiUrl(base, path) {
  const href = base.href.endsWith('/') ? base.href : `${base.href}/`;
  return new URL(path.replace(/^\/+/, ''), href);
}

async function request(
  url,
  { method = 'GET', headers, expectedStatuses, timeoutMs, label },
) {
  const target = url.href ?? String(url);
  const name = label ?? `${method} ${target}`;
  let response;
  try {
    response = await fetch(target, {
      method,
      headers: { Connection: 'close', ...headers },
      redirect: 'manual',
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (error) {
    const code = error.cause?.code ?? error.name;
    throw new Error(
      `${name}: fallo de transporte (${code}); esperado HTTP ${expectedStatuses.join('/')}`,
    );
  }
  if (!expectedStatuses.includes(response.status)) {
    const body = await response.text().catch(() => '');
    throw new Error(
      `${name}: HTTP ${response.status}; esperado ${expectedStatuses.join('/')}` +
        `${body ? `; cuerpo: ${body.slice(0, 160)}` : ''}`,
    );
  }
  return response;
}

async function expectStatus(url, label, { method = 'GET', headers, expected = [200], timeoutMs }) {
  const response = await request(url, {
    method,
    headers,
    expectedStatuses: expected,
    timeoutMs,
    label,
  });
  await response.arrayBuffer();
  console.log(`PASS ${label} -> HTTP ${response.status}`);
}

async function expectJson(
  url,
  label,
  predicate,
  { headers, timeoutMs, expectCorsOrigin },
) {
  const response = await request(url, {
    headers,
    expectedStatuses: [200],
    timeoutMs,
    label,
  });
  if (expectCorsOrigin) assertCors(response, expectCorsOrigin, label);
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
  console.log(`PASS ${label} -> HTTP 200`);
  return parsed;
}

function assertCors(response, webOrigin, label) {
  const allowOrigin = response.headers.get('access-control-allow-origin');
  if (allowOrigin !== '*' && allowOrigin !== webOrigin) {
    throw new Error(
      `${label}: Access-Control-Allow-Origin ${allowOrigin ?? '(ausente)'} no permite ${webOrigin}`,
    );
  }
}

async function expectWebHtml(url, label, timeoutMs) {
  const response = await request(url, { expectedStatuses: [200], timeoutMs, label });
  const type = response.headers.get('content-type') ?? '';
  if (!type.includes('text/html')) {
    throw new Error(`${label}: Content-Type ${type || '(sin)'} no es text/html`);
  }
  const html = await response.text();
  if (!/<div id="root">/.test(html)) {
    throw new Error(`${label}: no contiene el contenedor React #root`);
  }
  console.log(`PASS ${label} -> HTTP 200 text/html`);
  return html;
}

function findAppAsset(html, label) {
  const sources = [...html.matchAll(/<script\b[^>]*\bsrc="([^"]+)"/g)].map(
    (match) => match[1],
  );
  const asset = sources.find((src) => src.startsWith('/assets/') && src.endsWith('.js'));
  if (!asset) {
    throw new Error(`${label}: no referencia un bundle JS en /assets/`);
  }
  return asset;
}

function parseRuntimeApiUrl(source) {
  const match = source.match(/window\.__API_URL__\s*=\s*"([^"]*)"/);
  if (!match) {
    throw new Error('/config.js no define window.__API_URL__');
  }
  return match[1];
}

function assertApiPath(base, label) {
  const path = base.pathname.replace(/\/+$/, '');
  if (path !== '/api/v1') {
    throw new Error(`${label}: la base debe terminar en /api/v1; recibido ${base.pathname}`);
  }
}

export async function runWebChecks({
  web = process.env.WEB_URL ?? 'https://apuntesuct.inf.uct.cl',
  gateway = process.env.GATEWAY_URL ?? 'https://apuntesuct-api.inf.uct.cl',
  timeoutMs = 15000,
  allowHttp = false,
  routes = DEFAULT_ROUTES,
} = {}) {
  if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
    throw new Error('timeout debe ser un número positivo');
  }
  const webUrl = normalizeUrl(web, 'Web', allowHttp);
  const gatewayUrl = normalizeUrl(gateway, 'Gateway', allowHttp);

  console.log(`Validando Web: ${webUrl.origin}`);
  console.log(`Validando Gateway: ${gatewayUrl.origin}`);
  if (allowHttp) {
    console.log('AVISO: --allow-http activo; esta ejecución no valida TLS de producción.');
  }

  await expectStatus(new URL('/health', webUrl), 'Web /health', {
    timeoutMs,
    expected: [200],
  });

  const home = await expectWebHtml(new URL('/', webUrl), 'Web /', timeoutMs);
  if (!home.includes('src="/config.js"')) {
    throw new Error('Web /: no carga la configuración runtime /config.js');
  }
  const asset = findAppAsset(home, 'Web /');

  // Rutas reales del router de React; el servidor debe devolver el mismo SPA.
  for (const route of routes.filter((item) => item !== '/')) {
    await expectWebHtml(new URL(route, webUrl), `Web ${route}`, timeoutMs);
  }

  const bundleResponse = await request(new URL(asset, webUrl), {
    expectedStatuses: [200],
    timeoutMs,
    label: `Web bundle ${asset}`,
  });
  const bundleType = bundleResponse.headers.get('content-type') ?? '';
  if (!/javascript|ecmascript/.test(bundleType)) {
    throw new Error(`Web bundle: Content-Type ${bundleType || '(sin)'} no es JavaScript`);
  }
  const bundle = await bundleResponse.text();
  // React Router incluye `http://localhost` como origen ficticio interno; no es
  // una llamada de API. Solo se rechaza un fallback de API con puerto local.
  const localApiFallback = bundle.match(
    /(?:localhost|127\.0\.0\.1):\d+\/api(?:\/|`|"|'|\b)/,
  );
  if (localApiFallback) {
    throw new Error(
      `Web bundle: contiene un fallback de API local (${localApiFallback[0]})`,
    );
  }
  if (!bundle.includes('/api/v1') && !bundle.includes('__API_URL__')) {
    throw new Error('Web bundle: no contiene la ruta de Gateway ni la configuración runtime');
  }
  console.log(`PASS Web bundle ${asset} sin localhost -> HTTP 200`);

  const configResponse = await request(new URL('/config.js', webUrl), {
    expectedStatuses: [200],
    timeoutMs,
    label: '/config.js',
  });
  const configType = configResponse.headers.get('content-type') ?? '';
  if (!/javascript|ecmascript/.test(configType)) {
    throw new Error(`/config.js: Content-Type ${configType || '(sin)'} no es JavaScript`);
  }
  const cacheControl = configResponse.headers.get('cache-control') ?? '';
  if (!cacheControl.includes('no-store')) {
    throw new Error('/config.js: debe servirse con Cache-Control no-store');
  }
  const apiUrlValue = parseRuntimeApiUrl(await configResponse.text());

  let apiBase;
  if (allowHttp) {
    apiBase = new URL(apiUrlValue, webUrl);
    if (!['http:', 'https:'].includes(apiBase.protocol)) {
      throw new Error(`/config.js: protocolo no soportado ${apiBase.protocol}`);
    }
  } else {
    try {
      apiBase = new URL(apiUrlValue);
    } catch {
      throw new Error(
        'En producción /config.js debe apuntar a la URL HTTPS absoluta del Gateway',
      );
    }
    if (apiBase.protocol !== 'https:') {
      throw new Error(`/config.js: se requiere HTTPS; recibido ${apiBase.protocol}`);
    }
    if (apiBase.origin !== gatewayUrl.origin) {
      throw new Error(
        `/config.js: el origen ${apiBase.origin} no coincide con el Gateway ${gatewayUrl.origin}`,
      );
    }
    if (/localhost|127\.0\.0\.1/.test(apiUrlValue)) {
      throw new Error('/config.js: no debe apuntar a localhost en producción');
    }
  }
  assertApiPath(apiBase, '/config.js');
  if (webUrl.protocol === 'https:' && apiBase.protocol !== 'https:') {
    throw new Error('Contenido mixto: una Web HTTPS no puede llamar a un Gateway HTTP');
  }
  console.log(`PASS /config.js -> ${apiBase.origin}${apiBase.pathname} sin caché`);

  const webOrigin = webUrl.origin;
  const crossOrigin = apiBase.origin !== webOrigin;
  const withOrigin = crossOrigin ? { headers: { Origin: webOrigin } } : {};

  await expectJson(
    apiUrl(apiBase, 'health'),
    'API configurada -> /health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    { timeoutMs, ...withOrigin },
  );

  // El proxy /api/ sigue disponible como respaldo, aunque la Web use el
  // Gateway público. Un 404 aquí indicaría que Nginx perdió la ruta.
  await expectJson(
    new URL('/api/v1/health', webUrl),
    'Web proxy -> Gateway /api/v1/health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    { timeoutMs },
  );

  await expectJson(
    new URL('/health', gatewayUrl),
    'Gateway /health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    { timeoutMs },
  );
  await expectJson(
    new URL('/api/v1/health', gatewayUrl),
    'Gateway /api/v1/health',
    (body) => body.status === 'ok' && body.service === 'API Gateway',
    { timeoutMs },
  );

  const cors = crossOrigin ? { expectCorsOrigin: webOrigin } : {};

  await expectJson(
    apiUrl(apiBase, 'auth/health'),
    'Web -> Gateway -> Auth',
    (body) =>
      body.status === 'ok' &&
      body.service === 'auth-service' &&
      body.database === 'connected',
    { timeoutMs, ...withOrigin, ...cors },
  );

  await expectJson(
    apiUrl(apiBase, 'catalog'),
    'Web -> Gateway -> Catalog',
    (body) => Array.isArray(body),
    { timeoutMs, ...withOrigin, ...cors },
  );

  await expectJson(
    apiUrl(apiBase, 'materials?page=1&pageSize=1'),
    'Web -> Gateway -> Material',
    (body) => typeof body.total === 'number' && Array.isArray(body.items),
    { timeoutMs, ...withOrigin, ...cors },
  );

  await expectJson(
    apiUrl(apiBase, 'search?q=kubero-web-verify'),
    'Web -> Gateway -> Search',
    (body) => typeof body.total === 'number' && Array.isArray(body.results),
    { timeoutMs, ...withOrigin, ...cors },
  );

  await expectStatus(apiUrl(apiBase, 'quality/favorites/me'), 'Web -> Gateway -> Quality (sin token)', {
    timeoutMs,
    expected: [401],
    ...withOrigin,
  });

  // Preflight real del navegador: la Web debe poder enviar Authorization y
  // JSON al Gateway desde su propio origen.
  const preflight = await request(apiUrl(apiBase, 'auth/login'), {
    method: 'OPTIONS',
    headers: {
      Origin: webOrigin,
      'Access-Control-Request-Method': 'POST',
      'Access-Control-Request-Headers': 'authorization,content-type',
    },
    expectedStatuses: [200, 204],
    timeoutMs,
    label: 'CORS preflight',
  });
  assertCors(preflight, webOrigin, 'CORS preflight');
  const allowedMethods = preflight.headers.get('access-control-allow-methods') ?? '';
  if (!allowedMethods.toUpperCase().includes('POST')) {
    throw new Error(`CORS preflight: no permite POST (${allowedMethods || 'sin cabecera'})`);
  }
  const allowedHeaders = (preflight.headers.get('access-control-allow-headers') ?? '').toLowerCase();
  if (!allowedHeaders.includes('authorization')) {
    throw new Error(
      `CORS preflight: no permite Authorization (${allowedHeaders || 'sin cabecera'})`,
    );
  }
  await preflight.arrayBuffer();
  console.log(`PASS CORS preflight -> ${allowedMethods} / ${allowedHeaders}`);

  // Operaciones protegidas: sin token deben ser 401, y un token inválido debe
  // llegar al servicio y seguir siendo 401, no 500.
  await expectStatus(apiUrl(apiBase, 'materials'), 'POST /materials sin token', {
    method: 'POST',
    timeoutMs,
    expected: [401],
    ...withOrigin,
  });
  await expectStatus(
    apiUrl(apiBase, 'quality/favorites/me'),
    'GET /quality/favorites/me con token inválido',
    {
      timeoutMs,
      expected: [401],
      headers: { ...(withOrigin.headers ?? {}), Authorization: 'Bearer invalid-token' },
    },
  );

  console.log(
    'PASS: Web HTTPS, rutas SPA, configuración runtime, Gateway, CORS y servicios verificados.',
  );
}

async function main() {
  const options = parseArgs(process.argv.slice(2));
  if (options.help) {
    console.log(HELP);
    return;
  }
  await runWebChecks({
    web: options.web,
    gateway: options.gateway,
    timeoutMs: options.timeout ? Number(options.timeout) : undefined,
    allowHttp: options.allowHttp,
  });
}

if (process.argv[1] && process.argv[1].endsWith('verify-web.mjs')) {
  main().catch((error) => {
    console.error(`FAIL ${error.message}`);
    process.exitCode = 1;
  });
}
