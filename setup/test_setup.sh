#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Drives setup.sh through every path without any device, and checks what it says and does.
#
#   setup/test_setup.sh [--bash PATH] [--ipsw-dir DIR] [-v]
#
# It builds a throw-away VOT2G "origin" in a temporary folder: a main branch with this setup.sh, and
# build branches whose bootstrap, live_install.sh and run_restore.sh are stubs that only record how
# they were called (313, 421, BSI-Legacy and vot2g-piezo as they are meant to be, 313old and 421old as the public
# branches were before setup existed, BSIold a Braille Screen Input branch without --device, 421nostash a 421
# whose live_install.sh has no --check-space or --stash (its stub answers --check-space with TEST_ROOM_RC, or
# TEST_STASH_ROOM_RC with --stash: 0 room, 3 no room, 1 failed), 313fb and 421fb
# 313 and 421 with the first-boot options --triple-click and --voiceover-on, 313zv 313fb plus --zoom and
# --voice-control, 421vc 421fb plus --voice-control, 313ts 313fb whose payload.py can split the payload
# into English and the other languages (its stub: TEST_SPLIT langs, english or fail) and with a first_grow.sh
# (its stub answers with exit status TEST_GROW_RC: 0 fits, 3 too big, 1 cannot tell)). Legacy iOS Kit is a
# stub too, with an sshpass stub that records how it was called and answers with TEST_FB_OUT and exit status
# TEST_FB_RC (it never runs ssh); with TEST_FB_JOB_RC it answers as the device's shell does after running the
# first-boot job, with the status line "VOT2G_FB_RC=<TEST_FB_JOB_RC>"; with TEST_GOOD_PASSWORD it refuses
# any other password as sshpass does (exit status 5). Device detection always comes from
# setup/fixtures (VOT2G_FAKE_DEVICE) and the SSH check from VOT2G_FAKE_SSH; VOT2G_TEST_NO_HARDWARE=1
# makes setup refuse to touch real tools if either is ever missing. Nothing outside the temporary
# folder is changed.
#
# --ipsw-dir DIR: a folder holding real IPSWs (searched to depth 3); the cases that check the SHA-1
# of a --firmwarePath file run when the files they need are there. --bash: the bash to test with
# (macOS's /bin/bash 3.2 and a current bash should both pass).
# shellcheck disable=SC2016,SC2001,SC2013  # stubs are written with literal $ on purpose
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
FIX="$HERE/fixtures"
BASH_BIN=bash; IPSW_DIR=""; VERBOSE=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --bash) BASH_BIN="$2"; shift 2 ;;
        --ipsw-dir) IPSW_DIR="$(cd "$2" && pwd -P)"; shift 2 ;;
        -v) VERBOSE=1; shift ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-setup-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export GIT_CONFIG_NOSYSTEM=1 HOME="$T/home"; mkdir -p "$HOME"
git config --global init.defaultBranch main; git config --global advice.detachedHead false

# ---------------------------------------------------------------- the fake origin
stub_boot() { # <file> <flags...>: a bootstrap stub that knows these flags and records its arguments
    local f="$1" fl; shift
    mkdir -p "$(dirname "$f")"
    {
        echo '#!/usr/bin/env bash'
        echo '# test stub: records how it was called, makes a payload'
        echo 'echo "$0" >> "$TEST_CALLS"; echo "ARGS $*" >> "$TEST_CALLS"'
        echo 'case x in'
        for fl in "$@"; do echo "        $fl) ;;"; done
        echo 'esac'
        echo 'R="$(cd "$(dirname "$0")" && git rev-parse --show-toplevel)"'
        echo 'mkdir -p "$R/build/ipsw" && echo payload > "$R/build/ipsw/vot2g.tar"'
        echo '[[ -z ${TEST_BUILD_FAIL:-} ]]'
    } > "$f"
    chmod +x "$f"
}
stub_scripts() { # <worktree root> <live_install knows --device: 1|0> [knows --check-space and --stash: 1|0, default as --device]
    mkdir -p "$1/scripts/vot2g"
    cat > "$1/scripts/vot2g/live_install.sh" <<'EOF'
#!/usr/bin/env bash
# test stub
case x in
        --tar) ;;
EOF
    [[ $2 == 1 ]] && echo '        --device) ;;' >> "$1/scripts/vot2g/live_install.sh"
    [[ ${3:-$2} == 1 ]] && printf '        --stash) ;;\n        --check-space) ;;\n' >> "$1/scripts/vot2g/live_install.sh"
    cat >> "$1/scripts/vot2g/live_install.sh" <<'EOF'
esac
# --check-space: TEST_ROOM_RC (without --stash) and TEST_STASH_ROOM_RC (with it) are its exit status
case " $* " in *" --check-space "*)
    echo "LIVECHECK $* WRAP=${VOT2G_SSH_WRAP:-} PASS=${SSHPASS:+set}" >> "$TEST_CALLS"
    case " $* " in *" --stash "*) rc="${TEST_STASH_ROOM_RC:-0}" ;; *) rc="${TEST_ROOM_RC:-0}" ;; esac
    [[ $rc == 3 ]] && echo "NO ROOM: only 1788 KB free on / (test)"
    [[ $rc == 1 ]] && echo "STOPPED: could not log in (test)"
    exit "$rc" ;;
esac
echo "LIVE $* WRAP=${VOT2G_SSH_WRAP:-} PASS=${SSHPASS:+set}" >> "$TEST_CALLS"
[[ -n ${TEST_BRICK:-} ]] && rm -f "$VOT2G_FAKE_DEVICE/ideviceinfo.txt"
[[ -z ${TEST_LIVE_FAIL:-} ]]
EOF
    cat > "$1/scripts/vot2g/run_restore.sh" <<'EOF'
#!/usr/bin/env bash
echo "RESTORE $*" >> "$TEST_CALLS"
EOF
    chmod +x "$1/scripts/vot2g/"*.sh
}
stub_twostage() { # <worktree root>: payload.py with split, and first_grow.sh, as stubs that record their calls
    cat > "$1/scripts/vot2g/payload.py" <<'EOF'
# test stub: records its call; split writes the parts as TEST_SPLIT says (langs, english or fail)
import os, sys
a = sys.argv[1:]
open(os.environ["TEST_CALLS"], "a").write("PAYLOAD " + " ".join(a) + "\n")
if a and a[0] == "split":
    d = dict(zip(a[1::2], a[2::2]))
    if os.path.exists(d["--languages-out"]):
        os.remove(d["--languages-out"])
    mode = os.environ.get("TEST_SPLIT", "langs")
    if mode == "fail":
        print("split went wrong (test)"); sys.exit(1)
    if mode == "english":
        print("%s has English only (test)" % d["--tar"]); sys.exit(0)
    open(d["--english-out"], "w").write("english part\n")
    open(d["--languages-out"], "w").write("languages part\n")
    print("split (test): English and the other languages")
EOF
    cat > "$1/scripts/vot2g/first_grow.sh" <<'EOF'
#!/usr/bin/env bash
# test stub
echo "FIRSTGROW $*" >> "$TEST_CALLS"
case "${TEST_GROW_RC:-0}" in
    3) echo "First grow for the iPhone 3G on 3.1.3: stock root filesystem 420 MiB + Legacy iOS Kit's tars 43 MiB + VOT2G's payload 55 MiB = 518 MiB."
       echo "TOO BIG: 518 MiB is 6 MiB over the 512 MiB the iPhone 3G's 3.1.3 image allows."; exit 3 ;;
    1) echo "CANNOT TELL: there is no resources/jailbreak folder (test)"; exit 1 ;;
esac
echo "First grow (test): 476 MiB. It fits the 512 MiB, with 36 MiB to spare."
EOF
}
make_origin() {
    local w="$T/work"
    git init -q "$w"
    mkdir -p "$w/setup"
    cp "$SRC/setup.sh" "$w/"; cp "$SRC/setup/lib.sh" "$SRC/setup/upload_records.py" "$w/setup/"
    git -C "$w" add -A && git -C "$w" commit -qm main
    git -C "$w" checkout -q --orphan 313 && git -C "$w" rm -rqf . && rm -rf "${w:?}/setup" "$w/setup.sh"
    stub_boot "$w/bootstrap.sh" --lik-dir --device --touch-typing --secure-character --direct-touch-typing \
        --ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target --ipsw-dir
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm 313
    git -C "$w" checkout -q --orphan BSI-Legacy && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --device --touch-typing --secure-character --direct-touch-typing --braille-screen-input \
        --ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target --ipsw-dir
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm BSI-Legacy
    git -C "$w" checkout -q --orphan vot2g-piezo && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --device --touch-typing --secure-character --direct-touch-typing --piezo-earcons --braille-screen-input \
        --ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target --ipsw-dir
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm vot2g-piezo
    git -C "$w" checkout -q --orphan BSIold && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --secure-character --direct-touch-typing --braille-screen-input \
        --ipsw-3gs --ipsw-2g --ipsw-ipad
    stub_scripts "$w" 0
    git -C "$w" add -A && git -C "$w" commit -qm BSIold
    git -C "$w" checkout -q --orphan 313old && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --direct-touch-typing --ipsw-3gs --ipsw-2g --ipsw-ipad
    stub_scripts "$w" 0
    git -C "$w" add -A && git -C "$w" commit -qm 313old
    git -C "$w" checkout -q --orphan 421 && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --direct-touch-typing
    stub_boot "$w/scripts/armv6_421/bootstrap_421.sh" --lik-dir --device --ipsw --ipsw-dir
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm 421
    git -C "$w" checkout -q --orphan 313fb && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --device --touch-typing --secure-character --direct-touch-typing \
        --ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target --ipsw-dir --triple-click --voiceover-on
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm 313fb
    git -C "$w" checkout -q --orphan 421fb && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --direct-touch-typing
    stub_boot "$w/scripts/armv6_421/bootstrap_421.sh" --lik-dir --device --ipsw --ipsw-dir --triple-click --voiceover-on
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm 421fb
    git -C "$w" checkout -q --orphan 313zv && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --device --touch-typing --secure-character --direct-touch-typing \
        --ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target --ipsw-dir --triple-click --voiceover-on --zoom --voice-control
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm 313zv
    git -C "$w" checkout -q --orphan 313ts && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --device --touch-typing --secure-character --direct-touch-typing \
        --ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target --ipsw-dir --triple-click --voiceover-on --zoom --voice-control
    stub_scripts "$w" 1; stub_twostage "$w"
    git -C "$w" add -A && git -C "$w" commit -qm 313ts
    git -C "$w" checkout -q --orphan 421vc && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --direct-touch-typing
    stub_boot "$w/scripts/armv6_421/bootstrap_421.sh" --lik-dir --device --ipsw --ipsw-dir --triple-click --voiceover-on --voice-control
    stub_scripts "$w" 1
    git -C "$w" add -A && git -C "$w" commit -qm 421vc
    git -C "$w" checkout -q --orphan 421nostash && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --direct-touch-typing
    stub_boot "$w/scripts/armv6_421/bootstrap_421.sh" --lik-dir --device --ipsw --ipsw-dir
    stub_scripts "$w" 1 0
    git -C "$w" add -A && git -C "$w" commit -qm 421nostash
    git -C "$w" checkout -q --orphan 421old && git -C "$w" rm -rqf .
    stub_boot "$w/bootstrap.sh" --lik-dir --touch-typing --direct-touch-typing
    git -C "$w" add -A && git -C "$w" commit -qm 421old
    git -C "$w" checkout -q main
    git clone -q --bare "$w" "$T/origin.git"
    git clone -q "$T/origin.git" "$T/clone"
    # Legacy iOS Kit stub: restore.sh records its arguments; no device tools at all.
    mkdir -p "$T/lik/bin/macos" "$T/lik/bin/linux"
    printf '#!/usr/bin/env bash\necho "LIK $*" >> "$TEST_CALLS"\n' > "$T/lik/restore.sh"; chmod +x "$T/lik/restore.sh"
    local b
    for b in macos linux/x86_64 linux/arm64 linux/armhf linux/i686; do
        mkdir -p "$T/lik/bin/$b"
        cat > "$T/lik/bin/$b/sshpass" <<'EOF'
#!/usr/bin/env bash
echo "SSHPASS PASS=${SSHPASS:+set} $*" >> "$TEST_CALLS"
if [[ -n ${TEST_GOOD_PASSWORD:-} && ${SSHPASS:-} != "$TEST_GOOD_PASSWORD" ]]; then echo "Permission denied, please try again." >&2; exit 5; fi
[[ -n ${TEST_FB_OUT:-} ]] && printf '%s\n' "$TEST_FB_OUT"
[[ -n ${TEST_FB_JOB_RC:-} ]] && echo "VOT2G_FB_RC=$TEST_FB_JOB_RC"
exit "${TEST_FB_RC:-0}"
EOF
        chmod +x "$T/lik/bin/$b/sshpass"
    done
}
make_origin
CLONE="$T/clone"
export TEST_CALLS="$T/calls.log"

