#!/bin/bash
# health-resign: rebuild and reinstall the three health apps (Liquid, NutritionCoach,
# Overload) on the iPhone before their free-team signatures run out.
#
# Free Apple personal teams sign apps for 7 days. launchd runs this twice a day.
# Each run:
#   1. skips every app that was installed less than MAX_AGE_DAYS ago,
#   2. exits quietly if the iPhone can't be reached (cable or same Wi-Fi),
#   3. moves aside this team's provisioning profiles that run out soon, so Xcode
#      makes fresh 7-day ones,
#   4. builds whatever branch is checked out in each local clone (no git pull,
#      no checkout, no merge) and installs it with devicectl.
# A failed app is retried on the next run. Written for macOS's bash 3.2.
#
# Usage: health-resign.sh            normal run (what launchd calls)
#        health-resign.sh --force    rebuild every app now, whatever its age
#        health-resign.sh --status   show ages and whether the phone is reachable
#        health-resign.sh --mark-fresh   record all apps as just installed

set -u

SUPPORT_DIR="$HOME/Library/Application Support/health-resign"
LOG_FILE="$HOME/Library/Logs/health-resign.log"
STATE_DIR="$SUPPORT_DIR/state"
WORK_DIR="$HOME/Library/Caches/health-resign"
PROFILE_BACKUP="$SUPPORT_DIR/old-profiles"

# ---- defaults; override any of these in "$SUPPORT_DIR/config.sh" ----
TEAM_ID="96567B9QK5"
MAX_AGE_DAYS=5          # rebuild once an install is this old (signatures last 7)
PROFILE_MIN_DAYS=6      # move aside team profiles with less than this left
PHONE_NAME=""           # set if more than one iOS device is paired, e.g. "Jay's iPhone"
DEVELOPER_DIR_PREFERRED="/Applications/Xcode-beta.app/Contents/Developer"
# One line per app: name|clone path|xcodeproj name|scheme. Paths are tried in
# order; the first that exists wins.
APPS="Liquid|$HOME/Developer/liquidtracker:$HOME/Developer/liquid:$HOME/Developer/LiquidTracker|Liquid|Liquid
NutritionCoach|$HOME/Developer/nutritioncoach:$HOME/Developer/NutritionCoach|NutritionCoach|NutritionCoach
Overload|$HOME/Developer/workoutapp:$HOME/Developer/Overload|Overload|Overload"
# ---------------------------------------------------------------------

[ -f "$SUPPORT_DIR/config.sh" ] && . "$SUPPORT_DIR/config.sh"

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
if [ -d "$DEVELOPER_DIR_PREFERRED" ]; then
  export DEVELOPER_DIR="$DEVELOPER_DIR_PREFERRED"
fi

mkdir -p "$STATE_DIR" "$WORK_DIR" "$PROFILE_BACKUP" "$(dirname "$LOG_FILE")"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG_FILE"; }
say() { echo "$*"; log "$*"; }

notify() {
  # $1 title, $2 message. Shows a macOS notification; never fails the run.
  /usr/bin/osascript -e "display notification \"$2\" with title \"$1\"" >/dev/null 2>&1 || true
}

# Run a command, killing it after $1 seconds. Returns the command's status.
with_timeout() {
  local secs=$1; shift
  "$@" &
  local pid=$!
  # the watcher's output goes nowhere, or $(...) callers would wait for the sleep
  ( sleep "$secs" && kill "$pid" ) >/dev/null 2>&1 &
  local watcher=$!
  wait "$pid"
  local rc=$?
  kill "$watcher" 2>/dev/null
  return $rc
}

now() { date +%s; }

last_install() {  # epoch of the app's last good install, 0 if none
  local f="$STATE_DIR/$1"
  if [ -f "$f" ]; then cat "$f"; else echo 0; fi
}

age_days() {  # whole days since the app's last good install
  local t
  t=$(last_install "$1")
  if [ "$t" -eq 0 ]; then echo 999; else echo $(( ( $(now) - t ) / 86400 )); fi
}

