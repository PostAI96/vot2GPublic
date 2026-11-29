#!/usr/bin/env bash
# VOT2G Milestone 4 on the iPhone 2G (iproxy 2222:22, or VOT2G_PHONE_HOST / VOT2G_PHONE_PORT):
#
#   scripts/m4_deploy_and_test.sh          install + silent checks (nothing is spoken)
#   scripts/m4_deploy_and_test.sh --stage  stage Stephen's own test: launchd job loaded, Triple-click Home
#                                          -> VoiceOver, debug traces on, one respring (VoiceOver stays off)
#   scripts/m4_deploy_and_test.sh --checks the silent checks again, without reinstalling
#   scripts/m4_deploy_and_test.sh --axserver   silent: application accessibility on and off again,
#                                          to see SpringBoard start its AX server and vot reach it
#   scripts/m4_deploy_and_test.sh --live   the audible test: VoiceOver on, "VoiceOver on.", then the
#                                          30 s auto-off says "VoiceOver off." (run after the first)
#
# Default run, stopping at the first failure:
#   1. build + sign (scripts/build_m4.sh, which also runs the static checks) and stage the 3GS
#      resources (scripts/stage_m4_resources.sh);
#   2. preflight: M68AP, free space, VoiceOver off (no trigger file), no vot running, the
#      Milestone 3 pieces vot links against present;
#   3. back up every phone file it will overwrite (backups/phone/<path> and <path>.vot2g-backup);
#      files that did not exist are listed in backups/phone/m4_absent_before.txt; the current
#      com.apple.Accessibility.plist is saved as backups/phone/m4_accessibility_prefs_before.plist;
#   4. install ScreenReaderCore.framework, the framework Info.plists and VoiceOverTouch.app
#      (identical files are skipped);
#   5. test_m4, run from inside VoiceOverTouch.app (speech and sound muted, nothing heard);
#   6. `vot -v` as mobile: the binary loads all 16 libraries and exits;
#   7. a muted vot run as mobile (-q -n) for 12 s, then killed: bootstrap, AX observer on
#      SpringBoard and the output pipeline run, without sound; SpringBoard must survive.
# No respring: vot is a separate process; nothing here is loaded into SpringBoard.
#
# --live (one launchd start of vot):
#   loads com.apple.VoiceOverTouch.plist into launchd if needed, then `votctl on` (what Settings
#   does). launchd starts vot, which says "VoiceOver on."; usage is left unconfirmed, so after 30 s
#   vot turns VoiceOver off itself, says "VoiceOver off." and exits. If vot is relaunched more than
#   twice (crash loop) or still runs after 50 s, the script turns VoiceOver off at once. Afterwards
#   the accessibility preferences are put back as they were before the test.
#
# Everything goes to one report, build/m4/phone_report_<time>.txt. scripts/m4_restore.sh undoes it.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
MODE="${1:-install}"
cd "$ROOT" || exit 1

STAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p build/m4 backups/phone
REPORT="$ROOT/build/m4/phone_report_${MODE#--}_$STAMP.txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 4 ($MODE), $(date), repo $(git -C "$ROOT" log --oneline -1 2>/dev/null)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m4-%r@%h-%p" -o ControlPersist=900
          -o ConnectTimeout=15 -o ServerAliveInterval=10)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
