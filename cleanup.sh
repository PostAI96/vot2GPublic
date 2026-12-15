#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G cleanup: takes away what setup.sh and the build branches put on this computer.
#
#   ./cleanup.sh [--dry-run] [--yes] [--all]
#
# Always, without a question for each, it removes the project's own files, which are all inside this
# clone: the build branches' worktrees (with git worktree remove, so git stays consistent; with their
# virtual environments .venv-vot2g and .venv-armv6, build/ with build/tools (Ghidra, Gradle's home,
# cctools-port), the extracted firmware and Ghidra's per-run settings, which the decompile scripts keep
# inside the worktree), the Legacy iOS Kit clone (with everything it downloaded and keeps in its saved/
# folder), the IPSWs in firmware/, and any of those folders at the top of the clone. It says what it will
# remove and asks once before it starts. A worktree with changes of your own to its files (outside
# stage/, where builds write) is asked about separately, default no. A worktree outside the clone is left
# alone unless setup made it.
#
# System packages are asked about one at a time, with a yes or no question, and the answer is read back:
#   * deps.sh saved the list of packages installed before VOT2G installed anything (the baseline). Only
#     a package missing from that list and installed now can be removed. One that deps.sh installed
#     because it asked for it defaults to yes; one that came along as a dependency, or that VOT2G uses
#     but whose origin the record does not show, defaults to no. A package that another installed
#     package still needs is not offered (cleanup says which one needs it). A package that was there
#     before is never removed, even if it was upgraded since; cleanup names those with their old and new
#     versions, since Homebrew cannot reliably go back to an older version. If every package VOT2G uses
#     was there before, cleanup says so in one sentence and asks nothing about them.
#   * Homebrew itself only when the baseline says it was not installed before, after listing everything
#     that would go with it, and only with an explicit yes (the default is no, also with --yes).
#   * On Linux, Legacy iOS Kit installs its own packages and a udev rule on its first run; those not in
#     the baseline are asked about too, default no.
#   * Without a baseline (a computer set up before VOT2G kept one), cleanup cannot tell what was there
#     before, so it lists the packages deps.sh installs and asks about each one, default no.
#
#   --dry-run   say everything it would do, and do nothing
#   --yes       take the default answer to every question; a package not known to be VOT2G's, and
#               Homebrew itself, are then left alone
#   --all       also delete this clone itself, last, after asking (default no). Without --all the clone
#               stays, since you cloned it, not setup
#
# Nothing outside this clone is touched, except packages in the record or that you say yes to, and
# folders the record says setup made (a Legacy iOS Kit clone given with --lik-dir, say). cleanup.sh
# refuses to remove /, your home folder or anything that contains it. The record (.git/vot2g) is kept,
# so that a later setup and cleanup still know what was there before; --all removes it with the clone.
#
# For tests: VOT2G_BREW_PATHS replaces the folders searched for brew when it is not on PATH.
set -uo pipefail
SETUP_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f $SETUP_HOME/setup/lib.sh ]] || { echo "STOPPED: setup/lib.sh is missing next to cleanup.sh; this copy of VOT2G is incomplete." >&2; exit 1; }
# shellcheck source=setup/lib.sh
source "$SETUP_HOME/setup/lib.sh"

ALL=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) SETUP_DRY_RUN=1; shift ;;
        --yes|-y) SETUP_ASSUME_YES=1; shift ;;
        --all) ALL=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1 (./cleanup.sh --help lists them)" ;;
    esac
done
export SETUP_DRY_RUN SETUP_ASSUME_YES

# ---------------------------------------------------------------- where, and the safety rules
real_dir() { (cd "$1" 2>/dev/null && pwd -P); }
real_path() { # <path>: its absolute, symlink-free form (the folder resolved; the last part kept)
    if [[ -d $1 && ! -L $1 ]]; then real_dir "$1"; return; fi
    local d; d="$(real_dir "$(dirname "$1")")" || return 1
    echo "$d/$(basename "$1")"
}
have git || die "git is not installed, and cleanup needs it to find this clone and its worktrees."
REPO="$(git -C "$SETUP_HOME" rev-parse --show-toplevel 2>/dev/null)" \
    || die "cleanup needs the git clone of VOT2G that setup.sh ran in; this folder is not one."
