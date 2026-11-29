#!/bin/sh
set -eu

key_dir=${1:?Indica un directorio temporal privado fuera del repositorio}
umask 077

openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$key_dir/private.pem"
openssl pkey -in "$key_dir/private.pem" -pubout -out "$key_dir/public.pem"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 \
  -subj /CN=quality-upstreams -addext subjectAltName=DNS:quality-upstreams \
  -keyout "$key_dir/quality-tls-key.pem" -out "$key_dir/quality-tls.pem"

# Compose preserves file modes. The temporary parent directory is private.
chmod 0444 "$key_dir/private.pem" "$key_dir/public.pem" "$key_dir/quality-tls.pem"
