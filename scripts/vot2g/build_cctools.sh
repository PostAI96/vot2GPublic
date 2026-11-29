#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the Linux toolchain VOT2G links with: tpoechtrager's cctools-port (ld64 957.1, which still
# links armv6, plus otool, lipo and nm) with Apple's libtapi (for the .tbd stubs) and libdispatch /
# BlocksRuntime, all from pinned commits, into a private prefix (no sudo):
#
#   scripts/vot2g/build_cctools.sh [--prefix DIR] [--jobs N] [--dry-run]
#
# Default prefix: build/tools/cctools in this checkout (VOT2G_TOOLS overrides build/tools). The
# tools are installed with the arm-apple-darwin11- prefix in <prefix>/bin, and <prefix>/vot2g-bin
# holds unprefixed links (ld64, otool, lipo, nm) plus a plutil stand-in, which
# scripts/tool_paths.sh puts first on PATH on Linux. Needs clang, cmake, make, python3 and git
# (scripts/vot2g/deps.sh installs them). Running it again with the same pins does nothing.
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LIBDISPATCH_REPO="https://github.com/tpoechtrager/apple-libdispatch.git"
LIBDISPATCH_COMMIT="75d416fbffb9ef05e94559d193917ffb007c6f0d"   # main, 2026-11-13
LIBTAPI_REPO="https://github.com/tpoechtrager/apple-libtapi.git"
LIBTAPI_COMMIT="2a5705470a92691520fa2ff589482ea6c4039740"       # 1600.0.11.8, 2026-11-08
CCTOOLS_REPO="https://github.com/tpoechtrager/cctools-port.git"
CCTOOLS_COMMIT="ef969083aecf77dee1814d6961a06b88af23edef"       # 1035.1.102-ld64-957.1, 2026-11-08
TARGET="arm-apple-darwin11"

PREFIX="${VOT2G_TOOLS:-$VOT2G_REPO/build/tools}/cctools"
JOBS="$(nproc 2>/dev/null || /usr/sbin/sysctl -n hw.ncpu 2>/dev/null || echo 4)"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix) PREFIX="$2"; shift 2 ;;
        --jobs) JOBS="$2"; shift 2 ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
SRC="$(dirname "$PREFIX")/src"
STAMP="$PREFIX/.vot2g-cctools-${CCTOOLS_COMMIT:0:12}-${LIBTAPI_COMMIT:0:12}-${LIBDISPATCH_COMMIT:0:12}"
LOGS="$VOT2G_REPO/build/bootstrap"

if [[ -f $STAMP && -x "$PREFIX/bin/$TARGET-ld" ]]; then
    ok "cctools-port already built in $PREFIX"
    exit 0
fi
for t in git cmake make python3 clang clang++; do
    have "$t" || [[ $VOT2G_DRY_RUN == 1 ]] || die "$t is needed to build cctools-port (scripts/vot2g/deps.sh installs it)"
done
run mkdir -p "$SRC" "$PREFIX" "$LOGS"

fetch() { # <repo url> <commit> <dir>: a shallow fetch of exactly that commit
    if [[ -d "$3/.git" && "$(git -C "$3" rev-parse HEAD 2>/dev/null)" == "$2" ]]; then return 0; fi
    run rm -rf "${3:?}"
    run git init -q "$3" && run git -C "$3" remote add origin "$1" \
        && run git -C "$3" fetch -q --depth 1 origin "$2" && run git -C "$3" checkout -q FETCH_HEAD \
        || die "could not fetch $1 at $2"
}
logged() { # <name> <dir> <cmd...>: run in <dir> with its output in build/bootstrap/cctools-<name>.log
    local name="$1" dir="$2"; shift 2
    if [[ $VOT2G_DRY_RUN == 1 ]]; then info "[dry-run] (cd $dir && $*)"; return 0; fi
    if (cd "$dir" && "$@") > "$LOGS/cctools-$name.log" 2>&1; then return 0; fi
    echo "---- last lines of build/bootstrap/cctools-$name.log:"; tail -25 "$LOGS/cctools-$name.log"; return 1
}
export CC=clang CXX=clang++

step "1/3 Apple libdispatch and BlocksRuntime ($LIBDISPATCH_COMMIT)"
fetch "$LIBDISPATCH_REPO" "$LIBDISPATCH_COMMIT" "$SRC/apple-libdispatch"
run mkdir -p "$SRC/apple-libdispatch/build"
logged libdispatch-configure "$SRC/apple-libdispatch/build" cmake .. -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
    || die "configuring libdispatch failed"
logged libdispatch-build "$SRC/apple-libdispatch/build" make -j"$JOBS" install || die "building libdispatch failed"
ok "libdispatch in $PREFIX"

step "2/3 Apple libtapi ($LIBTAPI_COMMIT; this is the slow part)"
fetch "$LIBTAPI_REPO" "$LIBTAPI_COMMIT" "$SRC/apple-libtapi"
logged libtapi-build "$SRC/apple-libtapi" env INSTALLPREFIX="$PREFIX" JOBS="$JOBS" ./build.sh || die "building libtapi failed"
logged libtapi-install "$SRC/apple-libtapi" env INSTALLPREFIX="$PREFIX" ./install.sh || die "installing libtapi failed"
ok "libtapi in $PREFIX"

step "3/3 cctools-port and ld64 ($CCTOOLS_COMMIT)"
fetch "$CCTOOLS_REPO" "$CCTOOLS_COMMIT" "$SRC/cctools-port"
logged cctools-configure "$SRC/cctools-port/cctools" ./configure --prefix="$PREFIX" --target="$TARGET" \
    --with-libtapi="$PREFIX" --with-libdispatch="$PREFIX" --with-libblocksruntime="$PREFIX" \
    || die "configuring cctools-port failed"
logged cctools-build "$SRC/cctools-port/cctools" make -j"$JOBS" || die "building cctools-port failed"
logged cctools-install "$SRC/cctools-port/cctools" make install || die "installing cctools-port failed"

step "Unprefixed links and a plutil stand-in in $PREFIX/vot2g-bin"
run mkdir -p "$PREFIX/vot2g-bin"
for t in ld:ld64 otool:otool lipo:lipo nm:nm strip:strip install_name_tool:install_name_tool; do
    run ln -sf "../bin/$TARGET-${t%%:*}" "$PREFIX/vot2g-bin/${t#*:}"
done
run ln -sf "$VOT2G_REPO/scripts/vot2g/plutil.py" "$PREFIX/vot2g-bin/plutil"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    out="$("$PREFIX/bin/$TARGET-ld" -arch armv6 -v 2>&1)"
    grep -q 'configured to support archs:.* armv6' <<< "$out" || die "the new ld64 does not list armv6: $(head -3 <<< "$out")"
    touch "$STAMP"
    ok "$(head -1 <<< "$out"); links armv6"
fi
echo
echo "CCTOOLS READY: $PREFIX"
