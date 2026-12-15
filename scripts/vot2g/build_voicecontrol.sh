#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G Voice Control for iPhone OS 3.1.3 (EXPERIMENTAL, opt-in: bootstrap.sh --voice-control yes;
# docs/voicecontrol-313.md). Builds the three executables the Voice Control payload needs into
# build/voicecontrol/rootfs/ (laid out by their paths on the phone; never into stage/rootfs, so a payload
# without --voice-control yes is exactly what it was). All three are the 3GS's own 3.1.3 (7E18) binaries,
# ARMv7 Thumb-2, statically translated to ARMv6 by scripts/armv6_421/thumb2_armv6.py; nothing is rewritten:
#
#   1. System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices: the 3GS's full VoiceServices
#      (speech AND recognition), which exists only inside the 3GS's dyld shared cache. It is decached
#      (vot/3gs_3.1.3_decached/VoiceServices, made by the firmware step), and the same image is taken from
#      the iPod touch 3G's 3.1.3 cache (vot/voicecontrol/ipod3_dyld_shared_cache_armv7, firmware.sh
#      --voice-control); scripts/armv6_421/standalone_dylib.py compares the two to find every pointer and
#      turns the cache image back into a standalone, slidable dylib, which is then translated. With
#      --voice-control yes it replaces VOT2G's speech-only VoiceServices rewrite (src/VoiceServices).
#   2. System/Library/VoiceServices/PlugIns/iPod.vsplugin/iPod (music commands): cache-only too, extracted
#      from both caches by scripts/extract_dsc_dylib.py, made standalone and translated the same way.
#   3. System/Library/VoiceServices/PlugIns/Base.vsplugin/Base (help, cancel, yes/no): a plain file in the
#      3GS root filesystem, translated directly.
#   4. System/Library/VoiceServices/PlugIns/VoiceDial.vsplugin/VoiceDial (calling by voice; the iPhones only):
#      cache-only, and in no iPod touch cache, so it is paired with the 3GS's own 3.1.2 (7D11) cache instead
#      (vot/voicecontrol/3gs312_dyld_shared_cache_armv7, firmware.sh --voicedial), which has the same VoiceDial
#      at other addresses. Built only when that cache is there (bootstrap.sh gets it for iPhone1,1 and
#      iPhone1,2); payload.py packs it for the iPhones and refuses an iPhone payload without it.
#   5. scripts/vot2g/voicecontrol_verify.py: static checks, address computations, the interface between
#      the two VoiceServices builds, the speech requests both send to voiced, imports against the 2G cache
#      and VOT2G's own libraries, and the differential emulation test. Any failure stops here. The address,
#      speech and emulation checks run the code in Unicorn, so without unicorn in VOT2G_PYTHON
#      (scripts/vot2g/deps.sh installs it by default; --no-emu leaves it out) they are skipped, with a
#      warning. If the checker stops without its summary line, the end of build/voicecontrol/verify.log
#      is shown. VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) skips this step.
#   6. when a build stamp exists (scripts/vot2g/build_all.sh), it is renewed so it lists these too.
#
#   scripts/vot2g/build_voicecontrol.sh [--dry-run]
#
# Needs: the firmware step with --voice-control [--voicedial] (vot/3gs_3.1.3, vot/3gs_3.1.3_decached, the 3GS dyld cache
# in vot/incoming, vot/voicecontrol), VOT2G_PYTHON with capstone and lief (unicorn for the address,
# speech and emulation checks), ldid (LDID) and llvm-objdump. Logs: build/voicecontrol/*.log.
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
OUT="$R/build/voicecontrol"
ROOT="$OUT/rootfs"
VS_REL="System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices"
IPOD_REL="System/Library/VoiceServices/PlugIns/iPod.vsplugin/iPod"
BASE_REL="System/Library/VoiceServices/PlugIns/Base.vsplugin/Base"
VD_REL="System/Library/VoiceServices/PlugIns/VoiceDial.vsplugin/VoiceDial"
CACHE_3GS="$R/vot/incoming/3gs_dyld_shared_cache_armv7"
[[ -f $CACHE_3GS ]] || CACHE_3GS="$R/tmp_rootfs/3gs_dyld_shared_cache_armv7"
CACHE_IPOD3="$R/vot/voicecontrol/ipod3_dyld_shared_cache_armv7"
CACHE_3GS312="$R/vot/voicecontrol/3gs312_dyld_shared_cache_armv7"
VS_3GS="$R/vot/3gs_3.1.3_decached/VoiceServices"
BASE_IN="$R/vot/3gs_3.1.3/$BASE_REL"

