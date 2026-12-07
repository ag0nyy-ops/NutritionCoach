#!/bin/zsh
# Runs DisplaySettingsTests across the iPhone display settings and saves every screenshot as a PNG to look through.
# The test class itself covers text size, Bold Text, Display Zoom and dark/light (as launch arguments). This script adds the settings that
# only the simulator can switch: Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color and Button Shapes.
# usage: tools/sim/display-matrix.sh [setting ...]   settings: base contrast transparency motion nocolor shapes (default: all of them)
# output: build/display-matrix/<setting>/*.png plus a summary of which tests failed
R=${0:A:h:h:h}; D=${SIM_ID:-0501AD80-121D-4BD1-A8A1-BB1C778AF7E6}
cd $R || exit 1
OUTDIR=build/display-matrix
SETTINGS=($@); [ $#SETTINGS -gt 0 ] || SETTINGS=(base contrast transparency motion nocolor shapes)
# the system settings only need the screens at a normal and a big size; `base` runs the whole class
FEW=(-only-testing:NutritionCoachUITests/DisplaySettingsTests/testTextSizeDefault -only-testing:NutritionCoachUITests/DisplaySettingsTests/testTextSizeXXXLarge -only-testing:NutritionCoachUITests/DisplaySettingsTests/testDarkMode)

ax() { xcrun simctl spawn $D defaults write com.apple.Accessibility "$1" -bool "$2"; }
reset_all() {
  xcrun simctl ui $D increase_contrast disabled 2>/dev/null
  for k in EnhancedBackgroundContrastEnabled ReduceMotionEnabled DifferentiateWithoutColor ButtonShapesEnabled; do ax $k false; done
}
reboot() { xcrun simctl shutdown $D 2>/dev/null; sleep 2; xcrun simctl boot $D; sleep 12; }

xcodebuild -scheme NutritionCoach -destination "id=$D" -derivedDataPath build build-for-testing 2>&1 | grep -E "error:|BUILD|TEST BUILD" | sort -u
mkdir -p $OUTDIR
FAIL=()
for s in $SETTINGS; do
  zsh tools/sim/first_launch_sim.sh >/dev/null 2>&1
  reset_all
  case $s in
    base) ONLY=(-only-testing:NutritionCoachUITests/DisplaySettingsTests) ;;
    contrast) xcrun simctl ui $D increase_contrast enabled; ONLY=($FEW) ;;
    transparency) ax EnhancedBackgroundContrastEnabled true; reboot; ONLY=($FEW) ;;
    motion) ax ReduceMotionEnabled true; reboot; ONLY=($FEW) ;;
    nocolor) ax DifferentiateWithoutColor true; reboot; ONLY=($FEW) ;;
    shapes) ax ButtonShapesEnabled true; reboot; ONLY=($FEW) ;;
    *) echo "unknown setting: $s"; continue ;;
  esac
  RB=$OUTDIR/$s.xcresult; rm -rf $RB $OUTDIR/$s; mkdir -p $OUTDIR/$s
  OUT=$(xcodebuild -scheme NutritionCoach -destination "id=$D" -derivedDataPath build test-without-building -resultBundlePath $RB $ONLY 2>&1)
  echo "== $s"
  echo "$OUT" | grep -E "error:|Test Case.*(passed|failed)|^DISPLAY|accessibility: reduce" | sed -E 's/^.*(error:|Test Case)/\1/' | cut -c1-260
  echo "$OUT" | grep -q "TEST EXECUTE SUCCEEDED" || FAIL+=($s)
  xcrun xcresulttool export attachments --path $RB --output-path $OUTDIR/$s >/dev/null 2>&1 || echo "(couldn't export screenshots for $s; open $RB in Xcode)"
done
reset_all; xcrun simctl ui $D appearance dark
echo "screenshots: $R/$OUTDIR"
[ $#FAIL -eq 0 ] && echo "ALL DISPLAY SETTINGS PASSED" || echo "FAILED: $FAIL"
