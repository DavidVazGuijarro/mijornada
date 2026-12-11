#!/bin/bash
# Compila Mi Jornada, la instala y la abre en el simulador de iPhone. Uso, desde la raíz del repositorio:
#   ./scripts/simulador.sh                  usa un iPhone disponible (el primero que encuentra)
#   ./scripts/simulador.sh "iPhone 15 Pro"  elige el dispositivo por nombre
# Después, para mover el iPhone por una ruta con tu turno:  ./scripts/ruta.sh
set -euo pipefail
cd "$(dirname "$0")/.."
BUNDLE="es.davidvazguijarro.mijornada"
NOMBRE="${1:-}"
if [ -z "$NOMBRE" ]; then
  NOMBRE=$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*[^ (]\) (.*$/\1/p' | head -1)
fi
[ -n "$NOMBRE" ] || { echo "No encuentro ningún simulador de iPhone. Instálalo en Xcode > Settings > Platforms."; exit 1; }
echo "Dispositivo: $NOMBRE"
xcrun simctl boot "$NOMBRE" 2>/dev/null || true
open -a Simulator
./scripts/xcodebuild-barra.sh -project MiJornada.xcodeproj -scheme MiJornada -configuration Debug \
  -destination "platform=iOS Simulator,name=$NOMBRE" -derivedDataPath build/ios build
APP="build/ios/Build/Products/Debug-iphonesimulator/MiJornada.app"
xcrun simctl install booted "$APP"
xcrun simctl launch booted "$BUNDLE"
echo "Abierta en el simulador. Permisos de ubicación: en la app, Ajustes > Fichaje automático."
