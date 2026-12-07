#!/bin/bash
# Builds dist/Clawd Companion.app and the DMG. Needs only the Command Line Tools.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${CLAWD_BUILD_DIR:-$ROOT/.build}"
DIST="$ROOT/dist"
APP="$DIST/Clawd Companion.app"
VERSION="3.5.0"

cd "$ROOT"
swift build -c release --scratch-path "$BUILD"
BIN="$BUILD/release"
"$BIN/clawd-tests" | tail -1

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$DIST/work/icon.iconset"
cp "$BIN/ClawdCompanion" "$APP/Contents/MacOS/"
cp "$BIN/clawd-hook" "$APP/Contents/Resources/"
# The debug symbols name the source folder, and with it the builder's account. Remove them and make sure.
for f in "$APP/Contents/MacOS/ClawdCompanion" "$APP/Contents/Resources/clawd-hook"; do
  strip -S -x "$f" 2>/dev/null
  if LC_ALL=C grep -a -q -F -e "$HOME" -e "$ROOT" "$f"; then echo "Local path left in $f" >&2; exit 1; fi
done
cp "$ROOT/scripts/uninstall.sh" "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/Resources/uninstall.sh"

"$BIN/ClawdCompanion" --snapshot "$DIST/work/snapshots" >/dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s "$DIST/work/snapshots/icon.png" --out "$DIST/work/icon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$DIST/work/snapshots/icon.png" --out "$DIST/work/icon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$DIST/work/icon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.clawd.companion</string>
  <key>CFBundleName</key><string>Clawd Companion</string>
  <key>CFBundleDisplayName</key><string>Clawd Companion</string>
  <key>CFBundleExecutable</key><string>ClawdCompanion</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>Unofficial fan project. Not by Anthropic.</string>
</dict></plist>
PLIST

# Ad-hoc signature: no Developer ID, not notarised.
codesign --force --sign - "$APP/Contents/Resources/clawd-hook"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

STAGE="$DIST/work/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "$ROOT/README.md" "$STAGE/README.md"
cp "$ROOT/scripts/uninstall.sh" "$STAGE/"
hdiutil create -quiet -volname "Clawd Companion" -srcfolder "$STAGE" -ov -format UDZO "$DIST/Clawd-Companion-$VERSION.dmg"
hdiutil verify -quiet "$DIST/Clawd-Companion-$VERSION.dmg"
echo "App: $APP"
echo "DMG: $DIST/Clawd-Companion-$VERSION.dmg"
