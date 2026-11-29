# Validación realizada

Base: ApuntesUCT(4).zip. Instalación npm ci, generación Prisma y build de Auth, Material, Quality y Gateway correctos. No se modificó package-lock.json ni se añadieron dependencias o migraciones.

| Prueba | Resultado |
| --- | --- |
| Reputación, HTTP + PostgreSQL reales | 11/11 |
| Calificaciones, integración | 21/21 |
| Reportes, integración | 20/20 |
| Moderación, integración | 17/17 |
| Favoritos, integración | 17/17 |
| Persistencia Quality | 9/9 |
| Unitarias Quality (18 suites) | 228/228 |
| Unitarias/E2E incluidas en test:ci Material (24 suites) | 432/432 |
| E2E Quality | 5/5 |
| API docs existente | 5/5 |
| Lint Quality y Material | Correcto |
| Contrato de reputación vs Swagger real | Coinciden (incluido en integración) |
| Sintaxis CJS y patch contra base | Correcto |

Pruebas integrales ejecutadas con PostgreSQL local temporal y servidores HTTP reales. Las modificaciones de estados, verified y datos históricos son fixtures de esquemas desechables. La reputación de producción consulta exclusivamente REST y la base de Quality. Tests unitarios cubren además cambios entre lecturas, límite operativo y timeout del cuerpo después de cabeceras.

No se ejecutó GitHub Actions remoto, ni regresiones Web/Mobile/MinIO. El workflow nuevo reutiliza el patrón ya aprobado de ratings y mantiene job.services en env del paso. Revisar sus checks en el PR. El límite de consistencia entre servicios y el máximo de 10000 materiales están documentados; no se promete una transacción distribuida.
