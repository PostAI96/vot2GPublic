#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Optional VOT2G component: Touch Typing, from the iPad's iPhone OS 3.2 VoiceOver (projectRules.md
# "Later" phase; analysis/phase3_porting_plan.md Milestone 8; docs/touchtyping-plan.md).
#
# Every scripts/vot2g/components/<name>.sh answers two commands for bootstrap.sh:
#   <name>.sh describe   one line for the y/n question
#   <name>.sh describe-direct  (this component only) the line for its second question
#   <name>.sh run        do the work; exit 0 when done, 2 when not implemented (bootstrap goes on),
#                        anything else is a failure
# bootstrap.sh exports VOT2G_REPO, VOT2G_LIK_DIR, VOT2G_IPSW_DIR and VOT2G_DRY_RUN to it, and
# VOT2G_IPSW_IPAD when --ipsw-ipad was given.
#
# Touch Typing is VOT2G's own reimplementation in src/VoiceOverTouch (VOTTouchTyping.h), built only
# with VOT2G_TOUCH_TYPING=1; nothing of Apple's is in the repository. The same component also
# builds Direct Touch Typing (VOT2G_DIRECT_TOUCH_TYPING=1): every key, shift, delete and return
# included, types on lift, as later iOS versions do. iPhone OS 3.2 does not have it; it is a VOT2G
# addition, and on its own it needs no iPad firmware.
# Which modes: VOT2G_TOUCH_TYPING and VOT2G_DIRECT_TOUCH_TYPING (bootstrap.sh exports both from its
# two questions); with neither set, Touch Typing alone, as before. What "run" makes sure of:
#   1. with Touch Typing, the iPad's VoiceOverTouch.app is extracted from the user's own iPad1,1
#      IPSW, 3.2 (7B367, downloaded from Apple) or 3.2.2 (7B500, --ipsw-ipad):
#      scripts/vot2g/firmware.sh --ipad-only;
#   2. the staged vot was built with exactly those modes and passed scripts/m5/check_vot.sh's
#      allow-list; if not, it rebuilds vot that way (scripts/m5/build_vot.sh) and renews the build
#      stamp. bootstrap.sh decides both before its firmware and build steps, so there both are
#      already done and this only checks;
#   3. scripts/vot2g/payload.py then adds the typing-mode strings to every VOTLocalizedStrings.strings
#      of the payload: the iPad's three (Touch Typing needs them; Direct Touch Typing alone uses them
#      when the iPad firmware is there, else VOT2G's English words), plus Direct Touch Typing's name.
set -uo pipefail
case "${1:-}" in
    describe)
        echo "Touch Typing from the iPad's iPhone OS 3.2 VoiceOver (needs Apple's iPad 3.2 IPSW, about 457 MiB)" ;;
    describe-direct)
        echo "Direct Touch Typing (every key, shift, delete and return included, types on lift, as later iOS versions do; a VOT2G addition beyond iPhone OS 3.2; needs no iPad firmware)" ;;
    run)
        # shellcheck source=scripts/vot2g/lib.sh
        source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
        R="$VOT2G_REPO"
        APP="System/Library/CoreServices/VoiceOverTouch.app"
        IPAD_APP="$R/vot/ipad_3.2/$APP"
        TT="${VOT2G_TOUCH_TYPING:-}"; DT="${VOT2G_DIRECT_TOUCH_TYPING:-}"
        [[ -z $TT && -z $DT ]] && TT=1
        [[ $TT == 1 ]] || TT=0; [[ $DT == 1 ]] || DT=0
        (( TT || DT )) || die "neither Touch Typing nor Direct Touch Typing was asked for"
        WANT="standard"; (( TT )) && WANT+=" touch"; (( DT )) && WANT+=" direct"
        if (( TT )) && [[ ! -f "$IPAD_APP/vot" || ! -f "$IPAD_APP/English.lproj/VOTLocalizedStrings.strings" || -n ${VOT2G_IPSW_IPAD:-} ]]; then
            [[ -n ${VOT2G_LIK_DIR:-} ]] || die "Touch Typing needs Legacy iOS Kit's tools to read the iPad firmware (set VOT2G_LIK_DIR)"
            fw=(--lik "$VOT2G_LIK_DIR" --ipad-only)
            [[ -n ${VOT2G_IPSW_DIR:-} ]] && fw+=(--ipsw-dir "$VOT2G_IPSW_DIR")
            [[ -n ${VOT2G_IPSW_IPAD:-} ]] && fw+=(--ipsw-ipad "$VOT2G_IPSW_IPAD")
            [[ $VOT2G_DRY_RUN == 1 ]] && fw+=(--dry-run)
            bash "$R/scripts/vot2g/firmware.sh" "${fw[@]}" || die "Touch Typing: the iPad firmware step failed (above)"
        fi
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            info "[dry-run] would check that the staged vot has the typing modes '$WANT', else rebuild it with VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT"
            exit 0
        fi
        STAGED="$R/stage/rootfs/$APP/vot"
        HAVE="$( [[ -f $STAGED ]] && strings -a "$STAGED" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
        if [[ $HAVE == "$WANT" ]]; then
            ok "the staged vot was built with the typing modes: $WANT"
        else
            step "Typing modes: rebuilding vot with VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT (log: build/bootstrap/build_touchtyping.log)"
            STAMP="$R/build/vot2g-build-stamp.txt"; START_MARK="$R/build/bootstrap/.build-start"
            [[ -f $STAMP && -f $START_MARK ]] \
                || die "Touch Typing needs VOT2G built from source on this machine first (scripts/vot2g/build_all.sh)"
            mkdir -p "$R/build/bootstrap"
            # Keep SecureCharacter as the staged vot has it (VOT2G_SECURE_CHARACTER wins when set), so
            # vot still matches UIKit.axbundle (scripts/vot2g/components/securecharacter.sh).
            SC="${VOT2G_SECURE_CHARACTER:-}"
            [[ -z $SC ]] && { [[ -f $STAGED ]] && grep -q -a 'Sounds/SecureCharacter.aiff' "$STAGED" && SC=1 || SC=0; }
            # Likewise Braille Screen Input and piezo earcons.
            BSI="${VOT2G_BRAILLE_SCREEN_INPUT:-}"
            [[ -z $BSI ]] && { [[ -f $STAGED ]] && grep -q -a 'VOT2G braille screen input: ' "$STAGED" && BSI=1 || BSI=0; }
            PZ="${VOT2G_PIEZO_EARCONS:-}"
            [[ -z $PZ ]] && { [[ -f $STAGED ]] && grep -q -a 'hertz_millisecs' "$STAGED" && PZ=1 || PZ=0; }
            if ! VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT VOT2G_SECURE_CHARACTER=$SC VOT2G_BRAILLE_SCREEN_INPUT=$BSI VOT2G_PIEZO_EARCONS=$PZ bash "$R/scripts/m5/build_vot.sh" > "$R/build/bootstrap/build_touchtyping.log" 2>&1; then
                tail -25 "$R/build/bootstrap/build_touchtyping.log"
                die "Touch Typing: building or checking vot failed (build/bootstrap/build_touchtyping.log)"
            fi
            grep -h 'vot static checks: hard failures' "$R/build/bootstrap/build_touchtyping.log" | tail -1 | sed 's/^/    /'
            py "$R/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP" \
                || die "Touch Typing: could not renew the build stamp"
        fi
        if (( TT )) || [[ -f "$IPAD_APP/English.lproj/VOTLocalizedStrings.strings" ]]; then
            ok "typing modes ($WANT): vot built with them; the payload takes the iPad's strings from $IPAD_APP"
        else
            ok "typing modes ($WANT): vot built with them; no iPad firmware, so the payload speaks the rotor item and Standard typing with VOT2G's English words"
        fi
        exit 0 ;;
    *)
        echo "usage: $0 describe|run" >&2; exit 64 ;;
esac
