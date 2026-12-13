# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Default locations for the VOT2G build and check scripts, found on this machine rather than
# hard-coded. Sourced, not run. Anything already set in the environment wins:
#   VO2G_ROOT     the repo checkout (default: the folder above scripts/)
#   CLANG         clang that targets armv6-apple-ios: Homebrew's llvm, else Apple's (xcrun), else PATH
#   LD_CLASSIC    an ld64 that links armv6: ld-classic from Xcode or the command line tools on macOS;
#                 on Linux cctools-port's (scripts/vot2g/build_cctools.sh), or any arm*-apple-darwin*-ld
#   HFSPLUS       Legacy iOS Kit's hfsplus (reads the firmware images without mounting them)
#                 Legacy iOS Kit is looked for in VOT2G_LIK_DIR, in VO2G_ROOT/Legacy-iOS-Kit, and, when
#                 VO2G_ROOT is a git worktree of a clone (setup.sh's worktrees/<branch>), in that clone's
#                 top folder (git's common dir, else the folder above worktrees/)
#   LLVM_OBJDUMP  next to CLANG, else Homebrew's llvm, else Apple's, else PATH
#   LDID          the repo's bin/, else Legacy iOS Kit's bin/ (where HFSPLUS looks), else PATH
# A tool that is not found stays as its bare name, so the error names it.
# On Linux, cctools-port's unprefixed links (ld64, otool, lipo, nm) and the plutil stand-in in
# $VOT2G_TOOLS/cctools/vot2g-bin go first on PATH, so the scripts' bare "otool", "lipo", "nm" and
# "plutil" are the Mach-O tools, not GNU binutils.

VO2G_ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT

_vot2g_first_exe() {
    local c
    for c in "$@"; do
        [[ -n $c && -x $c && ! -d $c ]] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}
VOT2G_TOOLS="${VOT2G_TOOLS:-$VO2G_ROOT/build/tools}"
if [[ "$(uname -s)" != Darwin && -d "$VOT2G_TOOLS/cctools/vot2g-bin" && ":$PATH:" != *":$VOT2G_TOOLS/cctools/vot2g-bin:"* ]]; then
    PATH="$VOT2G_TOOLS/cctools/vot2g-bin:$VOT2G_TOOLS/cctools/bin:$PATH"
    export PATH
fi
_vot2g_plat_bins() { # <dir holding Legacy iOS Kit's bin/>: this platform's folder only (the
    # other platform's binaries are executable files too, but cannot run here)
    local arch
    arch="$(uname -m)"; [[ $arch == aarch64 ]] && arch=arm64
    if [[ "$(uname -s)" == Darwin ]]; then printf '%s\n' "$1/bin/macos"; else printf '%s\n' "$1/bin/linux/$arch"; fi
}

# The Legacy iOS Kit folders to look in, in order. setup.sh builds in <clone>/worktrees/<branch>
# (worktrees/421 in the public clone, worktrees/publish/421 in the private one) and keeps Legacy iOS
# Kit in <clone>/Legacy-iOS-Kit, so a script run straight from a worktree finds it there too.
_vot2g_lik_dirs() {
    local common top
    [[ -n ${VOT2G_LIK_DIR:-} ]] && printf '%s\n' "$VOT2G_LIK_DIR"
    printf '%s\n' "$VO2G_ROOT/Legacy-iOS-Kit"
    if common="$(git -C "$VO2G_ROOT" rev-parse --git-common-dir 2>/dev/null)" && [[ -n $common ]]; then
        [[ $common == /* ]] || common="$VO2G_ROOT/$common"
        top="$(cd "$common/.." 2>/dev/null && pwd)" && [[ -n $top && $top != "$VO2G_ROOT" ]] && printf '%s\n' "$top/Legacy-iOS-Kit"
    fi
    [[ $VO2G_ROOT == */worktrees/* ]] && printf '%s\n' "${VO2G_ROOT%%/worktrees/*}/Legacy-iOS-Kit"
    return 0
}

if [[ -z ${CLANG:-} ]]; then
    CLANG="$(_vot2g_first_exe /opt/homebrew/opt/llvm/bin/clang /usr/local/opt/llvm/bin/clang \
        /home/linuxbrew/.linuxbrew/opt/llvm/bin/clang "$(xcrun --find clang 2>/dev/null)" \
        "$(command -v clang 2>/dev/null)")" || CLANG=clang
fi
if [[ -z ${LD_CLASSIC:-} ]]; then
    LD_CLASSIC="$(_vot2g_first_exe "$(xcrun --find ld-classic 2>/dev/null)" \
        /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/ld-classic \
        /Library/Developer/CommandLineTools/usr/bin/ld-classic "$VOT2G_TOOLS/cctools/bin/arm-apple-darwin11-ld" \
        "$(command -v ld64 2>/dev/null)" \
        "$(compgen -c 2>/dev/null | grep -E '^arm(v[0-9a-z]+)?-apple-darwin[0-9.]*-ld$' | sort -u | head -1 | xargs -r command -v 2>/dev/null)")" \
        || LD_CLASSIC=ld-classic
fi
if [[ -z ${LLVM_OBJDUMP:-} ]]; then
    LLVM_OBJDUMP="$(_vot2g_first_exe "$(dirname "$CLANG")/llvm-objdump" /opt/homebrew/opt/llvm/bin/llvm-objdump \
        /usr/local/opt/llvm/bin/llvm-objdump /home/linuxbrew/.linuxbrew/opt/llvm/bin/llvm-objdump \
        "$(xcrun --find llvm-objdump 2>/dev/null)" "$(command -v llvm-objdump 2>/dev/null)" \
        "$(ls /usr/bin/llvm-objdump-* 2>/dev/null | sort -V | tail -1)")" || LLVM_OBJDUMP=llvm-objdump
fi
if [[ -z ${LDID:-} ]]; then
    # shellcheck disable=SC2046
    LDID="$(_vot2g_first_exe $(for d in $(_vot2g_plat_bins "$VO2G_ROOT") $(_vot2g_lik_dirs | while IFS= read -r l; do _vot2g_plat_bins "$l"; done); do echo "$d/ldid"; done) \
        "$(command -v ldid 2>/dev/null)")" || LDID=ldid
fi
if [[ -z ${HFSPLUS:-} ]]; then
    # shellcheck disable=SC2046
    HFSPLUS="$(_vot2g_first_exe $(for d in $(_vot2g_lik_dirs | while IFS= read -r l; do _vot2g_plat_bins "$l"; done) $(_vot2g_plat_bins "$VO2G_ROOT"); do echo "$d/hfsplus"; done) \
        "$(command -v hfsplus 2>/dev/null)")" || HFSPLUS=""
fi
export CLANG LD_CLASSIC LLVM_OBJDUMP LDID HFSPLUS VOT2G_TOOLS
