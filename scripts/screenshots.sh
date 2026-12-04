#!/bin/bash
# Capture each Settings tab of the installed EdgePad into docs/ for the README.
# Needs Screen Recording permission for the terminal running it.
set -euo pipefail
cd "$(dirname "$0")/.."
app=/Applications/EdgePad.app
winid="$(mktemp -d)/winid"
swiftc -O scripts/winid.swift -o "$winid"
for tab in zones edges strip plugins general; do
  osascript -e 'quit app "EdgePad"' 2>/dev/null || true
  while pgrep -x EdgePad >/dev/null; do sleep 0.2; done; sleep 1
  defaults write casa.baillargeon.edgepad settingsTab "$tab"
  open "$app"; sleep 2
  open "$app"; sleep 1.5            # launching again opens Settings
  id="$("$winid" EdgePad)"
  [ -n "$id" ] || { echo "screenshots: no Settings window" >&2; exit 1; }
  screencapture -x -o -l "$id" "docs/settings-$tab.png"
  echo "docs/settings-$tab.png"
done
defaults write casa.baillargeon.edgepad settingsTab zones
osascript -e 'tell application "System Events" to tell process "EdgePad" to set visible to false' 2>/dev/null || true
