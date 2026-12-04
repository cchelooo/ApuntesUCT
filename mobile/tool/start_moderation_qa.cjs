const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const net = require("node:net");
const assert = require("node:assert/strict");
const { spawn, execFileSync } = require("node:child_process");
const { randomUUID, generateKeyPairSync } = require("node:crypto");

const root = path.resolve(__dirname, "../..");
const backend = path.join(root, "backend");

const { PrismaClient: Auth } = require(
  path.join(backend, "node_modules/.prisma/auth-client"),
);
const { PrismaClient: Catalog } = require(
  path.join(backend, "node_modules/.prisma/catalog-client"),
);
const { PrismaClient: Material } = require(
  path.join(backend, "material-service/node_modules/.prisma/material-client"),
);
const { Client } = require(path.join(backend, "node_modules/minio"));

const out = path.resolve(
  process.env.QA_OUTPUT_DIR || fs.mkdtempSync(path.join(os.tmpdir(), "qa433-")),
);
fs.mkdirSync(out, { recursive: true, mode: 0o700 });

const runId = `qa433-${randomUUID().slice(0, 8)}`;
const containers = [];
const children = [];
const clients = [];

const report = {
  issue: 433,
  startedAt: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], {
    cwd: root,
    encoding: "utf8",
  }).trim(),
  platform: `${os.platform()} ${os.release()}`,
  node: process.version,
  health: {},
  images: {},
  cleanup: [],
};

