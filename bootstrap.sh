#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G bootstrap: from a blank macOS or Linux machine (Windows through WSL) to a VoiceOver payload
# for iPhone OS 3.1.3 on the iPhone 2G (or, with --device, the iPhone 3G and iPod touch 1G and 2G), ready for a Legacy iOS Kit IPSW build (--vot2g) or a live install.
#
#   ./bootstrap.sh [options]
#
# Steps (each one is skipped when its result is already there; --force-firmware redoes the firmware):
#   1. dependencies       scripts/vot2g/deps.sh: package manager (Homebrew installed if none),
#                         git, curl, Python + .venv-vot2g, LLVM, JDK 21, Ghidra 12.1.4
#   2. Legacy iOS Kit     clone or update the latest LukeZGD/Legacy-iOS-Kit, add the VOT2G hooks
#                         to its restore.sh (scripts/vot2g/patch_restore.py) and verify them
#   3. firmware           scripts/vot2g/firmware.sh: Apple's 3GS and 2G 3.1.3 IPSWs, decrypted and
#                         extracted (vot/, tmp_rootfs/; never committed); with Touch Typing also the
#                         iPad 3.2 IPSW's VoiceOver (--ipad; Direct Touch Typing alone does not need it)
#   4. binaries           scripts/vot2g/build_all.sh: every VOT2G armv6 binary built from src/
#                         here (macOS with an armv6 linker)
#   5. decompilation      Ghidra headless over the 49 3GS binaries into build/ghidra (the build may
#                         already have done it; compared with analysis/ghidra where that exists)
#   6. optional parts     Touch Typing and Direct Touch Typing, two y/n questions asked before step 3
#                         (scripts/vot2g/components/touchtyping.sh). Touch Typing is the iPad's 3.2
#                         mode: it adds the iPad firmware and builds vot with VOT2G_TOUCH_TYPING=1.
#                         Direct Touch Typing (every key types on lift, as later iOS does; a VOT2G
#                         addition beyond 3.2) builds with VOT2G_DIRECT_TOUCH_TYPING=1 and needs no
#                         iPad firmware. With neither, vot is the exact 3GS port.
#                         SecureCharacter (the iPad's 3.2 secure-field sound) asks no question: only
#                         --secure-character yes adds it (the iPad firmware, and VOT2G_SECURE_CHARACTER=1
#                         for vot and UIKit.axbundle; scripts/vot2g/components/securecharacter.sh).
#                         Piezo earcons (iPod touch 1G only) ask no question either: only
#                         --piezo-earcons yes adds them (vot built with VOT2G_PIEZO_EARCONS=1, and
#                         VOT2G's buzzer dictionary in VoiceOverTouch.app; docs/piezo-earcons.md).
#                         Braille Screen Input, a third y/n question asked at the same time
#                         (scripts/vot2g/components/braillescreeninput.sh): typing braille on the
#                         screen, as iOS 8 added; a VOT2G addition built with
#                         VOT2G_BRAILLE_SCREEN_INPUT=1, needing no extra firmware. Without it, vot
#                         is as it would be without the question.
#   7. payload            scripts/vot2g/payload.py: build/ipsw/vot2g.tar, every language by default
#   8. hand-off           the tar goes to <Legacy iOS Kit>/build/ipsw/vot2g.tar; prints what to run
#
# Options:
#   --device MODEL         the device it is for: iPhone1,1 (iPhone 2G, the default), iPhone1,2 (iPhone 3G),
#                          iPod1,1 or iPod2,1 (iPod touch 1st or 2nd generation). On 3.1.3 the iPhone 3G
#                          takes the iPhone 2G build and the iPod touch 2G the iPod touch 1G build
#                          (docs/ipod1g-313.md); for a device other than the iPhone 2G its own 3.1.3
#                          IPSW is fetched too (its SpringBoard plists; Legacy iOS Kit restores it)
#   --ipsw-target FILE     your own copy of that device's 3.1.3 IPSW (SHA-1 checked)
#   --lik-dir DIR          Legacy iOS Kit checkout (default: ./Legacy-iOS-Kit here)
#   --no-update-lik        do not git pull an existing Legacy iOS Kit checkout
#   --ipsw-3gs FILE        your own iPhone2,1_3.1.3_7E18_Restore.ipsw (SHA-1 checked)
#   --ipsw-2g FILE         your own iPhone1,1_3.1.3_7E18_Restore.ipsw (SHA-1 checked)
#   --ipsw-dir DIR         where downloaded IPSWs go (default: vot/ipsw)
#   --force-firmware       decrypt and extract again
#   --skip-decompile       skip step 5 (it needs Ghidra and takes a while)
#   --testing-off          build without any of the checks, for a faster build: no decompilation of the 49 3GS
#                          binaries (step 5, and the build's own copy for its checks), no 3GS headers, no parity
#                          or static checks after each build script, and no Zoom or Voice Control checks or
#                          emulation tests. What the build itself needs still runs (the voiced decompilation that
#                          seeds its translation, every compile, link and translation), so the payload is the
#                          same as a full build's. The checks are what stop a broken build from going onto a
#                          device; setup.sh never records such a build as verified
#   --decompile-jobs N     parallel Ghidra workers (default 4)
#   --english-only         payload with English only (about 9 MiB instead of 48 MiB)
#   --lproj LIST / --tts LIST   choose languages: .lproj names (English,French,...) and voices (en-US,fr-FR,...)
#   --touch-typing yes|no  answer the Touch Typing question up front
#   --direct-touch-typing yes|no  answer the Direct Touch Typing question up front
#   --secure-character yes|no  add SecureCharacter, the iPad's 3.2 sound for typing into password fields
#                          (default no; it is not asked; needs the iPad firmware, like Touch Typing)
#   --piezo-earcons yes|no every VoiceOver sound also on the iPod touch 1st generation's piezo buzzer
#                          (default no; only with --device iPod1,1, refused for any other device)
#   --braille-screen-input yes|no  answer the Braille Screen Input question up front
#   --ipsw-ipad FILE       your own iPad1,1_3.2_7B367 or iPad1,1_3.2.2_7B500 IPSW for Touch Typing or
#                          SecureCharacter (SHA-1 checked)
#   --triple-click yes|no  Triple-click Home set to toggle VoiceOver from the first boot (default no)
#   --voiceover-on yes|no  VoiceOver already running at the first boot after the restore or install (default no)
#                          Either one adds a small first-boot job to the payload (scripts/vot2g/build_firstboot.sh,
#                          src/firstboot/vot2g_firstboot.c). It runs once and only sets what is not set yet, so
#                          settings already on the device are kept. With both no the payload is unchanged.
#   --zoom yes|no          EXPERIMENTAL, default no: add Zoom (docs/zoom-313.md). ZoomTouch, the SpringBoard plug-in
#                          that magnifies the screen, translated from the 3GS's own (ARMv7 to ARMv6, no source
#                          rewrite), and Settings > General > Accessibility with its Zoom row shown. Not yet
#                          tried on a phone: a bad ZoomTouch could crash SpringBoard once Zoom is turned on.
#                          With no, the payload is exactly what it is without the option.
#   --voice-control yes|no EXPERIMENTAL, default no: add Voice Control (docs/voicecontrol-313.md): hold Home and
#                          speak ("play songs", "call Mom" on the iPhones). The 3GS's full VoiceServices and its
#                          recognition plug-ins, translated from the 3GS's own (ARMv7 to ARMv6, no source rewrite),
#                          replace VOT2G's speech-only VoiceServices; the firmware step also downloads Apple's
#                          iPod touch 3G 3.1.3 IPSW (and, for the iPhones, the iPhone 3GS 3.1.2 one) for their
#                          second copies of those libraries. Not for the iPod touch 1G (no microphone). Not yet
#                          tried on a phone. With no, the payload is exactly what it is without the option.
#   --measure              also measure the partition's free space with the real merge (scripts/vot2g/measure_partition.sh)
#   --skip-deps            do not install anything (you manage the tools yourself)
#   --yes                  take the default answer to every question (non-interactive)
#   --dry-run              print what would run; change nothing
#   -h, --help
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for f in scripts/vot2g/lib.sh scripts/vot2g/deps.sh scripts/vot2g/firmware.sh scripts/vot2g/firmware.conf \
         scripts/vot2g/payload.py scripts/vot2g/patch_restore.py scripts/vot2g/restore_hooks.sh; do
    [[ -f $HERE/$f ]] || { echo "STOPPED: $f is missing; this VOT2G checkout is incomplete (git pull, or use the branch that has scripts/vot2g/)." >&2; exit 1; }
