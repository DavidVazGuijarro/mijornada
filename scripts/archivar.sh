#!/bin/bash
# Genera el archivo para la App Store. Uso, desde la raíz del repositorio:
#   EQUIPO=ABCDE12345 ./scripts/archivar.sh ios            archivo de iPhone/iPad + .ipa en build/export-ios
#   EQUIPO=ABCDE12345 ./scripts/archivar.sh mac            archivo de Mac + .pkg en build/export-mac
#   EQUIPO=ABCDE12345 ./scripts/archivar.sh ios --subir    además lo sube a App Store Connect
# EQUIPO es tu Team ID (Developer > Membership). Hace falta la cuenta de pago y haber iniciado sesión en Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
PLATAFORMA="${1:-ios}"
SUBIR="${2:-}"
: "${EQUIPO:?Falta el Team ID. Ejemplo: EQUIPO=ABCDE12345 ./scripts/archivar.sh ios}"
case "$PLATAFORMA" in
  ios) DEST='generic/platform=iOS' ;;
  mac) DEST='generic/platform=macOS' ;;
  *) echo "Plataforma: ios o mac"; exit 1 ;;
esac
mkdir -p build
ARCHIVO="build/MiJornada-$PLATAFORMA.xcarchive"
EXPORT="build/export-$PLATAFORMA"
rm -rf "$ARCHIVO" "$EXPORT"
DESTINO_SUBIDA="export"; [ "$SUBIR" = "--subir" ] && DESTINO_SUBIDA="upload"
cat > build/exportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>$EQUIPO</string>
  <key>destination</key><string>$DESTINO_SUBIDA</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
./scripts/xcodebuild-barra.sh -project MiJornada.xcodeproj -scheme MiJornada -configuration Release \
  -destination "$DEST" -archivePath "$ARCHIVO" -allowProvisioningUpdates DEVELOPMENT_TEAM="$EQUIPO" archive
xcodebuild -exportArchive -archivePath "$ARCHIVO" -exportPath "$EXPORT" \
  -exportOptionsPlist build/exportOptions.plist -allowProvisioningUpdates
echo "Listo: $EXPORT"
