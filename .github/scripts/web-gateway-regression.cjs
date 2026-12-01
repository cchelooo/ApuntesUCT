/* #268: navegador y servicios reales; solo crea/elimina contenedores propios.
 * Prerrequisitos: build backend, dependencias web, Docker y Playwright/Chromium.
 * QA_PLAYWRIGHT_MODULE permite usar Playwright instalado fuera del repositorio.
 */
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const net = require("node:net");
const assert = require("node:assert/strict");
const { spawn, execFileSync } = require("node:child_process");
const { randomUUID, createHash, generateKeyPairSync } = require("node:crypto");
const root = path.resolve(__dirname, "../..");
const backend = path.join(root, "backend");
const { chromium } = require(process.env.QA_PLAYWRIGHT_MODULE || "playwright");
const { PrismaClient: Catalog } = require(
  path.join(backend, "node_modules/.prisma/catalog-client"),
);
const { PrismaClient: Material } = require(
  path.join(backend, "material-service/node_modules/.prisma/material-client"),
);
const { Client } = require(path.join(backend, "node_modules/minio"));
const out = path.resolve(
  process.env.QA_OUTPUT_DIR || fs.mkdtempSync(path.join(os.tmpdir(), "qa268-")),
);
fs.mkdirSync(out, { recursive: true });
const runId = `qa268-${randomUUID().slice(0, 8)}`;
const containers = [],
  children = [],
  clients = [];
