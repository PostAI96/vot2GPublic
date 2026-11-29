#!/usr/bin/env bash
# Undoes VOT2G Milestone 5 on the iPhone 2G, leaving the Milestone 4 state in place:
#   - disarms the phone-side crash guard, turns VoiceOver and application accessibility off and
#     stops vot (the com.apple.VoiceOverTouch launchd job is Milestone 3/4's and is left loaded or
#     unloaded as it is; scripts/m4_restore.sh unloads it);
#   - deletes everything Milestone 5 created (backups/phone/m5_absent_before.txt: SpringBoard.axbundle,
#     UIKit.axbundle and TelephonyUIFramework.axbundle with their resources), including a quarantined
#     copy the guard may have moved
#     to /var/tmp/vot2g_m5/quarantine;
#   - puts Milestone 4's vot back (from <path>.vot2g-backup, else backups/phone/<path>, else
#     backups/phone/m5_m4_vot);
#   - puts mobile's com.apple.Accessibility.plist back as it was before Milestone 5;
#   - resprings once, because the bundles may still be loaded in SpringBoard, and checks that
#     SpringBoard comes back;
#   - removes /var/tmp/vot2g_m5 and the M5 debug flags.
# Safe to re-run. Writes build/m5/phone_restore_<time>.txt. Not run yet (written offline).
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
cd "$ROOT" || exit 1
mkdir -p build/m5
REPORT="$ROOT/build/m5/phone_restore_$(date +%Y%m%d-%H%M%S).txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 5 restore, $(date)"

SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m5-%r@%h-%p" -o ControlPersist=600 -o ConnectTimeout=15)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
# shellcheck disable=SC2206
WRAP=(${VOT2G_SSH_WRAP:-})   # e.g. "sshpass -p <pw>" (see m5_deploy.sh)
ph() { ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
if [[ ${#WRAP[@]} -gt 0 ]]; then
  ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -MNf -p "$PORT" "$HOST" || { echo "STOPPED: no SSH master connection"; exit 1; }
fi

ph 'uname -a' | grep -q M68AP || { echo "STOPPED: cannot reach the iPhone 2G (M68AP) at $HOST port $PORT"; exit 1; }

TMP=/var/tmp/vot2g_m5
AXB=/System/Library/AccessibilityBundles
APP=/System/Library/CoreServices/VoiceOverTouch.app
TRIGGER=/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
ABSENT=backups/phone/m5_absent_before.txt
sb_pid() { ph "launchctl list" | awk '$3 == "com.apple.SpringBoard" {print $1}'; }

# 1. Guard, VoiceOver, application accessibility, vot.
ph "touch $TMP/guard-disarm 2>/dev/null; true"
if ph "[ -x $TMP/votctl ]"; then
  ph "$TMP/votctl off; $TMP/votctl appax off"
elif ph "[ -x /var/tmp/vot2g_m4/votctl ]"; then
  ph "/var/tmp/vot2g_m4/votctl off; /var/tmp/vot2g_m4/votctl appax off"
fi
ph "rm -f $TRIGGER; killall vot 2>/dev/null; sleep 1; killall -9 vot 2>/dev/null; true"
if ph "[ -e $TMP/guard-tripped ]"; then
  echo "NOTE: the crash guard had tripped; its log:"; ph "cat $TMP/guard.log"
fi

# 2. Files Milestone 5 created. Only the two bundle folders are removed as folders, and only when
#    the absent-before list shows their executables did not exist before M5.
if [[ -f "$ABSENT" ]]; then
  LIST="$(sed -n 's/^absent //p' "$ABSENT" | sed "s/.*/'&'/" | tr '\n' ' ')"
  ph "rm -f $LIST" < /dev/null && echo "removed the $(grep -c . "$ABSENT") files Milestone 5 created"
  for b in SpringBoard UIKit TelephonyUIFramework; do
    if grep -qxF "absent $AXB/$b.axbundle/$b" "$ABSENT"; then
      ph "rm -rf '$AXB/$b.axbundle' '$TMP/quarantine/$b.axbundle'" && echo "removed $AXB/$b.axbundle"
    fi
  done
else
  echo "WARNING: $ABSENT not found; the bundles are left in place (did m5_deploy.sh run from this checkout?)"
fi

# 3. Milestone 4's vot.
p="$APP/vot"
if grep -qxF "absent $p" "$ABSENT" 2>/dev/null; then
  echo "vot did not exist before Milestone 5; removed with the other new files"
elif ph "[ -e '$p.vot2g-backup' ]"; then
  ph "cp -p '$p.vot2g-backup' '$p' && rm -f '$p.vot2g-backup'" && echo "restored $p (Milestone 4's vot)"
elif [[ -f "backups/phone$p" ]]; then
  put "backups/phone$p" "$p" && ph "chown root:wheel '$p'; chmod 755 '$p'" && echo "restored $p from backups/phone$p"
elif [[ -f backups/phone/m5_m4_vot ]]; then
  put backups/phone/m5_m4_vot "$p" && ph "chown root:wheel '$p'; chmod 755 '$p'" && echo "restored $p from backups/phone/m5_m4_vot"
else
  echo "WARNING: no backup of Milestone 4's vot found; $p left as it is"
fi

# 4. Accessibility preferences.
if ph "[ -e $PREF.m5-before ]"; then
  ph "cp -p $PREF.m5-before $PREF && rm -f $PREF.m5-before && chown mobile:mobile $PREF && chmod 600 $PREF" \
    && echo "restored $PREF from $PREF.m5-before"
elif [[ -f backups/phone/m5_accessibility_prefs_before.plist ]]; then
  put backups/phone/m5_accessibility_prefs_before.plist "$PREF" && ph "chown mobile:mobile $PREF; chmod 600 $PREF" \
    && echo "restored $PREF from backups/phone/m5_accessibility_prefs_before.plist"
fi

# 5. One respring, so SpringBoard runs without the bundles.
BEFORE="$(sb_pid)"
ph "killall SpringBoard"
echo "respring at $(date), SpringBoard was pid $BEFORE; waiting 40 s"
sleep 40
AFTER="$(sb_pid)"
echo "SpringBoard pid before=$BEFORE after=$AFTER"
[[ -n "$AFTER" && "$AFTER" != "-" && "$AFTER" != "$BEFORE" ]] || echo "WARNING: SpringBoard did not come back with a new pid; check the phone"

# 6. Leftovers.
ph "rm -rf $TMP /var/tmp/vot2g-m5-debug /var/tmp/vot2g-m5-debug.log; ls -d $AXB/SpringBoard.axbundle $AXB/UIKit.axbundle $AXB/TelephonyUIFramework.axbundle 2>&1; ls -l $APP/vot; df -k /"
echo "DONE. Report: $REPORT"
