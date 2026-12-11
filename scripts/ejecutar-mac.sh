#!/bin/bash
# Compila Mi Jornada para el Mac y la abre. Uso, desde la raíz del repositorio:  ./scripts/ejecutar-mac.sh
# En Ajustes > Simulación (solo en Debug) están los botones para probar la base, las paradas y los widgets sin salir a la calle.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/compilar.sh mac
APP="build/mac/Build/Products/Debug/MiJornada.app"
pkill -x MiJornada 2>/dev/null || true
open "$APP"
