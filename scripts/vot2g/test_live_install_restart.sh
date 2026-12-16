#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of live_install.sh's speech daemon restart (step 5): ONLY when the payload has Voice Control
# AND VOT2G was already on the phone, voiced is unloaded and loaded again, then VoiceOver (when it runs)
# is stopped so launchd starts it again, before any respring; their process numbers are checked. No
# device: ssh and scp are stubs acting on a folder standing in for the phone's /, and launchctl is a
# stub that keeps the jobs and their process numbers in a file (stop or unload gives a new process,
# unless STUB_STUCK=1), killall a stub that only records.
#
#   scripts/vot2g/test_live_install_restart.sh [-v]
#
# Checks: all four cases, Voice Control in the payload or not, crossed with VOT2G already on the phone
# or a fresh phone: only the first restarts anything, and each of the other three says in one sentence
# why nothing was restarted, loading the jobs as before; the question to the phone is asked before
# anything is unpacked; the order is voiced (unload, load), then VoiceOver (stop), then SpringBoard
# (--respring); VoiceOver off is not restarted; a launchd that does not restart them gives warnings
# saying a restart of the phone does it, and the install still ends well; a phone that does not answer
# the question restarts nothing; --stash restarts the same way; --dry-run prints the question and the
# restart commands, runs nothing, and says which way the payload check went; --check-space restarts
# and asks nothing. VOT2G_TEST_KEEP=1 keeps the temporary folder.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-restart-test.XXXXXX")" && pwd -P)"
[[ ${VOT2G_TEST_KEEP:-0} == 1 ]] && echo "keeping $T" || trap 'rm -rf "${T:?}"' EXIT
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
check() { local d="$1"; shift; if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
has()   { if grep -qF -- "$2" "$T/out"; then pass "$1"; else fail "$1 (no \"$2\" in the output)"; sed 's/^/    | /' "$T/out"; fi; }
hasnt() { if grep -qF -- "$2" "$T/out"; then fail "$1 (\"$2\" in the output)"; sed 's/^/    | /' "$T/out"; else pass "$1"; fi; }
logged()    { if grep -qF -- "$2" "$STUB_LOG"; then pass "$1"; else fail "$1 (no \"$2\" sent)"; sed 's/^/    | /' "$STUB_LOG"; fi; }
notlogged() { if grep -qF -- "$2" "$STUB_LOG"; then fail "$1 (\"$2\" sent)"; sed 's/^/    | /' "$STUB_LOG"; else pass "$1"; fi; }
rc_is() { if [[ $RC == "$2" ]]; then pass "$1"; else fail "$1 (exit $RC, not $2)"; sed 's/^/    | /' "$T/out"; fi; }
line_of() { grep -nF -- "$2" "$1" | head -1 | cut -d: -f1; }   # <file> <text>: the first line holding it
before() { # <description> <file> <text a> <text b>: a appears, and before b
    local a b; a="$(line_of "$2" "$3")"; b="$(line_of "$2" "$4")"
    if [[ -n $a && -n $b ]] && (( a < b )); then pass "$1"; else fail "$1 (\"$3\" at line ${a:-none}, \"$4\" at ${b:-none})"; sed 's/^/    | /' "$2"; fi
}

mkdir -p "$T/repo/scripts/vot2g" "$T/bin"
cp "$HERE/live_install.sh" "$HERE/lib.sh" "$T/repo/scripts/vot2g/"
[[ -f $HERE/stash_plan.py ]] && cp "$HERE/stash_plan.py" "$T/repo/scripts/vot2g/"
LIVE="$T/repo/scripts/vot2g/live_install.sh"

# ---- stubs -----------------------------------------------------------------------------------------
cat > "$T/bin/ssh" <<'EOF'
#!/usr/bin/env bash
# stub ssh: the last argument is the command; paths on the phone are rewritten into $FAKE.
cmd="${!#}"; echo "ssh $cmd" >> "$STUB_LOG"
case "$cmd" in
    'uname -a') echo "Darwin iPhone 10.0.0d3 Darwin Kernel Version 10.0.0d3: root:xnu-1357.5.30~3/RELEASE_ARM_S5L8900X M68AP"; exit 0 ;;
    *ProductBuildVersion*) printf '\t<key>ProductBuildVersion</key>\n\t<string>7E18</string>\n'; exit 0 ;;
    'df -k /') printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk0s1 600000 1 900000 10%% /\n'; exit 0 ;;
    'df -k /private/var') printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk0s2 8000000 1 900000 50%% /private/var\n'; exit 0 ;;
    *'echo vot2g-installed'*) [[ -n ${STUB_PROBE:-} ]] && { echo "$STUB_PROBE"; exit 0; } ;;
