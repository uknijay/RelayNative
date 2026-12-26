#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app=.build/"Relay Native.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
Scripts/icon.sh
cp .build/Relay.icns Branding/Relay.png "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/RelayNative" "$app/Contents/MacOS/"
cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>RelayNative</string>
<key>CFBundleIdentifier</key><string>io.github.uknijay.relaynative</string>
<key>CFBundleIconFile</key><string>Relay.icns</string>
<key>CFBundleName</key><string>Relay Native</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSLocalNetworkUsageDescription</key><string>Find your Xbox on local Wi-Fi and Ethernet networks and measure its response time.</string>
</dict></plist>
PLIST
if [[ -n "${RELAY_CLIENT_ID:-}" ]]; then
    [[ "$RELAY_CLIENT_ID" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] || exit 2
    plutil -insert RelayClientID -string "$RELAY_CLIENT_ID" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
