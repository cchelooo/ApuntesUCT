# Informe de pruebas de autenticación Web — Issue #465

**Actualizado:** 2026-11-29

**Rama:** `feature/pruebas-flujos-auth-465`
**Resultado:** las pruebas Web existentes y las pruebas añadidas pasan. La
Issue no puede certificarse completa: registro funcional, sesión, logout y
autorización por rol no están implementados en Web, y las pruebas controladas
no acreditan integración con servicios reales.

## Verificaciones ejecutadas

- `npm run test:run`: 32 archivos y 244 pruebas aprobadas.
- `npx tsc -b`: aprobado.
- `npm run lint`: aprobado.
- `npm run build`: aprobado.
- Prettier para los archivos fuente modificados: aprobado.
- Pruebas dirigidas de subida y manejo de autorización: 2 archivos, 31 pruebas
  aprobadas.
- No se contactaron Auth Service ni API Gateway reales. Las respuestas HTTP
  usadas en las pruebas Web son deterministas y controladas.

## Evidencia Web

| Flujo                                                                              | Evidencia                                                                                                                                                                                                         | Resultado                                                                                |
| ---------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| Login: petición al Gateway, credenciales rechazadas, fallos de red y respuesta 2xx | [LoginPage.test.tsx](../../web/src/presentation/pages/LoginPage.test.tsx)                                                                                                                                         | Aprobado para la interfaz actual. El 2xx muestra confirmación, pero no establece sesión. |
| Subida autenticada: token Bearer                                                   | [MaterialUploadPage.test.tsx](../../web/src/presentation/pages/MaterialUploadPage.test.tsx)                                                                                                                       | Aprobado con adaptador controlado.                                                       |
| Subida sin token, token rechazado (401) y permisos insuficientes (403)             | [materialApi.test.ts](../../web/src/infrastructure/material/materialApi.test.ts), [MaterialUploadPage.test.tsx](../../web/src/presentation/pages/MaterialUploadPage.test.tsx)                                     | Aprobado; conserva el estado HTTP, muestra el error y no confirma éxito.                 |
| Presentación de errores 401/403 para subida                                        | [MaterialUploadButton.test.tsx](../../web/src/presentation/components/material/MaterialUploadButton.test.tsx), [materialErrorHandler.test.ts](../../web/src/infrastructure/material/materialErrorHandler.test.ts) | Aprobado con errores controlados.                                                        |
| Registro institucional, sesión/logout, rutas protegidas y autorización Web por rol | [RegisterPage.tsx](../../web/src/presentation/pages/RegisterPage.tsx), [router.tsx](../../web/src/app/router.tsx), [MainLayout.tsx](../../web/src/presentation/layouts/MainLayout.tsx)                            | Pendiente: no hay flujos funcionales que probar en Web.                                  |

Las pruebas con `expired-or-invalid-token` solo verifican cómo se presenta una
respuesta 401 determinista; no generan ni validan un JWT vencido o inválido.
Del mismo modo, el 403 simulado verifica el manejo del error, no que Web
aplique permisos de `STUDENT`, `MODERATOR` o `ADMIN`.

## Contratos relacionados y defectos registrados

- S3-07 / S3-08: el contrato de Auth Service define registro institucional y
  login con JWT. Hay pruebas HTTP del servicio en
  [register.e2e-spec.ts](../../backend/auth-service/test/register.e2e-spec.ts)
  y [login.e2e-spec.ts](../../backend/auth-service/test/login.e2e-spec.ts);
  estas no prueban una integración desde Web ni se ejecutaron como parte de
  esta verificación.
- S3-13: la respuesta de login incluye el rol y las pruebas de Auth Service
  verifican los roles persistidos en el JWT. Web no consume ese rol ni aplica
  controles de acceso.
- **Defecto: registro Web incompleto.** [RegisterPage.tsx](../../web/src/presentation/pages/RegisterPage.tsx)
  solo presenta campos y cancela el submit; no valida dominios ni envía una
  petición.
- **Defecto: login no crea sesión Web.** [LoginPage.tsx](../../web/src/presentation/pages/LoginPage.tsx)
  no conserva `accessToken`, identidad o rol ni navega a una sesión protegida.
- **Defecto: no hay logout ni protección de rutas.** No existe estado de
  autenticación compartido, acción de cierre de sesión ni guardas de rutas.
- **Defecto: permisos por rol no aplicados en Web.** Los mensajes 403 no
  sustituyen la autorización de `STUDENT`, `MODERATOR` y `ADMIN`.
- **Integración pendiente:** la Issue exige endpoints reales. Las pruebas Web
  deterministas solicitadas aquí reducen flakiness, pero no certifican el
  despliegue integrado con Gateway/Auth Service.

## Conclusión

La suite y las verificaciones de calidad de Web pasan sin regresiones. Se amplió
la evidencia para 401/403, envío sin token y respuesta rechazada sin falso
éxito. No se implementó autenticación nueva, conforme al alcance de la Issue;
por los defectos registrados, no se marca la Issue #465 como completada.
