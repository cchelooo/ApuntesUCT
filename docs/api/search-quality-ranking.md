# S3-28 — Señales Quality en Search

Extiende Sprint 2 y S3-04 sin sustituir filtros, texto ni paginación. Contrato implementado: [search-quality.openapi.json](search-quality.openapi.json), generado desde Swagger de los tres controladores. La operación Search también se actualiza en apuntesuct.openapi.json y en las descripciones de Postman.

## Ordenamientos

`GET /api/v1/search` conserva sus parámetros y estructura de respuesta. Se amplía `sortBy`:

| sortBy | Valor comparado | Dependencia Quality |
| --- | --- | --- |
| createdAt | Fecha de creación; predeterminado DESC | Opcional, para mostrar métricas |
| title | Título normalizado, sin tildes ni mayúsculas | Opcional, para mostrar métricas |
| year | Año académico | Opcional, para mostrar métricas |
| rating | Promedio del material, 1..5, redondeado a dos decimales como S3-52 | Sí |
| verified | Booleano vigente: DESC pone true primero; ASC pone false primero | Sí |
| reputation | Puntaje 0..100 del autor, fórmula ratings-verification-v1 de S3-53 | Sí |

Todos admiten `order=asc|desc`, por defecto desc. Rating sin notas es null y siempre va al final, incluso ASC. Reputación sin notas es 0 según S3-53. Empates en cualquier criterio: UUID id DESC, comparación lexicográfica normalizada sin locale. No se usa aleatoriedad, orden de llegada HTTP ni ordenamiento del frontend. Promedios iguales después del redondeo se desempatan por ID; no se agrega un peso oculto por cantidad de votos. No se introduce una fórmula compuesta distinta de las aprobadas.

## Flujo

1. Search valida la jerarquía académica antes de consultar dependencias.
2. Reutiliza Catalog y el recorrido REST público de Material existente (100 páginas de 100, límite de 10000 publicados). El listado predeterminado sin filtros mantiene su ruta rápida original.
3. Aplica los filtros y texto mediante `matches()` existente, sin reimplementarlos.
4. Para rating/verified/reputation con coincidencias, hace UNA petición `GET /api/v1/quality/search/signals` y reutiliza el lote para la respuesta. En órdenes clásicos consulta el mismo lote una vez si la página contiene resultados, con plazo opcional de 1500 ms; no consulta por material.
5. Quality obtiene de Material la proyección completa PUBLISHED, agrupa las calificaciones en SU base y reutiliza `calculateReputation()` por autor. Revalida la proyección y reintenta una vez si cambió.
6. En órdenes de calidad, Search excluye las coincidencias ausentes de la proyección pública de Quality. Si updatedAt cambió en un material aún publicado, devuelve 503 para reintentar; no ordena metadatos antiguos contra indicadores nuevos.
7. Ordena todas las coincidencias elegibles y después aplica el mismo slice, page/pageSize, total y context existentes. Nunca ordena solamente la página solicitada.

La respuesta Search conserva `query`, `page`, `pageSize`, `total`, `results` y `context`. No añade campos obligatorios a los resultados. En nuevos órdenes, verified se toma de la señal vigente de Quality. Todos los órdenes pueden incluir `ratingCount` (entero >= 0), `ratingAverage` (número 1..5 o null sin valoraciones) y `authorReputation` (número 0..100). Los tres son opcionales: solo se adjuntan si existe una señal cuyo `updatedAt` coincide con Material. En órdenes clásicos, una señal ausente o desactualizada omite las métricas de ese resultado; un fallo de Quality omite las métricas de toda la página sin alterar total, filtros, orden ni paginación. Cero y null solo se devuelven si provienen de Quality, nunca como sustitutos de un fallo. `verified` usa la señal vigente cuando existe y en otro caso conserva el valor de Material.

## Contrato por lote y propiedad de datos

Material: `GET /api/v1/materials/quality-signals`, público, sin query. Una sentencia devuelve hasta 10000 registros con id, uploaderId, status=PUBLISHED, verified, revision, updatedAt. Solicita 10001 filas para detectar exceso y devolver 503, sin truncar. Sin títulos, comentarios, claves de almacenamiento o datos de revisión privados.

Quality: `GET /api/v1/quality/search/signals`, público, sin query ni cuerpo. Devuelve formulaVersion, calculatedAt UTC, total e items (materialId, status=PUBLISHED, verified, updatedAt, ratingCount, ratingAverage, authorReputation). total debe coincidir con items.length. Duplicados, estados ocultos, promedios inconsistentes o versiones de fórmula desconocidas se rechazan. No incluye identidades de quienes calificaron.

