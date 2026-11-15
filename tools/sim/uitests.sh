#!/bin/zsh
# Runs the simulator UI suites one class at a time, each from a clean first-launch store (they share one persistent store otherwise).
# usage: tools/sim/uitests.sh [Class | Class/test ...]   (default: every suite that needs no real-data copy; the two first-launch tests each get their own clean store)
R=${0:A:h:h:h}; D=0501AD80-121D-4BD1-A8A1-BB1C778AF7E6
cd $R || exit 1
SUITES=($@); [ $#SUITES -gt 0 ] || SUITES=(SmokeTests SeededTests FirstLaunchTests/testFirstLaunchIsAQuietCardNotABlockingScreen FirstLaunchTests/testCompletingTheThreeShortSteps DietSetupTests SummaryCustomizeTests LiveScanTests PhotoSafetyTests ServingTests SearchTests PlacesTests)
xcodebuild -scheme NutritionCoach -destination "id=$D" -derivedDataPath build build-for-testing 2>&1 | grep -E "error:|BUILD|TEST BUILD" | sort -u
FAIL=0
for s in $SUITES; do
  zsh tools/sim/first_launch_sim.sh >/dev/null 2>&1
  OUT=$(xcodebuild -scheme NutritionCoach -destination "id=$D" -derivedDataPath build test-without-building -only-testing:NutritionCoachUITests/$s 2>&1)
  echo "$OUT" | grep -E "error:|Test Case.*(passed|failed)" | sed -E 's/^.*(error:|Test Case)/\1/' | cut -c1-260
  echo "$OUT" | grep -q "TEST EXECUTE SUCCEEDED" || { FAIL=1; echo "FAILED: $s"; }
done
[ $FAIL -eq 0 ] && echo "ALL UI SUITES PASSED" || echo "SOME UI SUITES FAILED"
