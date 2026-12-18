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
AGENT_UNCHANGED=0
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
  AGENT_APP="$SUPPORT/MeusMacsAgent.app"
  # Agente igual ao instalado e já rodando: não mexe. Reinstalar um agente igual é
  # inofensivo, mas um agente diferente faz o macOS pedir de novo a Gravação de Tela.
  if [ -f "$PLIST" ] && [ -d "$AGENT_APP" ] && [ -f "$SUPPORT/agent.hash" ] \
     && cmp -s build/MeusMacsAgent.hash "$SUPPORT/agent.hash" \
     && launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
    echo "  ✓ Agente já estava atualizado (não foi preciso mexer)"
    AGENT_UNCHANGED=1
  else
    AGENT_UNCHANGED=0
  fi
fi

if [ "$MODE" != painel ] && [ "$AGENT_UNCHANGED" = 0 ]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  # Espera o agente antigo terminar de sair antes de ligar o novo.
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || break
    sleep 0.5
  done
  # O agente fica fora de Aplicativos: roda sozinho, não precisa de ícone.
  rm -rf "/Applications/MeusMacsAgent.app" "$HOME/Applications/MeusMacsAgent.app" "$AGENT_APP"
  ditto build/MeusMacsAgent.app "$AGENT_APP"
  cp build/MeusMacsAgent.hash "$SUPPORT/agent.hash"
  rm -f "$SUPPORT/ajustes-abertos"
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$AGENT_APP/Contents/MacOS/MeusMacsAgent</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/MeusMacsAgent.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/MeusMacsAgent.log</string>
</dict>
</plist>
PL
  if ! launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null; then
    sleep 2
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    sleep 1
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
  fi
  echo "  ✓ Agente rodando (registro em ~/Library/Logs/MeusMacsAgent.log)"
fi

if [ "$MODE" != agente ]; then
  echo "→ Instalando o painel…"
  osascript -e 'tell application id "com.ginoterentim.meusmacs" to quit' >/dev/null 2>&1 || true
  rm -rf "$DEST/Meus Macs.app"
  ditto "build/Meus Macs.app" "$DEST/Meus Macs.app"
  echo "  ✓ $DEST/Meus Macs.app"
fi

# Remove as cópias de trabalho, para o Mac mostrar um único "Meus Macs".
rm -rf build/*.app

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
  sleep 2
  open "$DEST/Meus Macs.app" || open -a "Meus Macs" || true
fi