# ---- lock so a slow run and the next scheduled run never overlap ----
LOCK="$WORK_DIR/lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  # stale lock from a crashed run (older than 3 hours)?
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +180 2>/dev/null)" ]; then
    rmdir "$LOCK" 2>/dev/null; mkdir "$LOCK" 2>/dev/null || exit 0
  else
    log "another run is in progress, skipping"
    exit 0
  fi
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

MODE="${1:-run}"

if [ "$MODE" = "--mark-fresh" ]; then
  echo "$APPS" | while IFS='|' read -r name _rest; do
    [ -n "$name" ] && now > "$STATE_DIR/$name"
  done
  say "marked all apps as installed now"
  exit 0
fi

# ---- find the phone ----
# Prints the UDID of a reachable iOS device, or nothing.
find_phone() {
  local json="$WORK_DIR/devices.json"
  rm -f "$json"
  with_timeout 60 xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1
  [ -f "$json" ] || return 0
  local candidates
  candidates=$(/usr/bin/osascript -l JavaScript - "$json" "$PHONE_NAME" 2>/dev/null <<'JXA'
ObjC.import('Foundation');
function run(argv) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null);
  if (!s || s.isNil()) return '';
  var d = JSON.parse(s.js), want = argv[1] || '', out = [];
  ((d.result && d.result.devices) || []).forEach(function (x) {
    var hp = x.hardwareProperties || {}, dp = x.deviceProperties || {};
    if (hp.platform !== 'iOS') return;
    if (want && dp.name !== want) return;
    out.push(hp.udid || x.identifier);
  });
  return out.join('\n');
}
JXA
)
  # The list also shows paired phones that are offline, so actually talk to each one.
  local id
  for id in $candidates; do
    if with_timeout 45 xcrun devicectl device info details --device "$id" >/dev/null 2>&1; then
      echo "$id"
      return 0
    fi
  done
}

if [ "$MODE" = "--status" ]; then
  echo "$APPS" | while IFS='|' read -r name _rest; do
    [ -n "$name" ] && echo "$name: last installed $(age_days "$name") day(s) ago"
  done
  phone=$(find_phone)
  if [ -n "$phone" ]; then echo "phone reachable: $phone"; else echo "phone not reachable"; fi
  exit 0
fi

# ---- which apps are due ----
DUE=""
OLDEST=0
while IFS='|' read -r name _rest; do
  [ -z "$name" ] && continue
  a=$(age_days "$name")
  [ "$a" -gt "$OLDEST" ] && OLDEST=$a
  if [ "$MODE" = "--force" ] || [ "$a" -ge "$MAX_AGE_DAYS" ]; then
    DUE="$DUE $name"
  fi
done <<EOF
$APPS
EOF

if [ -z "$DUE" ]; then
  log "nothing due (oldest install is $OLDEST day(s) old)"
  exit 0
fi

PHONE=$(find_phone)
if [ -z "$PHONE" ]; then
  log "due:$DUE, but the iPhone isn't reachable; will retry next run"
  left=$(( 7 - OLDEST ))
  if [ "$OLDEST" -ge 999 ]; then
    notify "Health apps" "Plug in your iPhone so the health apps can be re-signed."
  elif [ "$left" -le 0 ]; then
    notify "Health apps" "The health apps have expired. Plug in your iPhone to re-sign them."
  else
    notify "Health apps" "Plug in your iPhone. The apps stop opening in about $left day(s)."
  fi
  exit 0
fi
say "phone $PHONE reachable; rebuilding:$DUE"

