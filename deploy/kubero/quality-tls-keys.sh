#!/bin/sh
set -eu

key_dir=${1:?Indica un directorio temporal privado fuera del repositorio}
auth_dns=${2:?Indica el DNS interno del proxy de Auth}
material_dns=${3:?Indica el DNS interno del proxy de Material}
quality_dns=${4:?Indica el DNS interno del proxy de Quality}
cert_days=${5:-90}
umask 077

for dns in "$auth_dns" "$material_dns" "$quality_dns"; do
  case "$dns" in
    ''|*[!a-zA-Z0-9.-]*) echo 'Nombre DNS no válido' >&2; exit 1 ;;
  esac
done
if [ -e "$key_dir/ca.key" ] || [ -e "$key_dir/ca.crt" ]; then
  echo 'Usa un directorio sin claves previas' >&2
  exit 1
fi

openssl req -x509 -newkey rsa:2048 -nodes -days "$cert_days" \
  -subj /CN=ApuntesUCT-Quality-CA -addext basicConstraints=critical,CA:TRUE \
  -keyout "$key_dir/ca.key" -out "$key_dir/ca.crt"

issue_cert() {
  service_file=$key_dir/$1
  service_dns=$2
  openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$service_dns" \
    -keyout "$service_file.key" -out "$service_file.csr"
  cat > "$service_file.ext" <<EOF
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:$service_dns
EOF
  openssl x509 -req -in "$service_file.csr" -CA "$key_dir/ca.crt" \
    -CAkey "$key_dir/ca.key" -CAcreateserial -days "$cert_days" \
    -extfile "$service_file.ext" -out "$service_file.crt"
  {
    printf 'TLS_CERT_B64='
    base64 < "$service_file.crt" | tr -d '\r\n'
    printf '\nTLS_KEY_B64='
    base64 < "$service_file.key" | tr -d '\r\n'
    printf '\n'
  } > "$service_file.env"
}

issue_cert auth-tls "$auth_dns"
issue_cert material-tls "$material_dns"
issue_cert quality-tls "$quality_dns"
# La CA interna la consumen Quality (proxies TLS salientes) y Search (orden por
# calidad por HTTPS). Se comparte en un único archivo para no duplicarla.
{
  printf 'QUALITY_TLS_CA_B64='
  base64 < "$key_dir/ca.crt" | tr -d '\r\n'
  printf '\n'
} > "$key_dir/internal-ca.env"