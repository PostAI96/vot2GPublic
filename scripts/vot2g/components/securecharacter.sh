#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Optional VOT2G component: SecureCharacter, from the iPad's iPhone OS 3.2 VoiceOver
# (docs/securecharacter-plan.md). Typing into a secure (password) field plays the iPad's secure
# character sound instead of speaking each character.
#
# Every scripts/vot2g/components/<name>.sh answers two commands for bootstrap.sh:
#   <name>.sh describe   one line describing it
#   <name>.sh run        do the work; exit 0 when done, 2 when not implemented (bootstrap goes on),
#                        anything else is a failure
# bootstrap.sh runs this one only with --secure-character yes (it asks no question for it), and
# exports VOT2G_REPO, VOT2G_LIK_DIR, VOT2G_IPSW_DIR and VOT2G_DRY_RUN to it, and VOT2G_IPSW_IPAD when
# --ipsw-ipad was given.
#
# SecureCharacter is VOT2G's own reimplementation in src/UIKitAX (the announcement) and
# src/VoiceOverTouch (the sound, and silence for the typed character), built only with
# VOT2G_SECURE_CHARACTER=1 (src/include/VOT2GSecureCharacter.h); nothing of Apple's is in the
# repository. What "run" makes sure of:
#   1. the iPad's VoiceOverTouch.app, with Sounds/SecureCharacter.aiff, is extracted from the user's
#      own iPad1,1 IPSW, 3.2 (7B367, downloaded from Apple) or 3.2.2 (7B500, --ipsw-ipad):
#      scripts/vot2g/firmware.sh --ipad-only;
#   2. the staged vot and UIKit.axbundle were both built with SecureCharacter and passed
#      scripts/m5/check_vot.sh and check_uikit_ax.sh; if not, it rebuilds both that way
#      (scripts/m5/build_vot.sh, keeping the typing modes and Braille Screen Input the staged vot has, and
#      scripts/m5/build_uikit_ax.sh) and renews the build stamp. bootstrap.sh exports
#      VOT2G_SECURE_CHARACTER=1 before its build step, so there they are already built and this only
#      checks;
#   3. scripts/vot2g/payload.py then adds the iPad's Sounds/SecureCharacter.aiff to the payload.
set -uo pipefail
case "${1:-}" in
    describe)
        echo "SecureCharacter from the iPad's iPhone OS 3.2 VoiceOver (a sound instead of each character typed into a password field; needs Apple's iPad 3.2 IPSW, about 457 MiB)" ;;
    run)
        # shellcheck source=scripts/vot2g/lib.sh
        source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
        # shellcheck source=scripts/vot2g/firmware.conf
        source "$VOT2G_LIB_DIR/firmware.conf"
        R="$VOT2G_REPO"
        APP="System/Library/CoreServices/VoiceOverTouch.app"
        SOUND="$R/vot/ipad_3.2/$FW_IPAD_SOUND"
        if [[ ! -f $SOUND || -n ${VOT2G_IPSW_IPAD:-} ]]; then
            [[ -n ${VOT2G_LIK_DIR:-} ]] || die "SecureCharacter needs Legacy iOS Kit's tools to read the iPad firmware (set VOT2G_LIK_DIR)"
            fw=(--lik "$VOT2G_LIK_DIR" --ipad-only)
            [[ -n ${VOT2G_IPSW_DIR:-} ]] && fw+=(--ipsw-dir "$VOT2G_IPSW_DIR")
            [[ -n ${VOT2G_IPSW_IPAD:-} ]] && fw+=(--ipsw-ipad "$VOT2G_IPSW_IPAD")
            [[ $VOT2G_DRY_RUN == 1 ]] && fw+=(--dry-run)
            bash "$R/scripts/vot2g/firmware.sh" "${fw[@]}" || die "SecureCharacter: the iPad firmware step failed (above)"
        fi
        STAGED_VOT="$R/stage/rootfs/$APP/vot"
        STAGED_UIKIT="$R/stage/rootfs/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit"
        # The typing modes the staged vot has (VOT2G_TOUCH_TYPING / VOT2G_DIRECT_TOUCH_TYPING win when set).
        MODES="$( [[ -f $STAGED_VOT ]] && strings -a "$STAGED_VOT" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
        TT="${VOT2G_TOUCH_TYPING:-}"; DT="${VOT2G_DIRECT_TOUCH_TYPING:-}"
        [[ -z $TT ]] && { [[ " $MODES " == *" touch "* ]] && TT=1 || TT=0; }
        [[ -z $DT ]] && { [[ " $MODES " == *" direct "* ]] && DT=1 || DT=0; }
        # And Braille Screen Input and piezo earcons as the staged vot has them.
        BSI="${VOT2G_BRAILLE_SCREEN_INPUT:-}"
        [[ -z $BSI ]] && { [[ -f $STAGED_VOT ]] && grep -q -a 'VOT2G braille screen input: ' "$STAGED_VOT" && BSI=1 || BSI=0; }
        PZ="${VOT2G_PIEZO_EARCONS:-}"
        [[ -z $PZ ]] && { [[ -f $STAGED_VOT ]] && grep -q -a 'hertz_millisecs' "$STAGED_VOT" && PZ=1 || PZ=0; }
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            info "[dry-run] would check that the staged vot and UIKit.axbundle have SecureCharacter, else rebuild both with VOT2G_SECURE_CHARACTER=1 (vot keeping VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT VOT2G_BRAILLE_SCREEN_INPUT=$BSI)"
            exit 0
        fi
        built_with() { [[ -f $1 ]] && grep -q -a "$2" "$1"; }
        if built_with "$STAGED_VOT" 'Sounds/SecureCharacter.aiff' && built_with "$STAGED_UIKIT" 'AXAnnouncementTypeSecureTextEntrySound'; then
            ok "the staged vot and UIKit.axbundle were built with SecureCharacter"
        else
            LOG="$R/build/bootstrap/build_securecharacter.log"
            step "SecureCharacter: rebuilding vot (with VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT VOT2G_BRAILLE_SCREEN_INPUT=$BSI) and UIKit.axbundle with VOT2G_SECURE_CHARACTER=1 (log: build/bootstrap/build_securecharacter.log)"
            STAMP="$R/build/vot2g-build-stamp.txt"; START_MARK="$R/build/bootstrap/.build-start"
            [[ -f $STAMP && -f $START_MARK ]] \
                || die "SecureCharacter needs VOT2G built from source on this machine first (scripts/vot2g/build_all.sh)"
            mkdir -p "$R/build/bootstrap"
            if ! { VOT2G_SECURE_CHARACTER=1 VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT VOT2G_BRAILLE_SCREEN_INPUT=$BSI VOT2G_PIEZO_EARCONS=$PZ bash "$R/scripts/m5/build_vot.sh" \
                   && VOT2G_SECURE_CHARACTER=1 bash "$R/scripts/m5/build_uikit_ax.sh" \
                   && VOT2G_SECURE_CHARACTER=1 bash "$R/scripts/m5/check_uikit_ax.sh"; } > "$LOG" 2>&1; then
                tail -25 "$LOG"
                die "SecureCharacter: building or checking vot or UIKit.axbundle failed (build/bootstrap/build_securecharacter.log)"
            fi
            grep -h 'static checks: hard failures' "$LOG" | sed 's/^/    /'
            py "$R/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP" \
                || die "SecureCharacter: could not renew the build stamp"
        fi
        ok "SecureCharacter: vot and UIKit.axbundle built with it; the payload takes the sound from $SOUND"
        exit 0 ;;
    *)
        echo "usage: $0 describe|run" >&2; exit 64 ;;
esac
