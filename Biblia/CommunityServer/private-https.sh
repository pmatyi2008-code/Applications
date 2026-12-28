#!/bin/sh
set -eu
umask 077
mkdir tls
scratch=$(mktemp -d /dev/shm/biblia-ca.XXXXXX)
trap 'rm -f "$scratch/ca.key" "$scratch/request" "$scratch/extensions"; rmdir "$scratch"' EXIT
openssl req -new -x509 -nodes -newkey rsa:3072 -sha256 -days 3650 -subj '/CN=Biblia Privat Halozat CA' -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout "$scratch/ca.key" -out tls/ca.pem
openssl req -new -nodes -newkey rsa:2048 -subj '/CN=Biblia' -keyout tls/server.key -out "$scratch/request"
cat > "$scratch/extensions" <<'EXT'
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=IP:127.0.0.1,IP:127.0.0.2,DNS:localhost
EXT
openssl x509 -req -in "$scratch/request" -CA tls/ca.pem -CAkey "$scratch/ca.key" -set_serial 1 -days 365 -sha256 -extfile "$scratch/extensions" -out tls/server.pem
cat tls/server.pem tls/ca.pem > tls/chain.pem
openssl x509 -in tls/ca.pem -outform DER -out tls/Biblia-CA.cer
sha256sum tls/Biblia-CA.cer
