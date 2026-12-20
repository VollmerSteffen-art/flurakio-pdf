#!/bin/bash
# Packs "build/Flurakio PDF.app" into build/Flurakio-PDF.dmg – the file people download.
# The name stays "Flurakio-PDF.dmg" for every version, so the website link never has to change.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -d "build/Flurakio PDF.app" ] || ./scripts/build_app.sh

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "build/Flurakio PDF.app" "$STAGE/"
ln -s /Applications "$STAGE/Programme"

rm -f build/Flurakio-PDF.dmg
hdiutil create -volname "Flurakio PDF" -srcfolder "$STAGE" -ov -format UDZO build/Flurakio-PDF.dmg >/dev/null

echo "Fertig: build/Flurakio-PDF.dmg"
shasum -a 256 build/Flurakio-PDF.dmg
