#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of how live_install.sh reaches the phone: iproxy started for you, the SSH login checked on
# its own, and the model check quoting uname. No device and no real iproxy: ssh and sshpass are stubs,
# and iproxy is a stand-in (a small Python server on a free local port that greets like an SSH server,
# or stays silent, or stops at once). Every run uses --check-space (steps 1 and 2 only).
#
#   scripts/vot2g/test_live_install_ssh.sh [-v]
#
# Checks: nothing answering on the port starts iproxy (with "<port> 22 -s 127.0.0.1"), waits for the
# banner and stops it again when the script ends (also when the script is stopped with TERM); an SSH
# server already answering there (the user's own iproxy, or setup.sh's) is used and left running;
# Legacy iOS Kit's iproxy is found where setup.sh lays it out (Legacy-iOS-Kit next to worktrees/, the
# branch in worktrees/421 or, in the private repository, worktrees/publish/421); a phone that never answers, an iproxy that stops at once, and no iproxy at all each
# stop with their own message; --host elsewhere, VOT2G_NO_IPROXY=1 and --dry-run start nothing; a
# failed SSH login (ssh 255, sshpass 5) is reported as an SSH failure, never as the wrong device; the
# wrong model quotes what uname -a said; ssh is given StrictHostKeyChecking=no,
# UserKnownHostsFile=/dev/null and LogLevel=ERROR. VOT2G_TEST_KEEP=1 keeps the temporary folder.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-ssh-test.XXXXXX")" && pwd -P)"
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
check() { local d="$1"; shift; if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
has()   { if grep -qF -- "$2" "$T/out"; then pass "$1"; else fail "$1 (no \"$2\" in the output)"; sed 's/^/    | /' "$T/out"; fi; }
hasnt() { if grep -qF -- "$2" "$T/out"; then fail "$1 (\"$2\" in the output)"; sed 's/^/    | /' "$T/out"; else pass "$1"; fi; }
rc_is() { if [[ $RC == "$2" ]]; then pass "$1"; else fail "$1 (exit $RC, not $2)"; sed 's/^/    | /' "$T/out"; fi; }
PYTHON="$(command -v python3)" || { echo "FAIL: python3 is needed for the stand-in iproxy"; exit 1; }

# every stand-in server writes "<pid> <args>" to a log; all of them are stopped at the end
cleanup() {
    local pid
    for pid in $(cat "$T"/*.servers 2>/dev/null | cut -d' ' -f1); do kill "$pid" 2>/dev/null; done
    if [[ ${VOT2G_TEST_KEEP:-0} == 1 ]]; then echo "keeping $T"; else rm -rf "${T:?}"; fi
}
trap cleanup EXIT

# ---- the scripts: a build branch's worktree in a setup.sh clone (worktrees/<branch> next to
# Legacy-iOS-Kit), so live_install.sh's VOT2G_REPO is that worktree
W="$T/setup/worktrees/421"
mkdir -p "$W/scripts/vot2g" "$T/bin" "$T/empty"
cp "$HERE/live_install.sh" "$HERE/lib.sh" "$HERE/stash_plan.py" "$W/scripts/vot2g/"
LIVE="$W/scripts/vot2g/live_install.sh"
mkdir -p "$T/payload/System/Library/VOT2G" && echo x > "$T/payload/System/Library/VOT2G/x"
tar -cf "$T/payload.tar" -C "$T/payload" System

# ---- stubs -----------------------------------------------------------------------------------------
cat > "$T/fake_iproxy.py" <<'EOF'
# a stand-in for "iproxy <port> 22 -s 127.0.0.1": greets each connection like an SSH server
# (FAKE_MODE=banner), closes it without a word (silent: no phone behind it), or stops at once (exit)
import os, socket, sys
mode = os.environ.get("FAKE_MODE", "banner")
with open(os.environ["FAKE_LOG"], "a") as f:
    f.write("%d %s\n" % (os.getpid(), " ".join(sys.argv[1:])))
if mode == "exit":
    print("ERROR: Error creating socket: Address already in use")
    sys.exit(1)
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen(8)
while True:
    c, _ = s.accept()
    if mode == "banner":
        c.sendall(b"SSH-2.0-OpenSSH_6.7\r\n")
    c.close()
EOF
printf '#!/bin/sh\nexec "%s" -I "%s" "$@"\n' "$PYTHON" "$T/fake_iproxy.py" > "$T/fake_iproxy"
cat > "$T/bin/ssh" <<'EOF'
#!/usr/bin/env bash
# stub ssh: logs its arguments; STUB_SSH_RC fails every call (as ssh does when it cannot log in)
echo "ssh $*" >> "$STUB_LOG"
if [[ -n ${STUB_SSH_RC:-} ]]; then echo "root@localhost: Permission denied (publickey,password,keyboard-interactive)." >&2; exit "$STUB_SSH_RC"; fi
cmd="${!#}"
case "$cmd" in
    'uname -a') echo "${STUB_UNAME:-Darwin iPhone 10.4.0 Darwin Kernel Version 10.4.0: root:xnu-1504.58.28~3/RELEASE_ARM_S5L8920X N82AP}" ;;
    *ProductBuildVersion*) printf '\t<key>ProductBuildVersion</key>\n\t<string>8C148</string>\n' ;;
    'df -k /') printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk0s1 600000 1 500000 10%% /\n' ;;
esac
exit 0
EOF
cat > "$T/bin/sshpass" <<'EOF'
#!/usr/bin/env bash
# stub sshpass -e: STUB_SSHPASS_RC stops as sshpass does (5: the password was refused)
echo "sshpass $*" >> "$STUB_LOG"
[[ -n ${STUB_SSHPASS_RC:-} ]] && exit "$STUB_SSHPASS_RC"
[[ $1 == -e ]] && shift
exec "$@"
EOF
chmod +x "$T/bin/"* "$T/fake_iproxy"
STUB_LOG="$T/ssh.log"
export STUB_LOG NO_COLOR=1
unset VOT2G_NO_IPROXY VOT2G_IPROXY VOT2G_LIK_DIR VOT2G_IPROXY_WAIT VOT2G_SSH_WRAP VOT2G_DRY_RUN STUB_SSH_RC STUB_SSHPASS_RC STUB_UNAME FAKE_MODE

free_port() { "$PYTHON" -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
alive() { kill -0 "$1" 2>/dev/null; }
gone() { # <pid>: it stops within two seconds
    local i; for i in 1 2 3 4 5 6 7 8 9 10; do alive "$1" || return 0; sleep 0.2; done; return 1
}
listening() { "$PYTHON" -I -c 'import socket, sys; socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1)' "$1" 2>/dev/null; }
not_listening() { ! listening "$1"; }
serve() { # <port> <log>: a server standing for an iproxy the user already runs; prints its pid
    FAKE_LOG="$2" "$T/fake_iproxy" "$1" 22 -s 127.0.0.1 > /dev/null 2>&1 &
    local pid=$! i; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do listening "$1" && break; sleep 0.1; done
    echo "$pid"
}
# live <args...>: live_install.sh --check-space on the iPhone 3G on 4.2.1, the stubs first on the PATH,
# iproxy the stand-in unless the caller set VOT2G_IPROXY itself; RC its exit status, T/out its output
live() {
    : > "$STUB_LOG"
    PATH="$T/bin:$PATH" VOT2G_TEST_NO_HARDWARE=1 VOT2G_IPROXY="${VOT2G_IPROXY-$T/fake_iproxy}" FAKE_LOG="$T/started.servers" \
        bash "$LIVE" --check-space --tar "$T/payload.tar" --device iPhone1,2 --os 4.2.1 "$@" > "$T/out" 2>&1
    RC=$?
}
started_pid() { tail -1 "$T/started.servers" 2>/dev/null | cut -d' ' -f1; }

# ---- 1. nothing on the port: iproxy started, used, stopped -----------------------------------------
P="$(free_port)"; : > "$T/started.servers"
live --port "$P"
rc_is "no banner: the check passes through the iproxy it started" 0
has "no banner: says it started iproxy" "nothing answered SSH on port $P: started $T/fake_iproxy $P 22"
has "no banner: the phone's banner came through it" "the phone's SSH answers through iproxy on port $P"
check "no banner: iproxy was given <port> 22 -s 127.0.0.1" grep -q " $P 22 -s 127.0.0.1\$" "$T/started.servers"
PID="$(started_pid)"
check "no banner: the iproxy it started is stopped when it ends" gone "$PID"
check "no banner: nothing listens on the port afterwards" not_listening "$P"
has "the model check passed and the space check ran" "SPACE CHECK DONE"
check "ssh gets StrictHostKeyChecking=no" grep -q -- "-o StrictHostKeyChecking=no" "$STUB_LOG"
check "ssh gets UserKnownHostsFile=/dev/null" grep -q -- "-o UserKnownHostsFile=/dev/null" "$STUB_LOG"
check "ssh gets LogLevel=ERROR" grep -q -- "-o LogLevel=ERROR" "$STUB_LOG"
check "the login is checked first (ssh ... true), before uname" bash -c "head -1 '$STUB_LOG' | grep -q ' true\$' && sed -n 2p '$STUB_LOG' | grep -q 'uname -a\$'"

# ---- 2. an SSH server already answers (the user's iproxy, or setup.sh's): used, left running -------
P="$(free_port)"; : > "$T/started.servers"
USER_PID="$(serve "$P" "$T/user.servers")"
live --port "$P"
rc_is "banner present: the check passes" 0
has "banner present: says it uses the running one" "SSH answers on port $P (an iproxy already running): using it"
check "banner present: no iproxy started" test ! -s "$T/started.servers"
check "banner present: the running iproxy is left running" alive "$USER_PID"
# as setup.sh calls it: its own iproxy running, the login through Legacy iOS Kit's sshpass
VOT2G_SSH_WRAP="$T/bin/sshpass -e" SSHPASS=alpine live --port "$P"
rc_is "as setup.sh calls it (sshpass, its iproxy running): passes" 0
check "as setup.sh calls it: no second iproxy" test ! -s "$T/started.servers"
check "as setup.sh calls it: setup's iproxy still running" alive "$USER_PID"
check "as setup.sh calls it: through sshpass -e" grep -q "^sshpass -e ssh " "$STUB_LOG"

# ---- 3. SSH answers but the login fails: an SSH message, not the wrong device ----------------------
STUB_SSH_RC=255 live --port "$P"
rc_is "login fails (ssh 255): stops" 1
has "login fails (ssh 255): says SSH failed" "could not log in to the device over SSH at root@localhost port $P"
hasnt "login fails (ssh 255): not reported as the wrong device" "this is not an"
check "login fails: uname never asked" bash -c "! grep -q 'uname -a' '$STUB_LOG'"
VOT2G_SSH_WRAP="$T/bin/sshpass -e" SSHPASS=wrong STUB_SSHPASS_RC=5 live --port "$P"
rc_is "password refused (sshpass 5): stops" 1
has "password refused (sshpass 5): says so" "the root password was refused (sshpass)"
hasnt "password refused (sshpass 5): not reported as the wrong device" "this is not an"

# ---- 4. the wrong model: what uname -a said is quoted ----------------------------------------------
STUB_UNAME="Darwin iPod 10.4.0 Darwin Kernel Version 10.4.0: root:xnu-1504.58.28~3/RELEASE_ARM_S5L8720X N72AP" live --port "$P"
rc_is "wrong model: stops" 1
has "wrong model: names the model it wanted" "this is not an iPhone 3G (N82AP)"
has "wrong model: quotes uname -a" "says (uname -a): Darwin iPod 10.4.0 Darwin Kernel Version 10.4.0: root:xnu-1504.58.28~3/RELEASE_ARM_S5L8720X N72AP"
hasnt "wrong model: no iproxy hint" "is iproxy running"
kill "$USER_PID" 2>/dev/null; gone "$USER_PID"

# ---- 5. the phone never answers through the iproxy it started ---------------------------------------
P="$(free_port)"; : > "$T/started.servers"
FAKE_MODE=silent VOT2G_IPROXY_WAIT=2 live --port "$P"
rc_is "phone silent: stops" 1
has "phone silent: says no SSH answer and what to check" "no SSH answer from the iPhone 3G within 2 seconds through iproxy on port $P"
has "phone silent: mentions OpenSSH from Cydia" "OpenSSH from Cydia"
check "phone silent: no ssh login tried" test ! -s "$STUB_LOG"
PID="$(started_pid)"
check "phone silent: the iproxy it started is stopped" gone "$PID"

# ---- 6. the iproxy it started stops at once (the port taken) ----------------------------------------
P="$(free_port)"; : > "$T/started.servers"
FAKE_MODE=exit VOT2G_IPROXY_WAIT=2 live --port "$P"
rc_is "iproxy stops at once: stops" 1
has "iproxy stops at once: says so, with iproxy's words" "the iproxy started here stopped at once (it said: ERROR: Error creating socket: Address already in use)"

# ---- 7. stopped with TERM while waiting: the iproxy it started is stopped too -----------------------
P="$(free_port)"; : > "$T/started.servers"
PATH="$T/bin:$PATH" VOT2G_TEST_NO_HARDWARE=1 VOT2G_IPROXY="$T/fake_iproxy" FAKE_LOG="$T/started.servers" FAKE_MODE=silent VOT2G_IPROXY_WAIT=20 \
    bash "$LIVE" --check-space --tar "$T/payload.tar" --device iPhone1,2 --os 4.2.1 --port "$P" > "$T/out" 2>&1 &
LPID=$!
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [[ -s $T/started.servers ]] && break; sleep 0.2; done
sleep 1; kill -TERM "$LPID"; wait "$LPID"; RC=$?
rc_is "TERM while waiting: exits 143" 143
PID="$(started_pid)"
check "TERM while waiting: the iproxy it started is stopped" gone "$PID"

# ---- 8. which iproxy: Legacy iOS Kit's next to worktrees/, as setup.sh lays them out ---------------
# (not VOT2G_TEST_NO_HARDWARE: the lookup itself is tested, so only with a PATH of the system folders,
# and only where no iproxy is in them: a broken lookup then fails here instead of starting a real one)
SYSPATH="$T/bin:/usr/bin:/bin"
NO_SYS_IPROXY=1; PATH="$SYSPATH" command -v iproxy > /dev/null 2>&1 && NO_SYS_IPROXY=0
lik_bin() { # <Legacy iOS Kit dir>
    case "$(uname -s)" in
        Darwin) echo "$1/bin/macos" ;;
        *) local a; a="$(uname -m)"; [[ $a == aarch64 ]] && a=arm64; echo "$1/bin/linux/$a" ;;
    esac
}
W2="$T/setup2/worktrees/publish/421"   # the private repository's branch names: worktrees/publish/<n>
mkdir -p "$W2/scripts/vot2g" && cp "$W/scripts/vot2g/"* "$W2/scripts/vot2g/"
(( NO_SYS_IPROXY )) || pass "Legacy iOS Kit's iproxy lookup: skipped (an iproxy is in /usr/bin or /bin)"
for layout in "$T/setup:$LIVE" "$T/setup2:$W2/scripts/vot2g/live_install.sh"; do
    (( NO_SYS_IPROXY )) || break
    CLONE="${layout%%:*}"; SCRIPT="${layout#*:}"; LB="$(lik_bin "$CLONE/Legacy-iOS-Kit")"; WHERE="${SCRIPT#"$CLONE/"}"
    mkdir -p "$LB" && cp "$T/fake_iproxy" "$LB/iproxy"
    P="$(free_port)"; : > "$T/started.servers"; : > "$STUB_LOG"
    PATH="$SYSPATH" FAKE_LOG="$T/started.servers" VOT2G_LIK_DIR="$T/empty" \
        bash "$SCRIPT" --check-space --tar "$T/payload.tar" --device iPhone1,2 --os 4.2.1 --port "$P" > "$T/out" 2>&1; RC=$?
    rc_is "Legacy iOS Kit's iproxy next to worktrees/ ($WHERE): passes" 0
    has "Legacy iOS Kit's iproxy next to worktrees/ ($WHERE): that one is started" "started $LB/iproxy $P 22"
    PID="$(started_pid)"; check "Legacy iOS Kit's iproxy ($WHERE): stopped again" gone "$PID"
    rm -f "${LB:?}/iproxy"
done
# no iproxy anywhere (only checked where none is on the system PATH, so no real one can start)
if (( ! NO_SYS_IPROXY )); then
    pass "no iproxy anywhere: skipped (an iproxy is in /usr/bin or /bin)"
else
    PATH="$SYSPATH" VOT2G_LIK_DIR="$T/empty" bash "$LIVE" --check-space --tar "$T/payload.tar" --device iPhone1,2 --os 4.2.1 --port "$(free_port)" > "$T/out" 2>&1; RC=$?
    rc_is "no iproxy anywhere: stops" 1
    has "no iproxy anywhere: says so" "and no iproxy was found to start"
fi
VOT2G_IPROXY="" live --port "$(free_port)"
rc_is "test run without VOT2G_IPROXY: refuses to start iproxy" 1
has "test run without VOT2G_IPROXY: says so" "refusing to start iproxy"

# ---- 9. nothing started: --host elsewhere, VOT2G_NO_IPROXY=1, --dry-run -----------------------------
P="$(free_port)"; : > "$T/started.servers"
live --port "$P" --host root@192.0.2.1
rc_is "--host elsewhere: passes (ssh to that host)" 0
check "--host elsewhere: no iproxy started" test ! -s "$T/started.servers"
check "--host elsewhere: ssh goes to that host" grep -q "root@192.0.2.1 true\$" "$STUB_LOG"
STUB_SSH_RC=255 VOT2G_NO_IPROXY=1 live --port "$P"
rc_is "VOT2G_NO_IPROXY=1, nothing on the port: stops at the login" 1
check "VOT2G_NO_IPROXY=1: no iproxy started" test ! -s "$T/started.servers"
has "VOT2G_NO_IPROXY=1: the SSH message" "could not log in to the device over SSH"
live --port "$P" --dry-run
rc_is "--dry-run: passes" 0
has "--dry-run: says it would start iproxy when needed" "[dry-run] when nothing answers SSH on port $P: start iproxy $P 22 until the end"
check "--dry-run: no iproxy started" test ! -s "$T/started.servers"
has "--dry-run: shows the login check" "root@localhost true"

echo; echo "$PASS passed, $FAIL failed"
(( FAIL == 0 ))