let stopRequested = false;
const stopSignal = new Promise((resolve) => {
  for (const signal of ["SIGINT", "SIGTERM"]) {
    process.once(signal, () => {
      stopRequested = true;
      resolve();
    });
  }
});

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
  for (let n = 0; n < 80; n++) {
    if (stopRequested) throw new Error("Preparacion interrumpida");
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

function buildSamplePdf() {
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
  return Buffer.from(pdfText);
}

async function main() {
  console.log(`Evidencia: ${out}`);
  const pgName = `${runId}-postgres`;
  const minioName = `${runId}-minio`;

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
      process.env.QA_MINIO_IMAGE || "apuntesuct/kubero-minio:local",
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
      docker("exec", pgName, "pg_isready", "-U", "qa", "-d", "qa");
      break;
    } catch {
      await pause(500);
    }
  }

  docker("exec", pgName, "createdb", "-U", "qa", "quality_db");
  const db = (service) =>
    `postgresql://qa:qa-disposable@127.0.0.1:${pgPort}/${service === "quality" ? "quality_db?schema=public" : `qa?schema=${service}`}`;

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
          stdio: ["ignore", migrationFd, migrationFd],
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

  const auth = new Auth({ datasources: { db: { url: db("auth") } } });
  const catalog = new Catalog({ datasources: { db: { url: db("catalog") } } });
  const material = new Material({
    datasources: { db: { url: db("material") } },
  });
  clients.push(auth, catalog, material);

  const university = await catalog.university.create({
    data: { name: "Universidad QA433", code: `${runId}-u` },
  });
  const career = await catalog.career.create({
    data: {
      name: "Carrera QA433",
      code: `${runId}-c`,
      universityId: university.id,
    },
  });
  const subject = await catalog.subject.create({
    data: {
      name: "Asignatura QA433",
      code: `${runId}-s`,
      careerId: career.id,
    },
  });

  const ports = {};
  for (const name of [
    "gateway",
    "auth",
    "catalog",
    "material",
    "quality",
    "search",
  ]) {
    ports[name] = await freePort();
  }

  const origin = (name) => `http://127.0.0.1:${ports[name]}`;
  const gateway = `${origin("gateway")}/api/v1`;
  const androidGateway = gateway.replace("127.0.0.1", "10.0.2.2");

  const authKeys = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const serviceKeys = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const privateKeyPath = path.join(out, "private.pem");
  fs.writeFileSync(
    privateKeyPath,
    authKeys.privateKey.export({ type: "pkcs8", format: "pem" }),
    { mode: 0o600 },
  );

  const common = {
    NODE_ENV: "development",
    JWT_PRIVATE_KEY_PATH: privateKeyPath,
    JWT_ACCESS_PUBLIC_KEY: authKeys.publicKey.export({
      type: "spki",
      format: "pem",
    }),
    JWT_ISSUER: "apuntesuct-qa",
    JWT_AUDIENCE: "apuntesuct-mobile-qa",
    QUALITY_SERVICE_PRIVATE_KEY: serviceKeys.privateKey.export({
      type: "pkcs8",
      format: "pem",
    }),
    QUALITY_SERVICE_PUBLIC_KEY: serviceKeys.publicKey.export({
      type: "spki",
      format: "pem",
    }),
    QUALITY_MODERATION_ENABLED: "true",
    QUALITY_WORKER_ENABLED: "true",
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
    const env = {
      ...common,
      PORT: String(ports[service]),
      DATABASE_URL: db(service),
      AUTH_INTERNAL_URL: origin("auth"),
      MATERIAL_INTERNAL_URL: origin("material"),
      QUALITY_INTERNAL_URL: origin("quality"),
      QUALITY_REPORTS_AUTH_URL: origin("auth"),
      QUALITY_REPORTS_MATERIAL_URL: origin("material"),
      AUTH_SERVICE_URL: origin("auth"),
      CATALOG_SERVICE_URL: `${origin("catalog")}/api/v1`,
      MATERIAL_SERVICE_URL: origin("material"),
      QUALITY_SERVICE_URL: origin("quality"),
      SEARCH_SERVICE_URL: origin("search"),
    };
    if (service === "material") {
      Object.assign(env, {
        MATERIAL_LOCAL_AUTHOR_ENABLED: "false",
        MINIO_ENDPOINT: "127.0.0.1",
        MINIO_PORT: String(minioPort),
        MINIO_USE_SSL: "false",
        MINIO_BUCKET: "qa-materials",
        MINIO_ACCESS_KEY: "qa-minio",
        MINIO_SECRET_KEY: "qa-disposable-minio",
      });
    }
    start(service, process.execPath, [entry], path.join(backend, folder), env);
    const healthPath =
      service === "catalog"
        ? "/health"
        : service === "quality"
          ? "/health"
          : "/api/v1/health";
    report.health[service] = await ready(`${origin(service)}${healthPath}`);
  }

  const modUsername = `mod-${runId}-m`;
  const studentUsername = `est-${runId}-1`;
  const modCredentials = {
    email: `${modUsername}@uct.cl`,
    password: randomUUID(),
  };
  const studentCredentials = {
    email: `${studentUsername}@alu.uct.cl`,
    password: randomUUID(),
  };
  const uploaderCredentials = {
    email: `autor-${runId}-2@alu.uct.cl`,
    password: randomUUID(),
  };

  async function register(credentials, name) {
    const response = await fetch(`${gateway}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ ...credentials, name }),
    });
    assert.equal(response.status, 201, await response.text());
  }

  async function login(credentials, role) {
    const response = await fetch(`${gateway}/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(credentials),
    });
    assert.equal(response.status, 200);
    const session = await response.json();
    assert.equal(session.user.role, role);
    return session;
  }

  await register(modCredentials, "Moderador QA433");
  await auth.user.update({
    where: { email: modCredentials.email },
    data: { role: "MODERATOR" },
  });
  await register(studentCredentials, "Estudiante QA433");
  await register(uploaderCredentials, "Autor de materiales QA433");
  await login(modCredentials, "MODERATOR");
  const studentSession = await login(studentCredentials, "STUDENT");
  const uploaderSession = await login(uploaderCredentials, "STUDENT");

  const pdf = buildSamplePdf();
  async function createMaterial(title, finalStatus) {
    const form = new FormData();
    for (const [k, v] of Object.entries({
      title,
      description: `Fixture ${title} para Issue #433`,
      year: "2026",
      type: "DOCUMENT",
      subjectId: subject.id,
      careerId: career.id,
    })) {
      form.set(k, v);
    }
    form.set(
      "file",
      new Blob([pdf], { type: "application/pdf" }),
      `${title}.pdf`,
    );
    const res = await fetch(`${gateway}/materials`, {
      method: "POST",
      headers: { Authorization: `Bearer ${uploaderSession.accessToken}` },
      body: form,
    });
    const body = await res.json();
    assert.equal(res.status, 201, JSON.stringify(body));
    const id = body.data.id;
    if (finalStatus !== "PENDING_REVIEW") {
      await material.material.update({
        where: { id },
        data: { status: finalStatus },
      });
    }
    return id;
  }

  const approveMatId = await createMaterial(
    "PendienteAprobar433",
    "PENDING_REVIEW",
  );
  const rejectMatId = await createMaterial(
    "PendienteRechazar433",
    "PENDING_REVIEW",
  );
  const verifyMatId = await createMaterial("PublicarVerificar433", "PUBLISHED");
  const retireMatId = await createMaterial("PublicarRetirar433", "PUBLISHED");
  const reportMatId = await createMaterial("MaterialReportado433", "PUBLISHED");

  const reportRes = await fetch(
    `${gateway}/quality/materials/${reportMatId}/reports`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${studentSession.accessToken}`,
        "Idempotency-Key": randomUUID(),
      },
      body: JSON.stringify({
        reason: "BROKEN_RESOURCE",
        details: "Enlace o archivo requiere revisión de moderación en #433",
      }),
    },
  );
  const createdReport = await reportRes.json();
  assert.equal(reportRes.status, 201, JSON.stringify(createdReport));
  assert.ok(createdReport.id, "El reporte de prueba debe tener un ID");

  const summary = {
    gateway,
    androidGateway,
    modUsername,
    modPassword: modCredentials.password,
    studentUsername,
    studentPassword: studentCredentials.password,
    approveMatId,
    rejectMatId,
    verifyMatId,
    retireMatId,
    reportId: createdReport.id,
  };

  report.result = "READY";
  fs.writeFileSync(
    path.join(out, "fixture.json"),
    JSON.stringify({ summary }, null, 2) + "\n",
    { mode: 0o600 },
  );
  console.log(
    `Gateway Android: ${androidGateway}. Datos de prueba en fixture.json.`,
  );
  await stopSignal;
}

main()
  .catch((e) => {
    report.result = "FAIL";
    report.error = e.message;
    console.error(e);
    process.exitCode = 1;
  })
  .finally(async () => {
    for (const client of clients) await client.$disconnect().catch(() => {});
    for (const child of children) {
      if (child.exitCode === null) {
        child.kill("SIGTERM");
        await Promise.race([
          new Promise((resolve) => child.once("exit", resolve)),
          pause(3000),
        ]);
        if (child.exitCode === null) child.kill("SIGKILL");
      }
    }
    for (const name of containers) {
      try {
        docker("rm", "--force", "--volumes", name);
        report.cleanup.push({ name, removed: true });
      } catch {
        process.exitCode = 1;
        report.cleanup.push({ name, removed: false });
      }
    }
    fs.rmSync(path.join(out, "private.pem"), { force: true });
    fs.rmSync(path.join(out, "fixture.json"), { force: true });
    report.finishedAt = new Date().toISOString();
    fs.writeFileSync(
      path.join(out, "report.json"),
      JSON.stringify(report, null, 2) + "\n",
    );
  });
