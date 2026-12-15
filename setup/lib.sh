# shellcheck shell=bash disable=SC2034  # DET_* and the like are read by setup.sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Helpers for setup.sh (the VOT2G main branch). Sourced, not run. Written for bash 3.2 (macOS's own
# bash): no associative arrays, no ${var,,}, no mapfile.
#
# Everything the user hears is one plain sentence per line, with no colours, boxes or full-screen
# menus, so it reads well with VoiceOver or any other screen reader in a terminal.

SETUP_DRY_RUN="${SETUP_DRY_RUN:-0}"
SETUP_ASSUME_YES="${SETUP_ASSUME_YES:-0}"

say()  { printf '%s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
die()  { printf 'STOPPED: %s\n' "$*" >&2; exit 1; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
# run_in <dir> <cmd...>: the same, run inside <dir>.
run_in() {
    local d="$1"; shift
    if [[ $SETUP_DRY_RUN == 1 ]]; then printf '    [dry-run] in %s: %s\n' "$d" "$*"; return 0; fi
    ( cd "$d" && "$@" )
}
have() { command -v "$1" >/dev/null 2>&1; }

# run <cmd...>: run it, or print it under --dry-run.
run() {
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        local a line=""
        for a in "$@"; do
            if [[ $a =~ ^[A-Za-z0-9_./,:=@+-]+$ ]]; then line+=" $a"; else line+=" $(printf '%q' "$a")"; fi
        done
        printf '    [dry-run]%s\n' "$line"
        return 0
    fi
    "$@"
}

# ---------------------------------------------------------------- the four devices

SETUP_DEVICES="iPhone1,1 iPhone1,2 iPod1,1 iPod2,1"

dev_name() {
    case "$1" in
        iPhone1,1) echo "iPhone 2G" ;;
        iPhone1,2) echo "iPhone 3G" ;;
        iPod1,1)   echo "iPod touch 1st generation" ;;
        iPod2,1)   echo "iPod touch 2nd generation" ;;
        iPhone2,1) echo "iPhone 3GS" ;;
        iPod3,1)   echo "iPod touch 3rd generation" ;;
        *)         echo "$1" ;;
    esac
}
# The iOS versions VOT2G builds for, newest last (the last one is the default).
dev_oses() {
    case "$1" in
        iPhone1,1|iPod1,1) echo "3.1.3" ;;
        iPhone1,2|iPod2,1) echo "3.1.3 4.2.1" ;;
    esac
}
# SpringBoard's hardware model name (uname -a on the device, MODEL in recovery).
dev_model() {
    case "$1" in
        iPhone1,1) echo M68AP ;; iPhone1,2) echo N82AP ;; iPod1,1) echo N45AP ;; iPod2,1) echo N72AP ;;
    esac
}
# The reverse: a hardware model (any case) to its device, or nothing for one VOT2G does not build for.
model_to_type() {
    local m d; m="$(tr '[:lower:]' '[:upper:]' <<< "$1")"
    [[ -n $m ]] || return 0
    for d in $SETUP_DEVICES; do [[ $(dev_model "$d") == "$m" ]] && { echo "$d"; return 0; }; done
    return 0
}
is_vot2g_device() { case " $SETUP_DEVICES " in *" $1 "*) return 0 ;; esac; return 1; }
dev_supports_os() { case " $(dev_oses "$1") " in *" $2 "*) return 0 ;; esac; return 1; }
os_build() { case "$1" in 3.1.3) echo 7E18 ;; 4.2.1) echo 8C148 ;; esac; }
# Which branch builds which iOS version. VOT2G_BRANCH_313 / VOT2G_BRANCH_421 override the names
# (the private repository's branches are named differently; the tests use this too).
os_branch() {
    case "$1" in
        3.1.3) echo "${VOT2G_BRANCH_313:-313}" ;;
        4.2.1) echo "${VOT2G_BRANCH_421:-421}" ;;
    esac
}
# The branch with Braille Screen Input: 313 plus it, 3.1.3 only (VOT2G_BRANCH_BSI overrides the name).
bsi_branch() { echo "${VOT2G_BRANCH_BSI:-BSI-Legacy}"; }
# The branch for the 1st generation iPod touch with Piezo Earcons and Braille Screen Input (VOT2G_BRANCH_PIEZO overrides the name).
piezo_branch() { echo "${VOT2G_BRANCH_PIEZO:-vot2g-piezo}"; }
# On 3.1.3 the second-generation devices reuse the first generation's build (docs/ipod1g-313.md).
build_device_313() {
    case "$1" in
        iPhone1,2) echo iPhone1,1 ;;
        iPod2,1)   echo iPod1,1 ;;
        *)         echo "$1" ;;
    esac
}

