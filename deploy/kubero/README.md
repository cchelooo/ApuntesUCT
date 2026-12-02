# ApuntesUCT en Kubero

Este despliegue conserva la arquitectura Web/Mobile → API Gateway → servicios.
Las imágenes se construyen desde el repositorio ApuntesUCT; no hace falta copiar
el código a otro repositorio llamado `ApuntesUCT-Kubero`.

## Componentes y límites actuales

| App Kubero sugerida | Imagen GHCR, prefijo `ghcr.io/cchelooo/` | Puerto | Health HTTP |
| --- | --- | --- | --- |
| `web` | `apuntesuct-kubero-web` | 8080 | `/health` |
| `gateway` | `apuntesuct-kubero-api-gateway` | 3000 | `/health` |
| `auth` | `apuntesuct-kubero-auth-service` | 3001 | `/api/v1/health` |
| `catalog` | `apuntesuct-kubero-catalog-service` | 3002 | `/health` |
| `material` | `apuntesuct-kubero-material-service` | 3003 | `/api/v1/health` |
| `quality` | `apuntesuct-kubero-quality-service` | 3004 | `/health` |
| `auth-tls`, `material-tls` | `apuntesuct-kubero-quality-tls` | 8443 | Desactivado en el panel (solo HTTPS) |
| `search` | `apuntesuct-kubero-search-service` | 3005 | `/api/v1/health` |
| `minio` | `apuntesuct-kubero-minio` | 9000 | `/minio/health/live` |

