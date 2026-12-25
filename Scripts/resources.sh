#!/bin/bash
# Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.
# Puts everything the app needs besides its code into <Contents>: Info.plist, icons, signs, texts, news and the license.
# Used by build.sh and test.sh.
#
#   resources.sh <Contents folder>
set -euo pipefail
CONTENTS="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RESOURCES="$CONTENTS/Resources"
VERSION="$(cat "$ROOT/VERSION")"
# 2.1 is 20100: a later version always has a larger number.
IFS=. read -r MAJOR MINOR PATCH <<< "$VERSION"
BUILD_NUMBER=$((MAJOR * 10000 + ${MINOR:-0} * 100 + ${PATCH:-0}))

mkdir -p "$RESOURCES/Icons" "$RESOURCES/ThirdParty"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" "$ROOT/Resources/Info.plist" > "$CONTENTS/Info.plist"
plutil -lint "$CONTENTS/Info.plist" >/dev/null
printf 'APPL????' > "$CONTENTS/PkgInfo"
cp "$ROOT/Resources/AppIcon.icns" "$ROOT/Resources/News.json" "$ROOT/LICENSE.md" "$RESOURCES/"
cp "$ROOT"/Resources/Icons/*.png "$RESOURCES/Icons/"
cp "$ROOT"/Resources/ThirdParty/*.svg "$RESOURCES/ThirdParty/"
for table in Localizable Journal InfoPlist; do
  python3 "$ROOT/Scripts/xcstrings_to_strings.py" "$ROOT/Resources/$table.xcstrings" "$RESOURCES" "$table"
done
for file in "$RESOURCES"/*.lproj/*.strings; do plutil -convert binary1 "$file"; done
