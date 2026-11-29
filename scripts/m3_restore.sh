#!/usr/bin/env bash
# Undoes VOT2G Milestone 3 on the iPhone 2G (iproxy 2222:22), then resprings once:
#   - files that existed before Milestone 3 (M68AP.plist, and com.apple.Accessibility.plist if it
#     already existed) are put back from <path>.vot2g-backup on the phone, or from
#     backups/phone/<path> on this Mac if the phone copy is gone;
#   - files Milestone 3 created are deleted, with the directories it created if left empty.
#     A file counts as created when it is listed in backups/phone/m3_absent_before.txt, or when it
#     has no backup at all (none of these paths exist on a stock 2G 3.1.3).
# libAccessibility.dylib and AXRuntime are removed too: Milestone 3 is what installed them on the
# phone (Milestones 1.1 and 1.3 only ran them from /tmp). VoiceServices (Milestone 2B) is not touched.
# Safe to re-run. Writes build/m3/phone_restore_<timestamp>.txt.
#
#   scripts/m3_restore.sh            # phone at root@localhost:2222
#   VOT2G_PHONE_HOST=root@1.2.3.4 scripts/m3_restore.sh
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
cd "$ROOT" || exit 1
mkdir -p build/m3
REPORT="$ROOT/build/m3/phone_restore_$(date +%Y%m%d-%H%M%S).txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 3 restore, $(date)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m3-%r@%h-%p" -o ControlPersist=600 -o ConnectTimeout=15)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})   # e.g. "-o StrictHostKeyChecking=accept-new"
ph() { ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }

ph 'uname -a' | grep -q M68AP || { echo "STOPPED: cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"; exit 1; }

RESTORE=(
  /System/Library/CoreServices/SpringBoard.app/M68AP.plist
  /var/mobile/Library/Preferences/com.apple.Accessibility.plist
)
CREATED=(
  /usr/lib/libAccessibility.dylib
  /System/Library/PrivateFrameworks/AXRuntime.framework
  /System/Library/PrivateFrameworks/UIAccessibility.framework
  /System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle
  /System/Library/PreferenceBundles/AccessibilitySettings.bundle
  /System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
)

for p in "${RESTORE[@]}"; do
  if ph "[ -e '$p.vot2g-backup' ]"; then
    ph "cp -p '$p.vot2g-backup' '$p' && rm -f '$p.vot2g-backup'" && echo "restored $p from $p.vot2g-backup"
  elif [[ -f "backups/phone$p" ]] && ! grep -qxF "absent $p" backups/phone/m3_absent_before.txt 2>/dev/null; then
    put "backups/phone$p" "$p" && echo "restored $p from backups/phone$p"
  elif ph "[ -e '$p' ]"; then
    ph "rm -f '$p'" && echo "removed $p (did not exist before Milestone 3)"
  else
    echo "already original: $p"
  fi
done
ph "chown root:wheel /System/Library/CoreServices/SpringBoard.app/M68AP.plist; chmod 644 /System/Library/CoreServices/SpringBoard.app/M68AP.plist"

for p in "${CREATED[@]}"; do
  if ph "[ -e '$p' ]"; then
    ph "rm -rf '$p'" && echo "removed $p"
  else
    echo "already absent: $p"
  fi
done
ph "rmdir /System/Library/AccessibilityBundles 2>/dev/null; rm -f /var/tmp/vo2g-m3-debug /var/tmp/vo2g-m3-debug.log; rm -rf /tmp/vot2g_m3; df -h /"

BEFORE="$(ph "launchctl list | grep com.apple.SpringBoard" | awk '{print $1}')"
ph "killall SpringBoard"
echo "respring at $(date); waiting 45 s"
sleep 45
AFTER="$(ph "launchctl list | grep com.apple.SpringBoard" | awk '{print $1}')"
echo "SpringBoard pid before=$BEFORE after=$AFTER"
if [[ -n "$AFTER" && "$AFTER" != "-" ]]; then echo "PASS: SpringBoard running after restore"; else echo "FAIL: SpringBoard not running"; fi
echo "Report: $REPORT"
