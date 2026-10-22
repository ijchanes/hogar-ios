#!/bin/bash
# Compila e instala la app desde el LXC claude, por SSH al Mac Studio (2026-10-22).
#
#   ./mac.sh preparar      instala Homebrew/XcodeGen si faltan y verifica Xcode
#   ./mac.sh compilar      sincroniza, genera el proyecto y compila para el simulador (revisa errores)
#   ./mac.sh iphone        compila firmado e instala en el iPhone conectado (cable o misma red, ya emparejado en Xcode)
#   ./mac.sh simulador     abre la app en el simulador con el token del LXC y trae una captura
#   ./mac.sh testflight    archiva y sube a TestFlight (requiere la clave de App Store Connect en el Mac)
set -euo pipefail
MAC=${MAC:-ijchanes@10.10.21.163}
# Xcode sin `xcode-select -s` (pediría sudo): cada comando remoto lo toma de DEVELOPER_DIR
X='export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer;'
ssh() { command ssh "$1" "$X ${*:2}"; }
DIR='~/Developer/hogar-ios'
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
    python3 -c 'import sys; sys.path.insert(0, "/mnt/nas/stacks/ha_automations"); from sismo import ha_creds; print(ha_creds(sys.argv[1])[1], end="")' "${2:-haos-bunker}" \
      | command ssh "$MAC" "ESPERA=${ESPERA:-10} TAB=${TAB:-inicio} PIEZA=${PIEZA:-} ~/Developer/hogar-ios/sim.sh"
    command scp -q "$MAC:Developer/hogar-ios/build/captura.png" "${3:-captura.png}"
    ;;
  testflight)
    sincronizar
    ssh "$MAC" "cd $DIR && xcodebuild -project Hogar.xcodeproj -scheme Hogar -destination 'generic/platform=iOS' \
      -archivePath build/Hogar.xcarchive -allowProvisioningUpdates archive -quiet &&
      xcodebuild -exportArchive -archivePath build/Hogar.xcarchive -exportOptionsPlist ExportOptions.plist \
      -exportPath build/export -allowProvisioningUpdates"
    ;;
  *) echo "uso: $0 preparar|compilar|iphone|testflight"; exit 2 ;;
esac
