#!/usr/bin/env bash
# VOT2G Milestone 6 on the iPhone 2G, on top of an installed Milestone 5 (scripts/m5_deploy.sh).
# NOT RUN YET: Stephen tests M5 first; the coordinator confirms the time with him before any M6 deploy.
#
#   scripts/m6_deploy.sh [--respring]   install, silent: the complete UIKit.axbundle (replaces M5's) and
#                                       every M6 app/framework bundle staged under
#                                       stage/rootfs/System/Library/AccessibilityBundles, with their
#                                       3GS resources. New files are added; a replaced file is written
#                                       next to the old one and renamed over it, so a process that has
#                                       the old bundle mapped keeps running. Apps load their bundle the
#                                       next time they launch; --respring makes that happen at once for
#                                       SpringBoard and the background apps (VoiceOver must be off).
#   scripts/m6_deploy.sh --checks       silent, read-only: test_m6 as mobile against the running apps
#                                       (needs application accessibility on, e.g. VoiceOver on), plus
#                                       the bundle and app traces. Changes nothing.
#   scripts/m6_deploy.sh --axserver     silent load test with VoiceOver off: application accessibility
#                                       on, test_m6 and test_m5, off again, AccessibilityEnabled /
#                                       Triple-click Home put back, one respring.
#   scripts/m6_deploy.sh --profile [M]  RAM and CPU of SpringBoard, vot, voiced and the running apps for
#                                       M minutes (default 2, at 5 s): build/m6/profile_<time>.csv. Run it
#                                       once with VoiceOver off and once with it on to compare.
#
# VOT2G_M6_BUNDLES="A B ..." limits an install to those bundles (for example the app-name checkpoint
# alone, leaving M5's UIKit.axbundle in place).
#
# Safety, as in M5: backups before overwrite (backups/phone/<path>, <path>.vot2g-backup on the phone,
# new paths in backups/phone/m6_absent_before.txt). scripts/m6_restore.sh undoes all of it. SSH
# settings as m5_deploy.sh (VOT2G_PHONE_HOST, VOT2G_PHONE_PORT, VOT2G_SSH_OPTS_EXTRA,
# VOT2G_SSH_WRAP). Every SSH call stays well under 60 s.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
MODE="${1:-install}"
ARG2="${2:-}"
# Anything else would fall through to the install, which writes to the phone.
case "$MODE" in
  install|--respring|--checks|--profile|--axserver) ;;
  *) echo "STOPPED: unknown mode $MODE (use no argument or --respring for the install, --checks, --profile or --axserver)"; exit 64 ;;
esac
cd "$ROOT" || exit 1
STAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p build/m6 backups/phone
REPORT="$ROOT/build/m6/phone_report_${MODE#--}_$STAMP.txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 6 ($MODE), $(date), repo $(git -C "$ROOT" log --oneline -1 2>/dev/null)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m6-%r@%h-%p" -o ControlPersist=300
          -o ConnectTimeout=15 -o ServerAliveInterval=10)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
