#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds every VOT2G armv6 binary of the payload from src/ on this machine, and only then lets
# scripts/vot2g/payload.py pack them: nobody gets VOT2G's binaries prebuilt.
#
#   scripts/vot2g/build_all.sh [--dry-run] [--check]     (--check: only report whether this
#                                                         machine can build, exit 0 or 1)
#
# 1. finds a toolchain: clang that targets armv6-apple-ios3.1.3, an ld64 that still links armv6
#    (Xcode's or the command line tools' ld-classic; Xcode 27's own ld no longer does), and the
#    otool, lipo, nm and plutil the parity checks use. CLANG and LD_CLASSIC override the search.
# 2. makes the build and check inputs that come from Apple's firmware when the repository does not
#    carry them (the public one does not; they stay local and gitignored): the 2G link stubs in
#    sdk/tbd (scripts/gen_2g_tbds.py, from the 2G dyld cache), the 3GS class-dump headers the
#    parity checks read (analysis/headers_3gs, scripts/vot2g/gen_headers_3gs.sh), Ghidra's
#    decompilation of the 49 3GS binaries (build/ghidra; one check pairs safe categories against
#    it) and of voiced, whose function addresses seed its translation (build/ghidra/emu/voiced.c).
#    These need Ghidra and a JDK 21. Each was checked against the private repository's copies.
# 3. runs scripts/build_core.sh (Milestones 1-2, including the voiced translation from the user's
#    own 3GS firmware), scripts/build_m3.sh and scripts/build_m6.sh (Milestones 3-6), each with
#    its static checks; any hard failure stops here; then scripts/vot2g/build_firstboot.sh (the
#    first-boot job, which payload.py packs only with --triple-click yes or --voiceover-on yes); with
#    VOT2G_ZOOM=1 (bootstrap.sh --zoom yes) also scripts/vot2g/build_zoom.sh (build/zoom, for --zoom yes); with
#    VOT2G_VOICE_CONTROL=1 (bootstrap.sh --voice-control yes) also scripts/vot2g/build_voicecontrol.sh
#    (build/voicecontrol, for --voice-control yes).
# 4. checks that every executable payload.py would pack was written by this run (not left over
#    from git or an earlier build), and records their SHA-256 in build/vot2g-build-stamp.txt,
#    which payload.py tar requires.
# Logs: build/bootstrap/build_*.log. Needs the firmware step first (vot/3gs_3.1.3) and a Python
# with capstone and lief (VOT2G_PYTHON, default .venv-vot2g/bin/python).
#
# VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) builds exactly the same binaries without any check:
# no 3GS headers and no decompilation of the 49 3GS binaries (only the checks read them), no static or
# parity checks after scripts/build_*.sh (VOT2G_TESTING_OFF and VOT2G_NO_CHECK are passed on), and no
# Zoom or Voice Control checks. Everything the build itself needs still runs: the 2G link stubs, the
# voiced decompilation that seeds its translation, every compile, link and translation, and the build
# stamp. The checks are what stop a broken build from going onto a device.
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
CHECK_ONLY=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        --check) CHECK_ONLY=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
detect_platform
LOGS="$VOT2G_REPO/build/bootstrap"; STAMP="$VOT2G_REPO/build/vot2g-build-stamp.txt"
# Tool locations (and, on Linux, cctools-port's tools first on PATH). Anything already set wins.
# shellcheck source=scripts/tool_paths.sh
source "$VOT2G_REPO/scripts/tool_paths.sh"
[[ $VOT2G_DRY_RUN == 1 ]] || mkdir -p "$LOGS"

