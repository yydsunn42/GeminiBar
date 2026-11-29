#!/bin/bash
# Build (if needed), install GeminiBar to /Applications, enable launch-at-login, and launch it.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_APP="$DIR/GeminiBar.app"
DEST_APP="/Applications/GeminiBar.app"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_SRC="$DIR/com.local.GeminiBar.plist"
PLIST_DEST="$LAUNCH_AGENTS_DIR/com.local.GeminiBar.plist"

if [ ! -x "$SRC_APP/Contents/MacOS/GeminiBar" ]; then
  bash "$DIR/build.sh"
fi

pkill -x GeminiBar 2>/dev/null || true
sleep 0.5

rm -rf "$DEST_APP"
ditto "$SRC_APP" "$DEST_APP"

mkdir -p "$LAUNCH_AGENTS_DIR"
cp "$PLIST_SRC" "$PLIST_DEST"

# Optional: if the Thaw menu-bar manager is installed, make sure the icon is not hidden.
if [ -f "$HOME/Library/Preferences/com.stonerl.Thaw.plist" ] && [ -f "$DIR/unhide_in_thaw.py" ]; then
  set +e
  /usr/bin/python3 "$DIR/unhide_in_thaw.py"
  THAW_STATUS=$?
  set -e
  if [ "$THAW_STATUS" -eq 0 ] && [ -f /tmp/com.stonerl.Thaw.updated.plist ]; then
    pkill -x Thaw 2>/dev/null || true
    sleep 0.5
    defaults import com.stonerl.Thaw /tmp/com.stonerl.Thaw.updated.plist
    open -a Thaw 2>/dev/null || true
    sleep 0.5
  fi
fi

open "$DEST_APP"
echo "Installed $DEST_APP (v1.17) and launched."
