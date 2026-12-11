#!/bin/bash
# Borra lo generado (build/ y DerivedData de este proyecto). Uso, desde la raíz del repositorio:  ./scripts/limpiar.sh
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build
rm -rf ~/Library/Developer/Xcode/DerivedData/MiJornada-*
echo "Limpio."