find_toolchain() {
    TC_LD=""; TC_CLANG=""; TC_WHY=""
    local l c probe out lds=("${LD_CLASSIC:-}")
    if [[ $VOT2G_OS == macos ]]; then
        lds+=("$(xcrun --find ld-classic 2>/dev/null)" \
              /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/ld-classic \
              /Library/Developer/CommandLineTools/usr/bin/ld-classic)
    else
        # Linux: cctools-port's ld64 (scripts/vot2g/build_cctools.sh, run by deps.sh), or one on PATH.
        lds+=("$VOT2G_TOOLS/cctools/bin/arm-apple-darwin11-ld" "$(command -v ld64 2>/dev/null)" \
              "$(compgen -c 2>/dev/null | grep -E '^arm(v[0-9a-z]+)?-apple-darwin[0-9.]*-ld$' | sort -u | head -1)")
    fi
    for l in "${lds[@]}"; do
        [[ -n $l ]] && l="$(command -v "$l" 2>/dev/null || echo "$l")"
        [[ -n $l && -x $l ]] || continue
        # ld -v exits non-zero without inputs, so read its output rather than piping it (pipefail).
        out="$("$l" -arch armv6 -v 2>&1)"
        grep -q 'configured to support archs:.* armv6' <<< "$out" && { TC_LD="$l"; break; }
    done
    if [[ -z $TC_LD ]]; then
        if [[ $VOT2G_OS == macos ]]; then
            TC_WHY="no linker that still links armv6 was found. Install Apple's command line tools (xcode-select --install), whose ld-classic still does, or set LD_CLASSIC"
        else
            TC_WHY="no ld64 that links armv6 was found. Run scripts/vot2g/build_cctools.sh (scripts/vot2g/deps.sh runs it), or set LD_CLASSIC to such an ld64"
        fi
        return 1
    fi
    probe="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-probe.XXXXXX")"; echo 'int vot2g_probe(void) { return 0; }' > "$probe/p.c"
    # A one-symbol libSystem stub of our own, so the probe works before sdk/tbd is generated.
    printf '%s\n' '--- !tapi-tbd' 'tbd-version:     4' 'targets:         [ armv6-ios ]' \
        "install-name:    '/usr/lib/libSystem.B.dylib'" 'exports:' '  - targets: [ armv6-ios ]' \
        '    symbols:' "      - 'dyld_stub_binder'" '...' > "$probe/libSystem.B.tbd"
    for c in "${CLANG:-}" "${VOT2G_BREW_LLVM:+$VOT2G_BREW_LLVM/bin/clang}" /opt/homebrew/opt/llvm/bin/clang /usr/local/opt/llvm/bin/clang \
             "$(xcrun --find clang 2>/dev/null)" "$(command -v clang 2>/dev/null)"; do
        [[ -n $c && -x $c ]] && "$c" --target=armv6-apple-ios3.1.3 -marm -c "$probe/p.c" -o "$probe/p.o" 2>/dev/null \
            && "$TC_LD" -arch armv6 -dylib -o "$probe/p.dylib" "$probe/p.o" "$probe/libSystem.B.tbd" 2>/dev/null \
            && { TC_CLANG="$c"; break; }
    done
    rm -rf "${probe:?}"
    [[ -n $TC_CLANG ]] || { TC_WHY="no clang here builds and links an armv6 iPhone OS dylib with $TC_LD"; return 1; }
    local t
    for t in otool lipo nm plutil; do have "$t" || { TC_WHY="$t is missing (the parity checks need it)"; return 1; }; done
    return 0
}

step "Finding an armv6 toolchain"
if (( CHECK_ONLY )); then
    if find_toolchain; then info "can build here: clang $TC_CLANG; linker $TC_LD"; exit 0; fi
    info "cannot build here: $TC_WHY."; exit 1
fi
find_toolchain || die "cannot build VOT2G here: $TC_WHY."
info "clang $TC_CLANG; linker $TC_LD"
export VO2G_ROOT="$VOT2G_REPO" CLANG="$TC_CLANG" LD_CLASSIC="$TC_LD"
[[ -x $LDID || $VOT2G_DRY_RUN == 1 ]] || die "no ldid at $LDID (bootstrap.sh uses Legacy iOS Kit's; set LDID)"
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(xcrun --find llvm-objdump 2>/dev/null || command -v llvm-objdump)}"
[[ -x ${LLVM_OBJDUMP:-} || $VOT2G_DRY_RUN == 1 ]] || die "no llvm-objdump (install LLVM, or set LLVM_OBJDUMP)"
export VOT2G_PYTHON="${VOT2G_PYTHON:-$VOT2G_REPO/.venv-vot2g/bin/python}"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    "$VOT2G_PYTHON" -c 'import capstone, lief' 2>/dev/null \
        || die "$VOT2G_PYTHON lacks capstone or lief, which translating voiced needs (scripts/vot2g/deps.sh makes .venv-vot2g; or set VOT2G_PYTHON)"
    [[ -f "$VOT2G_REPO/vot/3gs_3.1.3/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced" ]] \
        || die "the 3GS firmware is not extracted (run scripts/vot2g/firmware.sh first)"
