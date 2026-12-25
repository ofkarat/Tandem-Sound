#!/bin/bash
# Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.
#
# Builds the installer "Tandem-Sound-<version>.dmg" next to the repository. One command, no windows, no permissions.
# The older installers of Tandem Sound there go to the Trash.
#
#   Scripts/make-dmg.sh            build the app and the disk image
#   Scripts/make-dmg.sh --layout   also lay the window out again in Finder and save the result to Design/DMG/DS_Store
#                                  (done by itself the first time; macOS may ask whether Terminal may control Finder)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
VERSION="$(cat VERSION)"
VOLUME="Tandem Sound"
FOLDER="$(cd .. && pwd)"
DMG="$FOLDER/Tandem-Sound-$VERSION.dmg"
WORK="$ROOT/build/dmg"
STAGE="$WORK/stage"
# Finder writes the path of the disk image down in the layout it saves, so the image is made in a place that tells nothing.
TEMP="$(mktemp -d /private/tmp/tandem-sound.XXXXXX)"
RW="$TEMP/rw.dmg"
trap 'rm -rf "$TEMP"' EXIT
DESIGN="$ROOT/Design/DMG"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

LAYOUT="${1:-}"
[ -f "$DESIGN/DS_Store" ] || LAYOUT="--layout"

"$ROOT/Scripts/build.sh" --no-install

echo "==> Preparing the disk image"
rm -rf "$WORK"
mkdir -p "$STAGE/.background"
ditto "$ROOT/build/Tandem Sound.app" "$STAGE/Tandem Sound.app"
ln -s /Applications "$STAGE/Applications"
cp "$DESIGN/background.tiff" "$STAGE/.background/background.tiff"
[ -f "$DESIGN/DS_Store" ] && cp "$DESIGN/DS_Store" "$STAGE/.DS_Store"

hdiutil create -quiet -srcfolder "$STAGE" -volname "$VOLUME" -fs HFS+ -format UDRW -ov "$RW"

if [ "$LAYOUT" = "--layout" ]; then
  echo "==> Laying the window out in Finder"
  [ -e "/Volumes/$VOLUME" ] && { echo "eject the disk \"$VOLUME\" first"; exit 1; }
  hdiutil attach -quiet -noautoopen "$RW"
  osascript <<EOF
tell application "Finder"
  tell disk "$VOLUME"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set pathbar visible of w to false
    set bounds of w to {200, 140, 860, 602}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 128
    set text size of o to 13
    set shows item info of o to false
    set shows icon preview of o to false
    set background picture of o to file ".background:background.tiff"
    set position of item "Tandem Sound.app" of w to {170, 188}
    set position of item "Applications" of w to {490, 188}
    update without registering applications
    delay 2
    close
  end tell
end tell
EOF
  for _ in $(seq 1 40); do [ -s "/Volumes/$VOLUME/.DS_Store" ] && break; sleep 0.5; done
  sleep 2
  cp "/Volumes/$VOLUME/.DS_Store" "$DESIGN/DS_Store"
  hdiutil detach -quiet "/Volumes/$VOLUME" || { sleep 3; hdiutil detach -quiet "/Volumes/$VOLUME"; }
fi

# The volume icon is a mark on the mounted image; no window is opened.
MOUNT="$WORK/mount"
mkdir -p "$MOUNT"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$MOUNT" "$RW"
[ -f "$DESIGN/DS_Store" ] && cp "$DESIGN/DS_Store" "$MOUNT/.DS_Store"   # Finder may have written over it
cp "$ROOT/Resources/AppIcon.icns" "$MOUNT/.VolumeIcon.icns"   # hdiutil does not copy it from the folder
SetFile -a C "$MOUNT"
SetFile -a V "$MOUNT/.VolumeIcon.icns"
rm -rf "$MOUNT/.fseventsd" "$MOUNT/.Trashes"
sync
hdiutil detach -quiet "$MOUNT" || { sleep 3; hdiutil detach -quiet "$MOUNT"; }

NEW="$TEMP/Tandem-Sound-$VERSION.dmg"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$NEW"
"$ROOT/Scripts/signing.sh" sign "$NEW" com.ofkarat.tandemsound.installer 2>/dev/null || codesign --force --sign - "$NEW"

# The icon of the .dmg file itself
cat > "$WORK/icon.swift" <<'EOF'
import AppKit
let a = CommandLine.arguments
exit(NSWorkspace.shared.setIcon(NSImage(contentsOfFile: a[1])!, forFile: a[2]) ? 0 : 1)
EOF
xcrun swiftc -O "$WORK/icon.swift" -o "$WORK/icon"
"$WORK/icon" "$ROOT/Resources/AppIcon.icns" "$NEW"
hdiutil verify -quiet "$NEW"

# Only a finished image takes the place of the older ones.
for OLD in "$FOLDER"/Tandem[-\ ]Sound[-\ ]*.dmg; do
  if [ -e "$OLD" ]; then /usr/bin/trash "$OLD"; fi
done
mv "$NEW" "$DMG"

"$LSREGISTER" -u "$ROOT/build/Tandem Sound.app" >/dev/null 2>&1 || true
rm -rf "$ROOT/build"
echo "==> Done: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