# ---------------------------------------------------------------- firmware Apple published
# One line per IPSW: SHA-1, file name, role, device, version. Roles: 3gs and 2g (the 3.1.3 build's
# source and reference), ipad (Touch Typing and the secure character sound), target (the device's own
# 3.1.3 firmware), target421 (the device's own 4.2.1 firmware), source421 (the ARMv7 4.2.1 firmware
# the 4.2.1 build translates). The same hashes are in scripts/vot2g/firmware.conf on the build
# branches; setup/test_setup.sh checks that the two agree.
SETUP_FIRMWARE="
8cb3775e62c6f72059a962bf891b4e145b965052 iPhone2,1_3.1.3_7E18_Restore.ipsw 3gs iPhone2,1 3.1.3
eab23a7f8d2a17cb71046c50fc5f67ec390a3c2b iPhone1,1_3.1.3_7E18_Restore.ipsw 2g iPhone1,1 3.1.3
172e8297af74b91971a802e6ad137c891f553099 iPad1,1_3.2_7B367_Restore.ipsw ipad iPad1,1 3.2
68b613f78581d36eab96aa5a007001dff142baa3 iPad1,1_3.2.2_7B500_Restore.ipsw ipad iPad1,1 3.2.2
f5950afca546f93e281ba3cdb08bc0cfed7f0896 iPhone1,2_3.1.3_7E18_Restore.ipsw target iPhone1,2 3.1.3
5f897990f19d2f093b35e0813d7d77806404fb1f iPod1,1_3.1.3_7E18_Restore.ipsw target iPod1,1 3.1.3
5f4f5c01eda2f811f73167e7d1f82dbeed82367b iPod2,1_3.1.3_7E18_Restore.ipsw target iPod2,1 3.1.3
d2ed58586e8ca2153f2e2ec585bba8afc5173378 iPhone1,2_4.2.1_8C148_Restore.ipsw target421 iPhone1,2 4.2.1
b9efddc7bb4350c237a8d3846af61bbfc8a2f647 iPod2,1_4.2.1_8C148_Restore.ipsw target421 iPod2,1 4.2.1
1127a042c535f7cf0be950ff8946862d5fb05b36 iPod3,1_4.2.1_8C148_Restore.ipsw source421 iPod3,1 4.2.1
2787bb9fbf18594279d05682e6fd16d2b9612a2a iPhone2,1_4.2.1_8C148a_Restore.ipsw source421 iPhone2,1 4.2.1
"

sha1_of() {
    if have sha1sum; then sha1sum "$1" | awk '{print $1}'; else shasum -a 1 "$1" | awk '{print $1}'; fi
}

# fw_identify <file>: prints "sha1 name role device version" for a known IPSW, or nothing. Under
# --dry-run the file is recognised by its name only (hashing is skipped); otherwise by its SHA-1.
fw_identify() {
    local f="$1" key col
    if [[ $SETUP_DRY_RUN == 1 ]]; then key="$(basename "$f")"; col=2; else key="$(sha1_of "$f")"; col=1; fi
    printf '%s\n' "$SETUP_FIRMWARE" | awk -v k="$key" -v c="$col" 'NF && $c == k {print; exit}'
}

# ---------------------------------------------------------------- questions
# Answers are read from standard input, so a script can feed them; a closed input with no default
# stops setup. --yes takes the default of every question that has one, except the erase question.

_read_answer() { # -> ANSWER; returns 1 at end of input
    ANSWER=""
    IFS= read -r ANSWER || [[ -n $ANSWER ]] || return 1
    ANSWER="$(printf '%s' "$ANSWER" | tr -d '\r' | sed -e 's/^ *//' -e 's/ *$//')"
    return 0
}

# ask_choice "<question>" <default number or ""> "<choice 1>" "<choice 2>" ... -> CHOICE (1-based)
ask_choice() {
    local q="$1" def="$2"; shift 2
    local n=$# i line="" tries=0
    for ((i = 1; i <= n; i++)); do line+=" $i, ${!i}."; done
    say "$q$line"
    if [[ $SETUP_ASSUME_YES == 1 && -n $def ]]; then
        CHOICE="$def"; say "Answered $def, ${!def}, because of --yes."; return 0
    fi
    while :; do
        if [[ -n $def ]]; then printf 'Type a number, or press Return for %s: ' "$def"; else printf 'Type a number from 1 to %s: ' "$n"; fi
        if ! _read_answer; then
            echo
            [[ -n $def ]] || die "no answer was given to: $q"
            CHOICE="$def"; say "No answer, so $def, ${!def}."; return 0
        fi
        [[ -z $ANSWER && -n $def ]] && ANSWER="$def"
        if [[ $ANSWER =~ ^[0-9]+$ ]] && (( 10#$ANSWER >= 1 && 10#$ANSWER <= n )); then
            CHOICE=$((10#$ANSWER)); say "You chose $CHOICE, ${!CHOICE}."; return 0
        fi
        tries=$((tries + 1)); (( tries < 5 )) || die "no valid answer was given to: $q"
        say "Please type a number from 1 to $n."
    done
}

# ask_yn "<question>" <default yes|no|""> : returns 0 for yes.
ask_yn() {
    local q="$1" def="${2:-}" tries=0
    say "$q"
    if [[ $SETUP_ASSUME_YES == 1 && -n $def ]]; then
        say "Answered $def, because of --yes."; [[ $def == yes ]]; return
    fi
    while :; do
        if [[ -n $def ]]; then printf 'Type yes or no, or press Return for %s: ' "$def"; else printf 'Type yes or no: '; fi
        if ! _read_answer; then
            echo
            [[ -n $def ]] || die "no answer was given to: $q"
            say "No answer, so $def."; [[ $def == yes ]]; return
        fi
        [[ -z $ANSWER && -n $def ]] && ANSWER="$def"
        case "$(printf '%s' "$ANSWER" | tr '[:upper:]' '[:lower:]')" in
            y|yes) say "You answered yes."; return 0 ;;
            n|no)  say "You answered no."; return 1 ;;
        esac
        tries=$((tries + 1)); (( tries < 5 )) || die "no valid answer was given to: $q"
        say "Please type yes or no."
    done
}

# ask_erase "<sentence saying what is erased>": the question for anything that erases the device.
# Never answered by --yes or a default: only the word yes, typed in full, continues. Outside --dry-run
# it must come from a terminal, so piping answers into setup can never erase a device.
ask_erase() {
    say "$1 Continue?"
    if [[ $SETUP_DRY_RUN != 1 && ! -t 0 ]]; then
        say "This question has to be answered at the keyboard, and setup is not reading from one, so nothing will be erased."
        return 1
    fi
    printf 'Type yes in full to continue, or anything else to stop: '
    _read_answer || { echo; say "No answer, so nothing will be erased."; return 1; }
    if [[ "$(printf '%s' "$ANSWER" | tr '[:upper:]' '[:lower:]')" == yes ]]; then
        say "You answered yes."; return 0
    fi
    say "You did not type yes, so nothing will be erased."
    return 1
}

# ---------------------------------------------------------------- device detection
# The same commands and parsing as Legacy iOS Kit's restore.sh, device_get_info(): "ideviceinfo -s",
# then plain "ideviceinfo" (Normal mode), else "irecovery -q" (its MODE line: Recovery, DFU, WTF),
# with ProductType, ProductVersion, BuildVersion and HardwareModel read by awk, and in Recovery/DFU
# PRODUCT and MODEL. Like Legacy iOS Kit, an S5L8900 device (MODEL m68ap) outside DFU mode is not
# told apart: the iPhone 2G, iPhone 3G and iPod touch 1st generation all report the same there, so
# the user picks it. The tools are Legacy iOS Kit's own (bin/macos or bin/linux/<arch>).
#
# For tests, VOT2G_FAKE_DEVICE=<folder> replaces the tools: <folder>/ideviceinfo.txt and
# <folder>/irecovery.txt hold canned output; a missing file means that tool found nothing.
#
# Sets DET_MODE (Normal, Recovery, DFU, none, unavailable), DET_TYPE, DET_VERS, DET_BUILD, DET_MODEL.

lik_bin_dir() { # <Legacy iOS Kit dir>
    case "$(uname -s)" in
        Darwin) echo "$1/bin/macos" ;;
        *) local a; a="$(uname -m)"; [[ $a == aarch64 ]] && a=arm64; echo "$1/bin/linux/$a" ;;
    esac
}

