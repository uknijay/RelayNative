#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dev=$(xcode-select -p)
frameworks="$dev/Library/Developer/Frameworks"
if [[ -d "$frameworks/Testing.framework" && -d "$dev/usr/lib/swift/host/plugins/testing" ]]; then
  swift test --disable-xctest -Xswiftc "-F$frameworks" -Xswiftc -plugin-path \
    -Xswiftc "$dev/usr/lib/swift/host/plugins/testing" -Xlinker "-F$frameworks" \
    -Xlinker -rpath -Xlinker "$frameworks"
else
  swift test --disable-xctest
fi
