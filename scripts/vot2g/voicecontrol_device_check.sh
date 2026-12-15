#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G Voice Control on iPhone OS 3.1.3 (EXPERIMENTAL): eyes-free checks over USB SSH, for a tester who cannot
# see the screen (docs/voicecontrol-313.md, "Testing Voice Control without seeing the screen"). Every line it
# prints is a plain sentence, and the last line starts with PASS, FAIL or NOTE.
#
#   scripts/vot2g/voicecontrol_device_check.sh status|watch|speech [--host root@localhost] [--port 2222]
#                                              [--wait 60] [--langs en-US[,fr-FR...]] [--dry-run]
#
#   status  reads only: the model; whether the Voice Control VoiceServices is installed (it has the
#           recognition classes VOT2G's speech-only one lacks) and its size; the plug-ins and the recognition
#           data installed; whether the SpringBoard plist the phone reads has "voice-control"; whether voiced and
#           SpringBoard are running (their process numbers); how many crash reports each has; and Voice
#           Control's, voiced's and SpringBoard's lines in /var/log/syslog when the phone keeps it.
#   watch   for a live try: notes SpringBoard's and voiced's process numbers and crash reports, says what to
#           do (hold the Home button until Voice Control's sound, then say "play songs"), waits --wait
#           seconds, and reports whether both stayed up (the same process all along, no new crash report) and
#           what they logged. It changes nothing on the phone.
#   speech  the speech check: copies build/speechcmp/vot2g-speechcmp (scripts/vot2g/build_speechcmp.sh) and
#           BOTH VoiceServices builds (VOT2G's speech-only one from stage/rootfs and the Voice Control one from
#           build/voicecontrol) to /var/root/vot2g-speechcmp on the phone, renders the same phrases at the same
#           rates, pitches and volumes in each --langs language through each build in turn (VoiceOver keeps
#           talking meanwhile: only these files are compared), fetches the audio files and callback logs and
#           compares them byte for byte. PASS needs every file and both logs identical. The folder on the
#           phone is removed afterwards; nothing installed is changed.
#
# Before: the phone connected by USB, unlocked, jailbroken with OpenSSH (as for live_install.sh). With the
# default --host, when nothing answers SSH on --port, "iproxy <port> 22" is started (VOT2G_IPROXY, Legacy iOS
# Kit's in ./Legacy-iOS-Kit/bin, or iproxy on the PATH) and stopped at the end. SSH settings as
# live_install.sh: VOT2G_SSH_WRAP (for example "sshpass -p alpine"), VOT2G_SSH_OPTS_EXTRA.
# The phone needs: launchctl, ls, grep, cat, tar, rm, mkdir (a Legacy iOS Kit jailbreak has them).
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
CMD="${1:-}"; [[ $# -gt 0 ]] && shift
HOST=root@localhost; PORT=2222; WAIT=60; LANGS=en-US
while [[ $# -gt 0 ]]; do
    case "$1" in
        --host) HOST="$2"; shift 2 ;;
        --port) PORT="$2"; shift 2 ;;
        --wait) WAIT="$2"; shift 2 ;;
        --langs) LANGS="$2"; shift 2 ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        *) die "unknown option $1" ;;
    esac
done
case "$CMD" in
    status|watch|speech) ;;
    -h|--help|"") sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
    *) die "the first word is status, watch or speech" ;;
esac
[[ $WAIT =~ ^[0-9]+$ && $WAIT -ge 20 ]] || die "--wait takes a number of seconds, 20 or more"
[[ $LANGS =~ ^[A-Za-z_-]+(,[A-Za-z_-]+)*$ ]] || die "--langs takes locale names separated by commas, for example en-US,fr-FR"

