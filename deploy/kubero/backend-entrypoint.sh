#!/bin/sh
set -eu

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
