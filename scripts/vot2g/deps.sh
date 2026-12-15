#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G dependencies: finds the platform's package manager (Homebrew on macOS; apt, dnf, pacman or
# zypper on Linux, else Homebrew), installs Homebrew first if there is none, then installs what the
# pipeline uses. Every tool below is one the scripts actually call:
#   git, curl                 clone Legacy iOS Kit, download the IPSWs and Ghidra
#   python3 (3.8+) + venv     firmware unpacking, payload.py, patch_restore.py, decompile_all.py,
#                             gen_ghidra_annotations.py, extract_dsc_dylib.py, translate_voiced.py
#   capstone, lief (pip)      translate_voiced.py (in .venv-vot2g)
#   unicorn (pip)             the emulation checks: the Zoom adr check and difftest, the Voice Control
#                             adr, speech and difftest checks (in .venv-vot2g, installed by default so
#                             every check runs; --no-emu leaves it out)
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
# A package that is already installed is left as it is, unless its version is below what VOT2G needs
# (Python older than 3.8, say), and then only it is upgraded: deps.sh installs only what is missing and
# never upgrades everything. At the end it says which packages were already there, which it upgraded
# and which it installed.
#
# What it installs is written down for the main branch's cleanup.sh (scripts/vot2g/install_record.sh):
# the first time it runs on a clone, before installing anything, it saves the list of packages that
# were already installed (baseline.txt, written once), and every run adds what it installed, upgraded
# or made to installed.txt, both in .git/vot2g of the clone. Every worktree of the clone uses the same two
# files. Rerunning deps.sh, or setup or a bootstrap that runs it, on an existing venv installs what that
# venv is missing (unicorn too), since pip runs every time.
#
#   scripts/vot2g/deps.sh [--no-ghidra] [--no-emu] [--dry-run] [--yes] [--baseline-only]
#
#   --no-ghidra      no JDK and no Ghidra (when the build does not need to decompile)
#   --no-emu         no unicorn in .venv-vot2g (the emulation checks are then skipped, with a warning)
#   --with-emu       accepted for older commands; unicorn is installed by default now
#   --baseline-only  only save the list of packages already installed, if it is not saved yet (setup.sh
#                    runs this before the bootstrap), and install nothing
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/vot2g/install_record.sh
source "$(dirname "${BASH_SOURCE[0]}")/install_record.sh"
WITH_GHIDRA=1; WITH_EMU=1; BASELINE_ONLY=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-ghidra) WITH_GHIDRA=0; shift ;;
        --with-emu) WITH_EMU=1; shift ;;   # the default now; kept so older commands still work
        --no-emu) WITH_EMU=0; shift ;;
        --baseline-only) BASELINE_ONLY=1; shift ;;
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
    # VOT2G_BREW_PATHS: where to look for brew when it is not on PATH (setup's tests point it at a stub).
    for b in ${VOT2G_BREW_PATHS-/opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew $HOME/.linuxbrew/bin/brew}; do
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

# The packages already installed, before anything is installed: once per clone, for cleanup.sh.
PM="$(pick_pm)"
HB=absent; have brew && HB=present
ir_baseline "$PM" "$HB"
(( BASELINE_ONLY )) && exit 0

step "Platform: $VOT2G_OS $VOT2G_ARCH$([[ $VOT2G_WSL == 1 ]] && echo ' (WSL)')"
if [[ $VOT2G_OS == macos ]]; then
    if ! xcode-select -p > /dev/null 2>&1; then
        warn "Apple's command line tools are not installed."
        run xcode-select --install || true
        die "finish the command line tools install that just opened (or run: xcode-select --install), then run bootstrap.sh again."
    fi
    ok "Apple command line tools at $(xcode-select -p)"
fi

if [[ $PM == none ]]; then
    step "No package manager found: installing Homebrew (https://brew.sh)"
    ask "Install Homebrew now?" 1 || die "a package manager is needed; install Homebrew from https://brew.sh and run again."
    run_sh 'NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"' \
        || die "the Homebrew installer failed"
    [[ $VOT2G_DRY_RUN == 1 ]] || brew_shellenv || die "Homebrew installed but brew is not on PATH; open a new shell and run again."
    PM=brew
    [[ $VOT2G_DRY_RUN == 1 ]] || ir_record homebrew "$(brew --prefix 2>/dev/null)"
fi
ok "package manager: $PM"

