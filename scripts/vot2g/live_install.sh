#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G live install: puts the payload tar onto a device that is already jailbroken (Legacy iOS Kit's
# restore with its jailbreak option, or its Jailbreak Device) with OpenSSH, over USB SSH, keeping
# apps and data. NOT RUN ON A DEVICE YET: it was written and checked offline (bash -n, --dry-run,
# setup/test_setup.sh). Read it before the first use.
#
#   scripts/vot2g/live_install.sh [--tar build/ipsw/vot2g.tar] [--device MODEL] [--os 3.1.3|4.2.1]
#                                 [--host root@localhost] [--port 2222] [--respring] [--dry-run]
#
# --device: iPhone1,1 (iPhone 2G, the default; M68AP), iPhone1,2 (iPhone 3G; N82AP), iPod1,1 (iPod
# touch 1st generation; N45AP) or iPod2,1 (iPod touch 2nd generation; N72AP). --os: 3.1.3 (7E18, the
# default) or 4.2.1 (8C148, iPhone 3G and iPod touch 2G only). The tar must be the one built for that
# device and version (setup.sh and the bootstraps make it).
# Before: "iproxy 2222 22" (libimobiledevice; Legacy iOS Kit ships iproxy in its bin folder) in
# another terminal, and the phone unlocked. SSH settings as m5_deploy.sh: VOT2G_SSH_OPTS_EXTRA, and
# VOT2G_SSH_WRAP (for example "sshpass -p alpine") for a password login.
#
# What it does, in order, stopping at the first problem:
#   1. checks it is the --device model (uname) on the --os build (SystemVersion.plist) with tar on it;
#   2. checks the system partition has room for the payload plus 20 MiB (the 2G's stock-size
#      partition from a non-VOT2G restore may not: then restore with --vot2g instead);
#   3. backs up every file the payload would replace (in practice only SpringBoard.app's device plist:
#      M68AP.plist or N45AP.plist on 3.1.3, N82AP.plist or N72AP.plist on 4.2.1, and VOT2G files from an
#      earlier install) into /var/root/vot2g-backup-<time>.tar on the phone,
#      and copies that backup to backups/phone/ here;
#   4. uploads the tar to /var/tmp and unpacks it over / as root (owners and modes from the tar);
#   5. loads com.apple.voiced and com.apple.VoiceOverTouch into launchd, as a reboot would (vot's
#      job has RunAtLoad false and waits for its trigger file, so VoiceOver stays off until it is
#      switched on in Settings);
#   6. with a payload built with --triple-click yes or --voiceover-on yes, runs its first-boot job now
#      (launchctl load; it would run at the next boot anyway): the done marker of an earlier install is
#      removed first, so this install's choices are applied, still only where nothing is set yet. The
#      job restarts SpringBoard itself when it set anything;
#   7. with --respring, restarts SpringBoard so it reads the patched plist (Settings >
#      General > Accessibility appears); otherwise the next reboot does that.
# Undo: unpack the backup tar over / and delete the new files (the tar's own listing says which).
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
DEVICE=iPhone1,1; OS=3.1.3; TAR="$VOT2G_REPO/build/ipsw/vot2g.tar"; HOST="${VOT2G_PHONE_HOST:-root@localhost}"; PORT="${VOT2G_PHONE_PORT:-2222}"; RESPRING=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --tar) TAR="$2"; shift 2 ;;
        --device) DEVICE="$2"; shift 2 ;;
        --os) OS="$2"; shift 2 ;;
        --host) HOST="$2"; shift 2 ;;
        --port) PORT="$2"; shift 2 ;;
        --respring) RESPRING=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
case "$DEVICE" in
    iPhone1,1) MODEL=M68AP; NAME="iPhone 2G" ;; iPhone1,2) MODEL=N82AP; NAME="iPhone 3G" ;;
    iPod1,1) MODEL=N45AP; NAME="iPod touch 1st generation" ;; iPod2,1) MODEL=N72AP; NAME="iPod touch 2nd generation" ;;
    *) die "--device takes iPhone1,1, iPhone1,2, iPod1,1 or iPod2,1" ;;
esac
case "$OS" in 3.1.3) BUILD=7E18 ;; 4.2.1) BUILD=8C148 ;; *) die "--os takes 3.1.3 or 4.2.1" ;; esac
[[ $OS == 3.1.3 || $DEVICE == iPhone1,2 || $DEVICE == iPod2,1 ]] || die "the $NAME does not run iOS 4.2.1"
[[ $VOT2G_DRY_RUN == 1 || -s $TAR ]] || die "no payload tar at $TAR (run setup.sh or bootstrap.sh first)"
# shellcheck disable=SC2054  # KexAlgorithms takes a comma-separated list
SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
          -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
          -o ConnectTimeout=15 -o ServerAliveInterval=10)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