_idi() { # [-s]
    if [[ -n ${VOT2G_FAKE_DEVICE:-} ]]; then
        [[ -f $VOT2G_FAKE_DEVICE/ideviceinfo.txt ]] || return 1
        cat "$VOT2G_FAKE_DEVICE/ideviceinfo.txt"; return 0
    fi
    "$SETUP_IDEVICEINFO" "$@" 2>/dev/null
}
_irec() {
    if [[ -n ${VOT2G_FAKE_DEVICE:-} ]]; then
        [[ -f $VOT2G_FAKE_DEVICE/irecovery.txt ]] || return 1
        cat "$VOT2G_FAKE_DEVICE/irecovery.txt"; return 0
    fi
    "$SETUP_IRECOVERY" -q 2>/dev/null
}

detect_device() {
    DET_MODE=""; DET_TYPE=""; DET_VERS=""; DET_BUILD=""; DET_MODEL=""
    local out
    if [[ -z ${VOT2G_FAKE_DEVICE:-} ]]; then
        [[ ${VOT2G_TEST_NO_HARDWARE:-0} != 1 ]] || die "test run without VOT2G_FAKE_DEVICE: refusing to read real hardware"
        local bin; bin="$(lik_bin_dir "$SETUP_LIK_DIR")"
        SETUP_IDEVICEINFO="$bin/ideviceinfo"; SETUP_IRECOVERY="$bin/irecovery"
        [[ -x $SETUP_IDEVICEINFO ]] || SETUP_IDEVICEINFO="$(command -v ideviceinfo || true)"
        [[ -x $SETUP_IRECOVERY ]] || SETUP_IRECOVERY="$(command -v irecovery || true)"
        if [[ -z $SETUP_IDEVICEINFO || -z $SETUP_IRECOVERY ]]; then DET_MODE=unavailable; return 0; fi
    fi
    if out="$(_idi -s)" && [[ -n $out ]] || out="$(_idi)" && [[ -n $out ]]; then
        DET_MODE=Normal
        DET_TYPE="$(awk '/^ProductType/ {print $2}' <<< "$out")"
        DET_VERS="$(awk '/^ProductVersion/ {print $2}' <<< "$out")"
        DET_BUILD="$(awk '/^BuildVersion/ {print $2}' <<< "$out")"
        DET_MODEL="$(awk '/^HardwareModel/ {print $2}' <<< "$out")"
        # "ideviceinfo -s" (no pairing) can leave keys out: the iPhone 3G on 4.2.1 answers it with
        # ProductVersion but no ProductType. Fill whatever is missing from the full query, as Legacy
        # iOS Kit's device_get_info() does with its second "ideviceinfo".
        if [[ -z $DET_TYPE || -z $DET_VERS || -z $DET_BUILD || -z $DET_MODEL ]]; then
            local full; full="$(_idi)" || full=""
            [[ -n $DET_TYPE ]]  || DET_TYPE="$(awk '/^ProductType/ {print $2}' <<< "$full")"
            [[ -n $DET_VERS ]]  || DET_VERS="$(awk '/^ProductVersion/ {print $2}' <<< "$full")"
            [[ -n $DET_BUILD ]] || DET_BUILD="$(awk '/^BuildVersion/ {print $2}' <<< "$full")"
            [[ -n $DET_MODEL ]] || DET_MODEL="$(awk '/^HardwareModel/ {print $2}' <<< "$full")"
        fi
        # Still no ProductType: the hardware model names the device just as well.
        [[ -n $DET_TYPE ]] || DET_TYPE="$(model_to_type "$DET_MODEL")"
        return 0
    fi
    out="$(_irec)" || out=""
    DET_MODE="$(awk '/^MODE:/ {print $2}' <<< "$out")"
    if [[ -z $DET_MODE ]]; then DET_MODE=none; return 0; fi
    [[ $DET_MODE == WTF ]] && DET_MODE=DFU
    DET_TYPE="$(awk '/^PRODUCT/ {print $2}' <<< "$out")"
    DET_MODEL="$(awk '/^MODEL/ {print $2}' <<< "$out")"
    if [[ $DET_MODE != DFU && $DET_MODEL == m68ap ]]; then DET_TYPE=""; fi   # as device_entry_s5l8900
    return 0
}

