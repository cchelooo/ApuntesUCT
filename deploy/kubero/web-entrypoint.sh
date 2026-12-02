#!/bin/sh
set -eu

: "${GATEWAY_UPSTREAM:?Configura GATEWAY_UPSTREAM}"

# La misma imagen sirve para Compose (/api/v1) y para Kubernetes (Gateway
# público HTTPS) sin recompilar React. La URL es pública, no un secreto.
api_url=${VITE_API_URL:-/api/v1}
if ! printf '%s' "$api_url" | grep -Eq '^(https?://[^"\\[:space:]]+|/[^"\\[:space:]]*)$'; then
  echo 'VITE_API_URL inválida: usa una URL http(s) o una ruta absoluta sin espacios, comillas ni barras invertidas' >&2
  exit 1
fi

printf 'window.__API_URL__ = "%s";\n' "$api_url" > /tmp/apuntesuct-config.js
envsubst '${GATEWAY_UPSTREAM}' < /etc/nginx/templates/default.conf.template > /tmp/apuntesuct-server.conf
exec nginx -g 'daemon off;'
