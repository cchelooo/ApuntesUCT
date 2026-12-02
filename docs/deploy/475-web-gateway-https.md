# Web desplegada y rutas hacia Gateway HTTPS (#475 / S3-31)

Esta guía configura la aplicación Web existente para que el navegador use la
URL HTTPS pública de API Gateway sin recompilar React y sin crear una segunda
aplicación ni un pipeline paralelo. También incluye el verificador que se usa
en CI y en el entorno desplegado.

## Dependencias

- **#473 / S3-29** publica Web y Gateway por HTTPS, configura las redes internas
  y mantiene los demás servicios sin exposición pública. Ver
  [runbook #473](473-apps-redes-https.md).
- **#474 / S3-30** amplía los smoke tests y el flujo CI/CD. Esta tarea reutiliza
  ese flujo; no lo reemplaza.
- El cierre de #475 requiere que #473 y #474 estén desplegados y que la app Web
  de Kubero tenga la variable de runtime indicada abajo.

## Arquitectura

```text
Navegador
  ├── https://apuntesuct.inf.uct.cl/...          HTML, JS, CSS y rutas SPA
  └── https://apuntesuct-api.inf.uct.cl/api/v1/  Auth, Catalog, Material,
                                                 Search y Quality
                              │
                              └── API Gateway (único punto de entrada backend)
```

- El bundle de React usa `getApiBaseUrl()`, que prioriza
  `window.__API_URL__` y deja `VITE_API_URL` de compilación como respaldo.
- El contenedor Web genera `/config.js` al iniciar con el valor de
  `VITE_API_URL`. Nginx lo sirve con `Cache-Control: no-store`, por lo que un
  redespliegue aplica la nueva URL sin recompilar la imagen.
- En producción `VITE_API_URL` es la URL absoluta HTTPS del Gateway. El
  navegador envía `Authorization: Bearer` directamente al Gateway.
- En Compose/CI `VITE_API_URL=/api/v1`; el navegador usa el mismo origen y Nginx
  reenvía `/api/` al Gateway interno. Así el smoke local no depende del dominio
  público y se conserva el proxy como respaldo.
- Gateway mantiene CORS (`Access-Control-Allow-Origin: *`, métodos y
  `authorization,content-type`, expone `Content-Disposition`). Web y Gateway son
  HTTPS, por lo que no hay contenido mixto.
- `VITE_API_URL` es pública. No se agregan secretos, claves ni tokens a las
  variables de Vite ni a `/config.js`.

## Configuración en Kubero

En la app **Web** (imagen `apuntesuct-kubero-web`), mantener:

```dotenv
GATEWAY_UPSTREAM=http://gateway-kuberoapp
VITE_API_URL=https://apuntesuct-api.inf.uct.cl/api/v1
```

`VITE_API_URL` se lee al iniciar el contenedor, no al compilar. No hace falta
reconstruir la imagen para cambiarla. El valor debe ser una URL `http(s)` o una
ruta absoluta; el entrypoint rechaza espacios, comillas y barras invertidas.

No montar un volumen sobre `/usr/share/nginx/html` y mantener el sistema de
archivos raíz de solo lectura: el entrypoint escribe únicamente en `/tmp`.

## Verificación automática

### Local / Compose

```bash
key_dir=$(mktemp -d "$HOME/apuntes-kubero-smoke.XXXXXX")
sh deploy/kubero/smoke-keys.sh "$key_dir"
export KUBERO_KEY_DIR="$key_dir"

docker compose -f deploy/kubero/compose.yaml up --build --wait --wait-timeout 180

node deploy/kubero/verify-web.mjs \
  --web http://127.0.0.1:18080 \
  --gateway http://127.0.0.1:13000 \
  --allow-http
```

`--allow-http` es solo para Compose/CI. En este modo se acepta `/api/v1` como
configuración runtime.

### Producción

```bash
node deploy/kubero/verify-web.mjs
# Equivalente:
WEB_URL=https://apuntesuct.inf.uct.cl \
GATEWAY_URL=https://apuntesuct-api.inf.uct.cl \
node deploy/kubero/verify-web.mjs
```

En producción el verificador exige que `/config.js` contenga una URL absoluta
HTTPS cuyo origen sea el Gateway y cuya ruta termine en `/api/v1`. Si la app
todavía usa `/api/v1` (proxy same-origin), falla a propósito: esa configuración
es válida para Compose, no para acreditar la URL pública del Gateway.

El script comprueba:

- `/health`, rutas SPA directas y recarga (`/`, `/catalog`, `/search`, `/login`,
  `/register`, `/materials/upload`, `/material/:id`).
- `/config.js` con JavaScript, `no-store` y la URL del Gateway.
- Bundle sin `localhost`, `127.0.0.1` ni URLs HTTP de API.
- Gateway público, proxy `/api/` de respaldo y rutas de Auth, Catalog, Material,
  Search y Quality.
- Preflight CORS con `Origin` de Web, `POST` y `authorization,content-type`.
- Operaciones protegidas sin token (`401`) y con token inválido (`401`, no
  `500`).

### Pruebas del verificador

```bash
node --test deploy/kubero/verify-web.test.mjs
```

El workflow `Kubero images` ejecuta estas pruebas y luego el verificador contra
el stack Compose antes de publicar imágenes.

## Verificación manual en el navegador

1. Abrir y recargar directamente `/`, `/catalog`, `/search`, `/login`,
   `/register`, `/materials/upload` y `/material/<id>`.
2. En DevTools → Network, confirmar que las llamadas van a
   `https://apuntesuct-api.inf.uct.cl/api/v1/...`, que no hay solicitudes
   `http://` ni errores CORS.
3. Iniciar sesión, subir o moderar un material según el rol y confirmar que las
   operaciones protegidas envían `Authorization: Bearer`.
4. Detener Gateway o simular un fallo de red: la UI debe mostrar un mensaje
   controlado y no una pantalla en blanco ni una excepción sin manejar.
5. Confirmar que `/config.js` no contiene secretos.

## Criterios de aceptación

- [ ] La Web desplegada usa la URL HTTPS pública de Gateway (`/config.js` y
      DevTools).
- [ ] No hay referencias obligatorias a `localhost` en producción.
- [ ] Auth, Catalog, Material, Search y Quality usan las rutas de Gateway.
- [ ] El navegador no presenta errores CORS.
- [ ] No hay contenido mixto HTTP/HTTPS.
- [ ] La navegación directa y la recarga de rutas Web funcionan.
- [ ] Las operaciones protegidas envían autenticación.
- [ ] Los errores de comunicación con Gateway se muestran de forma controlada.
- [ ] Los recorridos principales se verifican en el entorno desplegado.
- [ ] No se exponen secretos en variables públicas del frontend.

## Evidencia

| Fecha | Entorno | Imagen Web | Comando | Resultado |
| --- | --- | --- | --- | --- |
| pendiente | Kubero | `sha-...` | `node deploy/kubero/verify-web.mjs` | pendiente |
| pendiente | Navegador | `sha-...` | rutas directas + login | pendiente |

Adjuntar la salida del verificador y una captura de DevTools donde se vea el
dominio del Gateway y la ausencia de errores CORS/contenido mixto. No adjuntar
tokens ni credenciales.
