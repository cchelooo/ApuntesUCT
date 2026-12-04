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

## S3-33 / #477 — Campos públicos de Search (2026-12-02)

Rama `fix-search-quality-result-fields` actualizada a `origin/main` (`b4da7d7`),
recuperando los tres archivos de trabajo previo sin eliminar el stash.

| Comprobación de esta corrección | Resultado |
| --- | --- |
| Build Search, Auth, Material, Quality y Gateway | Correcto |
| Lint Search | Sin errores |
| Unitarias Search, incluido contrato Swagger | 164/164 |
| E2E Search | 92/92 |
| API docs (incluye referencias efectivas de ambos contratos Search) | 6/6 |
| Validador documental de contratos Quality | 1221 comprobaciones |
| Gateway → Search | 11/11 (10 subpruebas y contenedor) |
| Search + Quality por Gateway | 13/13 (12 subpruebas y contenedor) |

La integración compara `ratingCount`, `ratingAverage` y `authorReputation` con
los endpoints reales de resumen y reputación de Quality para los seis órdenes,
asc/desc y tres páginas. Comprueba cambios de notas, ausencia de valoraciones,
reputación de aportes fuera del filtro, visibilidad y degradación sin métricas.
Verifica timeout real de cabeceras/cuerpo: 10 segundos para ranking y 1500 ms
para enriquecimiento clásico, dentro del proxy Search de 15 segundos.
Las unitarias verifican señales ausentes y `updatedAt` nulo, inválido o distinto.

Se ejecuta en PostgreSQL 17 desechable, sin volúmenes compartidos ni acceso a las
bases existentes; aplica las migraciones existentes solo al entorno temporal.
Catalog utiliza fixtures HTTP. No se modifican fórmulas, migraciones, Web ni Mobile.
No se ejecutó CI remoto ni una prueba de carga. Cada búsqueda clásica no vacía
agrega una consulta al lote global de Quality; bajo carga o con agregaciones
lentas puede omitir métricas por el plazo de 1500 ms. El tiempo previo en
Material/Catalog sigue consumiendo el presupuesto total del Gateway. No existe
snapshot distribuido y un cambio posterior a la lectura se refleja en la
siguiente consulta.