VS=/System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices
PLUGINS=/System/Library/VoiceServices/PlugIns
REC=/System/Library/PrivateFrameworks/VoiceServices.framework/RecognitionResources/Express
SBAPP=/System/Library/CoreServices/SpringBoard.app
CRASH_DIRS="/var/mobile/Library/Logs/CrashReporter /var/logs/CrashReporter"
SYSLOG=/var/log/syslog
SYSLOG_RE='voiced|VSRecognition|VoiceControl|Voice Control|vsplugin|SBVoiceControl'
PH_DIR=/var/root/vot2g-speechcmp
TOOL="$VOT2G_REPO/build/speechcmp/vot2g-speechcmp"
VS_SPEECH="$VOT2G_REPO/stage/rootfs$VS"
VS_VC="$VOT2G_REPO/build/voicecontrol/rootfs$VS"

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

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-vccheck.XXXXXX")"
IPROXY_PID=""
cleanup() {
    [[ -n $IPROXY_PID ]] && kill "$IPROXY_PID" 2>/dev/null
    rm -rf "${WORK:?}/out-speech" "${WORK:?}/out-vc"
    rm -f "$WORK/iproxy.log" "$WORK/speech.tar" "$WORK/vc.tar"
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

job_pid() { # <launchd label>: its process number, or "-" when it is not running
    ph 'launchctl list' 2>/dev/null | awk -v l="$1" '$3 == l { print $1; found = 1 } END { if (!found) print "-" }'
}
crash_count() { # <process name>
    # shellcheck disable=SC2016
    ph "for d in $CRASH_DIRS; do ls \"\$d\" 2>/dev/null; done" 2>/dev/null | grep -c "^$1" || true
}
syslog_lines() {
    ph "if [ -f $SYSLOG ]; then grep -c '' $SYSLOG; else echo none; fi" 2>/dev/null
}
syslog_since() { # <line count before>
    ph "grep -n -E '$SYSLOG_RE' $SYSLOG" 2>/dev/null | awk -F: -v n="$1" '$1 > n { sub(/^[0-9]+:/, ""); print }'
}

say "Voice Control check: $CMD, phone at $HOST port $PORT."
if [[ $CMD == speech ]]; then
    [[ -x $TOOL ]] || die "No $TOOL: build it first with scripts/vot2g/build_speechcmp.sh."
    [[ -f $VS_SPEECH ]] || die "No speech-only VoiceServices at $VS_SPEECH."
    [[ -f $VS_VC ]] || die "No Voice Control VoiceServices at $VS_VC: build it first with scripts/vot2g/build_voicecontrol.sh."
fi
connect
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    say "Dry run: nothing was sent to the phone."
    say "NOTE: dry run only."
    exit 0
fi
# (uname -a ends "... iPhone1,1 arm M68AP Darwin": the board is the word ending in AP)
MODEL="$(ph 'uname -a' 2>/dev/null | tr ' ' '\n' | grep -E '^[A-Z][0-9]+AP$' | tail -1)"
case "$MODEL" in
    M68AP) NAME="original iPhone"; PLIST=M68AP ;; N82AP) NAME="iPhone 3G"; PLIST=M68AP ;;
    N45AP) NAME="first generation iPod touch"; PLIST=N45AP ;; N72AP) NAME="second generation iPod touch"; PLIST=N72AP ;;
    *) NAME="device $MODEL"; PLIST="" ;;
esac
VS_SIZE="$(ph "ls -l $VS 2>/dev/null" | awk '{ print $5 }')"
VS_KIND="$(ph "grep -c VSRecognitionSession $VS 2>/dev/null" | head -1)"
HAS_VC=no; [[ ${VS_KIND:-0} -gt 0 ]] && HAS_VC=yes