# shellcheck disable=SC2206
WRAP=(${VOT2G_SSH_WRAP:-})
ph() { ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
get() { ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$HOST:$1" "$2"; }
if [[ ${#WRAP[@]} -gt 0 ]]; then
  ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -MNf -p "$PORT" "$HOST" || { echo "STOPPED: no SSH master connection"; exit 1; }
fi
die() { echo "STOPPED: $*"; echo "Report: $REPORT"; exit 1; }
step() { echo; echo "=== $*"; }

TMP=/var/tmp/vot2g_m6
AXB=System/Library/AccessibilityBundles
APP=System/Library/CoreServices/VoiceOverTouch.app
TRIGGER=/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
M5DBG=/var/tmp/vot2g-m5-debug; VOTDBG=/var/tmp/vot2g-m4-debug; M3DBG=/var/tmp/vo2g-m3-debug
STAGE="$ROOT/stage/rootfs"
B="$ROOT/build/m6"
sb_pid() { ph "launchctl list" | awk '$3 == "com.apple.SpringBoard" {print $1}'; }
app_pids() { ph "launchctl list" | awk '$3 ~ /^UIKitApplication:/ && $1 != "-" {printf "%s%s", sep, $1; sep=","}'; }
status() { ph "$TMP/votctl status"; }
show_crashes() { # <marker>
  local f
  for f in $(ph "find /var/mobile/Library/Logs/CrashReporter /Library/Logs/CrashReporter -newer $1 -name '*.plist' ! -name 'LatestCrash*' 2>/dev/null"); do
    echo "--- $f"; get "$f" "$B/$(basename "$f")" && plutil -extract description raw "$B/$(basename "$f")" 2>/dev/null | sed -n '1,45p'
  done
}
traces_show() {
  echo "  --- bundles trace (last 60 lines of $M5DBG.log):"; ph "cat $M5DBG.log 2>/dev/null" | tail -60
  echo "  --- vot trace (last 30 lines):"; ph "cat $VOTDBG.log 2>/dev/null" | tail -30
}

respring_wait() { # <label>
  local before after
  before="$(sb_pid)"; ph "touch $TMP/respring-$1; killall SpringBoard"
  echo "  respring ($1) at $(date), SpringBoard was pid $before; waiting 40 s"; sleep 40
  after="$(sb_pid)"; echo "  SpringBoard pid before=$before after=$after"
  [[ -n "$after" && "$after" != "-" && "$after" != "$before" ]]
}
keep_triple_click() { # AccessibilityEnabled must be true at a respring while Triple-click Home is set (M4/M5 finding)
  ph "$TMP/votctl status | grep -q 'TripleClickChoice=0' || $TMP/votctl status | grep -q 'AccessibilityEnabled=1' || $TMP/votctl axenabled on"
}
preflight() {
  ph 'uname -a' | grep -q M68AP || die "cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"
  for f in /$AXB/SpringBoard.axbundle/SpringBoard /$AXB/UIKit.axbundle/UIKit /$AXB/TelephonyUIFramework.axbundle/TelephonyUIFramework \
           /$APP/vot /$AXB/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader; do
    ph "[ -e $f ]" || die "$f missing on the phone: Milestone 5 must be installed first"
  done
  ph "mkdir -p $TMP; chmod 1777 $TMP"
  put "$B/../m5/votctl" "$TMP/votctl" && ph "chmod 755 $TMP/votctl" || die "upload of votctl failed"
  put "$B/test_m6" "$TMP/test_m6" && put "$B/m6_profile" "$TMP/m6_profile" && ph "chmod 755 $TMP/test_m6 $TMP/m6_profile" \
    || die "upload of test_m6 / m6_profile failed"
  status
}
run_test_m6() {
  local pids; pids="$(app_pids)"
  echo "  UIKit applications running: ${pids:-none}"
  ph "su mobile -c '$TMP/test_m6 --pids ${pids:-0}' 2>&1; echo \"test_m6 exit=\$?\""
}

if [[ "$MODE" == "--checks" ]]; then
  step "checks (read-only)"; preflight
  ph "$TMP/votctl status" | grep -q 'ApplicationAccessibilityEnabled=1' || echo "  NOTE: application accessibility is off, so no app answers AX queries (turn VoiceOver on first)"
  run_test_m6; traces_show
  echo "DONE (checks). Report: $REPORT"; exit 0
fi

if [[ "$MODE" == "--profile" ]]; then
  MIN="${ARG2:-2}"; [[ "$MIN" =~ ^[0-9]+$ && "$MIN" -ge 1 && "$MIN" -le 30 ]] || die "--profile takes minutes from 1 to 30"
  step "profile: $MIN minute(s) at 5 s"; preflight
  TARGETS="$(ph "launchctl list" | awk '$1 != "-" && ($3 == "com.apple.SpringBoard" || $3 == "com.apple.VoiceOverTouch" || $3 == "com.apple.voiced" || $3 ~ /^UIKitApplication:/) {n=$3; sub(/^UIKitApplication:/, "", n); sub(/\[.*$/, "", n); printf "%s:%s ", $1, n}')"
  echo "  processes: $TARGETS"
  ph "rm -f $TMP/profile.csv; sh -c '$TMP/m6_profile --interval 5 --count $(( MIN * 12 )) $TARGETS > $TMP/profile.csv 2>&1 < /dev/null &'"
  sleep $(( MIN * 60 + 8 ))
  get "$TMP/profile.csv" "$B/profile_$STAMP.csv" || die "could not fetch the profile"
  grep '^#' "$B/profile_$STAMP.csv"
  echo "DONE (profile): $B/profile_$STAMP.csv. Report: $REPORT"; exit 0
fi

if [[ "$MODE" == "--axserver" ]]; then
  step "axserver: preflight"; preflight
  ph "[ -e $TRIGGER ]" && die "VoiceOver is on; use --checks while Stephen is testing"
  ST0="$(status)"; TRIPLE0="$(echo "$ST0" | sed -n 's/.*TripleClickChoice=\([0-9]\).*/\1/p')"
  ph "touch $TMP/ax-marker"; SB0="$(sb_pid)"
  step "axserver: traces on, application accessibility ON"
  ph "for f in $M5DBG $VOTDBG $M3DBG; do touch \$f; : > \$f.log; chmod 666 \$f.log; done"
  ph "$TMP/votctl appax on"; sleep 10
  [[ "$(sb_pid)" == "$SB0" ]] || { sleep 30; show_crashes $TMP/ax-marker; die "SpringBoard restarted when application accessibility came on"; }
  step "axserver: test_m6 as mobile"; run_test_m6
  step "axserver: test_m5 as mobile (the M5 checks with the complete UIKit.axbundle)"
  put "$B/../m5/test_m5" "$TMP/test_m5" && ph "chmod 755 $TMP/test_m5"
  ph "su mobile -c '$TMP/test_m5 --sb-pid $SB0' 2>&1 | grep -E 'PASS|FAIL|done'"
  traces_show
  step "axserver: application accessibility OFF, Triple-click Home kept, one respring"
  ph "$TMP/votctl appax off; sleep 3"; keep_triple_click; status
  respring_wait axoff || echo "  WARNING: SpringBoard did not come back with a new pid within 40 s"
  sleep 15; echo "  SpringBoard pid 15 s later: $(sb_pid)"
  [[ "$TRIPLE0" == "1" ]] && { ph "cat $M3DBG.log" | grep -q 'com.apple.springboard.*triple-click 1' && echo "PASS: the loader reports triple-click 1" || echo "FAIL: the loader did not report triple-click 1"; }
  echo "  crash reports since the start:"; show_crashes $TMP/ax-marker
  status; echo "DONE (axserver). Report: $REPORT"; exit 0
fi

# ---- install ----
step "1. build, sign and stage"
scripts/build_m6.sh || die "build_m6.sh failed"
FILES=()
mkdir -p "$B"; : > "$B/m6_prune.txt"
shopt -s nullglob
for dir in "$STAGE/$AXB"/*.axbundle; do
  b="$(basename "$dir" .axbundle)"
  [[ -f "$dir/$b" ]] || continue
  [[ -f "$dir/Info.plist" ]] || die "$b.axbundle has no staged Info.plist (vot/3gs_3.1.3 missing?)"
  otool -l "$dir/$b" | grep -q LC_CODE_SIGNATURE || die "$dir/$b is not signed"
  case "$b" in SpringBoard|TelephonyUIFramework) continue ;; esac   # unchanged Milestone 5 bundles
  # VOT2G_M6_BUNDLES="MobilePhone Preferences ...": install only these (e.g. the app-name checkpoint
  # without replacing UIKit.axbundle during a live session).
  if [[ -n "${VOT2G_M6_BUNDLES:-}" && " $VOT2G_M6_BUNDLES " != *" $b "* ]]; then continue; fi
  FILES+=("/$AXB/$b.axbundle/$b|$dir/$b|755")
  # Only the localizations in VOT2G_M6_LPROJ (default "English") go to the phone: 30 .lproj folders
  # in each of ~40 bundles cost about 6 MB of the 2G's 500 MB system partition, and SpringBoard warns
  # "You are running out of disk space" below about 25 MB free (seen 2026-11-23 at 24,924 KB).
  # Other localizations of an M6 bundle already on the phone are removed (they were added by M6).
  while IFS= read -r f; do
    case "$f" in
      *.lproj/*) lp="${f%%.lproj/*}"; [[ " ${VOT2G_M6_LPROJ:-English} " == *" $lp "* ]] || { echo "/$AXB/$b.axbundle/$lp.lproj" >> "$B/m6_prune.txt"; continue; } ;;
    esac
    FILES+=("/$AXB/$b.axbundle/$f|$dir/$f|644")
  done \
    < <(cd "$dir" && find . -type f ! -name "$b" ! -name .DS_Store | sed 's|^\./||')
done
echo "  ${#FILES[@]} files (the complete UIKit.axbundle and every M6 bundle with its resources)"

step "2. preflight"; preflight
NEED_KB=$(( $(du -sk "$STAGE/$AXB" | cut -f1) + 2048 ))
FREE_KB="$(ph 'df -k /' | sed -n 2p | tr -s ' ' | cut -d' ' -f4)"
[[ "${FREE_KB:-0}" -gt "$NEED_KB" ]] || die "not enough space on /: $FREE_KB KB free, need $NEED_KB KB"
echo "  free $FREE_KB KB, need at most $NEED_KB KB"
VO_ON=0; ph "[ -e $TRIGGER ]" && VO_ON=1
if [[ "$ARG2" == "--respring" || "$MODE" == "--respring" ]] && (( VO_ON )) && [[ "${VOT2G_RESPRING_WITH_VOICEOVER:-0}" != "1" ]]; then
  die "--respring with VoiceOver on interrupts a VoiceOver session; set VOT2G_RESPRING_WITH_VOICEOVER=1 when nobody is using the phone"
fi

step "3+4. back up and install in one pass on the phone (one payload, write-then-rename)"
# One gzip'd tar of every file plus a manifest, unpacked and installed by a small script on the
# phone; per file it: skips an identical file; backs up a file that existed before M6
# (<path>.vot2g-backup, once) and reports it so this Mac fetches a copy into backups/phone/m6;
# records a path that did not exist ("absent", for m6_restore.sh); writes <path>.vot2g-new and
# renames it over <path>, so a process that has the old bundle mapped keeps running.
ABSENT=backups/phone/m6_absent_before.txt
touch "$ABSENT"
LIST="$B/m6_payload_files.txt"; MANIFEST="$B/m6_manifest.txt"
: > "$LIST"; : > "$MANIFEST"
for entry in "${FILES[@]}"; do
  IFS='|' read -r dest src mode <<< "$entry"
  echo "${dest#/}" >> "$LIST"
  if grep -qxF "absent $dest" "$ABSENT"; then isnew=1; else isnew=0; fi
  echo "$dest|$mode|$isnew" >> "$MANIFEST"
done
COPYFILE_DISABLE=1 tar -C "$STAGE" --no-xattrs -czf "$B/m6_payload.tgz" -T "$LIST" || die "could not pack the payload"
echo "  payload $(stat -f %z "$B/m6_payload.tgz") bytes, $(grep -c . "$MANIFEST") files"
cat > "$B/m6_install.sh" <<'INSTALL'
#!/bin/sh
# VOT2G M6 installer, run on the phone: m6_install.sh <payload.tgz> <manifest: dest|mode|new>
T=/var/tmp/vot2g_m6; N=$T/new
rm -rf $N; mkdir -p $N
cd $N && gunzip -c "$1" | tar -xf - || { echo "FAILED unpack"; exit 1; }
installed=0; same=0
while IFS='|' read dest mode isnew; do
  src="$N$dest"
  [ -e "$src" ] || { echo "FAILED missing in payload: $dest"; continue; }
  if [ -e "$dest" ]; then
    if cmp -s "$src" "$dest"; then same=$((same+1)); continue; fi
    if [ "$isnew" != 1 ]; then
      [ -e "$dest.vot2g-backup" ] || cp -p "$dest" "$dest.vot2g-backup"
      echo "replaced $dest"
    fi
  else
    [ "$isnew" = 1 ] || echo "absent $dest"
    mkdir -p "$(dirname "$dest")"
  fi
  if cp "$src" "$dest.vot2g-new" && chown root:wheel "$dest.vot2g-new" && chmod "$mode" "$dest.vot2g-new" && mv -f "$dest.vot2g-new" "$dest"; then
    installed=$((installed+1))
  else
    echo "FAILED $dest"
  fi
done < "$2"
rm -rf $N
# Localizations not installed (VOT2G_M6_LPROJ): remove copies an earlier M6 install left.
if [ -n "$3" ] && [ -e "$3" ]; then
  while IFS= read -r d; do [ -d "$d" ] && rm -rf "$d" && echo "pruned $d"; done < "$3"
fi
find /System/Library/AccessibilityBundles -type d -exec chmod 755 {} \;
echo "installed $installed unchanged $same"
INSTALL
[[ -f backups/phone/m6_accessibility_prefs_before.plist ]] || { get "$PREF" backups/phone/m6_accessibility_prefs_before.plist && ph "[ -e $PREF.m6-before ] || cp -p $PREF $PREF.m6-before"; }
ph "touch $TMP/install-marker; rm -f $TMP/install.done $TMP/install.out"
sort -u "$B/m6_prune.txt" -o "$B/m6_prune.txt"
put "$B/m6_payload.tgz" "$TMP/payload.tgz" && put "$MANIFEST" "$TMP/manifest.txt" && put "$B/m6_install.sh" "$TMP/m6_install.sh" \
  && put "$B/m6_prune.txt" "$TMP/prune.txt" \
  || die "upload of the payload failed"
ph "sh -c 'sh $TMP/m6_install.sh $TMP/payload.tgz $TMP/manifest.txt $TMP/prune.txt > $TMP/install.out 2>&1; touch $TMP/install.done' > /dev/null 2>&1 < /dev/null &"
for i in $(seq 1 90); do sleep 10; ph "[ -e $TMP/install.done ]" && break; done
ph "[ -e $TMP/install.done ]" || die "the installer did not finish within 15 minutes (see $TMP/install.out on the phone)"
get "$TMP/install.out" "$B/m6_install_$STAMP.out" || die "could not fetch the installer output"
grep -q '^FAILED' "$B/m6_install_$STAMP.out" && { grep '^FAILED' "$B/m6_install_$STAMP.out" | head; die "the installer reported failures (run scripts/m6_restore.sh)"; }
while IFS= read -r line; do
  case "$line" in
    "absent "*) grep -qxF "$line" "$ABSENT" || echo "$line" >> "$ABSENT" ;;
    "replaced "*) p="${line#replaced }"
      if [[ ! -e "backups/phone/m6$p" ]]; then
        mkdir -p "backups/phone/m6$(dirname "$p")"; get "$p.vot2g-backup" "backups/phone/m6$p" || die "copy of the backup of $p failed"
        echo "  backed up $p (backups/phone/m6$p)"
      fi ;;
  esac
done < "$B/m6_install_$STAMP.out"
ph "rm -f $TMP/payload.tgz; df -k /"
installed="$(sed -n 's/^installed \([0-9]*\) unchanged.*/\1/p' "$B/m6_install_$STAMP.out")"
same="$(sed -n 's/^installed [0-9]* unchanged \([0-9]*\)/\1/p' "$B/m6_install_$STAMP.out")"
echo "  $(grep -c '^replaced ' "$B/m6_install_$STAMP.out") replaced (backed up), $(grep -c '^absent ' "$B/m6_install_$STAMP.out") new paths recorded, $(grep -c '^pruned ' "$B/m6_install_$STAMP.out") unused localization folders removed"
echo "  installed $installed, unchanged $same"

if [[ "$ARG2" == "--respring" || "$MODE" == "--respring" ]]; then
  step "5. one respring (VoiceOver is off): SpringBoard and the background apps start with the M6 bundles"
  keep_triple_click; status
  ph "for f in $M5DBG $VOTDBG $M3DBG; do touch \$f; : > \$f.log; chmod 666 \$f.log; done"
  respring_wait install || die "SpringBoard did not come back after the respring: run scripts/m6_restore.sh"
  SBN="$(sb_pid)"
  sleep 15; echo "  SpringBoard pid 15 s later: $(sb_pid) (was $SBN right after the respring)"
  if (( VO_ON )); then
    # vot outlives a respring; it must register with the new SpringBoard (it retries on the next post
    # or AX failure). If it has not within 30 s, launchd restarts a fresh vot.
    if ! ph "grep -q 'vot registered' $M5DBG.log"; then
      sleep 15
      ph "grep -q 'vot registered' $M5DBG.log" || { echo "  vot did not re-register with the new SpringBoard: restarting vot (launchd keeps VoiceOver on)"; ph "killall vot"; sleep 15; }
    fi
    ph "grep -E 'vot registered|capture mode|AX server started in com.apple.springboard' $M5DBG.log" | head -5
  fi
else
  echo "  no respring: each app picks up its bundle the next time it launches"
fi
echo "  crash reports since the install:"; show_crashes $TMP/install-marker
echo "DONE (install). Then: scripts/m6_deploy.sh --checks (VoiceOver on) or --axserver (VoiceOver off). Report: $REPORT"