if [[ $VOT2G_DRY_RUN != 1 ]]; then
    for f in "$CACHE_3GS" "$VS_3GS" "$BASE_IN"; do
        [[ -f $f ]] || die "no $f (run scripts/vot2g/firmware.sh first)"
    done
    [[ -f $CACHE_IPOD3 ]] || die "no $CACHE_IPOD3 (run scripts/vot2g/firmware.sh --voice-control)"
    "$PY" -c 'import capstone, lief' 2>/dev/null || die "$PY lacks capstone or lief (scripts/vot2g/deps.sh makes .venv-vot2g; or set VOT2G_PYTHON)"
    [[ -x ${LDID:-} ]] || die "no ldid (set LDID)"
    [[ -x ${LLVM_OBJDUMP:-} ]] || die "no llvm-objdump (set LLVM_OBJDUMP)"
fi

# translate <name> <ARMv7 input> <phone path>
translate() {
    local name="$1" in="$2" rel="$3"
    run mkdir -p "$(dirname "$ROOT/$rel")"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run "$PY" -B "$R/scripts/armv6_421/thumb2_armv6.py" --input "$in" --output "$ROOT/$rel" --report "$OUT/$name.report.json"
        return 0
    fi
    "$PY" -B "$R/scripts/armv6_421/thumb2_armv6.py" --input "$in" --output "$ROOT/$rel" --report "$OUT/$name.report.json" \
        --ldid "$LDID" --llvm-objdump "$LLVM_OBJDUMP" > "$OUT/translate_$name.log" 2>&1 \
        || { tail -20 "$OUT/translate_$name.log"; die "translating $name failed"; }
    grep -E '^(Capstone|Entry patches|Wrote)' "$OUT/translate_$name.log" | sed 's/^/    /'
}

# standalone <name> <image path in the caches> <3GS copy or ""> <second cache> <its label> -> $OUT/standalone/<name>
standalone() {
    local name="$1" img="$2" a="$3" cb="$4" lb="$5"
    run mkdir -p "$OUT/armv7/3gs" "$OUT/armv7/$lb" "$OUT/standalone"
    if [[ -z $a ]]; then
        run py "$R/scripts/extract_dsc_dylib.py" "$CACHE_3GS" "$OUT/armv7/3gs" "$img" > /dev/null || die "could not extract $img from the 3GS cache"
        a="$OUT/armv7/3gs/$(basename "$img")"
    fi
    run py "$R/scripts/extract_dsc_dylib.py" "$cb" "$OUT/armv7/$lb" "$img" > /dev/null || die "could not extract $img from $cb"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run "$PY" -I "$R/scripts/armv6_421/standalone_dylib.py" --a "$a" --b "$OUT/armv7/$lb/$(basename "$img")" \
            --cache-a "$CACHE_3GS" --out "$OUT/standalone/$name" --report "$OUT/$name.standalone.json"
        return 0
    fi
    "$PY" -I "$R/scripts/armv6_421/standalone_dylib.py" --a "$a" --b "$OUT/armv7/$lb/$(basename "$img")" \
        --cache-a "$CACHE_3GS" --out "$OUT/standalone/$name" --report "$OUT/$name.standalone.json" > "$OUT/standalone_$name.log" 2>&1 \
        || { tail -20 "$OUT/standalone_$name.log"; die "making $name standalone failed (scripts/armv6_421/standalone_dylib.py)"; }
    "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); print("    standalone: %d rebases, %d binds (%d lazy made immediate), %d exports" % (d["rebases"], d["binds"], d["lazy_binds_made_immediate"], d["exports"]))' "$OUT/$name.standalone.json"
}