ph() { ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
get() { scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$HOST:$1" "$2"; }
die() { echo "STOPPED: $*"; echo "Report: $REPORT"; exit 1; }
step() { echo; echo "=== $*"; }

TMP=/var/tmp/vot2g_m4
APP=System/Library/CoreServices/VoiceOverTouch.app
SRC_FW=System/Library/PrivateFrameworks/ScreenReaderCore.framework
AX_FW=System/Library/PrivateFrameworks/AXRuntime.framework
VOT_LD=/System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
TRIGGER=/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
DBG=/var/tmp/vot2g-m4-debug   # flag for vot's VOT2G debug trace ($DBG.log)
STAGE="$ROOT/stage/rootfs"

vot_pid() { ph "launchctl list" | grep -w com.apple.VoiceOverTouch | cut -f1; }
sb_pid() { ph "launchctl list" | grep -w com.apple.SpringBoard | cut -f1; }

if [[ "$MODE" == "--stage" ]]; then
  # Stages the live test for Stephen without switching VoiceOver on: Triple-click Home -> VoiceOver.
  # Settings > General > Accessibility > Triple-click Home writes TripleClickChoice (1 = VoiceOver) in
  # mobile's com.apple.Accessibility prefs and posts com.apple.accessibility.triplehome.status; the
  # AccessibilitySettingsLoader in SpringBoard (TripleHomeController) then puts its tap on SpringBoard's
  # stock button handler (-[SpringBoard _accessibilitySetEventTapCallback:]), and a third Home press
  # within 0.3 s toggles VoiceOver (marking its use as confirmed, as the 3GS does).
  ID=/System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
  M3DBG=/var/tmp/vo2g-m3-debug
  step "stage: preflight and file check"
  ph 'uname -a' | grep -q M68AP || die "cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"
  ph "[ -e $TRIGGER ]" && die "VoiceOver is on (trigger file present); turn it off first"
  for pair in "/$APP/vot|$STAGE/$APP/vot" "/$SRC_FW/ScreenReaderCore|$STAGE/$SRC_FW/ScreenReaderCore"; do
    dest="${pair%%|*}"; src="${pair#*|}"
    want="$(shasum -a 256 "$src" | cut -c1-64)"
    got="$(ph "openssl dgst -sha256 $dest" | sed 's/.*= //')"
    [[ "$got" == "$want" ]] || die "$dest on the phone ($got) differs from $src ($want): run the install first"
    echo "  $dest = stage (${want:0:16})"
  done
  NFILES="$(ph "find /$APP -type f | grep -c .")"
  WANT_FILES="$(cd "$STAGE/$APP" && find . -type f ! -name .DS_Store | grep -c .)"
  [[ "$NFILES" == "$WANT_FILES" ]] || die "VoiceOverTouch.app has $NFILES files on the phone, $WANT_FILES staged"
  ph "[ -e /$SRC_FW/Info.plist ] && [ -e /$AX_FW/Info.plist ] && [ -e $ID ] && [ -e /usr/lib/libAccessibility.dylib ]" \
    || die "a framework Info.plist, the LaunchDaemon or libAccessibility is missing"
  echo "  VoiceOverTouch.app: $NFILES files, as staged; framework Info.plists, LaunchDaemon and M3 pieces present"
  ph "mkdir -p $TMP; chmod 1777 $TMP" && put "$ROOT/build/m4/votctl" "$TMP/votctl" && ph "chmod 755 $TMP/votctl" || die "votctl upload failed"
  ph "$TMP/votctl status"

  step "stage: back up the accessibility prefs"
  if [[ ! -f backups/phone/m4_accessibility_prefs_before_stage.plist ]]; then
    get "$PREF" backups/phone/m4_accessibility_prefs_before_stage.plist || die "could not save $PREF"
  fi
  ph "[ -e $PREF.vot2g-stage-backup ] || cp -p $PREF $PREF.vot2g-stage-backup; ls -l $PREF $PREF.vot2g-stage-backup"

  step "stage: launchd job (RunAtLoad false: nothing starts until the trigger file appears)"
  if ! ph "launchctl list" | grep -qw com.apple.VoiceOverTouch; then
    ph "launchctl load $ID" || die "launchctl load $ID failed"
  fi
  echo "  $(ph "launchctl list" | grep -w com.apple.VoiceOverTouch)"

  step "stage: Triple-click Home -> VoiceOver (TripleClickChoice 1)"
  # UIKit loads the loader only when AccessibilityEnabled is true at launch, and libAccessibility clears
  # it whenever VoiceOver goes off with nothing else on; so after a reboot following a VoiceOver-off,
  # running --stage again puts it back (as Milestone 3 did) before the respring.
  ph "$TMP/votctl status | grep -q 'AccessibilityEnabled=1' || $TMP/votctl axenabled on"
  ph "$TMP/votctl tripleclick voiceover"
  ph "touch $M3DBG; : > $M3DBG.log; chmod 666 $M3DBG.log; touch $DBG; : > $DBG.log; chmod 666 $DBG.log; touch $TMP/stage-marker"
  echo "  debug traces on: $M3DBG.log (the loader in SpringBoard) and $DBG.log (vot)"

  step "stage: one respring so SpringBoard's loader starts fresh and logs its triple-click state"
  SB_BEFORE="$(sb_pid)"
  ph "killall SpringBoard"
  echo "  respring at $(date)"
  SB_AFTER=""
  for i in $(seq 1 12); do
    sleep 5
    P="$(sb_pid)"
    if [[ -n "$P" && "$P" != "-" && "$P" != "$SB_BEFORE" ]]; then SB_AFTER="$P"; break; fi
  done
  sleep 15
  echo "  SpringBoard pid before=$SB_BEFORE after=${SB_AFTER:-none}"
  echo "  --- loader log:"; ph "cat $M3DBG.log"
  CRASHES="$(ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/stage-marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null")"
  [[ -n "$CRASHES" ]] && echo "  new crash reports: $CRASHES"
  if [[ -z "$SB_AFTER" || "$(sb_pid)" != "$SB_AFTER" ]] || echo "$CRASHES" | grep -qi springboard; then
    echo "  SpringBoard did not come back cleanly: turning Triple-click Home off again and putting the prefs back"
    ph "$TMP/votctl tripleclick off; cp -p $PREF.vot2g-stage-backup $PREF; chown mobile:mobile $PREF; chmod 600 $PREF"
    die "respring failed; Triple-click Home switched off. Send this report."
  fi
  ph "grep -q 'com.apple.springboard.*triple-click 1' $M3DBG.log" \
    || die "SpringBoard's loader did not report triple-click 1 (see the log above)"
  echo "PASS: SpringBoard is back, its AccessibilitySettingsLoader reports triple-click 1"
  ph "$TMP/votctl status; launchctl list | grep -w com.apple.VoiceOverTouch"
  echo "DONE (stage). Report: $REPORT"
  exit 0
fi

if [[ "$MODE" == "--checks" ]]; then
  # The silent phone checks without reinstalling (test_m4, vot -v, a muted vot run).
  ph 'uname -a' | grep -q M68AP || die "cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"
  ph "[ -e $TRIGGER ]" && die "VoiceOver is on (trigger file present)"
  ph "mkdir -p $TMP; chmod 1777 $TMP; touch $TMP/checks-marker"
  SB_BEFORE="$(sb_pid)"
  step "checks: test_m4 (from inside VoiceOverTouch.app; speech and sound muted)"
  put "$ROOT/build/m4/test_m4" "/$APP/test_m4" || die "upload of test_m4 failed"
  ph "cd /$APP && ./test_m4 > $TMP/test_m4.txt 2>&1; echo \"test_m4 exit=\$?\"; rm -f /$APP/test_m4"
  ph "cat $TMP/test_m4.txt"
  step "checks: vot -v (as mobile)"
  ph "su mobile -c '/$APP/vot -v' 2>&1; echo \"vot -v exit=\$?\""
  step "checks: muted vot run as mobile (vot -q -n) for 12 s"
  ph "[ -e $DBG ] && cp -p $DBG.log $TMP/dbg_keep.log; touch $DBG; : > $DBG.log; chmod 666 $DBG.log"
  ph "su mobile -c '/$APP/vot -q -n > $TMP/vot_muted.log 2>&1 < /dev/null &' ; sleep 12; killall -0 vot 2>/dev/null && echo 'vot still running after 12 s: good' || echo 'vot NOT running after 12 s'; killall vot 2>/dev/null; sleep 1; killall -9 vot 2>/dev/null; cat $TMP/vot_muted.log"
  echo "  --- vot trace (first lines):"; ph "grep -m 4 VOT2G $DBG.log; : > $DBG.log"
  echo "  SpringBoard pid before=$SB_BEFORE after=$(sb_pid)"
  echo "  crash reports since the start:"
  ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/checks-marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"
  ph "$TMP/votctl status 2>/dev/null; df -k /"
  echo "DONE (checks). Report: $REPORT"
  exit 0
fi

if [[ "$MODE" == "--axserver" ]]; then
  # Silent: application accessibility on (VoiceOver stays off, vot does not start). UIKit starts the
  # AX server in every running app, SpringBoard's being the system-wide one; vot needs it.
  step "axserver: preflight"
  ph 'uname -a' | grep -q M68AP || die "cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"
  ph "[ -x /$APP/vot ] && [ -x $TMP/votctl ]" || die "run scripts/m4_deploy_and_test.sh (install) first"
  ph "[ -e $TRIGGER ]" && die "VoiceOver is on (trigger file present)"
  put "$ROOT/build/m4/test_m4" "$TMP/test_m4" && put "$ROOT/build/m4/votctl" "$TMP/votctl" && ph "chmod 755 $TMP/test_m4 $TMP/votctl"
  ph "touch $TMP/ax-marker; touch /var/tmp/vo2g-m3-debug; : > /var/tmp/vo2g-m3-debug.log; chmod 666 /var/tmp/vo2g-m3-debug.log"
  SB_BEFORE="$(sb_pid)"
  step "axserver: votctl appax on, $(date)"
  ph "$TMP/votctl appax on; sleep 5"
  SB_AFTER="$(sb_pid)"
  echo "  SpringBoard pid before=$SB_BEFORE after=$SB_AFTER"
  if [[ "$SB_AFTER" != "$SB_BEFORE" ]]; then
    ph "$TMP/votctl appax off"
    die "SpringBoard restarted when application accessibility came on: switched off again"
  fi
  ph "echo '  --- M3 loader log:'; cat /var/tmp/vo2g-m3-debug.log"
  step "axserver: test_m4 from inside VoiceOverTouch.app (root, then mobile)"
  ph "cp $TMP/test_m4 /$APP/test_m4; cd /$APP && ./test_m4 2>&1 | grep -E 'AX from|system_wide|test_m4 done'; su mobile -c ./test_m4 2>&1 | grep -E 'AX from|test_m4 done'; rm -f /$APP/test_m4"
  step "axserver: muted vot run as mobile (vot -q -n) for 12 s"
  ph "touch $DBG; : > $DBG.log; chmod 666 $DBG.log"
  ph "su mobile -c '/$APP/vot -q -n > $TMP/vot_muted.log 2>&1 < /dev/null &' ; sleep 12; killall -0 vot 2>/dev/null && echo 'vot still running after 12 s: good' || echo 'vot NOT running after 12 s'; killall vot 2>/dev/null; sleep 1; killall -9 vot 2>/dev/null; cat $TMP/vot_muted.log; echo '  --- vot trace:'; cat $DBG.log; rm -f $DBG $DBG.log"
  echo "  SpringBoard pid $(sb_pid)"
  step "axserver: votctl appax off"
  ph "$TMP/votctl appax off; sleep 3; rm -f /var/tmp/vo2g-m3-debug /var/tmp/vo2g-m3-debug.log"
  echo "  SpringBoard pid before=$SB_BEFORE now=$(sb_pid)"
  echo "  crash reports since the start:"
  ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/ax-marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"
  echo "DONE (axserver). Report: $REPORT"
  exit 0
fi

if [[ "$MODE" == "--live" ]]; then
  step "live: preflight"
  ph 'uname -a' | grep -q M68AP || die "cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"
  ph "[ -x /$APP/vot ] && [ -x $TMP/votctl ]" || die "run scripts/m4_deploy_and_test.sh (install) first"
  ph "[ -e $TRIGGER ]" && die "VoiceOver is already on (trigger file present)"
  ph "cp -p $PREF $TMP/prefs_before_live.plist 2>/dev/null; $TMP/votctl status"
  get "$PREF" "build/m4/accessibility_prefs_before_live_$STAMP.plist" 2>/dev/null
  ph "touch $TMP/live-marker"
  SB_BEFORE="$(sb_pid)"
  if ! ph "launchctl list" | grep -qw com.apple.VoiceOverTouch; then
    ph "launchctl load $VOT_LD" || die "launchctl load $VOT_LD failed"
    echo "  loaded $VOT_LD into launchd (RunAtLoad false: nothing starts yet)"
  fi
  echo "  launchd: $(ph "launchctl list" | grep -w com.apple.VoiceOverTouch)"

  ph "touch $DBG; : > $DBG.log; chmod 666 $DBG.log"
  step "live: VoiceOver on (votctl on), $(date)"
  ph "$TMP/votctl on"
  START=$(date +%s); PIDS=""; LAST=""; RELAUNCHES=0
  while :; do
    sleep 2
    NOW=$(( $(date +%s) - START ))
    P="$(vot_pid)"
    if [[ -n "$P" && "$P" != "-" && "$P" != "$LAST" ]]; then
      [[ -n "$LAST" && "$LAST" != "-" ]] && RELAUNCHES=$((RELAUNCHES+1))
      PIDS="$PIDS $P"; LAST="$P"
      echo "  t=${NOW}s vot running, pid $P"
    elif [[ ( -z "$P" || "$P" == "-" ) && -n "$LAST" && "$LAST" != "-" ]]; then
      echo "  t=${NOW}s vot exited (was pid $LAST)"; LAST="-"
    fi
    if (( RELAUNCHES > 2 )); then
      echo "  vot relaunched $RELAUNCHES times: turning VoiceOver off now"; ph "$TMP/votctl off"; break
    fi
    if ! ph "[ -e $TRIGGER ]" && [[ "$LAST" == "-" || -z "$LAST" ]] && (( NOW > 4 )); then
      echo "  t=${NOW}s VoiceOver off and vot gone"; break
    fi
    if (( NOW > 50 )); then
      echo "  t=${NOW}s vot still running after 50 s: turning VoiceOver off"; ph "$TMP/votctl off"; sleep 6; break
    fi
  done
  echo "  vot pids seen:${PIDS:- none}; relaunches $RELAUNCHES"
  echo "  --- vot's VOT2G debug trace:"
  ph "cat $DBG.log; rm -f $DBG $DBG.log"
  ph "$TMP/votctl status"
  echo "  SpringBoard pid before=$SB_BEFORE after=$(sb_pid)"
  echo "  crash reports since the start:"
  ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/live-marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"
  for f in $(ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/live-marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"); do
    get "$f" "build/m4/$(basename "$f")" && plutil -extract description raw "build/m4/$(basename "$f")" 2>/dev/null | sed -n '1,45p'
  done
  step "live: put the accessibility preferences back as before the test"
  ph "[ -e $TRIGGER ] && $TMP/votctl off; cp -p $TMP/prefs_before_live.plist $PREF && chown mobile:mobile $PREF && chmod 600 $PREF; $TMP/votctl status"
  echo "Heard? A person at the phone should have heard \"VoiceOver on.\" and, about 30 s later, \"VoiceOver off.\""
  echo "DONE (live). Report: $REPORT"
  exit 0
fi

step "1. build, sign and stage"
scripts/build_m4.sh || die "build_m4.sh failed (see above)"
scripts/stage_m4_resources.sh || die "stage_m4_resources.sh failed"
[[ -f "$STAGE/$APP/English.lproj/VOTLocalizedStrings.strings" ]] || die "3GS VoiceOverTouch.app resources not staged (vot/3gs_3.1.3 missing?)"
for f in "$STAGE/$APP/vot" "$STAGE/$SRC_FW/ScreenReaderCore" "$ROOT/build/m4/test_m4" "$ROOT/build/m4/votctl"; do
  otool -l "$f" | grep -q LC_CODE_SIGNATURE || die "$f is not signed (set LDID to an ldid binary)"
done
echo "  all binaries signed"

step "2. preflight"
ph 'uname -a; df -k /' || die "cannot reach the phone at $HOST port $PORT"
ph 'uname -a' | grep -q M68AP || die "this is not the iPhone 2G (M68AP)"
NEED_KB=$(( $(du -sk "$STAGE/$APP" | cut -f1) + $(du -sk "$STAGE/$SRC_FW" | cut -f1) + 2048 ))
FREE_KB="$(ph 'df -k /' | sed -n 2p | tr -s ' ' | cut -d' ' -f4)"
[[ "${FREE_KB:-0}" -gt "$NEED_KB" ]] || die "not enough space on /: ${FREE_KB} KB free, need ${NEED_KB} KB"
echo "  free ${FREE_KB} KB, need ${NEED_KB} KB"
ph "[ -e $TRIGGER ]" && die "VoiceOver trigger file exists; turn VoiceOver off first"
P="$(vot_pid)"; [[ -z "$P" || "$P" == "-" ]] || die "vot is already running (pid $P)"
ph "killall -0 vot 2>/dev/null" && die "a vot process is running"
for f in /usr/lib/libAccessibility.dylib /$AX_FW/AXRuntime /System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices; do
  ph "[ -e $f ]" || die "$f missing on the phone (Milestones 2B/3)"
done
ph "rm -rf $TMP; mkdir -p $TMP; chmod 1777 $TMP; touch $TMP/marker"   # mobile writes the muted run's log here

FILES=(
  "/$SRC_FW/ScreenReaderCore|$STAGE/$SRC_FW/ScreenReaderCore|755"
  "/$SRC_FW/Info.plist|$STAGE/$SRC_FW/Info.plist|644"
  "/$AX_FW/Info.plist|$STAGE/$AX_FW/Info.plist|644"
  "/$APP/vot|$STAGE/$APP/vot|755"
)
while IFS= read -r f; do
  FILES+=("/$APP/$f|$STAGE/$APP/$f|644")
done < <(cd "$STAGE/$APP" && find . -type f ! -name vot ! -name .DS_Store | sed 's|^\./||')
echo "  ${#FILES[@]} files to install"

step "3. back up anything that will be overwritten"
ABSENT=backups/phone/m4_absent_before.txt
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
if [[ ! -f backups/phone/m4_accessibility_prefs_before.plist ]]; then
  get "$PREF" backups/phone/m4_accessibility_prefs_before.plist || die "could not save $PREF"
  ph "[ -e $PREF.m4-before ] || cp -p $PREF $PREF.m4-before"
  echo "  saved $PREF (as backups/phone/m4_accessibility_prefs_before.plist and $PREF.m4-before)"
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
ph "chmod 755 /$SRC_FW /$APP; find /$APP -type d -exec chmod 755 {} \\;; df -k /"
echo "  installed $installed, unchanged $same"
put "$ROOT/build/m4/votctl" "$TMP/votctl" && ph "chmod 755 $TMP/votctl" || die "upload of votctl failed"

step "5. test_m4 (from inside VoiceOverTouch.app; speech and sound muted)"
SB_BEFORE="$(sb_pid)"
put "$ROOT/build/m4/test_m4" "/$APP/test_m4" || die "upload of test_m4 failed"
ph "cd /$APP && ./test_m4 2>&1; echo \"test_m4 exit=\$?\"; rm -f /$APP/test_m4"

step "6. vot -v (as mobile)"
ph "su mobile -c '/$APP/vot -v' 2>&1; echo \"vot -v exit=\$?\""

step "7. muted vot run as mobile (vot -q -n) for 12 s"
ph "$TMP/votctl status"
ph "touch $DBG; : > $DBG.log; chmod 666 $DBG.log"
ph "su mobile -c '/$APP/vot -q -n > $TMP/vot_muted.log 2>&1 < /dev/null &' ; sleep 12; killall -0 vot 2>/dev/null && echo 'vot still running after 12 s: good' || echo 'vot NOT running after 12 s'; killall vot 2>/dev/null; sleep 1; killall -9 vot 2>/dev/null; echo '--- vot output:'; cat $TMP/vot_muted.log"
ph "$TMP/votctl status"
echo "  --- vot's VOT2G debug trace:"
ph "cat $DBG.log; rm -f $DBG $DBG.log"
echo "  SpringBoard pid before=$SB_BEFORE after=$(sb_pid)"

step "8. crash reports"
for f in $(ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $TMP/marker -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"); do
  echo "--- $f"
  get "$f" "build/m4/$(basename "$f")" && plutil -extract description raw "build/m4/$(basename "$f")" 2>/dev/null | sed -n '1,45p'
done
ph "df -k /"
echo
echo "DONE (install). votctl stays in $TMP for --live. Report: $REPORT"
