#!/usr/bin/env bash
# VOT2G Milestone 3 phone step, in one command, for the iPhone 2G over USB (iproxy 2222:22):
#
#   scripts/m3_deploy_and_test.sh                 # phone at root@localhost:2222
#   VOT2G_PHONE_HOST=root@1.2.3.4 VOT2G_PHONE_PORT=2222 scripts/m3_deploy_and_test.sh
#
# What it does, in order, stopping at the first failure:
#   1. build + sign (scripts/build_m3.sh, the ldid scripts/tool_paths.sh finds) and stage 3GS resources
#      (scripts/stage_m3_resources.sh, from vot/3gs_3.1.3 when present);
#   2. preflight: model M68AP, free space on /;
#   3. back up every phone file it will overwrite to backups/phone/<path> on this Mac and to
#      <path>.vot2g-backup on the phone (first run only; later runs keep the pristine copies);
#   4. install libAccessibility.dylib + AXRuntime (dependencies), UIAccessibility.framework,
#      AccessibilitySettingsLoader.bundle, AccessibilitySettings.bundle and
#      com.apple.VoiceOverTouch.plist (copied, not launchctl-loaded); identical files are skipped;
#   5. run test_m3 on the phone (stdout/stderr; the 2G has no syslog);
#   6. respring 1 (loader): set AccessibilityEnabled=true in mobile's com.apple.Accessibility prefs,
#      respring, and read the loader's own debug log to see which apps loaded it;
#   7. respring 2 (M68AP.plist): add capabilities/accessibility=true, respring, check again;
#   8. collect crash reports and remove the temporary files.
# If SpringBoard is not running 45 s after a respring, or has crashed, that step is rolled back
# (its change undone, respring) and the script stops. Everything is written to ONE report file,
# build/m3/phone_report_<timestamp>.txt, which is what to send back. scripts/m3_restore.sh undoes it all.
# Safe to re-run: backups are only taken once and finished steps are skipped. Files listed in
# backups/phone/m3_absent_before.txt did not exist before Milestone 3, so they are never "backed up".
# VOT2G_SKIP_RESPRING=1 skips steps 6-7 (to re-check files and test_m3 without resprings).
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
cd "$ROOT" || exit 1

STAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p build/m3 backups/phone
REPORT="$ROOT/build/m3/phone_report_$STAMP.txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 3 deploy and test, $(date), repo $(git -C "$ROOT" log --oneline -1 2>/dev/null)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m3-%r@%h-%p" -o ControlPersist=900
          -o ConnectTimeout=15 -o ServerAliveInterval=10)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})   # e.g. "-o StrictHostKeyChecking=accept-new"
