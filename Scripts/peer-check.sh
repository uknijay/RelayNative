#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
bin=$(swift build --show-bin-path)
swiftc -swift-version 6 -I "$bin/Modules" "$bin"/RelayCore.build/*.swift.o Sources/RelayNative/MediaPeer.swift Scripts/PeerCheck.swift -o "$bin/PeerCheck"
"$bin/PeerCheck"
