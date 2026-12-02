# #473 — Actualizar aplicaciones Kubero, redes internas y HTTPS

**Issue:** [#473 — Actualizar aplicaciones Kubero existentes, redes internas y HTTPS](https://github.com/cchelooo/ApuntesUCT/issues/473)
**Plan:** S3-29 · **Hito:** Infraestructura
**Dependencias:** #467 (S3-25) y #468 (S3-26), ambas cerradas.
**Fecha de preparación:** 1 de diciembre de 2026.

Este documento actualiza la pila existente de Kubero. No crea un segundo
pipeline, no reemplaza la infraestructura del curso y no publica bases de datos
ni servicios internos. La promoción de imágenes se hace en las mismas apps de
Kubero; la verificación reproducible queda en `deploy/kubero/verify-public.mjs`
y `deploy/kubero/verify-internal.mjs`.

## Línea base observada

El 1 de diciembre de 2026 se consultaron los dominios documentados con
validación TLS desde el entorno del repositorio:

| URL | HTTP | Lectura |
| --- | --- | --- |
| `https://apuntesuct.inf.uct.cl/health` | 200 | Web y certificado TLS válidos. |
| `https://apuntesuct.inf.uct.cl/api/v1/health` | 200 | Web alcanza API Gateway. |
| `https://apuntesuct-api.inf.uct.cl/health` | 200 | Gateway público por HTTPS. |
| `https://apuntesuct-api.inf.uct.cl/api/v1/auth/health` | 200 | Gateway alcanza Auth y Auth declara DB conectada. |
| `https://auth-apuntesuct.inf.uct.cl/api/v1/health` | 403 | Auth no está expuesto públicamente. |
| `https://catalog-apuntesuct.inf.uct.cl/health` | 403 | Catalog no está expuesto públicamente. |
| `https://material-apuntesuct.inf.uct.cl/api/v1/health` | 403 | Material no está expuesto públicamente. |
| `https://search-apuntesuct.inf.uct.cl/api/v1/health` | 403 | Search no está expuesto públicamente. |
| `https://minio-apuntesuct.inf.uct.cl/minio/health/live` | 403 | MinIO no está expuesto públicamente. |
| `https://apuntesuct-api.inf.uct.cl/api/v1/quality/favorites/me` | 401 | La ruta de Quality existe en Gateway; sin token no permite leer favoritos. |

La ruta de Quality responde `401` sin token: acredita que Gateway alcanza
Quality y que el proxy está desplegado, pero no una operación autenticada ni el
TLS saliente de Quality. El smoke de Compose cubre ambos desde #467.

El 1 de diciembre de 2026 se ejecutó `verify-public.mjs` contra los dominios
anteriores con `--private` para Auth, Catalog, Material, Search y MinIO. La
verificación terminó con código 0: borde HTTPS, Web → Gateway, Auth, Catalog,
Material, Search, Quality y los `403` de ingress interno. Es evidencia pública
válida; falta registrar la comprobación interna desde los pods y la versión
exacta de las imágenes. Para cerrar #473, ejecutar la actualización de la
sección [Promoción ordenada](#promoción-ordenada) si aún no se hizo y completar
la [evidencia](#evidencia-para-cerrar-473).

## Inventario y exposición

| App | Imagen | Puerto del contenedor | Health | Exposición |
| --- | --- | --- | --- | --- |
| `web` | `apuntesuct-kubero-web` | 8080 | `/health` | Pública por HTTPS. |
| `gateway` | `apuntesuct-kubero-api-gateway` | 3000 | `/health` | Pública por HTTPS. |
| `auth` | `apuntesuct-kubero-auth-service` | 3001 | `/api/v1/health` | Solo red interna. |
| `catalog` | `apuntesuct-kubero-catalog-service` | 3002 | `/health` | Solo red interna. |
| `material` | `apuntesuct-kubero-material-service` | 3003 | `/api/v1/health` | Solo red interna. |
| `quality` | `apuntesuct-kubero-quality-service` | 3004 | `/health` | Solo red interna. |
| `search` | `apuntesuct-kubero-search-service` | 3005 | `/api/v1/health` | Solo red interna. |
| `auth-tls` | `apuntesuct-kubero-quality-tls` | 8443 | `/tls-health` | Solo red interna; el Service de Kubero usa 80. |
| `material-tls` | `apuntesuct-kubero-quality-tls` | 8443 | `/tls-health` | Solo red interna; el Service de Kubero usa 80. |
| `quality-tls` | `apuntesuct-kubero-quality-tls` | 8443 | `/tls-health` | Solo red interna; el Service de Kubero usa 80. Lo consume Search para el orden por calidad. |
| `minio` | `apuntesuct-kubero-minio` | 9000 | `/minio/health/live` | Solo red interna; API S3 restringida. |

Todas las apps pertenecen al mismo pipeline y a la misma fase
(`apuntesuct → production`). No crear apps duplicadas, un segundo pipeline ni
un entorno paralelo. Las bases PostgreSQL son addons privados de Auth, Catalog,
Material y Quality; no se publican por ingress.

## Red interna y variables

Las URLs usan el DNS interno de los Services de Kubero, sin `localhost`, y el
puerto 80 del Service aunque el contenedor escuche en otro puerto. Los addons
PostgreSQL sí usan 5432.

| Origen | Destino | Valor de entorno |
| --- | --- | --- |
| Gateway | Auth | `AUTH_SERVICE_URL=http://auth-kuberoapp` |
| Gateway | Catalog | `CATALOG_SERVICE_URL=http://catalog-kuberoapp` |
| Gateway | Material | `MATERIAL_SERVICE_URL=http://material-kuberoapp` |
| Gateway | Search | `SEARCH_SERVICE_URL=http://search-kuberoapp` |
| Gateway | Quality | `QUALITY_SERVICE_URL=http://quality-kuberoapp` |
| Material | Catalog | `CATALOG_SERVICE_URL=http://catalog-kuberoapp/api/v1` |
| Material | MinIO | `MINIO_ENDPOINT=minio-kuberoapp`, `MINIO_PORT=80`, `MINIO_USE_SSL=false` |
| Search | Catalog | `CATALOG_SERVICE_URL=http://catalog-kuberoapp` |
| Search | Material | `MATERIAL_SERVICE_URL=http://material-kuberoapp` |
| Search | Quality TLS | `QUALITY_SERVICE_URL=https://quality-tls-kuberoapp:80` |
| Quality | Auth TLS | `https://auth-tls-kuberoapp:80` |
| Quality | Material TLS | `https://material-tls-kuberoapp:80` |
| Quality | Material TLS (señales) | `QUALITY_SEARCH_MATERIAL_URL=https://material-tls-kuberoapp:80` |
| Web | Gateway | `GATEWAY_UPSTREAM=http://gateway-kuberoapp` |

El orden por calidad de Search (`sortBy=rating|verified|reputation`) exige
`QUALITY_SERVICE_URL` con **HTTPS**: en producción el adaptador de Search rechaza
una URL `http`. Apuntar al proxy `quality-tls` y cargar la CA interna en
`QUALITY_TLS_CA_B64` (el entrypoint la expone como `NODE_EXTRA_CA_CERTS`). Quality
usa la misma CA para sus proxies salientes. Los tres proxies (`auth-tls`,
`material-tls`, `quality-tls`) comparten la imagen `quality-tls`.

Quality debe conservar su CA interna en `QUALITY_TLS_CA_B64` y el mismo par de
claves de Auth en `JWT_ACCESS_PUBLIC_KEY` o en el archivo montado equivalente.
Auth solo recibe su clave privada. Los valores sensibles se cargan como secretos
de Kubero; nunca se guardan en Git, logs, capturas o variables `VITE_*`.

Las rutas de salud para la verificación interna son:

| Servicio | Ruta |
| --- | --- |
| Auth | `/api/v1/health` |
| Catalog | `/health` |
| Material | `/api/v1/health` |
| Quality | `/health` |
| Search | `/api/v1/health` |
| MinIO | `/minio/health/live` |

## Promoción ordenada

1. Registrar el SHA y los digests actuales de las apps. Elegir un único tag
   inmutable `sha-<SHA completo>` publicado por una ejecución CI exitosa sobre
   `main`; no mezclar tags entre servicios.
2. Ejecutar el respaldo de #468 antes de promover migraciones. Las migraciones
   se aplican con `prisma migrate deploy`; una imagen anterior no revierte un
   esquema ya migrado.
3. Actualizar primero las apps internas: `auth`, `catalog`, `material`,
   `quality`, `search` y `minio`. Mantener una réplica durante la primera
   promoción y esperar los healthchecks. Si se usan `auth-tls` y `material-tls`,
   actualizarlas con la misma imagen `quality-tls` y sus variables TLS.
4. Verificar la red interna desde los pods (sección siguiente). No continuar si
   falla DNS, TLS interno, health o conexión a la base.
5. Actualizar `gateway` con el mismo tag, `QUALITY_SERVICE_URL` y la clave
   pública de Auth. Comprobar las rutas de Auth, Catalog, Material, Search y
   Quality.
6. Actualizar `web` al final, con `GATEWAY_UPSTREAM` apuntando al Gateway
   interno. Comprobar la SPA, `/health` y `/api/v1/health` por HTTPS.
7. Ejecutar la verificación pública y registrar la evidencia. Si falla un
   criterio crítico, volver al tag anterior de las apps afectadas sin borrar
   volúmenes ni ejecutar resets de base.

No habilitar `latest` como estrategia de release. Kubero no redespliega por
publicar una imagen; la promoción debe seleccionar explícitamente el tag.

## Configuración en el panel de Kubero

### Apps públicas

- `web`: puerto de contenedor 8080, health `/health`, SSL activado, dominio
  `apuntesuct.inf.uct.cl` y certificado TLS válido.
- `gateway`: puerto 3000, health `/health`, SSL activado, dominio
  `apuntesuct-api.inf.uct.cl` y certificado TLS válido.
- El acceso de Web y Mobile debe entrar por estos dos dominios. No publicar
  Auth, Catalog, Material, Quality, Search, MinIO ni los proxies TLS.

### Apps internas y bases

- Configurar el puerto real del contenedor y el health de la tabla. Dar margen
  de arranque suficiente para las migraciones (por ejemplo 60 s) y usar
  readiness/liveness con la ruta real.
- La UI de Kubero puede exigir un dominio en todas las apps. Para las internas,
  usar el dominio generado y configurar Networking → Whitelist Source Range
  como `127.0.0.1/32`; comprobar que el ingreso externo devuelve `403`.
  Esto restringe el ingress, **no** crea una NetworkPolicy entre pods. Si la
  instalación ofrece NetworkPolicy, limitar el tráfico a Gateway, Material,
  Search, Quality y los addons que correspondan.
- Los addons PostgreSQL, MinIO y los proxies TLS no deben tener acceso anónimo
  ni dominios públicos funcionales. Mantener el bucket `materials` privado.
- Backend y MinIO: UID/GID 1000, raíz de solo lectura y escalada de privilegios
  deshabilitada. Web y proxies TLS: UID/GID 101. No montar volúmenes sobre
  `/usr/share/nginx/html`.
- Los proxies TLS usan el puerto de contenedor 8443, UID/GID 101 y
  `TLS_UPSTREAM=http://auth-kuberoapp` o `http://material-kuberoapp`. El Service
  interno expone 80. Desactivar su health HTTP en el panel y comprobar
  `/tls-health` por HTTPS desde la red del pipeline.

### Variables mínimas por app

Además de las variables de la tabla de red interna:

```dotenv
# Auth
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@auth-postgres:5432/auth_db?schema=public
JWT_PRIVATE_KEY_B64=CLAVE_RSA_EN_BASE64
JWT_ISSUER=apuntesuct-auth
JWT_AUDIENCE=apuntesuct-api

# Catalog
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@catalog-postgres:5432/catalog_db?schema=public

# Material
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@material-postgres:5432/material_db?schema=public
MINIO_BUCKET=materials
MINIO_ACCESS_KEY=CLAVE_DEL_USUARIO_DE_SERVICIO
MINIO_SECRET_KEY=SECRETO_DEL_USUARIO_DE_SERVICIO
MATERIAL_LOCAL_AUTHOR_ENABLED=false
VERIFY_REQUIRED=CATALOG_SERVICE_URL,MINIO_ENDPOINT

# Search
QUALITY_SERVICE_URL=https://quality-tls-kuberoapp:80
QUALITY_TLS_CA_B64=CA_INTERNA_EN_BASE64
VERIFY_REQUIRED=CATALOG_SERVICE_URL,MATERIAL_SERVICE_URL,QUALITY_SERVICE_URL

# Quality
DATABASE_URL=postgresql://USUARIO:CLAVE_CODIFICADA@quality-postgres:5432/quality_db?schema=public
QUALITY_TLS_CA_B64=CA_INTERNA_EN_BASE64
AUTH_INTERNAL_URL=https://auth-tls-kuberoapp:80
MATERIAL_INTERNAL_URL=https://material-tls-kuberoapp:80
QUALITY_FAVORITES_AUTH_URL=https://auth-tls-kuberoapp:80
QUALITY_FAVORITES_MATERIAL_URL=https://material-tls-kuberoapp:80
QUALITY_SEARCH_MATERIAL_URL=https://material-tls-kuberoapp:80
QUALITY_MODERATION_ENABLED=true
QUALITY_WORKER_ENABLED=true
VERIFY_REQUIRED=QUALITY_FAVORITES_AUTH_URL,QUALITY_FAVORITES_MATERIAL_URL,QUALITY_SEARCH_MATERIAL_URL

# Gateway
VERIFY_REQUIRED=AUTH_SERVICE_URL,CATALOG_SERVICE_URL,MATERIAL_SERVICE_URL,SEARCH_SERVICE_URL,QUALITY_SERVICE_URL
```

`VERIFY_REQUIRED` declara, por pod, las conexiones que `verify-internal.mjs` debe
comprobar; si falta cualquiera, el verificador falla (no la omite). Cada app
incluye además las variables de la tabla de red interna que le corresponden.

Los proxies TLS (`auth-tls`, `material-tls`, `quality-tls`) se despliegan con la
imagen `quality-tls`, `TLS_UPSTREAM` apuntando al servicio real por HTTP y su par
`TLS_CERT_B64`/`TLS_KEY_B64` firmado por la CA interna. El proxy `quality-tls`
usa `TLS_UPSTREAM=http://quality-kuberoapp`.

Gateway, Catalog, Material y Quality comparten la clave pública de Auth y el
mismo `JWT_ISSUER`/`JWT_AUDIENCE`. Las claves privadas y las contraseñas se
cargan en el gestor de secretos del panel; no se incluyen en este documento.

## Verificación

### Desde fuera: HTTPS e ingress

Con el entorno desplegado y los dominios reales:

```bash
node deploy/kubero/verify-public.mjs \
  --web https://apuntesuct.inf.uct.cl \
  --gateway https://apuntesuct-api.inf.uct.cl \
  --expect-material-id <UUID_DEL_MATERIAL_QA_PUBLICADO> \
  --expect-query <TEXTO_DEL_MATERIAL_QA> \
  --private https://auth-apuntesuct.inf.uct.cl/api/v1/health \
  --private https://catalog-apuntesuct.inf.uct.cl/health \
  --private https://material-apuntesuct.inf.uct.cl/api/v1/health \
  --private https://search-apuntesuct.inf.uct.cl/api/v1/health \
  --private https://minio-apuntesuct.inf.uct.cl/minio/health/live
```

`--expect-material-id` es obligatorio y la búsqueda (basica y `sortBy=rating`) usa
la misma consulta por texto: el material QA debe aparecer en la primera pagina; un
200 con cero resultados o con el material fuera de pagina hace fallar la prueba.

El script exige HTTPS y un certificado válido para Web/Gateway, comprueba que
Web alcanza Gateway, que Gateway alcanza Auth/Catalog/Search/Quality y que los
servicios internos responden `403` o `404`, nunca `200`. `--allow-http` existe
solo para Compose local/CI; no debe usarse para acreditar producción.

### Desde dentro: DNS interno y TLS de Quality

El script se ejecuta dentro de cada pod y usa las variables reales del servicio.
No necesita copiar secretos ni conoce nombres de pods concretos:

```bash
namespace=<namespace-de-la-fase>
gateway_pod=$(kubectl -n "$namespace" get pod -l app=gateway-kuberoapp -o jsonpath='{.items[0].metadata.name}')
material_pod=$(kubectl -n "$namespace" get pod -l app=material-kuberoapp -o jsonpath='{.items[0].metadata.name}')
search_pod=$(kubectl -n "$namespace" get pod -l app=search-kuberoapp -o jsonpath='{.items[0].metadata.name}')
quality_pod=$(kubectl -n "$namespace" get pod -l app=quality-kuberoapp -o jsonpath='{.items[0].metadata.name}')

kubectl -n "$namespace" exec -i "$gateway_pod" -- node --input-type=module - < deploy/kubero/verify-internal.mjs
kubectl -n "$namespace" exec -i "$material_pod" -- node --input-type=module - < deploy/kubero/verify-internal.mjs
kubectl -n "$namespace" exec -i "$search_pod" -- node --input-type=module - < deploy/kubero/verify-internal.mjs
kubectl -n "$namespace" exec -i "$quality_pod" -- node --input-type=module - < deploy/kubero/verify-internal.mjs
```

Si los nombres de los Services o las etiquetas de los pods no coinciden con los
de la instalación, obtenerlos del panel o con `kubectl get svc,pod -n "$namespace"`.
No cambiar las URLs internas a `localhost` para hacer pasar la prueba.

Al comprobar los proxies HTTPS, el verificador carga la CA interna desde
`QUALITY_TLS_CA_B64` (o desde el archivo de `NODE_EXTRA_CA_CERTS`) porque
`kubectl exec` no hereda el `export` que hace el entrypoint. La validación sigue
exigiendo que el certificado esté firmado por esa CA y que el nombre del Service
coincida; no desactiva la verificación TLS.

Cada pod declara en `VERIFY_REQUIRED` las conexiones obligatorias. Si una falta,
`verify-internal.mjs` falla con `Faltan conexiones obligatorias declaradas en
VERIFY_REQUIRED: ...` en lugar de omitirla y devolver PASS.

- Gateway comprueba Auth, Catalog, Material, Search y Quality.
- Material comprueba Catalog y MinIO.
- Search comprueba Catalog, Material y Quality (por HTTPS, para el orden por calidad).
- Quality comprueba los proxies HTTPS de Auth y Material con su CA interna.

### En Compose local/CI

```bash
docker compose --env-file deploy/kubero/.env -f deploy/kubero/compose.yaml up --build --wait
# Material QA publicado y persistente para verify-public (200 con cero resultados ya no pasa):
qa=$(docker compose -f deploy/kubero/compose.yaml exec -T -e QA_ACTION=create material node - < deploy/kubero/qa-material.mjs)
id=$(printf '%s' "$qa" | node -e 'process.stdout.write(JSON.parse(require("node:fs").readFileSync(0,"utf8")).id)')
query=$(printf '%s' "$qa" | node -e 'process.stdout.write(JSON.parse(require("node:fs").readFileSync(0,"utf8")).token)')
node deploy/kubero/verify-public.mjs \
  --web http://127.0.0.1:18080 \
  --gateway http://127.0.0.1:13000 \
  --expect-material-id "$id" \
  --expect-query "$query" \
  --allow-http
for service in gateway material search quality; do
  docker compose -f deploy/kubero/compose.yaml exec -T "$service" \
    node --input-type=module - < deploy/kubero/verify-internal.mjs
done
node --test deploy/kubero/verify-deployment.test.mjs
```

El workflow `kubero-images.yml` ejecuta estas comprobaciones antes del smoke de
recuperación y de publicar imágenes.

## Evidencia para cerrar #473

Registrar sin secretos:

| Dato | Valor |
| --- | --- |
| Fecha/hora UTC | 2026-12-01 (verificación pública; completar con la promoción) |
| SHA y tag de imágenes | Pendiente de registrar desde el panel. |
| Digests desplegados | Pendiente de registrar desde el panel. |
| Apps actualizadas y réplicas | Pendiente de registrar desde el panel. |
| Migraciones (Auth/Catalog/Material/Quality) | Pendiente de verificar en el entorno. |
| Health interno Gateway/Material/Search/Quality | Pendiente de ejecutar `verify-internal.mjs` en los pods. |
| `verify-public.mjs` | **PASS** con `--private` y `--expect-material-id`; borde HTTPS, Gateway, Auth, Catalog, Material, Search (básica y `sortBy=rating` con el material QA) y Quality. |
| `verify-internal.mjs` | Pendiente de ejecutar en Gateway, Material, Search y Quality; cada pod declara `VERIFY_REQUIRED` y Search declara `VERIFY_HTTPS_REQUIRED=QUALITY_SERVICE_URL` (http en producción falla). |
| Orden por calidad (`sortBy=rating`) | Pendiente de confirmar 200 con el material QA tras el tag definitivo (requiere `QUALITY_SERVICE_URL` HTTPS en Search). |
| Ingress interno `403` | **PASS** para Auth, Catalog, Material, Search y MinIO. |
| Catalog, Material, Search y Web después de la promoción | **PASS** público; falta repetir después del tag definitivo. |
| Incidencias y rollback aplicado | Sin incidencias en la verificación pública. |

No cerrar la tarea solo con un health verde. Se necesita al menos una lectura
pública por HTTPS y una consulta interna correcta después de actualizar Gateway
y Web. La prueba funcional completa de login, publicación moderada, búsqueda y
descarga corresponde a #474.

## Rollback

Seleccionar el tag anterior en las apps afectadas y redesplegar. No eliminar
volúmenes ni ejecutar `prisma migrate reset`/`db push`. Si una migración ya se
aplicó, evaluar compatibilidad con la imagen anterior antes de revertir; el
respaldo y la restauración controlada están en
[`468-migraciones-respaldo.md`](468-migraciones-respaldo.md). Mantener el ingress
interno restringido durante el rollback y repetir las verificaciones.

## Referencias

- [`deploy/kubero/README.md`](../../deploy/kubero/README.md)
- [`deploy/kubero/compose.yaml`](../../deploy/kubero/compose.yaml)
- [`deploy/kubero/verify-public.mjs`](../../deploy/kubero/verify-public.mjs)
- [`deploy/kubero/verify-internal.mjs`](../../deploy/kubero/verify-internal.mjs)
- [`docs/deploy/467-auth-quality.md`](467-auth-quality.md)
- [`docs/deploy/468-migraciones-respaldo.md`](468-migraciones-respaldo.md)
- [Issue #473](https://github.com/cchelooo/ApuntesUCT/issues/473)
