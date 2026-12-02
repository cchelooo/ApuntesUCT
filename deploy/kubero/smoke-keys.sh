#!/bin/sh
set -eu

key_dir=${1:?Indica un directorio temporal privado fuera del repositorio}
umask 077

if [ -e "$key_dir/private.pem" ] || [ -e "$key_dir/ca.key" ]; then
  echo 'Usa un directorio sin claves previas' >&2
  exit 1
fi

# Local CI material only. Production Auth must keep a separate persistent pair.
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$key_dir/private.pem"
openssl pkey -in "$key_dir/private.pem" -pubout -out "$key_dir/public.pem"
chmod 0444 "$key_dir/public.pem"
{
  printf 'JWT_PRIVATE_KEY_B64='
  base64 < "$key_dir/private.pem" | tr -d '\r\n'
  printf '\n'
} > "$key_dir/auth.env"

# Par RSA independiente para la aserción de servicio Quality <-> Auth/Material.
# Se guarda como PEM de una línea con \n literales; los servicios normalizan
# \\n a saltos reales (ver service-assertion.ts y quality-user.guard.ts).
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$key_dir/moderation.key"
openssl pkey -in "$key_dir/moderation.key" -pubout -out "$key_dir/moderation.pub"
pem_escape() { awk 'BEGIN{ORS="\\n"}{print}' "$1"; }
{
  printf 'QUALITY_SERVICE_PRIVATE_KEY='; pem_escape "$key_dir/moderation.key"; printf '\n'
  printf 'QUALITY_SERVICE_PUBLIC_KEY='; pem_escape "$key_dir/moderation.pub"; printf '\n'
  printf 'JWT_ACCESS_PUBLIC_KEY='; pem_escape "$key_dir/public.pem"; printf '\n'
} > "$key_dir/moderation.env"

sh "$(dirname "$0")/quality-tls-keys.sh" "$key_dir" auth-tls material-tls quality-tls 2
