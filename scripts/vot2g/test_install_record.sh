#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests of what scripts/vot2g/deps.sh writes down for the main branch's cleanup.sh
# (scripts/vot2g/install_record.sh): the baseline of packages already installed, written once; the
# install record; installing only what is missing and upgrading only what is too old; unicorn by
# default. Nothing on this computer is installed, upgraded or read: deps.sh runs in a throw-away copy
# with a fake HOME, and brew, apt-get, dpkg-query, sudo, curl, python3, uname and xcode-select are
# stubs on PATH that keep their "installed packages" in a folder and log how they were called.
#
#   scripts/vot2g/test_install_record.sh [-v]
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-record-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "${T:?}"' EXIT
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
chk() { local d="$1"; shift; if "$@"; then pass "$d"; else fail "$d"; fi; }
REAL_PATH="/usr/bin:/bin:/usr/sbin:/sbin"
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 NO_COLOR=1
mkdir -p "$HOME"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid

# ------------------------------------------------------------------ the stubs
# STUB_STATE/formulae, casks, dpkg: "name version" per installed package; available: the version an
# install or upgrade gives; deps_<name>: what installing it brings along. STUB_LOG: every call.
B="$T/bin"; mkdir -p "$B"
cat > "$B/brew" <<'EOF'
#!/bin/bash
echo "brew $*" >> "$STUB_LOG"
S="$STUB_STATE"; touch "$S/formulae" "$S/casks"
avail() { local v; v="$(awk -v n="$1" '$1 == n {print $2}' "$S/available" 2>/dev/null)"; echo "${v:-1.0}"; }
add() { grep -q "^$1 " "$S/formulae" || echo "$1 $(avail "$1")" >> "$S/formulae"; }
case "$1" in
    list) if [[ " $* " == *" --cask "* ]]; then cat "$S/casks"; else cat "$S/formulae"; fi ;;
    install) shift; for f in "$@"; do [[ $f == -* ]] && continue; add "$f"; for d in $(cat "$S/deps_$f" 2>/dev/null); do add "$d"; done; done ;;
    upgrade) shift; for f in "$@"; do awk -v n="$f" -v v="$(avail "$f")" '$1 == n {$2 = v} {print}' "$S/formulae" > "$S/f.tmp" && mv "$S/f.tmp" "$S/formulae"; done ;;
    --prefix) if [[ -n ${2:-} ]]; then echo "$STUB_PREFIX/opt/$2"; else echo "$STUB_PREFIX"; fi ;;
    shellenv) echo "export PATH=\"$(cd "$(dirname "$0")" && pwd):\$PATH\"" ;;
esac
exit 0
EOF
cat > "$B/apt-get" <<'EOF'
#!/bin/bash
echo "apt-get $*" >> "$STUB_LOG"
S="$STUB_STATE"; touch "$S/dpkg"
avail() { local v; v="$(awk -v n="$1" '$1 == n {print $2}' "$S/available" 2>/dev/null)"; echo "${v:-1.0}"; }
up=0; [[ " $* " == *" --only-upgrade "* ]] && up=1
case " $* " in *" install "*)
    for p in "$@"; do
        case "$p" in -*|install) continue ;; esac
        if (( up )); then awk -v n="$p" -v v="$(avail "$p")" '$1 == n {$2 = v} {print}' "$S/dpkg" > "$S/d.tmp" && mv "$S/d.tmp" "$S/dpkg"
        else grep -q "^$p " "$S/dpkg" || echo "$p $(avail "$p")" >> "$S/dpkg"; fi
    done ;;