esac
cmd="${cmd//\/var\//$FAKE/var/}"; cmd="${cmd//\/System\//$FAKE/System/}"; cmd="${cmd//cd \/ /cd $FAKE/ }"
cmd="${cmd//chown root:wheel/: }"
exec sh -c "$cmd"
EOF
cat > "$T/bin/scp" <<'EOF'
#!/usr/bin/env bash
# stub scp: uploads go to $FAKE/<path>; the stash scripts get their R/S/B lines pointed into $FAKE.
src="${@: -2:1}"; dst="${!#}"; echo "scp ${src/#*:/phone:} ${dst/#*:/phone:}" >> "$STUB_LOG"
if [[ $dst == *:* ]]; then
    d="$FAKE${dst#*:}"; cp "$src" "$d" || exit 1
    case "$d" in *.sh) sed -i.bak -e "s|^R=''\$|R='$FAKE'|" -e "s|^S='/var|S='$FAKE/var|" -e "s|^B='/var|B='$FAKE/var|" "$d" && rm -f "$d.bak" ;; esac
else
    cp "$FAKE${src#*:}" "$dst"
fi
EOF
cat > "$T/bin/launchctl" <<'EOF'
#!/usr/bin/env bash
# stub launchctl: the loaded jobs in $LD_STATE, one "<label> <pid or ->" per line. unload removes a
# job, load adds one not running (both jobs start on demand or on their trigger file); stop gives a
# running job a new process (+100), as KeepAlive does, and a stopped vot's successor asks for voiced,
# which then starts (pid 500). STUB_STUCK=1: nothing changes, as if launchd did not restart anything.
echo "launchctl $*" >> "$STUB_LOG"
touch "$LD_STATE"
label() { local b="${1##*/}"; echo "${b%.plist}"; }
pid_of() { awk -v j="$1" '$1 == j { print $2 }' "$LD_STATE"; }
set_job() { { grep -v "^$1 " "$LD_STATE"; [[ -n $2 ]] && echo "$1 $2"; } > "$LD_STATE.new"; mv "$LD_STATE.new" "$LD_STATE"; }
case "$1" in
    list) printf 'PID\tStatus\tLabel\n'; while read -r j p; do printf '%s\t0\t%s\n' "$p" "$j"; done < "$LD_STATE" ;;
    load) j="$(label "$2")"; [[ -n $(pid_of "$j") ]] && { echo "$j: Already loaded" >&2; exit 0; }
          [[ ${STUB_STUCK:-0} == 1 ]] && exit 0; set_job "$j" - ;;
    unload) [[ ${STUB_STUCK:-0} == 1 ]] && exit 0; set_job "$(label "$2")" "" ;;
    stop) [[ ${STUB_STUCK:-0} == 1 ]] && exit 0; p="$(pid_of "$2")"
          if [[ $p =~ ^[0-9]+$ ]]; then
              set_job "$2" $(( p + 100 ))
              [[ $2 == com.apple.VoiceOverTouch && $(pid_of com.apple.voiced) == - ]] && set_job com.apple.voiced 500
          fi ;;
esac
exit 0
EOF
printf '#!/bin/sh\necho "killall $*" >> "$STUB_LOG"\nexit 0\n' > "$T/bin/killall"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/chown"   # (the stub ssh drops "chown root:wheel"; this one only answers command -v)
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" STUB_LOG="$T/ssh.log" LD_STATE="$T/launchd.state" FAKE NO_COLOR=1 COPYFILE_DISABLE=1
export VOT2G_NO_IPROXY=1 VOT2G_TEST_NO_HARDWARE=1 VOT2G_RESTART_WAIT=0
unset VOT2G_DRY_RUN VOT2G_SSH_WRAP VOT2G_SSH_OPTS_EXTRA STUB_STUCK STUB_PROBE