const report = {
  startedAt: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], {
    cwd: root,
    encoding: "utf8",
  }).trim(),
  platform: `${os.platform()} ${os.release()}`,
  node: process.version,
  health: {},
  flows: [],
  network: [],
  requests: [],
  failedRequests: [],
  downloads: [],
  images: {},
  scriptSha256: createHash("sha256")
    .update(fs.readFileSync(__filename))
    .digest("hex"),
  pageErrors: [],
  cleanup: [],
};
const { verify } = require(path.join(backend, "node_modules/jsonwebtoken"));
let browser, page, currentFlow, keyDirectory;
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
function docker(...args) {
  return execFileSync("docker", args, {
    encoding: "utf8",
    timeout: 120000,
  }).trim();
}
async function freePort() {
  const server = net.createServer();
  await new Promise((r, j) => {
    server.once("error", j);
    server.listen(0, "127.0.0.1", r);
  });
  const port = server.address().port;
  await new Promise((r) => server.close(r));
  return port;
}
async function ready(url) {
  for (let n = 0; n < 60; n++) {
    try {
      const r = await fetch(url, { signal: AbortSignal.timeout(1000) });
      if (r.ok) return r.status;
    } catch {}
    await pause(500);
  }
  throw new Error(`Health no disponible: ${url}`);
}
function start(name, command, args, cwd, env) {
  const fd = fs.openSync(path.join(out, `${name}.log`), "w");
  const child = spawn(command, args, {
    cwd,
    env: { ...process.env, ...env },
    stdio: ["ignore", fd, fd],
  });
  fs.closeSync(fd);
  children.push(child);
  child.on("error", (e) => console.error(name, e.message));
  return child;
}
async function shot(name) {
  await page.screenshot({
    path: path.join(out, `${name}.png`),
    fullPage: true,
  });
}
async function flow(name, fn) {
  currentFlow = name;
  try {
    const detail = await fn();
    await shot(name);
    report.flows.push({ name, status: "PASS", ...detail });
    console.log(`PASS ${name}`);
  } catch (e) {
    report.flows.push({ name, status: "FAIL", error: e.message });
    await shot(`${name}-fallo`).catch(() => {});
    throw e;
  }
}
async function main() {
  console.log(`Evidencia: ${out}`);
  // Keep private keys outside both the checkout and uploaded evidence.
  keyDirectory = fs.mkdtempSync(path.join(os.tmpdir(), "qa-auth-key-"));
  const { privateKey, publicKey } = generateKeyPairSync("rsa", {
    modulusLength: 2048,
  });
  const keyPath = path.join(keyDirectory, "private.pem");
  fs.writeFileSync(
    keyPath,
    privateKey.export({ type: "pkcs8", format: "pem" }),
    { mode: 0o600 },
  );
  const issuer = "qa-auth",
    audience = "qa-api";
  const credentials = { email: `${runId}@alu.uct.cl`, password: randomUUID() };
  const pgName = `${runId}-postgres`,
    minioName = `${runId}-minio`;
  for (const [name, image, args] of [
    [
      pgName,
      "postgres:17-alpine",
      [
        "--publish",
        "127.0.0.1::5432",
        "--env",
        "POSTGRES_USER=qa",
        "--env",
        "POSTGRES_PASSWORD=qa-disposable",
        "--env",
        "POSTGRES_DB=qa",
      ],
    ],
    [
      minioName,
      process.env.QA_MINIO_IMAGE || "apuntesuct/pr-test-minio:local",
      [
        "--publish",
        "127.0.0.1::9000",
        "--env",
        "MINIO_ROOT_USER=qa-minio",
        "--env",
        "MINIO_ROOT_PASSWORD=qa-disposable-minio",
      ],
    ],
  ]) {
    docker(
      "run",
      "--detach",
      "--name",
      name,
      ...args,
      image,
      ...(name === minioName ? ["server", "/data"] : []),
    );
    containers.push(name);
    report.images[name] = docker("inspect", "--format", "{{.Image}}", name);
  }
  const pgPort = docker("port", pgName, "5432/tcp").split(":").pop();
  const minioPort = Number(
    docker("port", minioName, "9000/tcp").split(":").pop(),
  );
  for (let n = 0; n < 30; n++) {
    try {
      // El servidor temporal de inicialización solo escucha por socket Unix.
      docker(
        "exec",
        pgName,
        "pg_isready",
        "-h",
        "127.0.0.1",
        "-U",
        "qa",
        "-d",
        "qa",
      );
      break;
    } catch (error) {
      if (n === 29) throw error;
      await pause(500);
    }
  }
  // Quality exige una base propia llamada quality_db.
  docker("exec", pgName, "createdb", "-U", "qa", "quality_db");
  const db = (schema) =>
    schema === "quality"
      ? `postgresql://qa:qa-disposable@127.0.0.1:${pgPort}/quality_db`
      : `postgresql://qa:qa-disposable@127.0.0.1:${pgPort}/qa?schema=${schema}`;
  for (const service of ["auth", "catalog", "material", "quality"]) {
    const migrationFd = fs.openSync(
      path.join(out, `migrate-${service}.log`),
      "w",
    );
    try {
      execFileSync(
        "npm",
        ["run", "prisma:deploy", `--workspace=${service}-service`],
        {
          cwd: backend,
          env: { ...process.env, DATABASE_URL: db(service) },
          stdio: ["ignore", migrationFd, "pipe"],
          timeout: 60000,
        },
      );
    } finally {
      fs.closeSync(migrationFd);
    }
  }
  const storage = new Client({
    endPoint: "127.0.0.1",
    port: minioPort,
    useSSL: false,
    accessKey: "qa-minio",
    secretKey: "qa-disposable-minio",
  });
  for (let n = 0; n < 30; n++) {
    try {
      await storage.makeBucket("qa-materials");
      break;
    } catch (e) {
      if (n === 29) throw e;
      await pause(500);
    }
  }
  const catalog = new Catalog({ datasources: { db: { url: db("catalog") } } });
  const material = new Material({
    datasources: { db: { url: db("material") } },
  });
  clients.push(catalog, material);
  const university = await catalog.university.create({
    data: { name: "Universidad QA268", code: runId },
  });
  const career = await catalog.career.create({
    data: { name: "Carrera QA268", code: runId, universityId: university.id },
  });
  const subject = await catalog.subject.create({
    data: { name: "Asignatura QA268", code: runId, careerId: career.id },
  });
  const ports = {};
  for (const name of [
    "gateway",
    "auth",
    "catalog",
    "material",
    "search",
    "quality",
    "web",
  ])
    ports[name] = await freePort();
  const origin = (name) => `http://127.0.0.1:${ports[name]}`;
  const gateway = `${origin("gateway")}/api/v1`,
    web = origin("web");
  report.urls = { web, gateway };
  report.fixture = {
    universityId: university.id,
    careerId: career.id,
    subjectId: subject.id,
  };
  const common = {
    NODE_ENV: "development",
    JWT_ACCESS_PUBLIC_KEY: publicKey
      .export({ type: "spki", format: "pem" })
      .toString(),
    JWT_ACCESS_SECRET: "",
    JWT_ISSUER: issuer,
    JWT_AUDIENCE: audience,
    MATERIAL_LOCAL_AUTHOR_ENABLED: "false",
  };
  for (const service of [
    "auth",
    "catalog",
    "material",
    "quality",
    "search",
    "gateway",
  ]) {
    const folder = service === "gateway" ? "api-gateway" : `${service}-service`;
    const entry = fs.existsSync(path.join(backend, folder, "dist/main.js"))
      ? "dist/main.js"
      : "dist/src/main.js";
    let env = {
      ...common,
      PORT: String(ports[service]),
      DATABASE_URL: db(service),
    };
    if (service === "auth")
      Object.assign(env, {
        JWT_PRIVATE_KEY_PATH: keyPath,
        JWT_ISSUER: issuer,
        JWT_AUDIENCE: audience,
      });
    if (service === "material")
      Object.assign(env, {
        CATALOG_SERVICE_URL: `${origin("catalog")}/api/v1`,
        MINIO_ENDPOINT: "127.0.0.1",
        MINIO_PORT: String(minioPort),
        MINIO_USE_SSL: "false",
        MINIO_BUCKET: "qa-materials",
        MINIO_ACCESS_KEY: "qa-minio",
        MINIO_SECRET_KEY: "qa-disposable-minio",
      });
    if (service === "quality")
      Object.assign(env, {
        QUALITY_MODERATION_ENABLED: "false",
        QUALITY_FAVORITES_AUTH_URL: origin("auth"),
        QUALITY_FAVORITES_MATERIAL_URL: origin("material"),
        QUALITY_RATINGS_AUTH_URL: origin("auth"),
        QUALITY_RATINGS_MATERIAL_URL: origin("material"),
        QUALITY_REPORTS_AUTH_URL: origin("auth"),
        QUALITY_REPORTS_MATERIAL_URL: origin("material"),
      });
    if (["search", "gateway"].includes(service))
      Object.assign(env, {
        AUTH_SERVICE_URL: origin("auth"),
        CATALOG_SERVICE_URL: origin("catalog"),
        MATERIAL_SERVICE_URL: origin("material"),
        SEARCH_SERVICE_URL: origin("search"),
        QUALITY_SERVICE_URL: origin("quality"),
      });
    start(service, process.execPath, [entry], path.join(backend, folder), env);
    report.health[service] = await ready(
      `${origin(service)}${["catalog", "quality"].includes(service) ? "/health" : "/api/v1/health"}`,
    );
  }
  const registration = await fetch(`${gateway}/auth/register`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ name: "Estudiante QA", ...credentials }),
  });
  assert.equal(registration.status, 201);
  const registered = await registration.json();
  assert.deepEqual(Object.keys(registered), ["user"]);
  assert.deepEqual(Object.keys(registered.user).sort(), [
    "active",
    "email",
    "id",
    "name",
    "role",
  ]);
  assert.equal(registered.user.role, "STUDENT");
  assert.equal(registered.user.active, true);
  report.fixture.auth = { userId: registered.user.id, registrationStatus: 201 };
  start(
    "web",
    process.execPath,
    [
      "node_modules/vite/bin/vite.js",
      "--host",
      "127.0.0.1",
      "--port",
      String(ports.web),
      "--strictPort",
    ],
    path.join(root, "web"),
    { VITE_API_URL: gateway },
  );
  await ready(web);
  browser = await chromium.launch({ headless: true });
  report.browser = browser.version();
  page = await browser.newPage({
    viewport: { width: 1440, height: 1000 },
    acceptDownloads: true,
  });
  page.setDefaultTimeout(15000);
  page.on("download", (download) => {
    report.downloads.push({
      flow: currentFlow,
      filename: download.suggestedFilename(),
    });
  });
  page.on("pageerror", (e) => report.pageErrors.push(e.message));
  const requestFlows = new WeakMap();
  const requestStatuses = new WeakMap();
  page.on("request", (r) => {
    requestFlows.set(r, currentFlow);
    if (["fetch", "xhr"].includes(r.resourceType()))
      report.requests.push({
        flow: currentFlow,
        method: r.method(),
        url: r.url(),
      });
  });
  page.on("requestfailed", (r) => {
    if (["fetch", "xhr"].includes(r.resourceType()))
      report.failedRequests.push({
        flow: requestFlows.get(r),
        responseStatus: requestStatuses.get(r),
        method: r.method(),
        url: r.url(),
        error: r.failure()?.errorText,
      });
  });
  page.on("response", (r) => {
    requestStatuses.set(r.request(), r.status());
    if (["fetch", "xhr"].includes(r.request().resourceType()))
      report.network.push({
        flow: requestFlows.get(r.request()),
        method: r.request().method(),
        url: r.url(),
        status: r.status(),
      });
  });
  const apiResponse = (suffix, method = "GET") =>
    page.waitForResponse(
      (r) =>
        r.url().startsWith(`${gateway}${suffix}`) &&
        r.request().method() === method,
    );
  await flow("catalogo", async () => {
    const res = apiResponse("/catalog/filter");
    await page.goto(`${web}/catalog`);
    assert.equal((await res).status(), 200);
    await page.getByText("Asignatura QA268", { exact: true }).first().waitFor();
    return { http: 200 };
  });
  await flow("login", async () => {
    await page.goto(`${web}/login`);
    await page.getByLabel("Correo electrónico").fill(credentials.email);
    await page
      .getByLabel("Contraseña", { exact: true })
      .fill(credentials.password);
    const res = apiResponse("/auth/login", "POST");
    await page.getByRole("button", { name: "Ingresar", exact: true }).click();
    const r = await res;
    assert.equal(r.status(), 200);
    const body = await r.json();
    const claims = verify(body.accessToken, publicKey, {
      algorithms: ["RS256"],
      issuer,
      audience,
    });
    assert.equal(claims.sub, registered.user.id);
    assert.equal(claims.email, registered.user.email);
    assert.equal(claims.role, registered.user.role);
    assert.equal(claims.exp - claims.iat, body.expiresIn);
    assert.equal(body.expiresIn, 3600);
    assert.equal(body.tokenType, "Bearer");
    assert.deepEqual(body.user, registered.user);
    assert.equal(Object.hasOwn(claims, "mock"), false);
    // S3-08 conectará el transporte del JWT. Mientras tanto, el runner aporta el JWT real
    // únicamente al POST protegido: no simula respuestas ni cambia el backend.
    await page.route(gateway + "/materials", async (route) => {
      const request = route.request();
      if (request.method() !== "POST") return route.continue();
      await route.continue({
        headers: {
          ...request.headers(),
          authorization: "Bearer " + body.accessToken,
        },
      });
    });
    report.fixture.authorizationTransport =
      "JWT del login real añadido por Playwright solo a POST /materials; transporte Web S3-08 pendiente.";
    await page
      .getByText("Inicio de sesión exitoso.", { exact: true })
      .waitFor();
    assert.equal(
      await page.evaluate(() => localStorage.length + sessionStorage.length),
      0,
    );
    return {
      http: 200,
      signatureVerified: true,
      identityMatchesRegistration: true,
      sessionPersisted: false,
    };
  });
  const title = `Regresion268 ${runId}`;
  report.fixture.title = title;
  // PDF mínimo válido, generado localmente, sin datos personales.
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 4 0 R >>",
    "<< /Length 0 >>\nstream\n\nendstream",
  ];
  let pdfText = "%PDF-1.4\n";
  const offsets = [0];
  for (let i = 0; i < objects.length; i++) {
    offsets.push(Buffer.byteLength(pdfText));
    pdfText += `${i + 1} 0 obj\n${objects[i]}\nendobj\n`;
  }
  const xref = Buffer.byteLength(pdfText);
  pdfText += `xref\n0 5\n0000000000 65535 f \n${offsets
    .slice(1)
    .map((x) => String(x).padStart(10, "0") + " 00000 n \n")
    .join("")}trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  const pdf = Buffer.from(pdfText);
  fs.writeFileSync(path.join(out, "fixture.pdf"), pdf);
  let materialId, missingMaterialId;
  await flow("subida", async () => {
    // S3-07 mantiene la sesión en memoria: navegar mediante React Router.
    // page.goto recargaría la aplicación y volvería al login correctamente.
    await page
      .getByRole("link", { name: "Subir material", exact: true })
      .click();
    await page.waitForURL(`${web}/materials/upload`);
    await page.getByLabel("Título", { exact: true }).fill(title);
    await page
      .getByLabel(/Descripción/)
      .fill("Documento sintético para validar integración Web Gateway.");
    await page.getByLabel("Año", { exact: true }).fill("2026");
    await page
      .getByLabel("Universidad", { exact: true })
      .selectOption(university.id);
    await page.getByLabel("Carrera", { exact: true }).selectOption(career.id);
    await page
      .getByLabel("Asignatura", { exact: true })
      .selectOption(subject.id);
    await page
      .getByLabel("Selecciona tu archivo", { exact: true })
      .setInputFiles({
        name: "regresion268.pdf",
        mimeType: "application/pdf",
        buffer: pdf,
      });
    await page
      .getByRole("button", { name: "Revisar material", exact: true })
      .click();
    const res = apiResponse("/materials", "POST");
    await page
      .getByRole("button", { name: "Subir material", exact: true })
      .click();
    const r = await res;
    const body = await r.json();
    assert.equal(r.status(), 201, JSON.stringify(body));
    materialId = body.data.id;
    report.fixture.materialId = materialId;
    const persisted = await material.material.findUniqueOrThrow({
      where: { id: materialId },
    });
    assert.equal(persisted.uploaderId, registered.user.id);
    assert.equal(body.data.status, "PENDING_REVIEW");
    await page
      .getByText(
        "Material enviado a revisión (estado: PENDING_REVIEW). Aún no está publicado.",
        { exact: true },
      )
      .waitFor();
    const version = await material.materialVersion.findFirstOrThrow({
      where: { materialId },
    });
    assert.equal(version.versionNumber, 1);
    assert.equal(version.createdBy, registered.user.id);
    await storage.statObject("qa-materials", version.storageKey);
    return {
      http: 201,
      materialId,
      initialStatus: body.data.status,
      version: 1,
      objectExists: true,
    };
  });
  // Preparación explícita de fixture: no hay moderación implementada.
  await material.material.update({
    where: { id: materialId },
    data: { status: "PUBLISHED" },
  });
  report.fixture.publication =
    "Actualización directa solo en la base desechable; moderación fuera de alcance.";
  await flow("listado", async () => {
    const res = apiResponse("/materials?");
    await page
      .getByRole("navigation")
      .getByRole("link", { name: "Biblioteca", exact: true })
      .click();
    await page.waitForURL(`${web}/library`);
    const r = await res;
    assert.equal(r.status(), 200);
    assert.ok((await r.json()).items.some((x) => x.id === materialId));
    await page.getByText(title, { exact: true }).first().waitFor();
    return { http: 200, materialId };
  });
  await flow("detalle", async () => {
    const res = apiResponse(`/materials/${materialId}`);
    const card = page.getByRole("link").filter({ hasText: title });
    assert.equal(await card.getAttribute("href"), `/material/${materialId}`);
    await card.click();
    await page.waitForURL(`${web}/material/${materialId}`);
    const r = await res;
    assert.equal(r.status(), 200);
    assert.equal((await r.json()).id, materialId);
    await page.getByRole("heading", { name: title, exact: true }).waitFor();
    return { http: 200, materialId };
  });
  await flow("calidad-favoritos", async () => {
    await page
      .getByText("Aún no hay calificaciones para este material.", {
        exact: true,
      })
      .waitFor();
    await page
      .getByText("No puedes calificar tu propio material.", { exact: true })
      .waitFor();
    const favoritePath = `/quality/materials/${materialId}/favorite`;
    const favorites = () => apiResponse("/quality/favorites/me?");
    await page
      .getByRole("button", { name: "Agregar a favoritos", exact: true })
      .waitFor();
    const added = apiResponse(favoritePath, "PUT");
    const afterAdd = favorites();
    await page
      .getByRole("button", { name: "Agregar a favoritos", exact: true })
      .click();
    assert.equal((await added).status(), 201);
    const saved = await afterAdd;
    assert.equal(saved.status(), 200);
    assert.ok(
      (await saved.json()).items.some((item) => item.materialId === materialId),
    );
    await page
      .getByText("Material agregado a favoritos.", { exact: true })
      .waitFor();
    const removed = apiResponse(favoritePath, "DELETE");
    const afterRemove = favorites();
    await page
      .getByRole("button", { name: "Quitar de favoritos", exact: true })
      .click();
    assert.equal((await removed).status(), 204);
    const remaining = await afterRemove;
    assert.equal(remaining.status(), 200);
    assert.ok(
      !(await remaining.json()).items.some(
        (item) => item.materialId === materialId,
      ),
    );
    await page
      .getByText("Material quitado de favoritos.", { exact: true })
      .waitFor();
    assert.equal(await page.getByRole("alert").count(), 0);
    return { materialId, added: 201, removed: 204, persistedReads: true };
  });
  await flow("descarga", async () => {
    const res = apiResponse(`/materials/${materialId}/download`);
    const pending = page.waitForEvent("download");
    await page.getByRole("button", { name: /Descargar material/ }).click();
    const download = await pending;
    const r = await res;
    assert.equal(r.status(), 200);
    const disposition = r.headers()["content-disposition"];
    assert.ok(disposition);
    await download.saveAs(path.join(out, "descarga.pdf"));
    const saved = fs.readFileSync(path.join(out, "descarga.pdf"));
    assert.deepEqual(saved, pdf);
    return {
      http: 200,
      filename: download.suggestedFilename(),
      contentDisposition: disposition,
      bytes: saved.length,
      sha256: createHash("sha256").update(saved).digest("hex"),
    };
  });
  await flow("sesion-recarga", async () => {
    await page
      .getByRole("navigation")
      .getByRole("link", { name: "Biblioteca", exact: true })
      .click();
    await page.waitForURL(`${web}/library`);
    await page
      .getByRole("button", { name: "Cerrar sesión", exact: true })
      .waitFor();
    await page.getByText(title, { exact: true }).first().waitFor();
    await page.reload();
    await page.waitForURL(`${web}/login`);
    await page
      .getByRole("heading", { name: "Ingresar", exact: true })
      .waitFor();
    assert.equal(
      await page
        .getByRole("button", { name: "Cerrar sesión", exact: true })
        .count(),
      0,
    );
    return { sessionPersisted: false, privateRouteRedirectsToLogin: true };
  });
  await flow("busqueda", async () => {
    await page.goto(`${web}/search`);
    await page.getByLabel("Buscar materiales", { exact: true }).fill(runId);
    const res = apiResponse("/search?");
    await page.getByRole("button", { name: "Buscar", exact: true }).click();
    const r = await res;
    assert.equal(r.status(), 200);
    assert.ok((await r.json()).results.some((x) => x.id === materialId));
    await page.getByText(title, { exact: true }).first().waitFor();
    return { http: 200, materialId };
  });
  // #267: activar los escenarios adicionales con QA_MATERIAL_NAVIGATION=1.
  if (process.env.QA_MATERIAL_NAVIGATION === "1") {
    await flow("busqueda-detalle-descarga", async () => {
      const card = page.getByRole("link").filter({ hasText: title });
      assert.equal(await card.getAttribute("href"), `/material/${materialId}`);
      const detailResponse = apiResponse(`/materials/${materialId}`);
      await card.click();
      await page.waitForURL(`${web}/material/${materialId}`);
      assert.equal((await detailResponse).status(), 200);
      await page.getByRole("heading", { name: title, exact: true }).waitFor();
      const response = apiResponse(`/materials/${materialId}/download`);
      const pending = page.waitForEvent("download");
      await page.getByRole("button", { name: /Descargar material/ }).click();
      const download = await pending;
      assert.equal((await response).status(), 200);
      await download.saveAs(path.join(out, "busqueda-descarga.pdf"));
      assert.deepEqual(
        fs.readFileSync(path.join(out, "busqueda-descarga.pdf")),
        pdf,
      );
      return { http: 200, materialId, bytes: pdf.length };
    });
    const version = await material.materialVersion.findFirstOrThrow({
      where: { materialId },
    });
    // Se elimina únicamente el objeto del fixture en el bucket desechable.
    await storage.removeObject("qa-materials", version.storageKey);
    await flow("descarga-404", async () => {
      const previousDownloads = report.downloads.length;
      const response = apiResponse(`/materials/${materialId}/download`);
      await page.getByRole("button", { name: /Descargar material/ }).click();
      assert.equal((await response).status(), 404);
      await page
        .getByRole("alert")
        .filter({
          hasText: "El material, la versión o el archivo no están disponibles.",
        })
        .waitFor();
      await page.getByRole("button", { name: /Reintentar descarga/ }).waitFor();
      await page.getByRole("heading", { name: title, exact: true }).waitFor();
      assert.equal(report.downloads.length, previousDownloads);
      return {
        http: 404,
        materialId,
        cause: "Objeto del fixture eliminado de MinIO",
      };
    });
    await storage.putObject(
      "qa-materials",
      version.storageKey,
      pdf,
      pdf.length,
      { "Content-Type": "application/pdf" },
    );
    await flow("descarga-reintento", async () => {
      const response = apiResponse(`/materials/${materialId}/download`);
      const pending = page.waitForEvent("download");
      await page.getByRole("button", { name: /Reintentar descarga/ }).click();
      const download = await pending;
      assert.equal((await response).status(), 200);
      await download.saveAs(path.join(out, "reintento.pdf"));
      assert.deepEqual(fs.readFileSync(path.join(out, "reintento.pdf")), pdf);
      assert.equal(
        await page
          .getByRole("alert")
          .filter({
            hasText:
              "El material, la versión o el archivo no están disponibles.",
          })
          .count(),
        0,
      );
      return { http: 200, materialId, bytes: pdf.length };
    });
    await flow("detalle-404", async () => {
      const missingId = randomUUID();
      missingMaterialId = missingId;
      const response = apiResponse(`/materials/${missingId}`);
      await page.goto(`${web}/material/${missingId}`);
      assert.equal((await response).status(), 404);
      await page
        .getByText("No encontramos este material", { exact: true })
        .waitFor();
      assert.equal(
        await page.getByRole("button", { name: /Descargar material/ }).count(),
        0,
      );
      await shot("detalle-404-mensaje");
      await page.getByRole("link", { name: /Volver al catálogo/ }).click();
      await page.waitForURL(`${web}/catalog`);
      await page
        .getByText("Asignatura QA268", { exact: true })
        .first()
        .waitFor();
      return { http: 404, missingId, returnToCatalog: true };
    });
  }
  assert.equal(report.pageErrors.length, 0);
  const expectedResponse = (r) =>
    (r.status >= 200 && r.status < 300) ||
    (process.env.QA_MATERIAL_NAVIGATION === "1" &&
      r.method === "GET" &&
      r.status === 404 &&
      ((r.flow === "descarga-404" &&
        new URL(r.url).origin === origin("gateway") &&
        new URL(r.url).pathname ===
          `/api/v1/materials/${materialId}/download`) ||
        (r.flow === "detalle-404" &&
          r.url === `${gateway}/materials/${missingMaterialId}`)));
  const expectedSessionRedirectAbort = (r) =>
    process.env.QA_MATERIAL_NAVIGATION === "1" &&
    r.flow === "sesion-recarga" &&
    r.method === "GET" &&
    r.url === `${gateway}/materials?page=1&pageSize=20`;
  assert.ok(
    report.network.every(expectedResponse),
    "No debe haber errores HTTP fuera de los escenarios 404 esperados",
  );
  // StrictMode puede cancelar GET del primer montaje. La misma consulta debe
  // completar en el mismo escenario, salvo el GET de biblioteca cancelado al
  // redirigir a login durante la recarga sin sesión. Chromium también puede
  // emitir ABORTED al cerrar el cuerpo vacío de DELETE 204 ya confirmado.
  // Ningún 502 de Quality es aceptable.
  assert.ok(
    report.failedRequests.every(
      (r) =>
        (r.method === "GET" ||
          (r.method === "DELETE" &&
            r.responseStatus === 204 &&
            r.url === `${gateway}/quality/materials/${materialId}/favorite`)) &&
        r.error === "net::ERR_ABORTED" &&
        (report.network.some(
          (completed) =>
            completed.url === r.url &&
            completed.method === r.method &&
            completed.flow === r.flow &&
            expectedResponse(completed),
        ) ||
          expectedSessionRedirectAbort(r)),
    ),
    "Peticiones fallidas sin recuperación",
  );
  assert.ok(report.requests.length > 0);
  assert.ok(
    report.requests.every((r) => r.url.startsWith(gateway + "/")),
    "Todas las llamadas API deben ir por Gateway",
  );
  report.result = "PASS";
}
main()
  .catch((e) => {
    report.result = "FAIL";
    report.error = e.stack;
    console.error(e);
    process.exitCode = 1;
  })
  .finally(async () => {
    await browser?.close().catch(() => {});
    for (const client of clients) await client.$disconnect().catch(() => {});
    for (const child of children) {
      if (child.exitCode === null) {
        child.kill("SIGTERM");
        await Promise.race([
          new Promise((r) => child.once("exit", r)),
          pause(3000),
        ]);
        if (child.exitCode === null) child.kill("SIGKILL");
      }
    }
    for (const name of containers) {
      try {
        docker("rm", "--force", "--volumes", name);
        report.cleanup.push({ container: name, removed: true });
      } catch (e) {
        report.cleanup.push({ container: name, removed: false });
        report.result = "FAIL";
        process.exitCode = 1;
      }
    }
    if (keyDirectory) fs.rmSync(keyDirectory, { recursive: true, force: true });
    report.finishedAt = new Date().toISOString();
    fs.writeFileSync(
      path.join(out, "report.json"),
      JSON.stringify(report, null, 2) + "\n",
    );
    console.log(`${report.result}: ${path.join(out, "report.json")}`);
  });
