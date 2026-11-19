#!/bin/zsh
# Look screenshots: SEEDED data only (never a real-data copy), simulator only. One scene set into $OUT.
# usage: [APPEARANCE=dark|light] [SIZE=L|XL|AccessibilityXL|AccessibilityXXXL] [REDUCE=1 (Reduce Motion + Reduce Transparency)] tools/sim/look.sh <path to NutritionCoach.app> <output folder>
# SIZE names are the UICTContentSizeCategory suffixes (AX3 = AccessibilityXL, AX5 = AccessibilityXXXL).
APP=$1; OUT=$2; [ -d "$APP" ] && [ -n "$OUT" ] || { echo "usage: look.sh <app> <outdir>"; exit 1; }
R=${0:A:h:h:h}; S=$R/tools/sim; D=0501AD80-121D-4BD1-A8A1-BB1C778AF7E6
mkdir -p $OUT
zsh $S/first_launch_sim.sh >/dev/null 2>&1
xcrun simctl ui $D appearance ${APPEARANCE:-dark}
if [ -n "$REDUCE" ]; then   # Reduce Motion and Reduce Transparency (the simulator reads them from its own Accessibility defaults, after a restart)
  xcrun simctl spawn $D defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
  xcrun simctl spawn $D defaults write com.apple.Accessibility EnhancedBackgroundContrastEnabled -bool true
  xcrun simctl shutdown $D; xcrun simctl boot $D; xcrun simctl bootstatus $D >/dev/null 2>&1
else
  xcrun simctl spawn $D defaults delete com.apple.Accessibility ReduceMotionEnabled >/dev/null 2>&1
  xcrun simctl spawn $D defaults delete com.apple.Accessibility EnhancedBackgroundContrastEnabled >/dev/null 2>&1
fi
xcrun simctl install $D "$APP" || exit 1
G=$(xcrun simctl get_app_container $D com.jay.NutritionCoach groups | awk '{print $2}')
case "$G" in */CoreSimulator/Devices/$D/data/Containers/Shared/AppGroup/*) rm -f "$G/Library/Application Support"/*(N) ;; *) echo "refusing reset: bad container '$G'"; exit 1 ;; esac
SEED=(-seedDemoWeights YES -seedDemoFood YES -seedDemoExpenditure YES -seedDemoStrategy YES)
SZ=(-UIPreferredContentSizeCategoryName UICTContentSizeCategory${SIZE:-L})
shot() { local n=$1; shift
  xcrun simctl terminate $D com.jay.NutritionCoach >/dev/null 2>&1
  xcrun simctl launch $D com.jay.NutritionCoach "$@" $SZ >/dev/null; sleep ${WAIT:-7}
  xcrun simctl io $D screenshot "$OUT/$n.png" 2>&1 | tail -0 }
shot 01-summary $SEED
shot 02-food -startTab food
shot 03-addfood -startTab food -openAddFood YES
shot 04-detail -startTab food -openAddFood YES -openSheet detail
shot 05-places -startTab food -openAddFood YES -openSheet places
shot 06-recipe -startTab food -openAddFood YES -openSheet recipe -recipeDemo YES
shot 07-describe -startTab food -openAddFood YES -openSheet describe
shot 08-quick -startTab food -openAddFood YES -openSheet quick
shot 09-plan -startTab plan
shot 10-checkin -startTab plan -strategyRoute checkin
shot 11-advanced -startTab plan -strategyRoute advanced
shot 12-search -startTab search -globalQuery chicken
shot 13-settings -openSettings YES
shot 14-summary-edit -summaryEdit
xcrun simctl ui $D appearance dark
xcrun simctl spawn $D defaults delete com.apple.Accessibility ReduceMotionEnabled >/dev/null 2>&1
xcrun simctl spawn $D defaults delete com.apple.Accessibility EnhancedBackgroundContrastEnabled >/dev/null 2>&1
ls $OUT | wc -l
