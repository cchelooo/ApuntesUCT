#!/bin/sh
set -eu

# Kubero UCT can inject runtime variables into a read-only container.
if [ "$SERVICE_NAME" = auth-service ] && [ -n "${JWT_PRIVATE_KEY_B64:-}" ]; then
  if [ -n "${JWT_PRIVATE_KEY_PATH:-}" ]; then
    echo 'Configura solo JWT_PRIVATE_KEY_B64 o JWT_PRIVATE_KEY_PATH' >&2
    exit 1
  fi
  JWT_PRIVATE_KEY_PATH=$(mktemp /tmp/apuntesuct-auth-key.XXXXXX)
  printf '%s' "$JWT_PRIVATE_KEY_B64" | base64 -d > "$JWT_PRIVATE_KEY_PATH"
  unset JWT_PRIVATE_KEY_B64
  openssl pkey -in "$JWT_PRIVATE_KEY_PATH" -passin pass: -noout
  export JWT_PRIVATE_KEY_PATH
fi

# Quality (proxies TLS salientes) y Search (orden por calidad por HTTPS) confían
# en la CA interna. El entrypoint la materializa como NODE_EXTRA_CA_CERTS.
if [ "$SERVICE_NAME" = quality-service ] || [ "$SERVICE_NAME" = search-service ]; then
  if [ -n "${QUALITY_TLS_CA_B64:-}" ]; then
    if [ -n "${NODE_EXTRA_CA_CERTS:-}" ]; then
      echo 'Configura solo QUALITY_TLS_CA_B64 o NODE_EXTRA_CA_CERTS' >&2
      exit 1
    fi
    NODE_EXTRA_CA_CERTS=$(mktemp /tmp/apuntesuct-internal-ca.XXXXXX)
    printf '%s' "$QUALITY_TLS_CA_B64" | base64 -d > "$NODE_EXTRA_CA_CERTS"
    openssl x509 -in "$NODE_EXTRA_CA_CERTS" -noout
    export NODE_EXTRA_CA_CERTS
  fi
fi

# Share only Auth's public verification key with downstream services.
if [ -n "${JWT_ACCESS_PUBLIC_KEY_PATH:-}" ]; then
  JWT_ACCESS_PUBLIC_KEY=$(cat "$JWT_ACCESS_PUBLIC_KEY_PATH")
  export JWT_ACCESS_PUBLIC_KEY
fi

case "$SERVICE_NAME" in
  auth-service|catalog-service|material-service|quality-service)
    if [ "${MIGRATE_ON_START:-true}" = "true" ]; then
      npm run prisma:deploy
    fi
    ;;
esac

case "$SERVICE_NAME" in
  auth-service|catalog-service) exec node dist/src/main.js ;;
  api-gateway|material-service|search-service|quality-service) exec node dist/main.js ;;
  *) echo "Servicio no soportado: $SERVICE_NAME" >&2; exit 1 ;;
esac
