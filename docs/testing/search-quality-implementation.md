# S3-28 — Guía de implementación y pruebas

Base: ApuntesUCT.zip, main con reputación aprobada. Este paquete es completo para esta tarea; no combinar con ZIPs anteriores.

## Integración en la rama

1. Actualizar main y crear una rama, por ejemplo `feature/s3-28-search-quality`.
2. Copiar `archivos/` sobre la raíz conservando rutas. Alternativamente usar `git apply --check cambios.patch` y `git apply cambios.patch` desde raíz. Son alternativas, no usar ambas.
3. Conservar los módulos y scripts aprobados. Se añade SearchSignalsModule a Quality, SearchQualityController a Material y QualityPort/QualityHttpAdapter a Search.
4. Configurar `QUALITY_SEARCH_MATERIAL_URL` en quality-service/.env, apuntando al origen real de Material. Ejemplo local: `http://localhost:3003`.
5. Configurar `QUALITY_SERVICE_URL` en el proceso Search. Su main actual lee process.env y no carga automáticamente un .env; en PowerShell, antes de arrancarlo: `$env:QUALITY_SERVICE_URL = 'http://localhost:3004'`. El .env.example nuevo es una referencia para inyección por Docker/entorno. Las variables Catalog/Material existentes se conservan. Usar HTTPS en producción para los nuevos transportes.
6. Desplegar primero Material, luego Quality y después Search: las versiones nuevas necesitan las proyecciones previas. Gateway no requiere cambios de producción.
7. No ejecutar migrate reset/db push. Esta tarea no añade migraciones ni cambia schema.prisma ni package-lock.

Desde backend:

```powershell
npm ci
npm run prisma:generate --workspace=auth-service --workspace=material-service --workspace=quality-service
npm run build --workspace=auth-service --workspace=material-service --workspace=quality-service --workspace=api-gateway --workspace=search-service
```

## Prueba principal

Requiere PostgreSQL de desarrollo/pruebas con auth_db, material_db y quality_db. No requiere MinIO ni levantar manualmente HTTP. El runner usa esquemas temporales y limpia aplicaciones, esquemas y clave RSA al terminar. Catalog se representa con un servidor HTTP de fixtures; no se reimplementa Catalog ni se modifica su base.

Si ya tienes REPUTATION_TEST_* en esta terminal:

```powershell
$env:SEARCH_QUALITY_TEST_AUTH_DATABASE_URL = $env:REPUTATION_TEST_AUTH_DATABASE_URL
$env:SEARCH_QUALITY_TEST_MATERIAL_DATABASE_URL = $env:REPUTATION_TEST_MATERIAL_DATABASE_URL
$env:SEARCH_QUALITY_TEST_QUALITY_DATABASE_URL = $env:REPUTATION_TEST_QUALITY_DATABASE_URL
npm run test:search-quality
```

Si no existen, asignar las URLs reales de cada .env a SEARCH_QUALITY_TEST_*. No usar marcadores como `<puerto>` ni pegar credenciales al PR.

Resultado esperado del paquete: 11 pruebas aprobadas. Hay 105 materiales en la prueba de paginación: el más calificado está fuera de la primera página de Material. Se comprueban todos los órdenes, filtros, texto, reputación con aportes fuera del filtro, cambios de notas/verificación, ocultación y fallos.

## Regresiones antes del PR

```powershell
npm run test:ci --workspace=search-service --workspace=quality-service --workspace=material-service
npm run test:e2e --workspace=quality-service
npm run lint --workspace=search-service --workspace=quality-service --workspace=material-service
node --test api-gateway/test/search-gateway.integration.cjs
npm run test:api-docs
```

`test:ci` de Search incluye sus E2E; no hace falta repetirlos. Las pruebas HTTP del nuevo adaptador incluyen timeouts reales de 10 segundos antes y después de cabeceras; su duración es esperada.

Para las regresiones de tareas previas, reutilizar las mismas conexiones:

