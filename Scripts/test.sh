#!/bin/bash
# Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.
# Builds and runs the automatic tests. No sound is played, no headphones and no settings of this Mac are touched.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
OUT="$ROOT/build/tests"
rm -rf "$OUT"
mkdir -p "$OUT/Contents"
"$ROOT/Scripts/resources.sh" "$OUT/Contents"
SOURCES=()
while IFS= read -r -d '' f; do SOURCES+=("$f"); done < <(find "$ROOT/Sources/TandemSound" "$ROOT/Tests" -name '*.swift' -print0 | sort -z)
echo "==> Building the tests"
xcrun clang -c -O1 -Wall -Wextra -Wno-unused-parameter -target "$(uname -m)-apple-macos14.2" -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
  -I "$ROOT/Sources/TandemDSP/include" "$ROOT/Sources/TandemDSP/TandemDSP.c" -o "$OUT/TandemDSP.o"
xcrun swiftc -Onone -swift-version 5 -D TANDEMSOUND_TESTS -target "$(uname -m)-apple-macos14.2" \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" -module-name TandemSoundTests -I "$ROOT/Sources/TandemDSP/include" "$OUT/TandemDSP.o" -framework Accelerate "${SOURCES[@]}" -o "$OUT/tests"
echo "==> Running"
STATUS=0
"$OUT/tests" "$OUT/Contents/Resources" "$ROOT" || STATUS=$?
# macOS leaves empty settings files behind, a moment later.
sleep 2
rm -f "$HOME/Library/Preferences/com.ofkarat.tandemsound.tests."*.plist
exit $STATUS
