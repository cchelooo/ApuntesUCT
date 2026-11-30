# Implementación y pruebas: reputación de usuarios

Base: ApuntesUCT(4).zip, main con moderación, reportes, favoritos y calificaciones aprobados. Aplicar sólo este paquete a una rama actualizada; no reutilizar paquetes anteriores.

## Flujo de implementación

1. Actualizar main y crear una rama de reputación. Confirmar `git status` limpio.
2. Copiar los archivos de `archivos/` sobre la raíz respetando rutas, o aplicar `cambios.patch` con `git apply --check cambios.patch` y `git apply cambios.patch`. Son alternativas, no aplicar ambos.
3. Revisar los cambios compartidos: QualityModule conserva ModerationModule, ReportsModule, RatingsModule y FavoritesModule; MaterialsModule incorpora AuthorQualityController; package.json conserva los cuatro test scripts anteriores.
4. En `backend/quality-service/.env`, agregar `QUALITY_REPUTATION_MATERIAL_URL=http://localhost:3003` (usar el origen real del Material propio; HTTPS en producción). No subir .env ni secretos.
5. Instalar, generar y compilar. No hay nuevas migraciones ni modificaciones del esquema Prisma; las migraciones existentes deben estar aplicadas como en main.
6. Ejecutar cálculo/pruebas y revisar diff antes del PR. La CI nueva es `quality-reputation-tests.yml`; no reemplaza pr-tests.yml ni los otros workflows.

Desde backend, en PowerShell:

```powershell
npm ci
npm run prisma:generate --workspace=auth-service --workspace=material-service --workspace=quality-service
npm run build --workspace=auth-service --workspace=material-service --workspace=quality-service --workspace=api-gateway
```

## Prueba integral con PostgreSQL

Usa tres conexiones reales de desarrollo/pruebas a auth_db, material_db y quality_db. No requiere MinIO. El runner crea esquemas temporales aleatorios, aplica migraciones y los elimina al terminar. No requiere levantar los servicios HTTP: los inicia en puertos temporales.

Si ya configuraste RATINGS_TEST_* en esta misma terminal:

```powershell
$env:REPUTATION_TEST_AUTH_DATABASE_URL = $env:RATINGS_TEST_AUTH_DATABASE_URL
$env:REPUTATION_TEST_MATERIAL_DATABASE_URL = $env:RATINGS_TEST_MATERIAL_DATABASE_URL
$env:REPUTATION_TEST_QUALITY_DATABASE_URL = $env:RATINGS_TEST_QUALITY_DATABASE_URL
npm run test:reputation
```

Si esas variables no existen, asigna a REPUTATION_TEST_* las URLs reales del .env de cada servicio. No uses marcadores como `<puerto>` y no compartas credenciales en el PR.

Resultado de referencia: 11 pruebas, sin fallos ni skips. Comprueba creación y actualización de notas por HTTP, verificación/revocación, promedio ponderado, retiro/retorno a publicación, eliminación, aislamiento por autor, evidencia histórica, autocalificaciones históricas y fallos de dependencias. Las escrituras de estado/verified de las fixtures son preparación exclusiva de pruebas; no reemplazan el flujo de aprobación por HTTP.

## Regresiones

```powershell
npm run test:ci --workspace=quality-service --workspace=material-service
npm run test:e2e --workspace=quality-service
npm run lint --workspace=quality-service --workspace=material-service
npm run test:ratings
npm run test:reports
npm run test:moderation
npm run test:favorites
$env:QUALITY_TEST_DATABASE_URL = $env:REPUTATION_TEST_QUALITY_DATABASE_URL
npm run test:integration --workspace=quality-service
npm run test:api-docs
```

Cada test:ratings/reports/moderation/favorites necesita su propio prefijo *_TEST_* con las tres URLs, aunque sean las mismas conexiones. Todos usan esquemas aislados.

## Comprobación manual

Levantar Material, Quality y Gateway con la configuración habitual. Consultar, con un UUID real de autor:

```powershell
$gateway = 'http://localhost:3000'
$authorId = 'UUID-REAL-DEL-AUTOR'
Invoke-RestMethod "$gateway/api/v1/quality/users/$authorId/reputation"
```

1. Autor sin notas: score=0, averageRating=null.
2. Otra cuenta califica con 5 un material publicado sin verificar: score=80 si es la única nota.
3. Actualiza esa nota a 3: score=40, ratingCount=1.
4. Verifica por el flujo de moderación existente: score=60 si sigue siendo el único material calificado.
5. Retira el material por el flujo existente: score=0. Reabre revisión: sigue sin contribuir.
6. Consulta sin token: 200. UUID inválido/query: 400. Detén Material: 503, nunca un cero inventado.
7. Swagger Quality en /api/docs muestra la ruta y los campos; contrato ampliado en docs/api/quality-reputation.openapi.json.

No ejecutar SQL manual contra datos compartidos para simular moderación. Las modificaciones directas de fixtures están limitadas a los esquemas temporales de la prueba.

## Antes de subir

Desde raíz:

```powershell
git diff --check
git status --short
git diff --stat
```

Comprobar que no se agreguen .env, node_modules, dist, claves ni bases temporales. Revisar fórmula y límites en docs/api/quality-reputation.md. Subir la rama y esperar CI, además de revisión funcional.

Título sugerido: feat(quality): calcular reputación pública por calificaciones y verificación

Descripción: Añade GET /api/v1/quality/users/:authorId/reputation con fórmula versionada 0..100. Quality agrega sólo sus calificaciones de materiales publicados obtenidos por REST de Material y revalida visibilidad/verificación antes de responder. No añade tablas ni acceso cruzado a bases. Incluye casos vacíos, cambios de nota/estado, errores de dependencia y regresiones de tareas previas.

## Criterios y cobertura

| Criterio | Implementación / prueba |
| --- | --- |
| Fórmula reproducible | reputation-policy.ts, fórmula v1 documentada y pruebas de extremos/redondeo |
| Calificaciones y verificaciones del contrato | Rating vigente + Material.verified; Review histórica no añade puntos |
| Identidad del autor | UUID normalizado y filtro uploaderId en Material |
| Sólo publicados | PUBLISHED; pruebas RETIRED/REJECTED/PENDING_REVIEW/eliminado |
| Actualización | Sin caché; PUT/DELETE reales y revalidación de Material con retry acotado |
| Endpoint | GET público vía Gateway y directamente en Quality; Swagger/OpenAPI |
| Sin calificaciones | 200 con score=0, averageRating=null, contadores en cero |
| Bases separadas | Proyección REST; sólo fixtures de integración acceden a tres bases |
| Casos límite | Autocalificación histórica, notas de otro autor, duplicados de evidencia, timeouts, límite operativo, cambios durante el cálculo |

Un score=0 con ratingCount>0 significa valoración baja; score=0 con ratingCount=0 significa ausencia de evidencia. La interfaz puede distinguir ambos casos mediante los contadores.
