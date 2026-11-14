#!/bin/sh
# usage: [RESET=1] snap.sh name [launch args...]   fresh launch, wait, screenshot
# RESET=1 wipes the simulator app's SwiftData store first (guarded: refuses if the container path is empty).
D=0501AD80-121D-4BD1-A8A1-BB1C778AF7E6; N=$1; shift
R=$(cd "$(dirname "$0")/../.." && pwd); mkdir -p "$R/shots"
xcrun simctl terminate $D com.jay.NutritionCoach >/dev/null 2>&1
xcrun simctl install $D "$R/build/Build/Products/Debug-iphonesimulator/NutritionCoach.app" || exit 1
if [ -n "$RESET" ]; then
  G=$(xcrun simctl get_app_container $D com.jay.NutritionCoach groups | awk '{print $2}')
  case "$G" in */CoreSimulator/Devices/$D/data/Containers/Shared/AppGroup/*) rm -f "$G/Library/Application Support"/* ;; *) echo "refusing reset: bad container '$G'"; exit 1 ;; esac
fi
xcrun simctl launch $D com.jay.NutritionCoach "$@" >/dev/null; sleep 7
xcrun simctl io $D screenshot "$R/shots/$N.png" 2>&1 | tail -0
