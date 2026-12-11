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
stop_iproxy() { [[ -n $SETUP_IPROXY_PID ]] && kill "$SETUP_IPROXY_PID" 2>/dev/null; SETUP_IPROXY_PID=""; return 0; }