fi
unset VOT2G_SKIP_VOICED
TESTING_OFF=0; [[ ${VOT2G_TESTING_OFF:-0} == 1 ]] && TESTING_OFF=1
if (( TESTING_OFF )); then
    warn "VOT2G_TESTING_OFF=1 (--testing-off): the binaries are built without any of their checks"
    export VOT2G_TESTING_OFF=1 VOT2G_NO_CHECK=1
fi

if [[ ! -f "$VOT2G_REPO/sdk/tbd/usr/lib/libSystem.B.tbd" ]]; then
    step "Generating the 2G link stubs (sdk/tbd) from the 2G dyld cache"
    [[ -f "$VOT2G_REPO/tmp_rootfs/2g_dyld_shared_cache_armv6" || $VOT2G_DRY_RUN == 1 ]] \
        || die "no 2G dyld cache in tmp_rootfs/ (run scripts/vot2g/firmware.sh without --no-2g)"
    run py "$VOT2G_REPO/scripts/gen_2g_tbds.py" > /dev/null || die "scripts/gen_2g_tbds.py failed"
    ok "sdk/tbd generated"
fi
if (( TESTING_OFF )); then
    info "3GS headers and the decompilation of the 49 3GS binaries: skipped (--testing-off; only the checks read them)"
elif [[ ! -f "$VOT2G_REPO/analysis/headers_3gs/vot.h" ]]; then
    step "Generating the 3GS class-dump headers for the parity checks (analysis/headers_3gs)"
    run bash "$VOT2G_REPO/scripts/vot2g/gen_headers_3gs.sh" || die "generating the headers failed"
fi
if (( ! TESTING_OFF )) && [[ ! -d "$VOT2G_REPO/analysis/ghidra/axbundles_tierA" && ! -s "$VOT2G_REPO/build/ghidra/INDEX.txt" ]]; then
    step "Decompiling the 49 3GS binaries with Ghidra into build/ghidra (the checks need it; this takes a while)"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run py "$VOT2G_REPO/scripts/decompile_all.py" "${VOT2G_DECOMPILE_JOBS:-4}"
    elif ! VOT2G_GHIDRA_OUT="$VOT2G_REPO/build/ghidra" py "$VOT2G_REPO/scripts/decompile_all.py" "${VOT2G_DECOMPILE_JOBS:-4}" \
            > "$LOGS/decompile.log" 2>&1; then
        tail -15 "$LOGS/decompile.log"; die "the decompilation failed (Ghidra 12.1.4 and a JDK 21 come from scripts/vot2g/deps.sh)"
    fi
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        # Every target must decompile, with functions in it; else move the index aside so the next run retries.
        gidx="$VOT2G_REPO/build/ghidra/INDEX.txt"
        gfail="$(sed -n 's/^Targets failed: *//p' "$gidx" 2>/dev/null)"; gfuncs="$(sed -n 's/^Total functions: *//p' "$gidx" 2>/dev/null)"
        if [[ $gfail != 0 || ${gfuncs:-0} -le 0 ]]; then
            grep -F '[FAIL' "$gidx" 2>/dev/null | head -5
            mv -f "$gidx" "$gidx.incomplete" 2>/dev/null
            die "the decompilation is incomplete (${gfail:-?} targets failed, ${gfuncs:-0} functions; log: $LOGS/decompile.log)"
        fi
    fi
    [[ $VOT2G_DRY_RUN == 1 ]] || tail -1 "$LOGS/decompile.log" | sed 's/^/    /'
fi
if [[ -f "$VOT2G_REPO/analysis/emu/voiced.c" ]]; then
    export VOT2G_VOICED_C="$VOT2G_REPO/analysis/emu/voiced.c"