esac
exit 0
EOF
cat > "$B/dpkg-query" <<'EOF'
#!/bin/bash
awk '{printf "ii  %s %s\n", $1, $2}' "$STUB_STATE/dpkg" 2>/dev/null
EOF
printf '#!/bin/bash\necho "sudo $*" >> "$STUB_LOG"\nexec "$@"\n' > "$B/sudo"
printf '#!/bin/bash\ncase "$1" in -s) echo "${STUB_OS:-Darwin}" ;; -m) echo arm64 ;; -r) echo 1.0 ;; *) echo "${STUB_OS:-Darwin}" ;; esac\n' > "$B/uname"
printf '#!/bin/bash\necho /Library/Developer/CommandLineTools\n' > "$B/xcode-select"
printf '#!/bin/bash\necho "llvm-objdump stub"\n' > "$B/llvm-objdump"
# The Homebrew installer: curl hands over a script that puts brew where VOT2G_BREW_PATHS looks.
cat > "$B/curl" <<'EOF'
#!/bin/bash
echo "curl $*" >> "$STUB_LOG"
printf 'mkdir -p "%s" && cp "%s" "%s/brew" && echo "HOMEBREW INSTALLED" >> "%s"\n' "$STUB_HB" "$STUB_BREW" "$STUB_HB" "$STUB_LOG"
EOF
# python3: the version check passes; -m venv makes a venv whose python logs pip.
cat > "$B/python3" <<'EOF'
#!/bin/bash
echo "python3 $*" >> "$STUB_LOG"
if [[ " $* " == *" -m venv "* ]]; then
    d="${!#}"; mkdir -p "$d/bin"
    printf '#!/bin/bash\necho "venv-python $*" >> "$STUB_LOG"\n' > "$d/bin/python"; chmod +x "$d/bin/python"
