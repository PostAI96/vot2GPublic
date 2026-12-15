#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G Zoom on iPhone OS 3.1.3 (EXPERIMENTAL): an eyes-free check over USB SSH, for a tester who cannot
# see the screen (docs/zoom-313.md, "Testing Zoom without seeing the screen"). Every line it prints is a
# plain sentence, and the last line starts with PASS, FAIL or NOTE.
#
#   scripts/vot2g/zoom_device_check.sh status|on|off [--host root@localhost] [--port 2222] [--wait 40]
#                                      [--force-with-voiceover] [--dry-run]
#
#   status  reads only: the model, whether ZoomTouch.bundle is installed and its size, Zoom's and
#           VoiceOver's settings, whether SpringBoard is running (its process number), how many
#           SpringBoard crash reports the phone has, and ZoomTouch's lines in /var/log/syslog.
#   on      turns Zoom on the way SpringBoard reads it at launch: ZoomTouchEnabled = true in mobile's
#           com.apple.Accessibility preferences (nothing else changes; a copy of the file is kept on the
#           phone, /var/root/vot2g-zoomcheck-accessibility.plist, the first time, and here in
#           backups/phone/), then restarts SpringBoard, which then loads ZoomTouch
#           (-[SpringBoard applicationDidFinishLaunching:] calls setZoomTouchEnabled: with
#           _AXSZoomTouchEnabled()). It then watches for --wait seconds: SpringBoard must keep one and
#           the same process the whole time (a crash makes launchd start a new one), no new SpringBoard
#           crash report may appear, and, when the phone keeps /var/log/syslog, ZoomTouch must have
#           logged "ZoomTouch Starting" and not "No AX tap present". If SpringBoard crashed, Zoom is
#           switched off again at once and SpringBoard restarted, so the phone is usable again.
#           VoiceOver and Zoom never run together (Settings turns one off for the other); with VoiceOver
#           on, "on" stops and says so, unless --force-with-voiceover.
#   off     ZoomTouchEnabled = false, restart SpringBoard, and the same watch.
#
# Before: the phone connected by USB, unlocked, jailbroken with OpenSSH (as for live_install.sh). With
# the default --host, when nothing answers SSH on --port, "iproxy <port> 22" is started (VOT2G_IPROXY,
# Legacy iOS Kit's in ./Legacy-iOS-Kit/bin, or iproxy on the PATH) and stopped at the end. SSH settings
# as live_install.sh: VOT2G_SSH_WRAP (for example "sshpass -p alpine"), VOT2G_SSH_OPTS_EXTRA.
# The phone needs: launchctl, killall, ls, grep, cat, chown, chmod, mv, rm (a Legacy iOS Kit jailbreak has them).
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
CMD="${1:-}"; [[ $# -gt 0 ]] && shift
HOST=root@localhost; PORT=2222; WAIT=40; FORCE_VO=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --host) HOST="$2"; shift 2 ;;
        --port) PORT="$2"; shift 2 ;;
        --wait) WAIT="$2"; shift 2 ;;
        --force-with-voiceover) FORCE_VO=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        *) die "unknown option $1" ;;
    esac
done
case "$CMD" in
    status|on|off) ;;
    -h|--help|"") sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
    *) die "the first word is status, on or off" ;;
esac
[[ $WAIT =~ ^[0-9]+$ && $WAIT -ge 15 ]] || die "--wait takes a number of seconds, 15 or more"

PREF=/var/mobile/Library/Preferences/com.apple.Accessibility.plist
PHONE_BACKUP=/var/root/vot2g-zoomcheck-accessibility.plist
ZT=/System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch
CRASH_DIRS="/var/mobile/Library/Logs/CrashReporter /var/logs/CrashReporter"
SYSLOG=/var/log/syslog
SYSLOG_RE='ZoomTouch|No AX tap present|NO TAP'

