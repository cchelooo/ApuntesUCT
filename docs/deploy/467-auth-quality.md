# Seguimiento #467: Auth real y Quality en Kubero

El PR #551 se fusionó en `b9784f585424a88478463e8b4d75a295d5f33577` y
[GitHub Actions publicó las ocho imágenes](https://github.com/cchelooo/ApuntesUCT/actions/runs/46305365858)
con el tag `sha-b9784f585424a88478463e8b4d75a295d5f33577`. El pipeline
`apuntesuct → Producción` conserva las imágenes anteriores y aún no tiene
la app `quality` según la inspección del 29-11-2026.

## Cambios preparados

- Imagen Quality en el Dockerfile backend y publicación GHCR después del smoke.
- Arranque con `prisma migrate deploy`, incluido el script que impide migrar una
  base distinta de `quality_db`; si falla, el proceso no inicia.
- PostgreSQL y volumen propios para Quality en el Compose de pruebas existente.
- Gateway apunta a Quality; smoke consulta `/health` desde Gateway y comprueba
  rechazo de favoritos sin token y con esquema de autenticación incorrecto por Gateway y Web.
- Clave pública de Auth montada en Gateway, Catalog, Material y Quality. El
  entrypoint admite `JWT_ACCESS_PUBLIC_KEY_PATH` y exporta el PEM al proceso.
  La clave privada permanece exclusivamente en Auth.
- Smoke exige `403` al intentar escribir Catalog con un JWT real de estudiante.

El Compose es exclusivamente local/CI; no se despliega otro pipeline en Kubero.
La línea base histórica #451 permanece sin reescribir sus observaciones.

## Prerrequisitos en el clúster de la UCT

- **Auth:** en el panel de Auth hay volúmenes persistentes, pero no se encontró
  una opción para referenciar un Secret. Pedir al administrador un montaje
  de solo lectura en `/run/secrets/auth-jwt/private.pem`, legible por el UID
  1000 y que se conserve al redesplegar desde Kubero. Preparar también la clave
  independiente de Quality como Secret de runtime para la moderación.
- **HTTPS interno:** Auth y Material tienen ingress con TLS válido y lista
  blanca `127.0.0.1/32`. Ambos devolvieron `403` desde fuera del clúster el
  29-11-2026. Pedir al administrador dos orígenes HTTPS accesibles desde Quality
  dentro del clúster, con DNS y certificados confiables. Conservar las
  restricciones del ingress público. Si se usa una CA privada, montar su
  certificado en Quality y apuntar `NODE_EXTRA_CA_CERTS` a ese archivo.
  Confirmar desde la red de Quality que los orígenes devuelven `200` en
  `GET /api/v1/health` antes de habilitar las operaciones. Favoritos, reportes,
  calificaciones y reputación también usan estas dependencias.

El Compose usa un proxy TLS de prueba y una clave efímera para reproducir el
flujo autenticado. Kubero debe suministrar sus propios certificados y Secrets.

## Configuración de la promoción

1. Registrar los tags/digests actuales y respaldo de las bases. Conservar las apps
   existentes; `client` y `server` son pruebas anteriores según la línea base.
2. Tras CI exitoso y publicación, usar el mismo `sha-<SHA completo>` para los
   servicios. Añadir solamente `quality` al pipeline/fase actuales, imagen
   `ghcr.io/cchelooo/apuntesuct-kubero-quality-service`, puerto 3004, una réplica,
   health `/health`, addon PostgreSQL con almacenamiento persistente y base
   `quality_db`. Configurar `DATABASE_URL` como secreto hacia ese addon.
3. En Auth, mantener su PostgreSQL y montar una clave RSA privada persistente en
   `JWT_PRIVATE_KEY_PATH`, legible por UID 1000. Configurar `JWT_ISSUER` y
   `JWT_AUDIENCE`. No usar las claves efímeras de CI.
4. En Gateway, Catalog, Material y Quality, suministrar la correspondiente clave
   pública mediante `JWT_ACCESS_PUBLIC_KEY` (PEM con saltos reales o `\n`) o
   `JWT_ACCESS_PUBLIC_KEY_PATH` (archivo montado), junto a los mismos issuer y
   audience. No montar la clave privada en verificadores.
5. En Gateway añadir `QUALITY_SERVICE_URL=http://quality-kuberoapp`, sin prefijo
   API. Mantener sus otros upstreams y `GATEWAY_UPSTREAM` de Web.
6. Generar una clave de servicio Quality independiente de Auth. Suministrar
   `QUALITY_SERVICE_PRIVATE_KEY` en Quality y `QUALITY_SERVICE_PUBLIC_KEY` en
   Auth, Material y Quality mediante configuración segura de runtime.
7. Configurar en Quality los orígenes HTTPS verificados: `AUTH_INTERNAL_URL`,
   `MATERIAL_INTERNAL_URL`, `QUALITY_REPORTS_AUTH_URL`,
   `QUALITY_REPORTS_MATERIAL_URL`, `QUALITY_RATINGS_AUTH_URL`,
   `QUALITY_RATINGS_MATERIAL_URL`, `QUALITY_FAVORITES_AUTH_URL`,
   `QUALITY_FAVORITES_MATERIAL_URL` y `QUALITY_REPUTATION_MATERIAL_URL`.
   Solo entonces habilitar `QUALITY_MODERATION_ENABLED=true` y
   `QUALITY_WORKER_ENABLED=true`. El Compose inicial los mantiene desactivados;
   esto no desactiva todos los endpoints Quality ni prueba funcionalidad completa.
8. Redesplegar servicios y revisar migraciones antes de promover Gateway/Web.
   No usar `db push`, reset ni borrar volúmenes. Una reversión de imagen no
   revierte migraciones: evaluar compatibilidad antes de volver al tag previo.

## Evidencia pendiente para cerrar

Registrar fecha, SHA/digest y resultados sin secretos: migraciones en las cuatro
bases; salud de cada app; registro/login y persistencia Auth tras redespliegue;
JWT ausente/inválido/expirado y rol insuficiente; operación autenticada exitosa
de Quality y persistencia de sus datos; consultas, descargas y subidas de Material;
Catalog, Search y Web. Un `401` o health verde no acredita una operación exitosa.

La promoción y las migraciones en Kubero siguen pendientes. El smoke de
Compose usa un usuario temporal para verificar alta, listado y baja de
favoritos con JWT real y conexiones HTTPS a Auth y Material.

## Validación local de esta preparación

- Compilación de Quality (`npm run build --workspace=quality-service`): correcta.
- Pruebas Quality: 227/228 correctas en la ejecución completa; una prueba HTTP
  de favoritos agotó su plazo. Al repetir su archivo aislado, 4/4 correctas
  (`--forceExit`); no se declara una ejecución completa sin fallos.
- Helper HTTP del smoke: 7/7 correctas fuera del sandbox (necesita loopback).
- `docker compose ... config --quiet`, sintaxis shell/JS y `git diff --check`:
  correctos. La validación de Compose usó la plantilla y rutas ficticias de claves.
- Reintento del 29-11: la instalación inicial terminó tras 17 minutos. Se
  construyeron correctamente las seis imágenes backend (incluida Quality) y Web;
  se reutilizó la imagen local existente de MinIO. El experimento adicional con
  caché npm se canceló al terminar el build original; no se incorporó al Dockerfile.
- Se levantó el proyecto aislado `apuntesuct-467-validation`, con claves temporales
  fuera del checkout. Auth, Catalog, Material, Quality, Search, Gateway, Web y
  las cuatro bases pasaron sus healthchecks. MinIO no tiene healthcheck Compose.
- `prisma migrate status`: Auth 5/5, Catalog 5/5, Material 3/3 y Quality 3/3;
  las cuatro bases están al día.
- El smoke superó salud Quality desde Gateway, Web/assets, registro/login, firma
  RS256 y claims, contraseña incorrecta, rechazo `403` del estudiante en Catalog,
  rechazo `401` de Material sin token y de favoritos sin Bearer válido, tanto por
  Gateway como por Web. Falló al guardar el fixture en MinIO: `Storage backend
  has reached its minimum free drive threshold`. No se completaron las pruebas
  posteriores de descargas y persistencia; no es un smoke exitoso.
- El disco llegó a quedarse sin espacio. Se eliminó la copia temporal de paquetes
  y una caché identificada de esta tarea, pero quedaron solo unos 362 MiB libres.
  La revisión automática rechazó limpiar caché BuildKit de más de 24 horas porque
  afecta otros proyectos. La limpieza no se ejecutó en ese intento; fue autorizada posteriormente por el usuario.
- Al terminar se retiraron únicamente los contenedores y volúmenes del proyecto
  temporal de validación. Los stacks preexistentes permanecieron intactos.

### Pausa y reanudación de las pruebas

El 29-11-2026 el usuario autorizó limpiar la caché BuildKit no utilizada de más
de 24 horas. Se liberaron 3,077 GB y el espacio disponible subió aproximadamente
a 3,5 GB. El entorno temporal volvió a arrancar con `up --no-build --wait`
exitoso. Antes de repetir el smoke, el usuario pidió dejar las pruebas pendientes
por su conexión de red limitada. No se ejecutó otro smoke ni se declara resuelto
su fallo anterior. Se retiró nuevamente el entorno temporal.

El usuario posteriormente solicitó retomar las pruebas. Se volvió a levantar
el mismo proyecto temporal con `up --no-build --wait --wait-timeout 180`, usando
las imágenes locales ya construidas, y se ejecutó:

```bash
COMPOSE_PROJECT_NAME=apuntesuct-467-validation KUBERO_ENV_FILE=/ruta/privada/validation.env node deploy/kubero/smoke.mjs
```

**Resultado del 29-11-2026: PASS, código de salida 0.** El smoke completo verificó
Web y sus assets, Gateway, registro/login real, firma y claims RS256, contraseña
incorrecta, permisos de Catalog, rechazos de solicitudes sin autenticación,
salud de Quality y su base desde Gateway, consultas de Catalog, listado/búsqueda/
detalle y descarga de bytes reales de MinIO. El fixture de Material y su archivo
persistieron después de recrear PostgreSQL de Material y MinIO conservando sus
volúmenes. El bloqueo anterior de espacio no se reprodujo tras la limpieza.

No fue necesario reconstruir imágenes ni descargar dependencias en este intento.
El smoke eliminó sus cuentas y fixture; después se retiraron los contenedores,
volúmenes y claves del entorno temporal. Los stacks existentes no se modificaron.

En esa ejecución quedaron pendientes las operaciones autenticadas de Quality y
la prueba de persistencia de datos de negocio de Auth y Quality tras recreación.

### Smoke con upstreams HTTPS

El 29-11-2026, el smoke actualizado pasó con los servicios backend recién
construidos y la imagen local de MinIO. Verificó registro y login RS256, alta,
lectura y baja de un favorito por Gateway y por Web, con Quality conectado por
HTTPS a Auth y Material. Desde Quality, ambos healthchecks respondieron `200`
con el certificado de prueba configurado, y Node rechazó ese mismo certificado
al retirar la confianza de prueba. Las cuatro migraciones de `quality_db`
quedaron aplicadas. El recorrido de moderación, su worker y la promoción al
clúster siguen pendientes.
