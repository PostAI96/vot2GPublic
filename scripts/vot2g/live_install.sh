#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G live install: puts the payload tar onto a device that is already jailbroken (Legacy iOS Kit's
# restore with its jailbreak option, or its Jailbreak Device) with OpenSSH, over USB SSH, keeping
# apps and data. NOT RUN ON A DEVICE YET on 3.1.3: it was written and checked offline (bash -n,
# --dry-run, setup/test_setup.sh, scripts/vot2g/test_live_install_stash.sh). The 4.2.1 branch's copy,
# with --stash, installed VOT2G on one iPod touch 2G on 4.2.1 (2026-12-12). Read it before the first use.
#
#   scripts/vot2g/live_install.sh [--tar build/ipsw/vot2g.tar] [--device MODEL] [--os 3.1.3|4.2.1]
#                                 [--host root@localhost] [--port 2222] [--respring] [--stash] [--dry-run]
#                                 [--check-space] [--force-system-partition]
#
# --device: iPhone1,1 (iPhone 2G, the default; M68AP), iPhone1,2 (iPhone 3G; N82AP), iPod1,1 (iPod
# touch 1st generation; N45AP) or iPod2,1 (iPod touch 2nd generation; N72AP). --os: 3.1.3 (7E18, the
# default) or 4.2.1 (8C148, iPhone 3G and iPod touch 2G only). The tar must be the one built for that
# device and version (setup.sh and the bootstraps make it).
# Before: the phone connected by USB, booted and unlocked. iproxy (libimobiledevice) is started for
# you: with the default --host (root@localhost; root@127.0.0.1 too), when nothing answers SSH on
# --port, the script starts "iproxy <port> 22" itself (Legacy iOS Kit's, from its bin folder: the one
# in VOT2G_LIK_DIR, ./Legacy-iOS-Kit here, or the Legacy-iOS-Kit next to worktrees/ in a setup.sh
# clone (worktrees/<branch>); else iproxy on the PATH; VOT2G_IPROXY names another), waits up to 10 seconds
# (VOT2G_IPROXY_WAIT) for the phone's SSH to answer, and stops that iproxy when it ends. An iproxy
# already running on the port (your own, or setup.sh's) is used and left running, so starting
# "iproxy 2222 22" in another terminal by hand still works. VOT2G_NO_IPROXY=1: never start one. SSH
# settings as m5_deploy.sh: VOT2G_SSH_OPTS_EXTRA, and VOT2G_SSH_WRAP (for example "sshpass -p alpine")
# for a password login. The phone's host key is neither checked nor kept (as setup.sh: a restore gives
# the phone a new one, and every device answers on the same localhost port).
#
# What it does, in order, stopping at the first problem:
#   1. logs in over SSH (a failure there is reported as an SSH failure, not as the wrong device), then
#      checks it is the --device model (uname, quoted when it is another) on the --os build
#      (SystemVersion.plist), and that it has
#      every command the install runs there (tar, grep, df, rm, launchctl, scp, and as needed cat,
#      sleep, killall, and for --stash sh, readlink, ln, mkdir, chown, chmod, rmdir; a Legacy iOS Kit
#      jailbreak has them all, and nothing uses wc), naming any that is missing;
#   2. checks the system partition has room for the payload plus 20 MiB (the 2G's stock-size
#      partition from a non-VOT2G restore may not: then restore with --vot2g instead). With
#      --force-system-partition, room for the payload alone: the 20 MiB cushion is skipped, for an
#      install on top of an earlier VOT2G one, whose files the payload mostly replaces in place. It
#      still stops when the payload is larger than the free space, and warns how much would be left
#      if every file were new. --check-space uses the same need; --stash keeps its own 256 KB margin
#      and ignores it;
#   3. backs up every file the payload would replace (on 3.1.3 in practice only SpringBoard.app's
#      M68AP.plist or N45AP.plist, and VOT2G files from an earlier install) into /var/root/vot2g-backup-<time>.tar on the phone,
#      and copies that backup to backups/phone/ here;
#   4. uploads the tar to /var/tmp and unpacks it over / as root (owners and modes from the tar);
#   5. loads com.apple.voiced and com.apple.VoiceOverTouch into launchd, as a reboot would (vot's
#      job has RunAtLoad false and waits for its trigger file, so VoiceOver stays off until it is
#      switched on in Settings). Then, ONLY when the payload has Voice Control (its tar holds
#      System/Library/VoiceServices/PlugIns/Base.vsplugin/Base) AND VOT2G was already on the phone
#      (asked before step 3 changes anything: voiced or its launchd plist was there, and neither is in
#      any of these devices' own firmware), it restarts the speech daemon and VoiceOver, because the
#      ones already running keep the code they started with (the speech-only VoiceServices: Voice
#      Control then says "No Match Found" until a reboot): com.apple.voiced is unloaded and loaded
#      again (it starts on demand, so the new copy starts the next time something speaks), then, when
#      VoiceOver is running, com.apple.VoiceOverTouch is stopped (launchd starts it again at once,
#      connected to the new voiced). It then checks that their process numbers changed and says so;
#      when they did not, a reboot does it. In every other case nothing is restarted and one line says
#      why. SpringBoard, which loads Voice Control too, is restarted by --respring (step 7) as before;
#   6. with a payload built with --triple-click yes or --voiceover-on yes, runs its first-boot job now
#      (launchctl load; it would run at the next boot anyway): the done marker of an earlier install is
#      removed first, so this install's choices are applied, still only where nothing is set yet. The
#      job restarts SpringBoard itself when it set anything;
#   7. with --respring, restarts SpringBoard so it reads the patched plist (Settings >
#      General > Accessibility appears); otherwise the next reboot does that.
# Undo: unpack the backup tar over / and delete the new files (the tar's own listing says which).
#
# --check-space: steps 1 and 2 only, then stop: exit 0 when there is room, 3 when there is not (the
# line starting "NO ROOM:" says how much is free and needed), 1 for any other problem (wrong device or
# version, a missing command, SSH). Nothing is installed or backed up; with --stash, the path list and
# the read-only script of step 2 are put in /var/tmp. setup.sh uses it to choose between an ordinary
# install on top and --stash.
#
# --stash (EXPERIMENTAL, off by default; never tried on 3.1.3, while on 4.2.1 it installed on one iPod
# touch 2G, where VoiceOver works and it survived a reboot): for a system partition too full for the
# payload when restoring is not wanted. Like Cydia's old stash, the payload's bulky NEW folders (each
# folder the phone does not have whose parent it has: on 3.1.3 VoiceOverTouch.app,
# AccessibilityBundles and VoiceServices.framework as a whole, which these devices' firmware lacks)
# and NEW files of 16 KB or more put straight into a folder the phone already has are unpacked into
# /var/stash/vot2g on the data partition, under their own path, and a symlink at their place on /
# points there (a folder link or a file link). Real files on / stay real: the launchd plists, SpringBoard's device plist, every file that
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
# tried on other devices and on 3.1.3: launchd, dyld and the frameworks and bundles working through
# symlinks into /var (mounted nosuid, nodev), VoiceOver and voiced starting; and, on any device so
# far, sandboxed App Store apps reading accessibility bundles there. docs/live-install-stash.md has
# the details.
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
DEVICE=iPhone1,1; OS=3.1.3; TAR="$VOT2G_REPO/build/ipsw/vot2g.tar"; HOST="${VOT2G_PHONE_HOST:-root@localhost}"; PORT="${VOT2G_PHONE_PORT:-2222}"; RESPRING=0; STASH=0; CHECK_SPACE=0; FORCE_SYS=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --tar) TAR="$2"; shift 2 ;;
        --device) DEVICE="$2"; shift 2 ;;
        --os) OS="$2"; shift 2 ;;
        --host) HOST="$2"; shift 2 ;;
        --port) PORT="$2"; shift 2 ;;
        --respring) RESPRING=1; shift ;;
        --stash) STASH=1; shift ;;
        --check-space) CHECK_SPACE=1; shift ;;
        --force-system-partition) FORCE_SYS=1; shift ;;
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
          -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
          -o ConnectTimeout=15 -o ServerAliveInterval=10)
