# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Shared helpers for the VOT2G bootstrap (bootstrap.sh and scripts/vot2g/*.sh). Sourced, not run.
#
# Conventions: every step prints "==> what it is doing" first; VOT2G_DRY_RUN=1 makes run() print
# commands instead of running them; die() stops with a sentence saying what to do next.

VOT2G_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VOT2G_REPO="${VOT2G_REPO:-$(cd "$VOT2G_LIB_DIR/../.." && pwd)}"
VOT2G_DRY_RUN="${VOT2G_DRY_RUN:-0}"
VOT2G_ASSUME_YES="${VOT2G_ASSUME_YES:-0}"

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    _c_step=$'\033[1;34m'; _c_warn=$'\033[1;33m'; _c_err=$'\033[1;31m'; _c_ok=$'\033[1;32m'; _c_off=$'\033[0m'
else
    _c_step=; _c_warn=; _c_err=; _c_ok=; _c_off=
fi

step() { printf '\n%s==> %s%s\n' "$_c_step" "$*" "$_c_off"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    %sOK:%s %s\n' "$_c_ok" "$_c_off" "$*"; }
warn() { printf '%sWARNING:%s %s\n' "$_c_warn" "$_c_off" "$*" >&2; }
die()  { printf '%sSTOPPED:%s %s\n' "$_c_err" "$_c_off" "$*" >&2; exit 1; }

# run <cmd...>: run it, or print it under --dry-run.
run() {
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        printf '    [dry-run] %s\n' "$(printf '%q ' "$@")"
        return 0
    fi
    "$@"
}

# run_sh "<shell text>": the same for a command line that needs a shell (pipes, cd, redirects).
run_sh() {
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        printf '    [dry-run] %s\n' "$1"
        return 0
    fi
    bash -c "$1"
}

have() { command -v "$1" >/dev/null 2>&1; }

# ask "<question>" <default 1=yes 0=no>: returns 0 for yes. Non-interactive (no TTY, or
# VOT2G_ASSUME_YES=1) takes the default.
ask() {
    local q="$1" def="${2:-0}" ans hint="[y/N]"
    [[ $def == 1 ]] && hint="[Y/n]"
    if [[ $VOT2G_ASSUME_YES == 1 || ! -t 0 ]]; then
        info "$q $hint -> $([[ $def == 1 ]] && echo yes || echo no) (non-interactive default)"
        [[ $def == 1 ]]
        return
    fi
    read -r -p "    $q $hint " ans
    case "$ans" in
        [Yy]*) return 0 ;;
        [Nn]*) return 1 ;;
        *) [[ $def == 1 ]] ;;
    esac
}

# Platform: VOT2G_OS (macos|linux), VOT2G_ARCH (x86_64|arm64), VOT2G_WSL (0|1).
detect_platform() {
    case "$(uname -s)" in
        Darwin) VOT2G_OS=macos ;;
        Linux)  VOT2G_OS=linux ;;
        MINGW*|MSYS*|CYGWIN*) die "Windows is supported through WSL only: install a WSL Ubuntu (wsl --install -d Ubuntu) and run bootstrap.sh inside it." ;;
        *) die "unsupported system $(uname -s): VOT2G runs on macOS and Linux (Windows through WSL), the same as Legacy iOS Kit." ;;
    esac
    VOT2G_ARCH="$(uname -m)"
    [[ $VOT2G_ARCH == aarch64 ]] && VOT2G_ARCH=arm64
    if [[ $VOT2G_OS == macos && "$(sysctl -in hw.optional.arm64 2>/dev/null)" == 1 ]]; then
        VOT2G_ARCH=arm64   # Apple silicon, even under Rosetta
    fi
    case "$VOT2G_ARCH" in
        x86_64|arm64) ;;
        *) die "unsupported CPU $VOT2G_ARCH: Legacy iOS Kit ships tools for x86_64 and arm64 only." ;;
    esac
    export VOT2G_WSL=0
    if [[ $VOT2G_OS == linux ]] && grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
        VOT2G_WSL=1
    fi
}

# Legacy iOS Kit's prebuilt tools for this platform (dmg, hfsplus, ldid, ...).
lik_bin_dir() { # <Legacy iOS Kit dir>
    if [[ $VOT2G_OS == macos ]]; then echo "$1/bin/macos"; else echo "$1/bin/linux/$VOT2G_ARCH"; fi
}

sha1_of() {
    if have sha1sum; then sha1sum "$1" | awk '{print $1}'; else shasum -a 1 "$1" | awk '{print $1}'; fi
}

size_of() { wc -c < "$1" | tr -d ' '; }

# download <url> <dest> [<sha1>] [<bytes>]: resumable, verified; reuses a good existing file.
download() {
    local url="$1" dest="$2" sha1="${3:-}" bytes="${4:-}"
    if [[ -s $dest ]]; then
        if [[ -z $sha1 || "$(sha1_of "$dest")" == "$sha1" ]]; then
            ok "already have $(basename "$dest")"
            return 0
        fi
        warn "$(basename "$dest") is there but its SHA-1 does not match; downloading it again"
        run rm -f "${dest:?}"
    fi
    info "downloading $(basename "$dest")${bytes:+ ($(( bytes / 1048576 )) MiB)} from $url"
    run mkdir -p "$(dirname "$dest")"
    run curl -fL --retry 3 --retry-delay 5 -C - -o "$dest.part" "$url" || die "download failed: $url (run bootstrap.sh again to resume)"
    run mv -f "$dest.part" "$dest"
    if [[ $VOT2G_DRY_RUN != 1 && -n $sha1 ]]; then
        [[ "$(sha1_of "$dest")" == "$sha1" ]] || die "$(basename "$dest") downloaded but its SHA-1 is wrong (expected $sha1). Delete it and run again."
        ok "SHA-1 verified: $sha1"
    fi
}

# verify_file <path> <sha1> <label>: a user-supplied file must match Apple's.
verify_file() {
    local f="$1" sha1="$2" label="$3"
    [[ -s $f ]] || die "$label not found at $f"
    [[ $VOT2G_DRY_RUN == 1 ]] && { info "[dry-run] would verify the SHA-1 of $f"; return 0; }
    local got; got="$(sha1_of "$f")"
    [[ $got == "$sha1" ]] || die "$f is not Apple's $label (SHA-1 $got, expected $sha1)"
    ok "$label verified ($sha1)"
}

# A Python 3.8+ interpreter, run isolated (-I) so nothing in the working directory is imported.
python3_ok() {
    have python3 && python3 -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' 2>/dev/null
}
py() { python3 -I -B "$@"; }   # -B: no __pycache__ in the checkout
