# Calificaciones 1–5: entrega adaptada a main

Base exacta: ApuntesUCT.zip, recibido el 28-11-2026. Incluye reportes y moderación; favoritos sigue en PR. Esta entrega sustituye el paquete anterior de calificaciones: no aplicar ambos.

## Alcance y archivos
Se reutilizan Auth access-context/tokenVersion, la ruta Gateway de Quality, Prisma y migraciones existentes. No se modifican Auth, Material, Gateway, esquema Prisma, migraciones, package-lock.json ni setup-app.ts. Se conserva el comportamiento existente de filtros y auditoría; el controlador de ratings tiene su filtro propio. No se añade otro filtro global.

Archivos nuevos: src/ratings en Quality (controlador, servicio, guard, dependencias REST, validación, esquemas Swagger, filtro local y pruebas), backend/test/quality-ratings.integration.cjs, .github/workflows/quality-ratings-tests.yml y esta guía.
Archivos existentes modificados: backend/quality-service/src/quality.module.ts (añade RatingsModule sin quitar ReportsModule ni ModerationModule); backend/quality-service/.env.example (dos orígenes); backend/package.json (añade test:ratings conservando los demás scripts).

El workflow nuevo tiene nombre/grupo de concurrencia propios: no modifica pr-tests.yml ni cancela sus jobs. El puerto PostgreSQL dinámico se consulta en step.env, nunca job.env. Si favoritos se integra antes, conservar FavoritesModule y su configuración al combinar esos tres archivos. No importar la versión antigua de Auth ni migraciones repetidas del paquete anterior.

## Contrato y flujo

| Método y ruta (prefijo /api/v1/quality) | Resultado |
| --- | --- |
| PUT /materials/{materialId}/ratings/me | 201 creación; 200 actualización o repetición |
| GET /materials/{materialId}/ratings/me | 200 propia; 404 inexistente/no visible |
| DELETE /materials/{materialId}/ratings/me | 204, incluso ausente o material oculto |
| GET /materials/{materialId}/ratings/summary | Público; count y average; vacío: 0 y null |

Las operaciones propias autentican el Bearer vía Auth y usan el usuario actual verificado. PUT/GET y resumen consultan Material por REST; sólo PUBLISHED. PUT prohíbe valorar material propio incluso ADMIN. No se aceptan userId, role ni campos desconocidos. Score entero numérico 1..5; comment opcional/null hasta 2000 caracteres. Omitir comment elimina el anterior.

Una transacción y bloqueo PostgreSQL por usuario/material serializan PUT/DELETE; unique(materialId,userId) y CHECK 1..5 ya existen. PUT idéntico conserva id y fechas. PUT distinto actualiza la misma fila. Resumen calcula count y average en una consulta; redondea a dos decimales. DELETE sólo usa Quality y Auth, sin depender de Material. Las notas se conservan al retirar/republicar, pero lecturas y PUT quedan ocultos mientras no esté publicado.

Timeout/interrupción al leer el cuerpo de Auth/Material -> 503. JSON recibido completo inválido -> 502. Se incluyen pruebas HTTP reales para ambos servicios. No existe transacción distribuida con Material: la visibilidad se comprueba durante cada solicitud, sin asegurar atomicidad frente a un retiro posterior concurrente.

## Integrar
Con trabajo guardado, desde la raíz:
```powershell
git switch main
git pull --ff-only
git switch -c feature/calificaciones_quality
```
Copiar las rutas del paquete. Alternativamente aplicar cambios.patch desde la raíz (no usar ambas opciones):
```powershell
git apply --check cambios.patch
git apply cambios.patch
```
Si ya tenías una rama con la entrega anterior, lo más sencillo es crear una nueva desde main y aplicar sólo esta entrega. No sobrescribir main con archivos del paquete antiguo.

ARCHIVOS_MODIFICADOS.json y LEER_PRIMERO.txt son guías; no necesitan commit. Si main avanzó, combinar quality.module.ts, package.json y .env.example conservando las incorporaciones del equipo.

## Configuración
En quality-service/.env:
```dotenv
QUALITY_RATINGS_AUTH_URL=http://127.0.0.1:3001
QUALITY_RATINGS_MATERIAL_URL=http://127.0.0.1:3003
```
Usar nombres de servicio en Docker y HTTPS en producción. Mantener las variables existentes de reportes/moderación. Gateway y Auth conservan la configuración ya integrada en main. No se añade una migración de calificaciones.

## Pruebas desde backend (PowerShell)
```powershell
npm ci
npm run prisma:generate --workspace=auth-service --workspace=material-service --workspace=quality-service
npm run build --workspace=auth-service --workspace=material-service --workspace=quality-service --workspace=api-gateway
```
Con las conexiones locales reales, puedes reutilizar las de reportes SI están definidas en esa misma terminal:
```powershell
$env:RATINGS_TEST_AUTH_DATABASE_URL = $env:REPORTS_TEST_AUTH_DATABASE_URL
$env:RATINGS_TEST_MATERIAL_DATABASE_URL = $env:REPORTS_TEST_MATERIAL_DATABASE_URL
$env:RATINGS_TEST_QUALITY_DATABASE_URL = $env:REPORTS_TEST_QUALITY_DATABASE_URL
'RATINGS_TEST_AUTH_DATABASE_URL','RATINGS_TEST_MATERIAL_DATABASE_URL','RATINGS_TEST_QUALITY_DATABASE_URL' | ForEach-Object {
  if (-not [Environment]::GetEnvironmentVariable($_)) { throw "Falta configurar $_" }
}
npm run test:ratings
npm run test:reports
npm run test:moderation
npm run test:ci --workspace=quality-service
npm run test:e2e --workspace=quality-service
npm run lint --workspace=quality-service
$env:QUALITY_TEST_DATABASE_URL = $env:RATINGS_TEST_QUALITY_DATABASE_URL
npm run test:integration --workspace=quality-service
npm run test:api-docs
```
La integración crea esquemas temporales en auth_db/material_db/quality_db y servidores locales en puertos libres. No necesita MinIO. Usa fixtures LINK publicados de otro autor y RETIRED para retirados. No modifica las tablas habituales. Las pruebas no migran public del entorno de desarrollo; para ejecución habitual mantener las migraciones de main aplicadas.

## Comprobación manual
Con Gateway/Auth/Material/Quality iniciados, una cuenta activa y material PUBLISHED ajeno:
1. Consultar GET summary sin token: count=0, average=null si no hay notas.
2. PUT me con Bearer y {"score":5,"comment":"Útil"}: 201.
3. Repetir mismo PUT: 200 y mismas fechas/id.
4. PUT {"score":3}: 200, mismo id, comentario null y promedio actualizado.
5. GET me: nota propia. Otra cuenta no puede leerla como propia.
6. DELETE me dos veces: 204 ambos. Summary vuelve a 0/null si era la única nota.
7. Score 0,6,1.5 o "5": 400. Sin token en me:401. PUT propio:403. Material no publicado o inexistente en PUT/GET/summary:404.

## PR sugerido
Título: feat(quality): calificaciones propias 1–5 y resumen público
Descripción: añade PUT/GET/DELETE de nota propia y resumen público conforme S3-04, reutilizando identidad y rutas existentes de main. Controla rango, duplicados, autoría, visibilidad, concurrencia e idempotencia; distingue timeout de cuerpo y JSON inválido. Sin nuevas migraciones ni cambios de Auth/Material/Gateway. Adjuntar resultados locales y esperar checks remotos del commit final.
