#!/usr/bin/env bash
# Build the menu-bar app with the Command Line Tools (Xcode.app is not required).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/app/FortiClientSplitTunnel"
APP="$ROOT/build/FortiClientSplitTunnel.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun swiftc \
  -sdk "$SDK" \
  -target arm64-apple-macosx14.0 \
  -swift-version 5 \
  -parse-as-library \
  -module-name FortiClientSplitTunnel \
  -framework AppKit \
  -framework SwiftUI \
  -framework ServiceManagement \
  -o "$APP/Contents/MacOS/FortiClientSplitTunnel" \
  "$SRC"/*.swift

sed "s|__REPO_ROOT__|$ROOT|g" "$SRC/Info.plist" > "$APP/Contents/Info.plist"
cp "$ROOT/scripts/forticlient-split-tunnel.sh" "$ROOT/scripts/vpn-diagnose.sh" "$APP/Contents/Resources/"
chmod +x "$APP/Contents/Resources/"*.sh \
  "$ROOT/scripts/forticlient-split-tunnel.sh" \
  "$ROOT/scripts/vpn-diagnose.sh" \
  "$ROOT/scripts/build-app.sh"

codesign --force --sign - "$APP"
echo "Built $APP"
