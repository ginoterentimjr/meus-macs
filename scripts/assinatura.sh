#!/bin/bash
# Prepara (uma vez por Mac) um certificado fixo para assinar o Meus Macs.
# Com a assinatura sempre igual, o macOS mantém a permissão de Gravação de Tela
# do agente depois das atualizações (com a assinatura local "ad-hoc" ela se perde).
#
# O certificado fica num chaveiro próprio, com senha aleatória guardada só para
# este usuário, para assinar sem pedir senha nas atualizações automáticas.
# Na primeira vez, o macOS pede a senha do usuário para marcar o certificado como
# confiável para assinar código. Imprime o hash SHA-1 da identidade (vazio se falhar).
# Registro em ~/Library/Logs/MeusMacs-assinatura.log.
set -uo pipefail

SUPPORT="$HOME/Library/Application Support/MeusMacs"
KC="$SUPPORT/assinatura.keychain-db"
PASSFILE="$SUPPORT/assinatura.senha"
NAME="Meus Macs (assinatura local)"
LOG="$HOME/Library/Logs/MeusMacs-assinatura.log"
mkdir -p "$SUPPORT" "$HOME/Library/Logs"; chmod 700 "$SUPPORT"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }

any_identity() {      # inclui identidades ainda não confiáveis
  security find-identity -p codesigning "$KC" 2>/dev/null | grep "\"$NAME\"" | head -1 | awk '{print $2}'
}
valid_identity() {    # só as que o macOS aceita para assinar
  security find-identity -v -p codesigning "$KC" 2>/dev/null | grep "\"$NAME\"" | head -1 | awk '{print $2}'
}

if [ -f "$KC" ] && [ -f "$PASSFILE" ]; then
  security unlock-keychain -p "$(cat "$PASSFILE")" "$KC" >>"$LOG" 2>&1
fi

if [ -z "$(any_identity)" ]; then
  log "Criando o chaveiro e o certificado"
  rm -f "$KC"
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
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cfg" >>"$LOG" 2>&1 || { log "openssl req falhou"; exit 0; }
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -out "$TMP/id.p12" -passout "pass:$P12PASS" >>"$LOG" 2>&1 || { log "openssl pkcs12 falhou"; exit 0; }
  security create-keychain -p "$PASS" "$KC" >>"$LOG" 2>&1 || { log "create-keychain falhou"; exit 0; }
  security set-keychain-settings "$KC" >>"$LOG" 2>&1
  security unlock-keychain -p "$PASS" "$KC" >>"$LOG" 2>&1
  security import "$TMP/id.p12" -k "$KC" -P "$P12PASS" -T /usr/bin/codesign >>"$LOG" 2>&1 || { log "import falhou"; exit 0; }
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >>"$LOG" 2>&1
fi

if [ -z "$(valid_identity)" ] && [ -n "$(any_identity)" ]; then
  log "Marcando o certificado como confiável para assinar código (o macOS pede a senha do usuário)"
  security find-certificate -c "$NAME" -p "$KC" > "$TMP/cert-kc.pem" 2>>"$LOG"
  security add-trusted-cert -r trustRoot -p codeSign -k "$KC" "$TMP/cert-kc.pem" >>"$LOG" 2>&1 \
    || log "add-trusted-cert falhou ou foi cancelado"
fi

HASH=$(valid_identity)
if [ -n "$HASH" ]; then
  log "Identidade pronta: $HASH"
  echo "$HASH"
else
  log "Identidade ainda não aceita pelo macOS"
  security find-identity -p codesigning "$KC" >>"$LOG" 2>&1
fi
