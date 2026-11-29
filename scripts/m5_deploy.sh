#!/usr/bin/env bash
# VOT2G Milestone 5 (the touch layer) on the iPhone 2G (iproxy 2222:22, or VOT2G_PHONE_HOST /
# VOT2G_PHONE_PORT). Milestone 4 must be installed first (scripts/m4_deploy_and_test.sh).
#
#   scripts/m5_deploy.sh              install, silent: SpringBoard.axbundle, UIKit.axbundle,
#                                     TelephonyUIFramework.axbundle (lock-screen slider, keypad) and
#                                     the M5 vot; application accessibility stays OFF, so nothing new
#                                     is loaded yet; one respring proves SpringBoard is unaffected.
#   scripts/m5_deploy.sh --axserver   silent load test: application accessibility ON. UIKit loads
#                                     UIKit.axbundle in every running app and SpringBoard.axbundle
#                                     in SpringBoard; test_m5 (as mobile and as root) checks the Mach
#                                     services, hit tests and an element walk; a muted vot (-q -n, 15 s)
#                                     registers with SpringBoard and its AX observer; then
#                                     accessibility OFF again, AccessibilityEnabled and Triple-click
#                                     Home put back as they were (the M3 loader, which handles
#                                     Triple-click Home, loads only while AccessibilityEnabled is true
#                                     at launch), one respring, and the loader must report triple-click
#                                     again. VoiceOver is left OFF, the traces ON.
#   scripts/m5_deploy.sh --live [MIN] the touch test, with a person at the phone. VoiceOver on (what
#                                     Settings does). Without MIN, usage stays unconfirmed: SpringBoard
#                                     shows the confirmation alert and, if nobody confirms within 30 s,
#                                     vot turns VoiceOver off by itself. With MIN (minutes, 1-30),
#                                     usage is confirmed first, VoiceOver stays on for MIN minutes of
#                                     exploring, then this script turns it off. Either way the
#                                     accessibility preferences are put back at the end.
#
# Safety (rule 1 and rule 4): every replaced file is backed up first (backups/phone/<path> and
# <path>.vot2g-backup; new paths in backups/phone/m5_absent_before.txt; mobile's
# com.apple.Accessibility.plist as backups/phone/m5_accessibility_prefs_before.plist and
# <plist>.m5-before).
# Debug traces, flag-gated (nothing is written unless the flag file exists): the bundles'
# /var/tmp/vot2g-m5-debug(.log), vot's /var/tmp/vot2g-m4-debug(.log), the M3 loader's
# /var/tmp/vo2g-m3-debug(.log). There is no syslog on the 2G.
#
# SSH: VOT2G_PHONE_HOST / VOT2G_PHONE_PORT, extra options in VOT2G_SSH_OPTS_EXTRA, and a password
# wrapper in VOT2G_SSH_WRAP (for example "sshpass -p <pw>"); with a wrapper, one master connection is
# opened first and every later call reuses it (ControlMaster).
# Everything goes to one report, build/m5/phone_report_<mode>_<time>.txt. scripts/m5_restore.sh
# undoes it all. This script has NOT been run yet (written offline on the m5-touch branch).
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
MODE="${1:-install}"
LIVE_MIN="${2:-}"
# Anything else used to fall through to the install, which writes to the phone (the --guard mode
# was removed in 67126a4).
case "$MODE" in
  install|--axserver|--live) ;;
  *) echo "STOPPED: unknown mode $MODE (use no argument for the install, --axserver or --live; --guard no longer exists)"; exit 64 ;;
esac
cd "$ROOT" || exit 1

STAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p build/m5 backups/phone
REPORT="$ROOT/build/m5/phone_report_${MODE#--}_$STAMP.txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 5 ($MODE), $(date), repo $(git -C "$ROOT" log --oneline -1 2>/dev/null)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m5-%r@%h-%p" -o ControlPersist=300
          -o ConnectTimeout=15 -o ServerAliveInterval=10)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
