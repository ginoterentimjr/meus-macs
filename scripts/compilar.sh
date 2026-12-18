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

# Ícone
ICNS=build/AppIcon.icns
if [ ! -f "$ICNS" ] || [ Resources/AppIcon.png -nt "$ICNS" ]; then
  ICONSET=build/AppIcon.iconset
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$ICNS"
  rm -rf "$ICONSET"
fi

# Assinatura: usa um certificado de desenvolvedor se houver (a permissão de Gravação de Tela
# sobrevive às atualizações); senão, assinatura local ("ad-hoc").
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -E '"(Apple Development|Developer ID Application)' | head -1 \
    | sed -E 's/^[^"]*"([^"]+)".*$/\1/' || true)
fi
SIGN_IDENTITY=${SIGN_IDENTITY:--}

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
    /usr/libexec/PlistBuddy -c "Add :MeusMacsRepo string $(pwd)" "$out/Contents/Info.plist"
  fi
  cp "$ICNS" "$out/Contents/Resources/AppIcon.icns"
  codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$out" >/dev/null 2>&1 \
    || codesign --force --sign - "$out" >/dev/null
  echo "  ✓ $out"
}

make_app MeusMacs "Meus Macs" Resources/MeusMacs-Info.plist
make_app MeusMacsAgent MeusMacsAgent Resources/MeusMacsAgent-Info.plist
if [ "$SIGN_IDENTITY" = "-" ]; then
  echo "  (assinatura local; ao atualizar o agente, pode ser preciso religar a Gravação de Tela)"
else
  echo "  (assinado com: $SIGN_IDENTITY)"
fi