done
export VOT2G_REPO="$HERE"
# shellcheck source=scripts/vot2g/lib.sh
source "$HERE/scripts/vot2g/lib.sh"

DEVICE=iPhone1,1; IPSW_TARGET=""; LIK_DIR="$HERE/Legacy-iOS-Kit"; UPDATE_LIK=1; IPSW_3GS=""; IPSW_2G=""; IPSW_IPAD=""; IPSW_DIR="$HERE/vot/ipsw"; FORCE_FW=0
DECOMPILE=1; JOBS=4; PAYLOAD_ARGS=(); TOUCH_TYPING=""; DIRECT_TOUCH_TYPING=""; SECURE_CHARACTER=no; BRAILLE_SCREEN_INPUT=""; MEASURE=0; SKIP_DEPS=0
PIEZO_EARCONS=no
TRIPLE_CLICK=no; VOICEOVER_ON=no; ZOOM=no; VOICE_CONTROL=no; TESTING_OFF=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --device) DEVICE="$2"; shift 2 ;;
        --ipsw-target) IPSW_TARGET="$2"; shift 2 ;;
        --lik-dir) LIK_DIR="$2"; shift 2 ;;
        --no-update-lik) UPDATE_LIK=0; shift ;;
        --ipsw-3gs) IPSW_3GS="$2"; shift 2 ;;
        --ipsw-2g) IPSW_2G="$2"; shift 2 ;;
        --ipsw-dir) IPSW_DIR="$2"; shift 2 ;;
        --force-firmware) FORCE_FW=1; shift ;;
        --skip-decompile) DECOMPILE=0; shift ;;
        --testing-off) TESTING_OFF=1; DECOMPILE=0; shift ;;
        --decompile-jobs) JOBS="$2"; shift 2 ;;
        --english-only) PAYLOAD_ARGS+=(--english-only); shift ;;
        --lproj) PAYLOAD_ARGS+=(--lproj "$2"); shift 2 ;;
        --tts) PAYLOAD_ARGS+=(--tts "$2"); shift 2 ;;
        --touch-typing) TOUCH_TYPING="$2"; shift 2 ;;
        --direct-touch-typing) DIRECT_TOUCH_TYPING="$2"; shift 2 ;;
        --secure-character) SECURE_CHARACTER="$2"; shift 2 ;;
        --piezo-earcons) PIEZO_EARCONS="$2"; shift 2 ;;
        --braille-screen-input) BRAILLE_SCREEN_INPUT="$2"; shift 2 ;;
        --ipsw-ipad) IPSW_IPAD="$2"; shift 2 ;;
        --triple-click) TRIPLE_CLICK="$2"; shift 2 ;;
        --voiceover-on) VOICEOVER_ON="$2"; shift 2 ;;
        --zoom) ZOOM="$2"; shift 2 ;;
        --voice-control) VOICE_CONTROL="$2"; shift 2 ;;
        --measure) MEASURE=1; shift ;;
        --skip-deps) SKIP_DEPS=1; shift ;;
        --yes|-y) VOT2G_ASSUME_YES=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1 (./bootstrap.sh --help)" ;;
    esac
