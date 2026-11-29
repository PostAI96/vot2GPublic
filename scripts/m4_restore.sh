#!/usr/bin/env bash
# Undoes VOT2G Milestone 4 on the iPhone 2G, leaving the Milestone 3 state in place:
#   - turns VoiceOver off if it is on (removes the launchd trigger file), stops vot, and unloads
#     com.apple.VoiceOverTouch from launchd if Milestone 4 loaded it (the plist file itself is
#     Milestone 3's and stays);
#   - deletes everything Milestone 4 created (backups/phone/m4_absent_before.txt: VoiceOverTouch.app,
#     ScreenReaderCore.framework, AXRuntime.framework/Info.plist) and puts back any file it replaced
#     from <path>.vot2g-backup or backups/phone/<path>;
#   - sets Triple-click Home back to off (votctl tripleclick off), then puts mobile's
#     com.apple.Accessibility.plist back as it was before Milestone 4 (no VoiceOver, no triple-click);
#   - removes the debug traces /var/tmp/vot2g-m4-debug* and /var/tmp/vo2g-m3-debug* (M4 staging turns both on);
#   - removes /var/tmp/vot2g_m4.
# No respring is needed: nothing of Milestone 4 is loaded into SpringBoard. Safe to re-run.
# Writes build/m4/phone_restore_<time>.txt.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
cd "$ROOT" || exit 1
mkdir -p build/m4
REPORT="$ROOT/build/m4/phone_restore_$(date +%Y%m%d-%H%M%S).txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 4 restore, $(date)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m4-%r@%h-%p" -o ControlPersist=600 -o ConnectTimeout=15)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
ph() { ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }

ph 'uname -a' | grep -q M68AP || { echo "STOPPED: cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"; exit 1; }

TRIGGER=/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
VOT_LD=/System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist

if ph "[ -x /var/tmp/vot2g_m4/votctl ]"; then
  ph "[ -e $TRIGGER ] && /var/tmp/vot2g_m4/votctl off"
  # Triple-click Home off first: the notification makes SpringBoard's loader drop its button tap now.
  ph "/var/tmp/vot2g_m4/votctl tripleclick off" && echo "Triple-click Home set to off"
fi
ph "rm -f $TRIGGER"
if ph "launchctl list" | grep -qw com.apple.VoiceOverTouch; then
  ph "launchctl unload $VOT_LD" && echo "unloaded com.apple.VoiceOverTouch from launchd"
fi
ph "killall vot 2>/dev/null; sleep 1; killall -9 vot 2>/dev/null; true"

ABSENT=backups/phone/m4_absent_before.txt
if [[ -f "$ABSENT" ]]; then
  # one ssh call: an ssh inside `while read` would swallow the rest of the list
  LIST="$(sed -n 's/^absent //p' "$ABSENT" | sed "s/.*/'&'/" | tr '\n' ' ')"
  ph "rm -f $LIST" < /dev/null && echo "removed the $(grep -c . "$ABSENT") files Milestone 4 created"
fi
# Replaced files (none on a stock M3 phone): put back the originals.
for p in /System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore \
         /System/Library/PrivateFrameworks/ScreenReaderCore.framework/Info.plist \
         /System/Library/PrivateFrameworks/AXRuntime.framework/Info.plist \
         /System/Library/CoreServices/VoiceOverTouch.app/vot; do
  grep -qxF "absent $p" "$ABSENT" 2>/dev/null && continue
  if ph "[ -e '$p.vot2g-backup' ]"; then
    ph "cp -p '$p.vot2g-backup' '$p' && rm -f '$p.vot2g-backup'" && echo "restored $p"
  elif [[ -f "backups/phone$p" ]]; then
    put "backups/phone$p" "$p" && echo "restored $p from backups/phone$p"
  fi
done
ph "rm -rf /System/Library/CoreServices/VoiceOverTouch.app; rmdir /System/Library/PrivateFrameworks/ScreenReaderCore.framework 2>/dev/null; true"

if ph "[ -e $PREF.m4-before ]"; then
  ph "cp -p $PREF.m4-before $PREF && rm -f $PREF.m4-before && chown mobile:mobile $PREF && chmod 600 $PREF" \
    && echo "restored $PREF from $PREF.m4-before"
elif [[ -f backups/phone/m4_accessibility_prefs_before.plist ]]; then
  put backups/phone/m4_accessibility_prefs_before.plist "$PREF" && ph "chown mobile:mobile $PREF; chmod 600 $PREF" \
    && echo "restored $PREF from backups/phone/m4_accessibility_prefs_before.plist"
fi
ph "rm -f $PREF.vot2g-stage-backup"
ph "rm -rf /var/tmp/vot2g_m4 /var/tmp/vot2g-m4-debug /var/tmp/vot2g-m4-debug.log /var/tmp/vo2g-m3-debug /var/tmp/vo2g-m3-debug.log; ls -d /System/Library/CoreServices/VoiceOverTouch.app /System/Library/PrivateFrameworks/ScreenReaderCore.framework 2>&1; df -k /"
echo "DONE. Report: $REPORT"
