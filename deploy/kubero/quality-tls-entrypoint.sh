#!/bin/sh
set -eu

PORT=${PORT:-8443}
export PORT
: "${TLS_UPSTREAM:?Configura TLS_UPSTREAM}"
: "${TLS_CERT_B64:?Configura TLS_CERT_B64}"
: "${TLS_KEY_B64:?Configura TLS_KEY_B64}"

if ! printf '%s\n' "$PORT" | grep -Eq '^[0-9]{1,5}$' ||
   ! printf '%s\n' "$TLS_UPSTREAM" | grep -Eq '^http://[a-zA-Z0-9.-]+(:[0-9]{1,5})?$'; then
  echo 'PORT o TLS_UPSTREAM no válidos' >&2
  exit 1
fi

umask 077
mkdir -p /tmp/apuntesuct-tls
printf '%s' "$TLS_CERT_B64" | base64 -d > /tmp/apuntesuct-tls/server.crt
printf '%s' "$TLS_KEY_B64" | base64 -d > /tmp/apuntesuct-tls/server.key
unset TLS_CERT_B64 TLS_KEY_B64

envsubst '${PORT} ${TLS_UPSTREAM}' < /etc/nginx/templates/quality-tls.conf.template > /tmp/apuntesuct-server.conf
exec nginx -g 'daemon off;'
