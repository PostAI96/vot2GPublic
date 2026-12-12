#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G live install: puts the payload tar onto a device that is already jailbroken (Legacy iOS Kit's
# restore with its jailbreak option, or its Jailbreak Device) with OpenSSH, over USB SSH, keeping
# apps and data. NOT RUN ON A DEVICE YET: it was written and checked offline (bash -n, --dry-run,
# setup/test_setup.sh). Read it before the first use.
#
#   scripts/vot2g/live_install.sh [--tar build/ipsw/vot2g.tar] [--device MODEL] [--os 3.1.3|4.2.1]
#                                 [--host root@localhost] [--port 2222] [--respring] [--stash] [--dry-run]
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
#
# --stash (EXPERIMENTAL, off by default, never tried on a device): for a system partition too full
# for the payload when restoring is not wanted. Like Cydia's old stash, the payload's bulky NEW
# folders (each folder the phone does not have whose parent it has: VoiceServices.framework, the
# .axbundles, VoiceOverTouch.app's Sounds, ...) and NEW files put straight into a folder the phone
# already has (VoiceOverTouch.app/vot) are unpacked into /var/stash/vot2g on the data partition,
# under their own path, and a symlink at their place on / points there (a folder link or a file
# link). Real files on / stay real: the launchd plists, SpringBoard's device plist, every file that
# replaces one the phone has, and new folders and files under 16 KB. Nothing the phone already has
# is moved or linked, and --stash itself touches nothing under /var/mobile (step 6 does, for a
# payload built with a first-boot option). Step 2 asks the phone what it has of each payload path
# (scripts/vot2g/stash_plan.py makes the plan on this computer and splits the tar in two), then
# needs room on / for only what stays there plus 256 KB (not the usual 20 MiB: --stash is for a
# full system partition), and on /var for the stash, the larger upload and the backup plus 100 MiB.
# Backup and respring are as above. It keeps an undo script on the phone, /var/root/vot2g-undo.sh
# (copies in backups/phone/), that works over SSH alone, without SpringBoard: it unloads the launchd
# jobs VOT2G added, removes VOT2G's symlinks, the files and folders it added on /, puts back the files
# it replaced from the backup tars, and deletes /var/stash/vot2g and itself; nothing else. A later
# --stash install merges into it, so it always goes back to before the first one. Unknown until
# tried on a device: launchd, dyld and the frameworks and bundles working through symlinks into /var
# (mounted nosuid, nodev), sandboxed apps reading accessibility bundles there, VoiceOver and voiced
# starting. docs/armv6-421.md, "Live install with --stash", has the details.
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
DEVICE=iPhone1,1; OS=3.1.3; TAR="$VOT2G_REPO/build/ipsw/vot2g.tar"; HOST="${VOT2G_PHONE_HOST:-root@localhost}"; PORT="${VOT2G_PHONE_PORT:-2222}"; RESPRING=0; STASH=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --tar) TAR="$2"; shift 2 ;;
        --device) DEVICE="$2"; shift 2 ;;
        --os) OS="$2"; shift 2 ;;
        --host) HOST="$2"; shift 2 ;;
        --port) PORT="$2"; shift 2 ;;
        --respring) RESPRING=1; shift ;;
        --stash) STASH=1; shift ;;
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
if (( STASH )); then   # EXPERIMENTAL; see --stash above
    python3_ok || die "--stash needs Python 3.8 or newer (python3) on this computer"
    STASH_DIR=/var/stash/vot2g; UNDO=/var/root/vot2g-undo.sh; SPLIT="$VOT2G_REPO/build/ipsw/stash_$STAMP"
    [[ $VOT2G_DRY_RUN == 1 ]] && SPLIT="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-stash.XXXXXX")"
    stash_plan() { py "$VOT2G_LIB_DIR/stash_plan.py" "$@"; }
    df_free() { ph "df -k $1" | sed -n 2p | tr -s ' ' | cut -d' ' -f4; }
