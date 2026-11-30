# Reporte de Regresión: Búsqueda, Filtros y Favoritos Personales (Sprint 3 — `S3-M43`)

- **Issue**: [#430 — Ejecutar regresión de búsqueda, filtros y favoritos](https://github.com/cchelooo/ApuntesUCT/issues/430)
- **Identificador del plan**: `S3-M43` (Sprint 3, Semana 4 — Equipo `INT4` Mobile)
- **Responsable**: Nelson Quiñinao (`Anker04`)
- **Dependencias Mobile verificadas**: `S3-M27`, `S3-M31` (#418), `S3-M32` (#419), `S3-M33` (#420).

---

## 1. Alcance de la Regresión Ejecutada

Se validó de extremo a extremo que la incorporación de las acciones de favoritos personales (`S3-M31`), el listado personal paginado de favoritos (`S3-M32`) y las opciones de ordenamiento de búsqueda (`S3-M33`) mantienen la integridad funcional de la búsqueda por texto (`q`), la cascada jerárquica de 6 filtros (`universityId`, `careerId`, `subjectId`, `professorId`, `year`, `type`), la paginación y la navegación hacia el detalle del material (`/materials/:id`).

### Suites automatizadas ejecutadas

| Suite de prueba | Archivo | Casos verificados | Resultado |
| --- | --- | --- | :---: |
| **Regresión integral Búsqueda + Filtros + Favoritos** | `mobile/test/features/quality/presentation/search_filters_favorites_regression_test.dart` | Texto + 6 filtros + orden `sortBy`/`order`, paginación con cambio de filtro en vuelo, recorrido `Discovery -> Detail -> Add Favorite -> Favorites List -> Remove Favorite` (incluyendo variante con ruta normal `MaterialDetailRoute` y carga automática de `FavoritesScreen`), manejo de `502` y bloqueo de opciones no publicadas | ✅ **5/5 Pass** |
| **Opciones de ordenamiento y calidad en Search (`S3-M33`)** | `mobile/test/features/materials/presentation/search_quality_sort_options_test.dart` | Serialización de las 6 opciones publicadas (`createdAt`, `title`, `year` x `asc`/`desc`), reinicio de paginación a `page=1`, conservación de filtros previos y rechazo de opciones no publicadas sin ranking local | ✅ **4/4 Pass** |
| **Contrato de solicitud y respuesta de Search** | `mobile/test/features/materials/data/search_request_contract_test.dart` / `search_response_contract_test.dart` | Codificación UTF-8, caracteres reservados, omisión de vacíos, límites de paginación y validación estricta de `SearchResponseDto` | ✅ **108/108 Pass** |
| **Acciones de agregar y quitar favoritos (`S3-M31`)** | `mobile/test/features/quality/presentation/favorite_actions_test.dart` | `PUT` y `DELETE /quality/materials/:id/favorite`, concurrencia entre materiales, refresco, cierre de sesión con petición en vuelo y cruce `401` / `502` tardío | ✅ **9/9 Pass** |
| **Listado personal de favoritos (`S3-M32`)** | `mobile/test/features/quality/presentation/favorites_personal_list_test.dart` | `GET /quality/favorites/me`, paginación sin duplicados, eliminación recargando página 1, sincronización multi-dispositivo, protección en todas las páginas ante `PUT` en vuelo, manejo de `available: false` y cambio de sesión | ✅ **8/8 Pass** |

---

## 2. Verificación por Criterio de Aceptación

### Criterio 1: Texto, filtros y orden producen solicitudes y resultados coherentes con Search
- `DioMaterialsDiscoveryRepository` y `DioSearchRepository` envían hacia `GET /api/v1/search` los parámetros exactos publicados en `SearchQueryDto`:
  - `q` (texto normalizado con `trim()`)
  - `universityId`, `careerId`, `subjectId`, `professorId` (UUIDs en cascada)
  - `year` (`1900..2099`) y `type` (`DOCUMENT`, `PRESENTATION`, `EXAM`, `SUMMARY`, `LINK`)
  - `sortBy` (`createdAt`, `title`, `year`) y `order` (`asc`, `desc`)
  - `page` y `pageSize`
- Los resultados devueltos por `GET /api/v1/search` conservan la señal pública `verified` (`bool`) y el orden determinista entregado por el servidor, sin reordenamiento local en Mobile.
- Al navegar desde `MaterialDiscoveryScreen` hacia `MaterialDetailScreen` (`/materials/:id`) y regresar, los chips de filtros jerárquicos y de ordenamiento (`active_chip_sort`) permanecen activos.

### Criterio 2: Paginar, refrescar y cambiar filtros no duplica ni conserva resultados obsoletos
- `DiscoveryMaterialsNotifier` y `MaterialSearchController` incrementan su identificador de generación/solicitud (`_activeRequestId` / `_generation`) en cada cambio de texto, filtro u orden, reiniciando inmediatamente `page = 1` y `isLoadingMore = false`.
- Si una solicitud de `loadNextPage()` (`page = 2`) estaba en vuelo cuando el usuario cambió un filtro o el ordenamiento, su respuesta tardía (exitosa o fallida) es descartada al llegar sin contaminar ni duplicar los resultados de la nueva consulta.
- La paginación deduplica por `id` de material tanto respecto de páginas previas como dentro de la misma página recibida.

### Criterio 3: Agregar, listar y quitar favoritos funciona con el usuario activo
- **Validado con transporte controlado**: Con sesión autenticada en `SessionController`, `MaterialFavoriteButton` y `FavoriteActionNotifier` ejecutan `PUT /api/v1/quality/materials/:id/favorite` y `DELETE /api/v1/quality/materials/:id/favorite` propagando `Authorization: Bearer <accessToken>`.
- `FavoritesNotifier` consulta `GET /api/v1/quality/favorites/me` con soporte de paginación (`loadNextPage`), recarga la primera página tras confirmar una baja, toma el listado del servidor como fuente de verdad al refrescar y protege todas las páginas (`loadFavorites` y `loadNextPage`) frente a mutaciones (`PUT`) confirmadas mientras la consulta está en vuelo.
- **Estado del recorrido Android integrado**: Queda **pendiente** en el entorno desplegado porque el **API Gateway desplegado todavía devuelve HTTP `404` al consultar el listado (`GET /api/v1/quality/favorites/me`)**.

### Criterio 4: Resultados reales y casos bloqueados o pendientes en la API
Se documentan explícitamente las capacidades verificadas contra contrato real, las validadas con transporte controlado y las dependencias bloqueadas o pendientes en el entorno desplegado (`INT2`):

| Capacidad / Operación | Endpoint Gateway | Estado en Regresión | Observación Técnica / Bloqueo de API |
| --- | --- | :---: | --- |
| Búsqueda por texto, 6 filtros jerárquicos y orden (`createdAt`, `title`, `year`) | `GET /api/v1/search` | 🟢 **Operativo** | Serialización y validación contractual completas. |
| Señal de verificación en resultados de búsqueda (`verified`) | `GET /api/v1/search` | 🟢 **Operativo** | Presente en `SearchResultDto` (`verified: boolean`). |
| Ordenamiento por valoración (`rating`), verificación (`verified`) o reputación (`reputation`) | `GET /api/v1/search` | 🔴 **Bloqueado por API (`S3-28` / #472)** | `SearchQueryDto` en Backend aún declara `"No se admite valoración"` y rechaza con HTTP `400` cualquier `sortBy` distinto de `createdAt`, `title` o `year`. Mobile no muestra estas opciones como funcionales ni las simula con un ranking local. |
| Agregar y quitar favorito personal | `PUT` / `DELETE /api/v1/quality/materials/:id/favorite` | 🟡 **Validado con transporte controlado** | Idempotente por recurso y sincronizado con usuario activo. Recorrido Android integrado pendiente hasta despliegue de rutas de favoritos en el Gateway compartido. |
| Listar favoritos personales paginados | `GET /api/v1/quality/favorites/me` | 🟡 **Validado con transporte controlado** | `FavoriteDto` devuelve `{id, materialId, createdAt, available}`. **Recorrido Android integrado pendiente**: el Gateway desplegado aún devuelve HTTP `404` al consultar el listado (`GET /api/v1/quality/favorites/me`). |

---

## 3. Hallazgos y Correcciones Aplicadas Durante la Regresión

1. **Visibilidad del botón de favorito en tarjetas provenientes de Search Service (`MaterialSummaryCard`)**:
   - *Hallazgo*: `SearchResultDto` publicado por `GET /api/v1/search` sólo indexa materiales publicados pero no incluye un campo `status` en su JSON, por lo que `MaterialSummary.fromJson` le asigna `status = 'UNKNOWN'`. La condición previa en `MaterialSummaryCard` (`material.isPublished || material.reviewStatus == MaterialStatus.approved`) ocultaba el botón `MaterialFavoriteButton` al pasar del listado inicial (`/materials`) a resultados de búsqueda o filtrado (`/search`).
   - *Corrección*: Se habilitó `MaterialFavoriteButton` en `MaterialSummaryCard` cuando `material.isPublished || material.reviewStatus == MaterialStatus.approved || material.status == 'UNKNOWN'`, manteniéndolo oculto para estados explícitamente no publicados (`PENDING_REVIEW`, `REJECTED`, `WITHDRAWN`, `RETIRED`).
2. **Protección ante disposición de contenedor con solicitud en vuelo (`DiscoveryMaterialsNotifier`)**:
   - *Hallazgo*: Si el `ProviderContainer` se desechaba mientras `_loadInitial()` o `loadNextPage()` aguardaban respuesta HTTP, el intento posterior de actualizar `state` lanzaba excepción por uso de `Ref` después de `dispose`.
   - *Corrección*: Se añadió la guarda `if (!ref.mounted || requestId != _activeRequestId) return;` tras los `await` de `_loadInitial()` y `loadNextPage()`.

