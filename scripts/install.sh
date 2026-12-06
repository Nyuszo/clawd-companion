#!/bin/bash
# Installs the built app into ~/Applications. Does NOT touch any Claude configuration.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Clawd Companion.app"
TARGET="$HOME/Applications/Clawd Companion.app"
[ -d "$APP" ] || { echo "Zuerst scripts/build.sh ausführen." >&2; exit 1; }
if [ -e "$TARGET" ]; then
  id=$(plutil -extract CFBundleIdentifier raw "$TARGET/Contents/Info.plist" 2>/dev/null || echo "?")
  [ "$id" = "local.clawd.companion" ] || { echo "$TARGET gehört nicht zu diesem Projekt – Abbruch." >&2; exit 1; }
  pkill -x ClawdCompanion 2>/dev/null || true
  sleep 1
  rm -rf "$TARGET"
fi
mkdir -p "$HOME/Applications"
cp -R "$APP" "$TARGET"
open "$TARGET"
echo "Installiert: $TARGET"
echo "Hooks aktivieren: Einstellungen → Integration, oder:"
echo '  "$HOME/Library/Application Support/ClawdCompanion/bin/clawd-hook" config install'