else
    export VOT2G_VOICED_C="$VOT2G_REPO/build/ghidra/emu/voiced.c"
    if [[ ! -s $VOT2G_VOICED_C ]]; then
        step "Decompiling the 3GS voiced with Ghidra (its function addresses seed the translation; a few minutes)"
        VS="$VOT2G_REPO/vot/3gs_3.1.3/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced"
        run mkdir -p "$(dirname "$VOT2G_VOICED_C")"
        run py "$VOT2G_REPO/scripts/gen_ghidra_annotations.py" "$VS" "$(dirname "$VOT2G_VOICED_C")/voiced_ann.tsv" > /dev/null \
            || die "scripts/gen_ghidra_annotations.py failed on voiced"
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            run bash "$VOT2G_REPO/scripts/decompile.sh" "$VS" "$VOT2G_VOICED_C" "$(dirname "$VOT2G_VOICED_C")/voiced_ann.tsv"
        elif ! GHIDRA_HEADLESS_MAXMEM="${GHIDRA_HEADLESS_MAXMEM:-4G}" bash "$VOT2G_REPO/scripts/decompile.sh" "$VS" "$VOT2G_VOICED_C" \
                "$(dirname "$VOT2G_VOICED_C")/voiced_ann.tsv" > "$LOGS/decompile_voiced.log" 2>&1; then
            tail -15 "$LOGS/decompile_voiced.log"; rm -f "${VOT2G_VOICED_C:?}"
            die "Ghidra could not decompile voiced (Ghidra 12.1.4 and a JDK 21 come from scripts/vot2g/deps.sh)"
        fi
        nf="$(grep -c '^// @addr' "$VOT2G_VOICED_C" 2>/dev/null)"
        if [[ $VOT2G_DRY_RUN != 1 && ${nf:-0} -le 0 ]]; then
            rm -f "${VOT2G_VOICED_C:?}"
            die "Ghidra decompiled no functions from voiced (log: $LOGS/decompile_voiced.log)"
        fi
        ok "voiced decompiled: ${nf:-0} functions"
    fi
fi

START_MARK="$LOGS/.build-start"
run touch "$START_MARK"
sleep 1   # file times have 1 s resolution on some filesystems
for b in build_core build_m3 build_m6; do
    step "scripts/$b.sh (log: build/bootstrap/$b.log)"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then run bash "$VOT2G_REPO/scripts/$b.sh"; continue; fi
    if ! bash "$VOT2G_REPO/scripts/$b.sh" > "$LOGS/$b.log" 2>&1; then
        echo "---- last lines of build/bootstrap/$b.log:"; tail -25 "$LOGS/$b.log"
        die "scripts/$b.sh failed"
    fi
    grep -h 'hard failures = ' "$LOGS/$b.log" | tail -1 | sed 's/^/    /'
done
step "scripts/vot2g/build_firstboot.sh (log: build/bootstrap/build_firstboot.log)"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    run bash "$VOT2G_REPO/scripts/vot2g/build_firstboot.sh"
elif ! bash "$VOT2G_REPO/scripts/vot2g/build_firstboot.sh" > "$LOGS/build_firstboot.log" 2>&1; then
    echo "---- last lines of build/bootstrap/build_firstboot.log:"; tail -25 "$LOGS/build_firstboot.log"
    die "scripts/vot2g/build_firstboot.sh failed"
fi

if [[ ${VOT2G_ZOOM:-0} == 1 ]]; then
    step "scripts/vot2g/build_zoom.sh (VOT2G_ZOOM=1; log: build/bootstrap/build_zoom.log)"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run bash "$VOT2G_REPO/scripts/vot2g/build_zoom.sh" --dry-run
    elif ! bash "$VOT2G_REPO/scripts/vot2g/build_zoom.sh" > "$LOGS/build_zoom.log" 2>&1; then
        echo "---- last lines of build/bootstrap/build_zoom.log:"; tail -25 "$LOGS/build_zoom.log"
        die "scripts/vot2g/build_zoom.sh failed"
    fi
fi

if [[ ${VOT2G_VOICE_CONTROL:-0} == 1 ]]; then
    step "scripts/vot2g/build_voicecontrol.sh (VOT2G_VOICE_CONTROL=1; log: build/bootstrap/build_voicecontrol.log)"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run bash "$VOT2G_REPO/scripts/vot2g/build_voicecontrol.sh" --dry-run
    elif ! bash "$VOT2G_REPO/scripts/vot2g/build_voicecontrol.sh" > "$LOGS/build_voicecontrol.log" 2>&1; then
        echo "---- last lines of build/bootstrap/build_voicecontrol.log:"; tail -25 "$LOGS/build_voicecontrol.log"
        die "scripts/vot2g/build_voicecontrol.sh failed"
    fi
fi

step "Checking that every payload executable was built by this run"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    run py "$VOT2G_REPO/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP"
else
    py "$VOT2G_REPO/scripts/vot2g/payload.py" stamp --newer-than "$START_MARK" --out "$STAMP" \
        || die "some payload executables were not rebuilt (see above)"
fi
echo
echo "BUILD DONE: every VOT2G binary built from source here; stamp in build/vot2g-build-stamp.txt"
