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
  ssh "$MAC" "mkdir -p $DIR"
  rsync -a --delete --exclude .git --exclude '*.xcodeproj' --exclude build "$AQUI/" "$MAC:Developer/hogar-ios/"
  ssh "$MAC" "cd $DIR && /opt/homebrew/bin/xcodegen generate --quiet"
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
      | command ssh "$MAC" "ESPERA=${ESPERA:-10} TAB=${TAB:-inicio} PIEZA=${PIEZA:-} VISTA=${VISTA:-} DETALLE=${DETALLE:-} CAJON=${CAJON:-} FILTRO=\"${FILTRO:-}\" DET=\"${DET:-}\" HOJA=${HOJA:-} FONDO=${FONDO:-} PERS=${PERS:-} BLOQUE=${BLOQUE:-} ABAJO=${ABAJO:-} SUBTAB=${SUBTAB:-} PLEGABLE=${PLEGABLE:-} MENU=${MENU:-} MAS=${MAS:-} CIELO=${CIELO:-} VISTAS=${VISTAS:-} RESUMEN=${RESUMEN:-} FICHA=${FICHA:-} TILE=${TILE:-} FAMILIA=${FAMILIA:-} AUTO=${AUTO:-} EQUIPO=${EQUIPO:-} WIDGETS=${WIDGETS:-} NOCHE=${NOCHE:-} ELEV=${ELEV:-} RESPALDO=${RESPALDO:-} APARIENCIA=${APARIENCIA:-light} DISPOSITIVO=${DISPOSITIVO:-} ARGS=\"${ARGS:-}\" SITIO=${SITIO:-terralta} ~/Developer/hogar-ios/sim.sh"
    command scp -q "$MAC:Developer/hogar-ios/build/captura.png" "${3:-captura.png}"
    ;;
  qa)          # mac.sh qa [sitio] [Clase/test]: QA funcional XCUITest en el simulador (toca como una persona); capturas en build/qa/
    sincronizar
    S=${2:-terralta}; M=$([ "$S" = marbella ] && echo haos-marbella || echo haos-bunker)
    python3 -c 'import sys; sys.path.insert(0, "/mnt/nas/stacks/ha_automations"); from sismo import ha_creds; print(ha_creds(sys.argv[1])[1])' "$M" \
      | command ssh "$MAC" "T=\$(head -1); cd $DIR && rm -rf build/qa && mkdir -p build/qa && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer &&
        D=\$(xcrun simctl list devices available | grep -E 'iPhone [0-9]+ Pro \\(' | tail -1 | grep -oE '[0-9A-F-]{36}') &&
        TEST_RUNNER_HOGAR_LLAT=\$T TEST_RUNNER_HOGAR_SITIO=$S TEST_RUNNER_HOGAR_QA_DIR=\$PWD/build/qa TEST_RUNNER_HOGAR_SECCIONES=${HOGAR_SECCIONES:-} TEST_RUNNER_HOGAR_ESPERA=${HOGAR_ESPERA:-7} \
        xcodebuild test -project Hogar.xcodeproj -scheme Hogar -destination id=\$D -derivedDataPath build ${3:+-only-testing:HogarUITests/$3} 2>&1 \
        | grep -E 'error:|failed|passed|XCTAssert|Test Case|TEST (SUCCEEDED|FAILED)' | tail -40"
    mkdir -p qa && command scp -q "$MAC:Developer/hogar-ios/build/qa/*.png" qa/ 2>/dev/null; ls qa | tail -20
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
  *) echo "uso: $0 preparar|compilar|iphone|testflight"; exit 2 ;;
esac
