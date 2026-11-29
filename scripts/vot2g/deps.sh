#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G dependencies: finds the platform's package manager (Homebrew on macOS; apt, dnf, pacman or
# zypper on Linux, else Homebrew), installs Homebrew first if there is none, then installs what the
# pipeline uses. Every tool below is one the scripts actually call:
#   git, curl                 clone Legacy iOS Kit, download the IPSWs and Ghidra
#   python3 (3.8+) + venv     firmware unpacking, payload.py, patch_restore.py, decompile_all.py,
#                             gen_ghidra_annotations.py, extract_dsc_dylib.py, translate_voiced.py
#   capstone, lief (pip)      translate_voiced.py (in .venv-vot2g; unicorn too with --with-emu)
#   JDK 21 + Ghidra 12.1.4    decompile.sh (analyzeHeadless)
#   LLVM (clang, llvm-objdump) build_local.sh, arm_insn_check.py, translate_voiced.py
#   cctools-port (Linux only)   ld64 that links armv6, otool, lipo, nm: built from pinned source by
#                               scripts/vot2g/build_cctools.sh (with cmake, make, clang, uuid,
#                               OpenSSL and zlib headers); macOS uses Apple's own tools instead
#   gzip, tar                 Legacy iOS Kit's jailbreak tars
# Legacy iOS Kit's own tools (dmg, hfsplus, ipsw, ldid, ...) come prebuilt with Legacy iOS Kit, and
# restore.sh installs its device dependencies itself on its first run. On macOS the build also needs
# Apple's command line tools (otool, lipo, nm, plutil and an ld-classic that links armv6); on Linux
# scripts/vot2g/plutil.py stands in for plutil.
#
#   scripts/vot2g/deps.sh [--no-ghidra] [--with-emu] [--dry-run] [--yes]
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
WITH_GHIDRA=1; WITH_EMU=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-ghidra) WITH_GHIDRA=0; shift ;;
        --with-emu) WITH_EMU=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        --yes|-y) VOT2G_ASSUME_YES=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
detect_platform
GHIDRA_VERSION=12.1.4
GHIDRA_ZIP="ghidra_12.1.4_PUBLIC_20260921.zip"
GHIDRA_URL="https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_12.1.4_build/$GHIDRA_ZIP"
GHIDRA_SHA256="ddac49f903da9d5bac833e5cc79395098b9c33cfd3279be5f31bd00387d2d4db"
# Ghidra's release zip has its native decompiler only for linux_x86_64 and win_x86_64; elsewhere
# (Linux arm64, and macOS without Homebrew's ghidra) it is built with Ghidra's own Gradle wrapper,
# which downloads this Gradle (SHA-256 from services.gradle.org, pinned into the wrapper).
GRADLE_DIST_SHA256="acd53f1edaf02f1a8ff99879f8a34b302661a057d9b063ae9e35b552f804d20a"   # gradle-9.7.1-bin.zip
TOOLS="${VOT2G_TOOLS:-$VOT2G_REPO/build/tools}"
VENV="${VOT2G_VENV:-$VOT2G_REPO/.venv-vot2g}"
ENV_FILE="$VOT2G_REPO/build/vot2g-env.sh"   # what later steps source: JAVA_HOME, GHIDRA_HEADLESS, ...

SUDO=""
if [[ $VOT2G_OS == linux && $(id -u) != 0 ]]; then
    have sudo && SUDO="sudo" || warn "not root and no sudo: system packages cannot be installed"
fi

brew_shellenv() {
    local b
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew "$HOME/.linuxbrew/bin/brew"; do
        if [[ -x $b ]]; then eval "$("$b" shellenv)"; return 0; fi
    done
    return 1
}

pick_pm() {
    if [[ $VOT2G_OS == macos ]]; then
        have brew || brew_shellenv || true
        have brew && { echo brew; return; }
    else
        for pm in apt-get dnf pacman zypper; do have "$pm" && { echo "$pm"; return; }; done
        have brew || brew_shellenv || true
        have brew && { echo brew; return; }
    fi
    echo none
}

