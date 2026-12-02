# #474 — Extender smoke tests y CI/CD del despliegue existente

Amplía los smoke tests de `deploy/kubero` y el flujo CI/CD para cubrir los
recorridos del Sprint 3 sin reemplazar las pruebas del Sprint 2. Depende de #473
(apps Kubero, redes internas y HTTPS).

## Qué se ejecuta

`deploy/kubero/smoke.mjs` (contra el stack Compose local o el job `images` de CI):

| Criterio de aceptación | Comprobación |
| --- | --- |
| Rutas reales vía API Gateway | `/api/v1/health`, `/api/v1/auth/health`, `/api/v1/catalog`, `/api/v1/materials`, `/api/v1/search`, `/api/v1/quality/*` y Web `/health`, `/materials/upload`, `/assets/*`. |
| Login con JWT firmado | `POST /api/v1/auth/register` + `login`; el token se verifica RS256 con la clave pública y `sub`/`email`/`role`/`exp` correctos; una ruta con rol denegado devuelve 403 (llega a validación, no falla la firma). |
| Publicación moderada | Un MODERATOR crea/acepta `POST /api/v1/quality/moderation/materials/:id/decisions`; el worker de Quality aplica la decisión (`APPLIED`), el material pasa a `PUBLISHED` y sólo entonces es visible. |
| Búsqueda de publicados | `GET /api/v1/search?q=...` y `sortBy=rating` devuelven el material publicado. |
| Descarga vía Gateway | `GET /api/v1/materials/:id/download` transmite el objeto real de MinIO. |
| Falla ante regresiones | Cualquier `assert`/status inesperado hace `exit 1` y bloquea el job. |
| Fallos críticos visibles | Auth (login), Quality (favoritos + moderación) y MinIO (descarga) se ejercitan; si fallan, el job `images` falla y no se publican imágenes. |

Las pruebas del Sprint 2 (recuperación, migraciones, persistencia, guardas de
producción) se conservan en `smoke.mjs`, `recovery/verify.mjs` y
`verify-deployment.test.mjs`.

## Moderación en el stack

`compose.yaml` habilita `QUALITY_MODERATION_ENABLED=true` y
`QUALITY_WORKER_ENABLED=true`. `smoke-keys.sh` genera un par RSA independiente y
escribe `moderation.env` con:

- `QUALITY_SERVICE_PRIVATE_KEY` (Quality firma la aserción de servicio).
- `QUALITY_SERVICE_PUBLIC_KEY` (Auth y Material la verifican).
- `JWT_ACCESS_PUBLIC_KEY` (Quality verifica el token del usuario).

Las claves van como PEM de una línea con `\n` literales; los servicios normalizan
`\\n` a saltos reales. Quality usa `AUTH_INTERNAL_URL`/`MATERIAL_INTERNAL_URL`
por HTTPS (`auth-tls`/`material-tls`). Son claves desechables de CI/local; en
producción se usan claves persistentes propias.

## CI/CD

`.github/workflows/kubero-images.yml`:

1. `images` corre tests, levanta el stack, ejecuta `smoke.mjs`, `verify-public.mjs`,
   `verify-internal.mjs` (por pod) y `recovery/verify.mjs`.
2. Las imágenes se publican **sólo** si el job `images` termina OK y el evento es
   `push` a `main` (no `pull_request`). Un fallo crítico deja el job en rojo y
   `Publish tested images` no se ejecuta.
3. Tras publicar, `Record deployment` genera `deploy-record/deployment.json` con
   el SHA, la rama, el `run_id`/`run_number`, la marca de tiempo y las etiquetas
   `sha-<SHA>` de cada imagen, y lo sube como artefacto `deployment-record`.

Formato del registro:

```json
{
  "repository": "cchelooo/ApuntesUCT",
  "commit": "<sha>",
  "branch": "main",
  "run_id": "<id>",
  "run_number": "<n>",
  "workflow": "Kubero images",
  "recorded_at": "<ISO-8601 UTC>",
  "images": ["ghcr.io/<owner>/apuntesuct-kubero-<service>:sha-<sha>", "..."]
}
```

## Ejecución local

```bash
key_dir=$(mktemp -d)
sh deploy/kubero/smoke-keys.sh "$key_dir"
export KUBERO_KEY_DIR="$key_dir"
docker compose -f deploy/kubero/compose.yaml up --build --wait --wait-timeout 180
node deploy/kubero/smoke.mjs
node deploy/kubero/verify-public.mjs --web http://127.0.0.1:18080 --gateway http://127.0.0.1:13000 --allow-http
node deploy/kubero/recovery/verify.mjs
docker compose -f deploy/kubero/compose.yaml down --volumes --remove-orphans
rm -rf "$key_dir"
```