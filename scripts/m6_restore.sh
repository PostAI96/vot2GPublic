#!/usr/bin/env bash
# Undoes VOT2G Milestone 6 on the iPhone 2G, leaving Milestone 5 in place:
#   - disarms the M6 crash guard; VoiceOver and application accessibility off;
#   - removes every file M6 added (backups/phone/m6_absent_before.txt: the app and framework bundles
#     with their resources) and any quarantined copy;
#   - puts back each file M6 replaced (the M5 UIKit.axbundle) from <path>.vot2g-backup, else from
#     backups/phone/m6<path>, written next to it and renamed over it;
#   - restores mobile's com.apple.Accessibility.plist as before M6, keeps AccessibilityEnabled on while
#     Triple-click Home is set, and resprings once.
# If the guard quarantined the M5 bundles too, they come back from /var/tmp/vot2g_m6/quarantine.
# Same SSH settings as scripts/m6_deploy.sh. Safe to re-run. Writes build/m6/phone_restore_<time>.txt.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
HOST="${VOT2G_PHONE_HOST:-root@localhost}"
PORT="${VOT2G_PHONE_PORT:-2222}"
cd "$ROOT" || exit 1
mkdir -p build/m6
REPORT="$ROOT/build/m6/phone_restore_$(date +%Y%m%d-%H%M%S).txt"
exec > >(tee -a "$REPORT") 2>&1
echo "VOT2G Milestone 6 restore, $(date)"
SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ControlMaster=auto -o "ControlPath=/tmp/vot2g-m6-%r@%h-%p" -o ControlPersist=300 -o ConnectTimeout=15)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
# shellcheck disable=SC2206
WRAP=(${VOT2G_SSH_WRAP:-})
# -n: never read stdin, so an ssh call inside a `while read` loop cannot swallow the rest of the list
# (it did on the first restore test: only the first replaced file came back).
ph() { ${WRAP[@]+"${WRAP[@]}"} ssh -n "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
if [[ ${#WRAP[@]} -gt 0 ]]; then
  ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -MNf -p "$PORT" "$HOST" || { echo "STOPPED: no SSH master connection"; exit 1; }
fi
ph 'uname -a' | grep -q M68AP || { echo "STOPPED: cannot reach the iPhone 2G (M68AP)"; exit 1; }
TMP=/var/tmp/vot2g_m6
AXB=/System/Library/AccessibilityBundles
PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
ABSENT=backups/phone/m6_absent_before.txt
VOTCTL=$TMP/votctl; ph "[ -x $VOTCTL ]" || VOTCTL=/var/tmp/vot2g_m5/votctl
# VoiceOver is left as it was (Stephen's rule): if it is on now, it is switched off for the file swap
# and on again after the respring.
VO_WAS_ON=0; ph "[ -e /var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd ]" && VO_WAS_ON=1
ph "touch $TMP/guard-disarm 2>/dev/null; $VOTCTL off; $VOTCTL appax off; killall vot 2>/dev/null; true"
ph "[ -e $TMP/guard-tripped ]" && { echo "NOTE: the M6 guard had tripped:"; ph "cat $TMP/guard.log"; }
# Bring quarantined bundles back first (the M5 ones were moved too); M6-new ones are deleted below.
ph "if [ -d $TMP/quarantine ]; then for b in $TMP/quarantine/*.axbundle; do [ -e \"\$b\" ] && mv \"\$b\" $AXB/; done; fi; true"
if [[ -f "$ABSENT" ]]; then
  LIST="$(sed -n 's/^absent //p' "$ABSENT" | sed "s/.*/'&'/" | tr '\n' ' ')"
  ph "rm -f $LIST" && echo "removed the $(grep -c . "$ABSENT") files M6 added"
  # bundle folders whose executable M6 added
  # (names may contain spaces: "QuickTime Plugin.axbundle")
  sed -n 's/^absent \(\/System\/Library\/AccessibilityBundles\/\([^/]*\)\.axbundle\/\2\)$/\1/p' "$ABSENT" | while IFS= read -r f; do
    d="$(dirname "$f")"
    ph "rm -rf '$d'" && echo "removed $d"
  done
fi
# Files M6 replaced (UIKit.axbundle/UIKit and anything else that existed before).
while IFS= read -r p; do
  [[ -z "$p" ]] && continue
  if ph "[ -e '$p.vot2g-backup' ]"; then
    ph "cp -p '$p.vot2g-backup' '$p.vot2g-new' && mv -f '$p.vot2g-new' '$p' && rm -f '$p.vot2g-backup'" && echo "restored $p"
  elif [[ -f "backups/phone/m6$p" ]]; then
    put "backups/phone/m6$p" "$p.vot2g-new" && ph "chown root:wheel '$p.vot2g-new'; chmod 755 '$p.vot2g-new'; mv -f '$p.vot2g-new' '$p'" && echo "restored $p from backups/phone/m6$p"
  fi
done < <(cd backups/phone/m6 2>/dev/null && find . -type f | sed 's|^\.||')
if ph "[ -e $PREF.m6-before ]"; then
  ph "cp -p $PREF.m6-before $PREF && rm -f $PREF.m6-before && chown mobile:mobile $PREF && chmod 600 $PREF" && echo "restored $PREF"
fi
ph "$VOTCTL status | grep -q 'TripleClickChoice=0' || $VOTCTL status | grep -q 'AccessibilityEnabled=1' || $VOTCTL axenabled on; $VOTCTL status"
BEFORE="$(ph "launchctl list" | awk '$3 == "com.apple.SpringBoard" {print $1}')"
ph "killall SpringBoard"; echo "respring at $(date), SpringBoard was pid $BEFORE; waiting 40 s"; sleep 40
echo "SpringBoard pid now $(ph "launchctl list" | awk '$3 == "com.apple.SpringBoard" {print $1}')"
if (( VO_WAS_ON )); then ph "$VOTCTL on; sleep 5; $VOTCTL status" && echo "VoiceOver switched back on, as it was"; fi
ph "rm -rf $TMP; ls $AXB; df -k /"
echo "DONE. Report: $REPORT"
