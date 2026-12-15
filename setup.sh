#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G setup: the one command to run after cloning VOT2G. It works out which device and iOS version
# to build VoiceOver for, checks out the branch that builds it into its own git worktree, gets the
# firmware, runs that branch's bootstrap, and then offers to install the result.
#
#   ./setup.sh [options] [-- options for the branch's own bootstrap]
#
# Every question is a numbered list or a yes or no question, one sentence, read back after you
# answer. Every question also has an option, so setup can run without anyone at the keyboard:
#
#   --device MODEL         iPhone1,1 (iPhone 2G), iPhone1,2 (iPhone 3G), iPod1,1 (iPod touch 1st
#                          generation) or iPod2,1 (iPod touch 2nd generation)
#   --os VERSION           3.1.3 or 4.2.1 (4.2.1 only for the iPhone 3G and iPod touch 2nd generation)
#   --voiceover 3.1.3|3.2  3.1.3 builds: VoiceOver as it was in 3.1.3 (the default), or with the iPhone
#                          OS 3.2 enhancements (Touch Typing and the secure character sound), which
#                          downloads the iPad's iPhone OS 3.2 IPSW to build them
#   --direct-touch-typing yes|no   3.1.3 builds: every key types as soon as you lift your finger (default no)
#   --braille-screen-input yes|no  3.1.3 builds: typing braille on the screen (default no). Builds from
#                          vot2g-piezo for the iPod touch 1st generation, or BSI-Legacy otherwise
#   --piezo-earcons yes|no         iPod touch 1st generation on 3.1.3: play VoiceOver earcons through
#                          the internal piezo buzzer (default no), built from vot2g-piezo
#   --zoom yes|no          3.1.3 builds: Zoom, which magnifies the screen (default no; EXPERIMENTAL, not
#                          yet tried on a device). Offered when the build branch's bootstrap has --zoom
#   --voice-control yes|no 3.1.3 and 4.2.1 builds: Voice Control, which plays music, or on an iPhone calls
#                          someone, by speaking while you hold the Home button (default no; EXPERIMENTAL,
#                          not yet tried on a device). Offered when the build branch's bootstrap has
#                          --voice-control, never for the iPod touch 1st generation, which has no
#                          microphone; the iPod touch 2nd generation needs a headset with a microphone
#   --triple-click yes|no  Triple-click Home set to toggle VoiceOver from the first boot (default no)
#   --voiceover-on yes|no  VoiceOver already running at the first boot (default no). Both are offered
#                          when the build branch's bootstrap has them, on 3.1.3 and 4.2.1. The device
#                          applies them itself at its first start; after a restore, setup also waits
#                          up to five minutes for it to answer over SSH and applies them once more
#   --firmwarePath FILE    use this IPSW instead of downloading it; give it once per file. Each file
#                          is recognised by its SHA-1, so any of the IPSWs the build needs can be given
#   --install WHAT         after the build: on-top (keeps apps and data; backs up what it replaces),
#                          stash (on-top with --stash, below), jailbreak (Legacy iOS Kit's jailbreak,
#                          then on-top), restore (erases the device; always asks, even with --yes),
#                          ipsw (only builds the custom IPSW with VOT2G in it, to restore this or other
#                          devices of the same model and version from later; needs no device
#                          connected), or none. With languages besides English (every language is the
#                          default), restore and ipsw have two stages: the custom IPSW gets the English
#                          payload, with every binary, launchd job and option chosen, and after a
#                          restore setup adds the other languages over SSH once the device answers;
#                          for an IPSW, or when that does not work, it prints the one command that adds
#                          them later (--add-languages). Before Legacy iOS Kit puts the device into
#                          recovery or DFU mode, setup works out whether the payload that goes into the
#                          IPSW fits the root filesystem's first grow, and stops if it does not
#   --add-languages FILE   with --device and --os: only add the other languages of a two-stage restore
#                          (FILE is the vot2g-languages-<hash>.tar setup named) to the device, started,
#                          connected and answering over SSH. Nothing is built or asked about features
#   --stash                install on top with live_install.sh's EXPERIMENTAL --stash, which keeps most
#                          of VOT2G on the data partition, for a system partition too full for an
#                          ordinary install on top. Without it, when the device answers over SSH,
#                          setup asks live_install.sh --check-space whether each install fits and
#                          offers the stash install too: when the ordinary install fits, as a question
#                          whose default is no; when only the stash install fits, in its place, and
#                          then its default is yes. Tried so far on one iPod touch 2nd generation on 4.2.1
#   --rebuild              run the branch's bootstrap in full, with every check, even when setup has
#                          a verified build it could reuse. After a bootstrap passes with every check
#                          (not --quick or --skip-decompile), setup records it in the branch's
#                          worktree (build/setup-verified/, one record per verified state, all kept); a
#                          later run with the same answers, on the same commit, with the payload
#                          unchanged, skips the bootstrap and goes on to the install. On 4.2.1, when git
#                          pull moved the branch, it builds again with the static checks only, and runs
#                          the emulator test as well only when the translated binaries match no set
#                          that passed it. docs/setup.md, step 7, has the details
#   --testing-off          build without any of the checks: the branch's bootstrap gets --testing-off,
#                          which leaves out the decompilation the checks need (the slow part on 3.1.3),
#                          the parity and static checks, the Zoom and Voice Control checks and the
#                          emulation tests, and keeps everything the build itself needs, so the payload
#                          is the same. The checks are what stop a broken build from going onto a device,
#                          so setup says so once at the start, and never records such a build as verified
#                          or offers to share it. A build already verified with the same answers is still
#                          reused
#   --upload-records       after a run that recorded a new verified build, run setup/upload_records.py
#                          for it without asking first (it still shows what it would send and asks before
#                          sending, unless --yes is given too). Without it, setup asks at the end of such
#                          a run whether to share the build's hashes (default no), except with --yes or
#                          --dry-run; a record that was shared is not offered again
#   --yes                  take the default answer to every question, except the erase question
#   --dry-run              print every action instead of doing it
#   --no-detect            do not look for a connected device
#   --worktrees DIR        where the build branches are checked out (default: worktrees/ in this clone)
#   --lik-dir DIR          the Legacy iOS Kit checkout to use (default: Legacy-iOS-Kit/ in this clone)
#   --port N               local port for SSH to the device over USB (default 2222)
#   -h, --help
#
# What setup and the build branches install on this computer is written down in the clone's git folder
# (.git/vot2g), and ./cleanup.sh takes it away again (docs/setup.md, "What setup installs, and taking it all away again").
#
# Every optional addition defaults to no: a run that takes every default builds VoiceOver as it was.
# Each build branch gets its own worktree (worktrees/313, worktrees/421, worktrees/BSI-Legacy,
# worktrees/vot2g-piezo), and the IPSWs are kept once for all of them in firmware/ in this clone, so
# several devices can be set up from one clone, one after the other.
#
# Logging in over SSH (the install on top, the checks after a restore, the languages): setup asks for
# the device's root password once, hidden (Return means alpine, the jailbreak's default), and keeps the one
# the device took in memory for the rest of the run, never on disk; a refused password is asked again, three
# tries in all. VOT2G_SSH_PASSWORD=<password> gives it without the question.
#
# For tests: VOT2G_FAKE_DEVICE=<folder with ideviceinfo.txt and/or irecovery.txt> replaces device
# detection, VOT2G_FAKE_SSH=yes|no replaces the SSH check (setup/test_setup.sh uses both).
set -uo pipefail
SETUP_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f $SETUP_HOME/setup/lib.sh ]] || { echo "STOPPED: setup/lib.sh is missing next to setup.sh; this copy of VOT2G is incomplete." >&2; exit 1; }
# shellcheck source=setup/lib.sh
source "$SETUP_HOME/setup/lib.sh"

DEVICE=""; OS=""; VOICEOVER=""; DTT=""; BSI=""; PIEZO=""; ZOOM=""; VC=""; TRIPLE=""; VOON=""; INSTALL=""; NO_DETECT=0; PORT="${VOT2G_PHONE_PORT:-2222}"; STASH=0; REBUILD=0; UPLOAD=0; TESTING_OFF=0
WORKTREES=""; SETUP_LIK_DIR=""; FW_PATHS=(); PASS=(); ADD_LANG=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --device) DEVICE="${2:-}"; shift 2 ;;
        --os) OS="${2:-}"; shift 2 ;;
        --voiceover) VOICEOVER="${2:-}"; shift 2 ;;
        --direct-touch-typing) DTT="${2:-}"; shift 2 ;;
        --braille-screen-input) BSI="${2:-}"; shift 2 ;;
        --piezo-earcons) PIEZO="${2:-}"; shift 2 ;;
        --zoom) ZOOM="${2:-}"; shift 2 ;;
        --voice-control) VC="${2:-}"; shift 2 ;;
        --triple-click) TRIPLE="${2:-}"; shift 2 ;;
        --voiceover-on) VOON="${2:-}"; shift 2 ;;
        --firmwarePath|--firmware-path) FW_PATHS+=("${2:-}"); shift 2 ;;
        --install) INSTALL="${2:-}"; shift 2 ;;
        --add-languages) ADD_LANG="${2:-}"; shift 2 ;;
        --stash) STASH=1; shift ;;
        --rebuild) REBUILD=1; shift ;;
        --upload-records) UPLOAD=1; shift ;;
        --testing-off) TESTING_OFF=1; shift ;;
        --yes|-y) SETUP_ASSUME_YES=1; shift ;;
        --dry-run) SETUP_DRY_RUN=1; shift ;;
        --no-detect) NO_DETECT=1; shift ;;
        --worktrees) WORKTREES="${2:-}"; shift 2 ;;
        --lik-dir) SETUP_LIK_DIR="${2:-}"; shift 2 ;;
        --port) PORT="${2:-}"; shift 2 ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        --) shift; PASS=("$@"); break ;;
        *) die "unknown option $1 (./setup.sh --help lists them)" ;;
    esac
done
if [[ -n $DEVICE ]]; then is_vot2g_device "$DEVICE" || die "--device takes iPhone1,1, iPhone1,2, iPod1,1 or iPod2,1, not $DEVICE"; fi
case "$OS" in ""|3.1.3|4.2.1) ;; *) die "--os takes 3.1.3 or 4.2.1, not $OS" ;; esac
case "$VOICEOVER" in ""|3.1.3|3.2) ;; *) die "--voiceover takes 3.1.3 or 3.2" ;; esac
case "$DTT" in ""|yes|no) ;; *) die "--direct-touch-typing takes yes or no" ;; esac
case "$BSI" in ""|yes|no) ;; *) die "--braille-screen-input takes yes or no" ;; esac
case "$PIEZO" in ""|yes|no) ;; *) die "--piezo-earcons takes yes or no" ;; esac
case "$ZOOM" in ""|yes|no) ;; *) die "--zoom takes yes or no" ;; esac
case "$VC" in ""|yes|no) ;; *) die "--voice-control takes yes or no" ;; esac
case "$TRIPLE" in ""|yes|no) ;; *) die "--triple-click takes yes or no" ;; esac
case "$VOON" in ""|yes|no) ;; *) die "--voiceover-on takes yes or no" ;; esac
case "$INSTALL" in ""|on-top|stash|jailbreak|restore|ipsw|none) ;; *) die "--install takes on-top, stash, jailbreak, restore, ipsw or none" ;; esac
[[ $INSTALL == stash ]] && STASH=1
if (( STASH )); then
    case "$INSTALL" in ""|on-top|stash|jailbreak) [[ $INSTALL == on-top ]] && INSTALL=stash ;; *) die "--stash applies to an install on top (--install on-top, stash or jailbreak), not to --install $INSTALL" ;; esac
