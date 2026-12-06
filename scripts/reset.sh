#!/bin/bash
# Resets position and settings only. Hooks and app stay installed.
set -euo pipefail
pkill -x ClawdCompanion 2>/dev/null || true
sleep 1
defaults delete local.clawd.companion 2>/dev/null || true
open -b local.clawd.companion
echo "Einstellungen zurückgesetzt."