REPO="$(real_dir "$REPO")"
HOME_R="$(real_dir "${HOME:-/nonexistent}")"; HOME_R="${HOME_R:-/nonexistent-home}"
case "$REPO" in
    /|"$HOME_R") die "the clone is at $REPO, which is / or your home folder, so cleanup will not touch it." ;;
esac
[[ $HOME_R == "$REPO"/* ]] && die "your home folder is inside the clone ($REPO), so cleanup will not touch it."
GITDIR="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null)"; [[ $GITDIR == /* ]] || GITDIR="$REPO/$GITDIR"
GITDIR="$(real_dir "$GITDIR")"
REC="$GITDIR/vot2g"; BASE="$REC/baseline.txt"; LOG="$REC/installed.txt"

# The basenames a folder setup made outside the clone may have (--lik-dir, --worktrees, VOT2G_TOOLS, ...).
OUTSIDE_NAMES_RE='^(Legacy-iOS-Kit.*|worktrees|firmware|\.venv-vot2g|\.venv-armv6|tools|ghidra_[0-9.]+_PUBLIC.*|gradle-home|cctools|313|421|BSI-Legacy|vot2g-piezo|publish)$'
# may_remove <path> [outside-ok]: 0 when cleanup may delete it: never /, the home folder, anything holding
# the home folder or the clone, or the clone itself; inside the clone anything else; outside it only with
# outside-ok (the record says setup made it) and a basename setup uses.
may_remove() {
    local p; p="$(real_path "$1")" || return 1
    case "$p" in /|"$HOME_R"|"$REPO"|"$GITDIR"|"$GITDIR"/*) return 1 ;; esac
    [[ $HOME_R == "$p"/* || $REPO == "$p"/* ]] && return 1
    [[ $p == "$REPO"/* ]] && return 0
    [[ ${2:-} == outside-ok ]] && [[ $(basename "$p") =~ $OUTSIDE_NAMES_RE ]] && return 0
    return 1
}
remove_path() { # <path> [outside-ok]
    may_remove "$@" || { warn "cleanup will not remove $1 (it is outside the clone, or holds your home folder or the clone)"; return 1; }
    run rm -rf "$1"
}
tracked() { [[ -n "$(git -C "$REPO" ls-files -- "$1" 2>/dev/null | head -1)" ]]; }

say "VOT2G cleanup$([[ $SETUP_DRY_RUN == 1 ]] && echo ', dry run: nothing will be changed'), for the clone at $REPO."
say "Answer each question by typing yes or no, then pressing Return."

# ---------------------------------------------------------------- the record
HAVE_BASE=0; LATE=0; BASE_PM=""; BASE_HB=""
if [[ -s $BASE ]]; then
    HAVE_BASE=1
    BASE_PM="$(sed -n 's/^pm //p' "$BASE" | head -1)"; BASE_HB="$(sed -n 's/^homebrew //p' "$BASE" | head -1)"
    [[ $(sed -n 's/^late //p' "$BASE" | head -1) == yes ]] && LATE=1
fi
rec_lines() { # <kind>: the fields after date and kind, tab-separated, of every such line in the record
    [[ -f $LOG ]] && awk -F'\t' -v k="$1" '$2 == k {s = $3; for (i = 4; i <= NF; i++) s = s "\t" $i; print s}' "$LOG"
}
in_base() { [[ $HAVE_BASE == 1 ]] && grep -qx "pkg $1 .*" "$BASE" 2>/dev/null; }
base_version() { sed -n "s/^pkg $1 //p" "$BASE" 2>/dev/null | head -1; }

# ---------------------------------------------------------------- project files
say "Looking at what VOT2G put in the clone."
RECORDED_PATHS="$(rec_lines path)"
recorded_path() { grep -qxF -- "$1" <<< "$RECORDED_PATHS"; }
WT_REMOVE=(); WT_KEEP_MSG=(); WT_KEPT=(); WTS=()
# (read into a list first: the questions below read the answers from standard input)
while IFS= read -r wt; do [[ -n $wt ]] && WTS+=("$wt"); done < <(git -C "$REPO" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
for wt in ${WTS[@]+"${WTS[@]}"}; do
    wtr="$(real_dir "$wt")" || wtr="$wt"
    [[ $wtr == "$REPO" ]] && continue
    if [[ $wtr != "$REPO"/* ]] && ! recorded_path "$wt" && ! recorded_path "$wtr"; then
        WT_KEEP_MSG+=("The worktree $wt is outside the clone and setup did not make it, so cleanup leaves it.")
        continue
    fi
    if [[ -d $wtr ]]; then
        own="$(git -C "$wtr" status --porcelain --untracked-files=no 2>/dev/null | cut -c4- | grep -v '^stage/' | head -5)"
        if [[ -n $own ]]; then
            say "The worktree $wt has changes of your own to files git tracks (for example $(head -1 <<< "$own")), which removing it would lose."
            if ! ask_yn "Remove the worktree $wt anyway?" no; then WT_KEEP_MSG+=("The worktree $wt is kept, with your changes."); WT_KEPT+=("$wtr"); continue; fi
        fi
    fi
    WT_REMOVE+=("$wt")
done
DIRS=()   # whole folders inside the clone (or recorded outside it) that are removed
for d in Legacy-iOS-Kit .venv-vot2g .venv-armv6 build vot tmp_rootfs; do
    [[ -e $REPO/$d ]] && ! tracked "$d" && DIRS+=("$REPO/$d")
done
# worktrees/ itself goes once the worktrees in it are removed, unless a worktree you keep is in it.
OUTSIDE=()   # folders setup made outside the clone, from the record
while IFS= read -r p; do
    [[ -n $p && -e $p ]] || continue
    pr="$(real_path "$p")" || continue
    [[ $pr == "$REPO"/* || $pr == "$REPO" ]] && continue
    skip=0; for w in ${WT_REMOVE[@]+"${WT_REMOVE[@]}"}; do [[ $p == "$w" || $p == "$w"/* ]] && skip=1; done
    (( skip )) && continue
    if may_remove "$p" outside-ok; then OUTSIDE+=("$p"); else WT_KEEP_MSG+=("The record names $p, but it is not a folder cleanup removes outside the clone, so it is left alone."); fi
done <<< "$RECORDED_PATHS"
IPSWS=()
if [[ -d $REPO/firmware ]]; then
    while IFS= read -r f; do [[ -n $f ]] && IPSWS+=("$f"); done < <(find "$REPO/firmware" -maxdepth 1 -type f \( -name '*.ipsw' -o -name '*.ipsw.part' -o -name '*.part' \) | LC_ALL=C sort)
fi
for m in ${WT_KEEP_MSG[@]+"${WT_KEEP_MSG[@]}"}; do say "$m"; done
PROJECT_N=$(( ${#WT_REMOVE[@]} + ${#DIRS[@]} + ${#OUTSIDE[@]} + ${#IPSWS[@]} ))
[[ -d $REPO/worktrees && ${#WT_KEPT[@]} == 0 ]] && ! tracked worktrees && PROJECT_N=$((PROJECT_N + 1))
if (( PROJECT_N )); then
    say "These project files will be removed:"
    for w in ${WT_REMOVE[@]+"${WT_REMOVE[@]}"}; do note "the worktree $w, with its build, tools, venvs and extracted firmware"; done
    [[ -d $REPO/worktrees && ${#WT_KEPT[@]} == 0 ]] && ! tracked worktrees && note "$REPO/worktrees"
    for d in ${DIRS[@]+"${DIRS[@]}"}; do note "$d"; done
    for d in ${OUTSIDE[@]+"${OUTSIDE[@]}"}; do note "$d (outside the clone; setup made it)"; done
    (( ${#IPSWS[@]} )) && note "${#IPSWS[@]} firmware files in $REPO/firmware: $(for f in "${IPSWS[@]}"; do printf '%s; ' "$(basename "$f")"; done | sed 's/; $//')"
else
    say "There are no project files to remove: no worktrees, Legacy iOS Kit, firmware or tools in the clone."
fi

# ---------------------------------------------------------------- system packages
find_brew() {
    BREW=""
    if have brew; then BREW="$(command -v brew)"; return 0; fi
    local b
    for b in ${VOT2G_BREW_PATHS-/opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew $HOME/.linuxbrew/bin/brew}; do
        [[ -x $b ]] && { BREW="$b"; return 0; }
    done
    return 1
}
OS="$(uname -s)"
PM=""
if [[ -n $BASE_PM && $BASE_PM != none ]]; then PM="$BASE_PM"
elif [[ $OS == Linux ]]; then for p in apt-get dnf pacman zypper; do have "$p" && { PM="$p"; break; }; done; fi
[[ -n $PM ]] || PM=brew
[[ $PM == brew ]] && { find_brew || PM=""; }
SUDO=""; [[ $OS == Linux && $(id -u) != 0 ]] && have sudo && SUDO=sudo

now_list() { # the packages installed now: "name version" per line
    case "$PM" in
        brew) "$BREW" list --formula --versions 2>/dev/null | awk 'NF >= 2 {print $1, $NF}' ;;
        apt-get) dpkg-query -W -f='${db:Status-Abbrev} ${Package} ${Version}\n' 2>/dev/null | awk '$1 == "ii" && NF >= 3 {print $2, $3}' ;;
        dnf|zypper) rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE}\n' 2>/dev/null ;;
        pacman) pacman -Q 2>/dev/null ;;
    esac | LC_ALL=C sort -u
}
# What deps.sh installs with each package manager (keep in step with scripts/vot2g/deps.sh on the build
# branches; setup/test_cleanup.sh compares them), and on Linux what Legacy iOS Kit's restore.sh installs.
deps_pkgs() {
    case "$PM" in
        brew) echo "git curl python@3.12 llvm openjdk@21"; [[ $OS == Linux ]] && echo "cmake make" ;;
        apt-get) echo "git curl ca-certificates python3 python3-venv python3-pip gzip tar unzip clang llvm build-essential cmake uuid-dev libssl-dev zlib1g-dev file xz-utils openjdk-21-jdk-headless" ;;
        dnf) echo "git curl python3 python3-pip gzip tar unzip clang llvm gcc-c++ make cmake libuuid-devel openssl-devel zlib-devel file xz java-21-openjdk-devel" ;;
        pacman) echo "git curl python python-pip gzip tar unzip clang llvm base-devel cmake util-linux-libs openssl zlib file xz jdk21-openjdk" ;;
        zypper) echo "git curl python3 python3-pip gzip tar unzip clang llvm gcc-c++ make cmake libuuid-devel libopenssl-devel zlib-devel file xz java-21-openjdk-devel" ;;
    esac
}
lik_pkgs() {
    case "$PM" in
        apt-get) echo "aria2 ca-certificates curl git libssl3 libzstd1 openssh-client patch python3 sshfs unzip usbmuxd usbutils xxd zenity zip zlib1g" ;;
        dnf) echo "aria2 ca-certificates git libimobiledevice libzstd openssl patch python3 sshfs systemd udev usbmuxd vim-common zenity zip" ;;
        pacman) echo "aria2 base-devel ca-certificates ca-certificates-mozilla curl git libimobiledevice openssh python sshfs udev unzip usbmuxd usbutils vim zenity zip zstd" ;;
        zypper) echo "aria2 ca-certificates curl git libimobiledevice-1_0-6 libzstd1 openssl-3 patch python3 sshfs usbmuxd unzip vim zenity zip" ;;
    esac
}
dependents_of() { # <name>: the installed packages that need it, one per line
    case "$PM" in
        brew) "$BREW" uses --installed "$1" 2>/dev/null ;;
        apt-get) apt-cache rdepends --installed --no-recommends --no-suggests --no-enhances "$1" 2>/dev/null \
                     | sed -n '/^Reverse Depends:/,$p' | sed '1d; s/^[ |]*//' | grep . | grep -vx "$1" ;;
        dnf|zypper) rpm -q --whatrequires "$1" --qf '%{NAME}\n' 2>/dev/null | grep -v '^no package requires' | grep -vx "$1" ;;
        pacman) pacman -Qi "$1" 2>/dev/null | sed -n 's/^Required By *: *//p' | tr ' ' '\n' | grep . | grep -vx None ;;
    esac | LC_ALL=C sort -u
}