ph() { ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
get() { scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$HOST:$1" "$2"; }
die() { echo "STOPPED: $*"; ph 'rm -f /var/tmp/vo2g-m3-debug' 2>/dev/null; echo "Report: $REPORT"; exit 1; }
step() { echo; echo "=== $*"; }

TMP=/tmp/vot2g_m3
UIA=System/Library/PrivateFrameworks/UIAccessibility.framework
LOADER=System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle
SETTINGS=System/Library/PreferenceBundles/AccessibilitySettings.bundle
M68=System/Library/CoreServices/SpringBoard.app/M68AP.plist
VOT_LD=System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
STAGE="$ROOT/stage/rootfs"

step "1. build, sign and stage"
scripts/build_m3.sh || die "build_m3.sh failed (see above)"
scripts/stage_m3_resources.sh || die "stage_m3_resources.sh failed"
if [[ ! -f "$STAGE/$VOT_LD" ]]; then
  P="$ROOT/build/m3/com.apple.VoiceOverTouch.plist"   # same keys as the 3GS file (analysis/phase1_lipo_otool.txt)
  rm -f "$P"; plutil -create xml1 "$P"
  plutil -insert KeepAlive -dictionary "$P"; plutil -insert KeepAlive.PathState -dictionary "$P"
  /usr/libexec/PlistBuddy -c "Add :KeepAlive:PathState:/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd bool true" "$P"
  plutil -insert Label -string com.apple.VoiceOverTouch "$P"
  plutil -insert ProgramArguments -array "$P"; plutil -insert ProgramArguments.0 -string /System/Library/CoreServices/VoiceOverTouch.app/vot "$P"
  plutil -insert RunAtLoad -bool NO "$P"; plutil -insert ThrottleInterval -integer 1 "$P"; plutil -insert UserName -string mobile "$P"
  mkdir -p "$(dirname "$STAGE/$VOT_LD")"; cp "$P" "$STAGE/$VOT_LD"
  echo "  authored $VOT_LD (no 3GS copy in vot/)"
fi
for f in "$STAGE/usr/lib/libAccessibility.dylib" "$STAGE/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime" \
         "$STAGE/$UIA/UIAccessibility" "$STAGE/$LOADER/AccessibilitySettingsLoader" "$STAGE/$SETTINGS/AccessibilitySettings" \
         "$ROOT/build/m3/test_m3"; do
  otool -l "$f" | grep -q LC_CODE_SIGNATURE || die "$f is not signed (set LDID to an ldid binary)"
done
echo "  all binaries signed"

step "2. preflight"
ph 'uname -a; df -h /; launchctl list | grep com.apple.SpringBoard' || die "cannot reach the phone at $HOST port $PORT (is iproxy 2222:22 running?)"
ph 'uname -a' | grep -q M68AP || die "this is not the iPhone 2G (M68AP)"
FREE_KB="$(ph 'df -k /' | awk 'NR==2 {print $4}')"
[[ "${FREE_KB:-0}" -gt 2048 ]] || die "less than 2 MB free on / (${FREE_KB} KB)"
ph "[ -e /var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd ]" && die "VoiceOver trigger file exists; launchd would try to start vot, which is not ported yet (Milestone 4)"
ph "rm -rf $TMP; mkdir -p $TMP; touch $TMP/marker"

# Phone paths this script installs (dest|local source|mode).
FILES=(
  "/usr/lib/libAccessibility.dylib|$STAGE/usr/lib/libAccessibility.dylib|755"
  "/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime|$STAGE/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime|755"
  "/$UIA/UIAccessibility|$STAGE/$UIA/UIAccessibility|755"
  "/$LOADER/AccessibilitySettingsLoader|$STAGE/$LOADER/AccessibilitySettingsLoader|755"
  "/$SETTINGS/AccessibilitySettings|$STAGE/$SETTINGS/AccessibilitySettings|755"
  "/$VOT_LD|$STAGE/$VOT_LD|644"
)
for rel in "$UIA" "$LOADER" "$SETTINGS"; do   # every non-executable file staged for these bundles
  while IFS= read -r f; do
    FILES+=("/$rel/$f|$STAGE/$rel/$f|644")
  done < <(cd "$STAGE/$rel" && find . -type f ! -perm -u+x ! -name .DS_Store | sed 's|^\./||')
done

step "3. back up anything that will be overwritten"
backup() { # <phone path>
  local p="$1"
  if grep -qxF "absent $p" backups/phone/m3_absent_before.txt 2>/dev/null; then
    return  # created by Milestone 3 itself; nothing original to keep
  fi
  if ph "[ -e '$p' ]"; then
    if [[ ! -e "backups/phone$p" ]]; then
      mkdir -p "backups/phone$(dirname "$p")"
      get "$p" "backups/phone$p" || die "backup of $p failed"
      echo "  backed up $p -> backups/phone$p"
    fi
    ph "[ -e '$p.vot2g-backup' ] || cp -p '$p' '$p.vot2g-backup'"
  else
    echo "absent $p" >> backups/phone/m3_absent_before.txt
  fi
}
for entry in "${FILES[@]}"; do backup "${entry%%|*}"; done
backup "/$M68"
backup "$PREF"

step "4. install"
for entry in "${FILES[@]}"; do
  IFS='|' read -r dest src mode <<< "$entry"
  name="$(echo "$dest" | sed 's|/|_|g')"
  put "$src" "$TMP/$name" || die "upload of $src failed"
  ph "if [ -e '$dest' ] && cmp -s '$TMP/$name' '$dest'; then echo '  same  $dest'; else mkdir -p \"\$(dirname '$dest')\" && cp '$TMP/$name' '$dest' && chown root:wheel '$dest' && chmod $mode '$dest' && echo '  installed $dest'; fi" \
    || die "install of $dest failed"
done
ph "chmod 755 /System/Library/AccessibilityBundles /$LOADER /$SETTINGS /$UIA /System/Library/PrivateFrameworks/AXRuntime.framework; df -h /"
put "$ROOT/build/m3/test_m3" "$TMP/test_m3" || die "upload of test_m3 failed"

step "5. on-device test (test_m3)"
ph "cd $TMP && ./test_m3 2>&1; echo \"test_m3 exit=\$?\""
echo "--- settings UI probe (informational: PSListController needs a running UIApplication, so a crash here is expected outside Preferences.app)"
ph "cd $TMP && ./test_m3 --settings-ui 2>&1; echo \"test_m3 --settings-ui exit=\$?\""

respring_and_check() { # <label>; returns 1 if SpringBoard did not come back cleanly
  local label="$1" before after crashes
  before="$(ph "launchctl list | grep com.apple.SpringBoard" | awk '{print $1}')"
  ph ": > /var/tmp/vo2g-m3-debug.log; chmod 666 /var/tmp/vo2g-m3-debug.log; touch /var/tmp/vo2g-m3-debug; touch $TMP/respring-$label; killall SpringBoard"
  echo "  respring ($label) at $(date); waiting 45 s"
  sleep 45
  after="$(ph "launchctl list | grep com.apple.SpringBoard" | awk '{print $1}')"
  echo "  SpringBoard pid before=$before after=$after"
  echo "  --- loader debug log (one line per app that loaded AccessibilitySettingsLoader):"
  ph "cat /var/tmp/vo2g-m3-debug.log"
  crashes="$(ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/respring-$label -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null")"
  [[ -n "$crashes" ]] && echo "  new crash reports: $crashes"
  if [[ -z "$after" || "$after" == "-" || "$after" == "$before" ]] || echo "$crashes" | grep -qi springboard; then
    return 1
  fi
  return 0
}

if [[ "${VOT2G_SKIP_RESPRING:-0}" == "1" ]]; then
  echo; echo "VOT2G_SKIP_RESPRING=1: skipping steps 6-7"
  ph "rm -rf $TMP; launchctl list | grep com.apple.SpringBoard"
  echo "DONE (no respring). Report: $REPORT"
  exit 0
fi

step "6. respring 1: AccessibilitySettingsLoader (AccessibilityEnabled=true)"
PREF_LOCAL="$ROOT/build/m3/com.apple.Accessibility.plist"
if ph "[ -e '$PREF' ]"; then get "$PREF" "$PREF_LOCAL"; else rm -f "$PREF_LOCAL"; plutil -create binary1 "$PREF_LOCAL"; fi
if [[ "$(plutil -extract AccessibilityEnabled raw "$PREF_LOCAL" 2>/dev/null)" != "true" ]]; then
  plutil -replace AccessibilityEnabled -bool YES "$PREF_LOCAL"
  put "$PREF_LOCAL" "$PREF" && ph "chown mobile:mobile '$PREF'; chmod 600 '$PREF'" || die "writing $PREF failed"
  echo "  AccessibilityEnabled=true written"
else
  echo "  AccessibilityEnabled already true"
fi
if ! respring_and_check loader; then
  echo "  SpringBoard did not come back cleanly: rolling back the preference and the loader bundle"
  ph "if [ -e '$PREF.vot2g-backup' ]; then cp -p '$PREF.vot2g-backup' '$PREF'; else rm -f '$PREF'; fi; mkdir -p $TMP/disabled; mv /$LOADER $TMP/disabled/ 2>/dev/null; killall SpringBoard"
  die "respring 1 failed; loader disabled (moved to $TMP/disabled). Send this report."
fi
echo "PASS: respring 1, SpringBoard stable with AccessibilitySettingsLoader loaded"

step "7. respring 2: M68AP.plist capabilities/accessibility"
M68_LOCAL="$ROOT/build/m3/M68AP.plist"
get "/$M68" "$M68_LOCAL" || die "could not read /$M68"
if [[ "$(plutil -extract capabilities.accessibility raw "$M68_LOCAL" 2>/dev/null)" == "true" ]]; then
  echo "  capabilities/accessibility already true; no respring needed"
else
  plutil -insert capabilities.accessibility -bool YES "$M68_LOCAL"
  echo "  change: $(diff <(plutil -p "backups/phone/$M68") <(plutil -p "$M68_LOCAL") | grep '^>' )"
  put "$M68_LOCAL" "$TMP/M68AP.plist" && ph "cp $TMP/M68AP.plist '/$M68' && chown root:wheel '/$M68' && chmod 644 '/$M68'" || die "installing M68AP.plist failed"
  if ! respring_and_check m68ap; then
    echo "  SpringBoard did not come back cleanly: restoring M68AP.plist"
    ph "cp -p '/$M68.vot2g-backup' '/$M68'; killall SpringBoard"
    die "respring 2 failed; M68AP.plist restored. Send this report."
  fi
  echo "PASS: respring 2, SpringBoard stable with the accessibility capability"
fi

step "8. crash reports and cleanup"
for f in $(ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"); do
  echo "--- $f"
  get "$f" "build/m3/$(basename "$f")" && plutil -extract description raw "build/m3/$(basename "$f")" 2>/dev/null | sed -n '1,40p'
done
ph "rm -f /var/tmp/vo2g-m3-debug /var/tmp/vo2g-m3-debug.log; rm -rf $TMP; launchctl list | grep com.apple.SpringBoard; df -h /"
echo
echo "DONE. Send this one file back: $REPORT"