# ---- move aside this team's profiles that run out soon ----
move_old_profiles() {
  local dir f tmp exp exp_s limit moved=0
  limit=$(( $(now) + PROFILE_MIN_DAYS * 86400 ))
  tmp="$WORK_DIR/profile.plist"
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
             "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [ -d "$dir" ] || continue
    for f in "$dir"/*.mobileprovision; do
      [ -f "$f" ] || continue
      security cms -D -i "$f" > "$tmp" 2>/dev/null || continue
      [ "$(plutil -extract TeamIdentifier.0 raw -o - "$tmp" 2>/dev/null)" = "$TEAM_ID" ] || continue
      exp=$(plutil -extract ExpirationDate raw -o - "$tmp" 2>/dev/null)
      exp_s=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$exp" +%s 2>/dev/null) || continue
      if [ "$exp_s" -lt "$limit" ]; then
        mv "$f" "$PROFILE_BACKUP/" && moved=$((moved + 1))
      fi
    done
  done
  log "moved aside $moved provisioning profile(s) that expire within $PROFILE_MIN_DAYS days"
}
move_old_profiles

# ---- build and install one app ----
build_and_install() {  # name, paths, project, scheme
  local name=$1 paths=$2 project=$3 scheme=$4 repo="" p
  local IFS_OLD=$IFS
  IFS=':'
  for p in $paths; do
    if [ -d "$p" ]; then repo=$p; break; fi
  done
  IFS=$IFS_OLD
  if [ -z "$repo" ]; then
    say "$name: no clone found (looked in $paths), skipping"
    return 1
  fi
  if [ -e "$repo/.git/MERGE_HEAD" ] || [ -d "$repo/.git/rebase-merge" ] || [ -d "$repo/.git/rebase-apply" ]; then
    say "$name: $repo is in the middle of a merge or rebase, skipping"
    return 1
  fi
  local branch
  branch=$(git -C "$repo" rev-parse --abbrev-ref HEAD 2>/dev/null)
  say "$name: building $branch ($(git -C "$repo" rev-parse --short HEAD 2>/dev/null)) from $repo"

  if [ -f "$repo/project.yml" ]; then
    if command -v xcodegen >/dev/null 2>&1; then
      (cd "$repo" && xcodegen generate >> "$LOG_FILE" 2>&1) || { say "$name: xcodegen failed"; return 1; }
    elif [ ! -d "$repo/$project.xcodeproj" ]; then
      say "$name: xcodegen isn't installed and there's no $project.xcodeproj"; return 1
    fi
  fi

  local dd="$WORK_DIR/DerivedData/$name"
  if ! with_timeout 2400 xcodebuild \
        -project "$repo/$project.xcodeproj" \
        -scheme "$scheme" \
        -configuration Debug \
        -destination "id=$PHONE" \
        -derivedDataPath "$dd" \
        -allowProvisioningUpdates \
        build >> "$LOG_FILE" 2>&1; then
    say "$name: build failed (details above in the log)"
    return 1
  fi

  local app
  app=$(ls -d "$dd/Build/Products/Debug-iphoneos/"*.app 2>/dev/null | head -n 1)
  if [ -z "$app" ]; then
    say "$name: build finished but no .app was found in $dd"
    return 1
  fi
  if ! with_timeout 600 xcrun devicectl device install app --device "$PHONE" "$app" >> "$LOG_FILE" 2>&1; then
    say "$name: install failed (is the phone unlocked?)"
    return 1
  fi
  now > "$STATE_DIR/$name"
  say "$name: installed"
  return 0
}

OK=""
FAILED=""
while IFS='|' read -r name paths project scheme; do
  [ -z "$name" ] && continue
  case " $DUE " in *" $name "*) ;; *) continue ;; esac
  if build_and_install "$name" "$paths" "$project" "$scheme" < /dev/null; then
    OK="$OK $name"
  else
    FAILED="$FAILED $name"
  fi
done <<EOF
$APPS
EOF

if [ -n "$FAILED" ]; then
  say "done. installed:${OK:- none}; failed:$FAILED (will retry next run)"
  notify "Health apps" "Re-signed:${OK:- none}. Failed:$FAILED. Log: ~/Library/Logs/health-resign.log"
  exit 1
fi
say "done. installed:$OK"
notify "Health apps" "Re-signed:$OK. Good for another 7 days."
exit 0
