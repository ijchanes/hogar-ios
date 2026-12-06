#!/bin/bash
# Corre EN EL MAC (lo llama `mac.sh simulador`): instala la compilación de depuración en un simulador de iPhone, la abre
# con el token de HA que llega por stdin (variable HOGAR_LLAT, solo DEBUG) y guarda una captura en build/captura.png.
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd ~/Developer/hogar-ios
T=$(head -1)   # token del sitio (solo capturas; no queda en disco)
: > build/consola.txt   # consola limpia por corrida
D=$(xcrun simctl list devices available -j | DISPOSITIVO="${DISPOSITIVO:-}" python3 -c '
import json, os, sys
d = json.load(sys.stdin)["devices"]
if os.environ["DISPOSITIVO"] == "ipad":   # modo pared: iPad Air 13" = 1366 × 1024 pt, como el iPad Pro 12,9" de la pared
    print([x for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPad Air 13")][-1]["udid"]); sys.exit()
xs = [x for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPhone") and "Pro" in x["name"] and "Max" not in x["name"]]
xs = xs or [x for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPhone")]
print(xs[-1]["udid"])')
xcrun simctl boot "$D" 2>/dev/null || true
xcrun simctl bootstatus "$D" -b >/dev/null
xcrun simctl ui "$D" appearance "${APARIENCIA:-light}"   # dark|light (capturas en modo oscuro)
xcrun simctl install "$D" build/Build/Products/Debug-iphonesimulator/Hogar.app
xcrun simctl privacy "$D" grant user-notifications cl.terralta.hogar 2>/dev/null || true
xcrun simctl privacy "$D" grant location cl.terralta.hogar 2>/dev/null || true
xcrun simctl terminate "$D" cl.terralta.hogar 2>/dev/null || true
SIMCTL_CHILD_HOGAR_LLAT="$T" SIMCTL_CHILD_HOGAR_TAB="${TAB:-inicio}" SIMCTL_CHILD_HOGAR_PIEZA="${PIEZA:-}" SIMCTL_CHILD_HOGAR_VISTA="${VISTA:-}" SIMCTL_CHILD_HOGAR_DETALLE="${DETALLE:-}" SIMCTL_CHILD_HOGAR_CAJON="${CAJON:-}" SIMCTL_CHILD_HOGAR_FILTRO="${FILTRO:-}" SIMCTL_CHILD_HOGAR_DET="${DET:-}" SIMCTL_CHILD_HOGAR_HOJA="${HOJA:-}" SIMCTL_CHILD_HOGAR_FONDO="${FONDO:-}" SIMCTL_CHILD_HOGAR_PERSONALIZAR="${PERS:-}" SIMCTL_CHILD_HOGAR_BLOQUE="${BLOQUE:-}" SIMCTL_CHILD_HOGAR_ABAJO="${ABAJO:-}" SIMCTL_CHILD_HOGAR_SUBTAB="${SUBTAB:-}" SIMCTL_CHILD_HOGAR_PLEGABLE="${PLEGABLE:-}" SIMCTL_CHILD_HOGAR_MENU="${MENU:-}" SIMCTL_CHILD_HOGAR_MAS="${MAS:-}" SIMCTL_CHILD_HOGAR_CIELO="${CIELO:-}" SIMCTL_CHILD_HOGAR_VISTAS="${VISTAS:-}" SIMCTL_CHILD_HOGAR_MANIFIESTO="${MANIFIESTO:-}" SIMCTL_CHILD_HOGAR_RESUMEN="${RESUMEN:-}" SIMCTL_CHILD_HOGAR_FICHA="${FICHA:-}" SIMCTL_CHILD_HOGAR_TILE="${TILE:-}" SIMCTL_CHILD_HOGAR_FAMILIA="${FAMILIA:-}" SIMCTL_CHILD_HOGAR_AUTO="${AUTO:-}" SIMCTL_CHILD_HOGAR_EQUIPO="${EQUIPO:-}" SIMCTL_CHILD_HOGAR_WIDGETS="${WIDGETS:-}" SIMCTL_CHILD_HOGAR_NOCHE="${NOCHE:-}" SIMCTL_CHILD_HOGAR_ELEVACION="${ELEV:-}" SIMCTL_CHILD_HOGAR_RESPALDO="${RESPALDO:-}" SIMCTL_CHILD_HOGAR_CAPA="${CAPA:-}" xcrun simctl launch --stdout="$PWD/build/consola.txt" --stderr="$PWD/build/consola.txt" "$D" cl.terralta.hogar -sitio "${SITIO:-terralta}" ${ARGS:-} >/dev/null
sleep "${ESPERA:-10}"
xcrun simctl io "$D" screenshot build/captura.png >/dev/null 2>&1
echo "$D"