step "Platform: $VOT2G_OS $VOT2G_ARCH$([[ $VOT2G_WSL == 1 ]] && echo ' (WSL)')"
if [[ $VOT2G_OS == macos ]]; then
    if ! xcode-select -p > /dev/null 2>&1; then
        warn "Apple's command line tools are not installed."
        run xcode-select --install || true
        die "finish the command line tools install that just opened (or run: xcode-select --install), then run bootstrap.sh again."
    fi
    ok "Apple command line tools at $(xcode-select -p)"
fi

PM="$(pick_pm)"
if [[ $PM == none ]]; then
    step "No package manager found: installing Homebrew (https://brew.sh)"
    ask "Install Homebrew now?" 1 || die "a package manager is needed; install Homebrew from https://brew.sh and run again."
    run_sh 'NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"' \
        || die "the Homebrew installer failed"
    [[ $VOT2G_DRY_RUN == 1 ]] || brew_shellenv || die "Homebrew installed but brew is not on PATH; open a new shell and run again."
    PM=brew
fi
ok "package manager: $PM"

pkgs=()
case "$PM" in
    brew)
        pkgs=(git curl python@3.12 llvm)
        [[ $VOT2G_OS == linux ]] && pkgs+=(cmake make)   # Homebrew on Linux: to build cctools-port
        (( WITH_GHIDRA )) && pkgs+=(openjdk@21)   # Ghidra itself: the pinned 12.1.4 below
        pm_install() { run brew install "$@"; } ;;
    apt-get)
        pkgs=(git curl ca-certificates python3 python3-venv python3-pip gzip tar unzip clang llvm
              build-essential cmake uuid-dev libssl-dev zlib1g-dev file xz-utils)
        (( WITH_GHIDRA )) && pkgs+=(openjdk-21-jdk-headless)
        pm_install() { run $SUDO apt-get update && run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"; } ;;
    dnf)
        pkgs=(git curl python3 python3-pip gzip tar unzip clang llvm
              gcc-c++ make cmake libuuid-devel openssl-devel zlib-devel file xz)
        (( WITH_GHIDRA )) && pkgs+=(java-21-openjdk-devel)
        pm_install() { run $SUDO dnf install -y "$@"; } ;;
    pacman)
        pkgs=(git curl python python-pip gzip tar unzip clang llvm
              base-devel cmake util-linux-libs openssl zlib file xz)
        (( WITH_GHIDRA )) && pkgs+=(jdk21-openjdk)
        pm_install() { run $SUDO pacman -S --needed --noconfirm "$@"; } ;;
    zypper)
        pkgs=(git curl python3 python3-pip gzip tar unzip clang llvm
              gcc-c++ make cmake libuuid-devel libopenssl-devel zlib-devel file xz)
        (( WITH_GHIDRA )) && pkgs+=(java-21-openjdk-devel)
        pm_install() { run $SUDO zypper --non-interactive install "$@"; } ;;
esac
step "Installing packages with $PM: ${pkgs[*]}"
pm_install "${pkgs[@]}" || die "$PM could not install: ${pkgs[*]}"

if [[ $VOT2G_OS == linux ]]; then
    step "cctools-port: the ld64, otool, lipo and nm VOT2G builds with on Linux"
    bargs=(); [[ $VOT2G_DRY_RUN == 1 ]] && bargs+=(--dry-run)
    bash "$VOT2G_LIB_DIR/build_cctools.sh" ${bargs[@]+"${bargs[@]}"} || die "building cctools-port failed (see above)"
fi

step "Python environment for the pipeline ($VENV)"
PY=python3
[[ $PM == brew && -x "$(brew --prefix python@3.12 2>/dev/null)/bin/python3.12" ]] && PY="$(brew --prefix python@3.12)/bin/python3.12"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    "$PY" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' || die "$PY is older than Python 3.8"
fi
[[ -x $VENV/bin/python ]] || run "$PY" -m venv "$VENV" || die "could not create $VENV (on Debian/Ubuntu: apt install python3-venv)"
pip_pkgs=("capstone==5.0.7" "lief==1.0.0")
(( WITH_EMU )) && pip_pkgs+=("unicorn==2.1.4")
run "$VENV/bin/python" -m pip install --quiet --upgrade pip || warn "pip upgrade failed (continuing)"
run "$VENV/bin/python" -m pip install --quiet "${pip_pkgs[@]}" || die "pip could not install ${pip_pkgs[*]}"
ok "venv ready: ${pip_pkgs[*]}"

