# Regresión final de Backend — Sprint 3

## Flujo y alcance

1. Iniciar PostgreSQL y MinIO exclusivos de pruebas.
2. Generar Prisma y compilar; abortar si falla para no probar dist antiguo.
3. Crear esquemas aleatorios Auth/Catalog y arrancar Catalog real. Las suites
   de Material/Quality crean y limpian sus propios esquemas.
4. Ejecutar unitarias y E2E Auth, Quality, Material, Search y Gateway.
5. Ejecutar integraciones Auth/Material/Gateway, moderación, reportes, favoritos,
   calificaciones, reputación, ranking y persistencia Quality.
6. Revisar contratos OpenAPI/Postman, lint y evidencia; registrar los defectos.

Se reutilizan todas las suites de los cuatro servicios solicitados. Gateway se
incluye porque interviene en los recorridos públicos; Catalog se compila y arranca
para la integración de subida. No se modifican reglas de negocio, migraciones ni
dependencias. Los tests nuevos comprueban el procesado de resultados del ejecutor.

## Integración de archivos

Copia `archivos/` del paquete sobre la raíz de tu rama, respetando rutas. Si tienes
cambios posteriores, aplica el diff manualmente. En backend/package.json sólo se
añaden `test:regression` y `test:regression-runner`; no cambies package-lock.json.
La carpeta `evidencia/` del paquete es el resultado local, no código para copiar.

## Ejecución en Windows / PowerShell

Requisitos: Node 24, npm, Docker Desktop con contenedores Linux y Compose.
Desde la raíz del repositorio:

```powershell
git status
docker compose version
docker compose -p backend-regression -f deploy/testing/regression.compose.yml up -d --build --wait
docker compose -p backend-regression -f deploy/testing/regression.compose.yml ps
cd backend
npm ci
```

Detente si un comando falla. La primera compilación de MinIO tarda varios minutos;
usa el Dockerfile y la revisión que fija el repositorio. Los puertos del host son
55432 para PostgreSQL y 59000 para MinIO. Son servicios separados del entorno de
desarrollo; no usan sus volúmenes. Si hay conflicto, cambia el puerto de Compose
y la variable correspondiente.

En la misma terminal:

```powershell
$env:REGRESSION_TEST_AUTH_DATABASE_URL = 'postgresql://regression:regression-disposable@127.0.0.1:55432/auth_db'
$env:REGRESSION_TEST_MATERIAL_DATABASE_URL = 'postgresql://regression:regression-disposable@127.0.0.1:55432/material_db'
$env:REGRESSION_TEST_QUALITY_DATABASE_URL = 'postgresql://regression:regression-disposable@127.0.0.1:55432/quality_db'
$env:REGRESSION_TEST_CATALOG_DATABASE_URL = 'postgresql://regression:regression-disposable@127.0.0.1:55432/catalog_db'
$env:REGRESSION_MINIO_ENDPOINT = '127.0.0.1'
$env:REGRESSION_MINIO_PORT = '59000'
$env:REGRESSION_MINIO_ACCESS_KEY = 'regression-minio'
$env:REGRESSION_MINIO_SECRET_KEY = 'regression-minio-disposable'

npm run test:regression
$LASTEXITCODE
```

Esas credenciales son sólo del Compose desechable. No uses conexiones de producción
ni cambies tus .env. El ejecutor sólo acepta conexiones locales a las cuatro bases
indicadas. Asigna automáticamente los prefijos MODERATION_TEST_*, REPORTS_TEST_*,
FAVORITES_TEST_*, RATINGS_TEST_*, REPUTATION_TEST_* y SEARCH_QUALITY_TEST_*.
Material recibe su opción VM Modules automáticamente.

## Interpretación

Resultado aceptable: **exit code 0, summary.status PASS, cero fallos/omisiones,
todos los comandos presentes y cero errores de limpieza**. No se fijan cantidades
de tests que queden obsoletas al añadir suites a main.

Si MinIO no responde, se ejecutan las suites independientes y las tres integraciones
Material de BD; las cuatro de almacenamiento se registran BLOCKED. El resultado
global es FAIL/exit 1, nunca un verde por omitir pruebas. Si MinIO está disponible
pero sus credenciales son incorrectas, las integraciones fallan y conservan logs.

El ejecutor continúa tras fallos de tests para reunir evidencia. No continúa tras
fallos de compilación o preparación de las bases. Cada comando tiene un límite de
cinco minutos; el job CI tiene 45 minutos. Una interrupción requiere limpiar el
Compose antes de iniciar otra ejecución.

## Evidencia

Cada ejecución crea backend/regression-results/regression_<uuid>/ con summary.json,
logs por comando, catalog.log y resultados JSON Jest. Registra UTC, Node, plataforma,
commit/estado Git si existen y SHA-256 del árbol Backend (sin .env, claves,
node_modules, dist, coverage ni resultados estándar).

La carpeta queda ignorada por Git. Compártela como artifact/ZIP y referencia su
runId en el PR. Las URLs PostgreSQL, JWT y claves PEM se filtran; revisa los logs
antes de compartirlos por si pruebas nuevas imprimen otro tipo de secreto.

Los conteos son por ejecución: Material unitarias incluye E2E y se ejecuta además
su comando E2E; Node también cuenta tests contenedores. No sumar como casos únicos
ni usar el total como porcentaje de cobertura.

## Matriz de criterios

| Criterio | Evidencia principal | Alcance |
|---|---|---|
| Registro/login/JWT real | Auth auth.e2e-spec.ts, registration.integration.cjs, verificadores | Registro/login usan PostgreSQL; otras suites Auth usan mocks |
| STUDENT/MODERATOR/ADMIN | Moderación, reportes, favoritos, ratings, admin Material, Gateway | JWT firmados; varias suites emiten tokens con el servicio real sin login HTTP |
| Aprobación/rechazo/publicación/retiro | quality-moderation.integration.cjs | HTTP y PostgreSQL reales; almacenamiento sustituido en esa suite |
| No publicados fuera de Search | Moderación y search-quality.integration.cjs | Material/Quality reales; Catalog fixture HTTP en ranking |
| Favoritos/calificaciones/reputación | quality-{favorites,ratings,reputation}.integration.cjs | Incluye concurrencia, cambios y errores |
| Texto/filtros/orden/paginación | Search unitarias/E2E, Gateway Search, Search–Quality | Catalog real se comprueba aparte en subida |
| Subida/descarga/versionado/bytes | Siete integraciones Material y Jest/E2E | Cuatro suites requieren MinIO real; Jest verde no las reemplaza |
| Migraciones y persistencia | Auth, Quality/Material persistence | Esquemas aislados; las tablas habituales no se usan |
| Quality lento vía Gateway | search-quality.integration.cjs | Proxy real; >5 s, timeout antes/después de cabeceras |

## Fallos y cierre

Abrir el log FAIL/BLOCKED, registrar esperado/obtenido, impacto y reproducción.
Distinguir fallo de producto, fixture desactualizada y problema de entorno. Corregir
la causa, repetir la suite y luego la regresión completa sobre el commit final.
No borrar migraciones, omitir pruebas ni debilitar aserciones para conseguir verde.

Desde la raíz (cd .. si estás en backend), limpiar al terminar:

```powershell
docker compose -p backend-regression -f deploy/testing/regression.compose.yml down -v --remove-orphans
```

El workflow backend-final-regression.yml ejecuta lo mismo en PRs Backend a main
y mediante workflow_dispatch, conserva artifacts 14 días y limpia los servicios
incluso si falla. Es adicional a los workflows existentes. La evidencia local
no reemplaza la ejecución CI ni la aprobación del revisor.
