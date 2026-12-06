#!/bin/bash
# Safe, repeatable uninstall of Clawd Companion.
# Removes only: its own hook entries, its app bundle, hook program and socket.
# --purge additionally removes its preferences and its settings backups.
set -euo pipefail
SUPPORT="$HOME/Library/Application Support/ClawdCompanion"
HOOK="$SUPPORT/bin/clawd-hook"
SETTINGS="${CLAWD_SETTINGS:-$HOME/.claude/settings.json}"
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

apps=("$HOME/Applications/Clawd Companion.app" "/Applications/Clawd Companion.app")
ours() { [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null)" = "local.clawd.companion" ]; }

# 1. Hooks first. If this fails, stop: removing the program would leave broken hook entries behind.
if [ -f "$SETTINGS" ] && grep -q "ClawdCompanion" "$SETTINGS"; then
  tool="$HOOK"
  if [ ! -x "$tool" ]; then
    for a in "${apps[@]}"; do [ -x "$a/Contents/Resources/clawd-hook" ] && tool="$a/Contents/Resources/clawd-hook" && break; done
  fi
  if [ ! -x "$tool" ]; then
    echo "Hook-Programm nicht gefunden. Bitte die Einträge mit 'ClawdCompanion/bin/clawd-hook' in $SETTINGS manuell entfernen." >&2
    exit 1
  fi
  "$tool" config uninstall "$SETTINGS"
else
  echo "Keine eigenen Hooks in $SETTINGS."
fi

# 2. Stop only our process and remove the login item.
for a in "${apps[@]}"; do
  [ -d "$a" ] && ours "$a" && "$a/Contents/MacOS/ClawdCompanion" --unregister-login || true
done
pkill -x ClawdCompanion 2>/dev/null || true

# 3. Own files.
for a in "${apps[@]}"; do
  if [ -d "$a" ] && ours "$a"; then rm -rf "$a"; echo "Entfernt: $a"; fi
done
rm -f "$SUPPORT/clawd.sock" "$HOOK" "$HOOK.new"
rmdir "$SUPPORT/bin" 2>/dev/null || true

if [ "$PURGE" = 1 ]; then
  rm -rf "$SUPPORT/backups"
  defaults delete local.clawd.companion 2>/dev/null || true
  echo "Einstellungen und Sicherungen entfernt."
else
  echo "Einstellungen und Sicherungen bleiben erhalten (mit --purge entfernen)."
fi
rm -f "$SUPPORT/uninstall.sh"
rmdir "$SUPPORT" 2>/dev/null || true
echo "Deinstallation abgeschlossen."
