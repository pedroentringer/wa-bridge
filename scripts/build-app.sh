#!/usr/bin/env bash
# Gera "build/WA Bridge.app". Com --install copia para ~/Applications e abre.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP="build/WA Bridge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/WABridge "$APP/Contents/MacOS/WABridge"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Assinatura ad hoc: a cada build novo o macOS pede a Acessibilidade de novo.
codesign --force --sign - --identifier app.meurastreio.wabridge "$APP"
echo "Gerado: $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x WABridge || true
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/WA Bridge.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/WA Bridge.app"
  echo "Instalado em ~/Applications/WA Bridge.app"
fi