# shellcheck disable=SC2206
SSH_OPTS+=(${VOT2G_SSH_OPTS_EXTRA:-})
# shellcheck disable=SC2206
WRAP=(${VOT2G_SSH_WRAP:-})
ph()  { run ${WRAP[@]+"${WRAP[@]}"} ssh "${SSH_OPTS[@]}" -p "$PORT" "$HOST" "$@"; }
put() { run ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$1" "$HOST:$2"; }
get() { run ${WRAP[@]+"${WRAP[@]}"} scp -O -q "${SSH_OPTS[@]}" -P "$PORT" "$HOST:$1" "$2"; }

# iproxy, as setup/lib.sh's ssh_reachable() and Legacy iOS Kit's device_iproxy() run it: forwards
# 127.0.0.1:$PORT to the device's port 22. Only the one started here is stopped (when the script ends).
# For tests: VOT2G_IPROXY=<a stand-in>; VOT2G_TEST_NO_HARDWARE=1 refuses to start any other.
IPROXY_PID=""; IPROXY_LOG=""
ssh_banner() { # <seconds>: whether an SSH server greets on 127.0.0.1:$PORT within that time (no login)
    local banner=""
    { exec 3<>"/dev/tcp/127.0.0.1/$PORT"; } 2>/dev/null || return 1
    IFS= read -r -t "$1" banner <&3 || true
    exec 3<&- 3>&-
    [[ $banner == SSH-* ]]
}
find_iproxy() {
    local d b
    if [[ -n ${VOT2G_IPROXY:-} ]]; then echo "$VOT2G_IPROXY"; return 0; fi
    [[ ${VOT2G_TEST_NO_HARDWARE:-0} != 1 ]] || die "test run without VOT2G_IPROXY: refusing to start iproxy"
    detect_platform
    for d in ${VOT2G_LIK_DIR:+"$VOT2G_LIK_DIR"} "$VOT2G_REPO/Legacy-iOS-Kit" "${VOT2G_REPO%/worktrees/*}/Legacy-iOS-Kit"; do
        b="$(lik_bin_dir "$d")"
        [[ -x $b/iproxy ]] && { (cd "$b" && echo "$PWD/iproxy"); return 0; }
    done
    command -v iproxy
}
stop_iproxy() {
    [[ -n $IPROXY_PID ]] && kill "$IPROXY_PID" 2>/dev/null
    [[ -n $IPROXY_LOG ]] && rm -f "${IPROXY_LOG:?}"
    IPROXY_PID=""; IPROXY_LOG=""; return 0
}
start_iproxy() { # when --host is this computer and nothing answers SSH on --port
    local h="${HOST##*@}" ip said wait="${VOT2G_IPROXY_WAIT:-10}" deadline left
    [[ $h == localhost || $h == 127.0.0.1 ]] || return 0
    [[ ${VOT2G_NO_IPROXY:-0} != 1 ]] || return 0
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        info "[dry-run] when nothing answers SSH on port $PORT: start iproxy $PORT 22 until the end"
        return 0
    fi
    if ssh_banner 8; then info "SSH answers on port $PORT (an iproxy already running): using it"; return 0; fi
    ip="$(find_iproxy)" || ip=""
    [[ -n $ip ]] || die "nothing answers SSH on port $PORT, and no iproxy was found to start (Legacy iOS Kit's bin folder, or libimobiledevice's iproxy on the PATH; VOT2G_IPROXY=<path> names one, or start \"iproxy $PORT 22\" yourself in another terminal). Nothing was changed."
    IPROXY_LOG="$(mktemp "${TMPDIR:-/tmp}/vot2g-iproxy.XXXXXX")"
    trap stop_iproxy EXIT; trap 'exit 130' INT; trap 'exit 143' TERM
    "$ip" "$PORT" 22 -s 127.0.0.1 > "$IPROXY_LOG" 2>&1 &
    IPROXY_PID=$!
    info "nothing answered SSH on port $PORT: started $ip $PORT 22 (stopped again when this script ends)"
    deadline=$(( SECONDS + wait ))
    sleep 1
    while :; do
        left=$(( deadline - SECONDS )); (( left > 0 )) || left=1
        if ssh_banner "$left"; then ok "the phone's SSH answers through iproxy on port $PORT"; return 0; fi
        (( SECONDS < deadline )) || break
        sleep 1
    done
    said="$(tr '\n' ' ' < "$IPROXY_LOG" | tr -s ' ' | cut -c 1-300)"
    if ! kill -0 "$IPROXY_PID" 2>/dev/null; then
        IPROXY_PID=""
        die "the iproxy started here stopped at once${said:+ (it said: ${said% })}: another program may already use port $PORT (an iproxy started earlier without the phone? stop it, or give a free port with --port), or the phone is not connected by USB. Nothing was changed."
    fi
    die "no SSH answer from the $NAME within $wait seconds through iproxy on port $PORT${said:+ (iproxy said: ${said% })}. Check that it is connected by USB (a cable that carries data), booted to the Home screen and unlocked, and jailbroken with OpenSSH installed (Legacy iOS Kit's jailbreak installs it; otherwise install OpenSSH from Cydia). Nothing was changed."
}
ssh_login_failed() { # <ssh exit status>: stops, saying why logging in failed (ssh's own message is above)
    local why="ssh could not connect or log in (its message is above)"
    if [[ ${WRAP[0]:-} == *sshpass ]]; then
        case "$1" in
            5) why="the root password was refused (sshpass); the jailbreak's default is alpine" ;;
            6) why="sshpass stopped at an unknown host key" ;;
            255) ;;
            *) why="ssh or sshpass stopped with status $1 (its message is above)" ;;
        esac
    fi
    die "could not log in to the device over SSH at $HOST port $PORT: $why. The device has not been checked yet (this is not about which model it is). Is it connected by USB and unlocked, with OpenSSH installed (Cydia), and is the root password right? Nothing was changed."
}
STAMP="$(date +%Y%m%d-%H%M%S)"
TAR_KB=$(( $(size_of "$TAR" 2>/dev/null || echo 0) / 1024 ))
NEED_KB=$(( TAR_KB + 20480 ))                     # the payload plus a 20 MiB cushion
(( FORCE_SYS && ! STASH )) && NEED_KB=$TAR_KB     # --force-system-partition: the payload alone (--stash sets its own)
if (( STASH )); then   # EXPERIMENTAL; see --stash above
    python3_ok || die "--stash needs Python 3.8 or newer (python3) on this computer"
    STASH_DIR=/var/stash/vot2g; UNDO=/var/root/vot2g-undo.sh; SPLIT="$VOT2G_REPO/build/ipsw/stash_$STAMP"
    [[ $VOT2G_DRY_RUN == 1 || $CHECK_SPACE == 1 ]] && SPLIT="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-stash.XXXXXX")"
    stash_plan() { py "$VOT2G_LIB_DIR/stash_plan.py" "$@"; }
    df_free() { ph "df -k $1" | sed -n 2p | tr -s ' ' | cut -d' ' -f4; }