JAVA_HOME_FOUND=""; GHIDRA_FOUND=""
if (( WITH_GHIDRA )); then
    step "Ghidra $GHIDRA_VERSION and a JDK 21"
    for j in "$(brew --prefix openjdk@21 2>/dev/null)/libexec/openjdk.jdk/Contents/Home" "$(brew --prefix openjdk@21 2>/dev/null)" \
             "$(/usr/libexec/java_home -v 21 2>/dev/null)" /usr/lib/jvm/java-21-openjdk /usr/lib/jvm/java-21-openjdk-amd64 \
             /usr/lib/jvm/java-21-openjdk-arm64 /usr/lib/jvm/java-21-openjdk-"$(uname -m)" /usr/lib64/jvm/java-21-openjdk; do
        [[ -n $j && -x $j/bin/java && -x $j/bin/javac ]] && { JAVA_HOME_FOUND="$j"; break; }
    done
    [[ -n $JAVA_HOME_FOUND || $VOT2G_DRY_RUN == 1 ]] || die "no JDK 21 found after installing it; set JAVA_HOME to a JDK 21 and run again"
    ok "JDK 21: ${JAVA_HOME_FOUND:-(dry run)}"
    # The committed analysis/ghidra output was made with Ghidra 12.1.4, so the same version is used
    # everywhere: an installed Homebrew ghidra if it is exactly 12.1.4, else the official release zip.
    g=""; have brew && g="$(brew --prefix ghidra 2>/dev/null)/libexec/support/analyzeHeadless"
    gver=""; [[ -n $g && -x $g ]] && gver="$(sed -n 's/^application.version=//p' "$(dirname "$g")/../Ghidra/application.properties" 2>/dev/null)"
    if [[ $gver == "$GHIDRA_VERSION" ]]; then
        GHIDRA_FOUND="$g"
    else
        [[ -n $gver ]] && info "Homebrew has Ghidra $gver; using the pinned $GHIDRA_VERSION release instead"
        GHIDRA_FOUND="$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC/support/analyzeHeadless"
        if [[ ! -x $GHIDRA_FOUND ]]; then
            download "$GHIDRA_URL" "$TOOLS/$GHIDRA_ZIP" "" 569649598
            if [[ $VOT2G_DRY_RUN != 1 ]]; then
                got="$(if have sha256sum; then sha256sum "$TOOLS/$GHIDRA_ZIP"; else shasum -a 256 "$TOOLS/$GHIDRA_ZIP"; fi | awk '{print $1}')"
                [[ $got == "$GHIDRA_SHA256" ]] || die "$GHIDRA_ZIP has the wrong SHA-256 ($got); delete it and run again"
                ok "Ghidra download verified (SHA-256 $GHIDRA_SHA256)"
            fi
            # Keep the zip's timestamps (extractall does not): with every file stamped "now", a .sinc
            # unpacked after its .sla looks newer, so Ghidra recompiles that language on first use, into
            # its own folder, and parallel decompiles read the half-written .sla.
            run py -c 'import os, sys, time, zipfile
