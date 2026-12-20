#!/bin/bash
# Builds "build/Flurakio PDF.app" (Apple Silicon + Intel) from the source code.
# Needs: Xcode (free in the Mac App Store). No other downloads.
set -euo pipefail
cd "$(dirname "$0")/.."

# SwiftUI needs the full Xcode, the Command Line Tools alone are not enough.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

echo "Übersetze Flurakio PDF ..."
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

APP="build/Flurakio PDF.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/FlurakioPDF"      "$APP/Contents/MacOS/FlurakioPDF"
cp Resources/Info.plist        "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns      "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"

# Ad-hoc signature ("-"): required on Apple Silicon. No paid Apple Developer account involved,
# therefore macOS asks once before the first start (see README, "Erster Start").
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "Fertig: $APP (Version $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist))"