# ---------------------------------------------------------------- SSH over USB
# Whether the device answers on SSH: iproxy (Legacy iOS Kit's, as its device_iproxy() runs it)
# forwards a local port to the device's port 22, and an OpenSSH server greets with "SSH-". No login
# is attempted. VOT2G_FAKE_SSH=yes|no replaces the check for tests.
SETUP_IPROXY_PID=""
ssh_reachable() { # <port>
    local port="$1" banner=""
    if [[ -n ${VOT2G_FAKE_SSH:-} ]]; then [[ $VOT2G_FAKE_SSH == yes ]]; return; fi
    [[ ${VOT2G_TEST_NO_HARDWARE:-0} != 1 ]] || die "test run without VOT2G_FAKE_SSH: refusing to start iproxy"
    if [[ -z $SETUP_IPROXY_PID ]]; then
        local ip; ip="$(lik_bin_dir "$SETUP_LIK_DIR")/iproxy"
        [[ -x $ip ]] || ip="$(command -v iproxy || true)"
        [[ -n $ip ]] || return 1
        "$ip" "$port" 22 -s 127.0.0.1 > /dev/null 2>&1 &
        SETUP_IPROXY_PID=$!
        sleep 2
    fi
    { exec 3<>"/dev/tcp/127.0.0.1/$port"; } 2>/dev/null || return 1
    IFS= read -r -t 8 banner <&3 || true
    exec 3<&- 3>&-
    [[ $banner == SSH-* ]]
}
# stop_iproxy: stops the iproxy ssh_reachable started, and waits for it, so that it is gone and bash
# reaps it here, with its notice ("<pid> Terminated: 15 ...") discarded, not printed at a later command.
# One that ignores TERM for 3 seconds is killed.
stop_iproxy() {
    local pid="$SETUP_IPROXY_PID" i
    SETUP_IPROXY_PID=""
    [[ -n $pid ]] || return 0
    {
        kill "$pid"
        for ((i = 0; i < 30; i++)); do kill -0 "$pid" || break; sleep 0.1; done
        kill -9 "$pid"
        wait "$pid"
    } 2>/dev/null
    return 0
}

# ---------------------------------------------------------------- the verified builds (step 7)
# When a branch's bootstrap has passed with every check, setup keeps a record of it in that branch's
# worktree, in build/setup-verified/ (git ignores build/, so the records stay on this computer), so that
# a later run (after an install that failed, say) need not build and check everything again. Every
# check means not --quick, --skip-decompile, --testing-off or a dry run: the decompilation, and on 4.2.1 verify_421.py
# with the differential emulation test (Unicorn); the 3.1.3 bootstrap has no emulator test. A record
# holds the branch and its commit, the device, version, bootstrap and its arguments (--yes left out: it
# only answers questions), the firmware by SHA-1, the payload and its SHA-1, when it was recorded, and
# on 4.2.1 the SHA-1 of every translated binary (build/armv6_421/bin) and when and at which commit the
# emulator test passed with them. One file per verified state, <answers>-<commit>-<payload>.json, where
# <answers> is a hash of the device, version, bootstrap, its arguments and the firmware; every
# known-good record is kept, for every device and set of answers built in that worktree. Values are
# JSON strings, one per line, compared as written (escaped). setup.sh chooses from the records made
# with the same answers:
#   full   none yet (the first build with these answers checks everything), local changes in the
#          worktree, or --rebuild: the bootstrap as it always ran;
#   reuse  one has the worktree's commit and the payload's SHA-1, and Legacy iOS Kit still has the VOT2G
#          hooks: the bootstrap does not run at all;
#   soft   otherwise (git pull moved the branch, or another build replaced the payload), on 4.2.1 with a
#          bootstrap that has --quick and --reuse-build: it runs with --quick (the build and the static
#          checks); when the translated binaries then match no set that passed the emulator test with
#          these answers, it runs again with --reuse-build and without --quick, so the emulator test runs
#          on them. --reuse-build is left out of the first run when the translator or its build scripts
#          (SETUP_421_INPUTS) changed since the newest record. Without that split (3.1.3), a full run.
# A run without every check writes no record; a run that fails removes the records of this commit with
# these answers (the others still vouch for their own binaries and payloads).
SETUP_RECORDS=build/setup-verified

