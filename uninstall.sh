#!/bin/bash
# Remove GeminiBar and its launch-at-login agent. Login cookies (WebKit data) are kept.
set -uo pipefail

pkill -x GeminiBar 2>/dev/null || true
rm -rf "/Applications/GeminiBar.app"
rm -f "$HOME/Library/LaunchAgents/com.local.GeminiBar.plist"
echo "GeminiBar uninstalled."
