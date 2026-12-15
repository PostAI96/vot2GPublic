#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G Zoom for iPhone OS 3.1.3 (EXPERIMENTAL, opt-in: bootstrap.sh --zoom yes; docs/zoom-313.md).
# Builds the two binaries the Zoom payload needs into build/zoom/ (never into stage/rootfs, so a
# payload without --zoom yes is exactly what it was):
#
#   1. ZoomTouch.bundle/ZoomTouch: the user's own 3GS 3.1.3 (7E18) ZoomTouch, ARMv7 Thumb-2, statically
#      translated to ARMv6 by scripts/armv6_421/thumb2_armv6.py (the 4.2.1 translator; no source
#      rewrite), with its report ZoomTouch.report.json. SpringBoard loads it from
#      /System/Library/SpringBoardPlugins when Zoom is on (at launch, and when Settings turns Zoom on).
#   2. AccessibilitySettings.bundle/AccessibilitySettings: scripts/build_accessibility_settings.sh with
#      -DVO2G_HIDE_ZOOM=0, so Settings > General > Accessibility shows the Zoom row (hidden otherwise:
#      without ZoomTouch the switch would do nothing).
#   3. scripts/vot2g/zoom_verify.py: the static checks, the adr check and the differential emulation
#      test; with the 2G dyld cache (tmp_rootfs/2g_dyld_shared_cache_armv6), also the link check against
#      it and VOT2G's own libraries. Any failure stops here. The adr check and the emulation test both
#      run the code in Unicorn, so without unicorn in VOT2G_PYTHON (scripts/vot2g/deps.sh installs it by
#      default; --no-emu leaves it out) both are skipped, with a warning, and the static and link checks
#      still run. If the checker stops without its summary line (a Python error, say), the end of
#      build/zoom/verify.log is shown. VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) skips this step.
#   4. when a build stamp exists (scripts/vot2g/build_all.sh), it is renewed so it lists these two too.
#
#   scripts/vot2g/build_zoom.sh [--dry-run]
#
# Needs: the firmware step (vot/3gs_3.1.3), VOT2G_PYTHON with capstone and lief (and unicorn for the
# adr check and the emulation test), ldid (LDID), llvm-objdump, and the armv6 toolchain build_local.sh uses.
# Log of the translation: build/zoom/translate.log.
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
R="$VOT2G_REPO"
# shellcheck source=scripts/tool_paths.sh
source "$R/scripts/tool_paths.sh" > /dev/null 2>&1
export VO2G_ROOT="$R" LDID LLVM_OBJDUMP
PY="${VOT2G_PYTHON:-$R/.venv-vot2g/bin/python}"
OUT="$R/build/zoom"
ZT_REL="System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch"
IN="$R/vot/3gs_3.1.3/$ZT_REL"
ZT="$OUT/ZoomTouch.bundle/ZoomTouch"
AS="$OUT/AccessibilitySettings.bundle/AccessibilitySettings"

if [[ $VOT2G_DRY_RUN != 1 ]]; then
    [[ -f $IN ]] || die "no 3GS ZoomTouch at $IN (run scripts/vot2g/firmware.sh first)"
    "$PY" -c 'import capstone, lief' 2>/dev/null || die "$PY lacks capstone or lief (scripts/vot2g/deps.sh makes .venv-vot2g; or set VOT2G_PYTHON)"
    [[ -x ${LDID:-} ]] || die "no ldid (set LDID)"
    [[ -x ${LLVM_OBJDUMP:-} ]] || die "no llvm-objdump (set LLVM_OBJDUMP)"
fi

step "Zoom 1/3: translating the 3GS ZoomTouch to ARMv6 (log: build/zoom/translate.log)"
run mkdir -p "$OUT/ZoomTouch.bundle" "$OUT/AccessibilitySettings.bundle"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    run "$PY" -B "$R/scripts/armv6_421/thumb2_armv6.py" --input "$IN" --output "$ZT" --report "$OUT/ZoomTouch.report.json"
else
    "$PY" -B "$R/scripts/armv6_421/thumb2_armv6.py" --input "$IN" --output "$ZT" --report "$OUT/ZoomTouch.report.json" \
        --ldid "$LDID" --llvm-objdump "$LLVM_OBJDUMP" > "$OUT/translate.log" 2>&1 \
        || { tail -20 "$OUT/translate.log"; die "translating ZoomTouch failed"; }
    grep -E '^(Capstone|Entry patches|Wrote)' "$OUT/translate.log" | sed 's/^/    /'
fi

step "Zoom 2/3: AccessibilitySettings with the Zoom row (-DVO2G_HIDE_ZOOM=0)"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    run bash "$R/scripts/build_accessibility_settings.sh" "$AS" --cflag -DVO2G_HIDE_ZOOM=0
else
    bash "$R/scripts/build_accessibility_settings.sh" "$AS" --cflag -DVO2G_HIDE_ZOOM=0 > "$OUT/build_settings.log" 2>&1 \
        || { tail -20 "$OUT/build_settings.log"; die "building AccessibilitySettings with the Zoom row failed"; }
    ok "$(tail -1 "$OUT/build_settings.log")"
fi

step "Zoom 3/3: checks (scripts/vot2g/zoom_verify.py)"
if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
    warn "the Zoom checks are skipped (--testing-off): nothing has checked this ZoomTouch translation"
else
    vargs=()
    if ! "$PY" -c 'import unicorn' 2>/dev/null; then
        # Both the adr check and the emulation test run the code in Unicorn.
        vargs+=(--skip-adr --skip-difftest)
        [[ $VOT2G_DRY_RUN == 1 ]] || warn "no unicorn in $PY, so the adr check and the emulation test are skipped; the static and link checks still run (scripts/vot2g/deps.sh installs unicorn)"
    fi
    CACHE_2G="$R/tmp_rootfs/2g_dyld_shared_cache_armv6"
    [[ -f $CACHE_2G ]] && vargs+=(--target "iPhone1,1 cache=-,$CACHE_2G")
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run "$PY" -B "$R/scripts/vot2g/zoom_verify.py" ${vargs[@]+"${vargs[@]}"}
    else
        "$PY" -B "$R/scripts/vot2g/zoom_verify.py" ${vargs[@]+"${vargs[@]}"} > "$OUT/verify.log" 2>&1
        rc=$?
        grep -E '^(OK|FAIL|INFO|zoom_verify)' "$OUT/verify.log" | sed 's/^/    /'
        if [[ $rc != 0 ]] && ! grep -q '^zoom_verify: ' "$OUT/verify.log"; then
            # It stopped before its summary (a Python error, say): show why.
            echo "    ---- the checker stopped without its summary; the last lines of build/zoom/verify.log:"
            tail -20 "$OUT/verify.log" | sed 's/^/    /'
        fi
        [[ $rc == 0 ]] || die "the Zoom checks failed (build/zoom/verify.log)"
    fi
fi

STAMP="$R/build/vot2g-build-stamp.txt"; START_MARK="$R/build/bootstrap/.build-start"
if [[ $VOT2G_DRY_RUN != 1 && -f $STAMP && -f $START_MARK ]]; then
    py "$R/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP" \
        || die "could not renew the build stamp with the Zoom binaries"
fi
ok "Zoom built: $ZT and $AS (payload.py --zoom yes packs them)"