ASKED_SYSTEM=0
REMOVE_PKGS=(); REMOVE_HOMEBREW=0; REMOVE_FILES=()
if [[ -z $PM ]]; then
    say "No package manager is here any more, so there are no system packages to look at."
else
    NOW="$(now_list)"
    now_has() { awk -v n="$1" '$1 == n {f = 1} END {exit !f}' <<< "$NOW"; }
    now_version() { awk -v n="$1" '$1 == n {print $2; exit}' <<< "$NOW"; }
    REC_PKG=" $(rec_lines pkg | awk -F'\t' -v p="$PM" '$1 == p {print $2}' | tr '\n' ' ')"
    REC_DEP=" $(rec_lines dep | awk -F'\t' -v p="$PM" '$1 == p {print $2}' | tr '\n' ' ')"
    DEPS=" $(deps_pkgs | tr '\n' ' ') "; LIK=" $(lik_pkgs) "
    # Pre-installed packages that changed version since (deps.sh records every such change).
    UPGRADED=()
    while IFS=$'\t' read -r pm name old new; do
        [[ -n $name && $pm == "$PM" ]] || continue
        if (( ! HAVE_BASE )) || in_base "$name"; then UPGRADED+=("$name $old -> $new"); fi
    done < <(rec_lines upgraded)
    # The candidates: name, default, why. A name is a candidate only when it is installed now and, with
    # a baseline, not in it (or the baseline came late and VOT2G uses it).
    CANDS=(); CDEF=(); CWHY=()
    seen=" "
    for name in $REC_PKG $REC_DEP $DEPS $LIK; do
        [[ $seen == *" $name "* ]] && continue; seen+="$name "
        now_has "$name" || continue
        def=no; why=""
        if (( HAVE_BASE )); then
            if in_base "$name"; then
                (( LATE )) || continue
                [[ $DEPS == *" $name "* || $LIK == *" $name "* ]] || continue
                why="it was already installed when VOT2G started keeping its record, so cleanup cannot tell whether VOT2G installed it"
            elif [[ $REC_PKG == *" $name "* ]]; then def=yes; why="deps.sh installed it"
            elif [[ $REC_DEP == *" $name "* ]]; then why="it was installed as a dependency of what deps.sh installed"
            elif [[ $LIK == *" $name "* && $DEPS != *" $name "* ]]; then why="it was not installed before VOT2G, and Legacy iOS Kit installs it on its first run, but the record does not show who installed it"
            else why="it was not installed before VOT2G, but the record does not show that deps.sh installed it"; fi
        else
            [[ $DEPS == *" $name "* || $REC_PKG == *" $name "* ]] || continue
            if [[ $REC_PKG == *" $name "* ]]; then def=yes; why="deps.sh installed it"
            else why="VOT2G uses it, and without a baseline cleanup cannot tell whether it was installed before"; fi
        fi
        CANDS+=("$name"); CDEF+=("$def"); CWHY+=("$why")
    done

    say ""
    say "Looking at the system packages ($PM)."
    if (( ! HAVE_BASE )); then
        say "This computer has no record of what was installed before setup first ran (it was set up before VOT2G kept one), so each package VOT2G uses is asked about, and the answer is no unless you say yes."
    elif (( LATE )); then
        say "VOT2G had already installed things here before it started keeping its record, so the packages it uses that were there then are asked about too, default no."
    fi
    if (( ${#UPGRADED[@]} )); then
        say "These were already installed before setup and have been upgraded since; cleanup leaves them as they are, because Homebrew and the other package managers cannot reliably go back to an older version: $(printf '%s; ' "${UPGRADED[@]}" | sed 's/; $//')."
    fi

    # Homebrew itself, first: when it goes, every Homebrew package goes with it.
    if [[ $PM == brew ]] && { [[ $HAVE_BASE == 1 && $BASE_HB == absent ]] || [[ -n "$(rec_lines homebrew)" ]]; }; then
        ASKED_SYSTEM=1
        allf="$("$BREW" list --formula 2>/dev/null | paste -sd' ' -)"; allc="$("$BREW" list --cask 2>/dev/null | paste -sd' ' -)"
        nf=$(wc -w <<< "$allf" | tr -d ' '); nc=$(wc -w <<< "$allc" | tr -d ' ')
        say "Homebrew itself was not installed before VOT2G; deps.sh installed it at $("$BREW" --prefix 2>/dev/null)."
        say "Removing Homebrew also removes everything installed with it, which is now $nf formulae${allf:+ ($allf)} and $nc casks${allc:+ ($allc)}."
        if ask_yn "Remove Homebrew itself, with everything listed above?" no; then REMOVE_HOMEBREW=1; fi
    fi

    if (( ! REMOVE_HOMEBREW )); then
        # A candidate that a package outside the candidates needs is not offered.
        OFFER=(); ODEF=(); OWHY=()
        for i in ${CANDS[@]+"${!CANDS[@]}"}; do
            need=""
            while IFS= read -r d; do
                [[ -n $d ]] || continue
                case " ${CANDS[*]} " in *" $d "*) ;; *) need+="${need:+, }$d" ;; esac
            done < <(dependents_of "${CANDS[$i]}")
            if [[ -n $need ]]; then
                ASKED_SYSTEM=1
                say "${CANDS[$i]} stays: $need, which cleanup is not removing, needs it."
            else OFFER+=("${CANDS[$i]}"); ODEF+=("${CDEF[$i]}"); OWHY+=("${CWHY[$i]}"); fi
        done
        if (( ${#OFFER[@]} == 0 && ${#CANDS[@]} == 0 )) && (( HAVE_BASE && ! LATE )) && [[ $ASKED_SYSTEM == 0 ]]; then
            allthere=1; for n in $DEPS; do in_base "$n" || allthere=0; done
            if (( allthere )); then say "Every system package VOT2G uses was already installed before setup ran, so cleanup leaves them all."
            else say "Setup installed no system package that is still here, so cleanup leaves them all."; fi
        fi
        YES=()
        for i in ${OFFER[@]+"${!OFFER[@]}"}; do
            ASKED_SYSTEM=1
            v="$(now_version "${OFFER[$i]}")"
            if ask_yn "Remove ${OFFER[$i]} ${v}? (${OWHY[$i]}.)" "${ODEF[$i]}"; then YES+=("${OFFER[$i]}"); fi
        done
        # Keep only what nothing outside the chosen ones needs (a no for one may keep another needed).
        changed=1
        while (( changed && ${#YES[@]} )); do
            changed=0; KEEP=()
            for n in "${YES[@]}"; do
                need=""
                while IFS= read -r d; do
                    [[ -n $d ]] || continue
                    case " ${YES[*]} " in *" $d "*) ;; *) need+="${need:+, }$d" ;; esac
                done < <(dependents_of "$n")
                if [[ -n $need ]]; then say "$n stays after all: $need, which you are keeping, needs it."; changed=1; else KEEP+=("$n"); fi
            done
            YES=(${KEEP[@]+"${KEEP[@]}"})
        done
        REMOVE_PKGS=(${YES[@]+"${YES[@]}"})
    fi
fi
# Legacy iOS Kit's udev rule (Linux), when the baseline says it was not there.
if (( HAVE_BASE )); then
    FILES=()
    while read -r f state; do [[ -n $f && $state == absent && -e $f ]] && FILES+=("$f"); done < <(sed -n 's/^file //p' "$BASE")
    for f in ${FILES[@]+"${FILES[@]}"}; do
        ASKED_SYSTEM=1
        if ask_yn "Remove $f, the udev rule Legacy iOS Kit added on its first run (it was not there before VOT2G)?" no; then REMOVE_FILES+=("$f"); fi
    done
fi

# ---------------------------------------------------------------- read back, then do it
SUM=""
(( PROJECT_N )) && SUM+="the project files listed above"
(( REMOVE_HOMEBREW )) && SUM+="${SUM:+, }Homebrew with everything in it"
(( ${#REMOVE_PKGS[@]} )) && SUM+="${SUM:+, }the packages ${REMOVE_PKGS[*]}"
(( ${#REMOVE_FILES[@]} )) && SUM+="${SUM:+, }${REMOVE_FILES[*]}"
if [[ -z $SUM ]]; then
    say "There is nothing to remove."
else
    if ! ask_yn "Cleanup will remove $SUM. Continue?" yes; then say "Stopped. Nothing was changed."; exit 0; fi
    fails=0
    for w in ${WT_REMOVE[@]+"${WT_REMOVE[@]}"}; do
        if [[ -d $w ]]; then
            run git -C "$REPO" worktree remove --force "$w" || { warn "git could not remove the worktree $w"; fails=$((fails + 1)); }
        else
            note "The worktree $w is already gone; git forgets it."
        fi
    done
    run git -C "$REPO" worktree prune
    for f in ${IPSWS[@]+"${IPSWS[@]}"}; do remove_path "$f" || fails=$((fails + 1)); done
    if [[ -d $REPO/firmware && $SETUP_DRY_RUN != 1 ]]; then
        rmdir "$REPO/firmware" 2>/dev/null || note "$REPO/firmware still has files cleanup did not put there, so it is kept."
    fi
    for d in ${DIRS[@]+"${DIRS[@]}"}; do [[ -e $d ]] && { remove_path "$d" || fails=$((fails + 1)); }; done
    if [[ -d $REPO/worktrees ]] && ! tracked worktrees; then
        if (( ${#WT_KEPT[@]} )); then note "$REPO/worktrees is kept, since a worktree you keep is in it."
        else remove_path "$REPO/worktrees" || fails=$((fails + 1)); fi
    fi
    for d in ${OUTSIDE[@]+"${OUTSIDE[@]}"}; do [[ -e $d ]] && { remove_path "$d" outside-ok || fails=$((fails + 1)); }; done
    if (( REMOVE_HOMEBREW )); then
        say "Removing Homebrew with its own uninstall script."
        if [[ $SETUP_DRY_RUN == 1 ]]; then
            note '[dry-run] NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/uninstall.sh)"'
        else
            NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/uninstall.sh)" \
                || { warn "Homebrew's uninstall script failed"; fails=$((fails + 1)); }
        fi
    fi
    if (( ${#REMOVE_PKGS[@]} )); then
        case "$PM" in
            brew) run "$BREW" uninstall --formula "${REMOVE_PKGS[@]}" ;;
            apt-get) run $SUDO apt-get remove -y "${REMOVE_PKGS[@]}" ;;
            dnf) run $SUDO dnf remove -y "${REMOVE_PKGS[@]}" ;;
            pacman) run $SUDO pacman -R --noconfirm "${REMOVE_PKGS[@]}" ;;
            zypper) run $SUDO zypper --non-interactive remove "${REMOVE_PKGS[@]}" ;;
        esac
        if [[ $? == 0 ]]; then
            if [[ $SETUP_DRY_RUN != 1 ]] && mkdir -p "$REC" 2>/dev/null; then
                for n in "${REMOVE_PKGS[@]}"; do printf '%s\tremoved\t%s\t%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$PM" "$n" >> "$LOG"; done
            fi
        else
            warn "$PM could not remove ${REMOVE_PKGS[*]}"; fails=$((fails + 1))
        fi
    fi
    for f in ${REMOVE_FILES[@]+"${REMOVE_FILES[@]}"}; do run $SUDO rm -f "$f" || fails=$((fails + 1)); done
    if (( fails )); then say "Cleanup is done, but $fails things could not be removed (see the warnings above)."
    elif [[ $SETUP_DRY_RUN == 1 ]]; then say "That is everything cleanup would do; this dry run changed nothing."
    else say "Cleanup is done."; fi
fi

# ---------------------------------------------------------------- --all: the clone itself, last
if (( ALL )); then
    if ask_yn "Also delete this VOT2G clone, $REPO, with everything in it, including the record of what was installed? This cannot be undone." no; then
        [[ -f $REPO/setup.sh && -e $REPO/.git ]] || die "$REPO does not look like the VOT2G clone (no setup.sh or .git), so it is not deleted."
        case "$REPO" in /|"$HOME_R") die "the clone is at $REPO, which is / or your home folder, so it is not deleted." ;; esac
        cd / || exit 1
        run rm -rf "$REPO" && say "The clone at $REPO is deleted."
    else
        say "The clone at $REPO stays."
    fi
fi