fi
INSTALL_GIVEN="$INSTALL"   # what --install asked for, before setup chooses
[[ $PORT =~ ^[0-9]+$ ]] || die "--port takes a number"
if [[ -n $DEVICE && -n $OS ]] && ! dev_supports_os "$DEVICE" "$OS"; then
    die "the $(dev_name "$DEVICE") runs iPhone OS 3.1.3 at most, so --os 4.2.1 does not apply to it"
fi
export SETUP_DRY_RUN SETUP_ASSUME_YES

have git || die "git is not installed. On a Mac, run xcode-select --install; on Linux, install git with your package manager."
REPO="$(git -C "$SETUP_HOME" rev-parse --show-toplevel 2>/dev/null)" \
    || die "setup needs a git clone of VOT2G, not a downloaded copy: git clone the repository, then run ./setup.sh in it"
[[ -n $WORKTREES ]] || WORKTREES="$REPO/worktrees"
[[ $WORKTREES == /* ]] || WORKTREES="$PWD/$WORKTREES"
FW_DIR="$REPO/firmware"   # the IPSWs, shared by every worktree (never committed)
[[ -n $SETUP_LIK_DIR ]] || SETUP_LIK_DIR="$REPO/Legacy-iOS-Kit"
[[ $SETUP_LIK_DIR == /* ]] || SETUP_LIK_DIR="$PWD/$SETUP_LIK_DIR"
SETUP_TMP=""   # a dry run's scratch folder (the payload split there, never in the worktree)
trap 'stop_iproxy; [[ -n $SETUP_TMP ]] && rm -rf "${SETUP_TMP:?}"' EXIT

say "VOT2G setup$([[ $SETUP_DRY_RUN == 1 ]] && echo ', dry run: nothing will be changed')."
say "Answer each question by typing a number, or yes or no, then pressing Return."
(( TESTING_OFF )) && warn "--testing-off builds without any of the checks, and the checks are what stop a broken build from going onto a device. Such a build is never recorded as verified."

# ---------------------------------------------------------------- Legacy iOS Kit
# Setup reads the connected device with Legacy iOS Kit's own tools, and every build branch uses the
# same checkout for its firmware tools and restores.
get_lik() {
    [[ -f $SETUP_LIK_DIR/restore.sh ]] && return 0
    say "Getting Legacy iOS Kit, which VOT2G uses to read the device and to restore it."
    run git clone --filter=blob:none https://github.com/LukeZGD/Legacy-iOS-Kit "$SETUP_LIK_DIR" \
        || die "could not download Legacy iOS Kit (git clone failed); check the internet connection and run setup again"
    setup_record_path "$SETUP_LIK_DIR"
}

# ---------------------------------------------------------------- --add-languages: the second stage, later
# Only the languages of a two-stage restore, on top, with the live_install.sh of the branch that made them
# (the worktree the file is in). live_install.sh itself checks the model and version before it changes anything.
if [[ -n $ADD_LANG ]]; then
    [[ -n $DEVICE && -n $OS ]] || die "--add-languages needs --device and --os as well; setup printed the whole command when it made $ADD_LANG"
    [[ -z $INSTALL ]] || die "--add-languages only adds the languages, so it does not take --install"
    [[ $ADD_LANG == /* ]] || ADD_LANG="$PWD/$ADD_LANG"
    [[ -s $ADD_LANG ]] || die "there is no languages file at $ADD_LANG"
    case "$(basename "$ADD_LANG")" in vot2g-languages-*.tar) ;; *) die "$ADD_LANG is not a languages file setup made (those are named vot2g-languages-<hash>.tar)" ;; esac
    LANG_WT="$(cd "$(dirname "$ADD_LANG")/../.." && pwd)"; LANG_LIVE="$LANG_WT/scripts/vot2g/live_install.sh"
    [[ -f $LANG_LIVE ]] || die "$ADD_LANG is not in a build branch's build/ipsw folder, so setup cannot find the live_install.sh that installs it"
    grep -q -e '^ *--device)' -e '^ *--device|' "$LANG_LIVE" || die "the live_install.sh next to $ADD_LANG installs on the iPhone 2G only"
    say "Adding the other languages to the $(dev_name "$DEVICE") on iOS $OS, from $ADD_LANG."
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        note "[dry-run] check that the $(dev_name "$DEVICE") answers over SSH, then: $(lik_bin_dir "$SETUP_LIK_DIR")/sshpass -e bash $LANG_LIVE --tar $ADD_LANG --device $DEVICE --os $OS --port $PORT --respring"
        exit 0
    fi
    get_lik
    if (( ! NO_DETECT )); then
        detect_device
        if [[ $DET_MODE == Normal && ( $DET_TYPE != "$DEVICE" || $DET_VERS != "$OS" ) ]]; then
            die "the connected device is the $(dev_name "$DET_TYPE") on iOS ${DET_VERS:-unknown}, not the $(dev_name "$DEVICE") on iOS $OS these languages are for, so nothing was changed"
        fi
    fi
    ssh_reachable "$PORT" || die "the $(dev_name "$DEVICE") does not answer over SSH on port $PORT. Connect it by USB, start it and unlock it, then run the same command again. Nothing was changed."
    install_languages "$ADD_LANG" "$LANG_LIVE" "$DEVICE" "$OS" "$PORT" \
        || die "the languages were not added (see above). The $(dev_name "$DEVICE") still works in English; once the problem is solved, run the same command again."
    say "The other languages are on the $(dev_name "$DEVICE") now. Choose one in Settings, General, International."
    exit 0
fi

# ---------------------------------------------------------------- 1. which device
describe_detected() { # one sentence about what detect_device found
    local name; name="$(dev_name "$DET_TYPE")"
    case "$DET_MODE" in
        Normal) say "Found $(article "$name") $name$([[ $name != "$DET_TYPE" ]] && echo " ($DET_TYPE)") on iOS ${DET_VERS:-unknown}, connected over USB." ;;
        Recovery|DFU)
            if [[ -n $DET_TYPE ]]; then say "Found $(article "$name") $name ($DET_TYPE) in $DET_MODE mode, connected over USB."
            else say "Found an iPhone 2G, iPhone 3G or iPod touch 1st generation in $DET_MODE mode; in this mode they all look the same, so please choose it from the list."; fi ;;
    esac
}
article() { case "$1" in iPhone*|iPod*) echo "an" ;; *) echo "a" ;; esac; }

if [[ -z $DEVICE && $NO_DETECT == 0 ]]; then
    if [[ -z ${VOT2G_FAKE_DEVICE:-} && ! -f $SETUP_LIK_DIR/restore.sh ]]; then
        if [[ $SETUP_DRY_RUN == 1 ]]; then
            say "Legacy iOS Kit is not here yet and this is a dry run, so setup does not look for a connected device."
        else
            get_lik
        fi
    fi
    if [[ -n ${VOT2G_FAKE_DEVICE:-} || -f $SETUP_LIK_DIR/restore.sh ]]; then
        say "Looking for a device connected over USB."
        detect_device
        case "$DET_MODE" in
            unavailable) say "Legacy iOS Kit's device tools were not found, so setup cannot read a connected device. Please choose from the list." ;;
            none) say "No device is connected over USB, so please choose the target from the list." ;;
            Normal)
                describe_detected
                if ! is_vot2g_device "$DET_TYPE"; then
                    say "VOT2G is for the iPhone 2G, iPhone 3G and the first two iPod touch generations only, so please choose the target from the list."
                elif ! dev_supports_os "$DET_TYPE" "$DET_VERS"; then
                    say "VOT2G builds for iOS $(dev_oses "$DET_TYPE" | sed 's/ / and /') on this device, not $DET_VERS, so please choose the target from the list."
                elif ask_yn "Build VOT2G for this $(dev_name "$DET_TYPE") on iOS $DET_VERS?" yes; then
                    DEVICE="$DET_TYPE"; OS="$DET_VERS"
                else
                    say "Then please choose the target from the list."
                fi ;;
            Recovery|DFU)
                describe_detected
                if [[ -n $DET_TYPE ]] && ! is_vot2g_device "$DET_TYPE"; then
                    say "VOT2G is for the iPhone 2G, iPhone 3G and the first two iPod touch generations only, so please choose the target from the list."
                elif [[ -n $DET_TYPE ]]; then
                    say "Its iOS version cannot be read in $DET_MODE mode."
                    if ask_yn "Build VOT2G for this $(dev_name "$DET_TYPE")?" yes; then
                        DEVICE="$DET_TYPE"
                    else
                        say "Then please choose the target from the list."
                    fi
                fi ;;
        esac
    fi
fi

if [[ -z $DEVICE ]]; then
    ask_choice "Which device?" "" "iPhone 2G" "iPhone 3G" "iPod touch 1st generation" "iPod touch 2nd generation"
    DEVICE="$(echo "$SETUP_DEVICES" | cut -d' ' -f"$CHOICE")"
fi

# ---------------------------------------------------------------- 2. which iOS version
if [[ -z $OS ]]; then
    if [[ "$(dev_oses "$DEVICE")" == 3.1.3 ]]; then
        OS=3.1.3
        say "The $(dev_name "$DEVICE") gets iPhone OS 3.1.3, its last version."
    else
        ask_choice "Which iOS version for the $(dev_name "$DEVICE")?" 2 "3.1.3" "4.2.1, its last version"
        OS="$(echo "3.1.3 4.2.1" | cut -d' ' -f"$CHOICE")"
    fi
fi
dev_supports_os "$DEVICE" "$OS" || die "the $(dev_name "$DEVICE") runs iPhone OS 3.1.3 at most, so 4.2.1 does not apply to it"
BRANCH="$(os_branch "$OS")"
BUILD_DEV="$DEVICE"
if [[ $OS == 3.1.3 ]]; then
    BUILD_DEV="$(build_device_313 "$DEVICE")"
    [[ $BUILD_DEV != "$DEVICE" ]] && say "On 3.1.3 the $(dev_name "$DEVICE") uses the $(dev_name "$BUILD_DEV") build, which works on it unchanged."
    [[ $DEVICE == iPod1,1 ]] && BRANCH="$(piezo_branch)"
fi

# ---------------------------------------------------------------- the branch, and what it offers
# A branch is read before anything is checked out: its worktree if there is one, else the local
# branch, else the one on origin (fetched first, unless this is a dry run).
if [[ $SETUP_DRY_RUN != 1 ]]; then
    git -C "$REPO" fetch --quiet origin 2>/dev/null || warn "could not reach the VOT2G repository online (git fetch); using what this clone already has"
fi
branch_ref() { # <branch> -> the ref to read it from (local, else origin), or nothing
    if git -C "$REPO" rev-parse --verify --quiet "refs/heads/$1" > /dev/null; then echo "$1"
    elif git -C "$REPO" rev-parse --verify --quiet "refs/remotes/origin/$1" > /dev/null; then echo "origin/$1"; fi
}
# The private VOT2G repository names the build branches publish/313 and publish/421. When a branch is
# not here under its own name but is under publish/, use that, so one setup.sh serves both repositories.
resolve_branch() { # <branch> -> <branch>, or publish/<branch> when only that exists
    if [[ -z "$(branch_ref "$1")" && -n "$(branch_ref "publish/$1")" ]]; then echo "publish/$1"; else echo "$1"; fi
}
branch_file() { # <branch> <path in branch> -> its content, or nothing
    local wt="$WORKTREES/$1" ref
    if [[ -f $wt/.git && -f $wt/$2 ]]; then cat "$wt/$2"; return 0; fi
    ref="$(branch_ref "$1")"
    if [[ -n $ref ]]; then git -C "$REPO" show "$ref:$2" 2>/dev/null; fi
}
has_flag() { grep -q -e "^ *$2)" -e "^ *$2|" <<< "$1"; }   # <script text> <--flag>
if [[ $OS == 3.1.3 ]]; then BOOT_PATH="bootstrap.sh"; else BOOT_PATH="scripts/armv6_421/bootstrap_421.sh"; fi
use_branch() { # <branch>: build from it, in worktrees/<branch>, with the options its bootstrap has
    BRANCH="$(resolve_branch "$1")"; WT="$WORKTREES/$BRANCH"; BRANCH_REF="$(branch_ref "$BRANCH")"
    BOOT_TEXT="$(branch_file "$BRANCH" "$BOOT_PATH")"
    CAP_KNOWN=1; [[ -n $BOOT_TEXT ]] || CAP_KNOWN=0
    if (( CAP_KNOWN )); then
        CAP_DEVICE=0; CAP_TT=0; CAP_SC=0; CAP_DTT=0; CAP_BSI=0; CAP_PIEZO=0; CAP_TARGET_IPSW=0; CAP_IPSW_DIR=0
        CAP_TRIPLE=0; CAP_VOON=0; CAP_ZOOM=0; CAP_VC=0; CAP_TESTOFF=0
        has_flag "$BOOT_TEXT" --testing-off && CAP_TESTOFF=1
        has_flag "$BOOT_TEXT" --device && CAP_DEVICE=1
        has_flag "$BOOT_TEXT" --touch-typing && CAP_TT=1
        has_flag "$BOOT_TEXT" --secure-character && CAP_SC=1
        has_flag "$BOOT_TEXT" --direct-touch-typing && CAP_DTT=1
        has_flag "$BOOT_TEXT" --braille-screen-input && CAP_BSI=1
        has_flag "$BOOT_TEXT" --piezo-earcons && CAP_PIEZO=1
        has_flag "$BOOT_TEXT" --ipsw-target && CAP_TARGET_IPSW=1
        has_flag "$BOOT_TEXT" --ipsw-dir && CAP_IPSW_DIR=1
        has_flag "$BOOT_TEXT" --triple-click && CAP_TRIPLE=1
        has_flag "$BOOT_TEXT" --voiceover-on && CAP_VOON=1
        has_flag "$BOOT_TEXT" --zoom && CAP_ZOOM=1
        has_flag "$BOOT_TEXT" --voice-control && CAP_VC=1
    elif [[ $OS == 3.1.3 ]]; then
        # Nothing to read (dry run on a clone without the branch): assume what 3.1.3 builds offer.
        CAP_DEVICE=1; CAP_TT=1; CAP_SC=1; CAP_DTT=1; CAP_BSI=0; CAP_PIEZO=0; CAP_TARGET_IPSW=1; CAP_IPSW_DIR=1
        CAP_TRIPLE=0; CAP_VOON=0; CAP_ZOOM=0; CAP_VC=0; CAP_TESTOFF=1
        if [[ $BRANCH == "$(piezo_branch)" ]]; then
            CAP_BSI=1; CAP_PIEZO=1
            say "Setup cannot read branch $BRANCH here, so it assumes Touch Typing, the secure character sound, Direct Touch Typing, Piezo Earcons and Braille Screen Input."
        else
            say "Setup cannot read branch $BRANCH here, so it assumes the 3.1.3 options Touch Typing, the secure character sound and Direct Touch Typing."
        fi
    else
        CAP_DEVICE=1; CAP_TT=0; CAP_SC=0; CAP_DTT=0; CAP_BSI=0; CAP_PIEZO=0; CAP_TARGET_IPSW=0; CAP_IPSW_DIR=1
        CAP_TRIPLE=0; CAP_VOON=0; CAP_ZOOM=0; CAP_VC=0; CAP_TESTOFF=1
    fi
    return 0
}
use_branch "$BRANCH"
if [[ -z $BRANCH_REF && ! -f $WT/.git ]]; then
    [[ $SETUP_DRY_RUN == 1 ]] || die "this clone has no branch $BRANCH, which builds iOS $OS. Run git fetch origin, or clone VOT2G again, then run setup again."
    say "This clone has no branch $BRANCH yet; in a real run setup fetches it."
fi
if [[ $OS == 4.2.1 && $CAP_KNOWN == 0 && -n $BRANCH_REF ]]; then
    die "branch $BRANCH has no $BOOT_PATH yet, so it cannot build iOS 4.2.1 for you. Use the 3.1.3 build for now, or ask the VOT2G maintainers."
fi
if [[ $BUILD_DEV != iPhone1,1 && $CAP_DEVICE == 0 ]]; then
    die "branch $BRANCH builds for the iPhone 2G only so far (its bootstrap has no --device option), so it cannot build for the $(dev_name "$DEVICE") yet."
fi

# ---------------------------------------------------------------- 3. features
TT=no; SC=no; PIEZO_OFFERED=0; BSI_OFFERED=0
if [[ $OS == 3.1.3 ]]; then
    if (( CAP_TT )); then
        enh="the iPhone OS 3.2 enhancements, Touch Typing and the secure character sound, which downloads the iPad's iPhone OS 3.2 IPSW (about 457 MiB) to build them"
        (( CAP_SC )) || enh="the iPhone OS 3.2 enhancement Touch Typing, which downloads the iPad's iPhone OS 3.2 IPSW (about 457 MiB) to build it (this branch does not have the secure character sound yet)"
        if [[ -z $VOICEOVER ]]; then
            ask_choice "Which VoiceOver?" 1 "VoiceOver as it was in iPhone OS 3.1.3" "VoiceOver with $enh"
            [[ $CHOICE == 2 ]] && VOICEOVER=3.2 || VOICEOVER=3.1.3
        fi
        if [[ $VOICEOVER == 3.2 ]]; then TT=yes; (( CAP_SC )) && SC=yes; fi
    elif [[ $VOICEOVER == 3.2 ]]; then
        die "branch $BRANCH has no iPhone OS 3.2 enhancements, so --voiceover 3.2 cannot be built from it"
    fi
    if (( CAP_DTT )); then
        if [[ -z $DTT ]]; then
            if ask_yn "Add Direct Touch Typing, where a key types as soon as you lift your finger from it?" no; then DTT=yes; else DTT=no; fi
        fi
    elif [[ $DTT == yes ]]; then die "branch $BRANCH has no Direct Touch Typing"; fi
    if [[ $DEVICE == iPod1,1 ]]; then
        if (( CAP_PIEZO )); then
            PIEZO_OFFERED=1
            if [[ -z $PIEZO ]]; then
                if ask_yn "Add Piezo Earcons, to play VoiceOver sounds on the iPod touch 1st generation's internal piezo buzzer?" no; then PIEZO=yes; else PIEZO=no; fi
            fi
        elif [[ $PIEZO == yes ]]; then die "branch $BRANCH has no Piezo Earcons"; fi
    elif [[ $PIEZO == yes ]]; then
        die "Piezo Earcons apply to the iPod touch 1st generation only"
    fi
    # Braille Screen Input: on this branch if it has it, else on the BSI-Legacy branch (this branch
    # plus Braille Screen Input), whose worktree is then used instead.
    BSI_BRANCH="$(bsi_branch)"; BSI_OFFERED=0; BSI_ELSEWHERE=0
    if (( CAP_BSI )); then BSI_OFFERED=1
    elif [[ $BSI_BRANCH != "$BRANCH" ]] && has_flag "$(branch_file "$BSI_BRANCH" bootstrap.sh)" --braille-screen-input; then
        BSI_OFFERED=1; BSI_ELSEWHERE=1
    fi
    if (( BSI_OFFERED )); then
        if [[ -z $BSI ]]; then
            if ask_yn "Add Braille Screen Input, for typing braille on the screen?" no; then BSI=yes; else BSI=no; fi
        fi
        if [[ $BSI == yes ]] && (( BSI_ELSEWHERE )); then
            say "Braille Screen Input is built from branch $BSI_BRANCH, which is branch $BRANCH plus Braille Screen Input, so setup builds from that branch, in $WORKTREES/$BSI_BRANCH."
            MAIN_BRANCH="$BRANCH"
            use_branch "$BSI_BRANCH"
            (( CAP_BSI )) || die "branch $BRANCH has no Braille Screen Input"
            [[ $TT == no ]] || (( CAP_TT )) || die "branch $BRANCH has no Touch Typing, so it cannot build what you chose; run setup again and leave out Braille Screen Input or the 3.2 enhancements"
            [[ $SC == no ]] || (( CAP_SC )) || die "branch $BRANCH has no secure character sound, so it cannot build what you chose; run setup again and leave out Braille Screen Input or the 3.2 enhancements"
            [[ $DTT != yes ]] || (( CAP_DTT )) || die "branch $BRANCH has no Direct Touch Typing, so it cannot build what you chose; run setup again and leave out Braille Screen Input or Direct Touch Typing"
            [[ $PIEZO != yes ]] || (( CAP_PIEZO )) || die "branch $BRANCH has no Piezo Earcons, so it cannot build what you chose; run setup again and leave out Braille Screen Input or Piezo Earcons"
            [[ $BUILD_DEV == iPhone1,1 ]] || (( CAP_DEVICE )) || die "branch $BRANCH builds for the iPhone 2G only so far, so it cannot build for the $(dev_name "$DEVICE") yet; branch $MAIN_BRANCH can, without Braille Screen Input"
        fi
    elif [[ $BSI == yes ]]; then die "branch $BRANCH has no Braille Screen Input, and this clone has no branch $BSI_BRANCH with it"; fi
elif (( CAP_TRIPLE || CAP_VOON || CAP_VC )); then
    [[ -z $VOICEOVER && -z $DTT && -z $BSI && -z $PIEZO ]] || die "--voiceover, --direct-touch-typing, --braille-screen-input and --piezo-earcons apply to 3.1.3 builds only"
else
    [[ -z $VOICEOVER && -z $DTT && -z $BSI && -z $PIEZO ]] || die "the 4.2.1 build has no optional features yet; --voiceover, --direct-touch-typing, --braille-screen-input and --piezo-earcons apply to 3.1.3 builds"
    say "The 4.2.1 build has no optional features yet, so there are no feature questions."
fi
# Zoom (3.1.3) and Voice Control (3.1.3 and 4.2.1), when the final branch's bootstrap has them (asked
# after Braille Screen Input, which may have moved the build to another branch). Only a yes is passed on
# to the bootstrap, so a build without them runs exactly the command it ran before they existed.
ZOOM_OFFERED=0; VC_OFFERED=0
if [[ $OS == 3.1.3 ]] && (( CAP_ZOOM )); then
    ZOOM_OFFERED=1
    if [[ -z $ZOOM ]]; then
        if ask_yn "Add Zoom, to magnify the screen, which is experimental and not yet tried on a device?" no; then ZOOM=yes; else ZOOM=no; fi
    fi
elif [[ $OS != 3.1.3 && -n $ZOOM ]]; then die "--zoom applies to 3.1.3 builds only; the 4.2.1 build has no Zoom"
elif [[ $ZOOM == yes ]]; then die "branch $BRANCH has no Zoom yet (its bootstrap has no --zoom)"; fi
if [[ $DEVICE == iPod1,1 ]]; then
    [[ $VC != yes ]] || die "Voice Control needs a microphone, and the iPod touch 1st generation has none, so it cannot be added"
elif (( CAP_VC )); then
    VC_OFFERED=1
    if [[ -z $VC ]]; then
        # On 3.1.3 its firmware step downloads the iPod touch 3G's 3.1.3 IPSW, and for an iPhone also the 3GS's 3.1.2 one.
        case "$OS $DEVICE" in
            "3.1.3 iPod2,1") vcq="to play music by speaking while you hold the Home button, which is experimental, not yet tried on a device, needs a headset with a microphone on the iPod touch 2nd generation, and downloads one more Apple IPSW, about 282 MiB, to build it" ;;
            "3.1.3 "*) vcq="to play music or call someone by speaking while you hold the Home button, which is experimental, not yet tried on a device, and downloads two more Apple IPSWs, about 588 MiB, to build it" ;;
            *" iPod2,1") vcq="to play music by speaking while you hold the Home button, which is experimental, not yet tried on a device, and needs a headset with a microphone on the iPod touch 2nd generation" ;;
            *) vcq="to play music or call someone by speaking while you hold the Home button, which is experimental and not yet tried on a device" ;;
        esac
        if ask_yn "Add Voice Control, $vcq?" no; then VC=yes; else VC=no; fi
    fi
elif [[ $VC == yes ]]; then die "branch $BRANCH has no Voice Control yet (its bootstrap has no --voice-control)"; fi
# The first-boot settings, on 3.1.3 and 4.2.1 alike, when the branch's bootstrap has them (asked last,
# so that the branch is final: Braille Screen Input may have moved the build to another branch).
if (( CAP_TRIPLE )); then
    if [[ -z $TRIPLE ]]; then
        if ask_yn "Set Triple-click Home to turn VoiceOver on and off, from the first boot?" no; then TRIPLE=yes; else TRIPLE=no; fi
    fi
elif [[ $TRIPLE == yes ]]; then die "branch $BRANCH cannot set Triple-click Home at the first boot yet (its bootstrap has no --triple-click)"; fi
if (( CAP_VOON )); then
    if [[ -z $VOON ]]; then
        if ask_yn "Have VoiceOver already on at the first boot, so the device talks straight away?" no; then VOON=yes; else VOON=no; fi
    fi
elif [[ $VOON == yes ]]; then die "branch $BRANCH cannot turn VoiceOver on at the first boot yet (its bootstrap has no --voiceover-on)"; fi
# --testing-off needs the final branch's bootstrap to have it (Braille Screen Input may have moved the build).
if (( TESTING_OFF && ! CAP_TESTOFF )); then
    die "branch $BRANCH's bootstrap has no --testing-off yet, so it cannot build without its checks. Run setup again without --testing-off."
fi
[[ -z $VOICEOVER ]] && VOICEOVER=3.1.3
[[ -z $DTT ]] && DTT=no
[[ -z $PIEZO ]] && PIEZO=no
[[ -z $BSI ]] && BSI=no
[[ -z $ZOOM ]] && ZOOM=no
[[ -z $VC ]] && VC=no
[[ -z $TRIPLE ]] && TRIPLE=no
[[ -z $VOON ]] && VOON=no
# What the device's first-boot job does, for the check after a restore (empty: nothing to check).
FB_ARGS=()
(( CAP_TRIPLE )) && [[ $TRIPLE == yes ]] && FB_ARGS+=(--triple-click)
(( CAP_VOON )) && [[ $VOON == yes ]] && FB_ARGS+=(--voiceover-on)

# ---------------------------------------------------------------- 4. firmware
# Which IPSWs this build needs, by role (see SETUP_FIRMWARE in setup/lib.sh).
if [[ $OS == 3.1.3 ]]; then
    NEED="3gs 2g"; [[ $TT == yes || $SC == yes ]] && NEED+=" ipad"
    [[ $DEVICE != iPhone1,1 ]] && NEED+=" target"
else
    NEED="source421 target421"
fi
BOOT_FW=(); GIVEN_ROLES=""; GIVEN_FW=""
for f in ${FW_PATHS[@]+"${FW_PATHS[@]}"}; do
    [[ $f == /* ]] || f="$PWD/$f"
    [[ -f $f ]] || die "the firmware file $f does not exist"
    [[ $SETUP_DRY_RUN == 1 ]] || say "Checking $(basename "$f") (its SHA-1, which takes a moment)."
    id="$(fw_identify "$f")"
    [[ -n $id ]] || die "$(basename "$f") is not one of the Apple firmware files VOT2G uses (its SHA-1 does not match any of them)"
    read -r _sha fname role fdev _ <<< "$id"
    case " $NEED " in *" $role "*) ;; *) warn "$fname is not needed for this build; it is left out"; continue ;; esac
    if [[ $role == target || $role == target421 ]] && [[ $fdev != "$DEVICE" ]]; then
        die "$fname is the firmware of the $(dev_name "$fdev"), but the target is the $(dev_name "$DEVICE")"
    fi
    if [[ $SETUP_DRY_RUN == 1 ]]; then note "$fname recognised by its name; a real run checks its SHA-1."; else note "$fname is Apple's file ($_sha)."; fi
    GIVEN_ROLES+=" $role"; GIVEN_FW+=" $role=$_sha"
    case "$role" in
        3gs) BOOT_FW+=(--ipsw-3gs "$f") ;;
        2g) BOOT_FW+=(--ipsw-2g "$f") ;;
        ipad) BOOT_FW+=(--ipsw-ipad "$f") ;;
        target) (( CAP_TARGET_IPSW )) || die "branch $BRANCH cannot take the device's own firmware file yet (no --ipsw-target)"; BOOT_FW+=(--ipsw-target "$f") ;;
        target421|source421) BOOT_FW+=(--ipsw "$f") ;;
    esac
done
fw_sentence() {
    local missing="" r
    for r in $NEED; do case " $GIVEN_ROLES " in *" $r "*) ;; *) missing+=" $r" ;; esac; done
    if [[ -z $GIVEN_ROLES ]]; then echo "firmware downloaded automatically"
    elif [[ -z $missing ]]; then echo "your own firmware files"
    else echo "your own firmware files, the rest downloaded automatically"; fi
}
FW_SENTENCE="$(fw_sentence)"
if [[ $DEVICE == iPod1,1 || $DEVICE == iPod2,1 ]] && [[ $OS == 3.1.3 ]]; then
    case " $GIVEN_ROLES " in *" target "*) ;; *)
        say "Apple no longer offers the iPod touch 3.1.3 firmware, so it comes from the mirror Legacy iOS Kit itself uses, checked against Apple's SHA-1." ;; esac
fi

# ---------------------------------------------------------------- 5. read-back
SUMMARY="$(dev_name "$DEVICE"), iOS $OS, branch $BRANCH"
if [[ $OS == 3.1.3 ]]; then
    if [[ $VOICEOVER == 3.2 ]]; then SUMMARY+=", VoiceOver with the 3.2 enhancements"; else SUMMARY+=", VoiceOver as in 3.1.3"; fi
    (( CAP_DTT )) && SUMMARY+=", Direct Touch Typing $DTT"
    (( PIEZO_OFFERED )) && SUMMARY+=", Piezo Earcons $PIEZO"
    (( BSI_OFFERED )) && SUMMARY+=", Braille Screen Input $BSI"
fi
(( ZOOM_OFFERED )) && SUMMARY+=", Zoom $ZOOM"
(( VC_OFFERED )) && SUMMARY+=", Voice Control $VC"
(( CAP_TRIPLE )) && SUMMARY+=", Triple-click Home for VoiceOver $TRIPLE"
(( CAP_VOON )) && SUMMARY+=", VoiceOver on at the first boot $VOON"
SUMMARY+=", $FW_SENTENCE"
(( TESTING_OFF )) && SUMMARY+=", built without any of the checks (--testing-off)"
if [[ $INSTALL == ipsw ]]; then SUMMARY+=", then build a custom IPSW with VOT2G in it, without installing"
elif [[ $INSTALL == stash ]]; then SUMMARY+=", then install on top with the experimental --stash"
elif [[ -n $INSTALL ]]; then SUMMARY+=", then install: $INSTALL$( (( STASH )) && echo ', with the experimental --stash')"
elif (( STASH )); then SUMMARY+=", with the experimental --stash if it is installed on top"; fi
ask_yn "$SUMMARY. Continue?" yes || { say "Stopped. Nothing was changed."; exit 0; }

# ---------------------------------------------------------------- 6. the branch's worktree
say "Checking out branch $BRANCH into $WT."
if [[ -f $WT/.git ]] && git -C "$WT" rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    note "Its worktree is already there; updating it."
    if [[ -n "$(git -C "$WT" status --porcelain --untracked-files=no)" ]]; then
        warn "$WT has local changes, so it is not updated"
    else
        run git -C "$WT" pull --quiet --ff-only || warn "could not update $WT (git pull); building what it has"
    fi
elif [[ -e $WT ]]; then
    die "$WT exists but is not a worktree of this clone. Move it away, then run setup again."
else
    run mkdir -p "$WORKTREES"
    if git -C "$REPO" rev-parse --verify --quiet "refs/heads/$BRANCH" > /dev/null; then
        run git -C "$REPO" worktree add --quiet "$WT" "$BRANCH" \
            || die "git could not check out branch $BRANCH into $WT (if it is checked out in the main folder, switch that back with git checkout main)"
    else
        run git -C "$REPO" worktree add --quiet --track -b "$BRANCH" "$WT" "origin/$BRANCH" \
            || die "git could not check out branch $BRANCH into $WT"
    fi
    setup_record_path "$WT"
fi
# Keep the worktrees and Legacy iOS Kit out of the main branch's git status.
EXCL="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null)/info/exclude"
[[ $EXCL == /* ]] || EXCL="$REPO/$EXCL"
for d in "$WORKTREES" "$SETUP_LIK_DIR" "$FW_DIR"; do
    case "$d" in "$REPO"/*) p="/${d#"$REPO"/}/" ;; *) continue ;; esac
    grep -qxF "$p" "$EXCL" 2>/dev/null && continue
    if [[ $SETUP_DRY_RUN == 1 ]]; then note "[dry-run] add $p to $EXCL"; else mkdir -p "$(dirname "$EXCL")" && echo "$p" >> "$EXCL"; fi
done

# ---------------------------------------------------------------- 7. the branch's own bootstrap
get_lik
BOOT_ARGS=(--lik-dir "$SETUP_LIK_DIR")
(( CAP_DEVICE )) && BOOT_ARGS+=(--device "$DEVICE")
if [[ $OS == 3.1.3 ]]; then
    (( CAP_TT )) && BOOT_ARGS+=(--touch-typing "$TT")
    (( CAP_SC )) && BOOT_ARGS+=(--secure-character "$SC")
    (( CAP_DTT )) && BOOT_ARGS+=(--direct-touch-typing "$DTT")
    (( CAP_PIEZO )) && [[ $DEVICE == iPod1,1 ]] && BOOT_ARGS+=(--piezo-earcons "$PIEZO")
    (( CAP_BSI )) && BOOT_ARGS+=(--braille-screen-input "$BSI")
    (( ZOOM_OFFERED )) && [[ $ZOOM == yes ]] && BOOT_ARGS+=(--zoom yes)
fi
(( VC_OFFERED )) && [[ $VC == yes ]] && BOOT_ARGS+=(--voice-control yes)
(( CAP_TRIPLE )) && BOOT_ARGS+=(--triple-click "$TRIPLE")
(( CAP_VOON )) && BOOT_ARGS+=(--voiceover-on "$VOON")
BOOT_ARGS+=(${BOOT_FW[@]+"${BOOT_FW[@]}"})
# One firmware folder for every worktree, so a second branch or device does not download it again.
if (( CAP_IPSW_DIR )); then
    if [[ $SETUP_DRY_RUN == 1 ]]; then note "[dry-run] mkdir -p $FW_DIR"; else mkdir -p "$FW_DIR"; setup_record_path "$FW_DIR"; fi
    BOOT_ARGS+=(--ipsw-dir "$FW_DIR")
fi
[[ $SETUP_ASSUME_YES == 1 ]] && BOOT_ARGS+=(--yes)
(( TESTING_OFF )) && BOOT_ARGS+=(--testing-off)
BOOT_ARGS+=(${PASS[@]+"${PASS[@]}"})
# The packages already on this computer, saved once before the bootstrap's deps.sh installs anything, so
# that cleanup.sh removes only what VOT2G installed (a branch whose deps.sh cannot do this is skipped).
if [[ -f $WT/scripts/vot2g/deps.sh ]] && grep -q -e '--baseline-only)' "$WT/scripts/vot2g/deps.sh"; then
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        note "[dry-run] bash $WT/scripts/vot2g/deps.sh --baseline-only (saves the list of packages already installed, once)"
    else
        bash "$WT/scripts/vot2g/deps.sh" --baseline-only 2>&1 | grep -v '^$' | sed 's/^ *//' | while IFS= read -r l; do note "$l"; done
    fi
fi
# Whether a verified build can spare the bootstrap, or part of it (see "the verified builds" in
# setup/lib.sh): TIER reuse, soft or full, and WHY in words.
TAR="$WT/build/ipsw/vot2g.tar"; RDIR="$WT/$SETUP_RECORDS"
BOOT_KEY="$(boot_args_key "${BOOT_ARGS[@]}")"; FW_KEY="$(fw_key "$DEVICE" "$NEED" "$GIVEN_FW")"
COMBO="$(sha1_str "$DEVICE|$OS|$BOOT_PATH|$BOOT_KEY|$FW_KEY" | cut -c 1-12)"   # these answers' records: $RDIR/$COMBO-*.json
[[ -f $WT/$BOOT_PATH ]] && BOOT_TEXT="$(cat "$WT/$BOOT_PATH")"   # as git pull left it
SOFT_OK=0   # the bootstrap can build with the static checks only, and check again without rebuilding
[[ $OS == 4.2.1 ]] && has_flag "$BOOT_TEXT" --quick && has_flag "$BOOT_TEXT" --reuse-build && SOFT_OK=1
HEAD_NOW="$(git -C "$WT" rev-parse HEAD 2>/dev/null)"; NOW="$(date '+%Y-%m-%d %H:%M')"
record_is_ours() { # <record>: written for exactly these answers
    [[ $(record_field "$1" format) == 1 && $(record_field "$1" device) == "$(json_esc "$DEVICE")" && $(record_field "$1" os) == "$(json_esc "$OS")" \
        && $(record_field "$1" bootstrap) == "$(json_esc "$BOOT_PATH")" && $(record_field "$1" bootstrap_args) == "$(json_esc "$BOOT_KEY")" \
        && $(record_field "$1" firmware) == "$(json_esc "$FW_KEY")" ]]
}
RECS=(); for r in "$RDIR/$COMBO"-*.json; do [[ -f $r ]] && record_is_ours "$r" && RECS+=("$r"); done
NEWEST=""; (( ${#RECS[@]} )) && NEWEST="$(ls -t "${RECS[@]}" | head -1)"   # the last one written
TIER=full; WHY=""; REC_AT=""; NEW_RECORD=""
if (( REBUILD )); then
    WHY="--rebuild asks for the whole build and every check"
    (( TESTING_OFF )) && WHY="--rebuild asks for the whole build"
elif (( ${#RECS[@]} == 0 )); then
    compgen -G "$RDIR/*.json" > /dev/null && WHY="none of the builds verified in this worktree was made with these answers and options, so this is the first for them"
elif ! worktree_clean "$WT"; then
    WHY="the worktree $WT has local changes"
else
    TAR_SHA=""; [[ -s $TAR ]] && TAR_SHA="$(sha1_of "$TAR")"
    if lik_has_hooks "$SETUP_LIK_DIR"; then
        for r in "${RECS[@]}"; do
            if [[ $(record_field "$r" commit) == "$HEAD_NOW" && -n $TAR_SHA && $(record_field "$r" payload) == "$(json_esc "$TAR")" \
                  && $(record_field "$r" payload_sha1) == "$TAR_SHA" ]]; then TIER=reuse; REC_AT="$(record_field "$r" verified_at)"; break; fi
        done
    fi
    if [[ $TIER != reuse ]]; then
        NC="$(record_field "$NEWEST" commit)"; AT_HEAD=0; TAR_OK=0
        for r in "${RECS[@]}"; do
            [[ $(record_field "$r" commit) == "$HEAD_NOW" ]] || continue
            AT_HEAD=1; [[ -n $TAR_SHA && $(record_field "$r" payload_sha1) == "$TAR_SHA" ]] && TAR_OK=1
        done
        if (( ! AT_HEAD )); then WHY="git pull moved branch $BRANCH from ${NC:0:7}, where it was last verified with these answers, to ${HEAD_NOW:0:7}"
        elif (( TAR_OK )); then WHY="Legacy iOS Kit no longer has the VOT2G restore hooks, which the bootstrap adds"
        else WHY="the payload $TAR is not the one verified (another build in this worktree replaced it, or it is missing)"; fi
        if (( TESTING_OFF )); then WHY+=", and --testing-off builds without any checks"
        elif (( SOFT_OK )); then TIER=soft
        else WHY+=", and this branch's bootstrap has no way to run only its static checks"; fi
    fi
fi
boot_failed() { # a failed run takes back what the records said about this commit with these answers
    local r
    if [[ $SETUP_DRY_RUN != 1 ]]; then
        for r in ${RECS[@]+"${RECS[@]}"}; do [[ $(record_field "$r" commit) == "$HEAD_NOW" ]] && rm -f "${r:?}"; done
    fi
    die "the build stopped (see the messages above). Run setup again with the same answers to continue where it stopped."
}
# record_build <emulator test date> <its commit> <translated binaries> <checks> <emulator test result>:
# after a pass with every check, a new record for this commit and payload; the records of earlier
# verified builds are kept
record_build() {
    local emu_at="$1" emu_commit="$2" bins="$3" checks="$4" emu_result="$5" withbins=0 commit tsha f up
    [[ $SETUP_DRY_RUN == 1 ]] && { note "[dry-run] record the build as verified in $RDIR"; return 0; }
    if ! worktree_clean "$WT"; then
        say "The worktree has local changes, so this build is not recorded as verified, and the next run builds and checks it again."
        return 0
    fi
    [[ -s $TAR ]] || { warn "there is no payload at $TAR, so the build is not recorded as verified"; return 0; }
    [[ $OS == 4.2.1 ]] && withbins=1
    commit="$(git -C "$WT" rev-parse HEAD)"; tsha="$(sha1_of "$TAR")"
    f="$RDIR/$COMBO-${commit:0:12}-${tsha:0:8}.json"
    up=(); [[ -n $(record_field "$f" uploaded) ]] && up=(uploaded="$(record_field "$f" uploaded)")   # the same state recorded again: it stays shared
    write_record "$f" "$withbins" "$bins" format=1 branch="$BRANCH" commit="$commit" clean=yes device="$DEVICE" os="$OS" \
        bootstrap="$BOOT_PATH" bootstrap_args="$BOOT_KEY" firmware="$FW_KEY" payload="$TAR" payload_sha1="$tsha" \
        verified_at="$NOW" emulator_test_at="$emu_at" emulator_test_commit="$emu_commit" checks="$checks" \
        static_checks="$(verify_results "$WT" static)" emulator_test="$emu_result" tools="$(tool_versions "$WT")" \
        ${up[@]+"${up[@]}"} \
        || { warn "could not write $f, so the build is not recorded as verified"; return 0; }
    note "Recorded as verified in $f: if the install fails, setup run again with the same answers goes straight to the install."
    NEW_RECORD="$f"
}
case "$TIER" in
    reuse)
        say "Reusing the verified build from $REC_AT at commit ${HEAD_NOW:0:7}: the branch, your answers and the payload are the same as when it passed every check, so the bootstrap does not run again (./setup.sh --rebuild runs it all again)."
        (( TESTING_OFF )) && say "So --testing-off changes nothing this time: this payload already passed every check." ;;
    soft)
        say "Building again with the static checks only, because $WHY; the emulator test runs as well only if the translated binaries come out different from every set that already passed it with these answers."
        SOFT_ARGS=(); DROPPED=0; HAS_REUSE=0; NC="$(record_field "$NEWEST" commit)"
        for a in "${BOOT_ARGS[@]}"; do
            if [[ $a == --reuse-build ]]; then
                HAS_REUSE=1
                # shellcheck disable=SC2086  # SETUP_421_INPUTS is a list of paths
                git -C "$WT" diff --quiet "$NC" HEAD -- $SETUP_421_INPUTS 2> /dev/null || { DROPPED=1; continue; }
            fi
            SOFT_ARGS+=("$a")
        done
        (( DROPPED )) && say "The translator or its build scripts changed since, so --reuse-build is left out this time and every binary is translated again."
        run bash "$WT/$BOOT_PATH" "${SOFT_ARGS[@]}" --quick || boot_failed
        if [[ $SETUP_DRY_RUN == 1 ]]; then
            note "[dry-run] compare the translated binaries with the sets that passed the emulator test; if none matches, run the bootstrap again with --reuse-build, without --quick"
        else
            NEW_BINS="$(binaries_list "$WT")"; MATCH=""; FEWEST=""
            for r in "${RECS[@]}"; do
                n="$(binaries_changed "$(record_binaries "$r")" "$NEW_BINS")"
                [[ -z $FEWEST || $n -lt $FEWEST ]] && FEWEST="$n"
                (( n == 0 )) && { MATCH="$r"; break; }
            done
            if [[ -n $MATCH ]]; then
                say "The translated binaries are byte for byte a set that passed the emulator test on $(record_field "$MATCH" emulator_test_at), so it is not run again."
                record_build "$(record_field "$MATCH" emulator_test_at)" "$(record_field "$MATCH" emulator_test_commit)" "$NEW_BINS" \
                    "static checks; the emulator test passed with these same binaries at $(record_field "$MATCH" emulator_test_commit | cut -c 1-7)" \
                    "$(record_field "$MATCH" emulator_test)"
            else
                say "$FEWEST translated binaries are new, gone or different even from the closest set that passed the emulator test, so the bootstrap runs once more for the emulator test, keeping the binaries just built (--reuse-build)."
                REUSE_ARGS=("${BOOT_ARGS[@]}"); (( HAS_REUSE )) || REUSE_ARGS+=(--reuse-build)
                run bash "$WT/$BOOT_PATH" "${REUSE_ARGS[@]}" || boot_failed
                record_build "$NOW" "$(git -C "$WT" rev-parse HEAD)" "$(binaries_list "$WT")" "static checks and the emulator test" \
                    "$(verify_results "$WT" emulator)"
            fi
        fi ;;
    full)
        if (( TESTING_OFF )); then
            [[ -n $WHY ]] && say "Not reusing a verified build: $WHY."
            say "The bootstrap runs with --testing-off, so none of its checks run."
        else
            [[ -n $WHY ]] && say "Not reusing a verified build: $WHY. The bootstrap runs in full."
        fi
        say "Running branch $BRANCH's own bootstrap, which installs the tools, gets the firmware and builds VOT2G. This takes a while; its progress is printed as it goes."
        run bash "$WT/$BOOT_PATH" "${BOOT_ARGS[@]}" || boot_failed
        if partial="$(boot_partial_flag "${BOOT_ARGS[@]}")"; then
            if [[ $partial == --testing-off ]]; then
                say "The bootstrap ran with --testing-off, which leaves out all of its checks, so this build is not recorded as verified, and setup does not offer to share it."
            else
                say "The bootstrap ran with $partial, which leaves out some of its checks, so this build is not recorded as verified."
            fi
        elif [[ $OS == 4.2.1 ]]; then
            record_build "$NOW" "$HEAD_NOW" "$( [[ $SETUP_DRY_RUN == 1 ]] || binaries_list "$WT")" "static checks and the emulator test" \
                "$(verify_results "$WT" emulator)"
        else
            record_build "" "" "" "the build and the decompilation (the 3.1.3 bootstrap has no emulator test)" ""
        fi
        ;;
esac
if [[ $SETUP_DRY_RUN == 1 ]]; then say "In a real run the build would now be done, with the payload at $TAR."
else say "The build is done. The VOT2G payload for the $(dev_name "$DEVICE") on iOS $OS is $TAR."; fi

# ---------------------------------------------------------------- 8. install
# What is possible depends on the device's state now: normal mode with SSH (install on top), normal
# mode without SSH (jailbreak then install on top, or a clean restore), recovery or DFU mode (restore).
# Whether the device answers over SSH (that is, it is jailbroken with OpenSSH) is checked for every
# device and iOS version, and even when Legacy iOS Kit's tools cannot read it: whenever it answers
# and is the target on the target version, the install on top is offered (live_install.sh checks the
# model and version itself before it changes anything).
# --install ipsw needs no device (Legacy iOS Kit makes the IPSW with --no-device), so it skips this.
STATE=none
if [[ $INSTALL == ipsw ]]; then
    say "Building the custom IPSW does not need the device, so setup does not look for one."
elif [[ -n ${VOT2G_FAKE_DEVICE:-} || -f $SETUP_LIK_DIR/restore.sh ]] && [[ $INSTALL != none ]]; then
    detect_device
    case "$DET_MODE" in
        Normal)
            if [[ $DET_TYPE != "$DEVICE" ]]; then
                say "The connected device is $(article "$(dev_name "$DET_TYPE")") $(dev_name "$DET_TYPE"), not the $(dev_name "$DEVICE") this build is for, so setup will not install on it."
                STATE=other
            elif [[ $DET_VERS != "$OS" ]]; then
                if ssh_reachable "$PORT"; then
                    say "The connected $(dev_name "$DEVICE") answers over SSH, so it is jailbroken, but it runs iOS $DET_VERS, not $OS, so VOT2G for $OS cannot be installed on top; only a clean restore to $OS can add it.$(dev_supports_os "$DEVICE" "$DET_VERS" && echo " To install on top instead, run setup again and build for iOS $DET_VERS.")"
                else
                    say "The connected $(dev_name "$DEVICE") runs iOS $DET_VERS, not $OS, so VOT2G cannot be installed on top; only a clean restore to $OS can add it."
                fi
                STATE=normal-other-os
            elif ssh_reachable "$PORT"; then
                say "The $(dev_name "$DEVICE") is on iOS $OS and answers over SSH."
                STATE=ssh
            else
                say "The $(dev_name "$DEVICE") is on iOS $OS but does not answer over SSH, so it is not jailbroken with OpenSSH yet."
                STATE=nossh
            fi ;;
        Recovery|DFU)
            if [[ -n $DET_TYPE && $DET_TYPE != "$DEVICE" ]]; then
                say "The connected device in $DET_MODE mode is not the $(dev_name "$DEVICE"), so setup will not restore it."
                STATE=other
            else
                say "The device is in $DET_MODE mode, so only a restore is possible."
                STATE=restore-mode
            fi ;;
        *)
            # Legacy iOS Kit's tools read nothing (or are missing), but a jailbroken device can still
            # answer over SSH through iproxy (usbmuxd needs no pairing for that).
            if ssh_reachable "$PORT"; then
                say "Legacy iOS Kit's tools could not read a device over USB, but one answers over SSH on port $PORT, so it is jailbroken with OpenSSH. Setup can install on top on it once live_install.sh has checked that it is the $(dev_name "$DEVICE") on iOS $OS."
                STATE=ssh-unread
            else
                say "No device is connected over USB."
            fi ;;
    esac
fi

UNTESTED=""
if [[ $OS != 3.1.3 ]] || [[ $DEVICE != iPhone1,1 && $DEVICE != iPod1,1 ]]; then
    UNTESTED="Installing VOT2G on the $(dev_name "$DEVICE") on iOS $OS has not been tried on a real device yet."
fi

install_later() {
    say "To install it later, connect the device and run ./setup.sh --device $DEVICE --os $OS --install on-top, stash, jailbreak or restore; the build is reused. The stash install is the experimental one that keeps most of VOT2G on the data partition, for a system partition too full for on-top."
}
# Whether an install on top fits, as live_install.sh itself reckons it: setup runs the branch's
# live_install.sh --check-space (its steps 1 and 2: the device's model, version and commands, and the
# room on / and, with --stash, on /var; nothing is changed), so the numbers are never worked out twice.
# Sets ROOM and STASH_ROOM to yes, no, error (it could not check: SSH, the wrong device, a missing
# command) or unchecked (a dry run, or a live_install.sh without --check-space or --stash). The stash
# room is checked as well whenever the branch has --stash, as setup offers the stash install too,
# except after an ordinary check that failed or when --install on-top chose the ordinary install.
ROOM=unchecked; STASH_ROOM=unchecked; ROOM_CHECKED=0; STASH_FITS=0; ON_TOP=""; LOGIN_REFUSED=0
live_check() { # [--stash]: live_install.sh --check-space, its output indented; returns its exit status
    VOT2G_SSH_WRAP="$(lik_bin_dir "$SETUP_LIK_DIR")/sshpass -e" SSHPASS="$VOT2G_SSH_PASSWORD" \
        bash "$WT/scripts/vot2g/live_install.sh" --check-space --tar "$TAR" --device "$DEVICE" --os "$OS" --port "$PORT" "$@" 2>&1 | sed 's/^/    /'
    return "${PIPESTATUS[0]}"
}
check_room() {
    local text rc
    ROOM_CHECKED=1
    text="$(cat "$WT/scripts/vot2g/live_install.sh" 2>/dev/null)"
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        note "[dry-run] check over SSH that the device is the target and has room$( (( STASH )) && echo ' for the stash install'), with the branch's live install script and its --check-space$( (( STASH )) || echo '; check again with --stash for the experimental stash install, which setup offers too')"
        return 0
    fi
    has_flag "$text" --check-space || return 0   # an older live_install.sh checks the room itself when it installs
    ssh_reachable "$PORT" > /dev/null || true    # keeps iproxy running
    ssh_login "$PORT" "$(dev_name "$DEVICE")"
    if [[ $? == 5 ]]; then ROOM=error; LOGIN_REFUSED=1; return 0; fi
    if (( ! STASH )); then
        say "Checking the $(dev_name "$DEVICE") over SSH, and the room on its system partition for an install on top."
        live_check; rc=$?
        case "$rc" in 0) ROOM=yes ;; 3) ROOM=no ;; *) ROOM=error ;; esac
        [[ $ROOM == error ]] && return 0                              # the stash check would fail the same way
        [[ $ROOM == yes && $INSTALL_GIVEN == on-top ]] && return 0    # the ordinary install was asked for
    fi
    has_flag "$text" --stash || return 0
    say "Checking the room for the experimental stash install, which keeps most of VOT2G on the data partition."
    live_check --stash; rc=$?
    case "$rc" in 0) STASH_ROOM=yes ;; 3) STASH_ROOM=no ;; *) STASH_ROOM=error ;; esac
    return 0
}
# room_choice: after check_room, says what it found and sets ON_TOP to the install on top that is
# offered: on-top, stash (only the stash install fits, or --stash), or nothing. STASH_FITS=1 when the
# ordinary install fits and the stash install does too, so setup asks about it, with no as the default.
room_choice() {
    ON_TOP=""; STASH_FITS=0
    if (( LOGIN_REFUSED )); then
        say "Setup could not log in to the $(dev_name "$DEVICE") over SSH, because it refused the root password, so setup does not offer the install on top now."
        return 0
    fi
    if [[ $ROOM == error || ( $STASH_ROOM == error && $ROOM != yes ) ]]; then
        say "live_install.sh could not check the $(dev_name "$DEVICE") over SSH (its message is above), so setup does not offer the install on top now."
        return 0
    fi
    if (( STASH )); then
        if [[ $STASH_ROOM == no ]]; then
            say "The system partition is too full even for the stash install (the numbers are above)."
        else
            ON_TOP=stash
        fi
        return 0
    fi
    if [[ $ROOM == no ]]; then
        case "$STASH_ROOM" in
            yes) say "The system partition is too full for an ordinary install on top (the numbers are above), but the experimental stash install fits: it keeps most of VOT2G on the data partition and only links it from the system partition."
                 ON_TOP=stash ;;
            no) say "The system partition is too full for an install on top, even with the experimental stash install (the numbers are above)." ;;
            *) say "The system partition is too full for an install on top, and this branch's live_install.sh has no stash install yet." ;;
        esac
        return 0
    fi
    ON_TOP=on-top
    case "$STASH_ROOM" in
        yes) STASH_FITS=1 ;;
        no) say "The ordinary install on top fits, but the experimental stash install does not (the numbers are above), so it is not offered." ;;
        error) say "live_install.sh could not check the room for the experimental stash install (its message is above), so only the ordinary install on top is offered." ;;
    esac
}
offer() { # <allowed choices...> -> INSTALL. "Do not install now" is the default; ipsw, always possible, comes after it.
    local labels=() c n=0 def=""
    for c in "$@" ipsw; do
        n=$((n + 1))
        case "$c" in
            on-top) labels+=("install on top, keeping your apps and data; every file it replaces is backed up first") ;;
            stash) labels+=("install on top with the experimental stash install, which keeps most of VOT2G on the data partition, for a system partition too full for an ordinary install; your apps and data stay, every file it replaces is backed up first, and an undo script is kept on the device") ;;
            jailbreak) labels+=("jailbreak it with Legacy iOS Kit, which keeps your apps and data, then install on top") ;;
            restore) labels+=("clean restore with a custom IPSW that contains VOT2G; this erases the device") ;;
            none) labels+=("do not install now"); def=$n ;;
            ipsw) labels+=("only build that custom IPSW, to restore this or another $(dev_name "$DEVICE") from later; nothing is installed or erased now") ;;
        esac
    done
    if [[ -n $INSTALL ]]; then
        case " $* ipsw " in *" $INSTALL "*) return 0 ;; esac
        die "--install $INSTALL is not possible with the device as it is now; possible: $* ipsw"
    fi
    ask_choice "How should VOT2G be installed?" "$def" "${labels[@]}"
    INSTALL="$(echo "$* ipsw" | cut -d' ' -f"$CHOICE")"
}
on_top_choice() { # -> ON_TOP: on-top, stash or nothing, after checking the room (unless --install says otherwise)
    ON_TOP=""
    case "$INSTALL" in none|restore|jailbreak) ON_TOP=on-top; return 0 ;; esac   # no install on top now: no need to log in
    check_room
    room_choice
}
[[ $INSTALL == ipsw ]] || case "$STATE" in
    ssh)
        on_top_choice
        # shellcheck disable=SC2086  # ON_TOP is one word or none
        offer $ON_TOP restore none ;;
    ssh-unread)
        # Legacy iOS Kit cannot see this device, so it cannot restore it: only the install on top.
        on_top_choice
        if [[ -z $ON_TOP && ( $ROOM == error || $STASH_ROOM == error ) ]]; then
            [[ -z $INSTALL || $INSTALL == none ]] || die "--install $INSTALL: the device that answers over SSH did not pass live_install.sh's checks (above)"
            INSTALL=none
        else
            # shellcheck disable=SC2086
            offer $ON_TOP none
        fi ;;
    nossh)
        # Legacy iOS Kit's Jailbreak Device (ramdisk method) refuses S5L8900 devices on 4.2.1
        # (device_jailbreak_confirm: "You will need to go to Restore/Downgrade instead").
        if [[ $DEVICE == iPhone1,2 && $OS == 4.2.1 ]]; then
            say "Legacy iOS Kit cannot jailbreak an iPhone 3G that is already on 4.2.1, so only a clean restore can add VOT2G. If it is jailbroken already, install OpenSSH on it from Cydia and run setup again: setup then offers the install on top."
            offer restore none
        else
            offer jailbreak restore none
        fi ;;
    normal-other-os|restore-mode) offer restore none ;;
    other) [[ -z $INSTALL || $INSTALL == none ]] || die "--install $INSTALL: the connected device is not the target"; INSTALL=none ;;
    none)
        if [[ -n $INSTALL && $INSTALL != none ]]; then die "--install $INSTALL needs the $(dev_name "$DEVICE") connected over USB, and none is"; fi
        INSTALL=none ;;
