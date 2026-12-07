#!/bin/zsh
# Puts the SIMULATOR into a true first-launch state: empty store AND no preferences (it reboots the simulator so no cached defaults survive).
D=${SIM_ID:-0501AD80-121D-4BD1-A8A1-BB1C778AF7E6}
A=~/Library/Developer/CoreSimulator/Devices/$D/data/Containers/Shared/AppGroup
xcrun simctl terminate $D com.jay.NutritionCoach 2>/dev/null
xcrun simctl shutdown $D 2>/dev/null; sleep 2
G=""
for g in $A/*/; do
  id=$(plutil -extract MCMMetadataIdentifier raw "$g/.com.apple.mobile_container_manager.metadata.plist" 2>/dev/null)
  [ "$id" = "group.com.jay.NutritionCoach" ] && G="${g%/}"
done
[ -n "$G" ] || { echo "group container not found"; exit 1; }
case "$G" in */CoreSimulator/Devices/$D/data/Containers/Shared/AppGroup/*) ;; *) echo "refusing: $G"; exit 1;; esac
rm -rf "${G:?}/Library/Application Support" "${G:?}/Library/Preferences"
mkdir -p "$G/Library/Application Support" "$G/Library/Preferences"
xcrun simctl boot $D; sleep 12; xcrun simctl ui $D appearance dark
echo "first-launch state ready"