run mkdir -p "$OUT"
# A stale VoiceDial from an earlier build must not be packed by a build that could not make one.
run rm -f "$ROOT/$VD_REL" "$OUT/VoiceDial.report.json" "$OUT/standalone/VoiceDial"
step "Voice Control 1/5: the 3GS VoiceServices, from the two 3.1.3 caches to a standalone dylib, then ARMv6"
standalone VoiceServices "/$VS_REL" "$VS_3GS" "$CACHE_IPOD3" ipod3
translate VoiceServices "$OUT/standalone/VoiceServices" "$VS_REL"

step "Voice Control 2/5: iPod.vsplugin (music commands), the same way"
standalone iPod "/$IPOD_REL" "" "$CACHE_IPOD3" ipod3
translate iPod "$OUT/standalone/iPod" "$IPOD_REL"

step "Voice Control 3/5: Base.vsplugin (help, cancel, yes/no), from the 3GS root filesystem"
translate Base "$BASE_IN" "$BASE_REL"

step "Voice Control 4/5: VoiceDial.vsplugin (calling by voice, iPhones only), paired with the 3GS 3.1.2 cache"
if [[ -f $CACHE_3GS312 || $VOT2G_DRY_RUN == 1 ]]; then
    standalone VoiceDial "/$VD_REL" "" "$CACHE_3GS312" 3gs312
    translate VoiceDial "$OUT/standalone/VoiceDial" "$VD_REL"
else
    info "no $CACHE_3GS312 (firmware.sh --voicedial): VoiceDial not built, so only an iPod touch payload can be made"
fi

step "Voice Control 5/5: checks (scripts/vot2g/voicecontrol_verify.py)"
if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
    warn "the Voice Control checks are skipped (--testing-off): nothing has checked these translations"
else
    vargs=()
    "$PY" -c 'import unicorn' 2>/dev/null || { vargs+=(--skip-emulation); [[ $VOT2G_DRY_RUN == 1 ]] || warn "no unicorn in $PY, so the adr, speech and emulation checks are skipped; the others still run (scripts/vot2g/deps.sh installs unicorn)"; }
    # Imports and Objective-C, against each target there is firmware for: the 2G's dyld cache (tmp_rootfs, or the
    # firmware step's vot/incoming), and the iPhone 3G's and iPod touch 2G's own root filesystems (firmware.sh --target).
    for CACHE_2G in "$R/tmp_rootfs/2g_dyld_shared_cache_armv6" "$R/vot/incoming/2g_dyld_shared_cache_armv6"; do
        [[ -f $CACHE_2G ]] && { vargs+=(--target "iPhone1,1=-,$CACHE_2G"); break; }
    done
    for t in iPhone1,2 iPod2,1; do
        [[ -f $R/vot/target/${t}_3.1.3/System/Library/CoreServices/SpringBoard.app/SpringBoard ]] && vargs+=(--target "$t=$R/vot/target/${t}_3.1.3")
    done
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run "$PY" -B "$R/scripts/vot2g/voicecontrol_verify.py" ${vargs[@]+"${vargs[@]}"}
    else
        "$PY" -B "$R/scripts/vot2g/voicecontrol_verify.py" ${vargs[@]+"${vargs[@]}"} > "$OUT/verify.log" 2>&1
        rc=$?
        grep -E '^(OK|FAIL|INFO|voicecontrol_verify)' "$OUT/verify.log" | sed 's/^/    /'
        if [[ $rc != 0 ]] && ! grep -q '^voicecontrol_verify: ' "$OUT/verify.log"; then
            # It stopped before its summary (a Python error, say): show why.
            echo "    ---- the checker stopped without its summary; the last lines of build/voicecontrol/verify.log:"
            tail -20 "$OUT/verify.log" | sed 's/^/    /'
        fi
        [[ $rc == 0 ]] || die "the Voice Control checks failed (build/voicecontrol/verify.log)"
    fi
fi

STAMP="$R/build/vot2g-build-stamp.txt"; START_MARK="$R/build/bootstrap/.build-start"
if [[ $VOT2G_DRY_RUN != 1 && -f $STAMP && -f $START_MARK ]]; then
    py "$R/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP" \
        || die "could not renew the build stamp with the Voice Control binaries"
fi
ok "Voice Control built in $ROOT (payload.py --voice-control yes packs it)"