esac

# ---------------------------------------------------------------- the payload in the custom IPSW
# A restore and --install ipsw build a custom IPSW. When the payload has languages besides English, they
# have two stages (since 2026-12-14, after an iPhone 3G restore to 3.1.3 with every language
# and every option stopped at the 512 MiB first grow): the IPSW gets the English part, which still has every
# binary, launchd job and option chosen (the branch's payload.py split; only the other languages' strings,
# voices and recognition data are left out), and after the restore, once the device answers over SSH, setup
# adds the other languages on top with live_install.sh, so the device ends up with the files a one-stage
# restore would give it. Legacy iOS Kit's restore hook grows the system partition (-S) by the languages' MiB,
# so its size is that of a one-stage restore too. The languages are kept in the worktree as
# build/ipsw/vot2g-languages-<first 8 hex of the English part's SHA-1, as in the IPSW's name>.tar, for
# ./setup.sh --add-languages. Then, before Legacy iOS Kit puts the device into recovery or DFU mode, the
# branch's first_grow.sh works out the first grow of what goes into the IPSW, and setup stops if it does not fit.
IPSW_TAR="$TAR"; LANG_TAR=""; IPSW_SHOWN="$TAR"
split_payload() {
    local pay="$WT/scripts/vot2g/payload.py" en="$WT/build/ipsw/vot2g-english.tar" la="$WT/build/ipsw/vot2g-languages.tar" rc sha8
    # (the 4.2.1 payload has no languages to choose: one English voice)
    if ! branch_file "$BRANCH" scripts/vot2g/payload.py | grep -q '"split"'; then
        [[ $OS == 4.2.1 ]] || say "Branch $BRANCH cannot split its payload into English and the other languages yet, so the custom IPSW gets the whole payload, in one stage."
        return 0
    fi
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        if [[ ! -s $TAR ]]; then
            note "[dry-run] python3 -I -B $pay split --tar $TAR --english-out $en --languages-out $la"
            case " ${PASS[*]-} " in
                *" --english-only "*) say "In a real run the payload has English only (--english-only), so the custom IPSW gets all of it, in one stage." ;;
                *) say "In a real run, when the payload has languages besides English, the custom IPSW gets the English part, with every binary, launchd job and option, and setup adds the other languages after the restore. Below, XXXXXXXX stands for the first 8 hex digits of the English part's SHA-1."
                   IPSW_TAR="$en"; IPSW_SHOWN="$en"; LANG_TAR="$WT/build/ipsw/vot2g-languages-XXXXXXXX.tar" ;;
            esac
            return 0
        fi
        SETUP_TMP="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-setup.XXXXXX")" || die "could not make a scratch folder for the dry run"
        en="$SETUP_TMP/vot2g-english.tar"; la="$SETUP_TMP/vot2g-languages.tar"
    fi
    have python3 || die "python3 is needed to split the payload into English and the other languages, and this computer has none"
    say "Splitting the payload into English, with every binary, launchd job and option, and the other languages."
    python3 -I -B "$pay" split --tar "$TAR" --english-out "$en" --languages-out "$la" 2>&1 | sed 's/^/    /'
    rc="${PIPESTATUS[0]}"
    [[ $rc == 0 ]] || die "splitting the payload failed (see above), so nothing was restored or built"
    if [[ ! -s $la ]]; then
        say "The payload has English only, so the custom IPSW gets all of it, in one stage."
        return 0
    fi
    sha8="$(sha1_of "$en" | cut -c 1-8)"
    IPSW_TAR="$en"; LANG_TAR="$WT/build/ipsw/vot2g-languages-$sha8.tar"; IPSW_SHOWN="$WT/build/ipsw/vot2g-english.tar"
    if [[ $SETUP_DRY_RUN == 1 ]]; then note "[dry-run] keep the other languages as $LANG_TAR"
    else mv -f "$la" "$LANG_TAR" || die "could not keep the languages as $LANG_TAR"; fi
    say "The payload has languages besides English, so this has two stages: the custom IPSW gets the English payload, with every binary, launchd job and option you chose, and the other languages are added over SSH once the restored $(dev_name "$DEVICE") has started. They are kept in $LANG_TAR."
}
check_first_grow() {
    local fg="$WT/scripts/vot2g/first_grow.sh" out rc over what="the payload"
    [[ -n $LANG_TAR ]] && what="even the English payload"
    if [[ -z "$(branch_file "$BRANCH" scripts/vot2g/first_grow.sh)" ]]; then
        [[ $OS == 4.2.1 ]] || say "Branch $BRANCH cannot work out the custom IPSW's first grow before the restore yet; Legacy iOS Kit's restore hook checks it when it builds the IPSW."
        return 0
    fi
    if [[ ! -s $IPSW_TAR ]]; then
        note "[dry-run] bash $fg --lik $SETUP_LIK_DIR --device $DEVICE --os $OS --tar $IPSW_SHOWN (stops setup here if it would not fit)"
        return 0
    fi
    say "Working out whether the custom IPSW's root filesystem fits, before Legacy iOS Kit $([[ $INSTALL == ipsw ]] && echo 'builds it' || echo "puts the $(dev_name "$DEVICE") into recovery or DFU mode")."
    out="$(bash "$fg" --lik "$SETUP_LIK_DIR" --device "$DEVICE" --os "$OS" --tar "$IPSW_TAR" 2>&1)"; rc=$?
    printf '%s\n' "$out" | sed 's/^/    /'
    case "$rc" in
        0) ;;
        3) over="$(sed -n 's/^TOO BIG: .* is \([0-9]*\) MiB over the \([0-9]*\) MiB.*/\1 MiB over the \2 MiB/p' <<< "$out")"
           die "$what is too big for the custom IPSW: ${over:-over the limit} that the $(dev_name "$DEVICE")'s iOS $OS root filesystem can grow to in one step (the numbers are above). Nothing was changed, and the $(dev_name "$DEVICE") was not put into recovery or DFU mode. Run setup again and leave out an option, such as Voice Control or Zoom." ;;
        *) say "Setup could not work out whether it fits (see above). Legacy iOS Kit's restore hook checks it again when it builds the IPSW, before anything is written to the $(dev_name "$DEVICE")." ;;
    esac
}
hand_off_tar() { # the payload and what it is for, where Legacy iOS Kit's restore.sh --vot2g looks
    run mkdir -p "$SETUP_LIK_DIR/build/ipsw"
    run cp -f "$IPSW_SHOWN" "$SETUP_LIK_DIR/build/ipsw/vot2g.tar"
    # the restore hook grows -S by the languages' MiB when they wait there; never stale ones of another payload
    if [[ -n $LANG_TAR ]]; then run cp -f "$LANG_TAR" "$SETUP_LIK_DIR/build/ipsw/vot2g-languages.tar"
    else run rm -f "$SETUP_LIK_DIR/build/ipsw/vot2g-languages.tar"; fi
    if [[ $SETUP_DRY_RUN == 1 ]]; then note "[dry-run] write \"$DEVICE $OS\" to $SETUP_LIK_DIR/build/ipsw/vot2g.target"
    else echo "$DEVICE $OS" > "$SETUP_LIK_DIR/build/ipsw/vot2g.target"; fi
}
check_after_install() { # the device must come back; if it does not, stop and point to the restore
    [[ $SETUP_DRY_RUN == 1 ]] && { note "[dry-run] would wait for the device to answer over SSH again"; return 0; }
    local i
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
        sleep "${VOT2G_RECHECK_SLEEP:-10}"
        detect_device
        # (a device Legacy iOS Kit's tools could not read before the install is judged by SSH alone)
        { [[ $DET_MODE == Normal ]] || [[ $STATE == ssh-unread ]]; } && ssh_reachable "$PORT" && { say "The device is back and answers over SSH."; return 0; }
        stop_iproxy
    done
    say "The device has not come back in two minutes. Stop here and do not try the install again."
    say "If it does not start, put it in DFU mode and run ./setup.sh --device $DEVICE --os $OS --install restore, which erases it; the files the install replaced are in $WT/backups/phone."
    exit 1
}
install_on_top() {
    local live="$WT/scripts/vot2g/live_install.sh" text undo=/var/root/vot2g-undo.sh
    text="$(cat "$live" 2>/dev/null)"
    if [[ $SETUP_DRY_RUN != 1 && ( $DEVICE != iPhone1,1 || $OS != 3.1.3 ) ]] && ! has_flag "$text" --device; then
        die "this branch's live_install.sh installs on the iPhone 2G only so far"
    fi
    [[ $INSTALL == stash ]] && STASH=1
    if (( ! ROOM_CHECKED )); then   # after the jailbreak route: the room was not checked yet
        check_room
        room_choice
        if [[ -z $ON_TOP ]]; then say "Not installed."; install_later; return 0; fi
        if [[ $ON_TOP == stash ]] && (( ! STASH )); then
            ask_yn "Install with the experimental stash install instead, keeping most of VOT2G on the data partition?" yes \
                || { say "Not installed."; install_later; return 0; }
            STASH=1
        fi
    fi
    # Both fit: the stash install is offered too, with no as the default (--install on-top chose already).
    if (( ! STASH )) && [[ $ON_TOP == on-top && $STASH_FITS == 1 && $INSTALL_GIVEN != on-top ]]; then
        say "The experimental stash install fits too. It keeps most of VOT2G on the data partition and only links it from the system partition, and keeps an undo script on the device; it is meant for a system partition too full for the ordinary install, which this one is not."
        ask_yn "Use the experimental stash install instead of the ordinary install on top?" no && STASH=1
    fi
    if (( STASH )) && [[ -n $text ]] && ! has_flag "$text" --stash; then
        die "this branch's live_install.sh has no --stash yet; update the branch (setup does when its worktree has no local changes) or leave out --stash"
    fi
    if (( STASH )); then
        say "The stash install is experimental: it has worked on one iPod touch 2nd generation on iOS 4.2.1, where VoiceOver works, also after a reboot, and has not been tried on other devices yet. It keeps an undo script on the device: to take VOT2G off again over SSH, run sh $undo, then killall SpringBoard."
        [[ -n $UNTESTED && ( $DEVICE != iPod2,1 || $OS != 4.2.1 ) ]] && say "$UNTESTED"
        ask_yn "Install VOT2G on top on the $(dev_name "$DEVICE") with the stash install, keeping apps and data and most of VOT2G on the data partition, after backing up every file it replaces?" yes \
            || { say "Not installed."; install_later; return 0; }
    else
        [[ -n $UNTESTED ]] && say "$UNTESTED"
        ask_yn "Install VOT2G on top on the $(dev_name "$DEVICE"), keeping apps and data, after backing up every file it replaces?" yes \
            || { say "Not installed."; install_later; return 0; }
    fi
    ssh_reachable "$PORT" > /dev/null || true   # keeps iproxy running for the install
    ssh_login "$PORT" "$(dev_name "$DEVICE")"
    [[ $? == 5 ]] && die "the $(dev_name "$DEVICE") refused the root password, so VOT2G was not installed and nothing was changed. Run setup again and type the password the device has (alpine unless it was changed), or give it as VOT2G_SSH_PASSWORD=<the password>."
    ssh_password
    if (( STASH )); then
        VOT2G_SSH_WRAP="$(lik_bin_dir "$SETUP_LIK_DIR")/sshpass -e" SSHPASS="$VOT2G_SSH_PASSWORD" \
            run bash "$live" --tar "$TAR" --device "$DEVICE" --os "$OS" --port "$PORT" --respring --stash \
            || die "the install stopped (see above). Do not run it again on your own. The undo script on the device takes off what was installed, over SSH: sh $undo (a copy is in $WT/backups/phone); anything it replaced is backed up there too, and a clean restore (--install restore) is the other way back."
    else
        VOT2G_SSH_WRAP="$(lik_bin_dir "$SETUP_LIK_DIR")/sshpass -e" SSHPASS="$VOT2G_SSH_PASSWORD" \
            run bash "$live" --tar "$TAR" --device "$DEVICE" --os "$OS" --port "$PORT" --respring \
            || die "the install stopped (see above). Do not run it again on your own: anything it replaced is backed up in $WT/backups/phone, and a clean restore (--install restore) is the way back."
    fi
    check_after_install
    if (( STASH )); then
        say "VOT2G is installed on top, most of it on the data partition. Turn VoiceOver on in Settings, General, Accessibility, or set Triple-click Home to VoiceOver. To take it off again over SSH: sh $undo, then killall SpringBoard."
    else
        say "VOT2G is installed on top. Turn VoiceOver on in Settings, General, Accessibility, or set Triple-click Home to VoiceOver."
    fi
}
# --install ipsw: Legacy iOS Kit's Misc Utilities, Create Custom IPSW (its mode custom-ipsw, which only
# its menus reach), started with --no-device and the jailbreak option on, builds the same custom IPSW
# a restore would, with the VOT2G hook adding the payload, and stops there. A later restore with the
# same payload and answers finds it by name and does not build it again.
build_ipsw() {
    if [[ $SETUP_DRY_RUN != 1 && ! -t 0 ]]; then die "the custom IPSW is made in Legacy iOS Kit's own menus, so it needs you at the keyboard"; fi
    local item="$OS" found
    # The menu lists a device's last version as "Latest iOS (<version>)", the others by number.
    [[ $OS == "$(dev_oses "$DEVICE" | awk '{print $NF}')" ]] && item="Latest iOS ($OS)"
    split_payload
    check_first_grow
    hand_off_tar
    say "Legacy iOS Kit opens next, with numbered menus. It is started without a device, so none needs to be connected, and with its jailbreak option already on, which VOT2G needs."
    say "Choose Misc Utilities, then Create Custom IPSW, then $item, then Create IPSW."
    [[ $DEVICE == iPod2,1 ]] && say "First it asks for the device's ECID, even without a device: type the ECID if you know it, or any number such as 0, because making the IPSW does not use it."
    say "It finds the firmware setup downloaded; if it says to select the target IPSW first, choose Download Target IPSW. If it asks yes or no questions, such as Hacktivate, press Return to take its default. When the IPSW is made, Legacy iOS Kit closes and setup continues."
    run bash "$WT/scripts/vot2g/run_restore.sh" --lik "$SETUP_LIK_DIR" --old-menu --jailbreak --no-device "--device=$DEVICE" \
        || die "Legacy iOS Kit stopped with an error (see above), so the custom IPSW was not made"
    if [[ $SETUP_DRY_RUN == 1 ]]; then
        note "[dry-run] look for the custom IPSW: $SETUP_LIK_DIR/$(custom_ipsw_glob "$DEVICE" "$OS" "<first 8 hex of the payload's SHA-1>")"
    else
        found="$(find_custom_ipsw "$SETUP_LIK_DIR" "$DEVICE" "$OS" "$IPSW_TAR")"
        if [[ -z $found ]]; then
            say "Setup found no custom IPSW for this payload in $SETUP_LIK_DIR (it looked for $(custom_ipsw_glob "$DEVICE" "$OS" "$(sha1_of "$IPSW_TAR" | cut -c 1-8)")). If Legacy iOS Kit closed before Create IPSW, run setup again with --install ipsw."
            return 0
        fi
        describe_custom_ipsw "$found" "$DEVICE" "$OS"
    fi
    (( ${#FB_ARGS[@]} )) && say "Every device restored from it sets up what you chose for the first boot by itself, at its first start."
    say "To restore $(article "$(dev_name "$DEVICE")") $(dev_name "$DEVICE") from it, connect the device and run ./setup.sh --device $DEVICE --os $OS --install restore: when the payload and your answers to Legacy iOS Kit are the same, Legacy iOS Kit says Found existing Custom IPSW, Skipping IPSW creation, and restores from this one$([[ -n $LANG_TAR ]] && echo ', and setup adds the other languages afterwards')."
    if [[ -n $LANG_TAR ]]; then
        say "It has the English payload: a device restored from it some other way starts in English. To add the other languages then, with that $(dev_name "$DEVICE") started, connected and answering over SSH, run: $(languages_command "$DEVICE" "$OS" "$LANG_TAR")"
    fi
}
case "$INSTALL" in
    none) say "VOT2G was not installed."; install_later ;;
    ipsw) build_ipsw ;;
    on-top|stash) install_on_top ;;
    jailbreak)
        [[ -n $UNTESTED ]] && say "$UNTESTED"
        if [[ $SETUP_DRY_RUN != 1 && ! -t 0 ]]; then die "the jailbreak runs in Legacy iOS Kit's own menus, so it needs you at the keyboard"; fi
        say "Legacy iOS Kit opens next, with numbered menus. Choose Jailbreak Device and follow its steps; it keeps your apps and data. When it is done and Legacy iOS Kit has closed, setup continues."
        run_in "$SETUP_LIK_DIR" ./restore.sh --old-menu || die "Legacy iOS Kit stopped with an error; nothing was installed"
        stop_iproxy
        if [[ $SETUP_DRY_RUN == 1 ]] || { detect_device; [[ $DET_MODE == Normal ]] && ssh_reachable "$PORT"; }; then
            install_on_top
        else
            say "The device does not answer over SSH yet. Install OpenSSH from Cydia on it, then run ./setup.sh --device $DEVICE --os $OS --install on-top."
        fi ;;
    restore)
        [[ -n $UNTESTED ]] && say "$UNTESTED"
        split_payload
        check_first_grow
        if ! ask_erase "A clean restore erases everything on the $(dev_name "$DEVICE") and puts iOS $OS with VOT2G on it."; then
            say "Not restored."; install_later
        else
            hand_off_tar
            say "Legacy iOS Kit opens next, with numbered menus and its jailbreak option already on, because VOT2G needs the jailbreak, so it does not ask about it. Choose Restore/Downgrade, then iOS $OS$([[ $OS == 4.2.1 ]] && echo ', listed as the latest iOS'). It builds the custom IPSW with VOT2G in it and restores the device."
            run bash "$WT/scripts/vot2g/run_restore.sh" --lik "$SETUP_LIK_DIR" --old-menu --jailbreak \
                || die "Legacy iOS Kit's restore stopped with an error (see above)"
            # An install on top (and so the jailbreak route) runs the first-boot job itself
            # (live_install.sh); after a restore, setup checks it, and adds the languages of a two-stage restore.
            if (( ${#FB_ARGS[@]} )) || [[ -n $LANG_TAR ]]; then
                after_restore "$DEVICE" "$PORT" "$OS" "$LANG_TAR" "$WT/scripts/vot2g/live_install.sh" ${FB_ARGS[@]+"${FB_ARGS[@]}"}
            fi
        fi ;;
esac

say "Setup finished: $(dev_name "$DEVICE"), iOS $OS, built from branch $BRANCH in $WT."

# ---------------------------------------------------------------- 9. sharing the verified build (opt-in)
# Only after a run that recorded a new verified build, and only for a record not shared yet. Nothing
# leaves this computer without the upload script showing it and asking first (or --upload-records --yes).
if (( UPLOAD && TESTING_OFF )) && [[ -z $NEW_RECORD ]]; then
    say "A build made with --testing-off is never recorded as verified, so there is nothing to share (--upload-records)."
elif (( UPLOAD )) && [[ $SETUP_DRY_RUN == 1 ]]; then
    note "[dry-run] with a new verified build, run setup/upload_records.py --only <its record>"
elif [[ -n $NEW_RECORD && -z $(record_field "$NEW_RECORD" uploaded) ]]; then
    UP_ARGS=(--only "$NEW_RECORD"); [[ $SETUP_ASSUME_YES == 1 ]] && UP_ARGS+=(--yes)
    if (( UPLOAD )) || { [[ $SETUP_ASSUME_YES != 1 ]] && ask_yn "Share this verified build's hashes with the VOT2G project, so others can compare their builds with it? The upload script shows exactly what it would send, without any of your paths or names, and asks again before sending. It needs the GitHub command gh, logged in, and opens a pull request." no; }; then
        if have python3; then
            python3 -I "$SETUP_HOME/setup/upload_records.py" "${UP_ARGS[@]}" \
                || say "The hashes were not shared (see above); setup itself is done. To try again later: python3 setup/upload_records.py --only $NEW_RECORD"
        else
            say "Sharing needs python3, which this computer does not have; setup itself is done."
        fi
    fi
fi
