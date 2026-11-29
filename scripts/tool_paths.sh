# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Default locations for the VOT2G build and check scripts, found on this machine rather than
# hard-coded. Sourced, not run. Anything already set in the environment wins:
#   VO2G_ROOT     the repo checkout (default: the folder above scripts/)
#   CLANG         clang that targets armv6-apple-ios: Homebrew's llvm, else Apple's (xcrun), else PATH
#   LD_CLASSIC    an ld64 that links armv6: ld-classic from Xcode or the command line tools, else ld64
#   LLVM_OBJDUMP  next to CLANG, else Homebrew's llvm, else Apple's, else PATH
#   LDID          the repo's bin/, else the bootstrap's Legacy-iOS-Kit/bin/, else PATH
# A tool that is not found stays as its bare name, so the error names it.

VO2G_ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT

_vot2g_first_exe() {
    local c
    for c in "$@"; do
        [[ -n $c && -x $c && ! -d $c ]] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}
_vot2g_plat_bins() { # <dir holding Legacy iOS Kit's bin/>
    local arch
    arch="$(uname -m)"; [[ $arch == aarch64 ]] && arch=arm64
    printf '%s\n' "$1/bin/macos" "$1/bin/linux/$arch"
}

if [[ -z ${CLANG:-} ]]; then
    CLANG="$(_vot2g_first_exe /opt/homebrew/opt/llvm/bin/clang /usr/local/opt/llvm/bin/clang \
        /home/linuxbrew/.linuxbrew/opt/llvm/bin/clang "$(xcrun --find clang 2>/dev/null)" \
        "$(command -v clang 2>/dev/null)")" || CLANG=clang
fi
if [[ -z ${LD_CLASSIC:-} ]]; then
    LD_CLASSIC="$(_vot2g_first_exe "$(xcrun --find ld-classic 2>/dev/null)" \
        /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/ld-classic \
        /Library/Developer/CommandLineTools/usr/bin/ld-classic "$(command -v ld64 2>/dev/null)")" || LD_CLASSIC=ld-classic
fi
if [[ -z ${LLVM_OBJDUMP:-} ]]; then
    LLVM_OBJDUMP="$(_vot2g_first_exe "$(dirname "$CLANG")/llvm-objdump" /opt/homebrew/opt/llvm/bin/llvm-objdump \
        /usr/local/opt/llvm/bin/llvm-objdump /home/linuxbrew/.linuxbrew/opt/llvm/bin/llvm-objdump \
        "$(xcrun --find llvm-objdump 2>/dev/null)" "$(command -v llvm-objdump 2>/dev/null)")" || LLVM_OBJDUMP=llvm-objdump
fi
if [[ -z ${LDID:-} ]]; then
    # shellcheck disable=SC2046
    LDID="$(_vot2g_first_exe $(for d in $(_vot2g_plat_bins "$VO2G_ROOT") $(_vot2g_plat_bins "$VO2G_ROOT/Legacy-iOS-Kit"); do echo "$d/ldid"; done) \
        "$(command -v ldid 2>/dev/null)")" || LDID=ldid
fi
export CLANG LD_CLASSIC LLVM_OBJDUMP LDID