El promedio coincide con RatingService.summary, incluyendo datos históricos que ese contrato conserve. La reputación aplica sus exclusiones ya aprobadas, incluidas autocalificaciones históricas; usa TODOS los materiales publicados del autor, no sólo los que coinciden con una búsqueda. Una consulta SQL de Quality calcula ambas agregaciones desde un mismo snapshot, con FILTER para las notas elegibles de reputación. Los arrays UUID recibidos por REST son parámetros SQL; no son tablas ajenas ni SQL interpolado. Search no tiene Prisma ni conexión a quality_db.

Verified proviene del estado autoritativo Material, transmitido por Quality. ACCEPT histórico no significa verificación vigente, no suma bonos duplicados y no publica materiales. La fórmula de reputación no cambia.

## Visibilidad y cambios

S3-18 mantiene las lecturas públicas sin caché ni índice persistente. Material filtra PUBLISHED. El adaptador Search ahora además exige status=PUBLISHED en cada registro: una dependencia que envíe PENDING_REVIEW, REJECTED o RETIRED provoca 502 y no expone esa página.

Para calidad se revalida el conjunto público en Quality después de agregar las notas. Cambios detectados en IDs, autor, revision, verified o updatedAt provocan un reintento; dos cambios sucesivos producen 503. Search vuelve a aplicar la elegibilidad antes del total y de la paginación. Un retiro/eliminación entre la lectura inicial y Quality reduce el total; una modificación detectada de un publicado exige reintentar.

No existe una transacción distribuida ni snapshot entre solicitudes de páginas distintas. Una modificación después de la última lectura se verá en la siguiente solicitud; cambios entre page=1 y page=2 pueden mover resultados, como en la paginación existente. Con datos estables, el orden y las páginas son reproducibles y no duplican IDs. No se promete consistencia global instantánea entre tres bases.

## Degradación explícita

| Situación | Respuesta |
| --- | --- |
| Quality caído, conexión cortada o timeout (incluido cuerpo tras cabeceras) | 503 para órdenes de calidad |
| JSON completo inválido, señales incoherentes, duplicadas o incompletas | 502 en órdenes de calidad; métricas omitidas en clásicos |
| Quality indica fallo de Material/BD o exceso de límite | 503 en órdenes de calidad; métricas omitidas en clásicos |
| Quality devuelve 502 por contrato Material inválido | 502 en órdenes de calidad; métricas omitidas en clásicos |
| Quality caído con createdAt/title/year | 200 sin métricas; consulta opcional acotada a 1500 ms |
| Filtros sin coincidencias con un nuevo orden | 200 vacío; no requiere señales |
| Material/Catalog caídos | Se conserva el manejo de errores previo; no se conceden resultados ocultos |

No hay fallback silencioso a createdAt, valores cero inventados ni cache antiguo. Search y las dos proyecciones usan Cache-Control:no-store para sus respuestas exitosas; Quality también lo establece en errores. HTTP Quality tiene timeout total de 10 segundos en órdenes de calidad, incluyendo cuerpo, para permitir el reintento interno. El enriquecimiento clásico limita esa misma lectura a 1500 ms y cancela la conexión al vencer el plazo. Quality→Material tiene 1500 ms por solicitud; a lo sumo 4 llamadas y 2 agregaciones. No se hacen llamadas por resultado/autor. Los nuevos clientes rechazan redirects, credenciales/rutas/query en el origen y HTTP en producción.

El límite de 10000 coincide con el recorrido Search ya existente. Superarlo requiere un diseño futuro de índices/snapshots paginados, no un ranking de una muestra parcial. No hay tablas, migraciones, dependencias npm nuevas ni caché.

### Presupuesto de espera en Gateway

El proxy de Search espera 15 segundos; Search limita la lectura completa de Quality
(cabeceras y cuerpo) a 10 segundos. El margen permite devolver el 503 de Search
antes del corte del Gateway. Los demás proxies conservan 5 segundos.
Una respuesta válida de Quality que tarda más de 5 segundos puede completarse.
El timeout propio del Gateway sigue siendo 502 si Search no responde dentro de
15 segundos: es un límite de transporte, no un cambio de clasificación de errores.
Este margen no garantiza búsquedas arbitrariamente lentas en Material/Catalog;
sus consultas previas también consumen el presupuesto del proxy.
La integración prueba estos casos con el Gateway real, sin simular sus temporizadores.

Para órdenes clásicos, la espera adicional por Quality es como máximo 1500 ms de E/S, incluyendo el cuerpo. Se mantiene el proxy de 15 segundos sin ampliar su timeout. El recorrido previo de Material/Catalog aún puede consumir ese presupuesto, especialmente con muchas páginas; no se garantiza un plazo global para búsquedas arbitrariamente lentas.
