import assert from 'node:assert/strict';
import { once } from 'node:events';
import http from 'node:http';
import test from 'node:test';
import { runWebChecks } from './verify-web.mjs';

async function startServer(handler) {
  const server = http.createServer(handler);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return {
    url: `http://127.0.0.1:${server.address().port}`,
    close: () =>
      new Promise((resolve, reject) => {
        server.closeAllConnections?.();
        server.close((error) => (error ? reject(error) : resolve()));
      }),
  };
}

function json(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'application/json' });
  response.end(JSON.stringify(body));
}

function text(response, status, body, headers = {}) {
  response.writeHead(status, { 'Content-Type': 'text/plain', ...headers });
  response.end(body);
}

function javascript(response, status, body, headers = {}) {
  response.writeHead(status, {
    'Content-Type': 'application/javascript',
    ...headers,
  });
  response.end(body);
}

function html(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'text/html; charset=utf-8' });
  response.end(body);
}

function corsHeaders(allowHeaders = 'authorization,content-type') {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET,HEAD,PUT,PATCH,POST,DELETE',
    'Access-Control-Allow-Headers': allowHeaders,
    'Access-Control-Expose-Headers': 'Content-Disposition',
  };
}

function apiHandler({ health = { status: 'ok', service: 'API Gateway' }, allowHeaders } = {}) {
  return (request, response) => {
    if (request.headers.origin) {
      response.setHeader('Access-Control-Allow-Origin', '*');
      response.setHeader('Access-Control-Expose-Headers', 'Content-Disposition');
    }
    if (request.method === 'OPTIONS') {
      response.writeHead(204, corsHeaders(allowHeaders));
      response.end();
      return;
    }

    const url = new URL(request.url, 'http://localhost');
    if (url.pathname === '/api/v1/health' || url.pathname === '/health') {
      json(response, 200, health);
      return;
    }
    if (url.pathname === '/api/v1/auth/health') {
      json(response, 200, {
        status: 'ok',
        service: 'auth-service',
        database: 'connected',
      });
      return;
    }
    if (url.pathname === '/api/v1/catalog') {
      json(response, 200, []);
      return;
    }
    if (url.pathname === '/api/v1/materials') {
      if (request.method === 'POST') {
        text(response, 401, '');
        return;
      }
      json(response, 200, { items: [], total: 0, page: 1, pageSize: 1 });
      return;
    }
    if (url.pathname === '/api/v1/search') {
      json(response, 200, { results: [], total: 0 });
      return;
    }
    if (url.pathname === '/api/v1/quality/favorites/me') {
      text(response, 401, '');
      return;
    }
    text(response, 404, 'not found');
  };
}

const SPA_HTML = `<!doctype html>
<html>
  <head>
    <script src="/config.js"></script>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/app.js"></script>
  </body>
</html>`;

function webHandler({
  apiUrl = '/api/v1',
  config = `window.__API_URL__ = "${apiUrl}";\n`,
  configCache = 'no-store',
  asset = "console.log('/api/v1');\n",
  spaStatus = 200,
  api = apiHandler(),
} = {}) {
  return (request, response) => {
    const url = new URL(request.url, 'http://localhost');
    if (url.pathname === '/health') {
      text(response, 200, 'ok\n');
      return;
    }
    if (url.pathname === '/config.js') {
      javascript(response, 200, config, { 'Cache-Control': configCache });
      return;
    }
    if (url.pathname === '/assets/app.js') {
      javascript(response, 200, asset);
      return;
    }
    if (url.pathname.startsWith('/api/')) {
      api(request, response);
      return;
    }
    if (url.pathname.startsWith('/assets/')) {
      text(response, 404, 'not found');
      return;
    }
    if (spaStatus !== 200) {
      text(response, spaStatus, 'not found');
      return;
    }
    html(response, 200, SPA_HTML);
  };
}

test('verify-web valida rutas SPA, configuración runtime, Gateway y CORS', async () => {
  const web = await startServer(webHandler());
  const gateway = await startServer(apiHandler());
  try {
    await runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true });
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web acepta la URL absoluta del Gateway y comprueba CORS cruzado', async () => {
  const gateway = await startServer(apiHandler());
  const web = await startServer(
    webHandler({ apiUrl: `${gateway.url}/api/v1` }),
  );
  try {
    await runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true });
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web rechaza una Web HTTP sin --allow-http', async () => {
  const web = await startServer(webHandler());
  const gateway = await startServer(apiHandler());
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url }),
      /se requiere HTTPS/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web rechaza rutas SPA que no devuelven la aplicación', async () => {
  const web = await startServer(webHandler({ spaStatus: 404 }));
  const gateway = await startServer(apiHandler());
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /Web \/: HTTP 404/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web rechaza un bundle con fallback de API local', async () => {
  const web = await startServer(
    webHandler({ asset: "const api = 'http://localhost:3000/api/v1';\n" }),
  );
  const gateway = await startServer(apiHandler());
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /contiene un fallback de API local/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web no confunde el origen ficticio de React Router con una API local', async () => {
  const web = await startServer(
    webHandler({
      asset: "const routerOrigin = new URL('http://localhost');\nconsole.log('/api/v1');\n",
    }),
  );
  const gateway = await startServer(apiHandler());
  try {
    await runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true });
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web exige que /config.js defina la URL del Gateway', async () => {
  const web = await startServer(webHandler({ config: '// sin configuración\n' }));
  const gateway = await startServer(apiHandler());
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /no define window\.__API_URL__/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web exige que /config.js no se cachee', async () => {
  const web = await startServer(
    webHandler({ configCache: 'public, max-age=3600' }),
  );
  const gateway = await startServer(apiHandler());
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /Cache-Control no-store/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web rechaza un health incorrecto del Gateway', async () => {
  const web = await startServer(
    webHandler({ api: apiHandler({ health: { status: 'error' } }) }),
  );
  const gateway = await startServer(apiHandler());
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /cuerpo inesperado/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});

test('verify-web exige que el preflight permita Authorization', async () => {
  const gateway = await startServer(apiHandler({ allowHeaders: 'content-type' }));
  const web = await startServer(
    webHandler({ apiUrl: `${gateway.url}/api/v1` }),
  );
  try {
    await assert.rejects(
      runWebChecks({ web: web.url, gateway: gateway.url, allowHttp: true }),
      /CORS preflight: no permite Authorization/,
    );
  } finally {
    await Promise.all([web.close(), gateway.close()]);
  }
});
