# Validación de la entrega adaptada — 28-11-2026

Base: ApuntesUCT.zip. Los resultados corresponden a esta adaptación, no al paquete anterior.

| Prueba | Resultado |
| --- | --- |
| npm ci; generación Prisma Auth/Material/Quality | Correcto |
| Build Auth, Material, Quality y Gateway | Correcto |
| Calificaciones HTTP/PostgreSQL | 21/21, sin omisiones |
| Reportes HTTP/PostgreSQL | 20/20, sin omisiones |
| Moderación HTTP/PostgreSQL | 17/17, sin omisiones |
| Persistencia Quality | 9/9, sin omisiones |
| Unitarias Quality (incluye timeout de cuerpo Auth/Material) | 154/154 |
| E2E Quality | 5/5 |
| Lint Quality | Correcto |
| API docs y contratos documentales | Correcto |
| Workflow nuevo | YAML parseado; job.services sólo dentro del paso |

Integración en PostgreSQL temporal, servicios HTTP reales y puertos locales. Se ejecutaron las fases de generación/compilación y luego node --test para las tres integraciones. No se ejecutó la matriz completa Web/Mobile/MinIO ni GitHub Actions. Favoritos aún no está en la base recibida: su futura integración requiere volver a ejecutar sus pruebas y conservar todos los módulos de Quality.

Sin cambios en Auth, Material, Gateway, migraciones, setup-app.ts, pr-tests.yml ni package-lock.json. Tres archivos existentes modificados. Los nuevos archivos se enumeran en ARCHIVOS_MODIFICADOS.json. Ese inventario es sólo documentación.
