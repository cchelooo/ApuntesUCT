# Informe de pruebas de autenticación Web — Issue #465

**Actualizado:** 2026-11-30

**Rama:** `feature/pruebas-flujos-auth-465`
**Resultado:** Los flujos Web de registro institucional, login con sesión, cierre de sesión, rutas protegidas, permisos por rol (`STUDENT`, `MODERATOR`, `ADMIN`) y manejo de errores `401`/`403` y expiración de sesión están implementados y pasan sus pruebas unitarias y de integración de componentes (`vitest`). Todas las pruebas Web usan `fetch` simulado; no se ejecutó una prueba E2E desde navegador contra API Gateway y Auth Service reales.

## Verificaciones ejecutadas

- `npm run test:run` (en `web/`): 45 archivos y 365 pruebas aprobadas.
- `npx tsc -b` (en `web/`): aprobado.
- `npm run lint` (en `web/`): aprobado.
- `npm run build` (en `web/`): aprobado.
- `npm run format:check` (en `web/`): aprobado.
- No se contactaron Auth Service ni API Gateway reales desde `web/`. Las respuestas HTTP usadas en las pruebas Web son deterministas y controladas.

## Evidencia Web

| Flujo                                                                              | Evidencia                                                                                                                                                                                                         | Resultado                                                                                |
| ---------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| Registro institucional: valida `@uct.cl`/`@alu.uct.cl`, rechaza dominios externos y maneja errores `409`/validación | [RegisterPage.test.tsx](../../web/src/presentation/pages/RegisterPage.test.tsx), [AuthForms.test.tsx](../../web/src/presentation/pages/AuthForms.test.tsx)                                                          | Aprobado (con `fetch` controlado).                                                       |
| Login: petición al Gateway, credenciales rechazadas (`401`), errores HTTP/red y creación de sesión | [LoginPage.test.tsx](../../web/src/presentation/pages/LoginPage.test.tsx), [AuthForms.test.tsx](../../web/src/presentation/pages/AuthForms.test.tsx)                                                                | Aprobado; `200` inicia sesión mediante `SessionProvider`.                                |
| Sesión autenticada, rutas protegidas, cierre de sesión y expiración por tiempo     | [SessionRoutes.test.tsx](../../web/src/application/auth/SessionRoutes.test.tsx), [MainLayout.test.tsx](../../web/src/presentation/layouts/MainLayout.test.tsx)                                                    | Aprobado; redirige a `/login` al cerrar sesión o expirar y limpia caché de React Query.  |
| Subida autenticada con Bearer JWT, sin token (`401`), token inválido/vencido (`401`) y permisos (`403`) | [MaterialUploadPage.test.tsx](../../web/src/presentation/pages/MaterialUploadPage.test.tsx), [materialApi.test.ts](../../web/src/infrastructure/material/materialApi.test.ts)                                     | Aprobado; conserva estado HTTP, muestra alerta y no confirma falso éxito.                |
| Presentación de errores `401`/`403` en componentes de subida y reportes            | [MaterialUploadButton.test.tsx](../../web/src/presentation/components/material/MaterialUploadButton.test.tsx), [materialErrorHandler.test.ts](../../web/src/infrastructure/material/materialErrorHandler.test.ts), [reportApi.test.ts](../../web/src/infrastructure/quality/reportApi.test.ts) | Aprobado con errores controlados.                                                        |
| Permisos por rol (`STUDENT`, `MODERATOR`, `ADMIN`) en navegación y moderación      | [MainLayout.test.tsx](../../web/src/presentation/layouts/MainLayout.test.tsx), [ModerationPage.test.tsx](../../web/src/presentation/pages/ModerationPage.test.tsx), [moderationApi.test.ts](../../web/src/infrastructure/quality/moderationApi.test.ts) | Aprobado; `STUDENT` queda bloqueado y `MODERATOR`/`ADMIN` acceden a moderación.          |

## Contratos relacionados y alcance pendiente

- S3-07 / S3-08 / S3-13: Auth Service y API Gateway cuentan con pruebas propias en
  [register.e2e-spec.ts](../../backend/auth-service/test/register.e2e-spec.ts),
  [login.e2e-spec.ts](../../backend/auth-service/test/login.e2e-spec.ts) y
  [auth-proxy.e2e-spec.ts](../../backend/api-gateway/test/auth-proxy.e2e-spec.ts).
- **Integración en vivo pendiente:** las pruebas Web en `vitest` simulan las respuestas HTTP con `vi.stubGlobal('fetch', ...)`, por lo que no ejercitan una instancia real desplegada de API Gateway + Auth Service desde el navegador.