if [[ $CMD == status ]]; then
    say "The phone is an $NAME."
    if [[ -z $VS_SIZE ]]; then say "VoiceServices is not installed: this phone has no VOT2G build."
    elif [[ $HAS_VC == yes ]]; then say "The Voice Control VoiceServices is installed, $VS_SIZE bytes."
    else say "VOT2G's speech-only VoiceServices is installed, $VS_SIZE bytes, so Voice Control is not."; fi
    for p in Base iPod VoiceDial; do
        s="$(ph "ls -l $PLUGINS/$p.vsplugin/$p 2>/dev/null" | awk '{ print $5 }')"
        if [[ -n $s ]]; then say "The $p plug-in is installed, $s bytes."; else say "The $p plug-in is not installed."; fi
    done
    langs="$(ph "ls $REC 2>/dev/null" | grep '\.bin$' | sed 's/\.bin$//' | tr '\n' ' ')"
    if [[ -n $langs ]]; then say "Recognition data is installed for: $langs."; else say "No recognition data is installed."; fi
    if [[ -n $PLIST ]]; then
        n="$(ph "grep -c voice-control $SBAPP/$PLIST.plist 2>/dev/null" | head -1)"
        if [[ ${n:-0} -gt 0 ]]; then say "$PLIST.plist has the voice-control capability."
        else say "$PLIST.plist does not have the voice-control capability, so SpringBoard will not offer Voice Control."; fi
    fi
    for j in com.apple.voiced:voiced com.apple.SpringBoard:SpringBoard; do
        p="$(job_pid "${j%%:*}")"
        if [[ $p == - ]]; then say "${j#*:} is not running right now (voiced starts when something speaks)."; else say "${j#*:} is running, process $p."; fi
        say "The phone has $(crash_count "${j#*:}") ${j#*:} crash reports."
    done
    n="$(syslog_lines)"
    if [[ $n == none ]]; then
        say "The phone keeps no $SYSLOG, so there are no log lines to read (Cydia's \"syslogd to /var/log/syslog\" adds it)."
    else
        lines="$(syslog_since 0 | tail -6)"
        if [[ -n $lines ]]; then say "The last Voice Control lines in the system log:"; printf '  %s\n' "$lines"
        else say "The system log has no Voice Control lines."; fi
    fi
    say "NOTE: status only; nothing was changed."
    exit 0
fi

if [[ $CMD == watch ]]; then
    [[ $HAS_VC == yes ]] || { say "FAIL: the Voice Control VoiceServices is not installed. Install a payload built with --voice-control yes first."; exit 1; }
    S0="$(syslog_lines)"; SB0="$(job_pid com.apple.SpringBoard)"; VD0="$(job_pid com.apple.voiced)"
    CS0="$(crash_count SpringBoard)"; CV0="$(crash_count voiced)"
    say "Before: SpringBoard process $SB0, voiced process $VD0, $CS0 SpringBoard and $CV0 voiced crash reports."
    say "Now, on the phone: hold the Home button for about two seconds, until Voice Control plays its sound."
    say "Then say \"play songs\" clearly, close to the microphone. On an iPod touch, use Apple's earphones with the microphone."
    say "Other things to try: \"help\", which lists the commands, then \"cancel\". On an iPhone, \"call\" followed by a contact's name."
    say "Watching for $WAIT seconds."
    sleep "$WAIT"
    SB1="$(job_pid com.apple.SpringBoard)"; VD1="$(job_pid com.apple.voiced)"
    CS1="$(crash_count SpringBoard)"; CV1="$(crash_count voiced)"
    say "After: SpringBoard process $SB1, voiced process $VD1, $CS1 SpringBoard and $CV1 voiced crash reports."
    LOG=""; [[ $S0 != none ]] && LOG="$(syslog_since "$S0")"
    if [[ -n $LOG ]]; then say "Voice Control lines in the system log since the start:"; printf '  %s\n' "$LOG"
    elif [[ $S0 == none ]]; then say "The phone keeps no system log file, so nothing more can be read."
    else say "Nothing about Voice Control was written to the system log."; fi
    bad=""
    [[ $SB1 == "$SB0" && $SB1 != - ]] || bad+=" SpringBoard restarted or stopped;"
    (( CS1 > CS0 )) && bad+=" a new SpringBoard crash report;"
    (( CV1 > CV0 )) && bad+=" a new voiced crash report;"
    if [[ -n $bad ]]; then
        say "FAIL:$bad the newest crash report is in /var/mobile/Library/Logs/CrashReporter on the phone; please send it."
        exit 1
    fi
    say "PASS: SpringBoard and voiced stayed up. Say whether you heard the prompt, and whether the songs played; that part only a listener can tell."
    exit 0
fi

# speech
say "Copying the speech check and both VoiceServices builds to $PH_DIR on the phone."
ph "rm -rf $PH_DIR; mkdir -p $PH_DIR/speech $PH_DIR/vc $PH_DIR/out-speech $PH_DIR/out-vc" || die "Could not make $PH_DIR on the phone."
put "$TOOL" "$PH_DIR/vot2g-speechcmp" || die "Could not copy the speech check to the phone."
put "$VS_SPEECH" "$PH_DIR/speech/VoiceServices" || die "Could not copy a VoiceServices to the phone."
put "$VS_VC" "$PH_DIR/vc/VoiceServices" || die "Could not copy a VoiceServices to the phone."
ph "chmod 755 $PH_DIR/vot2g-speechcmp" || true
L="${LANGS//,/ }"
say "Rendering through VOT2G's speech-only VoiceServices. This takes a few minutes."
ph "cd $PH_DIR && ./vot2g-speechcmp $PH_DIR/speech/VoiceServices $PH_DIR/out-speech $L"; R1=$?
say "Rendering through the Voice Control VoiceServices."
ph "cd $PH_DIR && ./vot2g-speechcmp $PH_DIR/vc/VoiceServices $PH_DIR/out-vc $L"; R2=$?
ph "cd $PH_DIR && tar cf out-speech.tar out-speech && tar cf out-vc.tar out-vc" || die "Could not pack the results on the phone."
get "$PH_DIR/out-speech.tar" "$WORK/speech.tar" && get "$PH_DIR/out-vc.tar" "$WORK/vc.tar" || die "Could not fetch the results."
ph "rm -rf $PH_DIR" || true
(cd "$WORK" && tar xf speech.tar && tar xf vc.tar) || die "Could not unpack the results."
mkdir -p "$VOT2G_REPO/backups/phone"
stamp="$(date +%Y%m%d-%H%M%S)"
cp -R "$WORK/out-speech" "$VOT2G_REPO/backups/phone/speechcmp-$stamp-speech-only"
cp -R "$WORK/out-vc" "$VOT2G_REPO/backups/phone/speechcmp-$stamp-voice-control"
python3 -I -B - "$WORK/out-speech" "$WORK/out-vc" "$R1" "$R2" <<'EOF'
import hashlib, os, sys
a, b, r1, r2 = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
fa, fb = sorted(os.listdir(a)), sorted(os.listdir(b))
def h(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()
audio = [f for f in fa if f.endswith(".aiff")]
same = [f for f in audio if f in fb and h(os.path.join(a, f)) == h(os.path.join(b, f))]
la = open(os.path.join(a, "log.txt")).read().split("\n")[1:] if "log.txt" in fa else []
lb = open(os.path.join(b, "log.txt")).read().split("\n")[1:] if "log.txt" in fb else []
print("Speech-only build: %d audio files, the check %s." % (len(audio), "finished every case" if r1 == "0" else "reported failed cases"))
print("Voice Control build: %d audio files, the check %s." % (len([f for f in fb if f.endswith(".aiff")]),
      "finished every case" if r2 == "0" else "reported failed cases"))
print("%d of %d audio files are byte for byte identical." % (len(same), len(audio)))
print("The callback logs (start, every spoken range, finish) are %s." % ("identical" if la == lb and la else "DIFFERENT"))
for f in [f for f in audio if f not in same][:5]:
    print("  differs: " + f)
for x, y in [(x, y) for x, y in zip(la, lb) if x != y][:5]:
    print("  log: %r against %r" % (x, y))
ok = audio and len(same) == len(audio) and set(fa) == set(fb) and la == lb and r1 == "0" and r2 == "0"
print(("PASS: speech is the same with both VoiceServices builds." if ok else
       "FAIL: speech differs between the two VoiceServices builds (details above; both result folders are in backups/phone)."))
sys.exit(0 if ok else 1)
EOF
