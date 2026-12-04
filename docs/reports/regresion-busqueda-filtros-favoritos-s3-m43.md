# Reporte de Regresión: Búsqueda, Filtros y Favoritos Personales (Sprint 3 — `S3-M43`)

- **Issue**: [#430 — Ejecutar regresión de búsqueda, filtros y favoritos](https://github.com/cchelooo/ApuntesUCT/issues/430)
- **Identificador del plan**: `S3-M43` (Sprint 3, Semana 4 — Equipo `INT4` Mobile)
- **Responsable**: Nelson Quiñinao (`Anker04`)
- **Dependencias Mobile verificadas**: `S3-M27` (#414), `S3-M31` (#418), `S3-M32` (#419), `S3-M33` (#420), `S3-M37` (#424), `S3-M38` (#425).
- **Dependencias INT2 verificadas**: Search Service y Quality Service (favoritos) desplegados en Kubero HTTPS (`https://apuntesuct-api.inf.uct.cl/api/v1`, cierre de `#467`).

---

## 1. Alcance de la Regresión Ejecutada

Se validó de extremo a extremo —combinando las suites automatizadas de Mobile, comprobaciones HTTP en vivo contra el Gateway HTTPS desplegado y el recorrido Android integrado (`APK 1.0.0+2` sobre emulador `Medium_Phone` API 37)— que la incorporación de las acciones de favoritos personales (`S3-M31`), el listado personal paginado de favoritos (`S3-M32`) y las opciones de ordenamiento de búsqueda (`S3-M33`) mantienen la integridad funcional de:
- Búsqueda por texto (`q`) insensible a mayúsculas y tildes.
- Cascada jerárquica de filtros (`universityId`, `careerId`, `subjectId`, `professorId`, `year`, `type`).
- Las 6 opciones de ordenamiento publicadas (`createdAt`, `title`, `year` × `asc`, `desc`).
- Paginación sin duplicados ni resultados obsoletos al refrescar o cambiar filtros en vuelo.
- Navegación completa en la aplicación real (`MyApp` / `appRouter`) desde `Inicio` -> `Explorar materiales` -> `Detalle` (`/materials/:id`) -> `Guardar en favoritos` -> `Inicio -> Guardados` (`/favorites`) -> `Quitar favorito`.

### 1.1. Suites automatizadas ejecutadas

| Suite de prueba | Archivo | Casos verificados | Resultado |
| --- | --- | --- | :---: |
| **Regresión integral Búsqueda + Filtros + Favoritos** | `mobile/test/features/quality/presentation/search_filters_favorites_regression_test.dart` | Texto + 6 filtros + orden `sortBy`/`order`, paginación con cambio de filtro en vuelo, recorrido `Discovery -> Detail -> Add Favorite -> Favorites List -> Remove Favorite` (incluyendo variante `MaterialDetailRoute` y recorrido completo `MyApp` + `appRouter` vía pestaña `Guardados` sin `Content-Type` en mutaciones vacías), manejo de `502` y bloqueo de opciones no publicadas | ✅ **6/6 Pass** |
| **Smoke HTTP de solo lectura Search + Detalle + Quality** | `mobile/test/integration/search_favorites_gateway_live_test.dart` | Opt-in (`RUN_GATEWAY_SMOKE=true`): verifica contra `https://apuntesuct-api.inf.uct.cl/api/v1` texto, filtros jerárquicos, las 6 opciones `sortBy`/`order`, paginación `page=1`/`page=2` sin duplicados, `GET /materials/:id`, `GET /quality/materials/:id/ratings/summary` (`200`) y `GET /quality/favorites/me` protegido por JWT (`401` sin token) | ✅ **2/2 Pass** |
| **Opciones de ordenamiento y calidad en Search (`S3-M33`)** | `mobile/test/features/materials/presentation/search_quality_sort_options_test.dart` | Serialización de las 6 opciones publicadas (`createdAt`, `title`, `year` × `asc`/`desc`), reinicio de paginación a `page=1`, conservación de filtros previos y rechazo de opciones no publicadas sin ranking local | ✅ **4/4 Pass** |
| **Contrato de solicitud y respuesta de Search** | `mobile/test/features/materials/data/search_request_contract_test.dart` / `search_response_contract_test.dart` | Codificación UTF-8, caracteres reservados, omisión de vacíos, límites de paginación y validación estricta de `SearchResponseDto` | ✅ **108/108 Pass** |
| **Acciones de agregar y quitar favoritos (`S3-M31`)** | `mobile/test/features/quality/presentation/favorite_actions_test.dart` | `PUT` y `DELETE /quality/materials/:id/favorite`, concurrencia entre materiales, refresco, cierre de sesión con petición en vuelo y cruce `401` / `502` tardío | ✅ **9/9 Pass** |
| **Listado personal de favoritos (`S3-M32`)** | `mobile/test/features/quality/presentation/favorites_personal_list_test.dart` | `GET /quality/favorites/me`, paginación sin duplicados, eliminación recargando página 1, sincronización multi-dispositivo, protección en todas las páginas ante `PUT` en vuelo, enriquecimiento en segundo plano con `GET /materials/:id`, manejo de `404` como no disponible y recuperación al refrescar | ✅ **11/11 Pass** |

---

## 2. Verificación Integrada en Gateway HTTPS y Android (`Kubero UCT`)

Tras la promoción del despliegue de Auth y Quality en Kubero (`#467`, `sha-766ef77` / [validación Kubero UCT](../deploy/467-auth-quality.md)) y la generación del APK final `ApuntesUCT-1.0.0+2-820cd3f-qa-debug.apk` (`SHA-256 c85c8fe3a5d69e843608ab2eb3c2065a5b50ad69021d183af68e105c99d8ca1c`, [validación Android Sprint 3](../mobile/validacion-entrega-sprint3.md)), se verificaron los flujos reales contra `https://apuntesuct-api.inf.uct.cl/api/v1`:

| Prueba ejecutada en entorno integrado | Solicitud / Recorrido real | Respuesta / Evidencia verificada |
| --- | --- | --- |
| **Búsqueda por texto (`q`)** | `GET /api/v1/search?q=apuntesuct%20qa&page=1&pageSize=10` | `200 OK` (`total: 1`, retorna `7455f95b-293c-44e8-a82e-da9c9c5951bc` *"ApuntesUCT QA - PDF de prueba"*). |
| **Combinación de filtros jerárquicos + año + tipo (UCT)** | `GET /api/v1/search?universityId=d2eabead-1424-4410-b026-3832819ee4db&careerId=87e2d01b-beaf-4de0-a17d-8d483ec4b4cc&subjectId=29f982bb-dda1-43af-95d0-bd810d8abe68&year=2020&type=DOCUMENT` | `200 OK` (`total: 1`, retorna `9b075dcb-2496-44e5-96b6-f247eda0b18a` *"ejemplo"*, asignatura *Derecho Civil V*). |
| **Combinación de filtros jerárquicos + año + tipo (QA)** | `GET /api/v1/search?universityId=ab33c2fc-ee61-4d56-9d46-aad44f30007f&careerId=0bd99439-42dd-4b2f-8d92-600e4c81a70f&subjectId=a209a6f7-e4f3-4cd3-a7bc-ce11c6f56838&year=2026&type=DOCUMENT` | `200 OK` (`total: 1`, retorna `7455f95b-293c-44e8-a82e-da9c9c5951bc` *"ApuntesUCT QA - PDF de prueba"*). |
| **6 combinaciones publicadas de ordenamiento** | `GET /api/v1/search?sortBy={createdAt,title,year}&order={asc,desc}` | `200 OK` en las 6 variantes con inversión determinista exacta (`ejemplo (2020)` ↔ `ApuntesUCT QA - PDF de prueba (2026)`). |
| **Paginación sin duplicados** | `GET /api/v1/search?sortBy=year&order=desc&page=1&pageSize=1` y `page=2&pageSize=1` | `200 OK` (`total: 2`; página 1 entrega `7455f95b-...` y página 2 entrega `9b075dcb-...`, `duplicate: false`). |
| **Entrada al detalle público** | `GET /api/v1/materials/7455f95b-293c-44e8-a82e-da9c9c5951bc` | `200 OK` (`status: PUBLISHED`, `verified: false`, `currentVersion.versionNumber: 1`). |
| **Recorrido Android integrado de Favoritos (`APK 1.0.0+2`)** | Emulador Android `Medium_Phone` (API 37) con cuenta QA `STUDENT`: Login -> Listado -> Detalle/PDF -> Guardar favorito (`PUT`) -> `Inicio -> Guardados` (`GET /quality/favorites/me`) -> Quitar favorito (`DELETE`) | ✅ **Aprobado** ([`docs/mobile/validacion-entrega-sprint3.md`](../mobile/validacion-entrega-sprint3.md), commit `820cd3f`). Sin token, `GET /api/v1/quality/favorites/me` responde `401 Unauthorized` (corrigiendo el `404` previo al despliegue de `#467`). |

---

## 3. Verificación por Criterio de Aceptación

### Criterio 1: Texto, filtros y orden producen solicitudes y resultados coherentes con Search
- `DioMaterialsDiscoveryRepository` y `DioSearchRepository` envían hacia `GET /api/v1/search` los parámetros publicados: `q`, `universityId`, `careerId`, `subjectId`, `professorId`, `year`, `type`, `sortBy` (`createdAt`, `title`, `year`), `order` (`asc`, `desc`), `page` y `pageSize`.
- Los resultados devueltos por `GET /api/v1/search` conservan la señal pública `verified` (`bool`) y el orden determinista entregado por el servidor, sin reordenamiento local en Mobile.
- Al navegar desde `MaterialDiscoveryScreen` hacia `MaterialDetailRoute` (`/materials/:id`) y regresar, los chips de filtros jerárquicos y de ordenamiento (`active_chip_sort`) permanecen activos.

### Criterio 2: Paginar, refrescar y cambiar filtros no duplica ni conserva resultados obsoletos
- `DiscoveryMaterialsNotifier` y `MaterialSearchController` incrementan su identificador de generación/solicitud (`_activeRequestId` / `_generation`) en cada cambio de texto, filtro u orden, reiniciando inmediatamente `page = 1` y `isLoadingMore = false`.
- Si una solicitud de `loadNextPage()` (`page = 2`) estaba en vuelo cuando el usuario cambió un filtro o el ordenamiento, su respuesta tardía es descartada sin contaminar ni duplicar los resultados de la nueva consulta.
- En el listado de favoritos (`FavoritesNotifier`), las consultas de detalle público (`GET /materials/:id`) corren en segundo plano sin bloquear la lista, marcan `available: false` ante un `404` y vuelven a consultar el detalle al refrescar si Quality sigue indicando `available: true`.

### Criterio 3: Agregar, listar y quitar favoritos funciona con el usuario activo
- Verificado tanto en las suites automatizadas (`6/6` en regresión integrada, `9/9` en acciones y `11/11` en listado personal) como en el recorrido Android integrado sobre `ApuntesUCT-1.0.0+2-820cd3f-qa-debug.apk` contra `https://apuntesuct-api.inf.uct.cl/api/v1`:
  - `PUT /api/v1/quality/materials/:id/favorite` y `DELETE /api/v1/quality/materials/:id/favorite` se envían con `Authorization: Bearer <accessToken>` y sin cabecera `Content-Type` en solicitudes sin cuerpo (`161b355`).
  - La pestaña **Guardados** en `HomeScreen` y `ProfileScreen` navega directamente a `/favorites` (`Mis Favoritos`, `5958078`), donde `FavoritesScreen` consulta automáticamente `GET /api/v1/quality/favorites/me`, sincroniza bajas recargando la primera página y protege todas las páginas frente a un `PUT` confirmado en vuelo.

### Criterio 4: Resultados reales y casos bloqueados por la API

| Capacidad / Operación | Endpoint Gateway | Estado en Regresión | Observación Técnica / Bloqueo de API |
| --- | --- | :---: | --- |
| Búsqueda por texto, filtros jerárquicos y orden (`createdAt`, `title`, `year`) | `GET /api/v1/search` | 🟢 **Operativo (Android + Kubero HTTPS)** | Verificado con catálogo real UCT y material sintético QA (`200 OK`, paginación sin duplicados). |
| Señal de verificación en resultados de búsqueda (`verified`) | `GET /api/v1/search` | 🟢 **Operativo** | Presente en `SearchResultDto` (`verified: boolean`). |
| Ordenamiento por valoración (`rating`), verificación (`verified`) o reputación (`reputation`) | `GET /api/v1/search?sortBy=rating\|verified\|reputation` | 🔴 **Bloqueado en Gateway Desplegado (`HTTP 503`)** | Aunque `#472` conectó las señales en código Backend, en el Gateway HTTPS desplegado (`https://apuntesuct-api.inf.uct.cl/api/v1`) consultar `sortBy=rating`, `verified` o `reputation` responde **`HTTP 503 Service Unavailable`** (pendiente de promoción de cambios en `#570` / `#579`). Mobile mantiene estas opciones con `isPublished: false` en `SearchSortOption` sin mostrarlas como funcionales ni simular ranking local. |
| Agregar, listar y quitar favoritos personales | `PUT` / `DELETE /api/v1/quality/materials/:id/favorite`<br>`GET /api/v1/quality/favorites/me` | 🟢 **Operativo (Android + Kubero HTTPS)** | Desplegado en Kubero (`#467`) y verificado en Android (`APK 1.0.0+2`, `820cd3f`) desde detalle y `Inicio -> Guardados`. |

---

## 4. Hallazgos y Correcciones Registradas Durante el Ciclo de Regresión

1. **Visibilidad del botón de favorito en tarjetas provenientes de Search Service (`MaterialSummaryCard`)**:
   - `SearchResultDto` sólo indexa materiales publicados sin campo `status` (`status = 'UNKNOWN'` en cliente). Se habilitó `MaterialFavoriteButton` para resultados de `/search` manteniéndolo oculto para estados explícitamente no publicados (`PENDING_REVIEW`, `REJECTED`, `WITHDRAWN`, `RETIRED`).
2. **Protección ante disposición de contenedor y carreras de paginación (`DiscoveryMaterialsNotifier` y `FavoritesNotifier`)**:
   - Guardas `ref.mounted` e invalidación por operación/sesión en búsqueda y favoritos; enriquecimiento no bloqueante de detalles públicos (`GET /materials/:id`) y recuperación tras `404` previo al refrescar (`#542` / `96af184`).
3. **Navegación a `Mis Favoritos` desde `Guardados` y cabeceras HTTP en mutaciones sin cuerpo (`5958078`, `161b355`)**:
   - Se conectó el destino `Guardados` del navegador inferior a `/favorites` (`Mis Favoritos`) y se omitió `Content-Type: application/json` en solicitudes sin cuerpo (`PUT`/`DELETE` de favoritos), cubriendo ambos casos en la prueba de extremo a extremo con `MyApp` + `appRouter`.
