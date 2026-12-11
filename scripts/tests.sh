#!/bin/bash
# Ejecuta las pruebas automáticas. Uso, desde la raíz del repositorio:  ./scripts/tests.sh
# Las pruebas están en MiJornadaTests/. Antes hay que añadirlas a un target en Xcode:
#   File > New > Target > Unit Testing Bundle (nombre MiJornadaTests) y arrastrar esos archivos.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! grep -q "MiJornadaTests" MiJornada.xcodeproj/project.pbxproj; then
  echo "Todavía no hay un target de pruebas. En Xcode: File > New > Target > Unit Testing Bundle (MiJornadaTests)"
  echo "y arrastra los archivos de MiJornadaTests/ al target."
  exit 1
fi
mkdir -p build
xcodebuild test -project MiJornada.xcodeproj -scheme MiJornada -destination 'platform=macOS' \
  -derivedDataPath build/tests 2>&1 | tee build/tests.log | grep -E "Test Case|error:|TEST SUCCEEDED|TEST FAILED|Executed" || true
grep -q "TEST SUCCEEDED" build/tests.log && echo "Pruebas correctas." || { echo "Hay pruebas que fallan (registro: build/tests.log)"; exit 1; }