z = zipfile.ZipFile(sys.argv[1])
for i in z.infolist():
    path = z.extract(i, sys.argv[2])
    if not i.is_dir():
        mode = (i.external_attr >> 16) & 0o777
        if mode:
            os.chmod(path, mode)
        t = time.mktime(i.date_time + (0, 0, -1))
        os.utime(path, (t, t))' "$TOOLS/$GHIDRA_ZIP" "$TOOLS" || die "could not unpack $GHIDRA_ZIP"
            run chmod +x "$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC/support/analyzeHeadless" "$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC/support/launch.sh" \
                "$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC/ghidraRun"
            run_sh "find '$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC' -name '*.sh' -exec chmod +x {} +; find '$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC' -path '*/os/*' -type f -exec chmod +x {} +"
        fi
    fi
    case "$(uname -s)-$(uname -m)" in   # Ghidra's name for this platform (also in scripts/decompile.sh)
        Darwin-arm64) gplat=mac_arm_64 ;; Darwin-x86_64) gplat=mac_x86_64 ;;
        Linux-aarch64|Linux-arm64) gplat=linux_arm_64 ;; Linux-x86_64) gplat=linux_x86_64 ;; *) gplat="" ;;
    esac
    gdir="$(dirname "$(dirname "$GHIDRA_FOUND")")"
    gdec_ok() { [[ -x $gdir/Ghidra/Features/Decompiler/os/$gplat/decompile || -x $gdir/Ghidra/Features/Decompiler/build/os/$gplat/decompile ]]; }
    if [[ -n $gplat ]] && ! gdec_ok; then
        step "Building Ghidra's native decompiler for $gplat (the release zip has none for it; about a minute)"
        gw="$gdir/support/gradle/gradlew"; gprops="$gdir/support/gradle/gradle-wrapper.properties"
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            info "would run: (cd $gdir/support/gradle && ./gradlew --no-daemon buildNatives), Gradle in $TOOLS/gradle-home"
        else
            [[ -f $gw && -w $gdir ]] || die "Ghidra in $gdir has no native decompiler for $gplat and cannot build one there (support/gradle/gradlew missing or not writable)"
            grep -q '^distributionSha256Sum=' "$gprops" || printf 'distributionSha256Sum=%s\n' "$GRADLE_DIST_SHA256" >> "$gprops"
            mkdir -p "$VOT2G_REPO/build/bootstrap"
            glog="$VOT2G_REPO/build/bootstrap/ghidra-natives.log"
            if ! (cd "$gdir/support/gradle" && JAVA_HOME="$JAVA_HOME_FOUND" GRADLE_USER_HOME="$TOOLS/gradle-home" \
                    bash ./gradlew --no-daemon buildNatives) > "$glog" 2>&1; then
                tail -20 "$glog"
                die "building Ghidra's native decompiler failed (log: $glog; it needs a C++ compiler and make)"
            fi
            gdec_ok || die "Ghidra's buildNatives ran but left no decompiler for $gplat (log: $glog)"
            ok "Ghidra native decompiler built for $gplat"
        fi
    fi
    ok "Ghidra: $GHIDRA_FOUND"
fi

LLVM_OBJDUMP_FOUND=""
for o in "$(brew --prefix llvm 2>/dev/null)/bin/llvm-objdump" "$(command -v llvm-objdump 2>/dev/null)" \
         "$(ls /usr/bin/llvm-objdump-* 2>/dev/null | sort -V | tail -1)" "$(xcrun --find llvm-objdump 2>/dev/null)"; do
    [[ -n $o && -x $o ]] && { LLVM_OBJDUMP_FOUND="$o"; break; }
done
[[ -n $LLVM_OBJDUMP_FOUND || $VOT2G_DRY_RUN == 1 ]] || die "llvm-objdump not found after installing LLVM"
ok "llvm-objdump: ${LLVM_OBJDUMP_FOUND:-(dry run)}"

if [[ $VOT2G_DRY_RUN != 1 ]]; then
    mkdir -p "$(dirname "$ENV_FILE")"
    {
        echo "# Written by scripts/vot2g/deps.sh on $(date); sourced by bootstrap.sh."
        printf 'export VOT2G_PYTHON=%q\n' "$VENV/bin/python"
        printf 'export LLVM_OBJDUMP=%q\n' "$LLVM_OBJDUMP_FOUND"
        [[ -n $JAVA_HOME_FOUND ]] && printf 'export JAVA_HOME=%q\n' "$JAVA_HOME_FOUND"
        [[ -n $GHIDRA_FOUND ]] && printf 'export GHIDRA_HEADLESS=%q\n' "$GHIDRA_FOUND"
        [[ $PM == brew ]] && printf 'export VOT2G_BREW_LLVM=%q\n' "$(brew --prefix llvm 2>/dev/null)"
    } > "$ENV_FILE"
    ok "tool locations saved to $ENV_FILE"
fi
echo
echo "DEPENDENCIES READY"
