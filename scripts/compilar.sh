#!/bin/bash
# Compila Mi Jornada en Debug. Uso, desde la raíz del repositorio:
#   ./scripts/compilar.sh          compila para Mac y para el simulador de iPhone
#   ./scripts/compilar.sh mac      solo Mac
#   ./scripts/compilar.sh ios      solo simulador de iPhone
set -euo pipefail
cd "$(dirname "$0")/.."
QUE="${1:-todo}"
if [ "$QUE" = "mac" ] || [ "$QUE" = "todo" ]; then
  echo "Mac:"
  ./scripts/xcodebuild-barra.sh -project MiJornada.xcodeproj -scheme MiJornada -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath build/mac build
  echo "Compilado: build/mac/Build/Products/Debug/MiJornada.app"
fi
if [ "$QUE" = "ios" ] || [ "$QUE" = "todo" ]; then
  echo "Simulador de iPhone:"
  ./scripts/xcodebuild-barra.sh -project MiJornada.xcodeproj -scheme MiJornada -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath build/ios build
  echo "Compilado: build/ios/Build/Products/Debug-iphonesimulator/MiJornada.app"
fi