fi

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
if (( STASH )); then
    ph 'command -v readlink >/dev/null && command -v ln >/dev/null' || die "--stash needs readlink and ln on the device"
fi

if (( STASH )); then
    step "2. EXPERIMENTAL --stash: what the phone has, and space on / and on /var"
    if [[ -s $TAR ]]; then
        mkdir -p "$SPLIT" && stash_plan list "$TAR" > "$SPLIT/paths.txt" && stash_plan status-script > "$SPLIT/status.sh" \
            || die "could not list the payload for --stash; nothing was changed"
    fi
    put "$SPLIT/paths.txt" /var/tmp/vot2g_paths.txt || die "upload failed; nothing was changed"
    put "$SPLIT/status.sh" /var/tmp/vot2g_status.sh || die "upload failed; nothing was changed"
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        ph 'sh /var/tmp/vot2g_status.sh /var/tmp/vot2g_paths.txt' > "$SPLIT/status.txt" \
            || die "could not ask the phone what it has; nothing was changed"
    else
        ph 'sh /var/tmp/vot2g_status.sh /var/tmp/vot2g_paths.txt'
        # a dry run can take the phone's answer from a file (tests: scripts/vot2g/test_live_install_stash.sh)
        [[ -s $TAR && -n ${VOT2G_STASH_STATUS:-} ]] && cp "$VOT2G_STASH_STATUS" "$SPLIT/status.txt"
    fi
    PREV=()   # an earlier --stash install's undo script: merged, so the one undo goes back to before the first
    if ph "[ -f $UNDO ]" && [[ $VOT2G_DRY_RUN != 1 ]]; then
        get "$UNDO" "$SPLIT/previous-undo.sh" || die "could not read the earlier $UNDO; nothing was changed"
        PREV=(--previous-undo "$SPLIT/previous-undo.sh")
    fi
    if [[ -s $SPLIT/status.txt ]]; then
        stash_plan plan --tar "$TAR" --status "$SPLIT/status.txt" --out "$SPLIT" --stash-dir "$STASH_DIR" \
            --backup "/var/root/vot2g-backup-$STAMP.tar" --undo-path "$UNDO" ${PREV[@]+"${PREV[@]}"} > "$SPLIT/plan.env" \
            || die "the --stash plan failed; nothing was changed"
        while IFS='=' read -r k v; do printf -v "S_$k" '%s' "$v"; done < "$SPLIT/plan.env"
        [[ $VOT2G_DRY_RUN == 1 || $S_UNKNOWN == 0 ]] || die "the phone did not answer about $S_UNKNOWN payload paths; nothing was changed"
        S_UPLOAD_KB=$(( S_ROOT_TAR_KB > S_STASH_TAR_KB ? S_ROOT_TAR_KB : S_STASH_TAR_KB ))
        NEED_KB=$(( S_ROOT_KB + 256 ))                            # what stays on /, plus 256 KB (not 20 MiB)
        NEED_VAR_KB=$(( S_STASH_KB + S_UPLOAD_KB + S_BACKUP_KB + 102400 ))   # the stash, the larger upload, the backup, 100 MiB kept free
        info "EXPERIMENTAL --stash: $S_DIR_ROOTS new folders and $S_FILE_ROOTS new files, $S_STASH_KB KB, go to $STASH_DIR on the data partition, each linked from its place on / (a folder link or a file link); $S_ROOT_FILES files, $S_ROOT_KB KB with the links, stay on /:"
        sed -n 's/^stash \{1,\}\([0-9]*\) KB  /      \1 KB  /p' "$SPLIT/plan.txt"
        info "(the whole plan: $SPLIT/plan.txt)"
    else
        info "[dry-run] the --stash plan needs the phone's answer"
    fi
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        FREE_KB="$(df_free /)"; FREE_VAR_KB="$(df_free /private/var)"
        [[ ${FREE_KB:-0} -gt $NEED_KB ]] || die "only ${FREE_KB:-?} KB free on /, need $NEED_KB KB even with --stash ($S_ROOT_KB KB stays on /, plus 256 KB). Nothing was changed."
        [[ ${FREE_VAR_KB:-0} -gt $NEED_VAR_KB ]] || die "only ${FREE_VAR_KB:-?} KB free on /var, --stash needs $NEED_VAR_KB KB there (the stash $S_STASH_KB KB, the upload $S_UPLOAD_KB KB, the backup $S_BACKUP_KB KB, and 100 MiB kept free). Nothing was changed."
        ok "$FREE_KB KB free on /, need $NEED_KB KB; $FREE_VAR_KB KB free on /var, need $NEED_VAR_KB KB"
    else
        ph 'df -k /'; ph 'df -k /private/var'
        [[ -n ${S_ROOT_KB:-} ]] && info "[dry-run] would need $NEED_KB KB free on / and $NEED_VAR_KB KB free on /var"
    fi