# shellcheck disable=SC2054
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
say() { printf '%s\n' "$*"; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-zoomcheck.XXXXXX")"
IPROXY_PID=""
cleanup() {
    [[ -n $IPROXY_PID ]] && kill "$IPROXY_PID" 2>/dev/null
    rm -f "$WORK/pref.plist" "$WORK/new.plist" "$WORK/iproxy.log"
    rmdir "$WORK" 2>/dev/null
}
trap cleanup EXIT

ssh_banner() {
    local banner=""
    { exec 3<>"/dev/tcp/127.0.0.1/$PORT"; } 2>/dev/null || return 1
    IFS= read -r -t "$1" banner <&3 || true
    exec 3<&- 3>&-
    [[ $banner == SSH-* ]]
}
connect() {
    [[ $VOT2G_DRY_RUN == 1 ]] && return 0
    if [[ $HOST == *@localhost || $HOST == *@127.0.0.1 ]] && ! ssh_banner 5; then
        local ip="${VOT2G_IPROXY:-}" b
        if [[ -z $ip ]]; then
            for b in "$VOT2G_REPO"/Legacy-iOS-Kit/bin/*/ "$VOT2G_REPO"/Legacy-iOS-Kit/bin/*/*/; do
                [[ -x ${b}iproxy ]] && { ip="${b}iproxy"; break; }
            done
            [[ -n $ip ]] || ip="$(command -v iproxy || true)"
        fi
        [[ -n $ip ]] || die "Nothing answers SSH on port $PORT and no iproxy was found. Start \"iproxy $PORT 22\" in another terminal, then run this again."
        "$ip" "$PORT" 22 > "$WORK/iproxy.log" 2>&1 &
        IPROXY_PID=$!
        local i
        for i in 1 2 3 4 5 6 7 8 9 10; do ssh_banner 1 && break; sleep 1; done
        ssh_banner 2 || die "The phone's SSH did not answer through iproxy on port $PORT. Check the USB cable, that the phone is unlocked, and that OpenSSH is installed."
    fi
    ph true || die "Logging in to the phone over SSH failed (the message above says why). Nothing was changed."
}

sb_pid() { # SpringBoard's process number, or "-" when it is not running
    ph 'launchctl list' 2>/dev/null | awk '$3 == "com.apple.SpringBoard" { print $1; found = 1 } END { if (!found) print "-" }'
}
crash_count() {
    # shellcheck disable=SC2016
    ph "for d in $CRASH_DIRS; do ls \"\$d\" 2>/dev/null; done" 2>/dev/null | grep -c '^SpringBoard' || true
}
syslog_lines() { # number of lines in the phone's syslog now, or "none"
    ph "if [ -f $SYSLOG ]; then grep -c '' $SYSLOG; else echo none; fi" 2>/dev/null
}
syslog_since() { # <line count before>: ZoomTouch's syslog lines written since
    ph "grep -n -E '$SYSLOG_RE' $SYSLOG" 2>/dev/null | awk -F: -v n="$1" '$1 > n { sub(/^[0-9]+:/, ""); print }'
}
read_pref() { # sets ZOOM_ON and VO_ON (yes/no) from the phone's preferences file
    rm -f "$WORK/pref.plist"
    if ph "[ -f $PREF ]"; then get "$PREF" "$WORK/pref.plist" || die "Could not read $PREF from the phone."; fi
    local out
    out="$(python3 -I -B - "$WORK/pref.plist" <<'EOF'
import os, plistlib, sys
p = sys.argv[1]
d = plistlib.load(open(p, "rb")) if os.path.isfile(p) else {}
print("yes" if d.get("ZoomTouchEnabled") else "no", "yes" if d.get("VoiceOverTouchEnabled") else "no")
EOF
)" || die "Could not read the preferences file."
    ZOOM_ON="${out% *}"; VO_ON="${out#* }"
}
write_zoom_pref() { # <true|false>: sets ZoomTouchEnabled only, keeping every other setting and the file's owner
    local v="$1" stamp
    stamp="$(date +%Y%m%d-%H%M%S)"
    if [[ -f $WORK/pref.plist ]]; then
        mkdir -p "$VOT2G_REPO/backups/phone"
        cp -f "$WORK/pref.plist" "$VOT2G_REPO/backups/phone/com.apple.Accessibility-$stamp.plist"
        ph "[ -f $PHONE_BACKUP ] || cp -p $PREF $PHONE_BACKUP" || die "Could not keep a copy of the preferences on the phone. Nothing was changed."
    fi
    python3 -I -B - "$WORK/pref.plist" "$WORK/new.plist" "$v" <<'EOF' || die "Could not write the new preferences."
import os, plistlib, sys
src, dst, v = sys.argv[1], sys.argv[2], sys.argv[3] == "true"
d = plistlib.load(open(src, "rb")) if os.path.isfile(src) else {}
d["ZoomTouchEnabled"] = v
plistlib.dump(d, open(dst, "wb"), fmt=plistlib.FMT_BINARY)
EOF
    put "$WORK/new.plist" /var/tmp/vot2g-zoomcheck.plist || die "Could not copy the new preferences to the phone. Nothing was changed."
    ph "if [ -f $PREF ]; then cat /var/tmp/vot2g-zoomcheck.plist > $PREF; else mv /var/tmp/vot2g-zoomcheck.plist $PREF && chown mobile:mobile $PREF && chmod 600 $PREF; fi; rm -f /var/tmp/vot2g-zoomcheck.plist" \
        || die "Could not write $PREF on the phone."
}
respring() {
    # SIGKILL, so SpringBoard writes nothing back on its way out; launchd starts it again at once.
    ph 'killall -9 SpringBoard' > /dev/null 2>&1
}
watch_springboard() { # <seconds>: sets WATCH_OK (yes/no), WATCH_PIDS
    local secs="$1" first="" p t=0 pids=""
    WATCH_OK=yes
    sleep 10; t=10
    while (( t <= secs )); do
        p="$(sb_pid)"
        pids+="$p "
        if [[ $p == - ]]; then WATCH_OK=no
        elif [[ -z $first ]]; then first="$p"
        elif [[ $p != "$first" ]]; then WATCH_OK=no
        fi
        sleep 5; t=$((t + 5))
    done
    WATCH_PIDS="${pids% }"
}