fi
no_room() { # too little space: stops (with --check-space, exit 3)
    if (( CHECK_SPACE )); then printf 'NO ROOM: %s\n' "$*"; exit 3; fi
    die "$*"
}

FB=/System/Library/LaunchDaemons/com.vot2g.firstboot.plist   # (grep reads the whole listing: grep -q under pipefail can fail on SIGPIPE)
HAS_FB=0
if { [[ -s $TAR ]] && tar -tf "$TAR" | grep -x "${FB#/}" > /dev/null; } || { [[ $VOT2G_DRY_RUN == 1 && ! -s $TAR ]]; }; then HAS_FB=1; fi
# Voice Control in the payload: its Base plug-in (payload.py --voice-control yes adds it for every model)
VC_MARK=System/Library/VoiceServices/PlugIns/Base.vsplugin/Base
HAS_VC=0
if { [[ -s $TAR ]] && tar -tf "$TAR" | grep -x "$VC_MARK" > /dev/null; } || { [[ $VOT2G_DRY_RUN == 1 && ! -s $TAR ]]; }; then HAS_VC=1; fi
VOICED_BIN=/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced
VOICED_PLIST=/System/Library/LaunchDaemons/com.apple.voiced.plist
# Every command this install runs on the phone that its shell does not have built in. A jailbreak
# with Legacy iOS Kit (Cydia's base system and OpenSSH) has them all; a phone jailbroken another way
# may lack some (none of these scripts uses wc, which such phones often lack). Asked before anything
# is changed.
PHONE_CMDS="tar grep df rm launchctl scp"
(( HAS_FB )) && PHONE_CMDS+=" cat sleep"
(( RESPRING )) && PHONE_CMDS+=" killall"
(( STASH )) && PHONE_CMDS+=" sh readlink ln mkdir chown chmod rmdir"
CHECK_CMDS="for c in $PHONE_CMDS; do command -v \$c >/dev/null 2>&1 || printf '%s ' \$c; done; true"

