#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Optional VOT2G component: Braille Screen Input (docs/bsi-design.md, milestone 2): typing braille on
# the touch screen, one finger per dot, as iOS 8's VoiceOver added. A VOT2G addition written from
# scratch (the core in bsi/, vot's adapter in src/VoiceOverTouch/VOTBrailleScreenInput.m), built only
# with VOT2G_BRAILLE_SCREEN_INPUT=1; nothing of Apple's is in the repository, and it needs no firmware
# beyond what VOT2G already uses. Not yet tried on a phone.
#
# Like every scripts/vot2g/components/<name>.sh it answers two commands for bootstrap.sh:
#   braillescreeninput.sh describe   one line for the y/n question
#   braillescreeninput.sh run        exit 0 when done, anything else is a failure
# bootstrap.sh asks its question before the build (it changes the build) and exports
# VOT2G_BRAILLE_SCREEN_INPUT; "run" then only checks that the staged vot has Braille Screen Input,
# and if it has not, rebuilds vot with it (scripts/m5/build_vot.sh, keeping whichever typing modes
# VOT2G_TOUCH_TYPING and VOT2G_DIRECT_TOUCH_TYPING ask for) and renews the build stamp. The payload
# needs nothing more: Braille Screen Input adds no file.
set -uo pipefail
case "${1:-}" in
    describe)
        echo "Braille Screen Input (type braille on the screen with one finger per dot, uncontracted English, from a rotor item in text fields, as iOS 8 added; a VOT2G addition, not yet tried on a phone; needs no extra firmware)" ;;
    run)
        # shellcheck source=scripts/vot2g/lib.sh
        source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
        R="$VOT2G_REPO"
        STAGED="$R/stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot"
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            info "[dry-run] would check that the staged vot has Braille Screen Input, else rebuild it with VOT2G_BRAILLE_SCREEN_INPUT=1"
            exit 0
        fi
        if [[ -f $STAGED ]] && [[ "$(strings -a "$STAGED" | grep -c 'VOT2G braille screen input: ')" != 0 ]]; then
            ok "the staged vot was built with Braille Screen Input"
            exit 0
        fi
        step "Braille Screen Input: rebuilding vot with VOT2G_BRAILLE_SCREEN_INPUT=1 (log: build/bootstrap/build_braillescreeninput.log)"
        STAMP="$R/build/vot2g-build-stamp.txt"; START_MARK="$R/build/bootstrap/.build-start"
        [[ -f $STAMP && -f $START_MARK ]] \
            || die "Braille Screen Input needs VOT2G built from source on this machine first (scripts/vot2g/build_all.sh)"
        mkdir -p "$R/build/bootstrap"
        MODES="$( [[ -f $STAGED ]] && strings -a "$STAGED" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
        TT="${VOT2G_TOUCH_TYPING:-}"; DT="${VOT2G_DIRECT_TOUCH_TYPING:-}"
        [[ -z $TT ]] && { [[ " $MODES " == *" touch "* ]] && TT=1 || TT=0; }
        [[ -z $DT ]] && { [[ " $MODES " == *" direct "* ]] && DT=1 || DT=0; }
        SC="${VOT2G_SECURE_CHARACTER:-}"
        [[ -z $SC ]] && { [[ -f $STAGED ]] && grep -q -a 'Sounds/SecureCharacter.aiff' "$STAGED" && SC=1 || SC=0; }
        PZ="${VOT2G_PIEZO_EARCONS:-}"
        [[ -z $PZ ]] && { [[ -f $STAGED ]] && grep -q -a 'hertz_millisecs' "$STAGED" && PZ=1 || PZ=0; }
        if ! VOT2G_BRAILLE_SCREEN_INPUT=1 VOT2G_TOUCH_TYPING=$TT VOT2G_DIRECT_TOUCH_TYPING=$DT VOT2G_SECURE_CHARACTER=$SC VOT2G_PIEZO_EARCONS=$PZ bash "$R/scripts/m5/build_vot.sh" > "$R/build/bootstrap/build_braillescreeninput.log" 2>&1; then
            tail -25 "$R/build/bootstrap/build_braillescreeninput.log"
            die "Braille Screen Input: building or checking vot failed (build/bootstrap/build_braillescreeninput.log)"
        fi
        grep -h 'vot static checks: hard failures' "$R/build/bootstrap/build_braillescreeninput.log" | tail -1 | sed 's/^/    /'
        py "$R/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP" \
            || die "Braille Screen Input: could not renew the build stamp"
        ok "Braille Screen Input: vot built with it"
        exit 0 ;;
    *)
        echo "usage: $0 describe|run" >&2; exit 64 ;;
esac
