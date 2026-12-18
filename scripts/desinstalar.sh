#!/bin/bash
# Remove o agente e o painel deste Mac. Use --tudo para apagar também o token e os ajustes.
set -uo pipefail
LABEL=com.ginoterentim.meusmacs.agent
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
osascript -e 'tell application id "com.ginoterentim.meusmacs" to quit' >/dev/null 2>&1
rm -rf "$HOME/Library/Application Support/MeusMacs/MeusMacsAgent.app"
for dir in /Applications "$HOME/Applications"; do
  rm -rf "$dir/MeusMacsAgent.app" "$dir/Meus Macs.app"
done
if [ "${1:-}" = "--tudo" ]; then
  security delete-keychain "$HOME/Library/Application Support/MeusMacs/assinatura.keychain-db" 2>/dev/null
  rm -rf "$HOME/Library/Application Support/MeusMacs"
  defaults delete com.ginoterentim.meusmacs >/dev/null 2>&1
fi
echo "Meus Macs removido deste Mac."