Quality se empaqueta con PostgreSQL independiente y migraciones. La actualización
de las apps existentes, las redes internas y HTTPS se ejecuta con el
[runbook #473](../../docs/deploy/473-apps-redes-https.md); la preparación de Auth
y Quality queda en el [seguimiento #467](../../docs/deploy/467-auth-quality.md).
Search consulta Catalog y Material por HTTP; actualmente no necesita su propia DB.
Auth, Catalog, Material y Quality tienen bases independientes. MinIO almacena archivos privados.

La infraestructura no completa las funciones pendientes de la aplicación:

- Auth registra usuarios institucionales y valida credenciales reales. Emite JWT
  RS256; requiere una clave privada externa, emisor y audiencia configurados.
- Material valida `Authorization: Bearer <JWT firmado>` (#446): crear material y
  nuevas versiones requiere configurar `JWT_ACCESS_PUBLIC_KEY` o
  `JWT_ACCESS_SECRET` en el servicio. Las imágenes usan `NODE_ENV=production`, así
  que, con una clave de verificación configurada, `JWT_ISSUER` y `JWT_AUDIENCE`
  son obligatorios (el servicio no arranca sin ambos). Sin clave configurada el
  servicio arranca y no habilita el autor local, por lo que las subidas responden
  `401`.
- El despliegue permite consultas y descargas de datos existentes. Una instalación
  vacía tendrá un catálogo y un listado vacíos; las migraciones no cargan una demo.
- La prueba de infraestructura inserta un fixture temporal directamente en la DB
  de Material y MinIO. Comprueba consultas/descargas, no una subida autenticada.

## Probar localmente

Requisitos: Docker con Compose v2, Node.js 22 y OpenSSL. Desde la raíz del repositorio:

```bash
cp deploy/kubero/.env.example deploy/kubero/.env
# Directorio temporal privado, fuera del checkout.
key_dir=$(mktemp -d "$HOME/apuntes-kubero-smoke.XXXXXX")
sh deploy/kubero/smoke-keys.sh "$key_dir"
export KUBERO_KEY_DIR="$key_dir"
docker compose --env-file deploy/kubero/.env -f deploy/kubero/compose.yaml up --build --wait --wait-timeout 180
node deploy/kubero/verify-public.mjs --web http://127.0.0.1:18080 --gateway http://127.0.0.1:13000 --allow-http
for service in gateway material search quality; do
  docker compose -f deploy/kubero/compose.yaml exec -T "$service" \
    node --input-type=module - < deploy/kubero/verify-internal.mjs
done
node deploy/kubero/smoke.mjs
```

La verificación #473 comprueba el borde público (incluido `sortBy=rating`), el DNS
interno de Gateway, Material, Search y Quality, los proxies TLS de Auth/Material y
el enlace Search → Quality por HTTPS. Cada pod declara en `VERIFY_REQUIRED` las
conexiones obligatorias: si falta una, `verify-internal.mjs` falla en vez de
omitirla y dar PASS. El smoke conserva las pruebas funcionales de Auth, Quality,
Material y recuperación.

Web: `http://localhost:18080`. Gateway para Mobile local:
`http://localhost:13000/api/v1` (Android Emulator: `http://10.0.2.2:13000/api/v1`).
Los puertos son distintos a los del entorno de desarrollo habitual. Si se cambian
en `.env`, exportar también `WEB_PORT` y `GATEWAY_PORT` al ejecutar `smoke.mjs`.
`KUBERO_ENV_FILE` permite seleccionar otro archivo de variables para la prueba.
Con Docker instalado mediante Snap, usar una ruta bajo el home: su daemon puede
ver un `/tmp` diferente y rechazar el montaje aunque el archivo exista.
Usar una contraseña PostgreSQL alfanumérica en Compose; en una URI las contraseñas
con caracteres reservados deben codificarse como URL.

El Compose crea cuatro PostgreSQL, MinIO con bucket privado `materials`, seis
servicios Nest, Web y dos instancias de la imagen del proxy TLS de Quality.
Solo publica los puertos de Web/Gateway en loopback. Los proxies usan
certificados efímeros firmados por una CA local que Quality carga en
`NODE_EXTRA_CA_CERTS` al arrancar.
Sus volúmenes pertenecen al proyecto aislado `apuntesuct-kubero`.

La prueba comprueba rutas React, recursos estáticos, errores API sin fallback HTML,
registro público, login real, firma RS256, identidad `sub = user.id`, rechazo de
contraseña incorrecta, alta/listado/baja de favoritos autenticados, Catalog,
listado persistido, búsqueda textual, detalle, descarga de bytes reales de MinIO
y rechazo de creación sin autor de producción. Recrea
PostgreSQL de Material y MinIO conservando los volúmenes y verifica que los datos
persisten. El smoke elimina sus favoritos, cuentas de Auth y fixture de Material.
La prueba no utiliza los volúmenes del `docker-compose.yml` original. Ejecutarla
solo en el Compose aislado.

Detener conservando datos:

```bash
docker compose --env-file deploy/kubero/.env -f deploy/kubero/compose.yaml down
```

Después de detener el stack, eliminar el directorio temporal con `rm -rf -- "$key_dir"`.
Para conservar un entorno local entre sesiones, mantener su directorio privado
fuera del checkout y fijar `KUBERO_KEY_DIR` en el `.env` local. No regenerarla en cada arranque: invalidaría los tokens anteriores.
`JWT_ISSUER` y `JWT_AUDIENCE` deben coincidir con los valores de los verificadores.

Agregar `--volumes` elimina las bases y archivos de este entorno aislado.

## Construcción y publicación

`.github/workflows/kubero-images.yml` construye y arranca el stack en Linux AMD64
y ejecuta la misma prueba. En el PR y en la rama inicial `chore/kubero-deployment`
solo valida. Después del merge a `main`, publica las nueve imágenes probadas en
GHCR con etiquetas `latest` y `sha-<SHA completo>`. También puede ejecutarse
manualmente; solo publica si se ejecuta sobre `main`.

### Firma JWT y corrección del fallo del PR #506

El job fallaba al levantar el stack: Auth terminaba con
`JWT_PRIVATE_KEY_PATH, JWT_ISSUER y JWT_AUDIENCE son obligatorios`, porque el
Compose todavía no suministraba la configuración introducida por #441. Además,
el smoke anterior intentaba entrar con una cuenta no registrada.

El workflow genera un PEM RSA de 2048 bits en `$RUNNER_TEMP`, fuera del
contexto Docker, y pasa `JWT_PRIVATE_KEY_B64` únicamente a Auth. Al arrancar,
Auth crea el archivo privado en `/tmp`. En las mismas pruebas, las apps de
proxy reciben sus propias claves efímeras y Quality recibe la CA pública.
El workflow elimina el material temporal tras retirar el stack.

El smoke registra cuentas temporales por Gateway y por el proxy de Web, verifica
la firma usando la clave pública derivada, comprueba identidad, rol y expiración,
y exige `401` con contraseña incorrecta. Envía el token al verificador por stdin,
sin incluirlo en argumentos ni logs. Elimina únicamente las cuentas que creó.
El POST a `/api/v1/materials` sin token exige `401` del Gateway, tanto por acceso
directo como por Web. Esta comprobación no envía un formulario: la autorización
ocurre antes del proxy y un rechazo temprano puede cerrar la conexión mientras
Node todavía escribe el multipart (`EPIPE`). La regresión HTTP del Gateway
verifica por separado que un multipart sin token recibe `401` sin llegar a Material.
Los errores de transporte nunca cuentan como un rechazo de autorización válido.
Las respuestas comprobadas solo por estado se consumen y los errores de conexión
identifican método, ruta, código de transporte y estado esperado.

Las pruebas del helper se ejecutan con
`node --test deploy/kubero/smoke-http.test.mjs deploy/kubero/verify-deployment.test.mjs`
y también forman parte del workflow. La prueba de despliegue usa servidores HTTP
locales y no necesita Docker; la comprobación real de red interna se ejecuta en
los contenedores del Compose.

En una reproducción local con Gateway actualizado y Web en Docker, usando
Node 22.23.5 (Undici 6.29.1), el formulario original produjo `fetch failed` con
causa `write EPIPE` en 1 de 500 peticiones directas. El POST sin cuerpo recibió
`401` en 500 de 500 peticiones directas y en 500 de 500 por Web. El formulario
original por Web también recibió 500 respuestas `401`. Es un fallo intermitente;
estas cifras documentan esa ejecución y no garantizan una tasa de error.

Usa `GITHUB_TOKEN` con permiso `packages: write`; no necesita un PAT ni una clave
de Kubero para construir/publicar. Si el propietario del repositorio cambia, el
workflow adapta su prefijo en minúsculas. El nombre del repositorio no modifica
el prefijo estable `apuntesuct-kubero-` de las imágenes.

Cada subida se reintenta hasta tres veces, con 10 segundos entre intentos, para
fallos transitorios del registro. Si el último intento falla, la ejecución queda
fallida y no continúa publicando los siguientes servicios. Un permiso incorrecto
de GHCR debe corregirse; los reintentos no amplían el acceso del token.

Las imágenes backend incluyen los clientes Prisma generados para Linux, los
binarios compilados y los CLI fijados por el lockfile para ejecutar migraciones.
No incluyen archivos `.env`, código Mobile ni credenciales de una DB real.
Se conservan dependencias de herramientas para los CLI de migración; no son
imágenes mínimas. Backend se ejecuta con el usuario `node`.

MinIO Community se construye desde el commit oficial
`9e49d5e7a648f00e26f2246f4dc28e6b07f8c84a` (release
`RELEASE.2025-10-15T17-29-55Z`), con SHA-256 del archivo fuente verificado por
Docker. Esto evita depender de las imágenes oficiales retiradas de Docker Hub y
Quay. Se distribuyen la licencia AGPL y el código fuente exacto en
`/usr/share/licenses/minio/`. El repositorio upstream está archivado: fijar esta
versión permite reproducir la demo, no implica mantenimiento futuro de MinIO.

Auth/Catalog/Material/Quality ejecutan `prisma migrate deploy` antes de iniciar. No se usa
`migrate dev`, `db push` ni reset. Si falla una migración, el servicio no arranca:
revisar los logs y la conexión, sin borrar la base. Mantener una réplica por
servicio para el primer despliegue. `MIGRATE_ON_START=false` permite separar las
migraciones cuando exista un proceso de release propio.

## Configurar Kubero después del merge

1. Confirmar que el profesor incorporó al usuario al equipo correcto. Crear un
   pipeline, por ejemplo `apuntesuct`, con fase `production` y ese equipo.
2. Verificar que el workflow de `main` terminó correctamente. En GitHub → perfil
   → Packages → cada imagen → Package settings, hacer públicos los nueve paquetes.
   Un repositorio público no vuelve públicos automáticamente sus paquetes.
3. Crear primero las apps internas `auth`, `catalog` y `material`, con addon
   PostgreSQL 17 en cada una: DB `auth_db`, `catalog_db`, `material_db`. Establecer
   usuario/contraseña propios y almacenamiento persistente. Guardar las variables
   indicadas abajo antes de esperar que el contenedor arranque.
4. Crear MinIO como app interna `minio`, puerto 9000, usando la imagen publicada
   `ghcr.io/cchelooo/apuntesuct-kubero-minio`. Conservar su comando predeterminado.
   Configurar `MINIO_ROOT_USER` y `MINIO_ROOT_PASSWORD`, y un volumen persistente
   montado en `/data` con clase disponible y `ReadWriteOnce`. Una réplica; elegir
   estrategia Recreate si la plataforma la ofrece para evitar escritores simultáneos.
   La imagen usa UID/GID 1000: el volumen debe permitir escritura a ese usuario
   (por ejemplo `fsGroup: 1000` en la configuración del pod).
   Health: `/minio/health/live`. Restringir el acceso externo a la API S3.
5. Crear un bucket privado `materials` con la consola interna o `mc`, y un usuario
   de servicio con lectura/escritura/borrado sobre ese bucket. Configurar sus
   credenciales en Material. No publicar las claves ni habilitar acceso anónimo.
6. Actualizar `search`, los proxies TLS, `quality`, `gateway` y finalmente `web`
   con el [runbook #473](../../docs/deploy/473-apps-redes-https.md). Si alguna app
   todavía no existe, crearla allí con la preparación de
   [Auth/Quality #467](../../docs/deploy/467-auth-quality.md), usando puertos y
   health de la tabla. Las imágenes se ingresan sin `:tag`; poner la etiqueta en su campo.
7. Publicar HTTPS solo para Web y Gateway, con subdominios disponibles del curso,
   por ejemplo `apuntesuct.inf.uct.cl` y `apuntesuct-api.inf.uct.cl`. Mantener los
   otros servicios sin dominio si la plataforma lo permite. La UI UCT
   `1.0.0-rc.20` exige un dominio en todas las apps: para las internas, configurar
   Networking → Whitelist Source Range como `127.0.0.1/32` y comprobar que el
   ingreso externo devuelve `403`. Esto restringe el ingress; no crea una
   NetworkPolicy entre pods. No habilitar acceso anónimo a MinIO.

El servicio Kubernetes `<app>-kuberoapp` escucha en **80**, aunque el contenedor
escuche en 3000, 3001, etc. Usar las URLs siguientes sin el puerto del contenedor;
MinIO también se consume por 80. Los addons PostgreSQL `<app>-postgres` sí usan
5432. Estos valores corresponden a Kubero; el Compose local conserva sus propios
nombres y puertos. Verificar el Service si otra instalación cambia estos valores.

Las apps deben compartir el namespace/fase del pipeline. Sustituir los DNS de
ejemplo si la instalación genera otros. Nunca usar `localhost` para comunicarse
entre contenedores. Configurar startup grace suficiente para migraciones (por
ejemplo 60 s), y readiness/liveness con las rutas de la tabla, en el puerto real.
En Seguridad, conservar la raíz de solo lectura y la escalada de privilegios
deshabilitada. Activar Run as Non-Root con UID/GID `1000` en backend/MinIO y `101`
en Web y en los proxies TLS. PostgreSQL mantiene la configuración propia de su addon.

### Variables por app

Todas las imágenes backend traen `NODE_ENV=production`. Configurar **Container
Port** según la tabla: Kubero genera y reserva `PORT`, por lo que no debe añadirse
manualmente en Environment Variables. Las contraseñas son valores privados que
se cargan en Kubero.

**Auth**:

```dotenv
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@auth-postgres:5432/auth_db?schema=public
JWT_PRIVATE_KEY_B64=CLAVE_RSA_EN_BASE64
JWT_ISSUER=apuntesuct-auth
JWT_AUDIENCE=apuntesuct-api
```

Cargar `JWT_PRIVATE_KEY_B64` como variable de ejecución y conservar la misma
clave RSA de al menos 2048 bits entre redespliegues. El entrypoint materializa
la clave con permisos privados en `/tmp`. Si la plataforma ya tiene un archivo
montado, configurar `JWT_PRIVATE_KEY_PATH` en su lugar. Compartir únicamente
la clave pública con los servicios verificadores. Las claves privadas quedan
fuera de Git y de las imágenes públicas.

**Catalog**:

```dotenv
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@catalog-postgres:5432/catalog_db?schema=public
```

**Material** (su URL de Catalog sí incluye `/api/v1`):

```dotenv
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@material-postgres:5432/material_db?schema=public
CATALOG_SERVICE_URL=http://catalog-kuberoapp/api/v1
CATALOG_TIMEOUT_MS=5000
MINIO_ENDPOINT=minio-kuberoapp
MINIO_PORT=80
MINIO_USE_SSL=false
MINIO_BUCKET=materials
MINIO_ACCESS_KEY=CLAVE_DEL_USUARIO_DE_SERVICIO
MINIO_SECRET_KEY=SECRETO_DEL_USUARIO_DE_SERVICIO
MATERIAL_LOCAL_AUTHOR_ENABLED=false
VERIFY_REQUIRED=CATALOG_SERVICE_URL,MINIO_ENDPOINT
```

**Search** (orígenes sin `/api/v1`):

```dotenv
CATALOG_SERVICE_URL=http://catalog-kuberoapp
MATERIAL_SERVICE_URL=http://material-kuberoapp
QUALITY_SERVICE_URL=https://quality-tls-kuberoapp:80
VERIFY_REQUIRED=CATALOG_SERVICE_URL,MATERIAL_SERVICE_URL,QUALITY_SERVICE_URL
```

El orden por calidad (`sortBy=rating|verified|reputation`) exige que Search
alcance Quality por **HTTPS**: en producción el adaptador rechaza una URL `http`.
Apuntar `QUALITY_SERVICE_URL` al proxy TLS interno `quality-tls` (con el mismo
certificado y CA que los proxies de Auth/Material) y cargar la CA interna en
`QUALITY_TLS_CA_B64`; el entrypoint la expone como `NODE_EXTRA_CA_CERTS`. Search
no necesita su propia DB. Quality, a su vez, necesita `QUALITY_SEARCH_MATERIAL_URL`
(por HTTPS, vía `material-tls`) para servir `/api/v1/quality/search/signals`; sin
esa variable el orden por calidad responde 503.

**Gateway** (orígenes sin `/api/v1`):

```dotenv
AUTH_SERVICE_URL=http://auth-kuberoapp
CATALOG_SERVICE_URL=http://catalog-kuberoapp
MATERIAL_SERVICE_URL=http://material-kuberoapp
SEARCH_SERVICE_URL=http://search-kuberoapp
QUALITY_SERVICE_URL=http://quality-kuberoapp
VERIFY_REQUIRED=AUTH_SERVICE_URL,CATALOG_SERVICE_URL,MATERIAL_SERVICE_URL,SEARCH_SERVICE_URL,QUALITY_SERVICE_URL
```

Los enlaces del índice Swagger conservan sus valores locales por defecto. Para
consultar specs internas usar consola/port-forward; no exponer todos los servicios
solo para abrir ese índice. Los contratos fuente se mantienen en Backend.

**Web**:

```dotenv
GATEWAY_UPSTREAM=http://gateway-kuberoapp
```

Web incorpora `VITE_API_URL=/api/v1` al compilar. Nginx reenvía `/api/` al Gateway
interno y conserva la ruta, los errores y las descargas. `GATEWAY_UPSTREAM` se
sustituye al iniciar; cambiar el DNS no requiere recompilar React. Establecer
`VITE_API_URL` en Kubero no cambia un bundle ya construido.

La imagen Web admite el sistema de archivos raíz de solo lectura: escribe su
configuración generada, PID y archivos temporales exclusivamente en `/tmp`.
Kubero proporciona un `emptyDir` escribible en esa ruta; el Compose monta un
`tmpfs` y activa `read_only` para verificar la misma restricción. En Seguridad de
Kubero, mantener solo lectura y configurar Web como no root, UID/GID `101`
(usuario `nginx`). No montar un volumen sobre `/usr/share/nginx/html`.

**Mobile** se compila por separado; no es un contenedor Kubero:

```bash
flutter run --dart-define=API_GATEWAY_URL=https://apuntesuct-api.inf.uct.cl/api/v1
```

### Actualizar apps existentes, redes internas y HTTPS (#473)

El procedimiento completo está en el
[runbook #473](../../docs/deploy/473-apps-redes-https.md). Resumen operativo:

- Usar un único tag inmutable `sha-<SHA completo>` en todas las apps y registrar
  los digests antes de cambiar nada. No mezclar `latest` con tags de release.
- Actualizar primero `auth`, `catalog`, `material`, `quality`, `search`, `minio`
  y los proxies TLS; después `gateway`; al final `web`.
- Mantener públicos solo `web` y `gateway`, ambos con TLS válido. Las apps
  internas conservan ingress restringido (`127.0.0.1/32`) y responden `403` o
  `404` desde fuera.
- Verificar el DNS interno desde los pods y el borde HTTPS desde fuera:

```bash
node deploy/kubero/verify-public.mjs \
  --web https://apuntesuct.inf.uct.cl \
  --gateway https://apuntesuct-api.inf.uct.cl \
  --private https://auth-apuntesuct.inf.uct.cl/api/v1/health \
  --private https://catalog-apuntesuct.inf.uct.cl/health \
  --private https://material-apuntesuct.inf.uct.cl/api/v1/health \
  --private https://search-apuntesuct.inf.uct.cl/api/v1/health \
  --private https://minio-apuntesuct.inf.uct.cl/minio/health/live

kubectl -n <namespace> exec -i <gateway-pod> -- \
  node --input-type=module - < deploy/kubero/verify-internal.mjs
```

Repetir la comprobación interna en pods de `material`, `search` y `quality` para
cubrir MinIO, los proxies TLS de Quality y el enlace Search → Quality por HTTPS.
No usar `localhost` ni abrir dominios públicos para hacer pasar la verificación.

### Smoke y CI/CD (#474)

`smoke.mjs` cubre, además de lo anterior, el login con JWT firmado (RS256), la
publicación moderada (un MODERATOR aprueba un material `PENDING_REVIEW`, el
worker de Quality lo aplica y pasa a `PUBLISHED`), la búsqueda de publicados
(`q` y `sortBy=rating`) y la descarga por Gateway. El stack habilita moderación
con un par RSA desechable generado por `smoke-keys.sh` (`moderation.env`).

En CI (`.github/workflows/kubero-images.yml`) las imágenes se publican sólo tras
superar `smoke.mjs`, `verify-public.mjs`, `verify-internal.mjs` y
`recovery/verify.mjs`; un fallo de Auth/Quality/MinIO bloquea la publicación. Tras
publicar se genera `deploy-record/deployment.json` (SHA, rama, `run_id` y
etiquetas `sha-...`) como artefacto. Ver `docs/deploy/474-smoke-ci.md`.

### Datos y actualización

Para cargar el catálogo de ejemplo, ejecutar una sola vez en la consola de
Catalog `node dist/prisma/seed.js`. Revisar primero el seed del repositorio:
escribe datos de demostración y no se ejecuta automáticamente en producción.

Para actualizar, seleccionar en las apps activas una etiqueta `sha-...` publicada
por una misma ejecución exitosa y redesplegar servicios antes de Web. Para volver
a una versión anterior, seleccionar su etiqueta; una imagen anterior no revierte
migraciones de base de datos. Con `latest`, usar descarga Always si está disponible
y redesplegar explícitamente después del build. Publicar una imagen no reinicia
por sí solo una app. El autodeploy se configura al conocer el pipeline y las apps;
este workflow no incorpora endpoints ni tokens de la demo de tareas.

Antes de dar el despliegue por validado, comprobar consultas desde Web y Mobile,
descargar un archivo real y confirmar persistencia tras un redespliegue de
PostgreSQL/MinIO. Un health verde no demuestra que Auth/subida estén terminados.

Referencias: [Primeros pasos](https://benjaminespinozafk.github.io/kubero-uct-docs/primeros-pasos.html),
[Pipeline y apps](https://benjaminespinozafk.github.io/kubero-uct-docs/despliegue.html),
[DB y variables](https://benjaminespinozafk.github.io/kubero-uct-docs/base-de-datos.html),
[Volúmenes](https://benjaminespinozafk.github.io/kubero-uct-docs/extras/volumenes.html),
[código oficial MinIO](https://github.com/minio/minio/tree/9e49d5e7a648f00e26f2246f4dc28e6b07f8c84a),
[migraciones Prisma](https://www.prisma.io/docs/orm/prisma-client/deployment/deploy-database-changes-with-prisma-migrate).

## Migraciones, persistencia y respaldo (#468)

Ver el [procedimiento de respaldo, restauración y respuesta ante fallos](../../docs/deploy/468-migraciones-respaldo.md).
El ejercicio aislado `node deploy/kubero/recovery/verify.mjs` valida las cuatro
bases y MinIO, y también se ejecuta en CI antes de publicar imágenes.