done
case "$TOUCH_TYPING" in ""|yes|no) ;; *) die "--touch-typing takes yes or no" ;; esac
case "$DIRECT_TOUCH_TYPING" in ""|yes|no) ;; *) die "--direct-touch-typing takes yes or no" ;; esac
case "$SECURE_CHARACTER" in yes|no) ;; *) die "--secure-character takes yes or no" ;; esac
case "$PIEZO_EARCONS" in yes|no) ;; *) die "--piezo-earcons takes yes or no" ;; esac
case "$BRAILLE_SCREEN_INPUT" in ""|yes|no) ;; *) die "--braille-screen-input takes yes or no" ;; esac
case "$TRIPLE_CLICK" in yes|no) ;; *) die "--triple-click takes yes or no" ;; esac
case "$VOICEOVER_ON" in yes|no) ;; *) die "--voiceover-on takes yes or no" ;; esac
case "$ZOOM" in yes|no) ;; *) die "--zoom takes yes or no" ;; esac
case "$VOICE_CONTROL" in yes|no) ;; *) die "--voice-control takes yes or no" ;; esac
[[ $VOICE_CONTROL == no || $DEVICE != iPod1,1 ]] || die "--voice-control yes is not for the iPod touch 1G (iPod1,1): it has no microphone"
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || die "--decompile-jobs takes a number"
# Which build the device takes on 3.1.3 (docs/ipod1g-313.md): the second generation reuses the first's.
case "$DEVICE" in
    iPhone1,1|iPhone1,2) BUILD_DEVICE=iPhone1,1 ;;
    iPod1,1|iPod2,1) BUILD_DEVICE=iPod1,1 ;;
    *) die "--device takes iPhone1,1, iPhone1,2, iPod1,1 or iPod2,1" ;;
