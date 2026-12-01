# S3-28 — Validación realizada

Base: ApuntesUCT(5).zip, conservando filtros/texto/paginación existentes y módulos aprobados.

| Comprobación | Resultado |
| --- | --- |
| npm ci y generación Prisma Auth/Material/Quality | Correctos |
| Build Auth, Material, Quality, Gateway y Search | Correcto |
| Lint Search, Quality y Material | Sin errores |
| Unitarias Search | 150/150 |
| E2E Search Sprint 2 | 92/92 |
| Integración nueva Search + Quality | 11/11 |
| Gateway → Search (regresión) | 11/11 |
| Unitarias Quality | 267/267 |
| test:ci Material | 459/459 |
| E2E Quality | 5/5 |
| Reputación | 11/11 |
| Calificaciones | 21/21 |
| Reportes | 20/20 |
| Moderación | 19/19 |
| Favoritos | 17/17 |
| Persistencia Quality | 9/9 |
| API docs | 5/5 |
| Swagger nuevo contra contrato entregado | Coincide (integración) |
| YAML nuevo y contexto de job.services | Correctos en revisión local |
| Parche contra ZIP base | Aplicación y contenido verificados |

La integración nueva ejecuta Gateway, Search, Quality, Material y el endpoint Auth con HTTP real y PostgreSQL aislado. Catalog usa un servidor HTTP de fixtures; no se ejecutó su base ni se modificó su lógica. Una prueba recorre 105 materiales para demostrar orden global previo a paginación. Las escrituras directas de estados/verified son preparación de fixtures dentro del esquema temporal, no un sustituto del flujo real de moderación.

Se probaron timeouts reales antes/después de cabeceras, JSON inválido, desconexión del cuerpo, duplicados, estados ocultos, exclusión de retirados entre lecturas y actualización concurrente de metadatos. No se devuelve fallback silencioso ni señales parciales.

No se ejecutó GitHub Actions remoto ni toda la suite Web/Mobile/MinIO. El workflow nuevo debe comprobarse en el PR. No se promete snapshot entre peticiones de páginas distintas; las limitaciones distribuidas y de 10000 publicados se documentan en search-quality-ranking.md.
