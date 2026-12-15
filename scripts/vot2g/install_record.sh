# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# What VOT2G installed on this computer, for the main branch's cleanup.sh. Sourced by
# scripts/vot2g/deps.sh (after lib.sh), not run. Written for bash 3.2 (macOS's own bash).
#
# Two plain text files, in one folder that the clone and every worktree of it share: vot2g/ in the
# clone's git folder (.git/vot2g; never committed, and still there after a worktree is removed), or
# build/vot2g-install in a copy that is not a git checkout. VOT2G_RECORD_DIR overrides it.
#
#   baseline.txt   written ONCE, the first time deps.sh runs on this clone, before it installs
#                  anything, and never again (a later run would see what the first one installed as
#                  already there). Header lines, then one line per installed package:
#                      format 1
#                      taken 2026-12-15 09:30:00
#                      pm brew|apt-get|dnf|pacman|zypper|none     the package manager deps.sh uses
#                      homebrew present|absent
#                      late no|yes        yes: VOT2G had already run on this clone before the
#                                         baseline existed, so what it installed then is in the list
#                      file <path> present|absent                 (Linux) Legacy iOS Kit's udev rule
#                      pkg <name> <version>                       every installed package (brew formula)
#                      cask <name> <version>                      (Homebrew) every installed cask
#   installed.txt  appended to, never rewritten: one line per event, tab-separated, date first:
#                      <date> homebrew <prefix>                   deps.sh installed Homebrew itself
#                      <date> pkg <pm> <name> <version>           newly installed, because deps.sh asked for it
#                      <date> dep <pm> <name> <version>           newly installed as a dependency of one of those
#                      <date> upgraded <pm> <name> <old> <new>    already there, and its version changed
#                      <date> present <pm> <name> <version>       already there and left as it was (once per package)
#                      <date> path <absolute path>                a folder or file VOT2G made (venv, tools, clone)
#                      <date> removed <pm> <name>                 cleanup.sh removed it
#
# Upgrades: deps.sh installs only the packages that are missing, and upgrades one that is already
# there only when its version is below what VOT2G needs (ir_min_version); it never upgrades
# everything. A version a package manager changes anyway (Homebrew upgrading an outdated dependency
# of something new, say) is recorded as "upgraded" too, with both versions.

