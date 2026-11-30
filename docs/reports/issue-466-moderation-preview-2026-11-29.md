# Evidencia QA Web — Issue #466

**Fecha:** 2026-11-29

**Rama:** `feature/pruebas-moderacion-reportes-466`

**Base integrada:** `origin/main` (`5e3fa02`)

## Alcance de la corrección

Se modificó código de producción para conectar los escenarios a la aplicación:

- `/moderation`, dentro de las rutas con sesión, consulta la cola de pendientes
  de Quality Service con paginación. El menú ofrece el acceso a MODERATOR/ADMIN.
  Un STUDENT tampoco puede consultar ni operar entrando directamente a la página.
- La cola usa la revisión recibida del backend y el adaptador HTTP de decisiones.
  Un 202 se presenta como pendiente; solo APPLIED confirma aprobación o rechazo.
  El botón «Actualizar pendientes» vuelve a consultar la cola.
- Las decisiones generan UUID por solicitud y conservan la clave al reintentar
  el mismo contenido. Los fixtures contractuales usan UUID válidos.
- El detalle permite solicitar la previsualización de su versión PDF actual y
  reportar mediante Quality Service, con traducción de los cinco motivos de UI
  al contrato S3-16. El motivo OTHER requiere detalles.
- El visor reinicia sus estados al cambiar o quitar la URL, cancela las cargas
  anteriores, libera los objetos y rechaza respuestas de tipo distinto de PDF.

## Reproducción

Desde `web`, con las dependencias de `package-lock.json` instaladas:

```sh
npm run test:run
npm run build
npm run lint
```

## Escenarios cubiertos

| Flujo | Evidencia | Comprobación |
| --- | --- | --- |
| Cola administrativa y decisiones | [ModerationPage.test.tsx](../../web/src/presentation/pages/ModerationPage.test.tsx) | Carga, STUDENT sin peticiones, errores de cola 403/500, aprobación y rechazo mediante HTTP, 202 pendiente, replay aplicado y errores sin éxito. |
| Idempotencia de moderación | [ModerationPage.test.tsx](../../web/src/presentation/pages/ModerationPage.test.tsx) | UUID válido, revisión del backend y misma clave al reintentar. |
| Contrato de decisiones | [moderationApi.test.ts](../../web/src/infrastructure/quality/moderationApi.test.ts) | URL, autorización, serialización, roles y 403. |
| PDF desde el detalle | [MaterialDetailRoute.test.tsx](../../web/src/presentation/pages/MaterialDetailRoute.test.tsx) | Petición de la versión actual, éxito, 401/403/404/500 y enlace de descarga alternativo. |
| Ciclo de vida del visor | [PdfPreview.test.tsx](../../web/src/presentation/components/material/PdfPreview.test.tsx) | Error seguido de éxito, URL eliminada, respuesta tardía, MIME inválido, fallo de red/Blob y liberación de recursos. |
| Contrato S3-16 | [reportApi.test.ts](../../web/src/infrastructure/quality/reportApi.test.ts) | Cinco motivos, mapeo desde UI, 201, replay 200, duplicado 409, OTHER y claves conservadas tras fallo de red. |
| Reportar no retira desde Web | [MaterialDetailRoute.test.tsx](../../web/src/presentation/pages/MaterialDetailRoute.test.tsx) | Se usa el detalle cargado por HTTP y el adaptador real: el material y su descarga permanecen disponibles; la única escritura es POST al recurso de reportes. Incluye 201/200/409/403. |

Todos los escenarios usan respuestas HTTP controladas; no requieren servicios
ni datos externos. Las pruebas de páginas utilizan los adaptadores HTTP reales
de Web, simulando únicamente el transporte. No se contactaron Quality Service,
Material Service ni API Gateway desplegados: esta evidencia no sustituye una
validación extremo a extremo del backend ni un renderizado PDF en navegador real.