step "1. Checking the phone at $HOST port $PORT"
start_iproxy
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    ph true; rc=$?
    (( rc == 0 )) || ssh_login_failed "$rc"
    uname_out="$(ph 'uname -a')" || die "logged in over SSH, but uname -a failed on the device; nothing was changed"
    grep -q "$MODEL" <<< "$uname_out" \
        || die "this is not an $NAME ($MODEL): the device at $HOST port $PORT says (uname -a): ${uname_out:-nothing}. Give --device for the model it is, or connect the $NAME. Nothing was changed."
    build_out="$(ph 'grep -A1 ProductBuildVersion /System/Library/CoreServices/SystemVersion.plist')"
    grep -q ">$BUILD<" <<< "$build_out" \
        || die "the device is not on iOS $OS ($BUILD)"
    missing="$(ph "$CHECK_CMDS")" || die "could not ask the device which commands it has; nothing was changed"
    missing="${missing% }"
    [[ -z $missing ]] || die "the device lacks commands this install runs: $missing. A jailbreak with Legacy iOS Kit has them all; on a phone jailbroken another way, install them from Cydia, then try again. Nothing was changed."
    ok "$NAME on $OS with tar and the other commands the install runs"
else
    ph true
    ph 'uname -a'
    ph "$CHECK_CMDS"
