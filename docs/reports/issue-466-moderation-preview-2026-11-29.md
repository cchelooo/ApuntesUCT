# Evidencia QA Web — Issue #466

**Fecha:** 2026-11-29

**Rama:** `feature/pruebas-moderacion-reportes-466`

**Base integrada:** `origin/main` (`5e3fa02`)

## Verificaciones

- `npm run test:run`: 43 archivos y 327 pruebas aprobadas.
- Pruebas dirigidas de moderación, PDF y reportes: 4 archivos y 35 pruebas
  aprobadas.
- `npx tsc -b`: aprobado.
- `npm run lint`: aprobado.
- `npm run build`: aprobado.
- Prettier en los cuatro archivos de pruebas modificados: aprobado.

## Escenarios cubiertos

| Flujo                                                                                             | Evidencia                                                                                                                                                                                  | Resultado                                                                                        |
| ------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------ |
| Moderación: aprobación pendiente y aplicada; rechazo aplicado y error 500                         | [ModerationPanel.test.tsx](../../web/src/presentation/components/moderation/ModerationPanel.test.tsx)                                                                                      | No confirma éxito ante fallo; carga deshabilita acciones y se limpia al finalizar.               |
| Roles y errores de moderación                                                                     | [ModerationPanel.test.tsx](../../web/src/presentation/components/moderation/ModerationPanel.test.tsx), [moderationApi.test.ts](../../web/src/infrastructure/quality/moderationApi.test.ts) | STUDENT no puede ejecutar acciones; 403 se presenta como error, no como éxito.                   |
| PDF: carga correcta, 401/403/404/500, fallo de red y lectura de Blob                              | [PdfPreview.test.tsx](../../web/src/presentation/components/material/PdfPreview.test.tsx)                                                                                                  | La alternativa de descarga aparece cuando no se puede previsualizar.                             |
| Contrato S3-16: motivos permitidos, creación 201, replay 200, duplicado 409 y validación de OTHER | [reportApi.test.ts](../../web/src/infrastructure/quality/reportApi.test.ts)                                                                                                                | Se comprueba el contrato con respuestas deterministas.                                           |
| Reportar no retira el material de Web                                                             | [MaterialReport.test.tsx](../../web/src/presentation/components/quality/MaterialReport.test.tsx), [reportApi.test.ts](../../web/src/infrastructure/quality/reportApi.test.ts)              | El material permanece visible y la petición de creación es un único POST al recurso de reportes. |

Todos los escenarios usan adaptadores o respuestas HTTP controladas; no se
contactaron Quality Service, Material Service ni API Gateway reales. La
verificación demuestra el comportamiento de Web ante los contratos simulados,
no una integración extremo a extremo con servicios desplegados.

No se modificó código de producción ni rutas públicas.
