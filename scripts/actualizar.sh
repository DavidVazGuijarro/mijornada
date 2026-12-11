#!/bin/bash
# Actualiza Mi Jornada desde GitHub, compila y abre la app. Todo en un comando, desde cualquier carpeta:
#   ./scripts/actualizar.sh            actualiza, compila para Mac y abre la app
#   ./scripts/actualizar.sh ios        actualiza y compila para el simulador de iPhone (no abre nada)
#   ./scripts/actualizar.sh todo       actualiza y compila Mac e iPhone
#   ./scripts/actualizar.sh compilar   actualiza y compila Mac sin abrir la app
#   SIN_GIT=1 ./scripts/actualizar.sh  no toca git (compila lo que tengas)
# Deja tu copia igual que GitHub (descarta lo que Xcode haya reescrito, como Localizable.xcstrings).
# Si la compilación falla, limpia lo generado y lo reintenta una vez.
set -uo pipefail
cd "$(dirname "$0")/.."
QUE="${1:-abrir}"

paso() { printf '\n== %s\n' "$1"; }
fallo() { printf '\nERROR: %s\n' "$1" >&2; exit 1; }

paso "Comprobando herramientas"
command -v xcodebuild >/dev/null 2>&1 || fallo "No hay xcodebuild. Instala Xcode desde la App Store."
if ! xcodebuild -version >/dev/null 2>&1; then
  fallo "xcodebuild no funciona. Prueba: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -license accept"
fi
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  echo "Xcode necesita terminar su instalación (te pedirá la contraseña)..."
  sudo xcodebuild -runFirstLaunch || fallo "No se pudo terminar la instalación de Xcode."
fi
xcodebuild -version | head -1
chmod +x scripts/*.sh

if [ -z "${SIN_GIT:-}" ]; then
  paso "Actualizando desde GitHub"
  command -v git >/dev/null 2>&1 || fallo "No hay git."
  if pgrep -x Xcode >/dev/null 2>&1; then
    echo "Xcode está abierto: si te avisa de que los archivos han cambiado, pulsa 'Revert' / 'Revertir'."
  fi
  git fetch --quiet origin || fallo "No se pudo conectar con GitHub. ¿Tienes internet?"
  RAMA="$(git rev-parse --abbrev-ref HEAD)"
  git reset --hard "origin/$RAMA" >/dev/null || fallo "No se pudo actualizar la rama $RAMA."
  chmod +x scripts/*.sh
  git log --oneline -1
fi

compilar() {
  case "$QUE" in
    ios)  ./scripts/compilar.sh ios ;;
    todo) ./scripts/compilar.sh todo ;;
    *)    ./scripts/compilar.sh mac ;;
  esac
}

paso "Compilando"
if ! compilar; then
  paso "Falló: limpio lo generado y lo reintento una vez"
  ./scripts/limpiar.sh
  rm -rf ~/Library/Developer/Xcode/DerivedData/ModuleCache.noindex 2>/dev/null
  compilar || fallo "Sigue fallando. Pásame los errores de arriba (el registro completo está en build/xcodebuild.log)."
fi

if [ "$QUE" = "abrir" ]; then
  paso "Abriendo Mi Jornada"
  pkill -x MiJornada 2>/dev/null || true
  open "build/mac/Build/Products/Debug/MiJornada.app"
fi
printf '\nListo.\n'