# ---------------------------------------------------------------- running and checking
PASSED=0; FAILED=0; CASE=""; CASE_OK=1
begin() { CASE="$1"; CASE_OK=1; : > "$T/calls.log"; }
fail() { CASE_OK=0; echo "  FAIL [$CASE]: $*"; }
end() {
    if (( CASE_OK )); then PASSED=$((PASSED + 1)); (( VERBOSE )) && echo "  ok   $CASE"
    else FAILED=$((FAILED + 1)); echo "----- output of [$CASE]:"; sed 's/^/  | /' <<< "$OUT"; echo "----- calls:"; sed 's/^/  | /' "$T/calls.log"; fi
}
# setup_run <fixture> <ssh yes|no> <stdin text, printf %b> <setup args...>
setup_run() {
    local fixt="$1" ssh="$2" input="$3"; shift 3
    local fdir="$T/fixture"; rm -rf "$fdir"; mkdir -p "$fdir"; cp "$FIX/$fixt"/* "$fdir/" 2>/dev/null
    OUT="$(printf '%b' "$input" | env VOT2G_FAKE_DEVICE="$fdir" VOT2G_FAKE_SSH="$ssh" VOT2G_TEST_NO_HARDWARE=1 \
        VOT2G_RECHECK_SLEEP=0 "$BASH_BIN" "$CLONE/setup.sh" --lik-dir "$T/lik" "$@" 2>&1)"
    RC=$?
}
has()    { grep -qF -- "$1" <<< "$OUT" || fail "output lacks: $1"; }
hasnt()  { ! grep -qF -- "$1" <<< "$OUT" || fail "output should not have: $1"; }
called() { grep -qF -- "$1" "$T/calls.log" || fail "no call with: $1"; }
notcalled() { ! grep -qF -- "$1" "$T/calls.log" || fail "unexpected call with: $1"; }
rc()     { [[ $RC == "$1" ]] || fail "exit code $RC, expected $1"; }

echo "Testing setup.sh with $("$BASH_BIN" -c 'echo bash $BASH_VERSION')"

# ---------------------------------------------------------------- syntax
begin "bash -n and shellcheck"
for f in "$SRC/setup.sh" "$SRC/setup/lib.sh" "$SRC/setup/test_setup.sh"; do
    "$BASH_BIN" -n "$f" || fail "bash -n $f"
done
if command -v shellcheck > /dev/null; then
    OUT="$(cd "$SRC" && shellcheck -x setup.sh setup/lib.sh setup/test_setup.sh 2>&1)" || fail "shellcheck"
else
    echo "  (shellcheck not installed: skipped)"
fi
end

begin "firmware table agrees with firmware.conf"
# The table must agree with the 4.2.1 build branch's scripts/vot2g/firmware.conf, which lists every
# role. Read it from that branch when this clone has it (421 here, publish/421 in the private
# repository), else from this checkout; a main branch's own firmware.conf belongs to its older
# iPhone 2G bootstrap, so it is used only when no build branch is here.
OUT=""; FWCONF=""; FWFROM=""
for ref in 421 origin/421 publish/421 origin/publish/421; do
    FWCONF="$(git -C "$SRC" show "$ref:scripts/vot2g/firmware.conf" 2>/dev/null)" && [[ -n $FWCONF ]] && { FWFROM="branch $ref"; break; }
done
if [[ -z $FWCONF && -f $SRC/scripts/vot2g/firmware.conf ]]; then FWCONF="$(cat "$SRC/scripts/vot2g/firmware.conf")"; FWFROM="this checkout"; fi
if [[ -n $FWCONF ]]; then
    for h in $(awk 'NF {print $1}' <<< "$(sed -n '/^SETUP_FIRMWARE="/,/^"/p' "$SRC/setup/lib.sh" | grep -v '"')"); do
        grep -q "$h" <<< "$FWCONF" || fail "SHA-1 $h is in setup/lib.sh but not in scripts/vot2g/firmware.conf ($FWFROM)"
    done
    (( VERBOSE )) && echo "  (firmware.conf read from $FWFROM)"
else
    echo "  (no scripts/vot2g/firmware.conf in this clone: skipped)"
fi
end

# ---------------------------------------------------------------- menus, no device (dry runs)
begin "no device, iPhone 2G from the menu"
setup_run none no '1\n1\n\n\nyes\n' --dry-run
rc 0; has "No device is connected over USB, so please choose the target from the list."
has "Which device? 1, iPhone 2G. 2, iPhone 3G. 3, iPod touch 1st generation. 4, iPod touch 2nd generation."
has "You chose 1, iPhone 2G."; has "The iPhone 2G gets iPhone OS 3.1.3, its last version."
has "Which VoiceOver? 1, VoiceOver as it was in iPhone OS 3.1.3. 2, VoiceOver with the iPhone OS 3.2 enhancements, Touch Typing and the secure character sound, which downloads the iPad's iPhone OS 3.2 IPSW (about 457 MiB) to build them."
has "Add Direct Touch Typing"; has "Add Braille Screen Input"
has "iPhone 2G, iOS 3.1.3, branch 313, VoiceOver as in 3.1.3, Direct Touch Typing no, Braille Screen Input no, firmware downloaded automatically. Continue?"
has "[dry-run] git -C $CLONE worktree add --quiet --track -b 313 $CLONE/worktrees/313 origin/313"
has "$CLONE/worktrees/313/bootstrap.sh --lik-dir $T/lik --device iPhone1,1 --touch-typing no --secure-character no --direct-touch-typing no --ipsw-dir $CLONE/firmware"
hasnt "--braille-screen-input"; hasnt "BSI-Legacy"
has "No device is connected over USB."; has "VOT2G was not installed."
[[ ! -e $CLONE/worktrees ]] || fail "a dry run created the worktrees folder"
end

begin "no device, iPhone 3G, default OS 4.2.1"
setup_run none no '2\n\nyes\n' --dry-run
rc 0; has "Which iOS version for the iPhone 3G? 1, 3.1.3. 2, 4.2.1, its last version."
has "You chose 2, 4.2.1, its last version."; has "The 4.2.1 build has no optional features yet"
has "iPhone 3G, iOS 4.2.1, branch 421, firmware downloaded automatically. Continue?"
has "scripts/armv6_421/bootstrap_421.sh --lik-dir $T/lik --device iPhone1,2"
hasnt "Which VoiceOver?"
end

begin "no device, iPhone 3G on 3.1.3 reuses the 2G build"
setup_run none no '2\n1\n2\nno\nno\n\n' --dry-run
rc 0; has "On 3.1.3 the iPhone 3G uses the iPhone 2G build"
has "iPhone 3G, iOS 3.1.3, branch 313, VoiceOver with the 3.2 enhancements, Direct Touch Typing no"
has "--device iPhone1,2 --touch-typing yes --secure-character yes --direct-touch-typing no"
end

begin "no device, iPod touch 1G (mirror firmware)"
setup_run none no '3\n\nyes\n\n\n\n' --dry-run
rc 0; has "The iPod touch 1st generation gets iPhone OS 3.1.3"
has "Apple no longer offers the iPod touch 3.1.3 firmware"
has "iPod touch 1st generation, iOS 3.1.3, branch vot2g-piezo"
has "--device iPod1,1"; has "Direct Touch Typing yes"; has "Piezo Earcons no"; has "Braille Screen Input no"
has "--piezo-earcons no --braille-screen-input no"
end

begin "no device, iPod touch 2G on 4.2.1"
setup_run none no '4\n2\n\n' --dry-run
rc 0; has "iPod touch 2nd generation, iOS 4.2.1, branch 421"; has "bootstrap_421.sh --lik-dir $T/lik --device iPod2,1"
end

begin "invalid menu answers are asked again"
setup_run none no '9\nabc\n0\n2\n2\n\n' --dry-run
rc 0; has "Please type a number from 1 to 4."; has "You chose 2, iPhone 3G."
end

begin "no answer to a question without a default stops"
setup_run none no '' --dry-run
rc 1; has "STOPPED: no answer was given to: Which device?"
end

begin "read-back answered no changes nothing"
setup_run none no '1\n\n\n\nno\n' --dry-run
rc 0; has "Stopped. Nothing was changed."; hasnt "worktree add"; hasnt "bootstrap"
end

# ---------------------------------------------------------------- detection
for fx in normal-iPhone1,1-3.1.3 normal-iPhone1,2-3.1.3 normal-iPhone1,2-4.2.1 normal-iPod1,1-3.1.3 normal-iPod2,1-3.1.3 normal-iPod2,1-4.2.1; do
    dev="$(cut -d- -f2 <<< "$fx")"; os="$(cut -d- -f3 <<< "$fx")"
    ans='yes\n\n\n\n\n3\n'; exp_branch=421
    if [[ $os == 3.1.3 ]]; then
        exp_branch=313
        if [[ $dev == iPod1,1 ]]; then ans='yes\n\n\n\n\n\n3\n'; exp_branch=vot2g-piezo; fi
    fi
    begin "detected $dev on $os, yes"
    setup_run "$fx" yes "$ans" --dry-run
    rc 0; has "on iOS $os, connected over USB."; has "Build VOT2G for this"; has "You answered yes."
    hasnt "Which device?"; hasnt "Which iOS version"
    has ", iOS $os, branch $exp_branch"
    has "--device $dev"
    has "answers over SSH."; has "How should VOT2G be installed? 1, install on top"
    end
done

begin "detected iPhone 3G on 4.2.1, no, back to the menu"
setup_run normal-iPhone1,2-4.2.1 yes 'no\n4\n1\n\n\n\n\n' --dry-run
rc 0; has "Then please choose the target from the list."; has "Which device?"
has "iPod touch 2nd generation, iOS 3.1.3, branch 313"; has "--device iPod2,1"
has "The connected device is an iPhone 3G, not the iPod touch 2nd generation this build is for, so setup will not install on it."
has "VOT2G was not installed."
end

begin "detected device on another iOS version"
setup_run normal-iPhone1,2-4.1 no '2\n\n\n' --dry-run
rc 0; has "Found an iPhone 3G (iPhone1,2) on iOS 4.1, connected over USB."
has "VOT2G builds for iOS 3.1.3 and 4.2.1 on this device, not 4.1, so please choose the target from the list."
has "runs iOS 4.1, not 4.2.1, so VOT2G cannot be installed on top"
has "How should VOT2G be installed? 1, clean restore with a custom IPSW that contains VOT2G; this erases the device. 2, do not install now."
end

begin "detected device that is not one of the four"
setup_run normal-iPhone2,1-6.1.3 no '1\n\n\n\n\n' --dry-run
rc 0; has "Found an iPhone 3GS"; has "VOT2G is for the iPhone 2G, iPhone 3G and the first two iPod touch generations only"
has "Which device?"; has "not the iPhone 2G this build is for"
end

begin "recovery mode, S5L8900 (cannot be told apart)"
setup_run recovery-s5l8900 no '1\n\n\n\n\n1\nyes\n' --dry-run
rc 0; has "in Recovery mode; in this mode they all look the same, so please choose it from the list."
has "Which device?"; has "The device is in Recovery mode, so only a restore is possible."
has "A clean restore erases everything on the iPhone 2G and puts iOS 3.1.3 with VOT2G on it. Continue?"
has "[dry-run] cp -f $CLONE/worktrees/313/build/ipsw/vot2g.tar $T/lik/build/ipsw/vot2g.tar"
has "run_restore.sh --lik $T/lik --old-menu --jailbreak"
end

begin "erase question: y is not enough"
setup_run recovery-s5l8900 no '1\n\n\n\n\n1\ny\n' --dry-run
rc 0; has "You did not type yes, so nothing will be erased."; hasnt "run_restore.sh"
end

begin "erase question is asked even with --yes"
setup_run recovery-s5l8900 no '' --dry-run --yes --device iPhone1,1 --install restore
rc 0; has "erases everything on the iPhone 2G"; has "No answer, so nothing will be erased."; hasnt "run_restore.sh"
end

begin "DFU mode iPhone 3G: yes, then the iOS question"
setup_run dfu-iPhone1,2 no 'yes\n2\n\n2\n' --dry-run
rc 0; has "Found an iPhone 3G (iPhone1,2) in DFU mode, connected over USB."; has "Its iOS version cannot be read in DFU mode."
has "Which iOS version for the iPhone 3G?"; has "iPhone 3G, iOS 4.2.1, branch 421"; has "only a restore is possible"
has "You chose 2, do not install now."
end

begin "DFU mode iPhone 2G is identified"
setup_run dfu-iPhone1,1 no 'yes\n\n\n\n\n2\n' --dry-run
rc 0; has "Found an iPhone 2G (iPhone1,1) in DFU mode"; hasnt "Which device?"
end

begin "recovery mode iPod touch 2G"
setup_run recovery-iPod2,1 no 'yes\n1\n\n\n\n\n2\n' --dry-run
rc 0; has "Found an iPod touch 2nd generation (iPod2,1) in Recovery mode"; has "iPod touch 2nd generation, iOS 3.1.3, branch 313"
end

begin "DFU iPod touch 2G, 4.2.1 restore from flags"
setup_run dfu-iPod2,1 no '\nyes\n' --dry-run --device iPod2,1 --os 4.2.1 --install restore
rc 0; hasnt "Found"; has "erases everything on the iPod touch 2nd generation and puts iOS 4.2.1"; has "listed as the latest iOS"
has "Installing VOT2G on the iPod touch 2nd generation on iOS 4.2.1 has not been tried on a real device yet."
has "run_restore.sh"
end

begin "normal mode without SSH: jailbreak then install on top"
setup_run normal-iPod1,1-3.1.3 no 'yes\n\n\n\n\n\n1\n\n' --dry-run
rc 0; has "does not answer over SSH"; has "1, jailbreak it with Legacy iOS Kit, which keeps your apps and data, then install on top. 2, clean restore"
has "Choose Jailbreak Device"; has "[dry-run] in $T/lik: ./restore.sh --old-menu"
hasnt "has not been tried on a real device yet."
has "live_install.sh --tar $CLONE/worktrees/vot2g-piezo/build/ipsw/vot2g.tar --device iPod1,1 --os 3.1.3 --port 2222 --respring"
end

begin "iPhone 3G on 4.2.1 without SSH: no jailbreak offered"
setup_run normal-iPhone1,2-4.2.1 no 'yes\n\n\n' --dry-run
rc 0; has "Legacy iOS Kit cannot jailbreak an iPhone 3G that is already on 4.2.1"
has "How should VOT2G be installed? 1, clean restore"; hasnt "1, jailbreak"
end

begin "iPod touch 2G on 4.2.1 without SSH: jailbreak offered"
setup_run normal-iPod2,1-4.2.1 no 'yes\n\n\n' --dry-run
rc 0; has "1, jailbreak it with Legacy iOS Kit"
end

# ---------------------------------------------------------------- flags only
begin "everything from flags, no questions read"
setup_run normal-iPhone1,1-3.1.3 yes '' --dry-run --yes --device iPhone1,1 --os 3.1.3 --voiceover 3.2 --direct-touch-typing yes --braille-screen-input no --install on-top
rc 0; hasnt "Which"; hasnt "Found"
has "iPhone 2G, iOS 3.1.3, branch 313, VoiceOver with the 3.2 enhancements, Direct Touch Typing yes, Braille Screen Input no, firmware downloaded automatically, then install: on-top. Continue?"
has "--device iPhone1,1 --touch-typing yes --secure-character yes --direct-touch-typing yes --ipsw-dir $CLONE/firmware --yes"
has "live_install.sh --tar"; hasnt "has not been tried"
end

begin "--yes takes defaults"
setup_run none no '' --dry-run --yes --device iPod2,1
rc 0; has "Answered 2, 4.2.1, its last version, because of --yes."; has "iPod touch 2nd generation, iOS 4.2.1"
end

begin "--install on-top without SSH is refused"
setup_run normal-iPhone1,2-3.1.3 no '' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install on-top
rc 1; has "STOPPED: --install on-top is not possible with the device as it is now; possible: jailbreak restore none"
end

begin "--install restore with no device is refused"
setup_run none no '' --dry-run --yes --device iPhone1,1 --install restore
rc 1; has "needs the iPhone 2G connected over USB"
end

for bad in "--device iPhone2,1" "--os 4.1" "--device iPhone1,1 --os 4.2.1" "--device iPod1,1 --os 4.2.1" "--voiceover 4" "--install wipe" "--direct-touch-typing maybe" "--piezo-earcons maybe"; do
    begin "bad option: $bad"
    # shellcheck disable=SC2086
    setup_run none no '' --dry-run $bad
    rc 1; has "STOPPED:"
    end
done

begin "4.2.1 with a 3.1.3 feature flag"
setup_run none no '' --dry-run --device iPhone1,2 --os 4.2.1 --voiceover 3.2
rc 1; has "the 4.2.1 build has no optional features yet"
end

# ---------------------------------------------------------------- branches as they were before setup
begin "old 313 branch: no secure character, no braille screen input, iPhone 2G only"
OUT="$(VOT2G_BRANCH_313=313old VOT2G_BRANCH_BSI=nosuchbranch; export VOT2G_BRANCH_313 VOT2G_BRANCH_BSI; setup_run none no '1\n2\n\n\n' --dry-run; echo "$OUT"; echo "RC=$RC")"
has "VoiceOver with the iPhone OS 3.2 enhancement Touch Typing, which downloads the iPad's iPhone OS 3.2 IPSW (about 457 MiB) to build it (this branch does not have the secure character sound yet)"
hasnt "Braille Screen Input"; has "bootstrap.sh --lik-dir $T/lik --touch-typing yes --direct-touch-typing no"; hasnt "bootstrap.sh --lik-dir $T/lik --device"
end

begin "old 313 branch cannot build for the iPod touch"
OUT="$(VOT2G_BRANCH_313=313old VOT2G_BRANCH_PIEZO=313old; export VOT2G_BRANCH_313 VOT2G_BRANCH_PIEZO; setup_run none no '3\n' --dry-run; echo "$OUT")"
has "builds for the iPhone 2G only so far"
end

begin "old 421 branch has no 4.2.1 bootstrap"
OUT="$(VOT2G_BRANCH_421=421old; export VOT2G_BRANCH_421; setup_run none no '2\n2\n' --dry-run; echo "$OUT")"
has "has no scripts/armv6_421/bootstrap_421.sh yet"
end

# ---------------------------------------------------------------- the private repository's branch names
# There the build branches are publish/313 and publish/421; setup uses them when 313 and 421 are absent.
PRIV="$T/private"
git clone -q --bare "$T/work" "$PRIV.git"
git -C "$PRIV.git" branch -q -m 313 publish/313 && git -C "$PRIV.git" branch -q -m 421 publish/421
git clone -q "$PRIV.git" "$PRIV"

begin "private repository: 4.2.1 is built from publish/421"
OUT="$(CLONE="$PRIV"; setup_run none no '' --dry-run --yes --device iPhone1,2 --os 4.2.1; echo "$OUT"; echo "RC=$RC")"
has "branch publish/421"; has "RC=0"; hasnt "has no branch 421"
end

begin "private repository: 3.1.3 is built from publish/313"
OUT="$(CLONE="$PRIV"; setup_run none no '' --dry-run --yes --device iPhone1,1 --os 3.1.3; echo "$OUT"; echo "RC=$RC")"
has "branch publish/313"; has "RC=0"
end

begin "public repository: 421 is still used under its own name"
OUT="$(setup_run none no '' --dry-run --yes --device iPhone1,2 --os 4.2.1; echo "$OUT"; echo "RC=$RC")"
has "branch 421"; hasnt "publish/421"; has "RC=0"
end

# ---------------------------------------------------------------- add-ons: defaults and Braille Screen Input
begin "every add-on defaults to no (only Return pressed)"
setup_run none no '1\n\n\n\n\n' --dry-run
rc 0; has "You chose 1, VoiceOver as it was in iPhone OS 3.1.3."
has "iPhone 2G, iOS 3.1.3, branch 313, VoiceOver as in 3.1.3, Direct Touch Typing no, Braille Screen Input no, firmware downloaded automatically. Continue?"
has "bootstrap.sh --lik-dir $T/lik --device iPhone1,1 --touch-typing no --secure-character no --direct-touch-typing no --ipsw-dir"
hasnt "--braille-screen-input"; hasnt "BSI-Legacy"
end

begin "every add-on defaults to no (--yes)"
setup_run none no '' --dry-run --yes --device iPod1,1
rc 0; has "iPod touch 1st generation, iOS 3.1.3, branch vot2g-piezo, VoiceOver as in 3.1.3, Direct Touch Typing no, Piezo Earcons no, Braille Screen Input no"
has "--device iPod1,1 --touch-typing no --secure-character no --direct-touch-typing no --piezo-earcons no --braille-screen-input no --ipsw-dir $CLONE/firmware --yes"
end

begin "every add-on defaults to no (end of input)"
setup_run none no '1\n' --dry-run
rc 0; has "VoiceOver as in 3.1.3, Direct Touch Typing no, Braille Screen Input no"; hasnt "--touch-typing yes"
end

begin "Braille Screen Input yes builds from BSI-Legacy"
setup_run none no '1\n2\nyes\nyes\n\n' --dry-run
rc 0; has "Add Braille Screen Input, for typing braille on the screen?"
has "Braille Screen Input is built from branch BSI-Legacy, which is branch 313 plus Braille Screen Input, so setup builds from that branch, in $CLONE/worktrees/BSI-Legacy."
has "iPhone 2G, iOS 3.1.3, branch BSI-Legacy, VoiceOver with the 3.2 enhancements, Direct Touch Typing yes, Braille Screen Input yes"
has "[dry-run] git -C $CLONE worktree add --quiet --track -b BSI-Legacy $CLONE/worktrees/BSI-Legacy origin/BSI-Legacy"
has "$CLONE/worktrees/BSI-Legacy/bootstrap.sh --lik-dir $T/lik --device iPhone1,1 --touch-typing yes --secure-character yes --direct-touch-typing yes --braille-screen-input yes --ipsw-dir $CLONE/firmware"
hasnt "worktrees/313"
end

begin "--braille-screen-input yes from flags, iPod touch 2G"
setup_run none no '' --dry-run --yes --device iPod2,1 --os 3.1.3 --braille-screen-input yes
rc 0; has "branch BSI-Legacy, VoiceOver as in 3.1.3, Direct Touch Typing no, Braille Screen Input yes"
has "--device iPod2,1 --touch-typing no --secure-character no --direct-touch-typing no --braille-screen-input yes --ipsw-dir $CLONE/firmware --yes"
end

begin "--braille-screen-input no stays on 313"
setup_run none no '' --dry-run --yes --device iPhone1,1 --braille-screen-input no
rc 0; has "branch 313,"; hasnt "BSI-Legacy"; hasnt "--braille-screen-input"
end

begin "--braille-screen-input yes on 4.2.1 is refused"
setup_run none no '' --dry-run --device iPhone1,2 --os 4.2.1 --braille-screen-input yes
rc 1; has "the 4.2.1 build has no optional features yet"
end

begin "--braille-screen-input yes without a BSI-Legacy branch is refused"
OUT="$(VOT2G_BRANCH_BSI=nosuchbranch; export VOT2G_BRANCH_BSI; setup_run none no '' --dry-run --yes --device iPhone1,1 --braille-screen-input yes; echo "$OUT"; echo "RC=$RC")"
has "STOPPED: branch 313 has no Braille Screen Input, and this clone has no branch nosuchbranch with it"
end

begin "a Braille Screen Input branch without --device cannot build for the iPod touch"
OUT="$(VOT2G_BRANCH_BSI=BSIold; export VOT2G_BRANCH_BSI; setup_run none no '' --dry-run --yes --device iPod2,1 --os 3.1.3 --braille-screen-input yes; echo "$OUT"; echo "RC=$RC")"
has "branch BSIold builds for the iPhone 2G only so far, so it cannot build for the iPod touch 2nd generation yet; branch 313 can, without Braille Screen Input"
end

begin "iPod touch 1G uses vot2g-piezo with Piezo Earcons and Braille Screen Input together"
setup_run none no '3\n2\nyes\nyes\nyes\n\n' --dry-run
rc 0; has "Add Piezo Earcons, to play VoiceOver sounds on the iPod touch 1st generation's internal piezo buzzer?"
has "Add Braille Screen Input, for typing braille on the screen?"
hasnt "Braille Screen Input is built from branch"
has "iPod touch 1st generation, iOS 3.1.3, branch vot2g-piezo, VoiceOver with the 3.2 enhancements, Direct Touch Typing yes, Piezo Earcons yes, Braille Screen Input yes"
has "[dry-run] git -C $CLONE worktree add --quiet --track -b vot2g-piezo $CLONE/worktrees/vot2g-piezo origin/vot2g-piezo"
has "$CLONE/worktrees/vot2g-piezo/bootstrap.sh --lik-dir $T/lik --device iPod1,1 --touch-typing yes --secure-character yes --direct-touch-typing yes --piezo-earcons yes --braille-screen-input yes --ipsw-dir $CLONE/firmware"
end

begin "--piezo-earcons yes and --braille-screen-input yes from flags, iPod touch 1G"
setup_run none no '' --dry-run --yes --device iPod1,1 --piezo-earcons yes --braille-screen-input yes
rc 0; has "branch vot2g-piezo, VoiceOver as in 3.1.3, Direct Touch Typing no, Piezo Earcons yes, Braille Screen Input yes"
has "--device iPod1,1 --touch-typing no --secure-character no --direct-touch-typing no --piezo-earcons yes --braille-screen-input yes --ipsw-dir $CLONE/firmware --yes"
end

begin "--piezo-earcons yes on another device is refused"
setup_run none no '' --dry-run --device iPhone1,1 --piezo-earcons yes
rc 1; has "Piezo Earcons apply to the iPod touch 1st generation only"
setup_run none no '' --dry-run --device iPod2,1 --os 3.1.3 --piezo-earcons yes
rc 1; has "Piezo Earcons apply to the iPod touch 1st generation only"
end

begin "--piezo-earcons yes on 4.2.1 is refused"
setup_run none no '' --dry-run --device iPod2,1 --os 4.2.1 --piezo-earcons yes
rc 1; has "the 4.2.1 build has no optional features yet"
end

# ---------------------------------------------------------------- first-boot settings (--triple-click, --voiceover-on)
# fb_run <313 branch> <421 branch> <stdin> <setup args...>: setup_run none no with those build branches
# (and no Braille Screen Input branch unless VOT2G_BRANCH_BSI is set).
fb_run() {
    local b313="$1" b421="$2" input="$3"; shift 3
    OUT="$(VOT2G_BRANCH_313="$b313" VOT2G_BRANCH_421="$b421" VOT2G_BRANCH_BSI="${VOT2G_BRANCH_BSI:-nosuchbranch}"
           export VOT2G_BRANCH_313 VOT2G_BRANCH_421 VOT2G_BRANCH_BSI
           setup_run none no "$input" "$@"; echo "$OUT"; echo "RC=$RC")"
    RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
}
begin "first-boot questions on 3.1.3, asked and passed on"
fb_run 313fb 421fb '1\n1\n\nyes\n\nyes\n' --dry-run
rc 0; has "Set Triple-click Home to turn VoiceOver on and off, from the first boot?"
has "Have VoiceOver already on at the first boot, so the device talks straight away?"
has "iPhone 2G, iOS 3.1.3, branch 313fb, VoiceOver as in 3.1.3, Direct Touch Typing no, Triple-click Home for VoiceOver yes, VoiceOver on at the first boot no, firmware downloaded automatically. Continue?"
has "$CLONE/worktrees/313fb/bootstrap.sh --lik-dir $T/lik --device iPhone1,1 --touch-typing no --secure-character no --direct-touch-typing no --triple-click yes --voiceover-on no --ipsw-dir $CLONE/firmware"
end

begin "first-boot questions: --yes takes no"
fb_run 313fb 421fb '' --dry-run --yes --device iPhone1,1
rc 0; has "Set Triple-click Home to turn VoiceOver on and off, from the first boot?"; has "Answered no, because of --yes."
has "Triple-click Home for VoiceOver no, VoiceOver on at the first boot no"
has "--triple-click no --voiceover-on no --ipsw-dir $CLONE/firmware --yes"
end

begin "first-boot questions on 4.2.1"
fb_run 313fb 421fb '2\n\nno\nyes\nyes\n' --dry-run
rc 0; hasnt "The 4.2.1 build has no optional features yet"
has "iPhone 3G, iOS 4.2.1, branch 421fb, Triple-click Home for VoiceOver no, VoiceOver on at the first boot yes, firmware downloaded automatically. Continue?"
has "scripts/armv6_421/bootstrap_421.sh --lik-dir $T/lik --device iPhone1,2 --triple-click no --voiceover-on yes --ipsw-dir $CLONE/firmware"
end

begin "--triple-click and --voiceover-on from flags are not asked"
fb_run 313fb 421fb '' --dry-run --yes --device iPod2,1 --os 4.2.1 --triple-click yes --voiceover-on yes
rc 0; hasnt "Set Triple-click Home"; hasnt "Have VoiceOver already on"
has "branch 421fb, Triple-click Home for VoiceOver yes, VoiceOver on at the first boot yes"
has "--device iPod2,1 --triple-click yes --voiceover-on yes --ipsw-dir $CLONE/firmware --yes"
end

begin "a branch without the first-boot options is neither asked nor passed them"
setup_run none no '' --dry-run --yes --device iPhone1,1
rc 0; hasnt "Set Triple-click Home"; hasnt "Have VoiceOver already on"; hasnt "--triple-click"; hasnt "--voiceover-on"
hasnt "Triple-click Home for VoiceOver"
setup_run none no '' --dry-run --yes --device iPhone1,2 --os 4.2.1
rc 0; has "The 4.2.1 build has no optional features yet"; hasnt "--triple-click"; hasnt "--voiceover-on"
end

begin "--triple-click yes or --voiceover-on yes on a branch without them is refused"
setup_run none no '' --dry-run --yes --device iPhone1,1 --triple-click yes
rc 1; has "STOPPED: branch 313 cannot set Triple-click Home at the first boot yet (its bootstrap has no --triple-click)"
setup_run none no '' --dry-run --yes --device iPhone1,2 --os 4.2.1 --voiceover-on yes
rc 1; has "STOPPED: branch 421 cannot turn VoiceOver on at the first boot yet (its bootstrap has no --voiceover-on)"
end

begin "--triple-click no on a branch without it is accepted and not passed"
setup_run none no '' --dry-run --yes --device iPhone1,1 --triple-click no --voiceover-on no
rc 0; hasnt "--triple-click"; hasnt "--voiceover-on"
end

begin "Braille Screen Input moving to a branch without the first-boot options"
OUT="$(VOT2G_BRANCH_BSI=BSI-Legacy; export VOT2G_BRANCH_BSI; fb_run 313fb 421fb '' --dry-run --yes --device iPhone1,1 --braille-screen-input yes --triple-click yes; echo "$OUT")"
RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
rc 1; has "builds from that branch"; has "STOPPED: branch BSI-Legacy cannot set Triple-click Home at the first boot yet"
end

begin "4.2.1 with first-boot options and a 3.1.3 feature flag"
fb_run 313fb 421fb '' --dry-run --device iPhone1,2 --os 4.2.1 --voiceover 3.2
rc 1; has "STOPPED: --voiceover, --direct-touch-typing, --braille-screen-input and --piezo-earcons apply to 3.1.3 builds only"
end

for bad in "--triple-click maybe" "--voiceover-on 1"; do
    begin "bad option: $bad"
    # shellcheck disable=SC2086
    setup_run none no '' --dry-run $bad
    rc 1; has "STOPPED: ${bad%% *} takes yes or no"
    end
done

# ---------------------------------------------------------------- Zoom and Voice Control (--zoom, --voice-control)
ZQ="Add Zoom, to magnify the screen, which is experimental and not yet tried on a device?"
VQ_IPHONE313="Add Voice Control, to play music or call someone by speaking while you hold the Home button, which is experimental, not yet tried on a device, and downloads two more Apple IPSWs, about 588 MiB, to build it?"
VQ_IPOD313="Add Voice Control, to play music by speaking while you hold the Home button, which is experimental, not yet tried on a device, needs a headset with a microphone on the iPod touch 2nd generation, and downloads one more Apple IPSW, about 282 MiB, to build it?"
VQ_IPHONE421="Add Voice Control, to play music or call someone by speaking while you hold the Home button, which is experimental and not yet tried on a device?"
VQ_IPOD421="Add Voice Control, to play music by speaking while you hold the Home button, which is experimental, not yet tried on a device, and needs a headset with a microphone on the iPod touch 2nd generation?"
# before <first> <second>: both are in the output, the first one earlier
before() {
    local a b
    a="$(grep -nF -- "$1" <<< "$OUT" | head -1 | cut -d: -f1)"; b="$(grep -nF -- "$2" <<< "$OUT" | head -1 | cut -d: -f1)"
    [[ -n $a && -n $b && $a -lt $b ]] || fail "\"$1\" is not asked before \"$2\""
}
begin "Zoom and Voice Control on 3.1.3: asked after the features, default no, the bootstrap command unchanged"
fb_run 313zv 421vc '' --dry-run --yes --device iPhone1,1
rc 0; has "$ZQ"; has "$VQ_IPHONE313"
before "Add Direct Touch Typing" "$ZQ"; before "$ZQ" "$VQ_IPHONE313"; before "$VQ_IPHONE313" "Set Triple-click Home"
has "iPhone 2G, iOS 3.1.3, branch 313zv, VoiceOver as in 3.1.3, Direct Touch Typing no, Zoom no, Voice Control no, Triple-click Home for VoiceOver no, VoiceOver on at the first boot no, firmware downloaded automatically. Continue?"
has "$CLONE/worktrees/313zv/bootstrap.sh --lik-dir $T/lik --device iPhone1,1 --touch-typing no --secure-character no --direct-touch-typing no --triple-click no --voiceover-on no --ipsw-dir $CLONE/firmware --yes"
hasnt "--zoom"; hasnt "--voice-control"
end

begin "Zoom and Voice Control answered yes are passed on"
fb_run 313zv 421vc '1\n1\n\nyes\nyes\n\n\nyes\n' --dry-run
rc 0; has "Zoom yes, Voice Control yes, Triple-click Home for VoiceOver no"
has "$CLONE/worktrees/313zv/bootstrap.sh --lik-dir $T/lik --device iPhone1,1 --touch-typing no --secure-character no --direct-touch-typing no --zoom yes --voice-control yes --triple-click no --voiceover-on no --ipsw-dir $CLONE/firmware"
end

begin "--zoom and --voice-control from flags are not asked; only yes is passed on"
fb_run 313zv 421vc '' --dry-run --yes --device iPhone1,2 --os 3.1.3 --zoom yes --voice-control no
rc 0; hasnt "Add Zoom"; hasnt "Add Voice Control"; has "Zoom yes, Voice Control no"
has "--direct-touch-typing no --zoom yes --triple-click no"; hasnt "--voice-control"
end

begin "Voice Control on 3.1.3 for the iPod touch 2nd generation: the headset microphone"
fb_run 313zv 421vc '' --dry-run --yes --device iPod2,1 --os 3.1.3
rc 0; has "$ZQ"; has "$VQ_IPOD313"; hasnt "--voice-control"
end

begin "Voice Control is never offered for the iPod touch 1st generation, and --voice-control yes is refused"
OUT="$(VOT2G_BRANCH_PIEZO=313zv; export VOT2G_BRANCH_PIEZO; fb_run 313zv 421vc '' --dry-run --yes --device iPod1,1; echo "$OUT")"
RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
rc 0; has "$ZQ"; hasnt "Add Voice Control"; hasnt "Voice Control no"; hasnt "--voice-control"
OUT="$(VOT2G_BRANCH_PIEZO=313zv; export VOT2G_BRANCH_PIEZO; fb_run 313zv 421vc '' --dry-run --yes --device iPod1,1 --voice-control yes; echo "$OUT")"
RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
rc 1; has "STOPPED: Voice Control needs a microphone, and the iPod touch 1st generation has none, so it cannot be added"
end

begin "Voice Control on 4.2.1, no Zoom question"
fb_run 313zv 421vc '2\n\nyes\n\n\nyes\n' --dry-run
rc 0; has "$VQ_IPHONE421"; hasnt "Add Zoom"; hasnt "The 4.2.1 build has no optional features yet"
before "$VQ_IPHONE421" "Set Triple-click Home"
has "iPhone 3G, iOS 4.2.1, branch 421vc, Voice Control yes, Triple-click Home for VoiceOver no, VoiceOver on at the first boot no, firmware downloaded automatically. Continue?"
has "scripts/armv6_421/bootstrap_421.sh --lik-dir $T/lik --device iPhone1,2 --voice-control yes --triple-click no --voiceover-on no --ipsw-dir $CLONE/firmware"
fb_run 313zv 421vc '' --dry-run --yes --device iPod2,1 --os 4.2.1
rc 0; has "$VQ_IPOD421"; has "Voice Control no"
has "bootstrap_421.sh --lik-dir $T/lik --device iPod2,1 --triple-click no --voiceover-on no --ipsw-dir $CLONE/firmware --yes"
hasnt "--voice-control"
end

begin "--zoom on 4.2.1 is refused"
fb_run 313zv 421vc '' --dry-run --yes --device iPhone1,2 --os 4.2.1 --zoom yes
rc 1; has "STOPPED: --zoom applies to 3.1.3 builds only; the 4.2.1 build has no Zoom"
end

begin "branches without Zoom or Voice Control are neither asked nor passed them"
setup_run none no '' --dry-run --yes --device iPhone1,1
rc 0; hasnt "Add Zoom"; hasnt "Add Voice Control"; hasnt "Zoom no"; hasnt "Voice Control no"
fb_run 313fb 421fb '' --dry-run --yes --device iPhone1,2 --os 4.2.1
rc 0; hasnt "Add Voice Control"; hasnt "Voice Control no"; hasnt "--voice-control"
setup_run none no '' --dry-run --yes --device iPhone1,1 --zoom no --voice-control no
rc 0; hasnt "--zoom"; hasnt "--voice-control"
end

begin "--zoom yes or --voice-control yes on a branch without them is refused"
setup_run none no '' --dry-run --yes --device iPhone1,1 --zoom yes
rc 1; has "STOPPED: branch 313 has no Zoom yet (its bootstrap has no --zoom)"
setup_run none no '' --dry-run --yes --device iPhone1,2 --os 4.2.1 --voice-control yes
rc 1; has "STOPPED: branch 421 has no Voice Control yet (its bootstrap has no --voice-control)"
end

for bad in "--zoom maybe" "--voice-control 1"; do
    begin "bad option: $bad"
    # shellcheck disable=SC2086
    setup_run none no '' --dry-run $bad
    rc 1; has "STOPPED: ${bad%% *} takes yes or no"
    end
done

# ---------------------------------------------------------------- --install ipsw (dry runs)
case "$(uname -s)" in Darwin) LIKBIN="$T/lik/bin/macos" ;; *) LIKBIN="$T/lik/bin/linux/$(uname -m | sed 's/^aarch64$/arm64/')" ;; esac
SSHOPTS="-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=15"
begin "--install ipsw with no device: Legacy iOS Kit's Create Custom IPSW, without a device"
setup_run none no '' --dry-run --yes --device iPhone1,1 --install ipsw
rc 0; has "iPhone 2G, iOS 3.1.3, branch 313, VoiceOver as in 3.1.3, Direct Touch Typing no, Braille Screen Input no, firmware downloaded automatically, then build a custom IPSW with VOT2G in it, without installing. Continue?"
has "Building the custom IPSW does not need the device, so setup does not look for one."
hasnt "No device is connected over USB."; hasnt "How should VOT2G be installed?"; hasnt "erases"
has "[dry-run] cp -f $CLONE/worktrees/313/build/ipsw/vot2g.tar $T/lik/build/ipsw/vot2g.tar"
has "[dry-run] write \"iPhone1,1 3.1.3\" to $T/lik/build/ipsw/vot2g.target"
has "It is started without a device, so none needs to be connected, and with its jailbreak option already on"
has "Choose Misc Utilities, then Create Custom IPSW, then Latest iOS (3.1.3), then Create IPSW."
hasnt "ECID"
has "run_restore.sh --lik $T/lik --old-menu --jailbreak --no-device --device=iPhone1,1"
has "[dry-run] look for the custom IPSW: $T/lik/iPhone1,1_3.1.3_7E18_Custom*-VOT2G-<first 8 hex of the payload's SHA-1>*.ipsw"
has "To restore an iPhone 2G from it, connect the device and run ./setup.sh --device iPhone1,1 --os 3.1.3 --install restore"
hasnt "first boot by itself"; has "Setup finished: iPhone 2G, iOS 3.1.3"
end

begin "--install ipsw: iPhone 3G on 3.1.3 is not its latest version in the menu"
setup_run none no '' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install ipsw
rc 0; has "then Create Custom IPSW, then 3.1.3, then Create IPSW."; hasnt "Latest iOS"
has "--no-device --device=iPhone1,2"; has "$T/lik/iPhone1,2_3.1.3_7E18_Custom*-VOT2G-"
end

begin "--install ipsw: iPod touch 2G on 4.2.1, with the ECID question"
setup_run none no '' --dry-run --yes --device iPod2,1 --os 4.2.1 --install ipsw
rc 0; has "then Create Custom IPSW, then Latest iOS (4.2.1), then Create IPSW."
has "First it asks for the device's ECID, even without a device"
has "--no-device --device=iPod2,1"; has "$T/lik/iPod2,1_4.2.1_8C148_Custom*-VOT2G-"
end

begin "--install ipsw with another device connected and --no-detect"
setup_run normal-iPhone2,1-6.1.3 no '' --dry-run --yes --no-detect --device iPhone1,1 --install ipsw
rc 0; hasnt "Found an iPhone 3GS"; hasnt "Looking for a device"; hasnt "not the iPhone 2G this build is for"; has "--no-device --device=iPhone1,1"
end

begin "install question: the IPSW is offered after not now, which stays the default"
setup_run normal-iPhone1,1-3.1.3 yes 'yes\n\n\n\n\n\n' --dry-run
rc 0; has "How should VOT2G be installed? 1, install on top, keeping your apps and data; every file it replaces is backed up first. 2, clean restore with a custom IPSW that contains VOT2G; this erases the device. 3, do not install now. 4, only build that custom IPSW, to restore this or another iPhone 2G from later; nothing is installed or erased now."
has "Type a number, or press Return for 3: "; has "You chose 3, do not install now."; has "VOT2G was not installed."; hasnt "run_restore.sh"
setup_run normal-iPhone1,2-4.2.1 no 'yes\n\n\n' --dry-run
rc 0; has "1, clean restore with a custom IPSW that contains VOT2G; this erases the device. 2, do not install now. 3, only build that custom IPSW"
has "You chose 2, do not install now."
end

begin "install question: choosing the IPSW"
setup_run normal-iPhone1,1-3.1.3 yes 'yes\n\n\n\n\n4\n' --dry-run
rc 0; has "You chose 4, only build that custom IPSW"; has "Choose Misc Utilities, then Create Custom IPSW"
has "run_restore.sh --lik $T/lik --old-menu --jailbreak --no-device --device=iPhone1,1"; hasnt "live_install.sh"
end

begin "--install on-top refused: ipsw is listed as possible"
setup_run normal-iPhone1,2-3.1.3 no '' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install on-top
rc 1; has "possible: jailbreak restore none ipsw"
end

# ---------------------------------------------------------------- the first-boot settings after a restore (dry runs)
# fbx_run <fixture> <ssh> <313 branch> <421 branch> <stdin> <setup args...>
fbx_run() {
    local fx="$1" ssh="$2" b313="$3" b421="$4" input="$5"; shift 5
    OUT="$(VOT2G_BRANCH_313="$b313" VOT2G_BRANCH_421="$b421" VOT2G_BRANCH_BSI=nosuchbranch
           export VOT2G_BRANCH_313 VOT2G_BRANCH_421 VOT2G_BRANCH_BSI
           setup_run "$fx" "$ssh" "$input" "$@"; echo "$OUT"; echo "RC=$RC")"
    RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
}
begin "restore with --triple-click yes: setup checks the first-boot job afterwards"
fbx_run recovery-s5l8900 no 313fb 421fb 'yes\n' --dry-run --yes --device iPhone1,1 --install restore --triple-click yes
rc 0; has "run_restore.sh --lik $T/lik --old-menu --jailbreak"
has "After the restore, setup waits up to five minutes for the iPhone 2G to start and answer over SSH, then makes sure of Triple-click Home set to VoiceOver with VOT2G's first-boot job, which changes only what is not set yet."
has "[dry-run] wait up to five minutes for the iPhone 2G to answer over SSH, then: $LIKBIN/sshpass -e ssh -p 2222 $SSHOPTS root@127.0.0.1 /System/Library/VOT2G/vot2g-firstboot --now --triple-click"
hasnt "vot2g-firstboot --now --triple-click --voiceover-on"
end

begin "restore on 4.2.1 with both first-boot options"
fbx_run dfu-iPod2,1 no 313fb 421fb 'yes\n' --dry-run --yes --device iPod2,1 --os 4.2.1 --install restore --triple-click yes --voiceover-on yes
rc 0; has "makes sure of Triple-click Home set to VoiceOver and VoiceOver on with"
has "root@127.0.0.1 /System/Library/VOT2G/vot2g-firstboot --now --triple-click --voiceover-on"
end

begin "restore with --voiceover-on yes only"
fbx_run recovery-s5l8900 no 313fb 421fb 'yes\n' --dry-run --yes --device iPhone1,1 --install restore --voiceover-on yes
rc 0; has "makes sure of VoiceOver on with"; has "vot2g-firstboot --now --voiceover-on"; hasnt "--now --triple-click"
end

begin "restore with both first-boot options no: no check"
fbx_run recovery-s5l8900 no 313fb 421fb 'yes\n' --dry-run --yes --device iPhone1,1 --install restore
rc 0; has "run_restore.sh"; hasnt "After the restore, setup waits"; hasnt "vot2g-firstboot"
end

begin "restore declined: no check"
fbx_run recovery-s5l8900 no 313fb 421fb 'no\n' --dry-run --yes --device iPhone1,1 --install restore --triple-click yes
rc 0; has "Not restored."; hasnt "After the restore, setup waits"
end

begin "install on top with --triple-click yes: live_install.sh runs the job, setup does not check again"
fbx_run normal-iPhone1,1-3.1.3 yes 313fb 421fb '' --dry-run --yes --device iPhone1,1 --install on-top --triple-click yes
rc 0; has "live_install.sh --tar"; hasnt "After the restore, setup waits"; hasnt "vot2g-firstboot"
end

begin "--install ipsw with the first-boot options: no check, the IPSW carries the job"
fbx_run none no 313fb 421fb '' --dry-run --yes --device iPhone1,1 --install ipsw --triple-click yes --voiceover-on yes
rc 0; has "Every device restored from it sets up what you chose for the first boot by itself, at its first start."
hasnt "After the restore, setup waits"; hasnt "vot2g-firstboot"
end

begin "restore on a branch without the first-boot options: no check"
setup_run recovery-s5l8900 no 'yes\n' --dry-run --yes --device iPhone1,1 --install restore
rc 0; has "run_restore.sh"; hasnt "After the restore, setup waits"
end

# ---------------------------------------------------------------- --firmwarePath by name (dry run)
mkdir -p "$T/fw"
for n in iPod1,1_3.1.3_7E18_Restore.ipsw iPod2,1_3.1.3_7E18_Restore.ipsw iPhone2,1_3.1.3_7E18_Restore.ipsw iPhone2,1_4.2.1_8C148a_Restore.ipsw nothing.ipsw; do : > "$T/fw/$n"; done
begin "--firmwarePath routes each file by what it is"
setup_run none no '' --dry-run --yes --device iPod1,1 --firmwarePath "$T/fw/iPod1,1_3.1.3_7E18_Restore.ipsw" --firmwarePath "$T/fw/iPhone2,1_3.1.3_7E18_Restore.ipsw" --firmwarePath "$T/fw/iPhone2,1_4.2.1_8C148a_Restore.ipsw"
rc 0; has "WARNING: iPhone2,1_4.2.1_8C148a_Restore.ipsw is not needed for this build"
has "your own firmware files, the rest downloaded automatically"; hasnt "Apple no longer offers"
has "--ipsw-target $T/fw/iPod1,1_3.1.3_7E18_Restore.ipsw --ipsw-3gs $T/fw/iPhone2,1_3.1.3_7E18_Restore.ipsw"
end
begin "--firmwarePath for the wrong device"
setup_run none no '' --dry-run --yes --device iPod1,1 --firmwarePath "$T/fw/iPod2,1_3.1.3_7E18_Restore.ipsw"
rc 1; has "is the firmware of the iPod touch 2nd generation, but the target is the iPod touch 1st generation"
end
begin "--firmwarePath that is not Apple's"
setup_run none no '' --dry-run --yes --device iPhone1,1 --firmwarePath "$T/fw/nothing.ipsw"
rc 1; has "nothing.ipsw is not one of the Apple firmware files VOT2G uses"
end
begin "--firmwarePath that does not exist"
setup_run none no '' --dry-run --yes --device iPhone1,1 --firmwarePath "$T/fw/missing.ipsw"
rc 1; has "does not exist"
end

# ---------------------------------------------------------------- real runs against the stubs
begin "real run: worktree created, bootstrap called, nothing installed"
setup_run none no '' --yes --device iPod2,1 --os 3.1.3
rc 0; [[ -f $CLONE/worktrees/313/.git ]] || fail "no worktree at worktrees/313"
called "ARGS --lik-dir $T/lik --device iPod2,1 --touch-typing no --secure-character no --direct-touch-typing no --ipsw-dir $CLONE/firmware --yes"
[[ -d $CLONE/firmware ]] || fail "no shared firmware folder"; grep -qxF "/firmware/" "$CLONE/.git/info/exclude" || fail "firmware/ not excluded"
grep -qxF "/worktrees/" "$CLONE/.git/info/exclude" || fail "worktrees/ not excluded"
[[ -z "$(git -C "$CLONE" status --porcelain)" ]] || fail "main checkout is not clean: $(git -C "$CLONE" status --porcelain)"
[[ "$(git -C "$CLONE" rev-parse --abbrev-ref HEAD)" == main ]] || fail "main checkout left main"
has "Setup finished: iPod touch 2nd generation, iOS 3.1.3, built from branch 313"
end

begin "real run: the worktree is reused"
setup_run none no '' --yes --device iPhone1,1
rc 0; has "Its worktree is already there; updating it."; called "--device iPhone1,1"
end

begin "real run: 4.2.1 worktree"
setup_run none no '' --yes --device iPhone1,2 --os 4.2.1
rc 0; [[ -f $CLONE/worktrees/421/.git ]] || fail "no worktree at worktrees/421"; called "bootstrap_421.sh"; called "ARGS --lik-dir $T/lik --device iPhone1,2 --ipsw-dir $CLONE/firmware --yes"
end

begin "real run: a second device on another branch, same clone"
setup_run none no '' --yes --device iPhone1,1 --braille-screen-input yes
rc 0; [[ -f $CLONE/worktrees/BSI-Legacy/.git ]] || fail "no worktree at worktrees/BSI-Legacy"
called "$CLONE/worktrees/BSI-Legacy/bootstrap.sh"; called "--braille-screen-input yes --ipsw-dir $CLONE/firmware --yes"
has "Setup finished: iPhone 2G, iOS 3.1.3, built from branch BSI-Legacy in $CLONE/worktrees/BSI-Legacy."
for b in 313 421 BSI-Legacy; do
    git -C "$CLONE" worktree list --porcelain | grep -qxF "worktree $CLONE/worktrees/$b" || fail "worktree $b is not registered"
    [[ -f $CLONE/worktrees/$b/build/ipsw/vot2g.tar ]] || fail "worktree $b lost its payload"
done
[[ -z "$(git -C "$CLONE" status --porcelain)" ]] || fail "main checkout is not clean: $(git -C "$CLONE" status --porcelain)"
[[ "$(git -C "$CLONE" rev-parse --abbrev-ref HEAD)" == main ]] || fail "main checkout left main"
end

begin "real run: iPod touch 1G builds in worktrees/vot2g-piezo with Piezo Earcons and BSI"
setup_run none no '' --yes --device iPod1,1 --piezo-earcons yes --braille-screen-input yes
rc 0; [[ -f $CLONE/worktrees/vot2g-piezo/.git ]] || fail "no worktree at worktrees/vot2g-piezo"
called "$CLONE/worktrees/vot2g-piezo/bootstrap.sh"; called "--piezo-earcons yes --braille-screen-input yes --ipsw-dir $CLONE/firmware --yes"
has "Setup finished: iPod touch 1st generation, iOS 3.1.3, built from branch vot2g-piezo in $CLONE/worktrees/vot2g-piezo."
[[ -f $CLONE/worktrees/vot2g-piezo/build/ipsw/vot2g.tar ]] || fail "worktree vot2g-piezo lost its payload"
[[ -z "$(git -C "$CLONE" status --porcelain)" ]] || fail "main checkout is not clean"
end

begin "real run: back to the first device, its worktree reused"
setup_run none no '' --yes --device iPod2,1 --os 3.1.3
rc 0; has "Its worktree is already there; updating it."; called "$CLONE/worktrees/313/bootstrap.sh"; notcalled "BSI-Legacy"
end

begin "real run: build failure stops setup"
TEST_BUILD_FAIL=1; export TEST_BUILD_FAIL
setup_run none no '' --yes --device iPhone1,1
unset TEST_BUILD_FAIL
rc 1; has "STOPPED: the build stopped"
end

begin "real run: install on top, device comes back"
setup_run normal-iPhone1,2-4.2.1 yes 'yes\n\n1\n\n'
rc 0; called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPhone1,2 --os 4.2.1 --port 2222 --respring"
called "WRAP=$T/lik/bin/"; called "sshpass -e PASS=set"
has "The device is back and answers over SSH."; has "VOT2G is installed on top."
end

begin "real run: install on top fails part-way"
TEST_LIVE_FAIL=1; export TEST_LIVE_FAIL
setup_run normal-iPhone1,1-3.1.3 yes '' --yes --device iPhone1,1 --install on-top
unset TEST_LIVE_FAIL
rc 1; has "Do not run it again on your own"; has "a clean restore (--install restore) is the way back"
end

begin "real run: device does not come back after the install"
TEST_BRICK=1; export TEST_BRICK
setup_run normal-iPhone1,1-3.1.3 yes '' --yes --device iPhone1,1 --install on-top
unset TEST_BRICK
rc 1; has "The device has not come back in two minutes. Stop here and do not try the install again."
has "--install restore, which erases it"
end

begin "real run: an old live_install.sh installs on the iPhone 2G only"
OUT="$(VOT2G_BRANCH_313=313old; export VOT2G_BRANCH_313; setup_run normal-iPhone1,2-3.1.3 yes '' --yes --device iPhone1,2 --os 3.1.3 --install on-top; echo "$OUT RC=$RC")"
has "this branch's live_install.sh installs on the iPhone 2G only so far"; notcalled "LIVE"
end

# ---------------------------------------------------------------- SSH on every target, the room, and --stash
begin "real run: a jailbroken iPhone 3G on 4.2.1 whose ideviceinfo has no ProductType gets the install on top"
setup_run normal-iPhone1,2-4.2.1-noproducttype yes 'yes\n\n1\n\n\n'
rc 0; has "Found an iPhone 3G (iPhone1,2) on iOS 4.2.1"; has "The iPhone 3G is on iOS 4.2.1 and answers over SSH."
has "Checking the iPhone 3G over SSH, and the room on its system partition for an install on top."
has "How should VOT2G be installed? 1, install on top, keeping your apps and data"
called "LIVECHECK --check-space --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPhone1,2 --os 4.2.1 --port 2222 WRAP=$T/lik/bin/"
called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPhone1,2 --os 4.2.1 --port 2222 --respring WRAP="
notcalled "--respring --stash"; has "VOT2G is installed on top."
end

begin "real run: both installs fit: the stash install is offered too, and no is the default"
setup_run normal-iPod2,1-4.2.1 yes 'yes\n\n1\n\n\n'
rc 0; called "LIVECHECK --check-space --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 WRAP="
called "LIVECHECK --check-space --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --stash"
has "How should VOT2G be installed? 1, install on top, keeping your apps and data"
hasnt "1, install on top with the experimental stash install"
has "The experimental stash install fits too."
has "Use the experimental stash install instead of the ordinary install on top?"
has "Type yes or no, or press Return for no: You answered no."
called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --respring WRAP="
notcalled "--respring --stash"; has "VOT2G is installed on top. Turn VoiceOver on"
end

begin "real run: both installs fit and the stash install is chosen"
setup_run normal-iPod2,1-4.2.1 yes 'yes\n\n1\nyes\n\n'
rc 0; has "Use the experimental stash install instead of the ordinary install on top?"
has "The stash install is experimental: it has worked on one iPod touch 2nd generation on iOS 4.2.1"
called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --respring --stash WRAP="
has "VOT2G is installed on top, most of it on the data partition."
end

begin "real run: --install on-top chooses the ordinary install: no stash check, no stash question"
setup_run normal-iPod2,1-4.2.1 yes '' --yes --device iPod2,1 --os 4.2.1 --install on-top
rc 0; [[ $(grep -c '^LIVECHECK' "$T/calls.log") == 1 ]] || fail "expected one space check, without --stash"
notcalled "--stash"; hasnt "Use the experimental stash install"; has "VOT2G is installed on top. Turn VoiceOver on"
end

begin "real run: the ordinary install fits but the stash install does not: it is not offered"
TEST_STASH_ROOM_RC=3; export TEST_STASH_ROOM_RC
setup_run normal-iPod2,1-4.2.1 yes 'yes\n\n1\n\n'
unset TEST_STASH_ROOM_RC
rc 0; has "The ordinary install on top fits, but the experimental stash install does not (the numbers are above), so it is not offered."
hasnt "Use the experimental stash install"; notcalled "--respring --stash"; has "VOT2G is installed on top. Turn VoiceOver on"
end

begin "real run: the ordinary install fits and the stash check fails: the ordinary install is still offered"
TEST_STASH_ROOM_RC=1; export TEST_STASH_ROOM_RC
setup_run normal-iPod2,1-4.2.1 yes 'yes\n\n1\n\n'
unset TEST_STASH_ROOM_RC
rc 0; has "could not check the room for the experimental stash install (its message is above), so only the ordinary install on top is offered."
has "1, install on top, keeping your apps and data"; hasnt "Use the experimental stash install"
called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --respring WRAP="
end

begin "dry run: a jailbroken iPhone 3G on 4.2.1 is offered the install on top"
setup_run normal-iPhone1,2-4.2.1 yes 'yes\n\n\n' --dry-run
rc 0; has "answers over SSH"; has "1, install on top, keeping your apps and data"; has "check over SSH that the device is the target and has room"
hasnt "Legacy iOS Kit cannot jailbreak"
end

begin "real run: too little room on / offers the experimental stash install"
TEST_ROOM_RC=3; export TEST_ROOM_RC
setup_run normal-iPod2,1-4.2.1 yes 'yes\n\n1\n\n'
unset TEST_ROOM_RC
rc 0; has "NO ROOM: only 1788 KB free on / (test)"
has "The system partition is too full for an ordinary install on top (the numbers are above), but the experimental stash install fits"
has "How should VOT2G be installed? 1, install on top with the experimental stash install, which keeps most of VOT2G on the data partition"
has "2, clean restore with a custom IPSW"; hasnt "1, install on top, keeping your apps and data; every file"
called "LIVECHECK --check-space --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --stash"
called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --respring --stash WRAP="
has "The stash install is experimental: it has worked on one iPod touch 2nd generation on iOS 4.2.1"
hasnt "Installing VOT2G on the iPod touch 2nd generation on iOS 4.2.1 has not been tried"
has "VOT2G is installed on top, most of it on the data partition."; has "sh /var/root/vot2g-undo.sh, then killall SpringBoard"
end

begin "real run: too little room even for the stash install: only the restore"
TEST_ROOM_RC=3 TEST_STASH_ROOM_RC=3; export TEST_ROOM_RC TEST_STASH_ROOM_RC
setup_run normal-iPhone1,1-3.1.3 yes 'yes\n\n\n\n\n\n'
unset TEST_ROOM_RC TEST_STASH_ROOM_RC
rc 0; has "too full for an install on top, even with the experimental stash install"
has "How should VOT2G be installed? 1, clean restore"; hasnt "1, install on top"; notcalled "LIVE --tar"
end

begin "real run: --install on-top is refused when / is too full, and says the stash install is possible"
TEST_ROOM_RC=3; export TEST_ROOM_RC
setup_run normal-iPhone1,1-3.1.3 yes '' --yes --device iPhone1,1 --install on-top
unset TEST_ROOM_RC
rc 1; has "possible: stash restore none ipsw"; notcalled "LIVE --tar"
end

begin "real run: --stash passes through to live_install.sh, checking only the stash room"
setup_run normal-iPhone1,1-3.1.3 yes '' --yes --device iPhone1,1 --install on-top --stash
rc 0; has "then install on top with the experimental --stash"
called "LIVECHECK --check-space --tar $CLONE/worktrees/313/build/ipsw/vot2g.tar --device iPhone1,1 --os 3.1.3 --port 2222 --stash"
[[ $(grep -c '^LIVECHECK' "$T/calls.log") == 1 ]] || fail "expected one space check, with --stash"
called "LIVE --tar $CLONE/worktrees/313/build/ipsw/vot2g.tar --device iPhone1,1 --os 3.1.3 --port 2222 --respring --stash"
hasnt "has not been tried on a real device yet"   # the iPhone 2G on 3.1.3 is tested
end

begin "real run: --install stash is the same as --install on-top --stash"
setup_run normal-iPod1,1-3.1.3 yes '' --yes --device iPod1,1 --install stash
rc 0; called "LIVE --tar $CLONE/worktrees/vot2g-piezo/build/ipsw/vot2g.tar --device iPod1,1 --os 3.1.3 --port 2222 --respring --stash"
end

begin "--stash with --install restore or ipsw is refused"
setup_run none no '' --dry-run --yes --device iPhone1,1 --install ipsw --stash
rc 1; has "--stash applies to an install on top"
end

begin "real run: --stash on a branch whose live_install.sh has no --stash stops before installing"
OUT="$(VOT2G_BRANCH_421=421nostash; export VOT2G_BRANCH_421; setup_run normal-iPod2,1-4.2.1 yes '' --yes --device iPod2,1 --os 4.2.1 --install on-top --stash; echo "$OUT"; echo "RC=$RC")"
RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
rc 1; has "this branch's live_install.sh has no --stash yet"; notcalled "LIVE"
end

begin "real run: a live_install.sh without --check-space: no check, the install on top as before"
OUT="$(VOT2G_BRANCH_421=421nostash; export VOT2G_BRANCH_421; setup_run normal-iPod2,1-4.2.1 yes '' --yes --device iPod2,1 --os 4.2.1 --install on-top; echo "$OUT"; echo "RC=$RC")"
RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
rc 0; notcalled "LIVECHECK"; called "LIVE --tar $CLONE/worktrees/421nostash/build/ipsw/vot2g.tar --device iPod2,1 --os 4.2.1 --port 2222 --respring WRAP="
end

begin "real run: the device answers SSH but the check fails: no install on top offered"
TEST_ROOM_RC=1; export TEST_ROOM_RC
setup_run normal-iPhone1,1-3.1.3 yes 'yes\n\n\n\n\n\n'
unset TEST_ROOM_RC
rc 0; has "STOPPED: could not log in (test)"; has "live_install.sh could not check the iPhone 2G over SSH"
has "How should VOT2G be installed? 1, clean restore"; notcalled "LIVE --tar"
end

begin "real run: no device readable over USB, but one answers over SSH: the install on top"
setup_run none yes '' --yes --device iPhone1,2 --os 4.2.1 --install on-top
rc 0; has "Legacy iOS Kit's tools could not read a device over USB, but one answers over SSH on port 2222"
called "LIVECHECK --check-space"; called "LIVE --tar $CLONE/worktrees/421/build/ipsw/vot2g.tar --device iPhone1,2 --os 4.2.1"
end

begin "real run: no device readable, SSH answers, but live_install.sh's checks fail: nothing installed"
TEST_ROOM_RC=1; export TEST_ROOM_RC
setup_run none yes '' --yes --device iPhone1,2 --os 4.2.1
unset TEST_ROOM_RC
rc 0; has "could not check the iPhone 3G over SSH"; notcalled "LIVE --tar"; has "VOT2G was not installed."
TEST_ROOM_RC=1; export TEST_ROOM_RC
setup_run none yes '' --yes --device iPhone1,2 --os 4.2.1 --install on-top
unset TEST_ROOM_RC
rc 1; has "did not pass live_install.sh's checks"; notcalled "LIVE --tar"
end

begin "dry run: another iOS version that answers over SSH is reported, and only the restore offered"
setup_run normal-iPhone1,2-4.1 yes '2\n2\n\n\n' --dry-run
rc 0; has "The connected iPhone 3G answers over SSH, so it is jailbroken, but it runs iOS 4.1, not 4.2.1"
has "1, clean restore"; hasnt "1, install on top"
end

begin "dry run: an iPhone 3G on 4.2.1 without SSH is told how to get the install on top"
setup_run normal-iPhone1,2-4.2.1 no 'yes\n\n\n' --dry-run
rc 0; has "If it is jailbroken already, install OpenSSH on it from Cydia and run setup again: setup then offers the install on top."
end

begin "real run: restore needs the keyboard"
setup_run recovery-s5l8900 no 'yes\n' --yes --device iPhone1,1 --install restore
rc 0; has "has to be answered at the keyboard"; has "Not restored."; notcalled "RESTORE"; notcalled "LIK"
end

begin "real run: jailbreak needs the keyboard"
setup_run normal-iPhone1,1-3.1.3 no '' --yes --device iPhone1,1 --install jailbreak
rc 1; has "needs you at the keyboard"; notcalled "LIK"
end

begin "real run: 4.2.1 with the first-boot options"
fb_run 313fb 421fb '' --yes --device iPod2,1 --os 4.2.1 --voiceover-on yes
rc 0; [[ -f $CLONE/worktrees/421fb/.git ]] || fail "no worktree at worktrees/421fb"
called "$CLONE/worktrees/421fb/scripts/armv6_421/bootstrap_421.sh"
called "ARGS --lik-dir $T/lik --device iPod2,1 --triple-click no --voiceover-on yes --ipsw-dir $CLONE/firmware --yes"
end

begin "real run: --install ipsw needs the keyboard"
setup_run none no '' --yes --device iPhone1,1 --install ipsw
rc 1; has "the custom IPSW is made in Legacy iOS Kit's own menus, so it needs you at the keyboard"; notcalled "RESTORE"
end

# ---------------------------------------------------------------- setup/lib.sh helpers, run directly
# A restore and the custom IPSW both run in Legacy iOS Kit's menus at a terminal, which these tests do
# not have, so the helpers setup.sh calls after them are run on their own here, with the same fakes.
# lib_run <fixture> <ssh yes|no> <bash code>
lib_run() {
    local fixt="$1" ssh="$2" code="$3"
    local fdir="$T/fixture"; rm -rf "${fdir:?}"; mkdir -p "$fdir"; cp "$FIX/$fixt"/* "$fdir/" 2>/dev/null
    OUT="$(env VOT2G_FAKE_DEVICE="$fdir" VOT2G_FAKE_SSH="$ssh" VOT2G_TEST_NO_HARDWARE=1 VOT2G_RECHECK_SLEEP=0 \
        VOT2G_SSH_PASSWORD=alpine SETUP_LIK_DIR="$T/lik" SETUP_HOME="$CLONE" "$BASH_BIN" -c 'source "$1"; eval "$2"' _ "$SRC/setup/lib.sh" "$code" 2>&1 < /dev/null)"
    RC=$?
}
FBCALL="SSHPASS PASS=set -e ssh $SSHOPTS -p 2222 root@127.0.0.1 /System/Library/VOT2G/vot2g-firstboot --now"
FBMARK='; echo VOT2G_FB_RC=$?'
MANUAL="ssh -p 2222 $SSHOPTS root@127.0.0.1 /System/Library/VOT2G/vot2g-firstboot --now"

begin "first-boot check: the device answers, the job runs and its report is printed"
TEST_FB_OUT="VOT2G first-boot job, run by hand: done." TEST_FB_JOB_RC=0 lib_run normal-iPhone1,1-3.1.3 yes 'firstboot_after_restore iPhone1,1 2222 --triple-click --voiceover-on'
rc 0; called "$FBCALL --triple-click --voiceover-on$FBMARK"
has "    VOT2G first-boot job, run by hand: done."; has "The first-boot settings are applied; what the job did is printed above."
hasnt "VOT2G_FB_RC"; hasnt "Still waiting"; hasnt "by hand, with the device"
end

# The job's own status, from the line the device's shell prints after it (ssh itself exits 0 then).
for case_rc in "1:The first-boot job reported a failure (exit status 1)" "2:The first-boot job did not accept its options (exit status 2)." \
               "127:The iPhone 2G has no /System/Library/VOT2G/vot2g-firstboot" "9:The first-boot job ended with exit status 9."; do
    begin "first-boot check: the job's own exit status ${case_rc%%:*} is reported and setup goes on"
    TEST_FB_OUT="a line from the job" TEST_FB_JOB_RC="${case_rc%%:*}" lib_run normal-iPhone1,1-3.1.3 yes 'firstboot_after_restore iPhone1,1 2222 --triple-click; echo "AFTER rc=$?"'
    rc 0; has "${case_rc#*:}"; has "AFTER rc=0"; called "$FBCALL --triple-click$FBMARK"
    has "    a line from the job"; hasnt "VOT2G_FB_RC"; hasnt "sshpass exit status"; hasnt "could not log in"
    has "To apply the first-boot settings by hand, with the device started and connected, run $LIKBIN/iproxy 2222 22 in one terminal, then in another: $MANUAL --triple-click"
    has "The root password is alpine unless you changed it."
    end
done

# No status line: the job never ran, and the exit status is sshpass's (1 to 6) or ssh's (255).
for case_rc in "6:ssh did not accept the iPhone 2G's SSH host key, so setup could not log in (sshpass exit status 6)." \
               "255:ssh could not connect to the iPhone 2G or log in (exit status 255)" \
               "3:sshpass, which types the password for ssh, failed while logging in to the iPhone 2G (sshpass exit status 3)." \
               "4:ssh answered in a way sshpass did not recognise, so setup could not log in to the iPhone 2G (sshpass exit status 4)." \
               "1:sshpass, which types the password for ssh, did not accept how setup called it (sshpass exit status 1)" \
               "0:The SSH session with the iPhone 2G ended (exit status 0) before the first-boot job reported how it went."; do
    begin "first-boot check: no status line, sshpass or ssh exit status ${case_rc%%:*} is reported as such"
    TEST_FB_RC="${case_rc%%:*}" lib_run normal-iPhone1,1-3.1.3 yes 'firstboot_after_restore iPhone1,1 2222 --triple-click; echo "AFTER rc=$?"'
    rc 0; has "${case_rc#*:}"; has "AFTER rc=0"; called "$FBCALL --triple-click$FBMARK"
    hasnt "The first-boot job ended with exit status"; hasnt "The first-boot job reported a failure"; hasnt "did not accept its options"
    has "To apply the first-boot settings by hand, with the device started and connected, run $LIKBIN/iproxy 2222 22 in one terminal, then in another: $MANUAL --triple-click"
    has "The root password is alpine unless you changed it."
    end
done

begin "first-boot check: the password refused (sshpass exit status 5) is found by the login check, and the job is not tried"
TEST_FB_RC=5 lib_run normal-iPhone1,1-3.1.3 yes 'firstboot_after_restore iPhone1,1 2222 --triple-click; echo "AFTER rc=$?"'
rc 0; has "AFTER rc=0"; called "SSHPASS PASS=set -e ssh $SSHOPTS -p 2222 root@127.0.0.1 true"; notcalled "vot2g-firstboot --now"
has "The iPhone 2G refused the root password, so setup could not log in to run the first-boot job (sshpass exit status 5). The password is alpine unless it was changed on the iPhone 2G; run setup with VOT2G_SSH_PASSWORD=<the password>, or type it when asked."
has "then in another: $MANUAL --triple-click"; hasnt "type it again"
end

begin "iproxy: started for the SSH check, stopped without bash's \"Terminated\" notice, and gone"
# A stand-in iproxy (greets like an SSH server on its port) in a Legacy iOS Kit bin folder of its own.
IPL="$T/likip"
IPB="$("$BASH_BIN" -c 'source "$1"; lik_bin_dir "$2"' _ "$SRC/setup/lib.sh" "$IPL")"
mkdir -p "$IPB"
cat > "$T/fake_iproxy.py" <<'EOF'
import socket, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(5)
while True:
    c, _ = s.accept(); c.sendall(b"SSH-2.0-OpenSSH_stand-in\r\n"); c.close()
EOF
printf '#!/bin/sh\nexec python3 -I "%s" "$@"\n' "$T/fake_iproxy.py" > "$IPB/iproxy"; chmod +x "$IPB/iproxy"
IPPORT="$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
OUT="$(env -u VOT2G_FAKE_SSH VOT2G_TEST_NO_HARDWARE=0 SETUP_LIK_DIR="$IPL" "$BASH_BIN" -c '
    source "$1"
    for i in 1 2 3; do
        ssh_reachable "$2" && echo "REACHED $i"
        p="$SETUP_IPROXY_PID"; stop_iproxy
        sleep 0.3; true; kill -0 "$p" 2>/dev/null && echo "ALIVE $p"
    done
    echo END' _ "$SRC/setup/lib.sh" "$IPPORT" 2>&1 < /dev/null)"
has "REACHED 1"; has "REACHED 3"; has "END"; hasnt "Terminated"; hasnt "ALIVE"
end

begin "first-boot check: the device never answers over SSH"
lib_run normal-iPhone1,1-3.1.3 no 'firstboot_after_restore iPhone1,1 2222 --voiceover-on; echo "AFTER rc=$?"'
rc 0; has "AFTER rc=0"; notcalled "SSHPASS"
has "Still waiting for the iPhone 2G, 1 of five minutes."; has "Still waiting for the iPhone 2G, 4 of five minutes."; hasnt "5 of five minutes"
has "The iPhone 2G did not answer over SSH within five minutes, so setup could not check the first-boot settings."
has "then in another: $MANUAL --voiceover-on"
end

begin "first-boot check: another device, or none, is never logged in to"
lib_run normal-iPhone2,1-6.1.3 yes 'firstboot_after_restore iPhone1,1 2222 --triple-click'
rc 0; notcalled "SSHPASS"; has "did not answer over SSH within five minutes"
lib_run none yes 'firstboot_after_restore iPhone1,1 2222 --triple-click'
rc 0; notcalled "SSHPASS"; has "did not answer over SSH within five minutes"
end

begin "custom IPSW: found by the payload's SHA-1 and described"
CI="$T/ci"; mkdir -p "$CI"; printf 'payload\n' > "$CI/vot2g.tar"
S8="$(shasum -a 1 "$CI/vot2g.tar" 2>/dev/null | cut -c 1-8)"; [[ -n $S8 ]] || S8="$(sha1sum "$CI/vot2g.tar" | cut -c 1-8)"
head -c 3000000 /dev/zero > "$CI/iPhone1,1_3.1.3_7E18_CustomJ-VOT2G-$S8.ipsw"
: > "$CI/iPhone1,1_3.1.3_7E18_CustomJ-VOT2G-00000000.ipsw"; : > "$CI/iPhone1,2_3.1.3_7E18_CustomJ-VOT2G-$S8.ipsw"
lib_run none no "f=\"\$(find_custom_ipsw '$CI' iPhone1,1 3.1.3 '$CI/vot2g.tar')\"; echo \"FOUND \$f\"; describe_custom_ipsw \"\$f\" iPhone1,1 3.1.3"
rc 0; has "FOUND $CI/iPhone1,1_3.1.3_7E18_CustomJ-VOT2G-$S8.ipsw"
has "The custom IPSW is ready: $CI/iPhone1,1_3.1.3_7E18_CustomJ-VOT2G-$S8.ipsw (3 MiB)."
has "It is for the iPhone 2G on iOS 3.1.3 only: any iPhone 2G can be restored from it, but not another model or iOS version."
has "It contains no activation records or baseband of any one device, so it is not tied to one device."; hasnt "hacktivates"
end

begin "custom IPSW: the newest wins; activation records, baseband and hacktivation are told"
touch -t 202001010000 "$CI/iPhone1,1_3.1.3_7E18_CustomJ-VOT2G-$S8.ipsw"
: > "$CI/iPhone1,1_3.1.3_7E18_CustomAHJ-VOT2G-$S8-1234567.ipsw"
lib_run none no "f=\"\$(find_custom_ipsw '$CI' iPhone1,1 3.1.3 '$CI/vot2g.tar')\"; echo \"FOUND \$f\"; describe_custom_ipsw \"\$f\" iPhone1,1 3.1.3"
rc 0; has "FOUND $CI/iPhone1,1_3.1.3_7E18_CustomAHJ-VOT2G-$S8-1234567.ipsw"
has "It contains the activation records of one device (ECID 1234567), so use it for that device only."
has "It hacktivates the device when it is restored, because the Hacktivate option was on."
: > "$CI/iPod2,1_4.2.1_8C148_CustomBJ-VOT2G-$S8-99.ipsw"
lib_run none no "describe_custom_ipsw '$CI/iPod2,1_4.2.1_8C148_CustomBJ-VOT2G-$S8-99.ipsw' iPod2,1 4.2.1"
has "It contains the baseband of one device (ECID 99), so use it for that device only."
lib_run none no "f=\"\$(find_custom_ipsw '$CI' iPod2,1 3.1.3 '$CI/vot2g.tar')\"; echo \"FOUND [\$f]\""
has "FOUND []"
end

# ---------------------------------------------------------------- real IPSWs (SHA-1)
find_ipsw() { [[ -n $IPSW_DIR ]] && find "$IPSW_DIR" -maxdepth 3 -name "$1" 2>/dev/null | head -1; }
P1="$(find_ipsw 'iPod1,1_3.1.3_7E18_Restore.ipsw')"; P2="$(find_ipsw 'iPod2,1_3.1.3_7E18_Restore.ipsw')"
if [[ -n $P1 && -n $P2 ]]; then
    begin "real run: --firmwarePath checked by SHA-1"
    setup_run none no '' --yes --device iPod1,1 --firmwarePath "$P1"
    rc 0; has "iPod1,1_3.1.3_7E18_Restore.ipsw is Apple's file (5f897990f19d2f093b35e0813d7d77806404fb1f)."
    called "--ipsw-target $P1"
    end
    begin "real run: --firmwarePath of another device, by SHA-1"
    cp "$P2" "$T/fw/renamed.ipsw" 2>/dev/null || ln -s "$P2" "$T/fw/renamed.ipsw"
    setup_run none no '' --yes --device iPod1,1 --firmwarePath "$T/fw/renamed.ipsw"
    rc 1; has "iPod2,1_3.1.3_7E18_Restore.ipsw is the firmware of the iPod touch 2nd generation"
    end
else
    echo "  (no real iPod touch 3.1.3 IPSWs given with --ipsw-dir: SHA-1 cases skipped)"
fi

# ---------------------------------------------------------------- verified builds (step 7)
# A build branch 421v whose bootstrap_421.sh stub has --quick and --reuse-build: it writes the
# translated binaries (build/armv6_421/bin; their content from TEST_BIN, kept as they are under
# --reuse-build) and the payload (its content from TEST_BIN and TEST_TAR). Changes reach the clone the
# way they reach a user's: committed to the origin, then setup's git pull. Legacy iOS Kit's stub gets
# the VOT2G hooks here, which reuse needs.
W="$T/work"
git -C "$W" checkout -q --orphan 421v && git -C "$W" rm -rqf . > /dev/null 2>&1
mkdir -p "$W/scripts/armv6_421"
cat > "$W/scripts/armv6_421/bootstrap_421.sh" <<'EOF'
#!/usr/bin/env bash
# test stub: records how it was called; translated binaries and a payload
echo "$0" >> "$TEST_CALLS"; echo "ARGS $*" >> "$TEST_CALLS"
case x in
        --lik-dir) ;;
        --device) ;;
        --ipsw) ;;
        --ipsw-dir) ;;
        --quick) ;;
        --reuse-build) ;;
        --testing-off) ;;
esac
R="$(cd "$(dirname "$0")" && git rev-parse --show-toplevel)"
[[ -n ${TEST_BUILD_FAIL:-} ]] && exit 1
B="$R/build/armv6_421/bin/System/Library/CoreServices/VoiceOverTouch.app"
if [[ " $* " != *" --reuse-build "* || ! -f $B/vot ]]; then
    mkdir -p "$B" "$R/build/armv6_421/bin/usr/lib" && echo "vot ${TEST_BIN:-v1}" > "$B/vot" && echo "libax 1" > "$R/build/armv6_421/bin/usr/lib/lib ax.dylib"
fi
mkdir -p "$R/build/bootstrap" "$R/build/ipsw"
{ echo "RESULT iPhone1,2: PASS"; echo "RESULT iPod2,1: PASS"
  [[ " $* " == *" --quick "* ]] || { echo "  difftest total: {'functions': 812, 'runs': 4060, 'mismatch': 0}"; echo "RESULT difftest: PASS"; }; } > "$R/build/bootstrap/verify_421.log"
echo "payload ${TEST_BIN:-v1} ${TEST_TAR:-}" > "$R/build/ipsw/vot2g.tar"
EOF
chmod +x "$W/scripts/armv6_421/bootstrap_421.sh"
echo 'translator' > "$W/scripts/armv6_421/thumb2_armv6.py"; echo 'notes' > "$W/README.md"
stub_scripts "$W" 1
cat > "$W/scripts/vot2g/deps.sh" <<'EOF'
#!/usr/bin/env bash
# test stub: records how it was called (setup runs --baseline-only before the bootstrap)
case x in
        --baseline-only) ;;
esac
echo "DEPS $*" >> "$TEST_CALLS"
echo "    saved the list of packages that were already installed, for cleanup.sh: (test)"
EOF
git -C "$W" add -A && git -C "$W" commit -qm 421v && git -C "$W" push -q "$T/origin.git" 421v
git -C "$W" checkout -q main
git -C "$CLONE" fetch -q origin
echo '# VOT2G-HOOK:source' >> "$T/lik/restore.sh"; mkdir -p "$T/lik/scripts/vot2g"; echo hooks > "$T/lik/scripts/vot2g/restore_hooks.sh"
VDIR="$CLONE/worktrees/421v/build/setup-verified"
origin_commit() { # <branch> <file> <text>: a commit on the origin, as a git pull would bring it
    git -C "$W" checkout -q "$1" && echo "$3" >> "$W/$2" && git -C "$W" commit -qam "change $2" \
        && git -C "$W" push -q "$T/origin.git" "$1" && git -C "$W" checkout -q main
}
nrec() { find "$VDIR" -name '*.json' 2>/dev/null | grep -c .; }
newest() { ls -t "$VDIR"/*.json 2>/dev/null | head -1; }
rfield() { sed -n "s/^  \"$2\": \"\\(.*\\)\",\\{0,1\\}\$/\\1/p" "$1" | head -1; }
boots() { grep -c '^ARGS ' "$T/calls.log"; }
vrun() { # setup with the 421v branch for the iPhone 3G on 4.2.1, no device connected
    OUT="$(VOT2G_BRANCH_421=421v; export VOT2G_BRANCH_421; setup_run none no '' --yes --device iPhone1,2 --os 4.2.1 "$@"; echo "$OUT"; echo "RC=$RC")"
    RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
}
head_of() { git -C "$CLONE/worktrees/421v" rev-parse HEAD; }

begin "verified: the first full pass writes a record"
vrun
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; hasnt "--quick"; has "Recorded as verified in $VDIR/"
[[ $(nrec) == 1 ]] || fail "expected one record, found $(nrec)"
R1="$(newest)"; C1="$(head_of)"
[[ $(rfield "$R1" commit) == "$C1" ]] || fail "record commit $(rfield "$R1" commit), worktree $C1"
[[ $(rfield "$R1" device) == iPhone1,2 && $(rfield "$R1" os) == 4.2.1 ]] || fail "device or OS wrong in the record"
[[ $(rfield "$R1" emulator_test_commit) == "$C1" && -n $(rfield "$R1" emulator_test_at) ]] || fail "no emulator test in the record"
grep -q "\"System/Library/CoreServices/VoiceOverTouch.app/vot\": \"$(printf 'vot v1\n' | shasum -a 1 | cut -c 1-40)\"" "$R1" || fail "the record lacks vot's SHA-1"
grep -q '"usr/lib/lib ax.dylib": "' "$R1" || fail "the record lacks a binary with a space in its name"
[[ $(rfield "$R1" emulator_test) == *"'mismatch': 0"*"RESULT difftest: PASS" ]] || fail "the record lacks the emulator test's counts"
[[ $(rfield "$R1" static_checks) == "RESULT iPhone1,2: PASS; RESULT iPod2,1: PASS" ]] || fail "static checks: $(rfield "$R1" static_checks)"
[[ $(rfield "$R1" tools) == os=*python=*ghidra=* ]] || fail "no tool versions in the record"
python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$R1" || fail "the record is not valid JSON"
git -C "$CLONE/worktrees/421v" check-ignore -q "$R1" 2> /dev/null || [[ -z "$(git -C "$CLONE/worktrees/421v" status --porcelain)" ]] || true
end

begin "verified: the same answers again reuse it, without the bootstrap"
vrun
rc 0; [[ $(boots) == 0 ]] || fail "the bootstrap ran"; has "Reusing the verified build from"; has "at commit ${C1:0:7}"
has "./setup.sh --rebuild runs it all again"; has "VOT2G was not installed."; hasnt "upload_records"
end

begin "verified: a dry run says it would reuse it"
vrun --dry-run
rc 0; has "Reusing the verified build"; hasnt "bootstrap_421.sh --lik-dir"
end

begin "verified: --rebuild runs it in full and keeps the record"
vrun --rebuild
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; hasnt "--quick"; has "--rebuild asks for the whole build and every check"
[[ $(nrec) == 1 ]] || fail "expected one record, found $(nrec)"
end

begin "verified: --quick for the bootstrap is a first for those answers, and is not recorded"
TEST_TAR=quick; export TEST_TAR
vrun -- --quick
unset TEST_TAR
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; called "--yes --quick"
has "none of the builds verified in this worktree was made with these answers and options"
has "ran with --quick, which leaves out some of its checks, so this build is not recorded as verified"
[[ $(nrec) == 1 ]] || fail "a --quick run changed the records ($(nrec))"
end

begin "verified: the payload replaced, same commit: static checks only, the binaries match"
vrun
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; called "--ipsw-dir $CLONE/firmware --yes --quick"
has "is not the one verified"; has "Building again with the static checks only"
has "byte for byte a set that passed the emulator test"; hasnt "runs once more for the emulator test"
end

begin "verified: git pull brings a change, the binaries match: static checks only"
origin_commit 421v README.md "more notes"
vrun
rc 0; C2="$(head_of)"; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; called "--quick"
has "git pull moved branch 421v from ${C1:0:7}, where it was last verified with these answers, to ${C2:0:7}"
has "byte for byte a set that passed the emulator test"
[[ $(nrec) == 2 ]] || fail "expected two records, found $(nrec)"
R2="$(grep -l "\"commit\": \"$C2\"" "$VDIR"/*.json)"
[[ $(rfield "$R2" emulator_test_commit) == "$C1" ]] || fail "the new record should keep the emulator test of ${C1:0:7}"
[[ $(rfield "$R2" emulator_test) == *"RESULT difftest: PASS" ]] || fail "the new record lost the emulator test's result"
[[ -f $R1 ]] || fail "the first record was not kept"
end

begin "verified: git pull brings a change that changes a binary: the emulator test runs"
origin_commit 421v README.md "even more"
TEST_BIN=v2; export TEST_BIN
vrun
unset TEST_BIN
rc 0; C3="$(head_of)"; [[ $(boots) == 2 ]] || fail "expected two bootstrap runs, $(boots)"
grep '^ARGS ' "$T/calls.log" | head -1 | grep -q -- '--quick$' || fail "the first run is not --quick"
grep '^ARGS ' "$T/calls.log" | tail -1 | grep -q -- '--yes --reuse-build$' || fail "the second run is not --reuse-build without --quick"
has "1 translated binaries are new, gone or different"
R3="$(grep -l "\"commit\": \"$C3\"" "$VDIR"/*.json)"
[[ $(rfield "$R3" emulator_test_commit) == "$C3" ]] || fail "the emulator test commit should be ${C3:0:7}"
[[ $(nrec) == 3 ]] || fail "expected three records, found $(nrec)"
end

begin "verified: binaries back to an earlier known-good set: no emulator test"
origin_commit 421v README.md "back"
vrun
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; has "byte for byte a set that passed the emulator test"
end

begin "verified: Legacy iOS Kit without the hooks: static checks only"
mv "$T/lik/scripts/vot2g/restore_hooks.sh" "$T/lik/hooks.bak"
vrun
mv "$T/lik/hooks.bak" "$T/lik/scripts/vot2g/restore_hooks.sh"
rc 0; has "Legacy iOS Kit no longer has the VOT2G restore hooks"; called "--quick"
end

begin "verified: --reuse-build with a translator change: every binary translated again"
vrun -- --reuse-build
rc 0; has "none of the builds verified in this worktree was made with these answers"
origin_commit 421v scripts/armv6_421/thumb2_armv6.py "a fix"
TEST_BIN=v3; export TEST_BIN
: > "$T/calls.log"; vrun -- --reuse-build
rc 0; has "The translator or its build scripts changed since, so --reuse-build is left out"
grep '^ARGS ' "$T/calls.log" | head -1 | grep -q -- '--yes --quick$' || fail "the first run kept --reuse-build: $(grep '^ARGS ' "$T/calls.log" | head -1)"
grep -q "vot v3" "$CLONE/worktrees/421v/build/armv6_421/bin/System/Library/CoreServices/VoiceOverTouch.app/vot" || fail "vot was not translated again"
has "runs once more for the emulator test"
origin_commit 421v README.md "docs only"
: > "$T/calls.log"; vrun -- --reuse-build
unset TEST_BIN
rc 0; grep '^ARGS ' "$T/calls.log" | head -1 | grep -q -- '--yes --reuse-build --quick$' || fail "a docs-only change should keep --reuse-build"
hasnt "is left out"
end

begin "verified: another device is a first, in full"
vrun --device iPod2,1
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; hasnt "--quick"; has "none of the builds verified in this worktree was made with these answers"
end

begin "verified: local changes in the worktree: in full, not recorded"
echo local >> "$CLONE/worktrees/421v/README.md"
N="$(nrec)"; vrun
rc 0; has "has local changes. The bootstrap runs in full."; has "this build is not recorded as verified"
[[ $(nrec) == "$N" ]] || fail "records changed"
git -C "$CLONE/worktrees/421v" checkout -q -- README.md
end

begin "verified: a failed run takes back this commit's record, keeps the others"
vrun
C="$(head_of)"; N="$(nrec)"
TEST_BUILD_FAIL=1; export TEST_BUILD_FAIL
vrun --rebuild
unset TEST_BUILD_FAIL
rc 1; has "STOPPED: the build stopped"
for r in "$VDIR"/*.json; do
    [[ $(rfield "$r" commit) == "$C" && $(rfield "$r" device) == iPhone1,2 && $(rfield "$r" bootstrap_args) != *reuse-build* ]] \
        && fail "the failed commit's record is still there: $r"
done
[[ $(nrec) -lt $N ]] || fail "no record was removed"
[[ -f $R1 ]] || fail "the record of an earlier commit was removed"
end

begin "verified: 3.1.3 reuses its record, and a git pull means a full run"
setup_run none no '' --yes --device iPhone1,1 --install none --rebuild
rc 0; has "Recorded as verified in $CLONE/worktrees/313/build/setup-verified/"
R313="$(ls -t "$CLONE/worktrees/313/build/setup-verified/"*.json | head -1)"
[[ $(rfield "$R313" checks) == *"no emulator test"* ]] || fail "3.1.3 record checks: $(rfield "$R313" checks)"
grep -q '"binaries"' "$R313" && fail "a 3.1.3 record lists translated binaries"
: > "$T/calls.log"; setup_run none no '' --yes --device iPhone1,1 --install none
rc 0; has "Reusing the verified build"; notcalled "ARGS"
origin_commit 313 bootstrap.sh "# a change"
: > "$T/calls.log"; setup_run none no '' --yes --device iPhone1,1 --install none
rc 0; has "git pull moved branch 313"; has "has no way to run only its static checks. The bootstrap runs in full."; called "ARGS"; hasnt "--quick"
end

# ---------------------------------------------------------------- sharing a verified build (step 9)
GHSTUB="$T/ghstub"; mkdir -p "$GHSTUB"
printf '#!/bin/sh\necho "GH $*" >> "$TEST_CALLS"\nexit 1\n' > "$GHSTUB/gh"; chmod +x "$GHSTUB/gh"   # gh, not logged in
SHAREQ="Share this verified build's hashes with the VOT2G project"
irun() { # <stdin> <setup args...>: as vrun, answering the questions from stdin instead of --yes
    local input="$1"; shift
    OUT="$(VOT2G_BRANCH_421=421v PATH="$GHSTUB:$PATH"; export VOT2G_BRANCH_421 PATH; setup_run none no "$input" --device iPhone1,2 --os 4.2.1 "$@"; echo "$OUT"; echo "RC=$RC")"
    RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
}

begin "share: asked after a run that recorded a new verified build; no is the default"
origin_commit 421v README.md "share 1"
irun 'yes\n\n' --rebuild
rc 0; has "Recorded as verified"; has "$SHAREQ"; has "press Return for no: You answered no."; hasnt "upload_records"; notcalled "GH "
end

begin "share: yes runs the upload script, which shows the scrubbed record and asks again"
origin_commit 421v README.md "share 2"
irun 'yes\nyes\nno\n' --rebuild
rc 0; has "$SHAREQ"; has "You answered yes."; has '"format": "vot2g-known-good-1"'; has "known-good/421v/iPhone1,2_4.2.1/"
has "Send this file above to GitHub"; has "Nothing was uploaded."; notcalled "GH "
JSONPART="$(sed -n '/^== known-good/,/^Send this/p' <<< "$OUT")"
! grep -qF "$T" <<< "$JSONPART" || fail "a local path is in what would be sent"
! grep -qiE "$(id -un)|$(hostname -s)" <<< "$JSONPART" || fail "the user or computer name is in what would be sent"
end

begin "share: not asked when the build was reused"
irun 'yes\n'
rc 0; has "Reusing the verified build"; hasnt "$SHAREQ"
end

begin "share: not asked when the build failed"
TEST_BUILD_FAIL=1; export TEST_BUILD_FAIL
irun 'yes\n' --rebuild
unset TEST_BUILD_FAIL
rc 1; hasnt "$SHAREQ"
end

begin "share: not asked with --yes"
origin_commit 421v README.md "share 3"
vrun
rc 0; has "Recorded as verified"; hasnt "$SHAREQ"; notcalled "GH "
end

begin "share: --upload-records --yes runs it without asking; gh not logged in sends nothing, setup still succeeds"
origin_commit 421v README.md "share 4"
OUT="$(VOT2G_BRANCH_421=421v PATH="$GHSTUB:$PATH"; export VOT2G_BRANCH_421 PATH; setup_run none no '' --yes --device iPhone1,2 --os 4.2.1 --upload-records; echo "$OUT"; echo "RC=$RC")"
RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
rc 0; hasnt "$SHAREQ"; has "Answered yes, because of --yes."; called "GH auth status"
has "gh is not logged in to GitHub"; has "The hashes were not shared"
R="$(newest)"; [[ -z $(rfield "$R" uploaded) ]] || fail "a record not sent was marked as shared"
end

begin "share: a record already shared is not offered again"
R="$(newest)"; python3 - "$R" <<'PYEOF'
import json, sys
p = sys.argv[1]; r = json.load(open(p)); r["uploaded"] = "2026-12-12 18:00 https://github.com/PostAI96/vot2GPublic/pull/1"
json.dump(r, open(p, "w"), indent=2)
PYEOF
irun 'yes\n' --rebuild
rc 0; has "Recorded as verified"; hasnt "$SHAREQ"
[[ -n $(rfield "$(newest)" uploaded) ]] || fail "recording the same build again lost its shared mark"
end

begin "share: --upload-records in a dry run only says so"
vrun --dry-run --upload-records --rebuild
rc 0; has "[dry-run] with a new verified build, run setup/upload_records.py"; notcalled "GH "
end

# ---------------------------------------------------------------- --testing-off
begin "testing-off: a verified build with the same answers is still reused"
vrun --testing-off
rc 0; has "Reusing the verified build"; has "So --testing-off changes nothing this time"; [[ $(boots) == 0 ]] || fail "the bootstrap ran"
[[ $(grep -c '^WARNING: --testing-off' <<< "$OUT") == 1 ]] || fail "expected the --testing-off warning once"
end

begin "testing-off: passed on to the bootstrap, warned once at the start, never recorded or offered for sharing"
N="$(nrec)"
irun 'yes\nyes\n' --testing-off --rebuild
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; called "--testing-off"
[[ $(grep -c 'WARNING: --testing-off builds without any of the checks, and the checks are what stop a broken build from going onto a device.' <<< "$OUT") == 1 ]] \
    || fail "the warning is not there exactly once"
has ", built without any of the checks (--testing-off). Continue?"
has "The bootstrap runs with --testing-off, so none of its checks run."
has "The bootstrap ran with --testing-off, which leaves out all of its checks, so this build is not recorded as verified"
hasnt "Recorded as verified"; hasnt "$SHAREQ"; [[ $(nrec) == "$N" ]] || fail "a --testing-off run changed the records"
grep -q '^DEPS --baseline-only' "$T/calls.log" || fail "setup did not save the baseline (deps.sh --baseline-only)"
[[ $(grep -n '^DEPS --baseline-only' "$T/calls.log" | head -1 | cut -d: -f1) -lt $(grep -n '^ARGS ' "$T/calls.log" | head -1 | cut -d: -f1) ]] \
    || fail "the baseline is not saved before the bootstrap runs"
end

begin "testing-off: after the payload changed, it builds again without checks, not the static-checks-only run"
echo "replaced by another build" >> "$CLONE/worktrees/421v/build/ipsw/vot2g.tar"
vrun --testing-off
rc 0; [[ $(boots) == 1 ]] || fail "expected one bootstrap run"; hasnt "--quick"; called "--testing-off"
has "and --testing-off builds without any checks"; hasnt "Recorded as verified"
end

begin "testing-off: --upload-records has nothing to share"
vrun --testing-off --rebuild --upload-records
rc 0; has "A build made with --testing-off is never recorded as verified, so there is nothing to share"; notcalled "GH "
end

begin "testing-off: the bootstrap's own --testing-off given after -- is not recorded either"
N="$(nrec)"
vrun --rebuild -- --testing-off
rc 0; called "--testing-off"; has "ran with --testing-off, which leaves out all of its checks"; [[ $(nrec) == "$N" ]] || fail "the records changed"
end

begin "testing-off: a branch whose bootstrap has no --testing-off stops setup"
setup_run none no '' --yes --device iPhone1,1 --install none --testing-off
rc 1; has "branch 313's bootstrap has no --testing-off yet, so it cannot build without its checks"; notcalled "ARGS"
end

begin "testing-off: setup's own folders go into the install record for cleanup.sh"
RECF="$(git -C "$CLONE" rev-parse --git-common-dir)/vot2g/installed.txt"; [[ $RECF == /* ]] || RECF="$CLONE/$RECF"
grep -q "$(printf '\tpath\t')$CLONE/worktrees/421v$" "$RECF" || fail "the record lacks the 421v worktree"
grep -q "$(printf '\tpath\t')$CLONE/firmware$" "$RECF" || fail "the record lacks firmware/"
end

# ---------------------------------------------------------------- logging in: the password asked again, and kept
# lib_tty <fixture> <ssh yes|no> <typed text, printf %b> <bash code>: as lib_run, with no password given and
# the input treated as the keyboard (VOT2G_TEST_TTY=1), so the password question is asked and read from it.
lib_tty() {
    local fixt="$1" ssh="$2" input="$3" code="$4"
    local fdir="$T/fixture"; rm -rf "${fdir:?}"; mkdir -p "$fdir"; cp "$FIX/$fixt"/* "$fdir/" 2>/dev/null
    OUT="$(printf '%b' "$input" | env -u VOT2G_SSH_PASSWORD VOT2G_TEST_TTY=1 VOT2G_FAKE_DEVICE="$fdir" VOT2G_FAKE_SSH="$ssh" \
        VOT2G_TEST_NO_HARDWARE=1 VOT2G_RECHECK_SLEEP=0 SETUP_LIK_DIR="$T/lik" SETUP_HOME="$CLONE" \
        "$BASH_BIN" -c 'source "$1"; eval "$2"' _ "$SRC/setup/lib.sh" "$code" 2>&1)"
    RC=$?
}
STUBWT="$T/stubwt"; stub_scripts "$STUBWT" 1; mkdir -p "$STUBWT/build/ipsw"
LANGT="$STUBWT/build/ipsw/vot2g-languages-1234abcd.tar"; echo languages > "$LANGT"
LATER="$CLONE/setup.sh --device iPhone1,2 --os 3.1.3 --add-languages $LANGT"
LIVECALL="LIVE --tar $LANGT --device iPhone1,2 --os 3.1.3 --port 2222 --respring WRAP=$LIKBIN/sshpass -e PASS=set"
PROMPT="Type the root password of the device for SSH, or press Return for alpine, the default: "

begin "password: refused twice, asked again each time, the third works; the job runs, and the password is nowhere on disk"
TEST_GOOD_PASSWORD=zebra-secret-17 TEST_FB_JOB_RC=0 lib_tty normal-iPhone1,1-3.1.3 yes 'wrong1\nwrong2\nzebra-secret-17\n' \
    'firstboot_after_restore iPhone1,1 2222 --triple-click; echo "AFTER rc=$?"'
rc 0; has "AFTER rc=0"
has "The iPhone 2G refused that password. Please type it again; this is try 2 of 3."
has "The iPhone 2G refused that password. Please type it again; this is try 3 of 3."
[[ $(grep -o "$PROMPT" <<< "$OUT" | wc -l | tr -d ' ') == 3 ]] || fail "the password was not asked three times"
called "$FBCALL --triple-click$FBMARK"; has "The first-boot settings are applied"
hasnt "zebra-secret-17"; hasnt "wrong1"; hasnt "Permission denied"
grep -rqs "zebra-secret-17" "$T" && fail "the password was written to a file under the test folder"
end

begin "password: refused three times, setup says so and does not run the job"
TEST_GOOD_PASSWORD=zebra-secret-17 lib_tty normal-iPhone1,1-3.1.3 yes 'a\nb\nc\nzebra-secret-17\n' \
    'firstboot_after_restore iPhone1,1 2222 --voiceover-on; echo "AFTER rc=$?"'
rc 0; has "AFTER rc=0"; has "this is try 3 of 3."; notcalled "vot2g-firstboot --now"
has "The iPhone 2G refused the root password, so setup could not log in to run the first-boot job"
[[ $(grep -o "$PROMPT" <<< "$OUT" | wc -l | tr -d ' ') == 3 ]] || fail "the password was not asked exactly three times"
end

begin "password: keys typed while setup waited do not run into the password (a real terminal)"
# What a fast typist at the 2026-12-14 restore may have met: keys typed before the question sat in the
# terminal and became the start of the password. In a pseudo-terminal: keys typed early, then the answer.
if command -v python3 > /dev/null; then
    cat > "$T/pty_typeahead.py" <<'EOF'
import os, pty, select, sys, time
lib, flush = sys.argv[1], sys.argv[2] == "1"
code = 'source "%s"; sleep 1; %s IFS= read -r -s X; echo "GOT[$X]"' % (lib, "flush_typeahead;" if flush else "")
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[3], [sys.argv[3], "-c", code])
os.write(fd, b"early-keys")
time.sleep(2.0)
os.write(fd, b"alpine\n")
out, end = b"", time.time() + 8
while time.time() < end and not (b"GOT[" in out and out.rstrip().endswith(b"]")):
    if select.select([fd], [], [], 0.2)[0]:
        try:
            d = os.read(fd, 4096)
        except OSError:
            break
        if not d:
            break
        out += d
os.waitpid(pid, 0)
print("GOT" + out.decode(errors="replace").split("GOT")[-1].strip())
EOF
    OUT="$(python3 -I "$T/pty_typeahead.py" "$SRC/setup/lib.sh" 1 "$BASH_BIN" 2>&1)"
    has "GOT[alpine]"
    OUT="$(python3 -I "$T/pty_typeahead.py" "$SRC/setup/lib.sh" 0 "$BASH_BIN" 2>&1)"
    has "GOT[early-keysalpine]"   # without the flush: what the password used to become
else
    echo "  (python3 not installed: the pseudo-terminal case is skipped)"
fi
end

begin "password: Return means alpine, a carriage return is not part of the password"
TEST_GOOD_PASSWORD=alpine lib_tty normal-iPhone1,1-3.1.3 yes '\n' 'ssh_login 2222 "iPhone 2G"; echo "LOGIN rc=$? ok=$SETUP_SSH_OK"'
has "LOGIN rc=0 ok=1"; hasnt "refused"
TEST_GOOD_PASSWORD=alpine lib_tty normal-iPhone1,1-3.1.3 yes 'alpine\r\n' 'ssh_login 2222 "iPhone 2G"; echo "LOGIN rc=$? ok=$SETUP_SSH_OK"'
has "LOGIN rc=0 ok=1"; hasnt "refused"
end

begin "password: without a keyboard a refused password is not asked again"
TEST_GOOD_PASSWORD=zebra-secret-17 lib_run normal-iPhone1,1-3.1.3 yes 'ssh_login 2222 "iPhone 2G"; echo "LOGIN rc=$?"'
has "LOGIN rc=5"; hasnt "Type the root password"; hasnt "type it again"
end

begin "password: an SSH failure that is not the password is passed on, without asking again"
TEST_FB_RC=255 lib_tty normal-iPhone1,1-3.1.3 yes 'alpine\n' 'ssh_login 2222 "iPhone 2G"; echo "LOGIN rc=$?"'
has "LOGIN rc=255"; hasnt "type it again"
end

# ---------------------------------------------------------------- two stages: after the restore
begin "two stages: the device answers; the first-boot job, then the languages with the same password, asked once"
TEST_GOOD_PASSWORD=zebra-secret-17 TEST_FB_JOB_RC=0 lib_tty normal-iPhone1,2-3.1.3 yes 'zebra-secret-17\n' \
    "after_restore iPhone1,2 2222 3.1.3 '$LANGT' '$STUBWT/scripts/vot2g/live_install.sh' --triple-click; echo \"AFTER rc=\$?\""
rc 0; has "AFTER rc=0"
has "After the restore, setup waits up to five minutes for the iPhone 3G to start and answer over SSH, then makes sure of Triple-click Home set to VoiceOver with VOT2G's first-boot job, which changes only what is not set yet, and then adds the other languages over SSH."
called "vot2g-firstboot --now --triple-click"; called "$LIVECALL"
[[ $(grep -o "$PROMPT" <<< "$OUT" | wc -l | tr -d ' ') == 1 ]] || fail "the password was asked more than once"
has "Adding the other languages to the iPhone 3G over SSH, on top of the restore."
has "The other languages are on the iPhone 3G now, as a one-stage restore would have put them there."
hasnt "works in English"; hasnt "zebra-secret-17"
[[ "$(grep -n 'vot2g-firstboot --now' "$T/calls.log" | head -1 | cut -d: -f1)" -lt "$(grep -n '^LIVE ' "$T/calls.log" | head -1 | cut -d: -f1)" ]] \
    || fail "the languages were installed before the first-boot job"
end

begin "two stages without first-boot options: only the languages"
lib_run normal-iPhone1,2-3.1.3 yes "after_restore iPhone1,2 2222 3.1.3 '$LANGT' '$STUBWT/scripts/vot2g/live_install.sh'; echo \"AFTER rc=\$?\""
rc 0; has "AFTER rc=0"; has "start and answer over SSH, then adds the other languages over SSH."
hasnt "first-boot job"; called "$LIVECALL"; notcalled "vot2g-firstboot"
end

begin "two stages: the languages install fails; the device works in English, and the one command to add them later"
TEST_LIVE_FAIL=1 lib_run normal-iPhone1,2-3.1.3 yes "after_restore iPhone1,2 2222 3.1.3 '$LANGT' '$STUBWT/scripts/vot2g/live_install.sh'; echo \"AFTER rc=\$?\""
rc 0; has "AFTER rc=0"; called "$LIVECALL"
has "The iPhone 3G works in English, but setup could not add the other languages, because adding them did not work (see above). To add them later, with the iPhone 3G started and connected, run: $LATER"
end

begin "two stages: the device never answers; it works in English, and the command to add them later"
lib_run normal-iPhone1,2-3.1.3 no "after_restore iPhone1,2 2222 3.1.3 '$LANGT' '$STUBWT/scripts/vot2g/live_install.sh' --voiceover-on; echo \"AFTER rc=\$?\""
rc 0; has "AFTER rc=0"; notcalled "LIVE"; notcalled "SSHPASS"
has "could not check the first-boot settings"
has "The iPhone 3G works in English, but setup could not add the other languages, because it did not answer over SSH within five minutes. To add them later, with the iPhone 3G started and connected, run: $LATER"
end

begin "two stages: the password refused (no keyboard); the languages are not tried, and the command to add them later"
TEST_GOOD_PASSWORD=zebra-secret-17 lib_run normal-iPhone1,2-3.1.3 yes "after_restore iPhone1,2 2222 3.1.3 '$LANGT' '$STUBWT/scripts/vot2g/live_install.sh'"
rc 0; notcalled "LIVE"; has "The iPhone 3G refused the root password, so setup could not log in to add the languages."
has "To add them later, with the iPhone 3G started and connected, run: $LATER"
end

begin "two stages: the command to add the languages later quotes a path with a space"
lib_run none no "SETUP_HOME='/a b/clone'; languages_command iPhone1,2 3.1.3 '/a b/clone/worktrees/313/build/ipsw/vot2g-languages-1234abcd.tar'"
has '/a\ b/clone/setup.sh --device iPhone1,2 --os 3.1.3 --add-languages /a\ b/clone/worktrees/313/build/ipsw/vot2g-languages-1234abcd.tar'
end

# ---------------------------------------------------------------- two stages: setup.sh (dry runs, and the real parts a test can reach)
# tsx_run <fixture> <ssh> <stdin> <setup args...>: with 313ts as the 3.1.3 branch
tsx_run() {
    local fx="$1" ssh="$2" input="$3"; shift 3
    OUT="$(VOT2G_BRANCH_313=313ts VOT2G_BRANCH_BSI=nosuchbranch; export VOT2G_BRANCH_313 VOT2G_BRANCH_BSI
           setup_run "$fx" "$ssh" "$input" "$@"; echo "$OUT"; echo "RC=$RC")"
    RC="$(sed -n 's/^RC=//p' <<< "$OUT" | tail -1)"
}
TSW="$CLONE/worktrees/313ts"
begin "two stages, dry run: a restore with every language puts the English payload in the IPSW and adds the languages afterwards"
tsx_run recovery-s5l8900 no 'yes\n' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install restore --triple-click yes
rc 0; has "[dry-run] python3 -I -B $TSW/scripts/vot2g/payload.py split --tar $TSW/build/ipsw/vot2g.tar --english-out $TSW/build/ipsw/vot2g-english.tar --languages-out $TSW/build/ipsw/vot2g-languages.tar"
has "In a real run, when the payload has languages besides English, the custom IPSW gets the English part, with every binary, launchd job and option, and setup adds the other languages after the restore. Below, XXXXXXXX stands for the first 8 hex digits of the English part's SHA-1."
has "[dry-run] bash $TSW/scripts/vot2g/first_grow.sh --lik $T/lik --device iPhone1,2 --os 3.1.3 --tar $TSW/build/ipsw/vot2g-english.tar (stops setup here if it would not fit)"
has "[dry-run] cp -f $TSW/build/ipsw/vot2g-english.tar $T/lik/build/ipsw/vot2g.tar"
has "[dry-run] cp -f $TSW/build/ipsw/vot2g-languages-XXXXXXXX.tar $T/lik/build/ipsw/vot2g-languages.tar"
has "then makes sure of Triple-click Home set to VoiceOver with VOT2G's first-boot job, which changes only what is not set yet, and then adds the other languages over SSH."
has "--tar $TSW/build/ipsw/vot2g-languages-XXXXXXXX.tar --device iPhone1,2 --os 3.1.3 --port 2222 --respring"
[[ "$(grep -n 'first_grow.sh' <<< "$OUT" | head -1 | cut -d: -f1)" -lt "$(grep -n 'erases everything' <<< "$OUT" | head -1 | cut -d: -f1)" ]] \
    || fail "the first grow is not worked out before the erase question"
end

begin "two stages, dry run: -- --english-only is one stage, the whole payload in the IPSW"
tsx_run recovery-s5l8900 no 'yes\n' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install restore -- --english-only
rc 0; has "In a real run the payload has English only (--english-only), so the custom IPSW gets all of it, in one stage."
has "[dry-run] cp -f $TSW/build/ipsw/vot2g.tar $T/lik/build/ipsw/vot2g.tar"; has "[dry-run] rm -f $T/lik/build/ipsw/vot2g-languages.tar"
hasnt "adds the other languages"
end

begin "two stages, dry run: --install ipsw prints the command that adds the languages after a restore from it"
tsx_run none no '' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install ipsw
rc 0; has "[dry-run] cp -f $TSW/build/ipsw/vot2g-english.tar $T/lik/build/ipsw/vot2g.tar"
has "Legacy iOS Kit says Found existing Custom IPSW, Skipping IPSW creation, and restores from this one, and setup adds the other languages afterwards."
has "It has the English payload: a device restored from it some other way starts in English. To add the other languages then, with that iPhone 3G started, connected and answering over SSH, run: $CLONE/setup.sh --device iPhone1,2 --os 3.1.3 --add-languages"
end

begin "two stages, dry run: a 4.2.1 restore stays one stage, without a word about splitting"
tsx_run dfu-iPod2,1 no '\nyes\n' --dry-run --device iPod2,1 --os 4.2.1 --install restore
rc 0; hasnt "split"; hasnt "other languages"; has "[dry-run] rm -f $T/lik/build/ipsw/vot2g-languages.tar"
end

begin "two stages, real run: the build, then the split keeps the languages in the worktree before the erase question"
tsx_run none no '' --yes --device iPhone1,2 --os 3.1.3
rc 0; [[ -f $TSW/.git ]] || fail "no 313ts worktree"
tsx_run recovery-s5l8900 no 'yes\n' --yes --device iPhone1,2 --os 3.1.3 --install restore
rc 0; called "PAYLOAD split --tar $TSW/build/ipsw/vot2g.tar --english-out $TSW/build/ipsw/vot2g-english.tar --languages-out $TSW/build/ipsw/vot2g-languages.tar"
S8="$(shasum -a 1 "$TSW/build/ipsw/vot2g-english.tar" 2>/dev/null | cut -c 1-8)"; [[ -n $S8 ]] || S8="$(sha1sum "$TSW/build/ipsw/vot2g-english.tar" | cut -c 1-8)"
[[ -s $TSW/build/ipsw/vot2g-languages-$S8.tar && ! -e $TSW/build/ipsw/vot2g-languages.tar ]] || fail "the languages are not kept as vot2g-languages-$S8.tar"
has "this has two stages: the custom IPSW gets the English payload, with every binary, launchd job and option you chose, and the other languages are added over SSH once the restored iPhone 3G has started. They are kept in $TSW/build/ipsw/vot2g-languages-$S8.tar."
called "FIRSTGROW --lik $T/lik --device iPhone1,2 --os 3.1.3 --tar $TSW/build/ipsw/vot2g-english.tar"
has "    First grow (test): 476 MiB. It fits the 512 MiB, with 36 MiB to spare."
has "has to be answered at the keyboard"; has "Not restored."; notcalled "RESTORE"
end

begin "two stages, real run: even the English payload too big stops setup before the device is put into recovery or DFU mode"
TEST_GROW_RC=3 tsx_run recovery-s5l8900 no 'yes\n' --yes --device iPhone1,2 --os 3.1.3 --install restore
rc 1; has "STOPPED: even the English payload is too big for the custom IPSW: 6 MiB over the 512 MiB that the iPhone 3G's iOS 3.1.3 root filesystem can grow to in one step (the numbers are above). Nothing was changed, and the iPhone 3G was not put into recovery or DFU mode."
hasnt "erases everything"; notcalled "RESTORE"; notcalled "LIK"
end

begin "two stages, real run: an English-only payload is one stage, and its size is checked as it is"
TEST_SPLIT=english TEST_GROW_RC=3 tsx_run recovery-s5l8900 no 'yes\n' --yes --device iPhone1,2 --os 3.1.3 --install restore
rc 1; has "The payload has English only, so the custom IPSW gets all of it, in one stage."
called "FIRSTGROW --lik $T/lik --device iPhone1,2 --os 3.1.3 --tar $TSW/build/ipsw/vot2g.tar"
has "STOPPED: the payload is too big for the custom IPSW: 6 MiB over"
end

begin "two stages, real run: first_grow.sh cannot tell; setup says so and goes on"
TEST_GROW_RC=1 tsx_run recovery-s5l8900 no 'yes\n' --yes --device iPhone1,2 --os 3.1.3 --install restore
rc 0; has "    CANNOT TELL: there is no resources/jailbreak folder (test)"
has "Setup could not work out whether it fits (see above). Legacy iOS Kit's restore hook checks it again when it builds the IPSW"
has "Not restored."
end

begin "two stages, real run: a failed split stops setup"
TEST_SPLIT=fail tsx_run recovery-s5l8900 no 'yes\n' --yes --device iPhone1,2 --os 3.1.3 --install restore
rc 1; has "STOPPED: splitting the payload failed (see above), so nothing was restored or built"; notcalled "FIRSTGROW"
end

begin "two stages, dry run with a built payload: the split is tried in a scratch folder and nothing is kept"
before="$(ls "$TSW/build/ipsw" | LC_ALL=C sort)"
tsx_run none no '' --dry-run --yes --device iPhone1,2 --os 3.1.3 --install ipsw
rc 0; called "PAYLOAD split --tar $TSW/build/ipsw/vot2g.tar --english-out"; has "[dry-run] keep the other languages as $TSW/build/ipsw/vot2g-languages-"
[[ "$(ls "$TSW/build/ipsw" | LC_ALL=C sort)" == "$before" ]] || fail "a dry run changed $TSW/build/ipsw"
grep -o "english-out [^ ]*" "$T/calls.log" | grep -q "$TSW" && fail "the dry run split into the worktree"
end

# ---------------------------------------------------------------- --add-languages
LKEPT="$(ls "$TSW"/build/ipsw/vot2g-languages-*.tar | head -1)"
begin "--add-languages: the languages on top, on the device that answers over SSH"
tsx_run normal-iPhone1,2-3.1.3 yes '' --device iPhone1,2 --os 3.1.3 --add-languages "$LKEPT"
rc 0; has "Adding the other languages to the iPhone 3G on iOS 3.1.3, from $LKEPT."
called "LIVE --tar $LKEPT --device iPhone1,2 --os 3.1.3 --port 2222 --respring WRAP=$LIKBIN/sshpass -e PASS=set"
has "The other languages are on the iPhone 3G now. Choose one in Settings, General, International."
hasnt "Which device?"; hasnt "Continue?"; notcalled "bootstrap"
end

begin "--add-languages: the wrong device, no SSH, a failed install"
tsx_run normal-iPod2,1-3.1.3 yes '' --device iPhone1,2 --os 3.1.3 --add-languages "$LKEPT"
rc 1; has "STOPPED: the connected device is the iPod touch 2nd generation on iOS 3.1.3, not the iPhone 3G on iOS 3.1.3 these languages are for, so nothing was changed"; notcalled "LIVE"
tsx_run normal-iPhone1,2-3.1.3 no '' --device iPhone1,2 --os 3.1.3 --add-languages "$LKEPT"
rc 1; has "STOPPED: the iPhone 3G does not answer over SSH on port 2222."; notcalled "LIVE"
TEST_LIVE_FAIL=1 tsx_run normal-iPhone1,2-3.1.3 yes '' --device iPhone1,2 --os 3.1.3 --add-languages "$LKEPT"
rc 1; has "STOPPED: the languages were not added (see above). The iPhone 3G still works in English; once the problem is solved, run the same command again."
end

begin "--add-languages: what it needs"
tsx_run none no '' --device iPhone1,2 --add-languages "$LKEPT"
rc 1; has "STOPPED: --add-languages needs --device and --os as well"
tsx_run none no '' --device iPhone1,2 --os 3.1.3 --add-languages "$T/nothing.tar"
rc 1; has "STOPPED: there is no languages file at $T/nothing.tar"
tsx_run none no '' --device iPhone1,2 --os 3.1.3 --add-languages "$TSW/build/ipsw/vot2g.tar"
rc 1; has "is not a languages file setup made"
mkdir -p "$T/loose"; cp "$LKEPT" "$T/loose/"
tsx_run none no '' --device iPhone1,2 --os 3.1.3 --add-languages "$T/loose/$(basename "$LKEPT")"
rc 1; has "is not in a build branch's build/ipsw folder"
tsx_run none no '' --dry-run --device iPhone1,2 --os 3.1.3 --add-languages "$LKEPT"
rc 0; has "[dry-run] check that the iPhone 3G answers over SSH, then: $LIKBIN/sshpass -e bash $TSW/scripts/vot2g/live_install.sh --tar $LKEPT --device iPhone1,2 --os 3.1.3 --port 2222 --respring"
end

# ---------------------------------------------------------------- the install on top: a refused password
begin "install on top: the password refused without a keyboard; nothing installed, the install on top not offered"
VOT2G_SSH_PASSWORD=alpine TEST_GOOD_PASSWORD=zebra-secret-17 setup_run normal-iPhone1,1-3.1.3 yes 'yes\n\n\n\n\n\n'
rc 0; has "Setup could not log in to the iPhone 2G over SSH, because it refused the root password, so setup does not offer the install on top now."
notcalled "LIVECHECK"; notcalled "LIVE "; has "VOT2G was not installed."
VOT2G_SSH_PASSWORD=alpine TEST_GOOD_PASSWORD=zebra-secret-17 setup_run normal-iPhone1,1-3.1.3 yes '' --yes --device iPhone1,1 --install on-top
rc 1; has "--install on-top is not possible"; notcalled "LIVE "
end

echo "setup tests: $PASSED passed, $FAILED failed"
[[ $FAILED == 0 ]]
