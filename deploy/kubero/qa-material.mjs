// Crea (o limpia) un material QA publicado persistente para verify-public.mjs.
// Se ejecuta DENTRO del contenedor material (CommonJS por stdin):
//   docker compose exec -T -e QA_ACTION=create material node - < qa-material.mjs
//   docker compose exec -T -e QA_ACTION=cleanup -e QA_ID=<id> material node - < qa-material.mjs
const { PrismaClient } = require('.prisma/material-client');
const { Client } = require('minio');
const { createHash, randomBytes, randomUUID } = require('node:crypto');

const prisma = new PrismaClient();
const storage = new Client({
  endPoint: process.env.MINIO_ENDPOINT,
  port: Number(process.env.MINIO_PORT),
  useSSL: process.env.MINIO_USE_SSL === 'true',
  accessKey: process.env.MINIO_ACCESS_KEY,
  secretKey: process.env.MINIO_SECRET_KEY,
});
const bucket = process.env.MINIO_BUCKET;

async function run() {
  if (process.env.QA_ACTION === 'cleanup') {
    const id = (process.env.QA_ID ?? '').trim();
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id)) {
      throw new Error('QA_ID ausente o inválido; no se borra nada.');
    }
    // Comprobar que el registro existe y pertenece al fixture QA antes de borrar.
    // Sin este filtro, un ID ausente haría deleteMany sin where y borraría todo.
    const material = await prisma.material.findUnique({
      where: { id },
      select: { id: true, uploaderId: true, title: true },
    });
    if (!material) return;
    if (material.uploaderId !== id || !/^QA /.test(material.title)) {
      throw new Error('El material no pertenece al fixture QA; no se borra.');
    }
    await prisma.materialVersion.deleteMany({ where: { materialId: id } });
    await prisma.material.deleteMany({ where: { id } });
    await storage.removeObject(bucket, 'smoke/' + id);
    return;
  }
  const token = 'qa' + randomBytes(8).toString('hex');
  const id = randomUUID();
  const key = 'smoke/' + id;
  const body = Buffer.from('%PDF-1.4\nQA fixture\n%%EOF\n');
  await storage.putObject(bucket, key, body, body.length, { 'Content-Type': 'application/pdf' });
  const type = await prisma.materialType.findUniqueOrThrow({ where: { name: 'DOCUMENT' } });
  await prisma.material.create({
    data: {
      id,
      uploaderId: id,
      subjectId: id,
      materialTypeId: type.id,
      title: 'QA ' + token,
      academicYear: 2026,
      status: 'PUBLISHED',
      versions: {
        create: {
          versionNumber: 1,
          storageKey: key,
          originalFilename: 'qa.pdf',
          mimeType: 'application/pdf',
          fileSize: BigInt(body.length),
          checksum: createHash('sha256').update(body).digest('hex'),
          createdBy: id,
        },
      },
    },
  });
  process.stdout.write(JSON.stringify({ id, token }));
}

run()
  .finally(() => prisma.$disconnect())
  .catch((error) => {
    console.error(error);
    process.exitCode = 1;
  });