fi

if (( STASH )); then
    step "2. EXPERIMENTAL --stash: what the phone has, and space on / and on /var"
    (( FORCE_SYS )) && info "--force-system-partition has no effect with --stash: its margin on / is already 256 KB, not 20 MiB"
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
        [[ ${FREE_KB:-0} -gt $NEED_KB ]] || no_room "only ${FREE_KB:-?} KB free on /, need $NEED_KB KB even with --stash ($S_ROOT_KB KB stays on /, plus 256 KB). Nothing was changed."
        [[ ${FREE_VAR_KB:-0} -gt $NEED_VAR_KB ]] || no_room "only ${FREE_VAR_KB:-?} KB free on /var, --stash needs $NEED_VAR_KB KB there (the stash $S_STASH_KB KB, the upload $S_UPLOAD_KB KB, the backup $S_BACKUP_KB KB, and 100 MiB kept free). Nothing was changed."
        ok "$FREE_KB KB free on /, need $NEED_KB KB; $FREE_VAR_KB KB free on /var, need $NEED_VAR_KB KB"
    else
        ph 'df -k /'; ph 'df -k /private/var'
        [[ -n ${S_ROOT_KB:-} ]] && info "[dry-run] would need $NEED_KB KB free on / and $NEED_VAR_KB KB free on /var"
    fi