# ---- payloads (with and without Voice Control) and phones (fresh, or with VOT2G) -------------------
mk_payload() { # <out tar> <vc yes|no>
    local P="$T/payload_$2" L
    L="$P/System/Library"
    mkdir -p "$L/LaunchDaemons" "$L/PrivateFrameworks/VoiceServices.framework/Support" "$L/CoreServices/VoiceOverTouch.app"
    echo new-voiced > "$L/PrivateFrameworks/VoiceServices.framework/Support/voiced"
    echo new-vs > "$L/PrivateFrameworks/VoiceServices.framework/VoiceServices"
    echo new-vot > "$L/CoreServices/VoiceOverTouch.app/vot"
    echo plist > "$L/LaunchDaemons/com.apple.voiced.plist"; echo plist > "$L/LaunchDaemons/com.apple.VoiceOverTouch.plist"
    if [[ $2 == yes ]]; then mkdir -p "$L/VoiceServices/PlugIns/Base.vsplugin" && echo base > "$L/VoiceServices/PlugIns/Base.vsplugin/Base"; fi
    tar -cf "$1" -C "$P" System
}
mk_phone() { # <fresh|vot2g> [voiceover-off]: the stand-in phone, and launchd's jobs on it
    FAKE="$T/phone"; rm -rf "${FAKE:?}"
    mkdir -p "$FAKE/System/Library/LaunchDaemons" "$FAKE/var/tmp" "$FAKE/var/root" "$FAKE/var/mobile/Library/Preferences"
    : > "$LD_STATE"
    if [[ $1 == vot2g ]]; then   # an earlier VOT2G install: speech-only VoiceServices, both jobs loaded
        mkdir -p "$FAKE/System/Library/PrivateFrameworks/VoiceServices.framework/Support"
        echo old-voiced > "$FAKE/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced"
        echo plist > "$FAKE/System/Library/LaunchDaemons/com.apple.voiced.plist"
        echo plist > "$FAKE/System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist"
        if [[ ${2:-} == voiceover-off ]]; then printf 'com.apple.voiced -\ncom.apple.VoiceOverTouch -\n' > "$LD_STATE"
        else printf 'com.apple.voiced 65\ncom.apple.VoiceOverTouch 80\n' > "$LD_STATE"; fi
    fi
}
# live <args...>: live_install.sh on the iPhone 2G on 3.1.3; RC its exit status, T/out its output
# (a dry run prints each command quoted with printf %q: the backslashes are taken out of T/out)
live() {
    : > "$STUB_LOG"; bash "$LIVE" --device iPhone1,1 --os 3.1.3 "$@" > "$T/out.raw" 2>&1; RC=$?
    sed 's/\\//g' "$T/out.raw" > "$T/out"
}
mk_payload "$T/vc.tar" yes; mk_payload "$T/novc.tar" no
UNLOAD="launchctl unload $T/phone/System/Library/LaunchDaemons/com.apple.voiced.plist"
LOAD="launchctl load $T/phone/System/Library/LaunchDaemons/com.apple.voiced.plist"
STOP="launchctl stop com.apple.VoiceOverTouch"

