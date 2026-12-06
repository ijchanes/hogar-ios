#!/bin/bash
# Compila e instala la app desde el LXC claude, por SSH al Mac Studio (2026-10-22).
#
#   ./mac.sh preparar      instala Homebrew/XcodeGen si faltan y verifica Xcode
#   ./mac.sh compilar      sincroniza, genera el proyecto y compila para el simulador (revisa errores)
#   ./mac.sh iphone        compila firmado e instala en el iPhone conectado (cable o misma red, ya emparejado en Xcode)
#   ./mac.sh simulador     abre la app en el simulador con el token del LXC y trae una captura
#   ./mac.sh testflight    archiva y sube a TestFlight (app «Nutella» en App Store Connect, clave de API en el Mac)
#   ./mac.sh estado        estado del procesamiento de Apple de las últimas cargas (errores como 90626)
set -euo pipefail
MAC=${MAC:-ijchanes@10.10.21.163}
# Xcode sin `xcode-select -s` (pediría sudo): cada comando remoto lo toma de DEVELOPER_DIR
X='export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer;'
ssh() { command ssh "$1" "$X ${*:2}"; }
DIR='~/Developer/hogar-ios'
# clave de API de App Store Connect (de equipo, acceso Administrador: la firma en la nube lo exige; el .p8 vive solo en el Mac, ~/.config/hogar-build)
ASC_KEY=34D7M8KL8N
ASC_ISSUER=69a6de88-87b9-47e3-e053-5b8c7c11a4d1
AQUI=$(cd "$(dirname "$0")" && pwd)

sincronizar() {
  [ -n "${SIN_SYNC:-}" ] && return   # publicar: el QA anidado no regenera el proyecto mientras se archiva
  ssh "$MAC" "mkdir -p $DIR"
  rsync -a --delete --exclude .git --exclude '*.xcodeproj' --exclude build "$AQUI/" "$MAC:Developer/hogar-ios/"
  ssh "$MAC" "cd $DIR && /opt/homebrew/bin/xcodegen generate --quiet"
}

# pantallas que tocó el cambio desde la última publicación (.ultimo-publicado) → tokens del QA rápido; siempre el Inicio
pantallas_cambiadas() {
  local base; base=$(cat "$AQUI/.ultimo-publicado" 2>/dev/null || git -C "$AQUI" rev-parse HEAD~1)
  { git -C "$AQUI" diff --name-only "$base" -- Hogar; git -C "$AQUI" status --porcelain -- Hogar | awk '{print $2}'; } | sort -u | python3 -c '
import sys, re
M = [(r"Energia|Consumos|Lapso", ["energia"]), (r"Respaldo|Flujo", ["energia+DET=respaldo:flujo", "energia+DET=respaldo:uso", "energia+DET=respaldo:equipo"]), (r"Iluminacion", ["energia+FILTRO=cat:iluminacion"]),
     (r"Auto|Cargador|Viaje|Wallbox", ["auto"]), (r"Clima|Humedad|Aire", ["clima"]), (r"Homelab|Docker|Noc|Siem", ["homelab"]),
     (r"Gestion", ["gestion-servidor"]), (r"Habitacion|Pieza|Tile", ["habitaciones"]), (r"Luces", ["luces"]),
     (r"Seguridad|Alarma", ["seguridad"]), (r"Camara", ["camaras"]), (r"Musica|Parlante", ["musica"]),
     (r"Actividad", ["actividad"]), (r"Bateria", ["baterias"]), (r"Dispositivo", ["dispositivos"])]
out = ["inicio"]
for f in sys.stdin.read().split():
    for rx, t in M:
        if re.search(rx, f): out += [x for x in t if x not in out]
print(",".join(out))'
}

# simuladores apagados 15 min después del último simulador/qa (2026-12-04): encendidos ocupaban ~10 GB de RAM y el Mac
# entraba en swap, lo que frenaba al Ollama de la «GPU de la casa». Cada llamada reprograma el apagado (pid en /tmp del Mac)
apagar_simuladores_luego() {
  ssh "$MAC" "kill \$(cat /tmp/hogar-apagar-sims.pid 2>/dev/null) 2>/dev/null;
    nohup sh -c 'sleep 900; xcrun simctl shutdown all' >/dev/null 2>&1 & echo \$! > /tmp/hogar-apagar-sims.pid" || true
}