else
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
if (( STASH )); then
    put "$SPLIT/undo.sh" "$UNDO" || die "upload of the undo script failed; nothing was changed"
    run cp "$SPLIT/undo.sh" "$VOT2G_REPO/backups/phone/vot2g-undo-$STAMP.sh" || die "could not keep a copy of the undo script; nothing was changed"
    ok "undo script: $UNDO on the phone (a copy: backups/phone/vot2g-undo-$STAMP.sh); to undo over SSH: sh $UNDO"
fi

step "4. Installing the payload"
if (( STASH )); then
    put "$SPLIT/stash.tar" /var/tmp/vot2g_stash.tar || die "upload of the stash part failed; nothing was changed"
    ph "[ -d /var/stash ] || { mkdir /var/stash && chown root:wheel /var/stash && chmod 755 /var/stash; }; mkdir -p $STASH_DIR && chown root:wheel $STASH_DIR && chmod 755 $STASH_DIR && cd $STASH_DIR && tar -xpf /var/tmp/vot2g_stash.tar && rm -f /var/tmp/vot2g_stash.tar && echo unpacked into $STASH_DIR" \
        || die "unpacking into $STASH_DIR failed part-way: undo with sh $UNDO"
    put "$SPLIT/root.tar" /var/tmp/vot2g.tar || die "upload of the payload failed: undo with sh $UNDO"
    ph "cd / && tar -xpf /var/tmp/vot2g.tar && rm -f /var/tmp/vot2g.tar && echo unpacked" || die "unpacking failed part-way: undo with sh $UNDO"
    # the links last: a stashed folder's parent can be a new folder that root.tar makes
    put "$SPLIT/links.sh" /var/tmp/vot2g_links.sh || die "upload of the link script failed: undo with sh $UNDO"
    [[ $VOT2G_DRY_RUN == 1 && -s $SPLIT/links.sh ]] && sed 's/^/        | /' "$SPLIT/links.sh"
    ph 'sh /var/tmp/vot2g_links.sh' || die "making the symlinks failed part-way: undo with sh $UNDO"
    ph 'df -k / /private/var'
else
    put "$TAR" /var/tmp/vot2g.tar || die "upload of the payload failed; nothing was changed"
    ph "cd / && tar -xpf /var/tmp/vot2g.tar && rm -f /var/tmp/vot2g.tar && echo unpacked" || die "unpacking failed part-way: restore with the backup above"
    ph 'df -k /'
fi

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
if (( STASH )); then
    echo "EXPERIMENTAL --stash: ${S_DIR_ROOTS:-the} new folders and ${S_FILE_ROOTS:-the} new files are in $STASH_DIR on the data partition, linked from their places on /. To undo over SSH (no SpringBoard needed): sh $UNDO"
fi
echo
echo "LIVE INSTALL DONE. Turn VoiceOver on in Settings > General > Accessibility, or set Triple-click Home to VoiceOver."
