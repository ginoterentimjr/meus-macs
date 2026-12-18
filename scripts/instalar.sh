#!/bin/bash
# Instala o Meus Macs neste Mac.
#
#   ./scripts/instalar.sh                      agente + painel (o Mac de onde você controla)
#   ./scripts/instalar.sh --so-agente          só o agente (Macs que serão vistos e controlados)
#   ./scripts/instalar.sh --token ABC123...    usa o mesmo token dos outros Macs
#   ./scripts/instalar.sh --so-tailscale       o agente só atende pelo Tailscale (mais restrito)
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=tudo
TOKEN=""
ALLOW_LAN=true
LABEL=com.ginoterentim.meusmacs.agent

while [ $# -gt 0 ]; do
  case "$1" in
    --so-agente) MODE=agente ;;
    --so-painel) MODE=painel ;;
    --token) TOKEN="${2:-}"; shift ;;
    --so-tailscale) ALLOW_LAN=false ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Opção desconhecida: $1"; exit 1 ;;
  esac
  shift
done

./scripts/compilar.sh

DEST=/Applications
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
NEW_TOKEN=0

if [ "$MODE" != painel ]; then
  echo "→ Instalando o agente…"
  SUPPORT="$HOME/Library/Application Support/MeusMacs"
  CONFIG="$SUPPORT/agent.json"
  mkdir -p "$SUPPORT"; chmod 700 "$SUPPORT"

  if [ -z "$TOKEN" ] && [ -f "$CONFIG" ]; then
    TOKEN=$(plutil -extract token raw -o - "$CONFIG" 2>/dev/null || true)
  fi
  if [ -z "$TOKEN" ]; then
    TOKEN=$(openssl rand -hex 16)
    NEW_TOKEN=1
  fi
  printf '{"token":"%s","port":47800,"allowLAN":%s}\n' "$TOKEN" "$ALLOW_LAN" > "$CONFIG"
  chmod 600 "$CONFIG"

  PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -rf "$DEST/MeusMacsAgent.app"
  cp -R build/MeusMacsAgent.app "$DEST/"
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$DEST/MeusMacsAgent.app/Contents/MacOS/MeusMacsAgent</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/MeusMacsAgent.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/MeusMacsAgent.log</string>
</dict>
</plist>
PL
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  echo "  ✓ Agente rodando (registro em ~/Library/Logs/MeusMacsAgent.log)"
fi

if [ "$MODE" != agente ]; then
  echo "→ Instalando o painel…"
  osascript -e 'tell application id "com.ginoterentim.meusmacs" to quit' >/dev/null 2>&1 || true
  rm -rf "$DEST/Meus Macs.app"
  cp -R "build/Meus Macs.app" "$DEST/"
  echo "  ✓ $DEST/Meus Macs.app"
fi

echo
echo "────────────────────────────────────────────────────────"
if [ "$MODE" != painel ]; then
  if ! nc -z -G 1 127.0.0.1 5900 >/dev/null 2>&1; then
    echo "⚠️  O Compartilhamento de Tela está DESLIGADO neste Mac."
    echo "   Ligue em: Ajustes do Sistema › Geral › Compartilhamento › Compartilhamento de Tela."
    open "x-apple.systempreferences:com.apple.preferences.sharing?Services_ScreenSharing" || true
    echo
  fi
  echo "🔐  Se o macOS pedir, permita:"
  echo "   • Gravação de Tela para o MeusMacsAgent (Ajustes do Sistema › Privacidade e Segurança)"
  echo "   • Acesso à Rede Local para o MeusMacsAgent"
  echo "   O agente se reinicia sozinho depois que a permissão é liberada."
  echo
  if [ ! -d /Applications/Tailscale.app ] && ! command -v tailscale >/dev/null 2>&1; then
    echo "🌐  Para acessar este Mac fora de casa, instale o Tailscale (tailscale.com) e entre"
    echo "   com a mesma conta em todos os Macs."
    echo
  fi
  if [ "$NEW_TOKEN" = 1 ]; then
    echo "🔑  Token gerado para este Mac:"
  else
    echo "🔑  Token em uso:"
  fi
  echo
  echo "      $TOKEN"
  echo
  echo "   Nos outros Macs, instale com o MESMO token:"
  echo "      ./scripts/instalar.sh --so-agente --token $TOKEN"
fi
echo "────────────────────────────────────────────────────────"

if [ "$MODE" != agente ]; then
  open "$DEST/Meus Macs.app"
fi
