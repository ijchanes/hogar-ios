#!/bin/bash
# Compila e instala la app desde el LXC claude, por SSH al Mac Studio (2026-10-22).
#
#   ./mac.sh preparar      instala Homebrew/XcodeGen si faltan y verifica Xcode
#   ./mac.sh compilar      sincroniza, genera el proyecto y compila para el simulador (revisa errores)
#   ./mac.sh iphone        compila firmado e instala en el iPhone conectado (cable o misma red, ya emparejado en Xcode)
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
      -derivedDataPath build -quiet build 2>&1 | grep -E 'error:|warning: unre|BUILD' | head -60; echo FIN \${PIPESTATUS[0]}"
    ;;
  iphone)
    sincronizar
    ssh "$MAC" "cd $DIR && xcodebuild -project Hogar.xcodeproj -scheme Hogar -destination 'generic/platform=iOS' \
      -derivedDataPath build -allowProvisioningUpdates -quiet build 2>&1 | grep -E 'error:|BUILD' | head -40 &&
      ID=\$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && /connected|available/ {print \$3; exit}') &&
      xcrun devicectl device install app --device \"\$ID\" build/Build/Products/Debug-iphoneos/Hogar.app"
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
