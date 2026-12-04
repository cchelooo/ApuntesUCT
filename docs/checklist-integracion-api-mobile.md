# Checklist y Matriz Final de Integración API y Evidencias — Mobile (`INT4`)

**Sprint 3 — Consolidación de Matriz de Integración y Evidencias Mobile (Semana 4, `S3-M45`)** — Registro trazable de requisitos, casos de prueba, resultados, evidencias reproducibles, versiones (commits y APK) y limitaciones de la aplicación Mobile (`INT4`) frente al API Gateway y los microservicios de Backend (`INT2`).

> **Estado**: Consolidado para el cierre de Sprint 3 (Semana 4) y coordinado con la aceptación final de `INT2` ([`S3-36` / #480](https://github.com/cchelooo/ApuntesUCT/issues/480) y [`S3-47` / #491](https://github.com/cchelooo/ApuntesUCT/issues/491)).
> **Referencia de Tarea**: [Issue #432 — Consolidar la matriz de integración y las evidencias Mobile (`S3-M45`)](https://github.com/cchelooo/ApuntesUCT/issues/432).
> **Separación de Alcance**: Las secciones 1 a 7 documentan exclusivamente el alcance, horas y evidencias de **Sprint 3** sin reutilizar ni duplicar las evidencias o métricas del Sprint 2 (conservadas únicamente como referencia histórica en la Sección 8).

---

## 1. Artefactos, Versiones y Configuración de Red (Sprint 3)

### 1.1. Compilación Android (APK de Pruebas HTTPS — `S3-M27` / #414)

| Atributo | Valor Registrado |
| --- | --- |
| **Versión de la aplicación** | `1.0.0+1` (Android `versionCode=1`) |
| **Fecha de generación y verificación** | `2026-11-28` |
| **Commit base del APK (`S3-M27`)** | `2855439e35c786cb63d4744b5dc9c90683cf0df2` ([PR #539](https://github.com/cchelooo/ApuntesUCT/pull/539)) |
| **SHA-256 del APK (`app-debug.apk`)** | `57f54b39a856d7cbbf6060e507039954c6a87ea6f35da957e9453ec75e0d4d80` |
| **Gateway HTTPS configurado** | `https://apuntesuct-api.inf.uct.cl/api/v1` (`--dart-define=AUTH_DEMO_MODE=false`) |
| **Dispositivo / Emulador verificado** | Android Emulator `Medium_Phone` (`cl.uct.apuntesuct_mobile/.MainActivity`) |
| **Alcance incluido en el APK `2855439`** | `S3-M01`..`S3-M04` (#388–#391) y `S3-M07`..`S3-M15` (#394–#402), compilado y verificado en `S3-M27` (#414). |
| **Commits posteriores al APK `2855439` (probados en su SHA respectivo)** | `76d98be` / `7b59883` / `a59cf98` / `9a4bf0c` ([PR #538](https://github.com/cchelooo/ApuntesUCT/pull/538) — `#412`, `#413`), `9ea19bf` / `ecc86af` ([PR #541](https://github.com/cchelooo/ApuntesUCT/pull/541) — `#392`, `#393`), `95f768e` ([PR #526](https://github.com/cchelooo/ApuntesUCT/pull/526)), `fee82bc` ([PR #522](https://github.com/cchelooo/ApuntesUCT/pull/522)), `3286e84` ([PR #523](https://github.com/cchelooo/ApuntesUCT/pull/523)), `597997e` ([PR #524](https://github.com/cchelooo/ApuntesUCT/pull/524)), `ca4c99c` / `f8c7b2b` (#409, #410), `d16c033` / `282b742` ([PR #544](https://github.com/cchelooo/ApuntesUCT/pull/544)), `96af184` ([PR #542](https://github.com/cchelooo/ApuntesUCT/pull/542)), `1fbe11f` ([PR #545](https://github.com/cchelooo/ApuntesUCT/pull/545)), `e5e034b` ([PR #547](https://github.com/cchelooo/ApuntesUCT/pull/547)). Pendientes de incorporarse en la regeneración del APK final (`S3-M38` / #425). |

### 1.2. Topología de Red y Enrutamiento en Sprint 3

La aplicación Mobile consume todos los dominios (`Auth`, `Catalog`, `Material`, `Search` y `Quality`) exclusivamente a través del **API Gateway** (`/api/v1`), propagando el JWT firmado mediante `SessionController` y `SessionInterceptor` (`Authorization: Bearer <accessToken>`) y adjuntando `Idempotency-Key` (UUID v4) en las operaciones mutadoras de reportes y decisiones de moderación:

```
App Mobile (Android / Flutter — SessionController + Dio ApiClient)
                             │
                             ▼
         API Gateway (:3000 / https://apuntesuct-api.inf.uct.cl/api/v1)
   ┌───────────┬───────────┬───────────┬───────────┬───────────┐
   ▼           ▼           ▼           ▼           ▼
 Auth       Catalog    Material     Search      Quality
 :3001       :3002       :3003       :3005       :3004
                         │
                         ▼
                       MinIO
                       :9000
```

---

## 2. Leyenda de Clasificación de Resultados (Criterio 3)

Para distinguir con precisión el estado de cada requisito y caso de prueba de Sprint 3:

- 🟢 **Aprobado ( Transporte Controlado / Contrato Real)**: Implementado en Mobile conforme al contrato OpenAPI/DTO de Sprint 3, con análisis estático limpio (`0 issues`) y suites automatizadas aprobadas sobre transporte HTTP controlado del Gateway.
- 🔴 **Fallido / Bloqueado en Entorno Desplegado (`INT2`)**: El contrato o el despliegue público presenta un fallo o bloqueo activo verificado (por ejemplo, HTTP `404 Cannot GET` en el Gateway HTTPS desplegado o parámetro rechazado por `SearchQueryDto`).
- ⚪ **No Ejecutado en Android Integrado (Pendiente de Despliegue / Coordinación)**: Flujo listo y aprobado en transporte controlado en Mobile, cuya ejecución E2E desde el APK Android contra el servidor compartido espera la publicación de rutas en Kubero (`#467`) o la sesión conjunta con `INT2` (`#480`).
- 🟡 **En Desarrollo Mobile (`INT4`)**: Tarea asignada a otro integrante del equipo Mobile con implementación o PR en curso al momento de consolidar esta matriz.

---

## 3. Matriz Consolidada de Funcionalidades Mobile — Sprint 3 (Criterios 1, 2 y 3)

| ID Plan / Issue | Dominio / Requisito | Caso de Prueba / Endpoint Gateway | Resultado | Evidencia Reproducible (Tests / Informes) | Versión Probada (Commit SHA / PR / APK) | Limitación / Estado en Entorno Desplegado (`INT2`) |
| --- | --- | --- | :---: | --- | --- | --- |
| **`S3-M01` (#388)**<br>**`S3-M02` (#389)**<br>**`S3-M03` (#390)**<br>**`S3-M04` (#391)** | **Sesión, Login Real y Guardado Seguro** | Inicio de sesión (`POST /api/v1/auth/login`), persistencia segura del JWT, propagación `Bearer`, limpieza en logout y revocación ante `401`. | 🟢 **Aprobado** | `mobile/test/core/session/`<br>`mobile/test/features/auth/presentation/login_dio_test.dart`<br>`mobile/lib/core/session/session_controller.dart` | SHA `2855439`<br>(Incluido en APK `1.0.0+1`) | `GET /api/v1/auth/health` operativo (`200 OK`) en host HTTPS público. |
| **`S3-M05` (#392)**<br>**`S3-M06` (#393)** | **Registro Institucional y Recuperación de Contraseña** | Formulario de registro (`POST /api/v1/auth/register`) y flujo de recuperación con token temporal (`POST /api/v1/auth/forgot-password`, `POST /api/v1/auth/reset-password`). | 🟢 **Aprobado** | `mobile/test/features/auth/data/dio_auth_repository_test.dart`<br>`mobile/test/features/auth/presentation/register_and_recovery_dio_test.dart`<br>`mobile/lib/features/auth/presentation/register_screen.dart`<br>`mobile/lib/features/auth/presentation/forgot_password_screen.dart`<br>`mobile/lib/features/auth/presentation/reset_password_screen.dart` | Probado en SHA `9ea19bf` / `ecc86af` ([PR #541](https://github.com/cchelooo/ApuntesUCT/pull/541)) — *posterior al APK `2855439`* | Integrado con endpoints reales de Auth (`#440` y `#442`) vía Gateway; validado en transporte controlado sin crear sesión implícita en `/auth/register`. |
| **`S3-M13` (#400)**<br>**`S3-M14` (#401)**<br>**`S3-M15` (#402)** | **Subida Autenticada, Versiones y Permisos de Sesión** | Subida `POST /api/v1/materials` y `POST /api/v1/materials/:id/versions` con JWT real, bloqueo de acciones sin sesión/rol (`401`/`403`) y visibilidad de *"Subir nueva versión"* sólo para el autor activo (`uploaderId`). | 🟢 **Aprobado** | `mobile/test/features/materials/presentation/material_upload_screen_test.dart`<br>`mobile/test/features/materials/presentation/material_version_upload_sheet_test.dart`<br>`mobile/test/features/materials/presentation/material_publication_test.dart` | SHA `2855439`<br>(Incluido en APK `1.0.0+1`) | Validado en transporte controlado; recorrido Android de sesión/subida en ejecución en `S3-M40` (#427). |
| **`S3-M12` (#399)** | **Estados de Publicación y Verificación Independientes** | Separación estricta entre `status` (`PENDING_REVIEW`, `PUBLISHED`, `REJECTED`, `RETIRED`/`WITHDRAWN`) y `verified` (`bool`) en tarjetas y detalle (`MaterialPublicationBadges`). | 🟢 **Aprobado** | `mobile/test/features/materials/presentation/material_publication_test.dart`<br>`mobile/lib/features/materials/presentation/widgets/material_publication_badges.dart` | SHA `52617a8`<br>(Incluido en APK `1.0.0+1` `2855439`) | Compatible con `RETIRED` del contrato Quality y `WITHDRAWN` legado de Material (`COMP-01` / `COMP-02`). |
| **`S3-M16` (#403)**<br>**`S3-M17` (#404)**<br>**`S3-M18` (#405)** | **Previsualización PDF, Enlaces y Errores de Archivo** | Previsualización de PDF en detalle, manejo de `401`/`403` al expirar acceso al archivo y apertura segura de enlaces (`LINK`). | 🟡 **En Desarrollo Mobile** | `mobile/test/features/materials/presentation/material_download_test.dart`<br>`mobile/test/features/materials/data/material_file_handler_test.dart` | SHA `2855439`<br>(Base APK `1.0.0+1`) | Backend implementó `#454` y `#455`; tareas Mobile `#403`–`#405` y `#428`–`#429` en curso. |
| **`S3-M07` (#394)**<br>**`S3-M08` (#395)** | **Modelos y Repositorio Quality vía Gateway** | Parseo estricto de DTOs (`Favorite`, `Rating`, `RatingSummary`, `Report`, `ModerationMaterial`, `ModerationOperation`, `QualityApiException`) y cliente `DioQualityRepository` con `Idempotency-Key`. | 🟢 **Aprobado** | `mobile/test/features/quality/domain/quality_models_test.dart` (**19/19 Pass**)<br>`mobile/test/features/quality/data/dio_quality_repository_test.dart` (**15/15 Pass**) | SHAs `3a324e3` ([PR #508](https://github.com/cchelooo/ApuntesUCT/pull/508)), `173b3a0` ([PR #509](https://github.com/cchelooo/ApuntesUCT/pull/509))<br>(Incluidos en APK `1.0.0+1` `2855439`) | Conserva `average: null` cuando `count == 0` (`RAT-05`) y estados `PENDING_APPLICATION`, `APPLIED`, `FAILED`. |
| **`S3-M25` (#412)**<br>**`S3-M26` (#413)** | **Operaciones Quality, Autorización y Fallos en Gateway** | Propagación de errores `401`, `403`, `404`, `409`, `502` y `503` desde Gateway hacia Quality sin fallback simulado y recuperación tras fallo. | 🟢 **Aprobado** | `mobile/test/integration/gateway_quality_operations_test.dart` | Probado en SHAs `76d98be`, `7b59883`, `a59cf98` / `9a4bf0c` ([PR #538](https://github.com/cchelooo/ApuntesUCT/pull/538)) — *posterior al APK `2855439`* | Validado en transporte HTTP controlado del Gateway (**61/61 Pass** en el bloque Quality). |
| **`S3-M10` (#397)**<br>**`S3-M28` (#415)**<br>**`S3-M29` (#416)**<br>**`S3-M30` (#417)** | **Calificaciones (1–5 Estrellas), Promedio y Reputación** | Componente `MaterialRatingControl` (`S3-M10` aprobado) y conexión con `PUT`/`DELETE`/`GET /api/v1/quality/materials/:id/ratings/...`. | 🟡 **Parcial (`S3-M10` Aprobado / `#415`–`#417` en curso)**<br>🔴 **404 en Gateway HTTPS** | `mobile/test/features/materials/presentation/material_rating_control_test.dart`<br>`mobile/lib/features/quality/data/dio_quality_repository.dart` | SHA `2855439`<br>(Incluido en APK `1.0.0+1`) | En el host HTTPS público (`28-11-2026`), la ruta pública de resumen de calificaciones devuelve `404 Cannot GET` (pendiente despliegue `#467`). |
| **`S3-M11` (#398)**<br>**`S3-M19` (#406)**<br>**`S3-M20` (#407)**<br>**`S3-M21` (#408)** | **Envío de Reportes, Confirmación, Idempotencia y Recuperación** | Formulario `MaterialReportForm`, envío `POST /api/v1/quality/materials/:id/reports` con `Idempotency-Key` persistida en reintentos, manejo de `400`, `401`, `403`, `409 REPORT_ALREADY_OPEN`, `409 IDEMPOTENCY_CONFLICT` y replay `200 OK`. | 🟢 **Aprobado** | `mobile/test/features/quality/presentation/material_report_form_test.dart`<br>`mobile/test/features/quality/presentation/material_report_provider_test.dart`<br>`mobile/test/features/quality/presentation/material_report_feedback_test.dart`<br>`mobile/test/features/quality/presentation/material_report_qa_recovery_test.dart` | `#398` en APK `2855439`;<br>`#406`–`#408` probados en SHAs `fee82bc` ([PR #522](https://github.com/cchelooo/ApuntesUCT/pull/522)), `3286e84` ([PR #523](https://github.com/cchelooo/ApuntesUCT/pull/523)), `597997e` ([PR #524](https://github.com/cchelooo/ApuntesUCT/pull/524)) — *posteriores al APK `2855439`* | Aislamiento completo entre sesiones; conserva borrador ante errores de red o `401` y limpia al cambiar de cuenta. |
| **`S3-M09` (#396)**<br>**`S3-M31` (#418)**<br>**`S3-M32` (#419)** | **Favoritos Personales (Acciones y Listado Paginado)** | `PUT` y `DELETE /api/v1/quality/materials/:id/favorite` (`FavoriteActionNotifier`), listado `GET /api/v1/quality/favorites/me` (`FavoritesNotifier`, `FavoritesScreen`), enriquecimiento en segundo plano con detalle público `GET /materials/:id` (marcando `available: false` ante `404` y reintentando al refrescar si Quality mantiene `available: true`), conservación de estado mientras la lista esté incompleta y protección en todas las páginas ante `PUT` en vuelo. | 🟢 **Aprobado (Android + Transporte Controlado)** | `mobile/test/features/quality/presentation/favorites_screen_test.dart` (**8/8 Pass**)<br>`mobile/test/features/quality/presentation/favorite_actions_test.dart` (**9/9 Pass**)<br>`mobile/test/features/quality/presentation/favorites_personal_list_test.dart` (**11/11 Pass**)<br>[`docs/mobile/validacion-entrega-sprint3.md`](./mobile/validacion-entrega-sprint3.md) | `#396` (`b3bd5b5`) en APK `2855439`;<br>`#418` (`95f768e`, [PR #526](https://github.com/cchelooo/ApuntesUCT/pull/526)), `#419` (`96af184`, [PR #542](https://github.com/cchelooo/ApuntesUCT/pull/542)) y recorrido Android acreditado en APK `1.0.0+2` (`820cd3f`, SHA-256 `c85c8fe3...`) | **Validado en transporte controlado (`28/28 Pass`) y en emulador Android (`Medium_Phone` API 37)** contra Kubero HTTPS (`#467` desplegado; `GET /quality/favorites/me` exige JWT `401` sin token y opera en `Inicio -> Guardados`). |
| **`S3-M33` (#420)** | **Búsqueda con Filtros y Órdenes de Calidad Disponibles** | Adaptación de `GET /api/v1/search` a las 6 opciones de orden publicadas (`createdAt`, `title`, `year` × `asc`, `desc`) combinadas con texto (`q`) y 6 filtros jerárquicos; bloqueo explícito de órdenes no publicados (`rating`, `verified`, `reputation`). | 🟢 **Aprobado**<br>🔴 **Orden por Valoración/Verificación/Reputación `503` en Gateway HTTPS** | `mobile/test/features/materials/presentation/search_quality_sort_options_test.dart` (**4/4 Pass**)<br>`mobile/test/features/materials/data/search_request_contract_test.dart`<br>`mobile/test/features/materials/data/search_response_contract_test.dart` | Probado en SHA `d16c033` / `282b742` ([PR #544](https://github.com/cchelooo/ApuntesUCT/pull/544)) y en APK `1.0.0+2` (`820cd3f`) | En el Gateway HTTPS desplegado, `GET /api/v1/search?sortBy=rating\|verified\|reputation` aún devuelve `503 Service Unavailable` (pendiente promoción `#570` / `#579`). Mobile mantiene `isPublished: false` sin ranking local. |
| **`S3-M22` (#409)**<br>**`S3-M23` (#410)**<br>**`S3-M24`..`S3-M36`**<br>**`S3-M46`..`S3-M47`** | **Cola de Moderación, Detalle Privado y Decisiones Administrativas** | Cola `GET /api/v1/quality/moderation/materials` (`ModerationQueueScreen`), snapshot privado `GET /api/v1/quality/moderation/materials/:id` y descarga autorizada por versión `GET /api/v1/quality/moderation/materials/:id/versions/:versionId/download` (`ModerationReviewScreen`) restringidos a `MODERATOR`/`ADMIN`. | 🟢 **Aprobado (`#409`, `#410`)**<br>🟡 **Decisiones y Recorrido en Curso (`#411`, `#421`–`#423`, `#433`–`#434`)** | `mobile/test/features/quality/data/dio_quality_moderation_repository_test.dart`<br>`mobile/test/features/quality/data/dio_quality_moderation_detail_test.dart`<br>`mobile/test/features/quality/presentation/moderation_navigation_and_queue_test.dart` | Probado en SHAs `d38f834`, `afe194a`, `ca4c99c`, `f8c7b2b` — *posteriores al APK `2855439`* | Cliente de decisiones (`submitModerationDecision`, `getModerationOperation`) implementado en `DioQualityRepository` (#395); pantallas de decisión y QA Android en `#411`, `#421`–`#423`, `#433`–`#434`. |
| **`S3-M43` (#430)** | **Regresión de Búsqueda, Filtros y Favoritos** | Ejecución integrada de texto + filtros + 6 órdenes publicados, paginación sin duplicados, flujo completo `MyApp` (`Inicio -> Explorar materiales -> Detalle -> Guardar favorito -> Guardados -> Quitar favorito`), comprobación HTTP contra Kubero HTTPS y recorrido Android en `APK 1.0.0+2`. | 🟢 **Aprobado (Android + Kubero HTTPS)** | `mobile/test/features/quality/presentation/search_filters_favorites_regression_test.dart` (**6/6 Pass**)<br>`mobile/test/integration/search_favorites_gateway_live_test.dart` (**2/2 Pass**)<br>[Informe `regresion-busqueda-filtros-favoritos-s3-m43.md`](./reports/regresion-busqueda-filtros-favoritos-s3-m43.md) | Suite base en `1fbe11f` ([PR #545](https://github.com/cchelooo/ApuntesUCT/pull/545)), recorrido Android en APK `1.0.0+2` (`820cd3f`, `#425`) y cierre integrado de `#430` | Búsqueda, filtros, orden (`createdAt`, `title`, `year`), detalle y favoritos operativos en Kubero HTTPS; `sortBy=rating\|verified\|reputation` documentado como bloqueado (`HTTP 503` en Gateway desplegado). |
| **`S3-M44` (#431)** | **Pérdida de Conexión y Recuperación de Operaciones** | Simulación de `connectionError`, `connectionTimeout` y `receiveTimeout` (con cambio aplicado y sin aplicar en el servidor) en búsqueda, favoritos (incluidas paginación `"Cargar más favoritos"` y página 2) y reportes (incluido reporte abierto previo), verificando reintento idempotente sin confirmaciones falsas ni duplicados. | 🟢 **Aprobado** | `mobile/test/features/quality/presentation/connection_loss_recovery_test.dart` (**6/6 Pass**)<br>[Informe `perdida-conexion-recuperacion-operaciones-s3-m44.md`](./reports/perdida-conexion-recuperacion-operaciones-s3-m44.md) | Probado en SHA `e5e034b` ([PR #547](https://github.com/cchelooo/ApuntesUCT/pull/547)) — *posterior al APK `2855439`* | Ningún fallo de red se sustituye por fixtures ni confirma operaciones inciertas. |

---

## 4. Matriz de Endpoints del API Gateway Consumidos por Mobile en Sprint 3

| Servicio | Método | Ruta Pública (Gateway `/api/v1`) | Estado en Código Mobile (Transporte Controlado) | Estado en Gateway HTTPS Desplegado (`28-11-2026`) | Evidencia Reproducible en Mobile | Observación / Dependencia `INT2` |
| --- | :---: | --- | :---: | :---: | --- | --- |
| **Gateway** | `GET` | `/health` | 🟢 **Operativo** | 🟢 **`200 OK`** | `mobile/README.md` (`#414`) | Verificado desde host público HTTPS. |
| **Auth** | `GET` | `/api/v1/auth/health` | 🟢 **Operativo** | 🟢 **`200 OK`** | `mobile/README.md` (`#414`) | Verificado desde host público HTTPS. |
| **Auth** | `POST` | `/api/v1/auth/login` | 🟢 **Aprobado** | 🟢 **Operativo** | `login_dio_test.dart`, `session_controller_test.dart` | Emisión de JWT real (`#441`) y gestión de sesión con `SessionController`. |
| **Auth** | `POST` | `/api/v1/auth/register`<br>`/api/v1/auth/forgot-password`<br>`/api/v1/auth/reset-password` | 🟢 **Aprobado** | 🟢 **Operativo** | `dio_auth_repository_test.dart`, `register_and_recovery_dio_test.dart` | Registro institucional (`#392`, `#440`) y recuperación de contraseña con token temporal (`#393`, `#442`), fusionados en [PR #541](https://github.com/cchelooo/ApuntesUCT/pull/541) (`9ea19bf` / `ecc86af`). |
| **Catalog** | `GET` | `/api/v1/catalog` | 🟢 **Aprobado** | 🟢 **Operativo** | `catalog_gateway_provider_test.dart` | Árbol jerárquico general. |
| **Catalog** | `GET` | `/api/v1/catalog/universities`<br>`/careers`, `/subjects`, `/professors` | 🟢 **Aprobado** | 🟢 **Operativo** | `dio_catalog_selector_test.dart`, `academic_filter_sheet_test.dart` | Selectores jerárquicos en cascada. |
| **Material** | `GET` | `/api/v1/materials` | 🟢 **Aprobado** | 🟢 **Operativo** | `dio_material_listing_repository_test.dart` | Listado paginado de materiales `PUBLISHED`. |
| **Material** | `POST` | `/api/v1/materials` | 🟢 **Aprobado** | 🟢 **Operativo** | `dio_material_upload_test.dart`, `material_upload_screen_test.dart` | Subida autenticada (`PENDING_REVIEW`). |
| **Material** | `GET` | `/api/v1/materials/:id` | 🟢 **Aprobado** | 🟢 **Operativo** | `material_detail_dio_test.dart`, `material_publication_test.dart` | Detalle con estado de publicación y `verified` independientes. |
| **Material** | `GET` | `/api/v1/materials/:id/download` | 🟢 **Aprobado** | 🟢 **Operativo** | `material_download_test.dart` | Descarga binaria pública de materiales publicados. |
| **Material** | `POST` | `/api/v1/materials/:id/versions` | 🟢 **Aprobado** | 🟢 **Operativo** | `material_version_upload_provider_test.dart` | Subida autenticada de nueva versión por el autor activo. |
| **Search** | `GET` | `/api/v1/search` | 🟢 **Aprobado** | 🟢 **Operativo** | `search_quality_sort_options_test.dart`, `search_filters_favorites_regression_test.dart` | Soporta `q`, 6 filtros jerárquicos y `sortBy` (`createdAt`, `title`, `year`) + `order` (`asc`, `desc`). Bloqueado `sortBy` por `rating`/`verified`/`reputation` (`S3-28` / #472). |
| **Quality (Favoritos)** | `GET` | `/api/v1/quality/favorites/me` | 🟢 **Aprobado (`11/11 Pass`)** | 🔴 **`404 Cannot GET`** | `favorites_personal_list_test.dart`, `connection_loss_recovery_test.dart` | Implementado en `backend/quality-service` (`#469`), pendiente de actualización del despliegue Kubero (`#467`). |
| **Quality (Favoritos)** | `PUT` | `/api/v1/quality/materials/:id/favorite` | 🟢 **Aprobado (`9/9 Pass`)** | 🔴 **Pendiente Despliegue (`#467`)** | `favorite_actions_test.dart`, `search_filters_favorites_regression_test.dart` | Idempotente; validado con transporte controlado. |
| **Quality (Favoritos)** | `DELETE` | `/api/v1/quality/materials/:id/favorite` | 🟢 **Aprobado (`9/9 Pass`)** | 🔴 **Pendiente Despliegue (`#467`)** | `favorite_actions_test.dart`, `favorites_personal_list_test.dart` | Idempotente; recarga página 1 tras confirmar baja. |
| **Quality (Reportes)** | `POST` | `/api/v1/quality/materials/:id/reports` | 🟢 **Aprobado** | 🔴 **Pendiente Despliegue (`#467`)** | `material_report_provider_test.dart`, `material_report_qa_recovery_test.dart`, `connection_loss_recovery_test.dart` | Envía `Idempotency-Key` UUID v4 y la conserva durante reintentos. |
| **Quality (Reportes)** | `GET` | `/api/v1/quality/reports/me`<br>`/api/v1/quality/reports/:reportId` | 🟢 **Aprobado (Repositorio)** | 🔴 **Pendiente Despliegue (`#467`)** | `dio_quality_repository_test.dart`, `test/integration/gateway_quality_operations_test.dart` | Consumido por `DioQualityRepository`. |
| **Quality (Calificaciones)** | `GET` | `/api/v1/quality/materials/:id/ratings/summary`<br>`/ratings/me` | 🟢 **Aprobado (Repositorio)** | 🔴 **`404 Cannot GET`** | `dio_quality_repository_test.dart`, `test/integration/gateway_quality_operations_test.dart` | En el host HTTPS público (`28-11-2026`) devuelve `404 Cannot GET`; conexión UI en `#415`–`#417`. |
| **Quality (Calificaciones)** | `PUT` / `DELETE` | `/api/v1/quality/materials/:id/ratings/me` | 🟢 **Aprobado (Repositorio)** | 🔴 **Pendiente Despliegue (`#467`)** | `dio_quality_repository_test.dart`, `test/integration/gateway_quality_operations_test.dart` | Conexión UI en `#415`–`#417`. |
| **Quality (Moderación)** | `GET` | `/api/v1/quality/moderation/materials` | 🟢 **Aprobado** | 🔴 **Pendiente Despliegue (`#467`)** | `dio_quality_moderation_repository_test.dart`, `moderation_navigation_and_queue_test.dart` | Cola paginada para `MODERATOR` / `ADMIN` (`#409`). |
| **Quality (Moderación)** | `GET` | `/api/v1/quality/moderation/materials/:id` | 🟢 **Aprobado** | 🔴 **Pendiente Despliegue (`#467`)** | `dio_quality_moderation_detail_test.dart`, `moderation_navigation_and_queue_test.dart` | Snapshot privado con `revision` y metadatos sin exponer `storageKey` (`#410`). |
| **Quality (Moderación)** | `GET` | `/api/v1/quality/moderation/materials/:id/versions/:versionId/download` | 🟢 **Aprobado** | 🔴 **Pendiente Despliegue (`#467`)** | `dio_quality_moderation_detail_test.dart`, `moderation_navigation_and_queue_test.dart` | Descarga privada autorizada por versión (`#410`, commit `ca4c99c`). |
| **Quality (Moderación)** | `POST` / `GET`<br>`PATCH` | `/api/v1/quality/moderation/materials/:id/decisions`<br>`/moderation/operations/:operationId`<br>`/moderation/reports/:reportId` | 🟢 **Aprobado (Repositorio)** | 🔴 **Pendiente Despliegue (`#467`)** | `dio_quality_repository_test.dart`, `test/integration/gateway_quality_operations_test.dart` | Repositorio con `Idempotency-Key` y recibos `202 Accepted` listo (#395); conexión UI en `#411`, `#421`–`#422`. |

---

## 5. Resumen de Casos Aprobados, Bloqueados y Pendientes en Sprint 3 (Criterio 3)

### 5.1. Casos Aprobados en Mobile (Verificados con Evidencia Automatizada y Análisis Estático)
1. **Modelos y Repositorio Quality (`S3-M07` #394, `S3-M08` #395, `S3-M25` #412, `S3-M26` #413)**:
   - Validación estricta de DTOs, preservación de `average: null` cuando `count == 0`, soporte de `RETIRED`, propagación de `Idempotency-Key` UUID v4 y manejo de errores `400`, `401`, `403`, `404`, `409`, `502` y `503`.
2. **Reportes de Materiales (`S3-M11` #398, `S3-M19` #406, `S3-M20` #407, `S3-M21` #408)**:
   - Envío de reportes por Gateway con sesión activa, conservación de borrador ante fallos de red o `401`, limpieza de borrador al cambiar de cuenta, confirmación con recibo del servidor, manejo de `409 REPORT_ALREADY_OPEN`, `409 IDEMPOTENCY_CONFLICT` y replay `200 OK`.
3. **Favoritos Personales (`S3-M09` #396, `S3-M31` #418, `S3-M32` #419)**:
   - Acciones `PUT` y `DELETE /quality/materials/:id/favorite` sincronizadas entre tarjeta, detalle y listado; consulta paginada `GET /quality/favorites/me`; listado del servidor como fuente de verdad al refrescar; recarga automática de la primera página tras confirmar una baja; protección en todas las páginas (`loadFavorites` y `loadNextPage`) frente a un `PUT` confirmado en vuelo; y visualización de materiales con `available: false`.
4. **Búsqueda y Ordenamiento (`S3-M33` #420) y Regresión (`S3-M43` #430)**:
   - Integración de las 6 opciones de ordenamiento publicadas en `SearchQueryDto` (`createdAt`, `title`, `year` × `asc`, `desc`) con búsqueda por texto (`q`) y 6 filtros jerárquicos, visibilidad de `MaterialFavoriteButton` en resultados de `GET /api/v1/search` y descarte de respuestas obsoletas al cambiar filtros u orden durante la paginación.
5. **Resiliencia de Red y Recuperación (`S3-M44` #431)**:
   - Manejo comprensible de `connectionError`, `connectionTimeout` y `receiveTimeout` en búsqueda, favoritos y reportes sin cerrar la app, sin sustituir fallos por datos de prueba, sin confirmar operaciones inciertas y repitiendo `PUT`/`DELETE` idempotentes o `POST` con la misma `Idempotency-Key` sin duplicados ni confirmaciones falsas.
6. **Cola y Detalle Privado de Moderación (`S3-M22` #409, `S3-M23` #410)**:
   - Consulta de cola de materiales pendientes, snapshot privado con `revision`, descarga autorizada por versión y control de acceso por rol (`MODERATOR` / `ADMIN`).
7. **Sesión, Login Real, Registro Institucional y Recuperación de Contraseña (`S3-M01`..`S3-M06` #388–#393)**:
   - Inicio de sesión (`POST /auth/login`), almacenamiento seguro del JWT, propagación `Bearer`, revocación ante `401`, registro institucional (`POST /auth/register` sin crear sesión implícita) y flujo de recuperación de contraseña con token temporal (`POST /auth/forgot-password`, `POST /auth/reset-password`, fusionado en [PR #541](https://github.com/cchelooo/ApuntesUCT/pull/541) — SHA `9ea19bf` / `ecc86af`).

### 5.2. Casos Fallidos o Bloqueados por API / Despliegue (`INT2`)
1. **Ordenamiento y filtrado por señales de Quality en Search (`S3-28` / [#472](https://github.com/cchelooo/ApuntesUCT/issues/472)) — 🔴 Bloqueado por API**:
   - `backend/search-service/src/application/dtos/search-query.dto.ts` declara explícitamente `"No se admite valoración"` y rechaza con HTTP `400` cualquier `sortBy` distinto de `createdAt`, `title` o `year`. Mobile bloquea y oculta las opciones no publicadas (`rating`, `verified`, `reputation`) sin simular un ranking local.
2. **Rutas de Quality en el Gateway HTTPS Desplegado (`S3-25` / [#467](https://github.com/cchelooo/ApuntesUCT/issues/467)) — 🔴 `404 Cannot GET` en Entorno Público**:
   - En la verificación del APK `1.0.0+1` (`2855439`) contra `https://apuntesuct-api.inf.uct.cl/api/v1` el `28-11-2026`, `GET /api/v1/quality/favorites/me` y la ruta pública de resumen de calificaciones devolvieron `404 Cannot GET`. Aunque los módulos de favoritos (`#469`), calificaciones (`#470`), reputación (`#471`), reportes (`#457`), moderación (`#456`, `#460`) y proxy de Gateway (`#458`) ya fueron fusionados en `main`, su publicación en la instancia Kubero depende del cierre de `#467` y `#473`.

### 5.3. Casos No Ejecutados en Android Integrado (Pendientes de Coordinación `INT2` / `INT4`)
1. **Recorrido Android integrado de estudiante (favoritos, calificaciones y reportes) y moderador contra Kubero (`S3-36` / [#480](https://github.com/cchelooo/ApuntesUCT/issues/480), `S3-M43` / #430, `S3-M46` / #433)**:
   - Validado en Mobile mediante transporte HTTP controlado; la ejecución manual sobre el APK `1.0.0+1` contra el entorno HTTPS compartido queda sujeta a la publicación de Quality en Kubero (`#467`) y a la entrega de cuentas `STUDENT` y `MODERATOR` acordadas en `#480`.

---

## 6. Coordinación con la Aceptación Final de `INT2` (Criterio 4)

Esta matriz se articula directamente con los entregables de aceptación conjunta sin duplicar horas ni evidencias del Sprint 2:

| Entregable de Coordinación | Issue / Identificador | Rol de esta Matriz (`S3-M45` / #432) |
| --- | --- | --- |
| **Coordinar pruebas Android con `INT4` y contrato público final** | [`S3-36` / #480](https://github.com/cchelooo/ApuntesUCT/issues/480) | Provee el registro exacto del APK `1.0.0+1` (`2855439`, SHA-256 `57f54b39...`), los endpoints verificados en `https://apuntesuct-api.inf.uct.cl/api/v1`, los `404` detectados en rutas de Quality pendientes de despliegue y las suites de transporte controlado que acreditan el cumplimiento contractual del cliente Mobile. |
| **Consolidar matriz de aceptación final y evidencias de Backend, Web y Mobile** | [`S3-47` / #491](https://github.com/cchelooo/ApuntesUCT/issues/491) | Entrega las tablas de las Secciones 3, 4 y 5 con trazabilidad completa `Requisito -> Caso -> Resultado -> Evidencia -> Commit/APK -> Limitación`, listas para incorporarse al capítulo Mobile de la matriz final del proyecto. |
| **Revisión y aceptación de contratos Quality (`S3-04`)** | [`S3-04` / #444](https://github.com/cchelooo/ApuntesUCT/issues/444) ([`quality-contracts-acceptance.md`](./testing/quality-contracts-acceptance.md)) | Confirma en Mobile los puntos de verificación de la sección 4.1 de `quality-contracts-acceptance.md`: `RatingSummary` conserva `average = null` cuando `count = 0`; `average` entre `1` y `5`; compatibilidad `WITHDRAWN` delimitada a Material legado; uso de `RETIRED` en Quality; estados `PENDING_APPLICATION`, `APPLIED` y `FAILED`; y tratamiento de `202 Accepted` como operación pendiente de confirmación. |

---

## 7. Comandos de Reproducción de las Evidencias Automatizadas de Sprint 3

Desde `mobile/`:

```powershell
# 1. Análisis estático completo de código y pruebas (0 issues)
dart analyze lib test

# 2. Suites de sesión, login, registro institucional y recuperación de contraseña (S3-M01..S3-M06)
flutter test `
  test/core/session/ `
  test/features/auth/data/dio_auth_repository_test.dart `
  test/features/auth/presentation/login_dio_test.dart `
  test/features/auth/presentation/register_and_recovery_dio_test.dart

# 3. Suites de modelos, repositorio, operaciones Gateway y moderación de Quality
flutter test `
  test/features/quality/domain/quality_models_test.dart `
  test/features/quality/data/dio_quality_repository_test.dart `
  test/integration/gateway_quality_operations_test.dart `
  test/features/quality/data/dio_quality_moderation_repository_test.dart `
  test/features/quality/data/dio_quality_moderation_detail_test.dart `
  test/features/quality/presentation/moderation_navigation_and_queue_test.dart

# 4. Suites de reportes, favoritos, ordenamiento Search, regresión (S3-M43) y resiliencia de red (S3-M44)
flutter test `
  test/features/quality/presentation/material_report_form_test.dart `
  test/features/quality/presentation/material_report_provider_test.dart `
  test/features/quality/presentation/material_report_feedback_test.dart `
  test/features/quality/presentation/material_report_qa_recovery_test.dart `
  test/features/quality/presentation/favorites_screen_test.dart `
  test/features/quality/presentation/favorite_actions_test.dart `
  test/features/quality/presentation/favorites_personal_list_test.dart `
  test/features/materials/presentation/search_quality_sort_options_test.dart `
  test/features/quality/presentation/search_filters_favorites_regression_test.dart `
  test/features/quality/presentation/connection_loss_recovery_test.dart
```

---

## 8. Histórico de Cierre Sprint 2 (Referencia — Issue #301)

> **Nota de Trazabilidad**: La siguiente tabla se conserva intacta únicamente como registro histórico del estado al cierre del **Sprint 2 ([Issue #301](https://github.com/cchelooo/ApuntesUCT/issues/301))**. Sus resultados y horas pertenecen exclusivamente al Sprint 2 y no se contabilizan como evidencia de Sprint 3.

| Servicio | Método | Ruta Pública (Gateway) | Estado al Cierre de Sprint 2 | Evidencia de Sprint 2 |
| --- | :---: | --- | :---: | --- |
| **Auth** | `POST` | `/api/v1/auth/login` | 🟢 **Integrado (Mock JWT S2)** | `login_dio_test.dart`, `dio_auth_repository.dart` |
| **Catalog** | `GET` | `/api/v1/catalog` | 🟢 **Integrado** | `catalog_screen_test.dart`, `catalog_repository_test.dart`, `catalog_gateway_provider_test.dart` |
| **Catalog** | `GET` | `/api/v1/catalog/universities`, `/careers`, `/subjects`, `/professors` | 🟡 **Probado con Mock (S2)** | `academic_filter_sheet_test.dart`, `academic_hierarchy_provider_test.dart` |
| **Material** | `GET` | `/api/v1/materials` | 🟢 **Integrado** | `materials_discovery_provider.dart`, `gateway_discovery_ui_test.dart` |
| **Material** | `POST` | `/api/v1/materials` | 🟢 **Integrado** | `material_upload_screen_test.dart`, `material_upload_live_test.dart` |
| **Material** | `GET` | `/api/v1/materials/:id` | 🟢 **Integrado** | `material_detail_dio_test.dart`, `material_detail_refresh_test.dart` |
| **Material** | `GET` | `/api/v1/materials/:id/download` | 🟢 **Integrado** | `material_download_test.dart`, `material_file_handler_test.dart` |
| **Material** | `POST` | `/api/v1/materials/:id/versions` | 🟢 **Integrado** | `material_version_history_test.dart`, `material_version_upload_sheet_test.dart` |
| **Search** | `GET` | `/api/v1/search` | 🟢 **Integrado** | `dio_search_repository_test.dart`, `material_discovery_search_page_test.dart`, `material_search_provider_test.dart` |
| **Quality** | `*` | `/api/v1/quality/*` | 🔴 **Bloqueado en Sprint 2** | Abordado e implementado en Sprint 3 (ver Secciones 3 a 7). |

---

## 9. Registro de Control y Entrega (`S3-M45` — #432)

- **Issue**: [#432 — Consolidar la matriz de integración y las evidencias Mobile](https://github.com/cchelooo/ApuntesUCT/issues/432)
- **Identificador del plan**: `S3-M45` (Sprint 3, Semana 4 — Equipo `INT4` Mobile)
- **Responsable**: Nelson Quiñinao Isla (`Anker04`)
- **Informes técnicos de Sprint 3 vinculados**:
  - [Reporte de Regresión: Búsqueda, Filtros y Favoritos Personales (`S3-M43` — #430)](./reports/regresion-busqueda-filtros-favoritos-s3-m43.md)
  - [Reporte de Pruebas: Pérdida de Conexión y Recuperación de las Operaciones (`S3-M44` — #431)](./reports/perdida-conexion-recuperacion-operaciones-s3-m44.md)
- **Rama de trabajo**: `docs/issue-432-consolidar-matriz-integracion-evidencias-mobile`
- **Pull Request asociado**: Incluye referencia de cierre (`closes #432`).