say "Zoom check: $CMD, phone at $HOST port $PORT."
connect
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    say "Dry run: nothing was sent to the phone."
    say "NOTE: dry run only."
    exit 0
fi
# (uname -a ends "... iPhone1,1 arm M68AP Darwin": the board is the word ending in AP)
MODEL="$(ph 'uname -a' 2>/dev/null | tr ' ' '\n' | grep -E '^[A-Z][0-9]+AP$' | tail -1)"
case "$MODEL" in
    M68AP) NAME="original iPhone" ;; N82AP) NAME="iPhone 3G" ;; N45AP) NAME="first generation iPod touch" ;;
    N72AP) NAME="second generation iPod touch" ;; *) NAME="device $MODEL" ;;
esac
ZT_SIZE="$(ph "ls -l $ZT 2>/dev/null" | awk '{ print $5 }')"
read_pref

if [[ $CMD == status ]]; then
    say "The phone is an $NAME."
    if [[ -n $ZT_SIZE ]]; then say "ZoomTouch is installed, $ZT_SIZE bytes."; else say "ZoomTouch is not installed: this phone has no VOT2G Zoom build."; fi
    say "Zoom is $( [[ $ZOOM_ON == yes ]] && echo on || echo off ) and VoiceOver is $( [[ $VO_ON == yes ]] && echo on || echo off ) in the settings."
    p="$(sb_pid)"
    if [[ $p == - ]]; then say "SpringBoard is not running right now."; else say "SpringBoard is running, process $p."; fi
    say "The phone has $(crash_count) SpringBoard crash reports."
    n="$(syslog_lines)"
    if [[ $n == none ]]; then
        say "The phone keeps no $SYSLOG, so there are no log lines to read (Cydia's \"syslogd to /var/log/syslog\" adds it)."
    else
        lines="$(syslog_since 0 | tail -5)"
        if [[ -n $lines ]]; then say "ZoomTouch's last lines in the system log:"; printf '  %s\n' "$lines"
        else say "The system log has no ZoomTouch lines."; fi
    fi
    say "NOTE: status only; nothing was changed."
    exit 0
