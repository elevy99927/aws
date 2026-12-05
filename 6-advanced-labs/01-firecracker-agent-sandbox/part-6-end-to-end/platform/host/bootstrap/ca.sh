#!/bin/bash
# ca.sh <dir> <private_ip>: the platform's CA (first boot only) and the gateway's certificate (when missing, or
# when it has less than 30 days left). Safe to run again.
#
# Python 3.13 and later verify strictly (PR-Agent runs 3.14; milestone 1): the CA needs basicConstraints CA:TRUE
# and keyUsage keyCertSign, both critical; the leaf needs an authority key id. Without them a guest's tools fail
# with "CA cert does not include key usage extension".
set -euo pipefail
dir=$1; ip=$2
[[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "bad address $ip" >&2; exit 2; }
mkdir -p "$dir"; chmod 755 "$dir"; cd "$dir"
umask 077
if [ ! -s ca.key ]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 3650 -subj "/CN=llm-platform CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "subjectKeyIdentifier=hash" -keyout ca.key -out ca.crt 2> /dev/null
  rm -f gateway.crt
fi
if [ ! -s gateway.crt ] || ! openssl x509 -in gateway.crt -noout -checkend $((30 * 86400)) > /dev/null; then
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj "/CN=platform.internal" \
    -keyout gateway.key -out gateway.csr 2> /dev/null
  printf '%s\n' "subjectAltName=DNS:platform.internal,IP:$ip" "extendedKeyUsage=serverAuth" \
    "keyUsage=critical,digitalSignature" "basicConstraints=critical,CA:FALSE" \
    "authorityKeyIdentifier=keyid" "subjectKeyIdentifier=hash" > gateway.ext
  openssl x509 -req -in gateway.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 397 -extfile gateway.ext \
    -out gateway.crt 2> /dev/null
  rm -f gateway.csr gateway.ext
fi
chmod 644 ca.crt gateway.crt; chmod 600 ca.key; chmod 640 gateway.key; chgrp www-data gateway.key 2> /dev/null || true
openssl verify -x509_strict -CAfile ca.crt gateway.crt > /dev/null