# shellcheck disable=SC2206
WRAP=(${VOT2G_SSH_WRAP:-})
ph() { ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
get() { ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$HOST:$1" "$2"; }
if [[ ${#WRAP[@]} -gt 0 ]]; then
  ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -MNf -p "$PORT" "$HOST" || { echo "STOPPED: no SSH master connection to $HOST:$PORT"; exit 1; }
fi
die() { echo "STOPPED: $*"; echo "Report: $REPORT"; exit 1; }
step() { echo; echo "=== $*"; }

TMP=/var/tmp/vot2g_m5
AXB=System/Library/AccessibilityBundles
SBAX=$AXB/SpringBoard.axbundle
UIKAX=$AXB/UIKit.axbundle
TPAX=$AXB/TelephonyUIFramework.axbundle
APP=System/Library/CoreServices/VoiceOverTouch.app
VOT_LD=/System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
TRIGGER=/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
M5DBG=/var/tmp/vot2g-m5-debug     # SpringBoard.axbundle / UIKit.axbundle trace ($M5DBG.log)
VOTDBG=/var/tmp/vot2g-m4-debug    # vot's VOT2G trace ($VOTDBG.log)
M3DBG=/var/tmp/vo2g-m3-debug      # AccessibilitySettingsLoader trace ($M3DBG.log)
STAGE="$ROOT/stage/rootfs"
B="$ROOT/build/m5"

sb_pid() { ph "launchctl list" | awk '$3 == "com.apple.SpringBoard" {print $1}'; }
app_pids() { ph "launchctl list" | awk '$3 ~ /^UIKitApplication:/ && $1 != "-" {printf "%s%s", sep, $1; sep=","}'; }
vot_pid() { ph "launchctl list" | awk '$3 == "com.apple.VoiceOverTouch" {print $1}'; }
crashes_since() { # <marker on the phone>
  ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $1 -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"
}
show_crashes() { # <marker>
  local f
  for f in $(crashes_since "$1"); do
    echo "--- $f"
    get "$f" "$B/$(basename "$f")" && plutil -extract description raw "$B/$(basename "$f")" 2>/dev/null | sed -n '1,45p'
  done
}
traces_on() { ph "for f in $M5DBG $VOTDBG $M3DBG; do touch \$f; : > \$f.log; chmod 666 \$f.log; done"; }
traces_show() {
  echo "  --- accessibility bundles trace ($M5DBG.log):"; ph "cat $M5DBG.log 2>/dev/null"
  echo "  --- vot trace ($VOTDBG.log):"; ph "cat $VOTDBG.log 2>/dev/null"
  echo "  --- loader trace ($M3DBG.log):"; ph "cat $M3DBG.log 2>/dev/null"
}
traces_off() { ph "rm -f $M5DBG $VOTDBG $M3DBG $M5DBG.log $VOTDBG.log $M3DBG.log"; }

respring_wait() { # <label>; waits for a new SpringBoard pid that stays up
  local before after
  before="$(sb_pid)"
  ph "touch $TMP/respring-$1; killall SpringBoard"
  echo "  respring ($1) at $(date), SpringBoard was pid $before; waiting 40 s"
  sleep 40
  after="$(sb_pid)"
  echo "  SpringBoard pid before=$before after=$after"
  [[ -n "$after" && "$after" != "-" && "$after" != "$before" ]]
}

preflight_common() {
  ph 'uname -a' | grep -q M68AP || die "cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"
  for f in /usr/lib/libAccessibility.dylib /System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime \
           /System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility \
           /System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore \
           /System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices \
           /$AXB/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader /$APP/vot $VOT_LD; do
    ph "[ -e $f ]" || die "$f missing on the phone (Milestones 1-4 must be installed first)"
  done
}

if [[ "$MODE" == "--axserver" ]]; then
  step "axserver: preflight"
  preflight_common
  ph "[ -x /$SBAX/SpringBoard ] && [ -x /$UIKAX/UIKit ] && [ -x /$TPAX/TelephonyUIFramework ] && [ -x $TMP/votctl ] && [ -x $TMP/test_m5 ]" \
    || die "run scripts/m5_deploy.sh (install) first"
  ph "[ -e $TRIGGER ]" && die "VoiceOver is on (trigger file present); turn it off first"
  put "$B/test_m5" "$TMP/test_m5" && ph "chmod 755 $TMP/test_m5" || die "upload of test_m5 failed"   # the latest build
  ST0="$(ph "$TMP/votctl status")"; echo "$ST0"
  AXEN0="$(echo "$ST0" | sed -n 's/.*AccessibilityEnabled=\([0-9]\).*/\1/p' | head -1)"
  TRIPLE0="$(echo "$ST0" | sed -n 's/.*TripleClickChoice=\([0-9]\).*/\1/p')"
  ph "touch $TMP/ax-marker"
  SB0="$(sb_pid)"
  step "axserver: traces on, application accessibility ON, $(date)"
  traces_on
  ph "$TMP/votctl appax on"; sleep 8
  SB1="$(sb_pid)"
  echo "  SpringBoard pid before=$SB0 after=$SB1"
  if [[ "$SB1" != "$SB0" ]]; then
    sleep 30; traces_show; show_crashes $TMP/ax-marker
    die "SpringBoard restarted when application accessibility came on (see above)"
  fi
  traces_show
  step "axserver: test_m5 as mobile, then as root in the accessibility group"
  PIDS="$(app_pids)"
  echo "  SpringBoard $SB1, UIKit applications: ${PIDS:-none}"
  ph "su mobile -c '$TMP/test_m5 --sb-pid $SB1 --pids ${PIDS:-0}' 2>&1; echo \"test_m5 (mobile) exit=\$?\""
  ph "$TMP/test_m5 --sb-pid $SB1 --as-accessibility-group 2>&1 | grep -E 'PASS|FAIL|done'; echo \"test_m5 (root) exit=\$?\""
  step "axserver: test_m4 (the M5 build) from inside VoiceOverTouch.app, muted"
  put "$B/test_m4" "/$APP/test_m4" || die "upload of test_m4 failed"
  ph "cd /$APP && ./test_m4 2>&1 | grep -E 'FAIL|AX from|system_wide|test_m4 done'; rm -f /$APP/test_m4"
  step "axserver: muted vot run as mobile (vot -q -n) for 15 s: SpringBoard registration, AX observer, touch capture on and off"
  ph ": > $VOTDBG.log; : > $M5DBG.log"
  ph "su mobile -c '/$APP/vot -q -n > $TMP/vot_muted.log 2>&1 < /dev/null &' ; sleep 15; killall -0 vot 2>/dev/null && echo 'vot still running after 15 s: good' || echo 'vot NOT running after 15 s'; killall vot 2>/dev/null; sleep 2; killall -9 vot 2>/dev/null; echo '--- vot output:'; cat $TMP/vot_muted.log"
  sleep 3
  traces_show
  echo "  SpringBoard pid $(sb_pid) (was $SB0)"
  step "axserver: application accessibility OFF; AccessibilityEnabled and Triple-click Home as before"
  ph "$TMP/votctl appax off; sleep 3"
  # libAccessibility recomputes AccessibilityEnabled when application accessibility goes off, and the
  # M3 loader (Triple-click Home) loads at launch only while it is true: put both back as they were.
  # With Triple-click Home set (TripleClickChoice non-zero), AccessibilityEnabled must be true at the
  # respring or the loader does not load and Triple-click Home is gone (M4 finding; --stage did this).
  if [[ "$AXEN0" == "1" || ( -n "$TRIPLE0" && "$TRIPLE0" != "0" ) ]]; then
    ph "$TMP/votctl status | grep -q 'AccessibilityEnabled=1' || $TMP/votctl axenabled on"
  fi
  case "$TRIPLE0" in
    1) ph "$TMP/votctl status | grep -q 'TripleClickChoice=1' || $TMP/votctl tripleclick voiceover" ;;
  esac
  ph "$TMP/votctl status"
  step "axserver: one respring for a clean SpringBoard (bundles not loaded again until VoiceOver comes on)"
  traces_on
  respring_wait axoff || echo "  WARNING: SpringBoard did not come back with a new pid within 40 s"
  sleep 15
  SB2="$(sb_pid)"
  echo "  SpringBoard pid 15 s later: $SB2"
  echo "  --- loader trace after the respring:"; ph "cat $M3DBG.log 2>/dev/null"
  if [[ "$TRIPLE0" == "1" ]]; then
    ph "grep -q 'com.apple.springboard.*triple-click 1' $M3DBG.log" \
      && echo "PASS: SpringBoard's AccessibilitySettingsLoader reports triple-click 1 (Triple-click Home -> VoiceOver works)" \
      || echo "FAIL: the loader did not report triple-click 1 after the respring (see above)"
  fi
  echo "  crash reports since the start:"; show_crashes $TMP/ax-marker
  ph "$TMP/votctl status; launchctl list | grep -w com.apple.VoiceOverTouch"
  echo "  traces left ON for the next VoiceOver session: $M5DBG.log, $VOTDBG.log, $M3DBG.log (remove the flag files to stop them)"
  echo "DONE (axserver). Report: $REPORT"
  exit 0
fi

if [[ "$MODE" == "--live" ]]; then
  step "live: preflight"
  preflight_common
  ph "[ -x /$SBAX/SpringBoard ] && [ -x /$UIKAX/UIKit ] && [ -x /$TPAX/TelephonyUIFramework ] && [ -x $TMP/votctl ]" || die "run scripts/m5_deploy.sh (install) first"
  ph "[ -e $TRIGGER ]" && die "VoiceOver is already on (trigger file present)"
  if [[ -n "$LIVE_MIN" ]] && ! [[ "$LIVE_MIN" =~ ^[0-9]+$ && "$LIVE_MIN" -ge 1 && "$LIVE_MIN" -le 30 ]]; then
    die "--live takes minutes from 1 to 30 (got '$LIVE_MIN')"
  fi
  ph "cp -p $PREF $TMP/prefs_before_live.plist; $TMP/votctl status"
  get "$PREF" "$B/accessibility_prefs_before_live_$STAMP.plist" 2>/dev/null
  ph "touch $TMP/live-marker"
  if ! ph "launchctl list" | grep -qw com.apple.VoiceOverTouch; then
    ph "launchctl load $VOT_LD" || die "launchctl load $VOT_LD failed"
    echo "  loaded $VOT_LD into launchd (RunAtLoad false: nothing starts yet)"
  fi
  SB0="$(sb_pid)"
  step "live: traces on"
  traces_on
  if [[ -n "$LIVE_MIN" ]]; then
    ph "$TMP/votctl confirm"
    echo "  usage confirmed: VoiceOver stays on for $LIVE_MIN minute(s), then this script turns it off"
  else
    ph "$TMP/votctl unconfirm"
    echo "  usage unconfirmed: SpringBoard shows the confirmation alert; vot turns VoiceOver off after 30 s"
  fi
  step "live: VoiceOver on (votctl on), $(date)"
  ph "$TMP/votctl on"
  LIMIT=$(( ${LIVE_MIN:-0} * 60 + 50 ))
  START=$(date +%s); PIDS=""; LAST=""; RELAUNCHES=0
  while :; do
    sleep 3
    NOW=$(( $(date +%s) - START ))
    P="$(vot_pid)"
    if [[ -n "$P" && "$P" != "-" && "$P" != "$LAST" ]]; then
      [[ -n "$LAST" && "$LAST" != "-" ]] && RELAUNCHES=$((RELAUNCHES+1))
      PIDS="$PIDS $P"; LAST="$P"; echo "  t=${NOW}s vot running, pid $P"
    elif [[ ( -z "$P" || "$P" == "-" ) && -n "$LAST" && "$LAST" != "-" ]]; then
      echo "  t=${NOW}s vot exited (was pid $LAST)"; LAST="-"
    fi
    if (( RELAUNCHES > 2 )); then echo "  vot relaunched $RELAUNCHES times: VoiceOver off now"; ph "$TMP/votctl off"; break; fi
    if ! ph "[ -e $TRIGGER ]" && [[ "$LAST" == "-" || -z "$LAST" ]] && (( NOW > 6 )); then
      echo "  t=${NOW}s VoiceOver off and vot gone"; break
    fi
    if (( NOW > LIMIT )); then echo "  t=${NOW}s time is up: VoiceOver off"; ph "$TMP/votctl off"; sleep 6; break; fi
  done
  echo "  vot pids seen:${PIDS:- none}; relaunches $RELAUNCHES; SpringBoard pid before=$SB0 now=$(sb_pid)"
  traces_show
  step "live: put the accessibility preferences back"
  ph "[ -e $TRIGGER ] && $TMP/votctl off; sleep 2; cp -p $TMP/prefs_before_live.plist $PREF && chown mobile:mobile $PREF && chmod 600 $PREF; $TMP/votctl status"
  traces_off
  echo "  crash reports since the start:"; show_crashes $TMP/live-marker
  echo "Heard and felt? A person at the phone should report: \"VoiceOver on.\", then what touching icons,"
  echo "the status bar and the lock-screen slider spoke, whether a double-tap opened what was spoken,"
  echo "and whether flicks moved between items. SpringBoard stays loaded with the bundles until the next"
  echo "respring (scripts/m5_restore.sh resprings)."
  echo "DONE (live). Report: $REPORT"
  exit 0
fi

step "1. build, sign and stage"
scripts/build_m5.sh || die "build_m5.sh failed (see above)"
for f in "$STAGE/$SBAX/Info.plist" "$STAGE/$UIKAX/Info.plist" "$STAGE/$TPAX/Info.plist" \
         "$STAGE/$SBAX/English.lproj/Accessibility.strings" "$STAGE/$UIKAX/English.lproj/Accessibility.strings"; do
  [[ -f "$f" ]] || die "3GS resource $f not staged (vot/3gs_3.1.3 missing?)"
done
for f in "$STAGE/$SBAX/SpringBoard" "$STAGE/$UIKAX/UIKit" "$STAGE/$TPAX/TelephonyUIFramework" "$STAGE/$APP/vot" \
         "$B/test_m5" "$B/test_m4" "$B/votctl"; do
  [[ -f "$f" ]] || die "$f was not built"
  otool -l "$f" | grep -q LC_CODE_SIGNATURE || die "$f is not signed (set LDID to an ldid binary)"
done
echo "  all binaries built and signed"

step "2. preflight"
preflight_common
ph 'uname -a; df -k /'
NEED_KB=$(( $(du -sk "$STAGE/$SBAX" | cut -f1) + $(du -sk "$STAGE/$UIKAX" | cut -f1) + $(du -sk "$STAGE/$TPAX" | cut -f1) + 2048 ))
FREE_KB="$(ph 'df -k /' | sed -n 2p | tr -s ' ' | cut -d' ' -f4)"
[[ "${FREE_KB:-0}" -gt "$NEED_KB" ]] || die "not enough space on /: ${FREE_KB} KB free, need ${NEED_KB} KB"
echo "  free ${FREE_KB} KB, need ${NEED_KB} KB"
ph "[ -e $TRIGGER ]" && die "VoiceOver trigger file exists; turn VoiceOver off first"
P="$(vot_pid)"; [[ -z "$P" || "$P" == "-" ]] || die "vot is running under launchd (pid $P)"
ph "killall -0 vot 2>/dev/null" && die "a vot process is running"
ph "rm -rf $TMP; mkdir -p $TMP; chmod 1777 $TMP; touch $TMP/marker"
put "$B/votctl" "$TMP/votctl" && ph "chmod 755 $TMP/votctl" || die "upload of votctl failed"
STATUS="$(ph "$TMP/votctl status")"; echo "$STATUS"
# Application accessibility must be off while the bundles are installed, so nothing loads them
# until --axserver switches it on.
if echo "$STATUS" | grep -q 'ApplicationAccessibilityEnabled=1'; then
  echo "  application accessibility is on: switching it off before installing"
  ph "$TMP/votctl appax off"; sleep 2; ph "$TMP/votctl status"
fi

FILES=(
  "/$SBAX/SpringBoard|$STAGE/$SBAX/SpringBoard|755"
  "/$UIKAX/UIKit|$STAGE/$UIKAX/UIKit|755"
  "/$TPAX/TelephonyUIFramework|$STAGE/$TPAX/TelephonyUIFramework|755"
  "/$APP/vot|$STAGE/$APP/vot|755"
)
for rel in "$SBAX" "$UIKAX" "$TPAX"; do
  bin="$(basename "$rel" .axbundle)"
  while IFS= read -r f; do
    FILES+=("/$rel/$f|$STAGE/$rel/$f|644")
  done < <(cd "$STAGE/$rel" && find . -type f ! -name "$bin" ! -name .DS_Store | sed 's|^\./||')
done
echo "  ${#FILES[@]} files to install"

step "3. back up anything that will be overwritten"
ABSENT=backups/phone/m5_absent_before.txt
backup() { # <phone path>
  local p="$1"
  grep -qxF "absent $p" "$ABSENT" 2>/dev/null && return
  if ph "[ -e '$p' ]"; then
    if [[ ! -e "backups/phone$p" ]]; then
      mkdir -p "backups/phone$(dirname "$p")"
      get "$p" "backups/phone$p" || die "backup of $p failed"
      echo "  backed up $p"
    fi
    ph "[ -e '$p.vot2g-backup' ] || cp -p '$p' '$p.vot2g-backup'"
  else
    echo "absent $p" >> "$ABSENT"
  fi
}
for entry in "${FILES[@]}"; do backup "${entry%%|*}"; done
# Milestone 4's vot is the file M5 replaces: keep a named copy as well.
if [[ ! -f backups/phone/m5_m4_vot ]] && ph "[ -e /$APP/vot ]"; then
  get "/$APP/vot" backups/phone/m5_m4_vot && echo "  saved Milestone 4's vot as backups/phone/m5_m4_vot ($(shasum -a 256 backups/phone/m5_m4_vot | cut -c1-16)...)"
fi
if [[ ! -f backups/phone/m5_accessibility_prefs_before.plist ]]; then
  get "$PREF" backups/phone/m5_accessibility_prefs_before.plist || die "could not save $PREF"
  ph "[ -e $PREF.m5-before ] || cp -p $PREF $PREF.m5-before"
  echo "  saved $PREF (as backups/phone/m5_accessibility_prefs_before.plist and $PREF.m5-before)"
fi
echo "  $(grep -c . "$ABSENT" 2>/dev/null || echo 0) paths recorded as new in $ABSENT"

step "4. install"
installed=0; same=0
for entry in "${FILES[@]}"; do
  IFS='|' read -r dest src mode <<< "$entry"
  name="$(echo "$dest" | sed 's|/|_|g')"
  put "$src" "$TMP/$name" || die "upload of $src failed"
  r="$(ph "if [ -e '$dest' ] && cmp -s '$TMP/$name' '$dest'; then echo same; else mkdir -p \"\$(dirname '$dest')\" && cp '$TMP/$name' '$dest' && chown root:wheel '$dest' && chmod $mode '$dest' && echo installed; fi; rm -f '$TMP/$name'")" \
    || die "install of $dest failed"
  if [[ "$r" == installed ]]; then installed=$((installed+1)); else same=$((same+1)); fi
done
ph "chmod 755 /$AXB /$SBAX /$UIKAX /$TPAX; find /$SBAX /$UIKAX /$TPAX -type d -exec chmod 755 {} \\;; df -k /"
echo "  installed $installed, unchanged $same"
put "$B/test_m5" "$TMP/test_m5" && ph "chmod 755 $TMP/test_m5" \
  || die "upload of test_m5 failed"
echo "  phone hashes (compare with stage/rootfs):"
ph "for f in /$SBAX/SpringBoard /$UIKAX/UIKit /$TPAX/TelephonyUIFramework /$APP/vot; do ls -l \$f; openssl dgst -sha256 \$f; done"
for f in "$STAGE/$SBAX/SpringBoard" "$STAGE/$UIKAX/UIKit" "$STAGE/$TPAX/TelephonyUIFramework" "$STAGE/$APP/vot"; do
  echo "  stage $(shasum -a 256 "$f" | cut -c1-16)... $(stat -f %z "$f") bytes $f"
done

step "5. one respring with application accessibility off: the bundles are installed but not loaded"
# As M4 --stage: with Triple-click Home set, AccessibilityEnabled must be true at the respring, or the
# M3 loader (which handles Triple-click Home) is not loaded afterwards.
ph "$TMP/votctl status | grep -q 'TripleClickChoice=0' || $TMP/votctl status | grep -q 'AccessibilityEnabled=1' || $TMP/votctl axenabled on"
ph "$TMP/votctl status"
ph "touch $TMP/install-marker"
respring_wait install || die "SpringBoard did not come back after the respring (nothing new should be loaded!)"
sleep 20
echo "  SpringBoard pid 20 s later: $(sb_pid)"
echo "  crash reports since the install:"; show_crashes $TMP/install-marker

step "6. vot -v (as mobile): the M5 vot loads its 16 libraries"
ph "su mobile -c '/$APP/vot -v' 2>&1; echo \"vot -v exit=\$?\""
ph "df -k /"
echo
echo "DONE (install). Next: scripts/m5_deploy.sh --axserver (silent), then --live with a person at the phone."
echo "Report: $REPORT"