fi
exit 0
EOF
chmod +x "$B"/*

# A throw-away VOT2G clone with this branch's deps.sh, lib.sh and install_record.sh (and a build_cctools.sh
# stand-in for Linux), and its own stub state.
new_repo() { # <name> -> R, and fresh STUB_STATE / STUB_LOG / STUB_PREFIX for it
    R="$T/$1"; mkdir -p "$R/scripts/vot2g"
    cp "$HERE/deps.sh" "$HERE/lib.sh" "$HERE/install_record.sh" "$R/scripts/vot2g/"
    printf '#!/bin/bash\necho "build_cctools stand-in" >> "$STUB_LOG"\n' > "$R/scripts/vot2g/build_cctools.sh"
    git init -q "$R" && git -C "$R" add -A && git -C "$R" commit -qm repo
    export STUB_STATE="$T/$1.state" STUB_LOG="$T/$1.log" STUB_PREFIX="$T/$1.prefix"
    mkdir -p "$STUB_STATE" "$STUB_PREFIX/opt/python@3.12/bin" "$STUB_PREFIX/opt/llvm/bin"; : > "$STUB_LOG"
    cp "$B/python3" "$STUB_PREFIX/opt/python@3.12/bin/python3.12"; cp "$B/llvm-objdump" "$STUB_PREFIX/opt/llvm/bin/llvm-objdump"
    REC="$R/.git/vot2g"
}
deps() { # <args...>: deps.sh in R with the stubs only (no real brew anywhere on PATH or in VOT2G_BREW_PATHS)
    OUT="$(PATH="$B:$REAL_PATH" VOT2G_BREW_PATHS="${BREW_PATHS:-}" bash "$R/scripts/vot2g/deps.sh" --no-ghidra --yes "$@" 2>&1)"; RC=$?
    [[ $VERBOSE == 1 ]] && sed 's/^/    | /' <<< "$OUT"
    return 0
}
has() { grep -qF -- "$1" <<< "$OUT"; }
logged() { grep -qE -- "$1" "$STUB_LOG"; }
recorded() { grep -qE -- "$1" "$REC/installed.txt" 2>/dev/null; }   # an ERE over the tab-separated line
TAB=$'\t'

# ------------------------------------------------------------------ install_record.sh by itself
info() { :; }; warn() { :; }   # what install_record.sh uses from lib.sh (not sourced here: its ok() is another)
# shellcheck source=scripts/vot2g/install_record.sh
source "$HERE/install_record.sh"
nt() { ! "$@"; }
chk "ir_version_lt: 3.7.3 is below 3.8" ir_version_lt 3.7.3 3.8
chk "ir_version_lt: 3.8.0 is not below 3.8" nt ir_version_lt 3.8.0 3.8
chk "ir_version_lt: 3.12.1 is not below 3.8 (numbers, not text)" nt ir_version_lt 3.12.1 3.8
chk "ir_version_lt: a Debian version with an epoch and a suffix, 2:3.6.9-1ubuntu1, is below 3.8" ir_version_lt 2:3.6.9-1ubuntu1 3.8
chk "ir_version_lt: 3.10 is not below 3.9" nt ir_version_lt 3.10 3.9
chk "ir_version_lt: an unreadable version is never called too old" nt ir_version_lt HEAD-abc 3.8
chk "ir_min_version: Python needs 3.8; git, llvm and openjdk@21 have no minimum" \
    test "$(ir_min_version apt-get python3)/$(ir_min_version pacman python)/$(ir_min_version brew git)$(ir_min_version brew llvm)$(ir_min_version brew openjdk@21)" = "3.8/3.8/"

# ------------------------------------------------------------------ Homebrew there, some packages missing
new_repo r1
mkdir -p "$T/r1.hb"; cp "$B/brew" "$T/r1.hb/brew"
printf 'git 2.40.0\ncurl 8.1.0\nwget 1.21\n' > "$STUB_STATE/formulae"; printf 'iterm2 3.5\n' > "$STUB_STATE/casks"
printf 'python@3.12 3.12.16\nllvm 23.1.6\nz3 4.13\n' > "$STUB_STATE/available"; echo z3 > "$STUB_STATE/deps_llvm"
BREW_PATHS="$T/r1.hb/brew"
deps
chk "first run: deps.sh succeeds" test "$RC" = 0
chk "first run: the baseline is written in the clone's git folder" test -s "$REC/baseline.txt"
chk "baseline: package manager brew, Homebrew present, not late" \
    bash -c "grep -qx 'pm brew' '$REC/baseline.txt' && grep -qx 'homebrew present' '$REC/baseline.txt' && grep -qx 'late no' '$REC/baseline.txt'"
chk "baseline: lists what was installed before (formulae and casks) and nothing deps.sh installed" \
    bash -c "grep -qx 'pkg git 2.40.0' '$REC/baseline.txt' && grep -qx 'pkg wget 1.21' '$REC/baseline.txt' && grep -qx 'cask iterm2 3.5' '$REC/baseline.txt' && ! grep -q 'python@3.12\|llvm\|z3' '$REC/baseline.txt'"
chk "one short line says the baseline was saved" has "saved the list of packages that were already installed, for cleanup.sh: $REC/baseline.txt"
chk "only the missing packages are installed, in one brew install, with no upgrades on the way" \
    logged '^brew install python@3.12 llvm openjdk@21$|^brew install python@3.12 llvm$'
chk "nothing already there is installed or upgraded again" bash -c "! grep -qE '^brew (install|upgrade).*(git|curl)' '$STUB_LOG'"
chk "the record: python@3.12 and llvm newly installed (pkg), z3 as their dependency (dep)" \
    bash -c "grep -qE '${TAB}pkg${TAB}brew${TAB}python@3.12${TAB}3.12.16$' '$REC/installed.txt' && grep -qE '${TAB}pkg${TAB}brew${TAB}llvm${TAB}23.1.6$' '$REC/installed.txt' && grep -qE '${TAB}dep${TAB}brew${TAB}z3${TAB}4.13$' '$REC/installed.txt'"
chk "the record: git and curl flagged as already there (present), wget not mentioned (deps.sh does not use it)" \
    bash -c "grep -qE '${TAB}present${TAB}brew${TAB}git${TAB}2.40.0$' '$REC/installed.txt' && grep -qE '${TAB}present${TAB}brew${TAB}curl${TAB}8.1.0$' '$REC/installed.txt' && ! grep -q wget '$REC/installed.txt'"
chk "the record: the venv deps.sh made" recorded "${TAB}path${TAB}$R/.venv-vot2g$"
chk "unicorn 2.1.4 is installed into the venv by default" logged 'venv-python -m pip install --quiet capstone==5.0.7 lief==1.0.0 unicorn==2.1.4'
chk "the summary says what was already there, upgraded and newly installed" \
    bash -c "grep -q 'already installed, left as they were: curl git' <<< \"\$1\" && grep -q 'upgraded: none' <<< \"\$1\" && grep -q 'newly installed: llvm python@3.12, and 1 more as their dependencies (z3)' <<< \"\$1\"" _ "$OUT"
B1="$(cksum < "$REC/baseline.txt")"; L1="$(wc -l < "$REC/installed.txt")"

: > "$STUB_LOG"
deps
chk "second run: succeeds" test "$RC" = 0
chk "second run: the baseline is not written again (python@3.12 and llvm still do not look pre-installed)" \
    bash -c "[[ '$(cksum < "$REC/baseline.txt")' == '$B1' ]] && ! grep -q python@3.12 '$REC/baseline.txt'"
chk "second run: nothing to install, and brew install is not called" bash -c "! grep -q '^brew install' '$STUB_LOG'"
chk "second run: no line is repeated in the record" test "$(wc -l < "$REC/installed.txt")" = "$L1"
chk "second run on the existing venv: pip still runs and installs unicorn into it" logged 'venv-python -m pip install --quiet capstone==5.0.7 lief==1.0.0 unicorn==2.1.4'
chk "second run: no new venv is made" bash -c "! grep -q 'm venv' '$STUB_LOG'"

: > "$STUB_LOG"; deps --no-emu
chk "--no-emu: no unicorn, and it says the emulation checks will be skipped" \
    bash -c "grep -q 'venv-python -m pip install --quiet capstone==5.0.7 lief==1.0.0$' '$STUB_LOG' && grep -q 'no unicorn, so the emulation checks will be skipped' <<< \"\$1\"" _ "$OUT"
: > "$STUB_LOG"; deps --with-emu
chk "--with-emu is still accepted and changes nothing" bash -c "[[ $RC == 0 ]] && grep -q 'unicorn==2.1.4' '$STUB_LOG'"

: > "$STUB_LOG"; printf 'llvm 24.0.0\n' > "$STUB_STATE/available"
L2="$(wc -l < "$REC/installed.txt")"
OUT="$(PATH="$B:$REAL_PATH" VOT2G_BREW_PATHS="$BREW_PATHS" VOT2G_DRY_RUN=1 bash "$R/scripts/vot2g/deps.sh" --no-ghidra --yes --dry-run 2>&1)"
chk "--dry-run writes nothing to the record" test "$(wc -l < "$REC/installed.txt")" = "$L2"

# ------------------------------------------------------------------ a worktree uses the clone's record
git -C "$R" worktree add -q "$T/r1-wt" HEAD 2>/dev/null
OUT="$(PATH="$B:$REAL_PATH" VOT2G_BREW_PATHS="$BREW_PATHS" bash "$T/r1-wt/scripts/vot2g/deps.sh" --no-ghidra --yes 2>&1)"
chk "a worktree's deps.sh writes to the same record in the clone's git folder, and keeps the baseline" \
    bash -c "grep -q '$T/r1-wt/.venv-vot2g' '$REC/installed.txt' && [[ '$(cksum < "$REC/baseline.txt")' == '$B1' ]] && [[ ! -e '$T/r1-wt/build/vot2g-install' ]]"

# ------------------------------------------------------------------ --baseline-only
new_repo r2
printf 'git 2.40.0\n' > "$STUB_STATE/formulae"; BREW_PATHS="$T/r1.hb/brew"
deps --baseline-only
chk "--baseline-only: writes the baseline and installs nothing" \
    bash -c "[[ $RC == 0 ]] && grep -qx 'pkg git 2.40.0' '$REC/baseline.txt' && ! grep -q '^brew install' '$STUB_LOG' && [[ ! -e '$REC/installed.txt' ]] && [[ ! -e '$R/.venv-vot2g' ]]"
printf 'git 2.40.0\nllvm 23\n' > "$STUB_STATE/formulae"; B2="$(cksum < "$REC/baseline.txt")"
deps --baseline-only
chk "--baseline-only again: the baseline stays as it was" test "$(cksum < "$REC/baseline.txt")" = "$B2"

# ------------------------------------------------------------------ late: VOT2G ran here before the baseline existed
new_repo r3
mkdir -p "$R/build"; echo "# old" > "$R/build/vot2g-env.sh"; BREW_PATHS="$T/r1.hb/brew"
printf 'git 2.40.0\ncurl 8\npython@3.12 3.12.1\nllvm 22\n' > "$STUB_STATE/formulae"
deps
chk "a clone where deps.sh ran before the baseline existed gets 'late yes'" grep -qx 'late yes' "$REC/baseline.txt"

# ------------------------------------------------------------------ no Homebrew at all: deps.sh installs it
new_repo r4
BREW_PATHS="$T/r4.hb/brew"; export STUB_HB="$T/r4.hb" STUB_BREW="$B/brew"
OUT="$(PATH="$T/nobrew:$REAL_PATH" VOT2G_BREW_PATHS="$BREW_PATHS" bash -c '
    mkdir -p "$1"; for t in curl python3 uname xcode-select sudo llvm-objdump; do ln -sf "$2/$t" "$1/$t"; done
    bash "$3/scripts/vot2g/deps.sh" --no-ghidra --yes' _ "$T/nobrew" "$B" "$R" 2>&1)"; RC=$?
[[ $VERBOSE == 1 ]] && sed 's/^/    | /' <<< "$OUT"
chk "no Homebrew: deps.sh installs it (the installer stub ran) and succeeds" bash -c "[[ $RC == 0 ]] && grep -q 'HOMEBREW INSTALLED' '$STUB_LOG'"
chk "no Homebrew: the baseline says so, written before Homebrew was installed" \
    bash -c "grep -qx 'homebrew absent' '$REC/baseline.txt' && grep -qx 'pm none' '$REC/baseline.txt' && ! grep -q '^pkg ' '$REC/baseline.txt'"
chk "no Homebrew: the record has Homebrew itself and every package as newly installed" \
    bash -c "grep -qE '${TAB}homebrew${TAB}' '$REC/installed.txt' && grep -qE '${TAB}pkg${TAB}brew${TAB}git${TAB}' '$REC/installed.txt' && ! grep -qE '${TAB}present${TAB}' '$REC/installed.txt'"

# ------------------------------------------------------------------ Linux, apt: Python too old is upgraded, nothing else
new_repo r5
export STUB_OS=Linux
printf 'git 1:2.34.1-1ubuntu1\npython3 3.6.9-1~18.04\ncurl 7.81.0\n' > "$STUB_STATE/dpkg"
printf 'python3 3.12.3-0ubuntu2\n' > "$STUB_STATE/available"
BREW_PATHS=""
deps
unset STUB_OS
chk "apt: deps.sh succeeds" test "$RC" = 0
chk "apt: the baseline lists the dpkg packages" \
    bash -c "grep -qx 'pm apt-get' '$REC/baseline.txt' && grep -qx 'pkg python3 3.6.9-1~18.04' '$REC/baseline.txt' && grep -q '^file /etc/udev/rules.d/99-libirecovery.rules ' '$REC/baseline.txt'"
chk "apt: Python 3.6.9 is below 3.8, so it alone is upgraded (--only-upgrade python3)" \
    bash -c "grep -q 'apt-get install -y --only-upgrade python3$' '$STUB_LOG' && grep -q 'python3 3.6.9-1~18.04 is older than the 3.8 VOT2G needs' <<< \"\$1\"" _ "$OUT"
chk "apt: the install asks only for the missing packages (not git, curl or python3)" \
    bash -c "l=\$(grep 'apt-get install -y ' '$STUB_LOG' | grep -v only-upgrade); [[ -n \$l ]] && ! grep -qE ' (git|curl|python3)( |$)' <<< \"\$l\" && grep -q ' python3-venv ' <<< \"\$l\""
chk "apt: the record has the upgrade with both versions, and git and curl as present" \
    bash -c "grep -qE '${TAB}upgraded${TAB}apt-get${TAB}python3${TAB}3.6.9-1~18.04${TAB}3.12.3-0ubuntu2$' '$REC/installed.txt' && grep -qE '${TAB}present${TAB}apt-get${TAB}git${TAB}' '$REC/installed.txt' && grep -qE '${TAB}pkg${TAB}apt-get${TAB}clang${TAB}' '$REC/installed.txt'"
chk "apt: the summary names the upgrade" has "upgraded: python3 3.6.9-1~18.04 -> 3.12.3-0ubuntu2"

echo "test_install_record: $PASS passed, $FAIL failed"
[[ $FAIL == 0 ]]
