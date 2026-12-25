#!/bin/bash
# Compila o painel e o agente e monta os aplicativos em build/.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Falta o Swift. Instale as Ferramentas de Linha de Comando com:  xcode-select --install"
  exit 1
fi

echo "→ Compilando (na primeira vez leva alguns minutos)…"
swift build -c release --product MeusMacs
swift build -c release --product MeusMacsAgent
BIN=$(swift build -c release --show-bin-path)
mkdir -p build
# O Spotlight não deve listar as cópias de trabalho (só as instaladas).
touch build/.metadata_never_index

# Ícones: o painel tem o ícone da marca; o agente mantém o seu (mudar o agente
# faria o macOS pedir de novo a Gravação de Tela).
make_icns() {
  local png=$1 icns=$2
  if [ ! -f "$icns" ] || [ "$png" -nt "$icns" ]; then
    local set="${icns%.icns}.iconset"
    rm -rf "$set"; mkdir -p "$set"
    for s in 16 32 128 256 512; do
      sips -z $s $s "$png" --out "$set/icon_${s}x${s}.png" >/dev/null
      sips -z $((s*2)) $((s*2)) "$png" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$set" -o "$icns"
    rm -rf "$set"
  fi
}
make_icns Resources/AppIcon.png build/AppIcon.icns
make_icns Resources/AgentIcon.png build/AgentIcon.icns

# Assinatura: certificado de desenvolvedor, se houver; senão, o certificado fixo
# deste Mac (scripts/assinatura.sh). Só em último caso, a assinatura local "ad-hoc",
# que muda a cada compilação e faz o macOS pedir de novo a Gravação de Tela.
SIGN_KEYCHAIN=""
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -E '"(Apple Development|Developer ID Application)' | head -1 \
    | sed -E 's/^[^"]*"([^"]+)".*$/\1/' || true)
fi
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(./scripts/assinatura.sh 2>/dev/null || true)
  [ -n "$SIGN_IDENTITY" ] && SIGN_KEYCHAIN="$HOME/Library/Application Support/MeusMacs/assinatura.keychain-db"
fi
SIGN_IDENTITY=${SIGN_IDENTITY:--}

SIGNLOG="$HOME/Library/Logs/MeusMacs-assinatura.log"
mkdir -p "$HOME/Library/Logs"
# O codesign só acha o certificado se o chaveiro do Meus Macs estiver na lista
# de chaveiros do usuário: inclui sem tirar nenhum dos que já estão lá.
if [ -n "$SIGN_KEYCHAIN" ]; then
  CURRENT=()
  while IFS= read -r line; do
    line=$(echo "$line" | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')
    [ -n "$line" ] && CURRENT+=("$line")
  done < <(security list-keychains -d user)
  if ! printf '%s\n' "${CURRENT[@]}" | grep -qxF "$SIGN_KEYCHAIN"; then
    security list-keychains -d user -s "${CURRENT[@]}" "$SIGN_KEYCHAIN" >>"$SIGNLOG" 2>&1
  fi
  security unlock-keychain -p "$(cat "$HOME/Library/Application Support/MeusMacs/assinatura.senha")" "$SIGN_KEYCHAIN" >>"$SIGNLOG" 2>&1
fi

# Assina e deixa em SIGNED_WITH a identidade de fato usada ("-" se caiu na local).
sign() {
  if [ "$SIGN_IDENTITY" != "-" ]; then
    if [ -n "$SIGN_KEYCHAIN" ]; then
      codesign --force --keychain "$SIGN_KEYCHAIN" --sign "$SIGN_IDENTITY" --timestamp=none "$1" >>"$SIGNLOG" 2>&1 \
        || codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$1" >>"$SIGNLOG" 2>&1
    else
      codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$1" >>"$SIGNLOG" 2>&1
    fi
    if [ $? -eq 0 ]; then SIGNED_WITH="$SIGN_IDENTITY"; return 0; fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] codesign falhou em $1 com $SIGN_IDENTITY" >> "$SIGNLOG"
    echo "  (não foi possível usar o certificado; assinatura local)"
  fi
  codesign --force --sign - "$1" >/dev/null
  SIGNED_WITH="-"
}

# Arquivos do painel do celular (sem espaços no caminho), para a impressão digital do agente.
web_files() { [ -d "$1/Contents/Resources/web" ] && [ "$1" = build/MeusMacsAgent.app ] && ls "$1"/Contents/Resources/web/* || true; }

make_app() {
  local exe=$1 app=$2 plist=$3
  local out="build/$app.app"
  rm -rf "$out"
  mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
  cp "$BIN/$exe" "$out/Contents/MacOS/$exe"
  cp "$plist" "$out/Contents/Info.plist"
  if [ "$exe" = MeusMacs ]; then
    # Versão e pasta do repositório, para a atualização automática do painel.
    # (Só no painel: mudar o agente faria o macOS pedir de novo a Gravação de Tela.)
    /usr/libexec/PlistBuddy -c "Add :MeusMacsCommit string $(git rev-parse HEAD 2>/dev/null || echo '')" "$out/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :MeusMacsBranch string $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo main)" "$out/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :MeusMacsRepo string $(pwd)" "$out/Contents/Info.plist"
  fi
  if [ "$exe" = MeusMacs ]; then
    cp build/AppIcon.icns "$out/Contents/Resources/AppIcon.icns"
    # Identidade visual Gino Terentim: o galgo e a Poppins.
    cp Resources/brand/logo-gt-mark.png "$out/Contents/Resources/"
    mkdir -p "$out/Contents/Resources/Fonts"
    cp Resources/brand/Fonts/*.ttf "$out/Contents/Resources/Fonts/"
  else
    cp build/AgentIcon.icns "$out/Contents/Resources/AppIcon.icns"
    # O painel do celular, servido pelo agente.
    mkdir -p "$out/Contents/Resources/web"
    cp Resources/web/* Resources/brand/Fonts/*.ttf "$out/Contents/Resources/web/"
    cp Resources/brand/logo-gt-mark.png "$out/Contents/Resources/web/logo.png"
  fi
  CONTENT=$(shasum -a 256 "$out/Contents/MacOS/$exe" "$out/Contents/Info.plist" \
    "$out/Contents/Resources/AppIcon.icns" $(web_files "$out") | awk '{print $1}' | shasum -a 256 | awk '{print $1}')
  sign "$out"
  if [ "$exe" = MeusMacsAgent ]; then
    # Impressão digital do agente: conteúdo antes de assinar + a assinatura usada.
    # O instalador só troca o agente quando ela muda.
    printf '%s %s\n' "$CONTENT" "$SIGNED_WITH" > build/MeusMacsAgent.hash
  fi
  echo "  ✓ $out"
}

make_app MeusMacs "Meus Macs" Resources/MeusMacs-Info.plist
make_app MeusMacsAgent MeusMacsAgent Resources/MeusMacsAgent-Info.plist
if [ "${SIGNED_WITH:-}" = "-" ]; then
  echo "  (assinatura local; ao atualizar o agente, pode ser preciso religar a Gravação de Tela)"
elif [ -n "$SIGN_KEYCHAIN" ]; then
  echo "  (assinado com o certificado fixo deste Mac)"
else
  echo "  (assinado com: $SIGN_IDENTITY)"
fi