# ---- 1. Voice Control, over an earlier VOT2G install: restarted, in order --------------------------
mk_phone vot2g; live --tar "$T/vc.tar" --respring
rc_is "VC + update: installs" 0
has "VC + update: says why it restarts" "This payload has Voice Control and VOT2G is already on the phone"
has "VC + update: the spoken warning first" "VoiceOver will go quiet for a few seconds while its speech daemon restarts."
before "VC + update: the warning comes before the result" "$T/out" "VoiceOver will go quiet" "The speech daemon restarted"
logged "VC + update: voiced unloaded" "$UNLOAD"
logged "VC + update: VoiceOver stopped (launchd starts it again)" "$STOP"
before "VC + update: the question is asked before the payload is unpacked" "$STUB_LOG" "echo vot2g-installed" "tar -xpf"
before "VC + update: the question is asked before the backup" "$STUB_LOG" "echo vot2g-installed" "vot2g-backup-"
before "VC + update: unpacked before voiced is restarted" "$STUB_LOG" "tar -xpf" "$UNLOAD"
before "VC + update: voiced unloaded, then loaded" "$STUB_LOG" "$UNLOAD" "$LOAD"
before "VC + update: voiced before VoiceOver" "$STUB_LOG" "$LOAD" "$STOP"
before "VC + update: VoiceOver before SpringBoard" "$STUB_LOG" "$STOP" "killall SpringBoard"
has "VC + update: voiced's new process reported" "The speech daemon restarted: the old copy, process 65, is gone, and the new copy runs as process 500."
has "VC + update: vot's new process reported" "VoiceOver restarted: the old process, 80, is now process 180"
hasnt "VC + update: no warning" "WARNING"
hasnt "VC + update, --respring: no reminder to respring" "SpringBoard also loads Voice Control"
check "VC + update: the new voiced is on the phone" grep -qx new-voiced "$T/phone/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced"
has "VC + update: ends well" "LIVE INSTALL DONE"
# without --respring: still restarted, and it says SpringBoard needs a restart too
mk_phone vot2g; live --tar "$T/vc.tar"
rc_is "VC + update, no --respring: installs" 0
logged "VC + update, no --respring: voiced still restarted" "$UNLOAD"
notlogged "VC + update, no --respring: SpringBoard left alone" "killall"
has "VC + update, no --respring: says SpringBoard needs a restart" "SpringBoard also loads Voice Control"
# VoiceOver off: voiced restarted, vot not
mk_phone vot2g voiceover-off; live --tar "$T/vc.tar" --respring
rc_is "VC + update, VoiceOver off: installs" 0
logged "VC + update, VoiceOver off: voiced restarted" "$UNLOAD"
notlogged "VC + update, VoiceOver off: VoiceOver not stopped" "$STOP"
has "VC + update, VoiceOver off: says voiced was not running" "The speech daemon was not running, so the new copy starts the next time something speaks."
has "VC + update, VoiceOver off: says VoiceOver was not restarted" "VoiceOver was not running, so it was not restarted."
# launchd does not restart them: warnings with the way out, and the install still ends well
mk_phone vot2g; STUB_STUCK=1 live --tar "$T/vc.tar" --respring
rc_is "VC + update, restart fails: the install does not fail" 0
has "VC + update, restart fails: voiced still old, restart the phone" "the speech daemon is still the old copy, process 65. Restart the phone, and the new copy runs."
has "VC + update, restart fails: vot still old, restart the phone" "VoiceOver is still the old process, 80. Restart the phone"
has "VC + update, restart fails: ends" "LIVE INSTALL DONE"
logged "VC + update, restart fails: SpringBoard still resprung" "killall SpringBoard"
# the phone does not answer the question: nothing restarted
mk_phone vot2g; STUB_PROBE=garbled live --tar "$T/vc.tar" --respring
rc_is "no answer to the question: installs" 0
has "no answer to the question: says so" "Could not tell whether VOT2G was already on the phone, so nothing was restarted."
notlogged "no answer to the question: nothing unloaded" "launchctl unload"
notlogged "no answer to the question: nothing stopped" "launchctl stop"

# ---- 2. Voice Control on a fresh phone: loaded as before, nothing restarted ------------------------
mk_phone fresh; live --tar "$T/vc.tar" --respring
rc_is "VC + fresh: installs" 0
has "VC + fresh: one sentence why nothing was restarted" "VOT2G was not on the phone before this install, so no old speech daemon was running and nothing was restarted."
logged "VC + fresh: voiced loaded as before" "$LOAD"
notlogged "VC + fresh: nothing unloaded" "launchctl unload"
notlogged "VC + fresh: nothing stopped" "launchctl stop"
hasnt "VC + fresh: no quiet warning" "VoiceOver will go quiet"
logged "VC + fresh: --respring as before" "killall SpringBoard"

# ---- 3. no Voice Control, over VOT2G and on a fresh phone: nothing restarted, nothing asked --------
for ph in vot2g fresh; do
    mk_phone "$ph"; live --tar "$T/novc.tar" --respring
    rc_is "no VC + $ph: installs" 0
    has "no VC + $ph: one sentence why nothing was restarted" "This payload has no Voice Control, so the speech daemon and VoiceOver were not restarted."
    notlogged "no VC + $ph: the phone is not asked" "echo vot2g-installed"
    notlogged "no VC + $ph: nothing unloaded" "launchctl unload"
    notlogged "no VC + $ph: nothing stopped" "launchctl stop"
    hasnt "no VC + $ph: no quiet warning" "VoiceOver will go quiet"
    logged "no VC + $ph: --respring as before" "killall SpringBoard"