```powershell
foreach ($prefix in @('REPUTATION', 'RATINGS', 'REPORTS', 'MODERATION', 'FAVORITES')) {
    foreach ($service in @('AUTH', 'MATERIAL', 'QUALITY')) {
        $value = [Environment]::GetEnvironmentVariable("SEARCH_QUALITY_TEST_${service}_DATABASE_URL")
        if ([string]::IsNullOrWhiteSpace($value)) { throw "Falta conexión de $service" }
        Set-Item -Path "Env:${prefix}_TEST_${service}_DATABASE_URL" -Value $value
    }
}
npm run test:reputation
npm run test:ratings
npm run test:reports
npm run test:moderation
npm run test:favorites
$env:QUALITY_TEST_DATABASE_URL = $env:SEARCH_QUALITY_TEST_QUALITY_DATABASE_URL
npm run test:integration --workspace=quality-service
```

Ejecutar cada comando por separado y corregir fallos antes de continuar. Las fixtures de estado/verified pertenecen sólo a esquemas temporales; en uso real se cambia el estado por el flujo de moderación aprobado.

## Comprobación manual

Con servicios funcionando y un conjunto de materiales de prueba:

```powershell
$gateway = 'http://localhost:3000'
Invoke-RestMethod "$gateway/api/v1/search?sortBy=rating&order=desc&page=1&pageSize=2"
Invoke-RestMethod "$gateway/api/v1/search?sortBy=verified&order=desc&page=1&pageSize=2"
Invoke-RestMethod "$gateway/api/v1/search?sortBy=reputation&order=desc&page=1&pageSize=2"
Invoke-RestMethod "$gateway/api/v1/quality/search/signals"
```

- Repetir con order=asc y page=2: con datos estables no hay duplicados entre páginas.
- Agregar filtros académicos respetando university→career→subject→professor, además de q/year/type; se mantienen las reglas previas.
- Cambiar una calificación y volver a consultar: se refleja sin reindexar.
- Verificar/revocar mediante moderación y consultar verified/reputation.
- Retirar/reabrir revisión: material ausente de todos los criterios públicos.
- Detener sólo Quality: rating/verified/reputation con coincidencias responden 503; createdAt/title/year siguen disponibles. No esperar un fallback silencioso.
- JSON/timeout después de cabeceras y carreras concurrentes se comprueban automáticamente; no necesitan herramientas manuales especiales.

## Revisión del diff

Desde raíz:

```powershell
git diff --check
git status --short
git diff --stat
```

No incluir .env, claves, node_modules, dist ni esquemas temporales. Subir sólo archivos de `archivos/`, no el ZIP, inventario o parche auxiliares. Se agregará el workflow independiente search-quality-tests.yml; no reemplazar los workflows aprobados.

Algunas pruebas antiguas rechazaban literalmente sortBy=rating/verified. Se actualizaron a nombres realmente inválidos y se agregaron pruebas positivas para los nuevos valores. Las fixtures HTTP antiguas de Material ahora incluyen status=PUBLISHED, como el contrato real, porque Search valida explícitamente visibilidad. No se quitaron suites de filtros/texto/paginación.

## Criterios de aceptación

| Criterio | Evidencia |
| --- | --- |
| Ordenar por calificación, verificación y reputación | Tres valores nuevos de sortBy, ASC/DESC y pruebas globales |
| Señales de Quality por contrato | QualityPort REST y Swagger/OpenAPI del lote |
| Orden determinista Backend | Nulos al final; id DESC; orden antes de slice |
| Conservar filtros y texto | matches()/contexto/jerarquía originales; E2E Sprint 2 y filtros combinados |
| Paginación correcta | Prueba sobre 105 materiales y páginas finales sin duplicados |
| Ocultar estados no publicados | WHERE PUBLISHED + validación adaptador + exclusión por señales vigentes |
| Quality no disponible | 503 explícito en nuevos órdenes; antiguos independientes |
| Pruebas de fallos | Timeout antes/después de cabeceras, desconexión, JSON, duplicados, estado oculto |
| Compatibilidad | Mismos parámetros previos, formato de respuesta y valores predeterminados |

Título sugerido: feat(search): ordenar materiales con señales de Quality (S3-28)

Descripción sugerida: Añade rating, verified y reputation a sortBy reutilizando filtros, texto y paginación de Search. Quality agrega las señales vigentes por REST y su propia base, reutilizando la fórmula de reputación. Orden global determinista antes de paginar; sin fallback silencioso cuando Quality falla. Incluye contratos, tests de visibilidad/fallos y regresiones Sprint 2.