else
    step "2. Space on the system partition (need $NEED_KB KB$( (( FORCE_SYS )) && echo ': the payload alone, --force-system-partition'))"
    FORCED=""; (( FORCE_SYS )) && FORCED=" even with --force-system-partition (the payload alone, without the 20 MiB cushion: it must fit in case none of its files is on the phone yet)"
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        FREE_KB="$(ph 'df -k /' | sed -n 2p | tr -s ' ' | cut -d' ' -f4)"
        [[ ${FREE_KB:-0} -gt $NEED_KB ]] || no_room "only ${FREE_KB:-?} KB free on /, need $NEED_KB KB$FORCED. Restore with Legacy iOS Kit's --vot2g (it grows the partition by the payload, like its other tars), or build a smaller payload (bootstrap.sh --english-only)."
        (( FORCE_SYS )) && warn "--force-system-partition: the 20 MiB cushion on / is skipped. $FREE_KB KB free, the payload is $TAR_KB KB: if every file in it were new, $(( FREE_KB - TAR_KB )) KB would be left on / (each file it replaces, such as an earlier VOT2G install's, gives its room back)."
        ok "$FREE_KB KB free"
    else
        ph 'df -k /'
        (( FORCE_SYS )) && warn "--force-system-partition: the 20 MiB cushion on / is skipped (need only the payload, $NEED_KB KB); a real run says how much would be left if every file were new."
    fi
fi

if (( CHECK_SPACE )); then
    echo
    echo "SPACE CHECK DONE: there is room for $( (( STASH )) && echo 'an install with --stash' || echo 'an install on top')$( (( FORCE_SYS && ! STASH )) && echo ' with --force-system-partition (no 20 MiB cushion)'). Nothing was installed."
    exit 0
fi

step "3. Backing up what the payload would replace"
# Voice Control over an earlier VOT2G install (step 5 then restarts voiced and vot): asked now, before
# anything changes. voiced and its launchd plist are in none of these devices' own firmware (3.1.3 or
# 4.2.1), so either one there means VOT2G is installed (a stashed voiced is a link: -f follows it).
RESTART=0; NO_RESTART=""
if (( ! HAS_VC )); then
    NO_RESTART="This payload has no Voice Control, so the speech daemon and VoiceOver were not restarted."
elif [[ $VOT2G_DRY_RUN == 1 ]]; then
    ph "if [ -f $VOICED_BIN ] || [ -f $VOICED_PLIST ]; then echo vot2g-installed; else echo no-vot2g; fi"
    info "[dry-run] This payload has Voice Control. The command above asks whether VOT2G is already on the phone: only if it is are the speech daemon and VoiceOver restarted after unpacking (shown in step 5 as if it were)."
    RESTART=1
else
    prior="$(ph "if [ -f $VOICED_BIN ] || [ -f $VOICED_PLIST ]; then echo vot2g-installed; else echo no-vot2g; fi")"
    case "$prior" in
        vot2g-installed) RESTART=1
            info "This payload has Voice Control and VOT2G is already on the phone, so after unpacking the speech daemon and VoiceOver are restarted to run the new copy." ;;
        no-vot2g) NO_RESTART="VOT2G was not on the phone before this install, so no old speech daemon was running and nothing was restarted." ;;
        *) NO_RESTART="Could not tell whether VOT2G was already on the phone, so nothing was restarted. If Voice Control says No Match Found, restart the phone."
            warn "the phone did not answer whether VOT2G was already installed; the speech daemon will not be restarted" ;;
    esac
fi
LIST="$VOT2G_REPO/build/ipsw/live_files_$STAMP.txt"
run mkdir -p "$VOT2G_REPO/build/ipsw" "$VOT2G_REPO/backups/phone"
[[ $VOT2G_DRY_RUN == 1 ]] || tar -tf "$TAR" | grep -v '/$' > "$LIST"
put "$LIST" /var/tmp/vot2g_files.txt || die "upload failed"
# (counted in the shell: a phone jailbroken without Cydia's base system may have no wc)
ph "cd / && : > /var/tmp/vot2g_existing.txt && n=0 && while IFS= read -r f; do if [ -f \"\$f\" ]; then echo \"\$f\" >> /var/tmp/vot2g_existing.txt; n=\$((n + 1)); fi; done < /var/tmp/vot2g_files.txt; \
    if [ \$n -gt 0 ]; then tar -cf /var/root/vot2g-backup-$STAMP.tar -T /var/tmp/vot2g_existing.txt && echo backed up \$n files; else echo nothing to back up; fi" \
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

