#!/bin/bash
# Baut PictureSort.app im Ordner ./build und startet sie auf Wunsch.
#   ./build-app.sh          → bauen
#   ./build-app.sh --open   → bauen und starten
set -euo pipefail
cd "$(dirname "$0")"

echo "▸ Kompiliere (Release) …"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/PictureSort.app"
echo "▸ Baue $APP …"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/PictureSort" "$APP/Contents/MacOS/PictureSort"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [ -f Resources/AppIcon.png ]; then
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET"
fi

echo "▸ Signiere (ad hoc) …"
# Erweiterte Attribute (Finder-Info, Quarantäne, iCloud) stören codesign
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"

echo "✓ Fertig: $(pwd)/$APP"
echo "  Tipp: nach /Programme ziehen:  cp -R \"$APP\" /Applications/"

if [ "${1:-}" = "--open" ]; then
  open "$APP"
fi