ir_dir() {
    if [[ -n ${VOT2G_RECORD_DIR:-} ]]; then echo "$VOT2G_RECORD_DIR"; return 0; fi
    local g
    g="$(git -C "$VOT2G_REPO" rev-parse --git-common-dir 2>/dev/null)" || g=""
    if [[ -n $g ]]; then
        [[ $g == /* ]] || g="$VOT2G_REPO/$g"
        echo "$(cd "$g" && pwd -P)/vot2g"
    else
        echo "$VOT2G_REPO/build/vot2g-install"
    fi
}

# ir_list <pm>: "pkg <name> <version>" (and for Homebrew "cask <name> <version>") for every installed
# package, sorted. Read-only.
ir_list() {
    case "$1" in
        brew)
            brew list --formula --versions 2>/dev/null | awk 'NF >= 2 {print "pkg", $1, $NF}'
            brew list --cask --versions 2>/dev/null | awk 'NF >= 2 {print "cask", $1, $NF}' ;;
        apt-get) dpkg-query -W -f='${db:Status-Abbrev} ${Package} ${Version}\n' 2>/dev/null | awk '$1 == "ii" && NF >= 3 {print "pkg", $2, $3}' ;;
        dnf|zypper) rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE}\n' 2>/dev/null | awk 'NF >= 2 {print "pkg", $1, $2}' ;;
        pacman) pacman -Q 2>/dev/null | awk 'NF >= 2 {print "pkg", $1, $2}' ;;
    esac | LC_ALL=C sort -u
}

# ir_version <list> <name>: that package's version in an ir_list output, or nothing.
ir_version() { awk -v n="$2" '$1 == "pkg" && $2 == n {print $3; exit}' <<< "$1"; }

# ir_min_version <pm> <name>: the lowest version VOT2G works with, or nothing when any version does.
# Python must be 3.8 or newer (every script checks it). The other packages carry their version in
# their name (python@3.12, openjdk@21, openjdk-21-jdk-headless, ...) or have no known minimum.
ir_min_version() {
    case "$2" in
        python3|python) echo 3.8 ;;
    esac
}

# ir_version_lt <a> <b>: true when version a is lower than b. Compares the leading dotted numbers
# (an epoch "N:" and anything after the numbers, such as "-1ubuntu1" or "_1", are ignored).
ir_version_lt() {
    local a="${1#*:}" b="${2#*:}" i x y
    [[ $1 == *:* ]] || a="$1"
    [[ $2 == *:* ]] || b="$2"
    a="$(sed -E 's/^([0-9]+(\.[0-9]+)*).*/\1/' <<< "$a")"; b="$(sed -E 's/^([0-9]+(\.[0-9]+)*).*/\1/' <<< "$b")"
    [[ $a =~ ^[0-9] ]] || return 1   # not a version we can read: never call it too old
    local IFS=.
    # shellcheck disable=SC2206
    local pa=($a) pb=($b)
    for ((i = 0; i < ${#pa[@]} || i < ${#pb[@]}; i++)); do
        x="${pa[i]:-0}"; y="${pb[i]:-0}"
        (( 10#$x < 10#$y )) && return 0
        (( 10#$x > 10#$y )) && return 1
    done
    return 1
}

# ir_record <kind> <fields...>: one line in installed.txt (not under --dry-run).
ir_record() {
    [[ ${VOT2G_DRY_RUN:-0} == 1 ]] && return 0
    local d; d="$(ir_dir)"
    mkdir -p "$d" 2>/dev/null || { warn "could not write the install record in $d"; return 0; }
    { printf '%s' "$(date '+%Y-%m-%d %H:%M:%S')"; printf '\t%s' "$@"; printf '\n'; } >> "$d/installed.txt"
}
# ir_record_once <kind> <fields...>: the same, unless a line with this kind and the first two fields
# after it is already there (for "present" and "path", which every run would otherwise repeat).
ir_record_once() {
    local f; f="$(ir_dir)/installed.txt"
    if [[ -f $f ]] && awk -F'\t' -v k="$1" -v a="${2:-}" -v b="${3:-}" '$2 == k && $3 == a && ($4 == b || b == "") {found = 1} END {exit !found}' "$f"; then
        return 0
    fi
    ir_record "$@"
}
# ir_installed_by_us <pm> <name>: true when the record says an earlier run installed it (pkg or dep).
ir_installed_by_us() {
    local f; f="$(ir_dir)/installed.txt"
    [[ -f $f ]] && awk -F'\t' -v a="$1" -v b="$2" '($2 == "pkg" || $2 == "dep") && $3 == a && $4 == b {found = 1} END {exit !found}' "$f"
}
# ir_record_path <path>: a folder or file VOT2G made, once.
ir_record_path() { ir_record_once path "$1"; }

# ir_baseline <pm> <homebrew present|absent>: writes baseline.txt if there is none yet. Quiet: one line.
ir_baseline() {
    local pm="$1" hb="$2" d f late=no w udev
    d="$(ir_dir)"; f="$d/baseline.txt"
    [[ -s $f ]] && return 0
    if [[ ${VOT2G_DRY_RUN:-0} == 1 ]]; then
        info "[dry-run] would save the list of packages already installed, for cleanup.sh, to $f"
        return 0
    fi
    # VOT2G ran on this clone before the baseline existed when any of its worktrees (or the clone
    # itself) already has what deps.sh or a bootstrap makes.
    while IFS= read -r w; do
        [[ -n $w ]] || continue
        [[ -f $w/build/vot2g-env.sh || -d $w/.venv-vot2g || -d $w/.venv-armv6 ]] && late=yes
    done < <({ echo "$VOT2G_REPO"; git -C "$VOT2G_REPO" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p'; })
    mkdir -p "$d" 2>/dev/null || { warn "could not write $f, so cleanup.sh will not know what was installed before"; return 0; }
    {
        echo "# The packages that were installed before VOT2G installed anything (scripts/vot2g/install_record.sh)."
        echo "# Written once and never changed; cleanup.sh removes only packages that are not in it."
        echo "format 1"
        echo "taken $(date '+%Y-%m-%d %H:%M:%S')"
        echo "pm $pm"
        echo "homebrew $hb"
        echo "late $late"
        if [[ ${VOT2G_OS:-} == linux ]]; then
            udev=/etc/udev/rules.d/99-libirecovery.rules
            if [[ -e $udev ]]; then echo "file $udev present"; else echo "file $udev absent"; fi
        fi
        [[ $pm == none ]] || ir_list "$pm"
    } > "$f.tmp" && mv -f "$f.tmp" "$f" || { warn "could not write $f"; return 0; }
    info "saved the list of packages that were already installed, for cleanup.sh: $f"
}

# ir_after_install <pm> <before list> <asked-for names...>: compares the packages now with the list
# taken before installing, records what is new (pkg for the ones asked for, dep for the rest), what
# changed version (upgraded) and what was already there unchanged (present), and sets IR_NEW, IR_DEPS,
# IR_UPGRADED ("name old -> new", ...) and IR_PRESENT for the summary.
ir_after_install() {
    local pm="$1" before="$2" after kind name ver old n asked=" "
    shift 2
    for n in "$@"; do asked+="$n "; done
    IR_NEW=(); IR_DEPS=(); IR_UPGRADED=(); IR_PRESENT=()
    after="$(ir_list "$pm")"
    while read -r kind name ver; do
        [[ $kind == pkg && -n $name ]] || continue
        old="$(ir_version "$before" "$name")"
        if [[ -z $old ]]; then
            if [[ $asked == *" $name "* ]]; then IR_NEW+=("$name"); ir_record pkg "$pm" "$name" "$ver"
            else IR_DEPS+=("$name"); ir_record dep "$pm" "$name" "$ver"; fi
        elif [[ $old != "$ver" ]]; then
            IR_UPGRADED+=("$name $old -> $ver"); ir_record upgraded "$pm" "$name" "$old" "$ver"
        elif [[ $asked == *" $name "* ]]; then
            # Already there: flagged as pre-installed once, unless an earlier run installed it.
            IR_PRESENT+=("$name"); ir_installed_by_us "$pm" "$name" || ir_record_once present "$pm" "$name" "$ver"
        fi
    done <<< "$after"
}
