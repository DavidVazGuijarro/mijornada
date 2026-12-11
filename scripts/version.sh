#!/bin/bash
# Cambia la versión y/o el número de compilación. Uso, desde la raíz del repositorio:
#   ./scripts/version.sh              muestra la actual
#   ./scripts/version.sh 1.0.1        cambia la versión (MARKETING_VERSION)
#   ./scripts/version.sh 1.0.1 7      cambia la versión y el número de compilación
set -euo pipefail
cd "$(dirname "$0")/.."
P="MiJornada.xcodeproj/project.pbxproj"
if [ $# -eq 0 ]; then
  echo "Versión: $(grep -m1 'MARKETING_VERSION' "$P" | sed 's/[^0-9.]//g')  Compilación: $(grep -m1 'CURRENT_PROJECT_VERSION' "$P" | sed 's/[^0-9]//g')"
  exit 0
fi
sed -i.bak -E "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $1;/" "$P"
[ $# -ge 2 ] && sed -i.bak -E "s/CURRENT_PROJECT_VERSION = [^;]+;/CURRENT_PROJECT_VERSION = $2;/" "$P"
rm -f "$P.bak"
echo "Versión: $1${2:+  Compilación: $2}"