done
check "no VC + fresh: the jobs loaded as before" grep -q "^com.apple.voiced -\$" "$LD_STATE"

# ---- 4. --stash: the same restart ------------------------------------------------------------------
if [[ -f $T/repo/scripts/vot2g/stash_plan.py ]] && grep -q -- '--stash' "$LIVE" && command -v python3 > /dev/null; then
    mk_phone vot2g; live --tar "$T/vc.tar" --respring --stash
    rc_is "--stash, VC + update: installs" 0
    before "--stash, VC + update: asked before unpacking" "$STUB_LOG" "echo vot2g-installed" "tar -xpf"
    before "--stash, VC + update: voiced, then VoiceOver" "$STUB_LOG" "$UNLOAD" "$STOP"
    before "--stash, VC + update: VoiceOver, then SpringBoard" "$STUB_LOG" "$STOP" "killall SpringBoard"
    has "--stash, VC + update: voiced's new process reported" "The speech daemon restarted"
    mk_phone fresh; live --tar "$T/vc.tar" --respring --stash
    rc_is "--stash, VC + fresh: installs" 0
    notlogged "--stash, VC + fresh: nothing unloaded" "launchctl unload"
    has "--stash, VC + fresh: says why" "VOT2G was not on the phone before this install"
fi

# ---- 5. --dry-run: the question and the commands printed, nothing run -----------------------------
mk_phone vot2g; live --tar "$T/vc.tar" --respring --dry-run
rc_is "--dry-run, VC: passes" 0
has "--dry-run, VC: says the payload has Voice Control" "[dry-run] This payload has Voice Control."
has "--dry-run, VC: prints the question" "echo vot2g-installed"
has "--dry-run, VC: prints the warning" "VoiceOver will go quiet"
has "--dry-run, VC: prints voiced's restart" "launchctl unload /System/Library/LaunchDaemons/com.apple.voiced.plist; launchctl load /System/Library/LaunchDaemons/com.apple.voiced.plist"
has "--dry-run, VC: prints VoiceOver's restart" "launchctl stop com.apple.VoiceOverTouch"
before "--dry-run, VC: voiced, VoiceOver, SpringBoard in order" "$T/out" "launchctl unload /System" "launchctl stop com.apple.VoiceOverTouch"
before "--dry-run, VC: SpringBoard last" "$T/out" "launchctl stop com.apple.VoiceOverTouch" "killall SpringBoard"
check "--dry-run, VC: nothing sent to the phone" test ! -s "$STUB_LOG"
check "--dry-run, VC: launchd untouched" grep -q "^com.apple.voiced 65\$" "$LD_STATE"
live --tar "$T/novc.tar" --respring --dry-run
rc_is "--dry-run, no VC: passes" 0
has "--dry-run, no VC: says why nothing would be restarted" "This payload has no Voice Control"
hasnt "--dry-run, no VC: no restart printed" "launchctl unload"
hasnt "--dry-run, no VC: no question printed" "echo vot2g-installed"

# ---- 6. --check-space: nothing asked, nothing restarted --------------------------------------------
if grep -q -- '--check-space' "$LIVE"; then
    mk_phone vot2g; live --tar "$T/vc.tar" --respring --check-space
    rc_is "--check-space, VC + update: room" 0
    has "--check-space: done" "SPACE CHECK DONE"
    notlogged "--check-space: the phone is not asked" "echo vot2g-installed"
    check "--check-space: launchctl never run" bash -c "! grep -q '^launchctl ' '$STUB_LOG'"
    check "--check-space: killall never run" bash -c "! grep -q '^killall ' '$STUB_LOG'"
    hasnt "--check-space: no quiet warning" "VoiceOver will go quiet"
    check "--check-space: launchd untouched" grep -q "^com.apple.voiced 65\$" "$LD_STATE"
fi

echo; echo "$PASS passed, $FAIL failed"
(( FAIL == 0 ))