# shellcheck disable=SC2206
WRAP=(${VOT2G_SSH_WRAP:-})
ph()  { run ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { run ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
get() { run ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$HOST:$1" "$2"; }
STAMP="$(date +%Y%m%d-%H%M%S)"
NEED_KB=$(( $(size_of "$TAR" 2>/dev/null || echo 0) / 1024 + 20480 ))

step "1. Checking the phone at $HOST port $PORT"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    uname_out="$(ph 'uname -a')"
    grep -q "$MODEL" <<< "$uname_out" || die "this is not an $NAME ($MODEL), or SSH to $HOST:$PORT failed (is iproxy running?)"
    build_out="$(ph 'grep -A1 ProductBuildVersion /System/Library/CoreServices/SystemVersion.plist')"
    grep -q ">$BUILD<" <<< "$build_out" \
        || die "the device is not on iOS $OS ($BUILD)"
    ph 'command -v tar >/dev/null' || die "no tar on the device (was it jailbroken with Legacy iOS Kit?)"
    ok "$NAME on $OS with tar"
else
    ph 'uname -a'
fi

step "2. Space on the system partition (need $NEED_KB KB)"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    FREE_KB="$(ph 'df -k /' | sed -n 2p | tr -s ' ' | cut -d' ' -f4)"
    if [[ $OS == 4.2.1 ]]; then   # the 4.2.1 bootstrap has no language filter, so no smaller payload
        SMALLER="The 4.2.1 build has no smaller payload."
    else
        SMALLER="Or build a smaller payload (bootstrap.sh --english-only)."
    fi
    [[ ${FREE_KB:-0} -gt $NEED_KB ]] || die "only ${FREE_KB:-?} KB free on /, need $NEED_KB KB. Restore with Legacy iOS Kit's --vot2g (setup's --install restore), which grows the partition by the payload; a live install cannot grow it. $SMALLER"
    ok "$FREE_KB KB free"
else
    ph 'df -k /'
fi

step "3. Backing up what the payload would replace"
LIST="$VOT2G_REPO/build/ipsw/live_files_$STAMP.txt"
run mkdir -p "$VOT2G_REPO/build/ipsw" "$VOT2G_REPO/backups/phone"
[[ $VOT2G_DRY_RUN == 1 ]] || tar -tf "$TAR" | grep -v '/$' > "$LIST"
put "$LIST" /var/tmp/vot2g_files.txt || die "upload failed"
ph "cd / && : > /var/tmp/vot2g_existing.txt && while IFS= read -r f; do [ -f \"\$f\" ] && echo \"\$f\" >> /var/tmp/vot2g_existing.txt; done < /var/tmp/vot2g_files.txt; \
    if [ -s /var/tmp/vot2g_existing.txt ]; then tar -cf /var/root/vot2g-backup-$STAMP.tar -T /var/tmp/vot2g_existing.txt && echo backed up \$(wc -l < /var/tmp/vot2g_existing.txt) files; else echo nothing to back up; fi" \
    || die "the backup on the phone failed; nothing was changed"
ph "[ -e /var/root/vot2g-backup-$STAMP.tar ]" && { get "/var/root/vot2g-backup-$STAMP.tar" "$VOT2G_REPO/backups/phone/vot2g-backup-$STAMP.tar" \
    || die "could not copy the backup to this computer; nothing was changed"; ok "backup: backups/phone/vot2g-backup-$STAMP.tar"; }

step "4. Installing the payload"
put "$TAR" /var/tmp/vot2g.tar || die "upload of the payload failed; nothing was changed"
ph "cd / && tar -xpf /var/tmp/vot2g.tar && rm -f /var/tmp/vot2g.tar && echo unpacked" || die "unpacking failed part-way: restore with the backup above"
ph 'df -k /'

step "5. Loading the speech daemon's and VoiceOver's launchd jobs"
ph 'for j in com.apple.voiced com.apple.VoiceOverTouch; do launchctl list | grep -q "$j\$" || launchctl load /System/Library/LaunchDaemons/$j.plist; done; launchctl list | grep -E "voiced|VoiceOverTouch"' \
    || warn "launchctl did not list both jobs; a reboot loads them"

FB=/System/Library/LaunchDaemons/com.vot2g.firstboot.plist   # (grep reads the whole listing: grep -q under pipefail can fail on SIGPIPE)
if { [[ -s $TAR ]] && tar -tf "$TAR" | grep -x "${FB#/}" > /dev/null; } || { [[ $VOT2G_DRY_RUN == 1 && ! -s $TAR ]]; }; then
    step "6. Running the first-boot job (Triple-click Home or VoiceOver on, where not set yet)"
    ph "rm -f /var/mobile/Library/Preferences/com.vot2g.firstboot.done; launchctl unload $FB 2>/dev/null; launchctl load $FB && sleep 3 && cat /var/mobile/Library/Preferences/com.vot2g.firstboot.done" \
        || warn "the first-boot job did not report back; it runs again at the next boot (its record: /var/mobile/Library/Preferences/com.vot2g.firstboot.done)"
fi

if (( RESPRING )); then
    step "7. Respring (SpringBoard reads the patched plist)"
    ph 'killall SpringBoard'
else
    info "Reboot or respring the phone (killall SpringBoard over SSH) to show Settings > General > Accessibility."
fi
echo
echo "LIVE INSTALL DONE. Turn VoiceOver on in Settings > General > Accessibility, or set Triple-click Home to VoiceOver."