case "${1:-compilar}" in
  preparar)
    ssh "$MAC" 'xcode-select -p && xcodebuild -version; test -x /opt/homebrew/bin/brew || echo "FALTA Homebrew"; /opt/homebrew/bin/brew list xcodegen >/dev/null 2>&1 || /opt/homebrew/bin/brew install xcodegen'
    ;;
  compilar)
    sincronizar
    ssh "$MAC" "cd $DIR && xcodebuild -project Hogar.xcodeproj -scheme Hogar -destination 'generic/platform=iOS Simulator' \
      -derivedDataPath build build 2>&1 | grep -E 'error:|warning: |BUILD (SUCCEEDED|FAILED)' | sort -u | head -60"
    ;;
  simulador)   # mac.sh simulador [mcp] [captura.png]: abre la app en el simulador con el token de HA del LXC (sin imprimirlo)
    sincronizar
    python3 -c 'import sys; sys.path.insert(0, "/mnt/nas/stacks/ha_automations"); from sismo import ha_creds; print(ha_creds(sys.argv[1])[1])' "${2:-haos-bunker}" \
      | command ssh "$MAC" "ESPERA=${ESPERA:-10} TAB=${TAB:-inicio} PIEZA=${PIEZA:-} VISTA=${VISTA:-} DETALLE=${DETALLE:-} CAJON=${CAJON:-} FILTRO=\"${FILTRO:-}\" DET=\"${DET:-}\" HOJA=${HOJA:-} FONDO=${FONDO:-} PERS=${PERS:-} BLOQUE=${BLOQUE:-} ABAJO=${ABAJO:-} SUBTAB=${SUBTAB:-} PLEGABLE=${PLEGABLE:-} MENU=${MENU:-} MAS=${MAS:-} CIELO=${CIELO:-} VISTAS=${VISTAS:-} MANIFIESTO=${MANIFIESTO:-} RESUMEN=${RESUMEN:-} FICHA=${FICHA:-} TILE=${TILE:-} FAMILIA=${FAMILIA:-} AUTO=${AUTO:-} EQUIPO=${EQUIPO:-} WIDGETS=${WIDGETS:-} NOCHE=${NOCHE:-} ELEV=${ELEV:-} RESPALDO=${RESPALDO:-} CAPA=${CAPA:-} APARIENCIA=${APARIENCIA:-light} DISPOSITIVO=${DISPOSITIVO:-} ARGS=\"${ARGS:-}\" SITIO=${SITIO:-terralta} ~/Developer/hogar-ios/sim.sh"
    command scp -q "$MAC:Developer/hogar-ios/build/captura.png" "${3:-captura.png}"
    apagar_simuladores_luego
    ;;
  qa)          # mac.sh qa [sitio] [Clase/test]: QA funcional XCUITest en el simulador (toca como una persona); capturas en build/qa/
    sincronizar
    S=${2:-terralta}; M=$([ "$S" = marbella ] && echo haos-marbella || echo haos-bunker)
    python3 -c 'import sys; sys.path.insert(0, "/mnt/nas/stacks/ha_automations"); from sismo import ha_creds; print(ha_creds(sys.argv[1])[1])' "$M" \
      | command ssh "$MAC" "T=\$(head -1); cd $DIR && rm -rf build/qa && mkdir -p build/qa && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer &&
        D=\$(xcrun simctl list devices available | grep -E 'iPhone [0-9]+ Pro \\(' | tail -1 | grep -oE '[0-9A-F-]{36}') &&
        TEST_RUNNER_HOGAR_LLAT=\$T TEST_RUNNER_HOGAR_SITIO=$S TEST_RUNNER_HOGAR_QA_DIR=\$PWD/build/qa TEST_RUNNER_HOGAR_SECCIONES=${HOGAR_SECCIONES:-} TEST_RUNNER_HOGAR_ESPERA=${HOGAR_ESPERA:-} \
        xcodebuild test -project Hogar.xcodeproj -scheme Hogar -destination id=\$D -derivedDataPath build ${3:+-only-testing:HogarUITests/$3} \
          ${QA_SIMULADORES:+-parallel-testing-enabled YES -parallel-testing-worker-count $QA_SIMULADORES} 2>&1 \
        | grep -E 'error:|failed|passed|XCTAssert|Test Case|TEST (SUCCEEDED|FAILED)' | tail -40"
    mkdir -p qa && command scp -q "$MAC:Developer/hogar-ios/build/qa/*.png" qa/ 2>/dev/null; ls qa | tail -20
    apagar_simuladores_luego
    ;;
  iphone)      # compila firmado (Debug) e instala en el iPhone físico conectado (cable o misma red, emparejado en Xcode)
    sincronizar
    # llavero de compilación (llavero-build.sh, una vez en el Mac): por SSH el llavero de sesión no se puede abrir
    ssh "$MAC" "cd $DIR && security unlock-keychain -p \$(cat ~/.config/hogar-build/clave) ~/Library/Keychains/hogar-build.keychain-db &&
      xcodebuild -project Hogar.xcodeproj -scheme Hogar -destination 'generic/platform=iOS' \
      OTHER_CODE_SIGN_FLAGS='--keychain \$HOME/Library/Keychains/hogar-build.keychain-db' \
      -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration build 2>&1 \
      | grep -E 'error:|BUILD (SUCCEEDED|FAILED)' | sort -u | head -40"
    ssh "$MAC" "cd $DIR && ID=\$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /iPhone/ {for (i = 1; i <= NF; i++) if (\$i ~ /^[0-9A-F]{8}-[0-9A-F]{16}\$/) {print \$i; exit}}');
      test -n \"\$ID\" || { echo 'no hay iPhone conectado'; exit 1; };
      xcrun devicectl device install app --device \$ID build/Build/Products/Debug-iphoneos/Hogar.app 2>&1 | tail -3"
    ;;
  estado)   # el procesamiento de Apple puede fallar DESPUÉS de «Upload succeeded»: revisarlo tras cada testflight
    sincronizar
    command ssh "$MAC" "python3 $DIR/asc_estado.py ${2:-3}"
    ;;
  testflight)  # archiva y sube a TestFlight; build = fecha (siempre creciente); firma de distribución en la nube de Apple
    sincronizar
    # se arma aquí (bash): el zsh del Mac no separa en palabras una variable sin comillas
    AUTH="-allowProvisioningUpdates -authenticationKeyPath ~/.config/hogar-build/AuthKey_$ASC_KEY.p8 -authenticationKeyID $ASC_KEY -authenticationKeyIssuerID $ASC_ISSUER"
    ssh "$MAC" "cd $DIR && security unlock-keychain -p \$(cat ~/.config/hogar-build/clave) ~/Library/Keychains/hogar-build.keychain-db &&
      xcodebuild -project Hogar.xcodeproj -scheme Hogar -configuration Release -destination 'generic/platform=iOS' \
        OTHER_CODE_SIGN_FLAGS='--keychain \$HOME/Library/Keychains/hogar-build.keychain-db' CURRENT_PROJECT_VERSION=\$(date +%y%m%d%H%M) \
        -archivePath build/Hogar.xcarchive $AUTH archive 2>&1 | grep -E 'error:|ARCHIVE (SUCCEEDED|FAILED)' | sort -u | head -40 &&
      xcodebuild -exportArchive -archivePath build/Hogar.xcarchive -exportOptionsPlist ExportOptions.plist \
        -exportPath build/export $AUTH 2>&1 | grep -E 'error|Upload|EXPORT (SUCCEEDED|FAILED)|Progress' | tail -20"
    ;;
  qa-rapido)   # mac.sh qa-rapido [pantallas]: solo las pantallas que tocó el cambio (o las dadas: «inicio,energia+DET=energia:respaldo»),
               # en Terralta y Marbella, un simulador; capturas en qa/ (2026-12-02, «este tipo de cambios debiera tardar un par de minutos»)
    sincronizar
    P=${2:-$(pantallas_cambiadas)}; echo "QA rápido: $P"
    tok() { python3 -c 'import sys; sys.path.insert(0, "/mnt/nas/stacks/ha_automations"); from sismo import ha_creds; print(ha_creds(sys.argv[1])[1])' "$1"; }
    { tok haos-bunker; tok haos-marbella; } | command ssh "$MAC" "read T; read TM; cd $DIR && rm -rf build/qa && mkdir -p build/qa &&
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer &&
        D=\$(xcrun simctl list devices available | grep -E 'iPhone [0-9]+ Pro \\(' | tail -1 | grep -oE '[0-9A-F-]{36}') &&
        TEST_RUNNER_HOGAR_LLAT=\$T TEST_RUNNER_HOGAR_LLAT_MARBELLA=\$TM TEST_RUNNER_HOGAR_QA_DIR=\$PWD/build/qa TEST_RUNNER_HOGAR_RAPIDO='$P' TEST_RUNNER_HOGAR_ESPERA=${HOGAR_ESPERA:-} \
        xcodebuild test -project Hogar.xcodeproj -scheme Hogar -destination id=\$D -derivedDataPath build -only-testing:HogarUITests/RapidoQA 2>&1 \
        | grep -E 'error:|XCTAssert|Test Case .*(passed|failed)|TEST (SUCCEEDED|FAILED)' | tail -20"
    mkdir -p qa && rm -f qa/*.png && command scp -q "$MAC:Developer/hogar-ios/build/qa/*.png" qa/ 2>/dev/null; ls qa | tail -20
    apagar_simuladores_luego
    ;;
  publicar)    # mac.sh publicar [rapido|completo] [sitio|pantallas]: QA y archivo A LA VEZ; sube a TestFlight solo si el QA pasó.
               # rapido (por defecto, ~2–3 min): solo las pantallas del cambio en los dos sitios; completo: todas (versiones grandes)
    MODO=rapido; case "${2:-}" in rapido|completo) MODO=$2; shift ;; esac
    sincronizar
    AUTH="-allowProvisioningUpdates -authenticationKeyPath ~/.config/hogar-build/AuthKey_$ASC_KEY.p8 -authenticationKeyID $ASC_KEY -authenticationKeyIssuerID $ASC_ISSUER"
    # el archivo usa su propio DerivedData (build/archivo) para no pisarse con el del QA (build)
    ssh "$MAC" "cd $DIR && security unlock-keychain -p \$(cat ~/.config/hogar-build/clave) ~/Library/Keychains/hogar-build.keychain-db &&
      xcodebuild -project Hogar.xcodeproj -scheme Hogar -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/archivo \
        OTHER_CODE_SIGN_FLAGS='--keychain \$HOME/Library/Keychains/hogar-build.keychain-db' CURRENT_PROJECT_VERSION=\$(date +%y%m%d%H%M) \
        -archivePath build/Hogar.xcarchive $AUTH archive > build/archivo.log 2>&1; echo \$? > build/archivo.rc" &
    ARCH=$!
    T0=$(date +%s)
    if [ "$MODO" = completo ]; then QA=$(SIN_SYNC=1 "$0" qa "${2:-terralta}" 2>&1); else QA=$(SIN_SYNC=1 "$0" qa-rapido ${2:-} 2>&1); fi; echo "$QA" | grep -E "error:|failed|TEST (SUCCEEDED|FAILED)|Executed" | tail -15
    wait $ARCH
    echo "QA + archivo: $(( $(date +%s) - T0 )) s"
    echo "$QA" | grep -q "TEST SUCCEEDED\|All tests' passed" || { echo "QA FALLÓ: no se sube"; exit 1; }
    ssh "$MAC" "cd $DIR && test \"\$(cat build/archivo.rc)\" = 0" || { ssh "$MAC" "grep -E 'error:' $DIR/build/archivo.log | sort -u | head"; echo "ARCHIVO FALLÓ"; exit 1; }
    ssh "$MAC" "cd $DIR && xcodebuild -exportArchive -archivePath build/Hogar.xcarchive -exportOptionsPlist ExportOptions.plist \
        -exportPath build/export $AUTH 2>&1 | grep -E 'error|Upload|EXPORT (SUCCEEDED|FAILED)' | tail -8" | tee /dev/stderr | grep -q "EXPORT SUCCEEDED" \
      && git -C "$AQUI" rev-parse HEAD > "$AQUI/.ultimo-publicado"
    ;;
  *) echo "uso: $0 preparar|compilar|iphone|qa|publicar|testflight|estado"; exit 2 ;;
esac
