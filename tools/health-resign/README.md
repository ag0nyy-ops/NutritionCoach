# health-resign

Keeps the three sideloaded health apps (Liquid, NutritionCoach, Overload) alive on the iPhone. A free Apple personal team signs apps for 7 days, so this LaunchAgent rebuilds and reinstalls them on its own, no Xcode window or terminal needed.

## What it does

launchd runs `health-resign.sh` at 12:30 and 19:30 (or once on wake if the Mac was asleep). Each run:

1. Skips any app installed less than 5 days ago (`MAX_AGE_DAYS`).
2. Exits quietly if the iPhone can't be reached, with a notification saying how many days are left. A cable works, and so does the same Wi-Fi once the phone is paired with "Connect via network" in Xcode's Devices window.
3. Moves aside this team's provisioning profiles with less than 6 days left (into `~/Library/Application Support/health-resign/old-profiles`) so Xcode makes fresh 7-day ones.
4. Builds the branch that's checked out in each local clone with `xcodebuild -allowProvisioningUpdates`, then installs it with `xcrun devicectl device install app`. It never pulls, checks out or merges, and it skips a clone that's mid-merge or mid-rebase.

So an install made on day 0 gets redone on day 5 or 6, before the day 7 cutoff. A failed app is retried on the next run.

## Install

On the Mac, from this folder:

```
./install.sh
"$HOME/Library/Application Support/health-resign/health-resign.sh" --mark-fresh   # only right after a fresh manual install of all 3
"$HOME/Library/Application Support/health-resign/health-resign.sh" --status
```

Commands: `--status` (ages and whether the phone is reachable), `--force` (rebuild all three now), `--mark-fresh` (record all three as just installed). Remove with `./install.sh --uninstall`.

## Settings

Defaults live at the top of the script. Override any of them in `~/Library/Application Support/health-resign/config.sh`, for example:

```
PHONE_NAME="Jay's iPhone"
APPS="Liquid|$HOME/Developer/liquidtracker|Liquid|Liquid
NutritionCoach|$HOME/Developer/nutritioncoach|NutritionCoach|NutritionCoach
Overload|$HOME/Developer/workoutapp|Overload|Overload"
```

Each `APPS` line is `name|clone path(s), colon separated|xcodeproj name|scheme`.

## Needs

- The Mac logged in (a LaunchAgent doesn't run at the login window) and Xcode signed in to the Apple ID that owns team 96567B9QK5.
- Xcode-beta at `/Applications/Xcode-beta.app` (used when present, otherwise the selected Xcode) and `xcodegen` from Homebrew.
- Developer Mode on the phone, and the phone unlocked at least once since it last restarted.

The first run may show a keychain prompt asking to let `codesign` use the signing key. Pick "Always Allow" once.

Logs: `~/Library/Logs/health-resign.log`.
