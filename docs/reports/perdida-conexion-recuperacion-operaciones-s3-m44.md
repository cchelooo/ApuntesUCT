# Reporte de Pruebas: Pérdida de Conexión y Recuperación de las Operaciones (Sprint 3 — `S3-M44`)

- **Issue**: [#431 — Probar pérdida de conexión y recuperación de las operaciones](https://github.com/cchelooo/ApuntesUCT/issues/431)
- **Identificador del plan**: `S3-M44` (Sprint 3, Semana 4 — Equipo `INT4` Mobile)
- **Responsable**: Nelson Quiñinao (`Anker04`)
- **Dependencias Mobile verificadas**: `S3-M21` (#408), `S3-M43` (#430).

---

## 1. Estrategia de Resiliencia y Clasificación de Operaciones

Para garantizar que la aplicación móvil se recupere de cortes de conectividad sin perder coherencia ni duplicar registros en el servidor, las operaciones que consumen el API Gateway se clasifican en dos categorías:

| Categoría | Operaciones / Endpoints | Comportamiento ante pérdida de red | Comportamiento al recuperar la conexión y reintentar |
| --- | --- | --- | --- |
| **1. Consultas reintentables (lecturas puras)** | `GET /api/v1/search`<br>`GET /api/v1/materials`<br>`GET /api/v1/quality/favorites/me` | Muestra `ErrorState` comprensible en español con botón `"Reintentar"` sin cerrar la app ni activar fixtures de prueba. | Reejecuta la consulta conservando texto, filtros jerárquicos, orden y página activa. |
| **2. Operaciones mutadoras que podrían haberse completado en el servidor** | `POST /api/v1/quality/materials/:id/reports`<br>`PUT /api/v1/quality/materials/:id/favorite`<br>`DELETE /api/v1/quality/materials/:id/favorite` | No confirma la operación incierta (`isSuccess = false`, `isFavorite` conserva su último valor confirmado) y conserva los datos capturados (motivo y detalle del reporte o estado previo del favorito). | - **Si el fallo fue previo a la transmisión (`connectionError`)**: reintenta la operación reutilizando la misma `Idempotency-Key` en reportes o la semántica idempotente `PUT`/`DELETE` en favoritos.<br>- **Si el fallo fue incierto tras transmitir la solicitud (`receiveTimeout`)**: comprueba primero el estado real en el servidor (`GET /quality/reports/me` o `GET /quality/favorites/me`) antes de repetir la mutación. Si el servidor ya la había aplicado, reconcilia y confirma el resultado sin reenviar `POST`/`PUT`/`DELETE`. |

---

## 2. Verificación por Criterio de Aceptación

### Criterio 1: La pérdida de red muestra un estado comprensible sin cerrar la app
- En **Búsqueda (`MaterialDiscoveryScreen`)**, tanto `DioExceptionType.connectionError` como `DioExceptionType.receiveTimeout` se traducen mediante `ErrorInterceptor` y `ApiException.fromDioException` a un `ErrorState` visible con acción `"Reintentar"`, sin excepciones no controladas (`tester.takeException() == null`).
- En **Favoritos (`FavoritesScreen` y `MaterialFavoriteButton`)**, la caída de red en `GET /quality/favorites/me`, `PUT` o `DELETE /quality/materials/:id/favorite` presenta un estado/banner de error comprensible con control de reintento.
- En **Reportes (`MaterialReportForm`)**, la pérdida de red muestra el banner `Key('material-report-error-banner')` conservando el `ReportMotive` seleccionado y el texto escrito en `details` sin cerrar la hoja modal.

### Criterio 2: Recuperar la conexión permite volver a consultar o reintentar de forma controlada
- Al restablecerse la conectividad, pulsar `"Reintentar"` en `MaterialDiscoveryScreen`, `FavoritesScreen`, `MaterialFavoriteButton` o `MaterialReportForm` ejecuta la recuperación controlada y actualiza la interfaz al estado confirmado por el servidor.

### Criterio 3: Un reintento no provoca favoritos o reportes duplicados
- **Reportes (`MaterialReportNotifier` + `DioQualityRepository`)**:
  - `DioQualityRepository` conserva en `_pendingIdempotencyKeys` la misma cabecera UUID v4 `Idempotency-Key` hasta que la operación recibe confirmación válida.
  - Cuando el intento previo falló por `receiveTimeout` (operación que pudo haberse completado en el servidor), `MaterialReportNotifier.submit` consulta primero `GET /quality/reports/me`; si el reporte para ese `materialId` ya se encuentra `OPEN` o `IN_REVIEW`, reconcilia el estado a `MaterialReportSubmissionState.success(existingOpenReport)` sin enviar un segundo `POST`.
- **Favoritos (`FavoriteActionNotifier` + `FavoritesNotifier`)**:
  - Cuando un alta (`PUT`) o baja (`DELETE`) falla por `receiveTimeout`, el reintento comprueba primero `GET /quality/favorites/me`: si el servidor ya contiene (o ya eliminó) el `materialId`, reconcilia `FavoriteActionState` y `FavoritesNotifier` sin repetir el `PUT` ni el `DELETE`.
  - `FavoritesNotifier.syncFavoriteAdded` y `loadFavorites` deduplican por `materialId`, impidiendo entradas repetidas en el listado personal.

### Criterio 4: La app no sustituye el fallo por datos de prueba ni confirma operaciones inciertas
- Ante cualquier fallo de red (`connectionError`, `connectionTimeout`, `receiveTimeout`):
  - `DiscoveryMaterialsNotifier` y `MaterialSearchController` no poblan `items` con materiales simulados.
  - `FavoritesNotifier` mantiene `isPreparationMode == false` y nunca sustituye el fallo por `FavoritesFixtures`.
  - `FavoriteActionNotifier` mantiene `isFavorite` en su valor confirmado previo (`false` si falló el alta; `true` si falló la baja).
  - `MaterialReportNotifier` mantiene `isSuccess == false` y `submittedReport == null`, sin mostrar `"Reporte enviado"` mientras el resultado sea incierto.

---

## 3. Evidencia de Ejecución Automatizada

- **Archivo de pruebas**: `mobile/test/features/quality/presentation/connection_loss_recovery_test.dart`
- **Casos ejecutados**: **4/4 Pass** (junto con `material_report_qa_recovery_test.dart`, `favorite_actions_test.dart`, `favorites_personal_list_test.dart` y `search_filters_favorites_regression_test.dart`).
