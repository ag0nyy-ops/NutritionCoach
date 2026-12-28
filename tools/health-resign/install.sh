#!/bin/bash
# Installs (or updates) the health-resign LaunchAgent for the current user.
# Run from this folder: ./install.sh        Remove: ./install.sh --uninstall
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
LABEL="com.jay.health-resign"
SUPPORT="$HOME/Library/Application Support/health-resign"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true

if [ "${1:-}" = "--uninstall" ]; then
  rm -f "$PLIST"
  echo "removed $LABEL (logs and state in $SUPPORT were kept)"
  exit 0
fi

mkdir -p "$SUPPORT" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp "$HERE/health-resign.sh" "$SUPPORT/health-resign.sh"
chmod +x "$SUPPORT/health-resign.sh"
sed "s|__HOME__|$HOME|g" "$HERE/$LABEL.plist" > "$PLIST"
plutil -lint "$PLIST" >/dev/null
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "installed $LABEL: runs at 12:30 and 19:30, log in ~/Library/Logs/health-resign.log"
echo "check now with: \"$SUPPORT/health-resign.sh\" --status"
