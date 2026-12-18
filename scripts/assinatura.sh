#!/bin/bash
# Prepara (uma vez por Mac) um certificado fixo para assinar o Meus Macs.
# Com a assinatura sempre igual, o macOS mantém a permissão de Gravação de Tela
# do agente depois das atualizações (com a assinatura local "ad-hoc" ela se perde).
#
# O certificado fica num chaveiro próprio, com senha aleatória guardada só para
# este usuário, para assinar sem pedir senha, inclusive nas atualizações automáticas.
# Imprime o hash SHA-1 da identidade (vazio se não der para preparar).
set -uo pipefail

SUPPORT="$HOME/Library/Application Support/MeusMacs"
KC="$SUPPORT/assinatura.keychain-db"
PASSFILE="$SUPPORT/assinatura.senha"
NAME="Meus Macs (assinatura local)"
mkdir -p "$SUPPORT"; chmod 700 "$SUPPORT"

identity() {
  security find-identity -p codesigning "$KC" 2>/dev/null \
    | grep "\"$NAME\"" | head -1 | awk '{print $2}'
}

if [ -f "$KC" ] && [ -f "$PASSFILE" ]; then
  security unlock-keychain -p "$(cat "$PASSFILE")" "$KC" >/dev/null 2>&1
  HASH=$(identity)
  if [ -n "$HASH" ]; then echo "$HASH"; exit 0; fi
fi

# Cria do zero: chaveiro, chave e certificado de assinatura de código (10 anos).
rm -f "$KC"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
PASS=$(/usr/bin/openssl rand -hex 24)
P12PASS=$(/usr/bin/openssl rand -hex 16)
printf '%s' "$PASS" > "$PASSFILE"; chmod 600 "$PASSFILE"

cat > "$TMP/cert.cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CFG

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cfg" >/dev/null 2>&1 || exit 0
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -out "$TMP/id.p12" -passout "pass:$P12PASS" >/dev/null 2>&1 || exit 0

security create-keychain -p "$PASS" "$KC" >/dev/null 2>&1 || exit 0
security set-keychain-settings "$KC" >/dev/null 2>&1          # sem trancar sozinho
security unlock-keychain -p "$PASS" "$KC" >/dev/null 2>&1
security import "$TMP/id.p12" -k "$KC" -P "$P12PASS" -T /usr/bin/codesign >/dev/null 2>&1 || exit 0
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null 2>&1

identity
