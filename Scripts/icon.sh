#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
icons=.build/Relay.iconset
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Branding/Relay.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -z "$((2*size))" "$((2*size))" Branding/Relay.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o .build/Relay.icns
