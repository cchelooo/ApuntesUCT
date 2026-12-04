# Evidencia de ejecución — Issue #433 (Recorrido completo del moderador en Android)

## Identificación de entorno y evidencia

- **Fecha:** 2026-12-04
- **Rama:** `feature/issue-433-recorrido-moderador-android`
- **Commit:** `419dede5117009261feeb125eaf5b12d3915169e`
- **Dispositivo Android:** `emulator-5554` (`sdk_gphone64_x86_64`, Android 15 / API 35)
- **Cuentas por rol (sin credenciales):**
  - Cuenta moderadora: rol `MODERATOR` (cuenta de prueba desechable creada para la ejecución; credenciales omitidas).
  - Cuenta sin privilegios de moderación: rol `STUDENT` (cuenta de prueba desechable creada para contraste; credenciales omitidas).

## Resultados de comprobación

| Escenario / Operación | Rol evaluado | Comportamiento esperado | Resultado |
| --- | --- | --- | --- |
| Inicio de sesión vía Gateway | `MODERATOR` | Autenticación válida y acceso a sesión | Pendiente de registrar corrida en dispositivo |
| Cola privada y archivo pendiente | `MODERATOR` | Lista materiales pendientes y descarga archivo autorizado | Pendiente de registrar corrida en dispositivo |
| Aprobación de material | `MODERATOR` | Envía decisión `APPROVE` (`202`) y actualiza estado | Pendiente de registrar corrida en dispositivo |
| Rechazo de material | `MODERATOR` | Envía decisión `REJECT` (`202`) con motivo obligatorio | Pendiente de registrar corrida en dispositivo |
| Verificación y retiro | `MODERATOR` | Aplica verificación y retiro según contrato | Pendiente de registrar corrida en dispositivo |
| Resolución de reportes | `MODERATOR` | Resuelve reporte abierto (`PATCH /quality/moderation/reports/:id`) | Pendiente de registrar corrida en dispositivo |
| Contraste sin permisos | `STUDENT` | Deniega cola privada y decisiones (`403 Forbidden`) | Pendiente de registrar corrida en dispositivo |