pkgs=()
case "$PM" in
    brew)
        pkgs=(git curl python@3.12 llvm)
        [[ $VOT2G_OS == linux ]] && pkgs+=(cmake make)   # Homebrew on Linux: to build cctools-port
        (( WITH_GHIDRA )) && pkgs+=(openjdk@21)   # Ghidra itself: the pinned 12.1.4 below
        # Only what is missing is installed, and nothing else is upgraded on the way.
        pm_install() { run env HOMEBREW_NO_INSTALL_UPGRADE=1 brew install "$@"; }
        pm_upgrade() { run brew upgrade "$@"; } ;;
    apt-get)
        pkgs=(git curl ca-certificates python3 python3-venv python3-pip gzip tar unzip clang llvm
              build-essential cmake uuid-dev libssl-dev zlib1g-dev file xz-utils)
        (( WITH_GHIDRA )) && pkgs+=(openjdk-21-jdk-headless)
        pm_install() { run $SUDO apt-get update && run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"; }
        pm_upgrade() { run $SUDO apt-get update && run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --only-upgrade "$@"; } ;;
    dnf)
        pkgs=(git curl python3 python3-pip gzip tar unzip clang llvm
              gcc-c++ make cmake libuuid-devel openssl-devel zlib-devel file xz)
        (( WITH_GHIDRA )) && pkgs+=(java-21-openjdk-devel)
        pm_install() { run $SUDO dnf install -y "$@"; }
        pm_upgrade() { run $SUDO dnf upgrade -y "$@"; } ;;
    pacman)
        pkgs=(git curl python python-pip gzip tar unzip clang llvm
              base-devel cmake util-linux-libs openssl zlib file xz)
        (( WITH_GHIDRA )) && pkgs+=(jdk21-openjdk)
        pm_install() { run $SUDO pacman -S --needed --noconfirm "$@"; }
        pm_upgrade() { run $SUDO pacman -S --noconfirm "$@"; } ;;
    zypper)
        pkgs=(git curl python3 python3-pip gzip tar unzip clang llvm
              gcc-c++ make cmake libuuid-devel libopenssl-devel zlib-devel file xz)
        (( WITH_GHIDRA )) && pkgs+=(java-21-openjdk-devel)
        pm_install() { run $SUDO zypper --non-interactive install "$@"; }
        pm_upgrade() { run $SUDO zypper --non-interactive update "$@"; } ;;
esac
# Which are there already, which are too old, which are missing.
BEFORE="$(ir_list "$PM")"; missing=(); too_old=()
for p in "${pkgs[@]}"; do
    v="$(ir_version "$BEFORE" "$p")"; min="$(ir_min_version "$PM" "$p")"
    if [[ -z $v ]]; then missing+=("$p")
    elif [[ -n $min ]] && ir_version_lt "$v" "$min"; then too_old+=("$p"); info "$p $v is older than the $min VOT2G needs, so it is upgraded"
    fi
done
if (( ${#missing[@]} )); then
    step "Installing packages with $PM: ${missing[*]}"
    pm_install "${missing[@]}" || die "$PM could not install: ${missing[*]}"
else
    step "Packages: everything VOT2G uses from $PM is already installed (${pkgs[*]})"
fi
if (( ${#too_old[@]} )); then
    step "Upgrading with $PM, because VOT2G needs a newer version: ${too_old[*]}"
    pm_upgrade "${too_old[@]}" || die "$PM could not upgrade: ${too_old[*]}"
fi
IR_NEW=(); IR_DEPS=(); IR_UPGRADED=(); IR_PRESENT=()
[[ $VOT2G_DRY_RUN == 1 ]] || ir_after_install "$PM" "$BEFORE" "${pkgs[@]}"

if [[ $VOT2G_OS == linux ]]; then
    step "cctools-port: the ld64, otool, lipo and nm VOT2G builds with on Linux"
    bargs=(); [[ $VOT2G_DRY_RUN == 1 ]] && bargs+=(--dry-run)
    bash "$VOT2G_LIB_DIR/build_cctools.sh" ${bargs[@]+"${bargs[@]}"} || die "building cctools-port failed (see above)"
    ir_record_path "$TOOLS/cctools"
fi

step "Python environment for the pipeline ($VENV)"
PY=python3
[[ $PM == brew && -x "$(brew --prefix python@3.12 2>/dev/null)/bin/python3.12" ]] && PY="$(brew --prefix python@3.12)/bin/python3.12"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    "$PY" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' || die "$PY is older than Python 3.8"
fi
if [[ ! -x $VENV/bin/python ]]; then
    run "$PY" -m venv "$VENV" || die "could not create $VENV (on Debian/Ubuntu: apt install python3-venv)"
    ir_record_path "$VENV"
fi
# pip runs every time, so an existing venv gets whatever it lacks (unicorn, in a venv made before it
# was installed by default).
pip_pkgs=("capstone==5.0.7" "lief==1.0.0")
(( WITH_EMU )) && pip_pkgs+=("unicorn==2.1.4")
(( WITH_EMU )) || info "--no-emu: no unicorn, so the emulation checks will be skipped (with a warning)"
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
            ir_record_path "$TOOLS/$GHIDRA_ZIP"; ir_record_path "$TOOLS/ghidra_${GHIDRA_VERSION}_PUBLIC"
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
            ir_record_path "$TOOLS/gradle-home"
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
step "What deps.sh found and did with $PM"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    info "already installed: $(n=(); for p in "${pkgs[@]}"; do [[ " ${missing[*]-} " == *" $p "* ]] || n+=("$p"); done; echo "${n[*]:-none}")"
    info "would install: ${missing[*]:-nothing}"
    info "would upgrade: ${too_old[*]:-nothing}"
else
    info "already installed, left as they were: ${IR_PRESENT[*]:-none}"
    info "upgraded: $( (( ${#IR_UPGRADED[@]} )) && printf '%s; ' "${IR_UPGRADED[@]}" | sed 's/; $//' || echo none)"
    info "newly installed: ${IR_NEW[*]:-none}$( (( ${#IR_DEPS[@]} )) && echo ", and ${#IR_DEPS[@]} more as their dependencies (${IR_DEPS[*]})")"
    info "recorded for cleanup.sh in $(ir_dir)"
fi
echo
echo "DEPENDENCIES READY"
