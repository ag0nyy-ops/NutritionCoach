#!/bin/zsh
# Loads the READ-ONLY copy of the phone's app-group data (kept outside the repo, never committed) into the SIMULATOR's app group container.
# Health sync and reminders are switched OFF in the simulator's copy of the preferences so no permission prompts block UI tests.
# usage: load_real_copy.sh <path to the copied Library folder>   (the pristine copy is never modified; the simulator copy may be changed freely)
D=0501AD80-121D-4BD1-A8A1-BB1C778AF7E6
SRC=${1:?usage: load_real_copy.sh <copied Library folder, outside the repo>}
case "${SRC:A}" in ${0:A:h:h:h}/*) echo "refusing: the copy must stay outside the repo"; exit 1;; esac
[ -f "$SRC/Preferences/group.com.jay.NutritionCoach.plist" ] || { echo "no copy at $SRC"; exit 1; }
xcrun simctl terminate $D com.jay.NutritionCoach 2>/dev/null
xcrun simctl shutdown $D 2>/dev/null; sleep 2
A=~/Library/Developer/CoreSimulator/Devices/$D/data/Containers/Shared/AppGroup
G=""
for g in $A/*/; do
  id=$(plutil -extract MCMMetadataIdentifier raw "$g/.com.apple.mobile_container_manager.metadata.plist" 2>/dev/null)
  [ "$id" = "group.com.jay.NutritionCoach" ] && G="${g%/}"
done
[ -n "$G" ] || { echo "simulator group container not found (install the app once first)"; exit 1; }
case "$G" in */CoreSimulator/Devices/$D/data/Containers/Shared/AppGroup/*) ;; *) echo "refusing: $G"; exit 1;; esac
rm -rf "${G:?}/Library/Application Support" "${G:?}/Library/Preferences"
mkdir -p "$G/Library/Application Support" "$G/Library/Preferences"
cp "$SRC/Application Support/"default.store* "$G/Library/Application Support/"
cp "$SRC/Preferences/group.com.jay.NutritionCoach.plist" "$G/Library/Preferences/"
P="$G/Library/Preferences/group.com.jay.NutritionCoach.plist"
plutil -replace healthEnabled -bool NO "$P"; plutil -replace weighInReminderOn -bool NO "$P"
xcrun simctl boot $D 2>/dev/null; sleep 12
xcrun simctl ui $D appearance dark
echo "loaded into $G"