# ---------------------------------------------------------------- what VOT2G installed (cleanup.sh)
# The build branches' scripts/vot2g/deps.sh writes down, in vot2g/ in the clone's git folder, the packages
# that were installed before it installed anything (baseline.txt, written once) and what it installed
# since (installed.txt, appended to); scripts/vot2g/install_record.sh on those branches describes both.
# Setup adds the folders it makes itself (the worktrees, Legacy iOS Kit, firmware/) to installed.txt as
# "path" lines, and cleanup.sh reads both files.
setup_record_dir() { # -> the record folder of the clone REPO
    local g
    g="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null)" || return 1
    [[ $g == /* ]] || g="$REPO/$g"
    echo "$(cd "$g" && pwd -P)/vot2g"
}
setup_record_path() { # <path>: one "path" line, once, unless this is a dry run
    [[ $SETUP_DRY_RUN == 1 ]] && return 0
    local d f p="$1"
    d="$(setup_record_dir)" || return 0
    f="$d/installed.txt"
    [[ -f $f ]] && awk -F'\t' -v p="$p" '$2 == "path" && $3 == p {found = 1} END {exit !found}' "$f" && return 0
    mkdir -p "$d" 2>/dev/null && printf '%s\tpath\t%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$p" >> "$f"
}
SETUP_421_BIN=build/armv6_421/bin
SETUP_421_INPUTS="scripts/armv6_421 scripts/tool_paths.sh"

verify_results() { # <worktree> static|emulator: verify_421.py's result lines from the last bootstrap's log
    local log="$1/build/bootstrap/verify_421.log"
    [[ -f $log ]] || return 0
    if [[ $2 == static ]]; then grep '^RESULT ' "$log" | grep -v '^RESULT difftest' | paste -sd ';' - | sed 's/;/; /g'
    else grep -E '^ *difftest total:|^RESULT difftest' "$log" | sed 's/^ *//' | paste -sd ';' - | sed 's/;/; /g'; fi
}
tool_versions() { # <worktree>: the tools a build depends on, for spotting builds that differ by tool
    local w="$1" os py cl ld gh
    if [[ $(uname -s) == Darwin ]]; then os="macOS $(sw_vers -productVersion 2>/dev/null) ($(uname -m))"; else os="$(uname -sr) ($(uname -m))"; fi
    py="$( { [[ -x $w/.venv-armv6/bin/python ]] && "$w/.venv-armv6/bin/python" --version || python3 --version; } 2>&1 | head -1)"
    cl="$(clang --version 2>/dev/null | head -1)"
    ld="$(ld -v 2>&1 | head -1)"
    gh="$(sed -n 's/^GHIDRA_VERSION=//p' "$w/scripts/vot2g/deps.sh" 2>/dev/null | head -1)"
    printf '%s' "os=$os; python=$py; clang=${cl:-none}; ld=${ld:-none}; ldid=$(command -v ldid > /dev/null && echo present || echo none); ghidra=${gh:-unknown} (pinned)"
}
sha1_str() { # <text>: its SHA-1
    if have sha1sum; then printf '%s' "$1" | sha1sum | awk '{print $1}'; else printf '%s' "$1" | shasum -a 1 | awk '{print $1}'; fi
}
boot_partial_flag() { # <bootstrap args...>: prints the first option that leaves a check out
    local a
    for a in "$@"; do case "$a" in --testing-off|--quick|--skip-decompile|--dry-run) echo "$a"; return 0 ;; esac; done
    return 1
}
# boot_args_key <bootstrap args...>: one line, --yes and --testing-off left out (--yes only answers
# questions; --testing-off changes no byte of the payload, and a build made with it is never recorded,
# so a record made with every check is found, and reused, with the same answers either way).
boot_args_key() {
    local a out=""
    for a in "$@"; do [[ $a == --yes || $a == -y || $a == --testing-off ]] || out+="$(printf '%q' "$a") "; done
    printf '%s' "${out% }"
}
json_esc() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }
record_field() { # <record> <key>: its value as written (escaped)
    sed -n "s/^  \"$2\": \"\\(.*\\)\",\\{0,1\\}\$/\\1/p" "$1" 2>/dev/null | head -1
}
record_binaries() { # <record>: "<sha1> <path>" for each translated binary it lists, sorted
    sed -n '/^  "binaries": {/,/^  }/s/^    "\(.*\)": "\([0-9a-f]*\)",\{0,1\}$/\2 \1/p' "$1" 2>/dev/null | LC_ALL=C sort
}
binaries_list() { # <worktree>: "<sha1> <path>" for every file under build/armv6_421/bin, sorted
    local d="$1/$SETUP_421_BIN" f
    [[ -d $d ]] || return 0
    (cd "$d" && find . -type f | sed 's|^\./||' | while IFS= read -r f; do printf '%s %s\n' "$(sha1_of "$f")" "$f"; done) | LC_ALL=C sort
}
binaries_changed() { # <list a> <list b>: how many paths are new, gone or different
    comm -3 <(printf '%s\n' "$1" | grep . | LC_ALL=C sort) <(printf '%s\n' "$2" | grep . | LC_ALL=C sort) \
        | sed -e 's/^[[:space:]]*//' | cut -d' ' -f2- | LC_ALL=C sort -u | grep -c .
}
lik_has_hooks() { grep -q 'VOT2G-HOOK' "$1/restore.sh" 2>/dev/null && [[ -s $1/scripts/vot2g/restore_hooks.sh ]]; }
worktree_clean() { git -C "$1" rev-parse HEAD > /dev/null 2>&1 && [[ -z "$(git -C "$1" status --porcelain --untracked-files=no 2>/dev/null)" ]]; }
# write_record <file> <with binaries 0|1> <binaries list> <key=value...>
write_record() {
    local f="$1" withbins="$2" bins="$3" kv sep="" sha p; shift 3
    mkdir -p "$(dirname "$f")" || return 1
    {
        printf '{'
        for kv in "$@"; do printf '%s\n  "%s": "%s"' "$sep" "${kv%%=*}" "$(json_esc "${kv#*=}")"; sep=","; done
        if [[ $withbins == 1 ]]; then
            printf '%s\n  "binaries": {' "$sep"; sep=""
            while read -r sha p; do
                [[ -n $sha ]] || continue
                printf '%s\n    "%s": "%s"' "$sep" "$(json_esc "$p")" "$sha"; sep=","
            done <<< "$bins"
            printf '\n  }'
        fi
        printf '\n}\n'
    } > "$f.tmp" && mv -f "$f.tmp" "$f"
}
# fw_key <device> <needed roles> <given "role=sha1" words>: the firmware this build uses, by SHA-1:
# the files given for a role, else the ones the bootstrap downloads for it (SHA-1 checked there).
fw_key() {
    local dev="$1" need="$2" given="$3" r shas out=""
    for r in $need; do
        shas="$(tr ' ' '\n' <<< "$given" | sed -n "s/^$r=//p" | LC_ALL=C sort -u | paste -sd, -)"
        [[ -n $shas ]] || shas="$(awk -v r="$r" -v d="$dev" 'NF && $3 == r && ((r != "target" && r != "target421") || $4 == d) {print $1}' \
            <<< "$SETUP_FIRMWARE" | LC_ALL=C sort -u | paste -sd, -)"
        out+="$r=$shas "
    done
    printf '%s' "${out% }"
}

# ---------------------------------------------------------------- the custom IPSW (--install ipsw)
# Legacy iOS Kit (restore.sh, ipsw_custom_set) names a custom IPSW
# <device>_<version>_<build>_Custom<letters>, in its own folder: A when activation records are
# stitched in, B a dumped baseband, D dead baseband, G gas gauge patch, H hacktivation, J the jailbreak,
# L custom logos, O old-bootrom iPod touch 2G, P powdersn0w, T tethered, V verbose boot; then
# "-<ECID>" when activation records or a dumped baseband are in it. The VOT2G hook
# (vot2g_hook_custom_name) adds "-VOT2G-<first 8 hex of the payload tar's SHA-1>" before that ECID.

# custom_ipsw_glob <device> <version> <sha8>: the names Legacy iOS Kit gives this payload's IPSW.
custom_ipsw_glob() { echo "${1}_${2}_$(os_build "$2")_Custom*-VOT2G-${3}*.ipsw"; }

# find_custom_ipsw <Legacy iOS Kit dir> <device> <version> <payload tar>: the newest such IPSW, or nothing.
find_custom_ipsw() {
    local sha8 f newest=""
    sha8="$(sha1_of "$4" | cut -c 1-8)"
    for f in "$1"/$(custom_ipsw_glob "$2" "$3" "$sha8"); do
        [[ -f $f ]] || continue
        if [[ -z $newest || $f -nt $newest ]]; then newest="$f"; fi
    done
    [[ -n $newest ]] && echo "$newest"
    return 0
}

# describe_custom_ipsw <file> <device> <version>: what the IPSW is for, from its name, in plain sentences.
describe_custom_ipsw() {
    local f="$1" name letters ecid mib
    name="$(basename "$f" .ipsw)"; letters="${name#*_Custom}"; letters="${letters%%-VOT2G-*}"
    ecid="${name#*-VOT2G-}"; ecid="${ecid#????????}"; ecid="${ecid#-}"
    mib=$(( ($(wc -c < "$f" | tr -d ' ') + 1048575) / 1048576 ))
    say "The custom IPSW is ready: $f ($mib MiB)."
    say "It is for the $(dev_name "$2") on iOS $3 only: any $(dev_name "$2") can be restored from it, but not another model or iOS version."
    case "$letters" in
        *A*) say "It contains the activation records of one device${ecid:+ (ECID $ecid)}, so use it for that device only." ;;
        *B*) say "It contains the baseband of one device${ecid:+ (ECID $ecid)}, so use it for that device only." ;;
        *) say "It contains no activation records or baseband of any one device, so it is not tied to one device." ;;
    esac
    case "$letters" in *H*) say "It hacktivates the device when it is restored, because the Hacktivate option was on." ;; esac
    return 0
}