job_pid() { # <label> <launchctl list output>: the job's process number, "-" when it is not running, "none" when not loaded
    awk -v j="$1" '$NF == j { print $1; f = 1; exit } END { if (!f) print "none" }' <<< "$2"
}
is_num() { [[ $1 =~ ^[0-9]+$ ]]; }
restart_speech() { # step 5's second half: Voice Control installed over an earlier VOT2G install
    local before after vd_old vo_old vd_new vo_new i wait="${VOT2G_RESTART_WAIT:-2}"
    info "VoiceOver will go quiet for a few seconds while its speech daemon restarts."
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        ph 'launchctl list'
        ph "launchctl unload $VOICED_PLIST; launchctl load $VOICED_PLIST"
        info "[dry-run] then, only when VoiceOver is running:"
        ph 'launchctl stop com.apple.VoiceOverTouch'
        info "[dry-run] then launchctl list again, to check that their process numbers changed"
        return 0
    fi
    before="$(ph 'launchctl list')" || before=""
    vd_old="$(job_pid com.apple.voiced "$before")"; vo_old="$(job_pid com.apple.VoiceOverTouch "$before")"
    # voiced: OnDemand with a MachService and no KeepAlive, so a stopped voiced is not started again
    # until something asks for it; unload (SIGTERM, then SIGKILL) and load, as a reboot would load it
    ph "launchctl unload $VOICED_PLIST; launchctl load $VOICED_PLIST" \
        || warn "launchctl did not answer while restarting the speech daemon"
    # vot: KeepAlive while VoiceOver is on (its PathState file), so launchd starts it again at once
    if is_num "$vo_old"; then
        ph 'launchctl stop com.apple.VoiceOverTouch' || warn "launchctl did not answer while restarting VoiceOver"
    fi
    for i in 1 2 3 4 5; do   # up to five looks, VOT2G_RESTART_WAIT seconds apart, for VoiceOver to come back
        sleep "$wait"
        after="$(ph 'launchctl list')" || after=""
        vd_new="$(job_pid com.apple.voiced "$after")"; vo_new="$(job_pid com.apple.VoiceOverTouch "$after")"
        { ! is_num "$vo_old" || is_num "$vo_new"; } && break
    done
    if [[ $vd_new == none ]]; then
        warn "the speech daemon's launchd job is not loaded any more. Restart the phone, and it loads again with the new copy."
    elif is_num "$vd_old" && [[ $vd_new == "$vd_old" ]]; then
        warn "the speech daemon is still the old copy, process $vd_old. Restart the phone, and the new copy runs."
    elif is_num "$vd_old" && is_num "$vd_new"; then
        ok "The speech daemon restarted: the old copy, process $vd_old, is gone, and the new copy runs as process $vd_new."
    elif is_num "$vd_old"; then
        ok "The old speech daemon, process $vd_old, is gone. The new copy starts the next time something speaks."
    else
        ok "The speech daemon was not running, so the new copy starts the next time something speaks."
    fi
    if ! is_num "$vo_old"; then
        info "VoiceOver was not running, so it was not restarted. When it is turned on, it uses the new speech daemon."
    elif [[ $vo_new == "$vo_old" ]]; then
        warn "VoiceOver is still the old process, $vo_old. Restart the phone, and it connects to the new speech daemon."
    elif is_num "$vo_new"; then
        ok "VoiceOver restarted: the old process, $vo_old, is now process $vo_new, connected to the new speech daemon."
    else
        warn "VoiceOver has not started again yet. If it stays quiet, restart the phone."
    fi
    (( RESPRING )) || info "SpringBoard also loads Voice Control: until it restarts (respring, or restart the phone), Voice Control may still say No Match Found."
}
if (( RESTART )); then
    restart_speech
else
    info "$NO_RESTART"
fi

if (( HAS_FB )); then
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