esac
# The piezo earcons are for the iPod touch 1st generation only (Stephen, 2026-12-01): the iPod touch 2G
# takes the same build but has a speaker and no piezo, and the iPhones have none.
if [[ $PIEZO_EARCONS == yes && $DEVICE != iPod1,1 ]]; then
    case "$DEVICE" in iPhone1,1) dname="iPhone 2G" ;; iPhone1,2) dname="iPhone 3G" ;; iPod2,1) dname="iPod touch 2nd generation" ;; *) dname="$DEVICE" ;; esac
    die "The piezo earcons are only for the iPod touch 1st generation (--device iPod1,1), not the $dname, so nothing was built. Run again without --piezo-earcons."
fi
[[ -n $IPSW_TARGET && $IPSW_TARGET != /* ]] && IPSW_TARGET="$PWD/$IPSW_TARGET"
[[ -z $IPSW_TARGET || $DEVICE != iPhone1,1 ]] || die "--ipsw-target is for the other devices; the iPhone 2G's IPSW is --ipsw-2g"
export VOT2G_DRY_RUN VOT2G_ASSUME_YES
[[ $LIK_DIR == /* ]] || LIK_DIR="$PWD/$LIK_DIR"
LOGS="$HERE/build/bootstrap"; [[ $VOT2G_DRY_RUN == 1 ]] || mkdir -p "$LOGS"
detect_platform
START=$(date +%s)
echo "VOT2G bootstrap on $VOT2G_OS $VOT2G_ARCH$([[ $VOT2G_WSL == 1 ]] && echo ' (WSL)'), $(date)$([[ $VOT2G_DRY_RUN == 1 ]] && echo ', DRY RUN: nothing will change')"
echo "  VOT2G repo:     $HERE ($(git -C "$HERE" log --oneline -1 2>/dev/null || echo 'not a git checkout'))"
echo "  Legacy iOS Kit: $LIK_DIR"
echo "  Device:         $DEVICE$([[ $BUILD_DEVICE != "$DEVICE" ]] && echo " (takes the $BUILD_DEVICE build)")"
[[ $PIEZO_EARCONS == yes ]] && echo "  Add-on:         piezo earcons (every VoiceOver sound also on the buzzer)"
[[ $ZOOM == yes ]] && echo "  Zoom:           yes (EXPERIMENTAL, not yet tried on a phone; docs/zoom-313.md)"
[[ $VOICE_CONTROL == yes ]] && echo "  Voice Control:  yes (EXPERIMENTAL, not yet tried on a phone; docs/voicecontrol-313.md)"
(( TESTING_OFF )) && warn "--testing-off: the build runs without any of its checks, and the checks are what stop a broken build from going onto a device"

# A step's log goes to build/bootstrap/<name>.log; on failure the end of it is shown.
logged() { # <name> <cmd...>
    local name="$1"; shift
    if [[ $VOT2G_DRY_RUN == 1 ]]; then run "$@"; return 0; fi
    if "$@" > "$LOGS/$name.log" 2>&1; then return 0; fi
    echo "---- last lines of build/bootstrap/$name.log:"; tail -25 "$LOGS/$name.log"; return 1
}

# ---------------------------------------------------------------- 1. dependencies
step "1/8 Dependencies"
if (( SKIP_DEPS )); then
    info "skipped (--skip-deps)"
else
    deps_args=()
    [[ $VOT2G_ASSUME_YES == 1 ]] && deps_args+=(--yes)
    # Ghidra is needed for step 5, and for the build when the repository does not carry the
    # decompiled files (the public one does not).
    (( DECOMPILE )) || [[ ! -f $HERE/analysis/emu/voiced.c || ! -d $HERE/analysis/ghidra ]] || deps_args+=(--no-ghidra)
    bash "$HERE/scripts/vot2g/deps.sh" ${deps_args[@]+"${deps_args[@]}"} || die "installing the dependencies failed (see above)"
fi
# Tool locations found by deps.sh (JAVA_HOME, GHIDRA_HEADLESS, LLVM_OBJDUMP, VOT2G_PYTHON).
# shellcheck disable=SC1091
[[ -f $HERE/build/vot2g-env.sh ]] && source "$HERE/build/vot2g-env.sh"
for t in git curl python3; do
    have "$t" || [[ $VOT2G_DRY_RUN == 1 ]] || die "$t is not installed (run without --skip-deps, or install it)"
done
python3_ok || [[ $VOT2G_DRY_RUN == 1 ]] || die "Python 3.8 or newer is needed"

# ---------------------------------------------------------------- 2. Legacy iOS Kit
step "2/8 Legacy iOS Kit (latest, with the VOT2G hooks)"
if [[ -d $LIK_DIR/.git ]]; then
    if py "$HERE/scripts/vot2g/patch_restore.py" --check "$LIK_DIR/restore.sh" > /dev/null 2>&1; then
        run py "$HERE/scripts/vot2g/patch_restore.py" --unpatch "$LIK_DIR/restore.sh" > /dev/null
    fi
    if (( UPDATE_LIK )); then
        if [[ -n "$(git -C "$LIK_DIR" status --porcelain --untracked-files=no 2>/dev/null)" ]]; then
            warn "$LIK_DIR has local changes; not updating it (--no-update-lik to silence this)"
        else
            info "updating Legacy iOS Kit (git pull)"
            run git -C "$LIK_DIR" pull --ff-only || warn "git pull failed; continuing with the current Legacy iOS Kit"
        fi
    fi
elif [[ -f $LIK_DIR/restore.sh ]]; then
    warn "$LIK_DIR is a Legacy iOS Kit without git; using it as it is (Legacy iOS Kit itself prefers a git clone)"
else
    info "cloning https://github.com/LukeZGD/Legacy-iOS-Kit (Legacy iOS Kit's own recommended way: git clone --filter=blob:none)"
    run git clone --filter=blob:none https://github.com/LukeZGD/Legacy-iOS-Kit "$LIK_DIR" || die "git clone of Legacy iOS Kit failed"
fi
run mkdir -p "$LIK_DIR/scripts/vot2g" "$LIK_DIR/build/ipsw"
run cp -f "$HERE/scripts/vot2g/restore_hooks.sh" "$LIK_DIR/scripts/vot2g/restore_hooks.sh"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    run py "$HERE/scripts/vot2g/patch_restore.py" "$LIK_DIR/restore.sh"
else
    py "$HERE/scripts/vot2g/patch_restore.py" "$LIK_DIR/restore.sh" \
        || die "the VOT2G hooks do not fit this Legacy iOS Kit's restore.sh (it changed upstream). Report it with the message above; meanwhile --no-update-lik keeps an older checkout."
    py "$HERE/scripts/vot2g/patch_restore.py" --check "$LIK_DIR/restore.sh" > /dev/null && bash -n "$LIK_DIR/restore.sh" \
        || die "$LIK_DIR/restore.sh is not usable after patching"
    ok "restore.sh patched and verified ($(git -C "$LIK_DIR" log --oneline -1 2>/dev/null || echo 'no git'))"
    [[ -x "$(lik_bin_dir "$LIK_DIR")/hfsplus" ]] || die "Legacy iOS Kit's tools are missing in $(lik_bin_dir "$LIK_DIR")"
fi
LIK_BIN="$(lik_bin_dir "$LIK_DIR")"
export LDID="${LDID:-$LIK_BIN/ldid}"

# Touch Typing changes the firmware step (the iPad's VoiceOver) and the build (VOT2G_TOUCH_TYPING=1),
# and Direct Touch Typing the build (VOT2G_DIRECT_TOUCH_TYPING=1), so both are decided here; step 6
# then only checks them (scripts/vot2g/components/touchtyping.sh).
TT_COMPONENT="$HERE/scripts/vot2g/components/touchtyping.sh"
if [[ -f $TT_COMPONENT && -z $TOUCH_TYPING ]]; then
    if ask "Add $(bash "$TT_COMPONENT" describe)?" 0; then TOUCH_TYPING=yes; else TOUCH_TYPING=no; fi
fi
if [[ -f $TT_COMPONENT && -z $DIRECT_TOUCH_TYPING ]]; then
    if ask "Add $(bash "$TT_COMPONENT" describe-direct)?" 0; then DIRECT_TOUCH_TYPING=yes; else DIRECT_TOUCH_TYPING=no; fi
fi
# Braille Screen Input changes the build (VOT2G_BRAILLE_SCREEN_INPUT=1), so it is decided here too;
# step 6 only checks it (scripts/vot2g/components/braillescreeninput.sh).
BSI_COMPONENT="$HERE/scripts/vot2g/components/braillescreeninput.sh"
if [[ -f $BSI_COMPONENT && -z $BRAILLE_SCREEN_INPUT ]]; then
    if ask "Add $(bash "$BSI_COMPONENT" describe)?" 0; then BRAILLE_SCREEN_INPUT=yes; else BRAILLE_SCREEN_INPUT=no; fi
fi
[[ -z $TOUCH_TYPING ]] && TOUCH_TYPING=no
[[ -z $DIRECT_TOUCH_TYPING ]] && DIRECT_TOUCH_TYPING=no
[[ -z $BRAILLE_SCREEN_INPUT ]] && BRAILLE_SCREEN_INPUT=no
PAYLOAD_ARGS+=(--device "$BUILD_DEVICE")
# The iPod touch build patches N45AP, read from the device's own firmware (the 3GS has none).
[[ $BUILD_DEVICE == iPod1,1 ]] && PAYLOAD_ARGS+=(--target-rootfs "$HERE/vot/target/${DEVICE}_3.1.3")
PAYLOAD_ARGS+=(--touch-typing "$TOUCH_TYPING" --direct-touch-typing "$DIRECT_TOUCH_TYPING" --secure-character "$SECURE_CHARACTER")
PAYLOAD_ARGS+=(--piezo-earcons "$PIEZO_EARCONS")
# The first-boot choices are passed only when on, so a payload without them is made exactly as before.
[[ $TRIPLE_CLICK == yes ]] && PAYLOAD_ARGS+=(--triple-click yes)
[[ $VOICEOVER_ON == yes ]] && PAYLOAD_ARGS+=(--voiceover-on yes)
# Zoom likewise: only --zoom yes is passed on (build/zoom, scripts/vot2g/build_zoom.sh).
[[ $ZOOM == yes ]] && PAYLOAD_ARGS+=(--zoom yes)
# Voice Control likewise, with the device itself (VoiceDial and the plist that gets "voice-control" depend on it).
[[ $VOICE_CONTROL == yes ]] && PAYLOAD_ARGS+=(--voice-control yes --model "$DEVICE")
[[ -n $IPSW_IPAD && $IPSW_IPAD != /* ]] && IPSW_IPAD="$PWD/$IPSW_IPAD"

# ---------------------------------------------------------------- 3. firmware
step "3/8 Apple firmware (decrypted and extracted locally; never committed)"
fw_args=(--lik "$LIK_DIR" --ipsw-dir "$IPSW_DIR")
if [[ $TOUCH_TYPING == yes || $SECURE_CHARACTER == yes ]]; then
    fw_args+=(--ipad)
    [[ -n $IPSW_IPAD ]] && fw_args+=(--ipsw-ipad "$IPSW_IPAD")
fi
[[ -n $IPSW_3GS ]] && fw_args+=(--ipsw-3gs "$IPSW_3GS")
[[ -n $IPSW_2G ]] && fw_args+=(--ipsw-2g "$IPSW_2G")
if [[ $DEVICE != iPhone1,1 ]]; then
    fw_args+=(--target "$DEVICE")
    [[ -n $IPSW_TARGET ]] && fw_args+=(--ipsw-target "$IPSW_TARGET")
fi
# Voice Control: the iPod touch 3G 3.1.3 cache, and for the iPhones the 3GS 3.1.2 one (VoiceDial).
if [[ $VOICE_CONTROL == yes ]]; then
    fw_args+=(--voice-control)
    [[ $DEVICE == iPhone1,* ]] && fw_args+=(--voicedial)
fi
(( FORCE_FW )) && fw_args+=(--force)
[[ $VOT2G_DRY_RUN == 1 ]] && fw_args+=(--dry-run)
bash "$HERE/scripts/vot2g/firmware.sh" "${fw_args[@]}" || die "the firmware step failed (see above)"

# ---------------------------------------------------------------- 4. binaries
step "4/8 VOT2G's armv6 binaries"
# The public repository always builds from source (Stephen, 2026-11-29): no VOT2G binary is handed
# out prebuilt, and build_all.sh's stamp makes payload.py refuse anything this run did not build.
export LDID VOT2G_PYTHON="${VOT2G_PYTHON:-$HERE/.venv-vot2g/bin/python}" VOT2G_DECOMPILE_JOBS="$JOBS"
if [[ $TOUCH_TYPING == yes ]]; then export VOT2G_TOUCH_TYPING=1; else unset VOT2G_TOUCH_TYPING; fi
if [[ $DIRECT_TOUCH_TYPING == yes ]]; then export VOT2G_DIRECT_TOUCH_TYPING=1; else unset VOT2G_DIRECT_TOUCH_TYPING; fi
if [[ $SECURE_CHARACTER == yes ]]; then export VOT2G_SECURE_CHARACTER=1; else unset VOT2G_SECURE_CHARACTER; fi
if [[ $PIEZO_EARCONS == yes ]]; then export VOT2G_PIEZO_EARCONS=1; else unset VOT2G_PIEZO_EARCONS; fi
if [[ $BRAILLE_SCREEN_INPUT == yes ]]; then export VOT2G_BRAILLE_SCREEN_INPUT=1; else unset VOT2G_BRAILLE_SCREEN_INPUT; fi
if [[ $ZOOM == yes ]]; then export VOT2G_ZOOM=1; else unset VOT2G_ZOOM; fi   # build_all.sh then runs build_zoom.sh
if [[ $VOICE_CONTROL == yes ]]; then export VOT2G_VOICE_CONTROL=1; else unset VOT2G_VOICE_CONTROL; fi   # and build_voicecontrol.sh
# --testing-off: build_all.sh, the build scripts, build_zoom.sh and build_voicecontrol.sh skip their checks.
if (( TESTING_OFF )); then export VOT2G_TESTING_OFF=1; else unset VOT2G_TESTING_OFF; fi
MODE=source
# The committed prebuilt vot has no piezo earcons; they need a build from source.
[[ $PIEZO_EARCONS == no || $MODE == source ]] \
    || die "The piezo earcons need vot built from source on this machine, which is not possible here (above), so nothing was packed. Run again without --piezo-earcons, or on a Mac that can build."
if [[ $MODE == source ]]; then
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        bash "$HERE/scripts/vot2g/build_all.sh" --dry-run || die "the build step failed"
    else
        bash "$HERE/scripts/vot2g/build_all.sh" || die "building VOT2G from source failed (see above; logs in build/bootstrap/)"
    fi
fi

# ---------------------------------------------------------------- 5. decompilation
step "5/8 Decompilation (Ghidra headless)"
if (( TESTING_OFF )); then
    info "skipped (--testing-off: only the checks read it)"
elif (( ! DECOMPILE )); then
    info "skipped (--skip-decompile)"
elif [[ $VOT2G_DRY_RUN != 1 && -s $HERE/build/ghidra/INDEX.txt && $FORCE_FW == 0 ]]; then
    ok "already done: build/ghidra/INDEX.txt ($(sed -n 's/^Targets succeeded: *//p' "$HERE/build/ghidra/INDEX.txt") targets)"
else
    info "49 binaries, $JOBS parallel workers, into build/ghidra (log: build/bootstrap/decompile.log); this takes a while"
    VO2G_ROOT="$HERE" VOT2G_GHIDRA_OUT="$HERE/build/ghidra" logged decompile py "$HERE/scripts/decompile_all.py" "$JOBS" \
        || die "the decompilation failed (Ghidra and JDK 21 from step 1; --skip-decompile to leave it out)"
    [[ $VOT2G_DRY_RUN == 1 ]] || tail -1 "$LOGS/decompile.log" | sed 's/^/    /'
    if [[ $VOT2G_DRY_RUN != 1 && -d $HERE/analysis/ghidra ]]; then   # only the private repository has a committed copy
        same=0; total=0
        while IFS= read -r f; do
            total=$((total + 1)); cmp -s "$f" "$HERE/analysis/ghidra/${f#"$HERE"/build/ghidra/}" && same=$((same + 1))
        done < <(find "$HERE/build/ghidra" -name '*.c')
        info "$same of $total decompiled files are identical to the committed analysis/ghidra"
    fi
fi

# ---------------------------------------------------------------- 6. optional parts
step "6/8 Optional parts"
for c in "$HERE"/scripts/vot2g/components/*.sh; do
    [[ -f $c ]] || continue
    name="$(basename "$c" .sh)"; desc="$(bash "$c" describe)"
    want=""
    if [[ $name == touchtyping ]]; then
        want=no; [[ $TOUCH_TYPING == yes || $DIRECT_TOUCH_TYPING == yes ]] && want=yes
    elif [[ $name == securecharacter ]]; then
        want="$SECURE_CHARACTER"   # only --secure-character yes; no question (yet)
    elif [[ $name == braillescreeninput ]]; then
        want=$BRAILLE_SCREEN_INPUT
    elif ask "Add $desc?" 0; then want=yes; else want=no; fi
    if [[ $want == yes ]]; then
        VOT2G_LIK_DIR="$LIK_DIR" VOT2G_IPSW_DIR="$IPSW_DIR" VOT2G_IPSW_IPAD="$IPSW_IPAD" bash "$c" run; rc=$?
        case $rc in
            0) ok "$name added" ;;
            2) info "$name: not implemented yet, continuing without it" ;;
            *) die "$name failed (exit $rc)" ;;
        esac
    else
        info "$name: no"
    fi
done

# ---------------------------------------------------------------- 7. payload
step "7/8 Payload tar (${PAYLOAD_ARGS[*]:-every language})"
TAR="$HERE/build/ipsw/vot2g.tar"
logged payload-report py "$HERE/scripts/vot2g/payload.py" report -v ${PAYLOAD_ARGS[@]+"${PAYLOAD_ARGS[@]}"} || die "payload.py report failed"
[[ $VOT2G_DRY_RUN == 1 ]] || sed -n '1,8p' "$LOGS/payload-report.log" | sed 's/^/    /'
run py "$HERE/scripts/vot2g/payload.py" tar --out "$TAR" ${PAYLOAD_ARGS[@]+"${PAYLOAD_ARGS[@]}"} || die "payload.py tar failed"

# ---------------------------------------------------------------- 8. hand-off
step "8/8 Hand-off to Legacy iOS Kit"
run cp -f "$TAR" "$LIK_DIR/build/ipsw/vot2g.tar"
# The languages of an earlier two-stage restore (setup.sh puts them there) do not belong to this payload.
run rm -f "${LIK_DIR:?}/build/ipsw/vot2g-languages.tar"
# Which device and version the payload is for: restore_hooks.sh refuses a restore of anything else.
run_sh "echo '$DEVICE 3.1.3' > '$LIK_DIR/build/ipsw/vot2g.target'"
ok "payload at $LIK_DIR/build/ipsw/vot2g.tar (where restore.sh --vot2g looks), for $DEVICE on 3.1.3"
# The device's own IPSW next to restore.sh, where Legacy iOS Kit looks for it first, so it is not
# downloaded twice (a hard link where possible).
# shellcheck source=scripts/vot2g/firmware.conf
source "$HERE/scripts/vot2g/firmware.conf"
fw_target "$DEVICE" 3.1.3
T_IPSW="$IPSW_DIR/$FW_T_FILE"
[[ $DEVICE == iPhone1,1 && -n $IPSW_2G ]] && T_IPSW="$IPSW_2G"
[[ $DEVICE != iPhone1,1 && -n $IPSW_TARGET ]] && T_IPSW="$IPSW_TARGET"
if [[ $VOT2G_DRY_RUN == 1 || -s $T_IPSW ]] && [[ ! -s $LIK_DIR/$FW_T_FILE ]]; then
    run ln -f "$T_IPSW" "$LIK_DIR/$FW_T_FILE" 2>/dev/null || run cp -f "$T_IPSW" "$LIK_DIR/$FW_T_FILE"
fi
if (( MEASURE )); then
    bash "$HERE/scripts/vot2g/measure_partition.sh" --lik "$LIK_DIR" --tar "$TAR" | grep -E 'Measuring|RESULT|STOPPED' | sed 's/^/    /'
fi
echo
echo "BOOTSTRAP DONE in $(( $(date +%s) - START )) s. Next, with the $DEVICE connected (setup.sh offers both):"
(( TESTING_OFF )) && echo "  Built with --testing-off: none of the checks ran, so nothing has checked this payload before it goes onto a device."
echo "  IPSW route (restores the phone, erasing it):"
echo "      scripts/vot2g/run_restore.sh"
echo "    then in Legacy iOS Kit: Restore/Downgrade, iOS 3.1.3, and answer Y to the jailbreak option."
echo "    It builds ...CustomJ...-VOT2G-<hash>.ipsw with the payload (and Legacy iOS Kit's usual partition expansion)."
echo "  Live route (phone already restored and jailbroken by Legacy iOS Kit, OpenSSH on):"
echo "      iproxy 2222 22 &   then   scripts/vot2g/live_install.sh --device $DEVICE --respring"
