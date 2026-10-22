#!/bin/bash
# Se corre UNA VEZ en la Terminal del Mac (no por SSH): crea un llavero propio de compilación con una copia del
# certificado de firma, para que `mac.sh iphone` pueda firmar por SSH (el llavero de sesión no se puede abrir por SSH:
# errSecInternalComponent). La clave del llavero nuevo es aleatoria y queda solo en ~/.config/hogar-build/clave (600).
# macOS pedirá tu contraseña o permiso para exportar el certificado: eso pasa en tu pantalla, no viaja a ningún lado.
set -euo pipefail
LL=~/Library/Keychains/hogar-build.keychain-db
CFG=~/.config/hogar-build
mkdir -p "$CFG" && chmod 700 "$CFG"
[ -f "$CFG/clave" ] || { openssl rand -hex 24 > "$CFG/clave"; chmod 600 "$CFG/clave"; }
CL=$(cat "$CFG/clave")
[ -f "$LL" ] || security create-keychain -p "$CL" "$LL"
security set-keychain-settings "$LL"                      # sin bloqueo automático
security unlock-keychain -p "$CL" "$LL"

TMP=$(mktemp -d); TP=$(openssl rand -hex 16)
echo "→ Exportando el certificado «Apple Development» (macOS puede pedir tu contraseña)…"
security export -k ~/Library/Keychains/login.keychain-db -t identities -f pkcs12 -P "$TP" -o "$TMP/id.p12"
security import "$TMP/id.p12" -k "$LL" -P "$TP" -T /usr/bin/codesign -T /usr/bin/security
rm -rf "$TMP"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$CL" "$LL" >/dev/null
# agregar a la lista de búsqueda (sin quitar los demás)
security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$LL"
echo "✓ Listo: $(security find-identity -v -p codesigning "$LL" | tail -1)"
