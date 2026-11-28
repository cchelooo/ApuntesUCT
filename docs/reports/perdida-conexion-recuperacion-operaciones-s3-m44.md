# Reporte de Pruebas: Pérdida de Conexión y Recuperación de las Operaciones (Sprint 3 — `S3-M44`)

- **Issue**: [#431 — Probar pérdida de conexión y recuperación de las operaciones](https://github.com/cchelooo/ApuntesUCT/issues/431)
- **Identificador del plan**: `S3-M44` (Sprint 3, Semana 4 — Equipo `INT4` Mobile)
- **Responsable**: Nelson Quiñinao (`Anker04`)
- **Dependencias Mobile verificadas**: `S3-M21` (#408), `S3-M43` (#430).

---

## 1. Estrategia de Resiliencia y Clasificación de Operaciones

Para garantizar que la aplicación móvil se recupere de cortes de conectividad sin perder coherencia, sin confirmar falsamente cambios no aplicados y sin duplicar registros en el servidor, las operaciones que consumen el API Gateway se gestionan según su contrato HTTP:

| Categoría | Operaciones / Endpoints | Comportamiento ante pérdida de red | Comportamiento al recuperar la conexión y reintentar |
| --- | --- | --- | --- |
| **1. Consultas reintentables (lecturas puras)** | `GET /api/v1/search`<br>`GET /api/v1/materials`<br>`GET /api/v1/quality/favorites/me` | Muestra `ErrorState` comprensible en español con botón `"Reintentar"` sin cerrar la app ni activar fixtures de prueba. | Reejecuta la consulta conservando texto, filtros jerárquicos, orden y página activa. |
| **2. Operaciones idempotentes de favoritos** | `PUT /api/v1/quality/materials/:id/favorite`<br>`DELETE /api/v1/quality/materials/:id/favorite` | No confirma la operación incierta (`isFavorite` conserva su último valor confirmado) y expone la acción `"Reintentar"`. | Repite directamente el `PUT` o `DELETE` idempotente contra el servidor. Si el cambio había quedado sin aplicar (incluso si el favorito se encuentra en la página 2 o posterior), lo aplica ahora; si ya se había aplicado antes del corte, el servidor responde de forma idempotente sin duplicar entradas. |
| **3. Operaciones de reportes con clave de idempotencia** | `POST /api/v1/quality/materials/:id/reports` | No confirma la operación incierta (`isSuccess = false`, `submittedReport = null`) y conserva el motivo y los detalles escritos en el formulario. | Repite el `POST` enviando **exactamente la misma cabecera `Idempotency-Key`** conservada en `DioQualityRepository._pendingIdempotencyKeys`. Si el cambio había quedado sin aplicar, el servidor lo procesa ahora (o devuelve `409 REPORT_ALREADY_OPEN` si ya existía un reporte abierto previo, sin mostrar falsamente el reporte anterior como recién enviado); si ya se había aplicado bajo esa misma `Idempotency-Key`, el servidor devuelve el replay idempotente sin crear duplicados. |

---

## 2. Verificación por Criterio de Aceptación

### Criterio 1: La pérdida de red muestra un estado comprensible sin cerrar la app
- En **Búsqueda (`MaterialDiscoveryScreen`)**, tanto `DioExceptionType.connectionError` como `DioExceptionType.receiveTimeout` se traducen mediante `ErrorInterceptor` y `ApiException.fromDioException` a un `ErrorState` visible con acción `"Reintentar"`, sin excepciones no controladas (`tester.takeException() == null`).
- En **Favoritos (`FavoritesScreen` y `MaterialFavoriteButton`)**, la caída de red en `GET /quality/favorites/me`, `PUT` o `DELETE /quality/materials/:id/favorite` presenta un estado/banner de error comprensible con control de reintento.
- En **Reportes (`MaterialReportForm`)**, la pérdida de red muestra el banner de error conservando el `ReportMotive` seleccionado y el texto escrito en `details` sin cerrar la hoja modal.

### Criterio 2: Recuperar la conexión permite volver a consultar o reintentar de forma controlada
- Al restablecerse la conectividad, pulsar `"Reintentar"` en `MaterialDiscoveryScreen`, `FavoritesScreen`, `MaterialFavoriteButton` o `MaterialReportForm` ejecuta la recuperación controlada y actualiza la interfaz al estado confirmado por el servidor.

### Criterio 3: Un reintento no provoca favoritos o reportes duplicados (ni confirmaciones falsas)
- **Favoritos (`FavoriteActionNotifier`)**:
  - Repite el `PUT` o `DELETE /quality/materials/:id/favorite` idempotente sin asumir el estado a partir de una única página del listado. Así, si un `DELETE` de un favorito ubicado en la página 2 falló por timeout sin aplicarse en el servidor, el reintento ejecuta efectivamente el `DELETE` en lugar de darlo falsamente por eliminado.
- **Reportes (`MaterialReportNotifier` + `DioQualityRepository`)**:
  - Repite el `POST /quality/materials/:id/reports` con la misma `Idempotency-Key` sin asumir que un reporte abierto preexistente corresponde al envío interrumpido. Si el `POST` no llegó a aplicarse y ya existía otro reporte abierto para ese material, el servidor responde `409 REPORT_ALREADY_OPEN` y Mobile informa el conflicto real sin confirmar un envío falso.

### Criterio 4: La app no sustituye el fallo por datos de prueba ni confirma operaciones inciertas
- Ante cualquier fallo de red (`connectionError`, `connectionTimeout`, `receiveTimeout`):
  - `DiscoveryMaterialsNotifier` y `MaterialSearchController` no poblan `items` con materiales simulados.
  - `FavoritesNotifier` mantiene `isPreparationMode == false` y nunca sustituye el fallo por `FavoritesFixtures`.
  - `FavoriteActionNotifier` mantiene `isFavorite` en su valor confirmado previo (`false` si falló el alta; `true` si falló la baja).
  - `MaterialReportNotifier` mantiene `isSuccess == false` y `submittedReport == null`, sin mostrar `"Reporte enviado"` mientras el resultado sea incierto.

---

## 3. Evidencia de Ejecución Automatizada

- **Archivo de pruebas**: `mobile/test/features/quality/presentation/connection_loss_recovery_test.dart`
- **Casos ejecutados**: **5/5 Pass** (incluyendo escenarios donde el servidor recibe la solicitud, se corta la conexión y el cambio queda sin aplicar tanto en favoritos de página 2 como en reportes con reporte abierto preexistente).