fi

[[ -n $ZT_SIZE ]] || { say "FAIL: ZoomTouch is not installed on this phone ($ZT). Install a payload built with --zoom yes first."; exit 1; }
if [[ $CMD == on && $VO_ON == yes && $FORCE_VO == 0 ]]; then
    say "VoiceOver is on. VoiceOver and Zoom never run together: Settings turns one off before the other goes on."
    say "Turn VoiceOver off first, for example with Triple-click Home, then run this again; \"off\" afterwards, then Triple-click Home turns VoiceOver back on."
    say "NOTE: nothing was changed. --force-with-voiceover runs the check with both on."
    exit 2
fi
WANT=$([[ $CMD == on ]] && echo true || echo false)
C0="$(crash_count)"; S0="$(syslog_lines)"; P0="$(sb_pid)"
say "Before: SpringBoard process $P0, $C0 SpringBoard crash reports."
write_zoom_pref "$WANT"
say "Zoom is now set $CMD in the settings. Restarting SpringBoard, then watching it for $WAIT seconds."
respring
watch_springboard "$WAIT"
C1="$(crash_count)"
NEW_CRASH=$((C1 - C0))
LOG=""; [[ $S0 != none ]] && LOG="$(syslog_since "$S0")"
if [[ $WATCH_OK == yes && $NEW_CRASH -le 0 ]]; then
    say "SpringBoard stayed up: one and the same process the whole time (process numbers seen: $WATCH_PIDS), and no new crash report."
else
    say "SpringBoard did not stay up: process numbers seen: $WATCH_PIDS; $NEW_CRASH new SpringBoard crash reports."
fi
if [[ $S0 == none ]]; then
    say "The phone keeps no system log file, so ZoomTouch's own messages cannot be checked."
elif [[ -n $LOG ]]; then
    say "ZoomTouch's messages in the system log since the restart:"; printf '  %s\n' "$LOG"
else
    say "ZoomTouch wrote nothing to the system log since the restart."
fi

if [[ $CMD == off ]]; then
    if [[ $WATCH_OK == yes && $NEW_CRASH -le 0 ]]; then say "PASS: Zoom is off and SpringBoard is running normally."; exit 0; fi
    say "FAIL: Zoom is off, but SpringBoard did not stay up. Reboot the phone; if that does not help, restore with Legacy iOS Kit."; exit 1
fi
if [[ $WATCH_OK != yes || $NEW_CRASH -gt 0 ]]; then
    say "Switching Zoom off again so the phone is usable."
    read_pref; write_zoom_pref false; respring; watch_springboard 30
    [[ $WATCH_OK == yes ]] && say "Zoom is off again and SpringBoard is running." || say "SpringBoard is still not staying up after Zoom was switched off: reboot the phone."
    say "FAIL: SpringBoard crashed with Zoom on. The newest SpringBoard crash report is in /var/mobile/Library/Logs/CrashReporter on the phone; please send it."
    exit 1
fi
if grep -q -E 'No AX tap present|NO TAP' <<< "$LOG"; then
    say "FAIL: ZoomTouch loaded, but it says SpringBoard gave it no accessibility event tap, so zoom gestures will not work. Zoom is still on; run \"off\" to switch it off."
    exit 1
fi
if [[ $S0 == none ]]; then
    say "PASS, without the log: Zoom is on and SpringBoard stays up. Try a three-finger double tap to zoom; run \"off\" to switch Zoom off."
elif grep -q 'ZoomTouch Starting' <<< "$LOG"; then
    say "PASS: Zoom is on, ZoomTouch started, and SpringBoard stays up. Try a three-finger double tap to zoom; run \"off\" to switch Zoom off."
else
    say "FAIL: SpringBoard stays up, but ZoomTouch did not say it started, so it probably was not loaded. Zoom is still on in the settings; run \"off\" to switch it off."
    exit 1
fi
exit 0
