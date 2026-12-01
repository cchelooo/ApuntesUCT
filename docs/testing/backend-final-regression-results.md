# Resultado de regresión final — 2026-12-01

**Estado: validación parcial; NO autorizar release todavía.**

26 pasos PASS, 0 pasos ejecutados FAIL y 2 registros BLOCKED por la misma causa:
MinIO no disponible. El ejecutor finaliza con exit 1/status FAIL deliberadamente.
No se observaron regresiones de producto en las suites ejecutadas. No se afirma
que las cuatro integraciones de almacenamiento hayan pasado.

## Procedencia y entorno

- Fuente: ApuntesUCT(1).zip recibido del usuario.
- SHA-256 ZIP: 5ec4dd6eab5ce4733782eb8982dd3c0e6dc80e80902e6d2ee9d71362c87805c3.
- HEAD guardado en el ZIP: ec810576bedda785840d4750571dc2088d0b665b,
  rama feature/pruebas_finales_regresion. No se verificó main remoto.
- Ejecución sobre copia limpia extraída, sin .git, node_modules, dist, .env ni claves.
- Node v24.22.3; Linux; PostgreSQL 17.6 real, proceso local desechable.
- Catalog real arrancado para preparación; MinIO/Docker no disponibles.
- Run ID: regression_576e4931d3de4f108e82bd9fb2fe8945.
- Inicio UTC: 2026-12-01T14:18:52.601Z; fin UTC: 2026-12-01T14:21:52.367Z.
- Huella del Backend ejecutado: c45829839c3031758bec3cd7dda541cccb002411e43d02e45ab9fbc23e94f118.
- Sin repositorio Git en la copia de ejecución: gitCommit null en summary es esperado.
- Limpieza Auth/Catalog completada sin errores; PostgreSQL detenido después.

## Resultados

| Paso | Estado | Casos aprobados/ejecutados | Evidencia |
|---|---|---|---|
| build | PASS | — | build.log |
| minio-preflight | BLOCKED | — | summary.json |
| migrate-auth | PASS | — | migrate-auth.log |
| migrate-catalog | PASS | — | migrate-catalog.log |
| unit-auth-service | PASS | 70/70 | unit-auth-service.log |
| e2e-auth-service | PASS | 54/54 | e2e-auth-service.log |
| unit-quality-service | PASS | 268/268 | unit-quality-service.log |
| e2e-quality-service | PASS | 5/5 | e2e-quality-service.log |
| unit-material-service | PASS | 459/459 | unit-material-service.log |
| e2e-material-service | PASS | 247/247 | e2e-material-service.log |
| unit-search-service | PASS | 150/150 | unit-search-service.log |
| e2e-search-service | PASS | 92/92 | e2e-search-service.log |
| unit-api-gateway | PASS | 63/63 | unit-api-gateway.log |
| e2e-api-gateway | PASS | 60/60 | e2e-api-gateway.log |
| integration-auth | PASS | 5/5 | integration-auth.log |
| integration-material-database | PASS | 8/8 | integration-material-database.log |
| integration-material-storage | BLOCKED | — | summary.json |
| integration-gateway | PASS | 30/30 | integration-gateway.log |
| integration-moderation | PASS | 19/19 | integration-moderation.log |
| integration-reports | PASS | 20/20 | integration-reports.log |
| integration-favorites | PASS | 17/17 | integration-favorites.log |
| integration-ratings | PASS | 21/21 | integration-ratings.log |
| integration-reputation | PASS | 11/11 | integration-reputation.log |
| integration-search-quality | PASS | 12/12 | integration-search-quality.log |
| integration-quality-persistence | PASS | 9/9 | integration-quality-persistence.log |
| regression-runner | PASS | 2/2 | regression-runner.log |
| api-contracts | PASS | 5/5 | api-contracts.log |
| lint | PASS | — | lint.log |

Los logs/JSON se incluyen en evidencia/. Los conteos son por suite, no casos
únicos: Material test:ci incluye E2E y los tests Node cuentan contenedores.
No se suman como cobertura ni se ocultan los dos registros BLOCKED.

## Cobertura y límites

Auth confirma registro/login y validación JWT con PostgreSQL real. Las pruebas
de autorización cubren STUDENT, MODERATOR y ADMIN; varias integraciones emiten
JWT firmados mediante el servicio real, sin iniciar sesión por HTTP en cada caso.

Moderación valida aprobación, rechazo, publicación, retiro, concurrencia y
recuperación. Search–Quality prueba filtros/texto, ranking global, paginación,
visibilidad de PENDING_REVIEW/REJECTED/RETIRED y Quality lento vía Gateway real.
Favoritos, ratings y reputación validan persistencia, actualizaciones y fallos.

Las unitarias/E2E usan mocks según sus suites existentes. En Search–Quality,
Catalog es fixture HTTP. Las integraciones Material de BD incluyen un storage
en memoria para versionado; no sustituyen las cuatro pruebas con MinIO real.
No se ejecutaron Web, Mobile, pruebas de carga ni despliegue productivo: fuera de
esta tarea. Tampoco se ejecutó el nuevo workflow en GitHub ni Compose con Docker;
ambos YAML fueron validados sintácticamente.

El intento anterior al reinicio detectó contaminación JWT en el ejecutor y se
corrigió. La evidencia adjunta corresponde a esta repetición completa y verifica
Material 459/459 y Gateway 63/63. Los logs temporales anteriores se perdieron y
no se reconstruyen como si fueran evidencia original.

## Cierre pendiente

Seguir backend-final-regression.md, ejecutar la regresión con el Compose entregado
y adjuntar un nuevo summary PASS que incluya integration-material sin omisiones.
Cerrar ENV-001 en backend-final-regression-defects.md sólo con esos resultados.
Después, enviar el PR con evidencia y esperar la revisión; este informe no es
una autorización de release.