# ---------------------------------------------------------------- logging in over SSH
# The device's root password: asked once, kept in this shell's memory (VOT2G_SSH_PASSWORD) for the rest
# of the run and handed to Legacy iOS Kit's sshpass in its environment (SSHPASS), never written to a file,
# a log or the screen. A restore gives the device a new SSH host key, so the key is neither checked nor kept.
SETUP_SSH_OPTS=(-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa
    -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=15)
SETUP_SSH_OK=0   # 1 once the device took the password in this run
# For tests, VOT2G_TEST_TTY=1 treats the input as a keyboard for the password question (only that one).
at_keyboard() { [[ -t 0 || ${VOT2G_TEST_TTY:-0} == 1 ]]; }
# flush_typeahead: throws away keys typed at the terminal before a question (while setup waited for the
# device, say), so they cannot run into the answer. A real terminal only.
flush_typeahead() {
    [[ -t 0 ]] || return 0
    local saved
    saved="$(stty -g 2>/dev/null)" || return 0
    stty -icanon min 0 time 0 2>/dev/null && dd bs=4096 count=64 of=/dev/null 2>/dev/null
    stty "$saved" 2>/dev/null
    return 0
}
# ssh_password: into VOT2G_SSH_PASSWORD, that variable if set, else asked (hidden) at a terminal without
# --yes, else alpine, the default.
ssh_password() {
    [[ -n ${VOT2G_SSH_PASSWORD:-} ]] && return 0
    if at_keyboard && [[ $SETUP_ASSUME_YES != 1 ]]; then
        flush_typeahead
        printf 'Type the root password of the device for SSH, or press Return for alpine, the default: '
        IFS= read -r -s VOT2G_SSH_PASSWORD; echo
        VOT2G_SSH_PASSWORD="${VOT2G_SSH_PASSWORD%$'\r'}"
    fi
    [[ -n ${VOT2G_SSH_PASSWORD:-} ]] || VOT2G_SSH_PASSWORD=alpine
}
setup_sshpass() { # Legacy iOS Kit's sshpass, else one on the PATH, or nothing
    local sp; sp="$(lik_bin_dir "$SETUP_LIK_DIR")/sshpass"
    [[ -x $sp ]] || sp="$(command -v sshpass || true)"
    [[ -n $sp ]] && echo "$sp"
    return 0
}
# ssh_login <port> <device name>: makes sure the device takes the root password before a step that logs
# in: one login that runs nothing, through sshpass, its messages kept off the screen. When the password is
# refused (sshpass exit status 5), setup says so and, at the keyboard, asks again, three tries in all,
# instead of ending the step; the password that worked is kept, so the steps after it do not ask again.
# Returns 0 when the device took it, 5 when it refused it every time (or there was no one to ask again;
# the caller then says the password was refused),
# and any other status as sshpass or ssh gave it: that is not about the password, and the step's own login
# then says what went wrong.
ssh_login() {
    local port="$1" name="$2" sp try rc
    (( SETUP_SSH_OK )) && return 0
    ssh_password
    [[ $SETUP_DRY_RUN == 1 ]] && return 0
    sp="$(setup_sshpass)"
    [[ -n $sp ]] || return 1
    for try in 1 2 3; do
        ssh_password
        SSHPASS="$VOT2G_SSH_PASSWORD" "$sp" -e ssh "${SETUP_SSH_OPTS[@]}" -p "$port" root@127.0.0.1 true < /dev/null > /dev/null 2>&1
        rc=$?
        (( rc == 0 )) && { SETUP_SSH_OK=1; return 0; }
        (( rc == 5 )) || return "$rc"
        at_keyboard && [[ $SETUP_ASSUME_YES != 1 ]] || return 5   # no one to ask again; the caller says so
        VOT2G_SSH_PASSWORD=""
        (( try < 3 )) && say "The $name refused that password. Please type it again; this is try $((try + 1)) of 3."
    done
    return 5
}

