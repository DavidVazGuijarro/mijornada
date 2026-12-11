#!/bin/bash
# Mueve el iPhone del simulador por una ruta de ejemplo: sales de la base, conduces, paras y vuelves.
# Uso, desde la raíz del repositorio (con el simulador abierto y la app instalada):
#   ./scripts/ruta.sh                    usa simulacion/ruta-turno.gpx
#   ./scripts/ruta.sh otra-ruta.gpx      usa otro archivo GPX
#   PAUSA=60 ./scripts/ruta.sh           la parada dura 60 s en vez de 12 min (VELOCIDAD=20 son m/s)
# Primero: en la app, Ajustes > Fichaje automático > Bases y zonas > Usar mi ubicación actual.
# Para eso el simulador tiene que estar en el punto de partida; el script lo coloca allí y espera
# 20 s ("ESPERA=20") para que guardes la base. Después recorre la ruta y se queda en la base.
# Los puntos con nombre "parada" hacen que se pare ese tiempo. Para cortar:  xcrun simctl location booted clear
set -euo pipefail
cd "$(dirname "$0")/.."
GPX="${1:-simulacion/ruta-turno.gpx}"
[ -f "$GPX" ] || { echo "No encuentro $GPX"; exit 1; }
export VELOCIDAD="${VELOCIDAD:-20}" PAUSA="${PAUSA:-720}" ESPERA="${ESPERA:-20}"
python3 -I - "$GPX" <<'PY'
import os, re, subprocess, sys, time

text = open(sys.argv[1], encoding="utf-8").read()
points = []
for m in re.finditer(r'<(?:wpt|trkpt|rtept)\b[^>]*?lat="([-0-9.]+)"[^>]*?lon="([-0-9.]+)"[^>]*?(?:/>|>(.*?)</(?:wpt|trkpt|rtept)>)', text, re.S):
    name = re.search(r'<name>(.*?)</name>', m.group(3) or "")
    points.append((f"{m.group(1)},{m.group(2)}", name.group(1).strip().lower() if name else ""))
if not points:
    sys.exit("El GPX no tiene puntos.")

def sim(*args):
    subprocess.run(["xcrun", "simctl", "location", "booted", *args], check=True)

speed, pause, wait = os.environ["VELOCIDAD"], int(os.environ["PAUSA"]), int(os.environ["ESPERA"])
print(f"Colocando el simulador en el punto de partida ({points[0][0]}). Guarda la base en la app: tienes {wait} s.")
sim("set", points[0][0])
time.sleep(wait)

# Se parte la ruta en tramos: cada punto "parada" termina un tramo y espera.
segment = [points[0][0]]
for index, (coord, name) in enumerate(points[1:], start=1):
    segment.append(coord)
    if name == "parada" or index == len(points) - 1:
        if len(segment) > 1:
            print(f"Recorriendo {len(segment) - 1} tramos hacia {coord}...")
            sim("start", f"--speed={speed}", *segment)
            # tiempo aproximado del tramo para esperar a que llegue (distancia en grados -> metros)
            from math import hypot
            def metros(a, b):
                la, lo = map(float, a.split(",")); lb, lp = map(float, b.split(","))
                return hypot((lb - la) * 111_000, (lp - lo) * 83_000)
            total = sum(metros(segment[i], segment[i + 1]) for i in range(len(segment) - 1))
            time.sleep(total / float(speed) + 5)
        if name == "parada":
            print(f"Parada de {pause} s.")
            sim("set", coord)
            time.sleep(pause)
        segment = [coord]
print("Ruta terminada: el simulador se queda en el último punto.")
PY
