#!/usr/bin/env bash
# 로컬 개발 전용 사설 CA와 서버/클라이언트 인증서를 certs/에 만듭니다.
set -euo pipefail

cd "$(dirname "$0")/.."
client_cn="${1:-alice}"
[[ "$client_cn" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "CN은 영문/숫자/._- 만 가능합니다" >&2; exit 1; }
mkdir -p certs
chmod 700 certs
cd certs
umask 077

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

issue() { # 이름 CN 확장
  local name="$1" cn="$2" ext="$3"
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout "$name.key" -out "$work/$name.csr" -subj "/CN=$cn" 2>/dev/null
  printf '%s\n' "$ext" "basicConstraints=critical,CA:FALSE" \
    "keyUsage=critical,digitalSignature" \
    "subjectKeyIdentifier=hash" "authorityKeyIdentifier=keyid" > "$work/$name.ext"
  openssl x509 -req -in "$work/$name.csr" -CA ca.crt -CAkey ca.key \
    -CAserial "$work/ca.srl" -CAcreateserial \
    -days 90 -sha256 -extfile "$work/$name.ext" -out "$name.crt" 2>/dev/null
}

if [[ ! -f ca.key || ! -f ca.crt ]]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout ca.key -out ca.crt -days 365 -sha256 -subj "/CN=grpc-quic local dev CA" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
fi

[[ -f server.crt && -f server.key ]] || issue server localhost \
  $'extendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost,IP:127.0.0.1'

issue "$client_cn" "$client_cn" 'extendedKeyUsage=clientAuth'
# 브라우저에 가져올 묶음. 암호는 로컬 예제용 고정값입니다.
openssl pkcs12 -export -inkey "$client_cn.key" -in "$client_cn.crt" \
  -name "grpc-quic $client_cn" -passout pass:changeit -out "$client_cn.p12"

echo "생성 완료: certs/ca.crt, certs/server.{crt,key}, certs/$client_cn.{crt,key,p12}"