# ---------------------------------------------------------------- after a restore: the first-boot settings and the languages
# The phone's own first-boot job (VOT2G's launch daemon, built in when --triple-click or --voiceover-on
# is yes) applies the first-boot settings at its first start. After a restore, setup checks that once
# more over SSH with "vot2g-firstboot --now": it sets only what is not set yet (never --force), prints
# what it did, and exits 0 when done, 1 on a failure, 2 for a bad argument (127: the shell found no such
# file). The job's status comes back as a last line "VOT2G_FB_RC=<status>" that the device's shell prints
# after it, because the status of the login itself would not tell them apart: sshpass exits 1 to 6 for
# its own reasons (5: the password was refused) and ssh 255.
# A two-stage restore (setup.sh, "the payload in the custom IPSW") then adds the other languages, with
# the branch's live_install.sh, as an install on top.
SETUP_FIRSTBOOT=/System/Library/VOT2G/vot2g-firstboot

# firstboot_after_restore <device> <port> <first-boot options...>: after_restore without languages.
firstboot_after_restore() {
    local dev="$1" port="$2"; shift 2
    after_restore "$dev" "$port" "" "" "" "$@"
}
# after_restore <device> <port> <version> <languages tar or ""> <live_install.sh> [first-boot options...]:
# wait up to five minutes (30 checks, VOT2G_RECHECK_SLEEP seconds apart, default 10) for the device in
# normal mode with SSH answering, then run the first-boot job at once as root and print its report, then
# install the languages. Never stops setup: when the device does not answer, or a step fails, it says so
# and prints the command that does it by hand.
after_restore() {
    local dev="$1" port="$2" os="$3" lang="$4" live="$5"; shift 5
    local name bin i reached=0 what="" a fbpart="" langpart="" later=""
    name="$(dev_name "$dev")"; bin="$(lik_bin_dir "$SETUP_LIK_DIR")"
    for a in "$@"; do
        case "$a" in
            --triple-click) what+="${what:+ and }Triple-click Home set to VoiceOver" ;;
            --voiceover-on) what+="${what:+ and }VoiceOver on" ;;
        esac
    done
    (( $# )) && fbpart="makes sure of $what with VOT2G's first-boot job, which changes only what is not set yet"
    if [[ -n $lang ]]; then
        langpart="adds the other languages over SSH"
        later="$(languages_command "$dev" "$os" "$lang")"
    fi
    say "After the restore, setup waits up to five minutes for the $name to start and answer over SSH, then $fbpart${fbpart:+${langpart:+, and then }}$langpart."
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        (( $# )) && note "[dry-run] wait up to five minutes for the $name to answer over SSH, then: $bin/sshpass -e ssh -p $port ${SETUP_SSH_OPTS[*]} root@127.0.0.1 $SETUP_FIRSTBOOT --now $*"
        [[ -n $lang ]] && note "[dry-run] then: $bin/sshpass -e bash $live --tar $lang --device $dev --os $os --port $port --respring"
        return 0
    fi
    for ((i = 1; i <= 30; i++)); do
        sleep "${VOT2G_RECHECK_SLEEP:-10}"
        detect_device
        if [[ $DET_MODE == Normal && $DET_TYPE == "$dev" ]] && ssh_reachable "$port"; then reached=1; break; fi
        stop_iproxy
        if (( i % 6 == 0 && i < 30 )); then say "Still waiting for the $name, $((i / 6)) of five minutes."; fi
    done
    if (( ! reached )); then
        if (( $# )); then
            say "The $name did not answer over SSH within five minutes, so setup could not check the first-boot settings. The $name's own first-boot job applies them when it starts."
            firstboot_by_hand "$bin" "$port" "ssh -p $port ${SETUP_SSH_OPTS[*]} root@127.0.0.1 $SETUP_FIRSTBOOT --now $*"
        fi
        [[ -n $lang ]] && languages_later "$name" "$later" "it did not answer over SSH within five minutes"
        return 0
    fi
    (( $# )) && firstboot_job "$dev" "$port" "$@"
    if [[ -n $lang ]]; then
        if install_languages "$lang" "$live" "$dev" "$os" "$port"; then
            say "The other languages are on the $name now, as a one-stage restore would have put them there. Choose one in Settings, General, International."
        else
            languages_later "$name" "$later" "adding them did not work (see above)"
        fi
    fi
    stop_iproxy
    return 0
}
# firstboot_job <device> <port> <first-boot options...>: the device answers over SSH; log in and run the job.
firstboot_job() {
    local dev="$1" port="$2"; shift 2
    local name cmd manual bin sp out rc jobrc
    name="$(dev_name "$dev")"; cmd="$SETUP_FIRSTBOOT --now $*"; bin="$(lik_bin_dir "$SETUP_LIK_DIR")"
    manual="ssh -p $port ${SETUP_SSH_OPTS[*]} root@127.0.0.1 $cmd"
    sp="$(setup_sshpass)"
    if [[ -z $sp ]]; then
        say "Legacy iOS Kit's sshpass was not found, so setup cannot log in to the $name."
        firstboot_by_hand "$bin" "$port" "$manual"
        return 0
    fi
    ssh_login "$port" "$name"; rc=$?
    if (( rc == 5 )); then
        say "The $name refused the root password, so setup could not log in to run the first-boot job (sshpass exit status 5). The password is alpine unless it was changed on the $name; run setup with VOT2G_SSH_PASSWORD=<the password>, or type it when asked."
        firstboot_by_hand "$bin" "$port" "$manual"
        return 0
    fi
    say "The $name answers over SSH. Running the first-boot job on it."
    out="$(SSHPASS="$VOT2G_SSH_PASSWORD" "$sp" -e ssh "${SETUP_SSH_OPTS[@]}" -p "$port" root@127.0.0.1 "$cmd; echo VOT2G_FB_RC=\$?" 2>&1)"; rc=$?
    stop_iproxy
    jobrc="$(sed -n 's/^VOT2G_FB_RC=\([0-9][0-9]*\)[[:space:]]*$/\1/p' <<< "$out" | tail -1)"
    out="$(grep -v '^VOT2G_FB_RC=' <<< "$out")"
    [[ -n $out ]] && printf '%s\n' "$out" | sed 's/^/    /'
    if [[ -n $jobrc ]]; then
        case "$jobrc" in
            0) say "The first-boot settings are applied; what the job did is printed above." ;;
            1) say "The first-boot job reported a failure (exit status 1); the $name's own job tries again at its next start." ;;
            2) say "The first-boot job did not accept its options (exit status 2)." ;;
            126|127) say "The $name has no $SETUP_FIRSTBOOT, so VOT2G's first-boot job is not on it; check that the restore added VOT2G." ;;
            *) say "The first-boot job ended with exit status $jobrc." ;;
        esac
        [[ $jobrc == 0 ]] || firstboot_by_hand "$bin" "$port" "$manual"
        return 0
    fi
    # No status line: the job did not run, or did not finish, and rc is sshpass's or ssh's.
    case "$rc" in
        5) say "The $name refused the root password, so setup could not log in to run the first-boot job (sshpass exit status 5). The password is alpine unless it was changed on the $name; run setup with VOT2G_SSH_PASSWORD=<the password>, or type it when asked." ;;
        255) say "ssh could not connect to the $name or log in (exit status 255); its message, if any, is above." ;;
        6) say "ssh did not accept the $name's SSH host key, so setup could not log in (sshpass exit status 6)." ;;
        4) say "ssh answered in a way sshpass did not recognise, so setup could not log in to the $name (sshpass exit status 4)." ;;
        3) say "sshpass, which types the password for ssh, failed while logging in to the $name (sshpass exit status 3)." ;;
        1|2) say "sshpass, which types the password for ssh, did not accept how setup called it (sshpass exit status $rc), so it did not log in to the $name." ;;
        *) say "The SSH session with the $name ended (exit status $rc) before the first-boot job reported how it went." ;;
    esac
    firstboot_by_hand "$bin" "$port" "$manual"
    return 0
}
firstboot_by_hand() { # <Legacy iOS Kit bin dir> <port> <ssh command>
    say "To apply the first-boot settings by hand, with the device started and connected, run $1/iproxy $2 22 in one terminal, then in another: $3"
    say "The root password is alpine unless you changed it. Setup goes on; nothing else depends on this."
}
# install_languages <languages tar> <live_install.sh> <device> <version> <port>: the second stage of a
# two-stage restore, and ./setup.sh --add-languages: the languages on top, over SSH, with the branch's
# live_install.sh (its checks of the model, version and room, its backup, the unpacking, a respring), with
# the password that worked. The languages replace nothing the restore put there. Returns its status.
install_languages() {
    local tar="$1" live="$2" dev="$3" os="$4" port="$5" name sp rc
    name="$(dev_name "$dev")"; sp="$(setup_sshpass)"
    if [[ -z $sp ]]; then say "Legacy iOS Kit's sshpass was not found, so setup cannot log in to the $name."; return 1; fi
    ssh_login "$port" "$name"; rc=$?
    if (( rc == 5 )); then say "The $name refused the root password, so setup could not log in to add the languages."; return 5; fi
    ssh_reachable "$port" > /dev/null || true   # keeps iproxy running for the install
    say "Adding the other languages to the $name over SSH, on top of the restore."
    VOT2G_SSH_WRAP="$sp -e" SSHPASS="$VOT2G_SSH_PASSWORD" VOT2G_LIK_DIR="$SETUP_LIK_DIR" \
        bash "$live" --tar "$tar" --device "$dev" --os "$os" --port "$port" --respring
}
# languages_later <device name> <command> <why>: the second stage did not happen; the device works in English.
languages_later() {
    say "The $1 works in English, but setup could not add the other languages, because $3. To add them later, with the $1 started and connected, run: $2"
}
# languages_command <device> <version> <languages tar>: the one command that adds them later.
languages_command() {
    printf '%s --device %s --os %s --add-languages %s' "$(shell_word "${SETUP_HOME:-.}/setup.sh")" "$1" "$2" "$(shell_word "$3")"
}
shell_word() { if [[ $1 =~ ^[A-Za-z0-9_./,:=@+-]+$ ]]; then printf '%s' "$1"; else printf '%q' "$1"; fi; }
