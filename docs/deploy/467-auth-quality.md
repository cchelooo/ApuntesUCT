# Seguimiento #467: Auth real y Quality en Kubero

El PR #551 se fusionó en `b9784f585424a88478463e8b4d75a295d5f33577` y
[GitHub Actions publicó las ocho imágenes](https://github.com/cchelooo/ApuntesUCT/actions/runs/46305365858)
con el tag `sha-b9784f585424a88478463e8b4d75a295d5f33577`. La inspección del
29-11-2026 no mostraba la app `quality` en el pipeline `apuntesuct → Producción`.
La promoción de las apps existentes, la red interna y HTTPS se ejecuta con el
[runbook #473](473-apps-redes-https.md); este documento conserva la preparación
de Auth y Quality de #467.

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
La línea base histórica #451 permanece sin reescribir sus observaciones. El
workflow publica la imagen adicional `apuntesuct-kubero-quality-tls` al fusionar
esta adaptación y pasar el smoke.

## Preparar claves para Kubero UCT

La [guía UCT de TLS interno](https://benjaminespinozafk.github.io/kubero-uct-docs/extras/postgres-tls.html)
documenta el uso de variables del panel y servicios internos en el puerto 80.
Esta configuración usa ese patrón en el pipeline existente. La interfaz permite
ver los valores a quienes editan la app. Base64 solo codifica los archivos.
Cargar las claves privadas solo en su app y conservarlas fuera de las imágenes
públicas, Git y registros. El directorio con las claves queda fuera del checkout.

```bash
key_dir=$(mktemp -d "$HOME/apuntesuct-kubero-467.XXXXXX")
(
  umask 077
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$key_dir/auth-private.pem"
  openssl pkey -in "$key_dir/auth-private.pem" -pubout -out "$key_dir/auth-public.pem"
  {
    printf 'JWT_PRIVATE_KEY_B64='
    base64 < "$key_dir/auth-private.pem" | tr -d '\r\n'
    printf '\n'
  } > "$key_dir/auth.env"
)
sh deploy/kubero/quality-tls-keys.sh "$key_dir" auth-tls-kuberoapp material-tls-kuberoapp quality-tls-kuberoapp
```

`auth.env` se carga únicamente en Auth. Los archivos `auth-tls.env`,
`material-tls.env` y `quality-tls.env` van en sus respectivos proxies.
`internal-ca.env` contiene solo la CA pública interna; la consumen Quality
(proxies salientes) y Search (orden por calidad por HTTPS). Mantener la clave
privada de Auth entre redespliegues. Los certificados internos caducan a los 90
días por defecto.

## Configuración de la promoción

1. Registrar los tags/digests actuales y respaldar PostgreSQL. Tras el CI en
   `main`, seleccionar el mismo `sha-<SHA completo>` para los servicios y la
   imagen nueva de proxy. Revisar migraciones antes de promover Gateway y Web.
2. En Auth conservar su base y cargar `JWT_PRIVATE_KEY_B64`, `JWT_ISSUER` y
   `JWT_AUDIENCE`. Configurar `JWT_ACCESS_PUBLIC_KEY` con el PEM público de Auth
   en Gateway, Catalog, Material y Quality, junto al mismo emisor y audiencia.
   La clave pública admite saltos reales o `\n`.
3. Crear `auth-tls`, `material-tls` y `quality-tls` en la misma fase. Las tres
   apps usan `ghcr.io/cchelooo/apuntesuct-kubero-quality-tls`, puerto de
   contenedor `8443` y UID/GID `101`. Cargar su propio archivo de variables de
   TLS y agregar `TLS_UPSTREAM=http://auth-kuberoapp`,
   `http://material-kuberoapp` o `http://quality-kuberoapp`, según corresponda.
   Restringir el ingress de cada proxy con `127.0.0.1/32` cuando Kubero exija
   dominio. Desactivar sus healthchecks HTTP del panel y comprobar
   `GET /tls-health` por HTTPS desde la red del pipeline.
4. Crear `quality` con `ghcr.io/cchelooo/apuntesuct-kubero-quality-service`,
   puerto `3004`, una réplica, health `/health` y PostgreSQL persistente propio
   con base `quality_db`. Configurar `DATABASE_URL` con el host del complemento.
   Cargar `QUALITY_TLS_CA_B64` de `internal-ca.env`, además de estos orígenes sin
   prefijos API. El servicio TCP interno de Kubero expone el puerto `80`
   aunque cada proxy escuche en `8443`.

   | Origen | Variables de Quality |
   | --- | --- |
   | `https://auth-tls-kuberoapp:80` | `AUTH_INTERNAL_URL`, `QUALITY_FAVORITES_AUTH_URL`, `QUALITY_REPORTS_AUTH_URL`, `QUALITY_RATINGS_AUTH_URL` |
   | `https://material-tls-kuberoapp:80` | `MATERIAL_INTERNAL_URL`, `QUALITY_FAVORITES_MATERIAL_URL`, `QUALITY_REPORTS_MATERIAL_URL`, `QUALITY_RATINGS_MATERIAL_URL`, `QUALITY_REPUTATION_MATERIAL_URL`, `QUALITY_SEARCH_MATERIAL_URL` |

5. En Gateway agregar `QUALITY_SERVICE_URL=http://quality-kuberoapp`. Mantener
   los destinos HTTP internos existentes de Gateway y Search. Tras arrancar
   Quality, probar favoritos autenticados por el Gateway de la UCT.
6. Para moderación, generar un segundo par RSA independiente. Configurar
   `QUALITY_SERVICE_PRIVATE_KEY` en Quality y `QUALITY_SERVICE_PUBLIC_KEY`
   en Auth y Material, como PEM con saltos reales o `\n`. Activar
   `QUALITY_MODERATION_ENABLED=true` y `QUALITY_WORKER_ENABLED=true` cuando
   los dos orígenes HTTPS funcionen. Verificar una decisión hasta `APPLIED`.
7. Registrar las migraciones ejecutadas y probar regresiones de Catalog, Search,
   subida y descarga de Material. Una reversión de imagen no revierte
   migraciones. Evaluar compatibilidad antes de volver al tag previo.

## Evidencia pendiente para cerrar

Registrar fecha, SHA/digest y resultados sin secretos: migraciones en las cuatro
bases; salud de cada app; registro/login y persistencia Auth tras redespliegue;
JWT ausente/inválido/expirado y rol insuficiente; operación autenticada exitosa
de Quality y persistencia de sus datos; consultas, descargas y subidas de Material;
Catalog, Search y Web. Un `401` o health verde no acredita una operación exitosa.

La promoción y las migraciones en Kubero se ejecutan con el
[runbook #473](473-apps-redes-https.md). El smoke de Compose usa un usuario
temporal para verificar alta, listado y baja de favoritos con JWT real y
conexiones HTTPS a Auth y Material.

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

### Prueba del arranque con variables de Kubero UCT

Pasó el smoke en Docker con una instancia de la imagen del proxy por servicio.
Auth y Quality arrancaron con la raíz de solo lectura y materializaron sus
archivos en `/tmp`. Las claves privadas de Auth y de los proxies quedaron con
permisos `0600`. Quality verificó el nombre y el certificado de los dos
proxies y completó el ciclo de favoritos por Gateway y Web. Sin la CA de
prueba, el cliente rechazó la conexión. Queda verificar el enrutamiento por el
puerto 80 de los Services y ejecutar la prueba de moderación en Kubero UCT.

## Verificación en Kubero UCT el 30-11-2026

Se promovió `sha-766ef775a61472c2b1e45d59bc69cf3a738ebd44` en la fase
`production` del pipeline `apuntesuct`. El workflow publicó las imágenes tras
pasar el smoke HTTPS y el ejercicio de recuperación PostgreSQL/MinIO en CI.
[Ejecución de GitHub Actions](https://github.com/cchelooo/ApuntesUCT/actions/runs/46544536591)

- Se respaldaron las bases existentes de Auth, Catalog y Material y el volumen
  de MinIO antes de promover. Las bases desplegadas registraron 5 migraciones
  aplicadas en Auth, 5 en Catalog, 3 en Material y 4 en Quality, sin migraciones
  incompletas. Quality tiene un PostgreSQL persistente independiente.
- Web y Gateway respondieron por HTTPS en los dominios públicos. Los ingress de
  Auth, Catalog, Material, Search, Quality, MinIO y los proxies TLS devolvieron
  `403` desde fuera. Las rutas de salud de los servicios respondieron `200`
  desde Gateway. Quality verificó la conexión HTTPS a Auth y Material por el
  puerto interno `80` con la CA configurada.
- Por la API pública se probó registro y login real, subida autenticada de PDF a
  `PENDING_REVIEW`, y decisiones de aprobación, rechazo y retiro hasta `APPLIED`.
  Search mostró los aprobados y excluyó los pendientes, rechazados y retirados.
  El PDF publicado se previsualizó y descargó con los mismos bytes del original.
  Se verificaron permisos de estudiante, favoritos, calificaciones y reportes.
- En Chrome se probó login y previsualización del PDF publicado. En Android se
  probó login, previsualización y alta, listado y baja de Favoritos con el APK
  compilado desde `fix/mobile-conectar-guardados`. El material sintético quedó
  disponible para repetir el recorrido.
  [PDF de prueba](https://apuntesuct.inf.uct.cl/material/7455f95b-293c-44e8-a82e-da9c9c5951bc)

La recuperación de contraseña por correo queda pendiente de configurar el
servicio de entrega en Auth. Los respaldos y las variables privadas se guardan
fuera del repositorio.
