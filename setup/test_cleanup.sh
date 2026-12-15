#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests of cleanup.sh, entirely in a sandbox: a throw-away VOT2G clone with worktrees, Legacy iOS Kit and
# firmware folders, a fake HOME, and stub brew, apt-get, dpkg-query, apt-cache, sudo, curl and uname on
# PATH, which keep their "installed packages" in a folder and log every call. Nothing real is removed or
# uninstalled: PATH holds only the stubs and /usr/bin:/bin, VOT2G_BREW_PATHS points at the stub, and the
# test stops before running anything if a real brew could be reached.
#
#   setup/test_cleanup.sh [--bash PATH] [-v]
#
# Cases: with a baseline (what setup installed is removed, a dependency defaults to no, pre-installed
# packages are never offered and their upgrades are named, a package another one needs stays), Homebrew
# that setup installed (listed, removed only with an explicit yes), no baseline (deps.sh's packages, each
# default no), every package already there (one sentence, no question), a late baseline, Linux with apt
# and Legacy iOS Kit's udev rule, a worktree with changes of your own, a worktree outside the clone,
# --dry-run, --all, the refusal to work on a clone that is the home folder, and cleanup's package lists
# against deps.sh on the build branches.
# shellcheck disable=SC2016  # stubs are written with literal $ on purpose
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
BASH_BIN=bash; VERBOSE=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --bash) BASH_BIN="$2"; shift 2 ;;
        -v) VERBOSE=1; shift ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-cleanup-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export GIT_CONFIG_NOSYSTEM=1 HOME="$T/home"; mkdir -p "$HOME"
git config --global init.defaultBranch main; git config --global advice.detachedHead false
TAB=$'\t'

# ---------------------------------------------------------------- the stubs
B="$T/bin"; mkdir -p "$B"
cat > "$B/brew" <<'EOF'
#!/bin/bash
echo "brew $*" >> "$STUB_LOG"
S="$STUB_STATE"; touch "$S/formulae" "$S/casks"
case "$1" in
    list)
        if [[ " $* " == *" --cask "* ]]; then f="$S/casks"; else f="$S/formulae"; fi
        if [[ " $* " == *" --versions "* ]]; then cat "$f"; else awk '{print $1}' "$f"; fi ;;
    uses) cat "$S/uses_${!#}" 2>/dev/null ;;
    uninstall) for n in "$@"; do grep -v "^$n " "$S/formulae" > "$S/f.tmp"; mv "$S/f.tmp" "$S/formulae"; done ;;
    --prefix) echo "$STUB_PREFIX" ;;
esac
exit 0
EOF
cat > "$B/apt-get" <<'EOF'
#!/bin/bash
echo "apt-get $*" >> "$STUB_LOG"
EOF
cat > "$B/dpkg-query" <<'EOF'
#!/bin/bash
awk '{printf "ii  %s %s\n", $1, $2}' "$STUB_STATE/dpkg" 2>/dev/null
EOF
cat > "$B/apt-cache" <<'EOF'
#!/bin/bash
echo "${!#}"; echo "Reverse Depends:"; cat "$STUB_STATE/rdeps_${!#}" 2>/dev/null | sed 's/^/  /'
EOF
printf '#!/bin/bash\necho "sudo $*" >> "$STUB_LOG"\nexec "$@"\n' > "$B/sudo"
printf '#!/bin/bash\necho "curl $*" >> "$STUB_LOG"\necho "echo HOMEBREW-UNINSTALL-SCRIPT-RAN >> \\"\\$STUB_LOG\\""\n' > "$B/curl"
printf '#!/bin/bash\ncase "$1" in -m) echo arm64 ;; *) echo "${STUB_OS:-Darwin}" ;; esac\n' > "$B/uname"
chmod +x "$B"/*
TPATH="$B:/usr/bin:/bin:/usr/sbin:/sbin"
if [[ "$(PATH="$TPATH" command -v brew)" != "$B/brew" ]]; then echo "STOPPED: a real brew could be reached; not running"; exit 1; fi
for t in apt-get dpkg-query apt-cache dnf pacman zypper rpm; do
    p="$(PATH="/usr/bin:/bin:/usr/sbin:/sbin" command -v "$t")" && [[ -n $p && $t != rpm ]] && { echo "STOPPED: a real $t is on this computer; not running"; exit 1; }
done

# ---------------------------------------------------------------- the sandbox clone
# new_clone <name>: a git clone with cleanup.sh and setup/lib.sh, worktrees/313 (with a venv and build
# tools), Legacy-iOS-Kit/, firmware/ (two IPSWs and a file of your own), and a worktree outside the clone.
new_clone() {
    C="$T/$1"; rm -rf "$C" "$T/$1-outside"
    mkdir -p "$C/setup"
    cp "$SRC/cleanup.sh" "$C/"; cp "$SRC/setup/lib.sh" "$C/setup/"; echo "# setup" > "$C/setup.sh"
    git init -q "$C" && git -C "$C" add -A && git -C "$C" commit -qm main
    git -C "$C" branch b313; git -C "$C" branch bout
    git -C "$C" worktree add -q "$C/worktrees/313" b313
    mkdir -p "$C/worktrees/313/.venv-vot2g/bin" "$C/worktrees/313/build/tools/ghidra_12.1.4_PUBLIC" "$C/worktrees/313/vot/3gs_3.1.3"
    git -C "$C" worktree add -q "$T/$1-outside" bout
    mkdir -p "$C/Legacy-iOS-Kit/saved" "$C/firmware"
    echo ipsw > "$C/firmware/iPhone1,1_3.1.3_7E18_Restore.ipsw"; echo ipsw > "$C/firmware/iPhone2,1_3.1.3_7E18_Restore.ipsw"
    echo mine > "$C/firmware/notes.txt"
    REC="$C/.git/vot2g"; mkdir -p "$REC"
    export STUB_STATE="$T/$1.state" STUB_LOG="$T/$1.log" STUB_PREFIX="$T/$1.prefix"
    rm -rf "$STUB_STATE"; mkdir -p "$STUB_STATE"; : > "$STUB_LOG"
    mkdir -p "$HOME/Library/ghidra/ghidra_12.1.4_PUBLIC" "$HOME/Library/Caches/pip"
}
baseline() { # <pm> <homebrew> <late> <pkg lines...>
    { echo "format 1"; echo "taken 2026-12-15 09:00:00"; echo "pm $1"; echo "homebrew $2"; echo "late $3"; shift 3
      for l in "$@"; do echo "$l"; done; } > "$REC/baseline.txt"
}
record() { # <kind> <fields...>
    { printf '2026-12-15 09:10:00'; printf '\t%s' "$@"; printf '\n'; } >> "$REC/installed.txt"
}
PASSED=0; FAILED=0; CASE=""; CASE_OK=1
begin() { CASE="$1"; CASE_OK=1; }
fail() { CASE_OK=0; echo "  FAIL [$CASE]: $*"; }
end() {
    if (( CASE_OK )); then PASSED=$((PASSED + 1)); (( VERBOSE )) && echo "  ok   $CASE"
    else FAILED=$((FAILED + 1)); echo "----- output of [$CASE]:"; sed 's/^/  | /' <<< "$OUT"; echo "----- calls:"; sed 's/^/  | /' "$STUB_LOG"; fi
}
cleanup_run() { # <stdin, printf %b> <args...>
    local input="$1"; shift
    OUT="$(printf '%b' "$input" | env PATH="$TPATH" VOT2G_BREW_PATHS="$B/brew" "$BASH_BIN" "$C/cleanup.sh" "$@" 2>&1)"; RC=$?
}
has()    { grep -qF -- "$1" <<< "$OUT" || fail "output lacks: $1"; }
hasnt()  { ! grep -qF -- "$1" <<< "$OUT" || fail "output should not have: $1"; }
called() { grep -qF -- "$1" "$STUB_LOG" || fail "no call with: $1"; }
notcalled() { ! grep -qF -- "$1" "$STUB_LOG" || fail "unexpected call with: $1"; }
rc()     { [[ $RC == "$1" ]] || fail "exit code $RC, expected $1"; }
uninstalled() { # <names>: the one package removal that ran, exactly ("" for none)
    local got; got="$(grep -E '^(brew uninstall|apt-get remove)' "$STUB_LOG" | sed -E 's/^brew uninstall --formula ?//; s/^apt-get remove -y ?//' | paste -sd'|' -)"
    [[ $got == "$1" ]] || fail "removed [$got], expected [$1]"
}
gone()   { [[ ! -e $1 ]] || fail "$1 is still there"; }
there()  { [[ -e $1 ]] || fail "$1 was removed"; }
project_gone() {
    gone "$C/worktrees/313"; gone "$C/worktrees"; gone "$C/Legacy-iOS-Kit"
    gone "$C/firmware/iPhone1,1_3.1.3_7E18_Restore.ipsw"; there "$C/firmware/notes.txt"
    there "$T/${C##*/}-outside"; there "$HOME/Library/ghidra/ghidra_12.1.4_PUBLIC"; there "$HOME/Library/Caches/pip"
    there "$C/cleanup.sh"
    git -C "$C" worktree list --porcelain | grep -q "worktrees/313" && fail "git still lists worktrees/313"
}

echo "Testing cleanup.sh with $("$BASH_BIN" -c 'echo bash $BASH_VERSION')"

begin "bash -n and shellcheck"
OUT=""
"$BASH_BIN" -n "$SRC/cleanup.sh" || fail "bash -n cleanup.sh"
"$BASH_BIN" -n "$SRC/setup/test_cleanup.sh" || fail "bash -n test_cleanup.sh"
if command -v shellcheck > /dev/null; then
    OUT="$(cd "$SRC" && shellcheck -x cleanup.sh 2>&1)" || fail "shellcheck"
fi
end

# ---------------------------------------------------------------- with a baseline
setup_baseline_case() {
    new_clone c1
    baseline brew present no "pkg git 2.40.0" "pkg curl 8.1.0" "pkg wget 1.21" "pkg myapp 1.0" "pkg openjdk@21 21.0.1" "cask iterm2 3.5"
    printf 'git 2.47.1\ncurl 8.1.0\nwget 1.21\nmyapp 1.0\nopenjdk@21 21.0.1\npython@3.12 3.12.16\nllvm 23.1.6\nz3 4.13\nmpdecimal 4.0\n' > "$STUB_STATE/formulae"
    record present brew curl 8.1.0; record upgraded brew git 2.40.0 2.47.1
    record pkg brew python@3.12 3.12.16; record pkg brew llvm 23.1.6; record dep brew z3 4.13; record dep brew mpdecimal 4.0
    record path "$C/worktrees/313"; record path "$C/Legacy-iOS-Kit"; record path "$C/firmware"; record path "$C/worktrees/313/.venv-vot2g"
    echo myapp > "$STUB_STATE/uses_z3"; echo python@3.12 > "$STUB_STATE/uses_mpdecimal"
}
begin "baseline, --yes: what setup installed goes, dependencies and pre-installed packages stay"
setup_baseline_case
cleanup_run '' --yes
rc 0
uninstalled "python@3.12 llvm"
has "z3 stays: myapp, which cleanup is not removing, needs it."
has "Remove mpdecimal 4.0? (it was installed as a dependency of what deps.sh installed.)"
has "Remove python@3.12 3.12.16? (deps.sh installed it.)"; has "Remove llvm 23.1.6? (deps.sh installed it.)"
has "These were already installed before setup and have been upgraded since; cleanup leaves them as they are"; has "git 2.40.0 -> 2.47.1"
hasnt "Remove git"; hasnt "Remove curl"; hasnt "Remove wget"; hasnt "Homebrew itself"
has "Cleanup is done."
project_gone
grep -q "${TAB}removed${TAB}brew${TAB}llvm$" "$REC/installed.txt" || fail "the record lacks the removal of llvm"
[[ -s $REC/baseline.txt ]] || fail "the baseline was removed"
has "The worktree $T/c1-outside is outside the clone and setup did not make it, so cleanup leaves it."
end

begin "baseline, answering: no to one package setup installed keeps it; yes to a dependency another chosen package needs keeps it"
setup_baseline_case
# questions in order: python@3.12, llvm (both default yes), mpdecimal (default no); then the read-back
cleanup_run 'no\nyes\nyes\n\n'
rc 0
has "mpdecimal stays after all: python@3.12, which you are keeping, needs it."
uninstalled "llvm"
has "You answered no."
end

begin "baseline: a package setup installed that a user's package now needs is not offered"
setup_baseline_case
echo "myapp" > "$STUB_STATE/uses_llvm"
cleanup_run '' --yes
rc 0; has "llvm stays: myapp, which cleanup is not removing, needs it."; hasnt "Remove llvm"
uninstalled "python@3.12"
end

begin "--dry-run: says everything, changes nothing"
setup_baseline_case
cleanup_run '' --yes --dry-run
rc 0; has "dry run: nothing will be changed"; has "[dry-run]"; has "uninstall --formula python@3.12 llvm"
notcalled "brew uninstall"; there "$C/worktrees/313"; there "$C/Legacy-iOS-Kit"; there "$C/firmware/iPhone1,1_3.1.3_7E18_Restore.ipsw"
has "That is everything cleanup would do; this dry run changed nothing."
! grep -q "${TAB}removed${TAB}" "$REC/installed.txt" || fail "a dry run wrote to the record"
end

begin "the read-back answered no changes nothing"
setup_baseline_case
cleanup_run 'no\nyes\nyes\nno\n'
rc 0; has "Stopped. Nothing was changed."; notcalled "brew uninstall"; there "$C/worktrees/313"
end

# ---------------------------------------------------------------- Homebrew that setup installed
begin "Homebrew installed by setup: listed with everything in it, left alone with --yes"
new_clone c2
baseline none absent no
printf 'git 2.47.1\ncurl 8.1.0\nllvm 23\nhtop 3.3\n' > "$STUB_STATE/formulae"; printf 'firefox 133\n' > "$STUB_STATE/casks"
record homebrew "$T/c2.prefix"; record pkg brew git 2.47.1; record pkg brew curl 8.1.0; record pkg brew llvm 23
cleanup_run '' --yes
rc 0; has "Homebrew itself was not installed before VOT2G; deps.sh installed it at $T/c2.prefix."
has "Removing Homebrew also removes everything installed with it, which is now 4 formulae (git curl llvm htop) and 1 casks (firefox)."
has "Remove Homebrew itself, with everything listed above?"; has "Answered no, because of --yes."
notcalled "HOMEBREW-UNINSTALL-SCRIPT-RAN"; uninstalled "git curl llvm"
end

begin "Homebrew installed by setup: an explicit yes runs Homebrew's uninstall script, and nothing is uninstalled one by one"
new_clone c3
baseline none absent no
printf 'git 2.47.1\nllvm 23\n' > "$STUB_STATE/formulae"; record homebrew "$T/c3.prefix"; record pkg brew git 2.47.1; record pkg brew llvm 23
cleanup_run 'yes\n\n'
rc 0; called "curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/uninstall.sh"; called "HOMEBREW-UNINSTALL-SCRIPT-RAN"
uninstalled ""; hasnt "Remove git"
end

# ---------------------------------------------------------------- no baseline
begin "no baseline: deps.sh's packages are listed, each default no; --yes removes none"
new_clone c4
rm -f "$REC/baseline.txt"
printf 'git 2.47.1\ncurl 8.1.0\npython@3.12 3.12.16\nllvm 23\nopenjdk@21 21.0.1\nwget 1.21\n' > "$STUB_STATE/formulae"
cleanup_run '' --yes
rc 0; has "This computer has no record of what was installed before setup first ran"
for n in git curl python@3.12 llvm openjdk@21; do has "Remove $n "; done
hasnt "Remove wget"; notcalled "brew uninstall"; hasnt "Homebrew itself"
project_gone
end

begin "no baseline: a yes for one package removes only it"
new_clone c5
rm -f "$REC/baseline.txt"
printf 'git 2.47.1\ncurl 8.1.0\npython@3.12 3.12.16\nllvm 23\nopenjdk@21 21.0.1\n' > "$STUB_STATE/formulae"
# questions in order: git, curl, python@3.12, llvm, openjdk@21, then the read-back
cleanup_run 'no\nno\nno\nyes\n\n\n'
rc 0; uninstalled "llvm"
end

# ---------------------------------------------------------------- every package already there
begin "every system package already there: one sentence, no question about packages, project files still go"
new_clone c6
baseline brew present no "pkg git 2.40.0" "pkg curl 8.1.0" "pkg python@3.12 3.12.1" "pkg llvm 22.1" "pkg openjdk@21 21.0.1"
printf 'git 2.40.0\ncurl 8.1.0\npython@3.12 3.12.1\nllvm 22.1\nopenjdk@21 21.0.1\n' > "$STUB_STATE/formulae"
record present brew git 2.40.0; record present brew curl 8.1.0
cleanup_run '' --yes
rc 0; has "Every system package VOT2G uses was already installed before setup ran, so cleanup leaves them all."
[[ $(grep -c '^Remove ' <<< "$OUT") == 0 ]] || fail "a package was asked about"
hasnt "Homebrew itself"; notcalled "brew uninstall"; has "Cleanup will remove the project files listed above. Continue?"
project_gone
end

begin "every system package already there, answering: the only question is the read-back"
new_clone c6b
baseline brew present no "pkg git 2.40.0" "pkg curl 8.1.0" "pkg python@3.12 3.12.1" "pkg llvm 22.1" "pkg openjdk@21 21.0.1"
printf 'git 2.40.0\ncurl 8.1.0\npython@3.12 3.12.1\nllvm 22.1\nopenjdk@21 21.0.1\n' > "$STUB_STATE/formulae"
cleanup_run 'yes\n'
rc 0; has "Every system package VOT2G uses was already installed before setup ran"
[[ $(grep -c 'Type yes or no' <<< "$OUT") == 1 ]] || fail "expected exactly one question, found $(grep -c 'Type yes or no' <<< "$OUT")"
project_gone
end

# ---------------------------------------------------------------- late baseline
begin "late baseline: packages VOT2G uses that were there then are asked about, default no"
new_clone c7
baseline brew present yes "pkg git 2.40.0" "pkg llvm 22.1" "pkg wget 1.21"
printf 'git 2.40.0\nllvm 22.1\nwget 1.21\n' > "$STUB_STATE/formulae"
cleanup_run '' --yes
rc 0; has "VOT2G had already installed things here before it started keeping its record"
has "Remove git 2.40.0? (it was already installed when VOT2G started keeping its record"; has "Remove llvm 22.1?"; hasnt "Remove wget"
notcalled "brew uninstall"
end

# ---------------------------------------------------------------- Linux, apt
begin "Linux with apt: what deps.sh installed goes with apt-get remove; pre-installed python3 stays; the udev rule is asked about"
new_clone c8
mkdir -p "$T/c8.etc"; echo rule > "$T/c8.etc/99-libirecovery.rules"
baseline apt-get absent no "pkg python3 3.6.9-1" "pkg git 1:2.34.1" "file $T/c8.etc/99-libirecovery.rules absent"
printf 'python3 3.12.3-0ubuntu2\ngit 1:2.34.1\nclang 1:18.0\ncmake 3.28.3\nsshfs 3.7.3\n' > "$STUB_STATE/dpkg"
record upgraded apt-get python3 3.6.9-1 3.12.3-0ubuntu2; record pkg apt-get clang 1:18.0; record pkg apt-get cmake 3.28.3
echo "mycad" > "$STUB_STATE/rdeps_cmake"
# questions: clang (yes default), cmake not offered (mycad needs it), sshfs (Legacy iOS Kit's, default no), the udev rule, then the read-back
OUT="$(printf '\n\nyes\n\n' | env PATH="$TPATH" STUB_OS=Linux VOT2G_BREW_PATHS="" "$BASH_BIN" "$C/cleanup.sh" 2>&1)"; RC=$?
rc 0; has "Looking at the system packages (apt-get)."
has "python3 3.6.9-1 -> 3.12.3-0ubuntu2"; hasnt "Remove python3"; hasnt "Remove git"
has "cmake stays: mycad, which cleanup is not removing, needs it."
has "Remove sshfs 3.7.3? (it was not installed before VOT2G, and Legacy iOS Kit installs it on its first run"
uninstalled "clang"
has "Remove $T/c8.etc/99-libirecovery.rules, the udev rule Legacy iOS Kit added"
gone "$T/c8.etc/99-libirecovery.rules"
end

# ---------------------------------------------------------------- worktrees
begin "a worktree with changes of your own is asked about, default no, and kept with worktrees/"
new_clone c9
baseline brew present no "pkg git 2.40.0"
printf 'git 2.40.0\n' > "$STUB_STATE/formulae"
echo "my change" >> "$C/worktrees/313/setup.sh"
cleanup_run '' --yes
rc 0; has "has changes of your own to files git tracks (for example setup.sh)"; has "Remove the worktree $C/worktrees/313 anyway?"
there "$C/worktrees/313/setup.sh"; has "The worktree $C/worktrees/313 is kept, with your changes."
gone "$C/Legacy-iOS-Kit"; has "$C/worktrees is kept, since a worktree you keep is in it."
end

begin "changes only under stage/ (what a build writes) do not count as your own"
new_clone c10
mkdir -p "$C/worktrees/313/stage"; echo bin > "$C/worktrees/313/stage/x"
git -C "$C/worktrees/313" add stage/x && git -C "$C/worktrees/313" commit -qm stage && echo rebuilt > "$C/worktrees/313/stage/x"
cleanup_run '' --yes
rc 0; hasnt "changes of your own"; gone "$C/worktrees/313"
end

begin "a folder setup made outside the clone (recorded) is removed; one not recorded is left"
new_clone c11
mkdir -p "$T/c11-lik/Legacy-iOS-Kit/saved" "$T/c11-other/Legacy-iOS-Kit"
record path "$T/c11-lik/Legacy-iOS-Kit"; record path "$HOME"
cleanup_run '' --yes
rc 0; gone "$T/c11-lik/Legacy-iOS-Kit"; there "$T/c11-other/Legacy-iOS-Kit"; there "$HOME"
has "The record names $HOME, but it is not a folder cleanup removes outside the clone, so it is left alone."
end

# ---------------------------------------------------------------- --all and refusals
begin "--all with --yes keeps the clone (the question defaults to no)"
new_clone c12
cleanup_run '' --yes --all
rc 0; has "Also delete this VOT2G clone"; has "The clone at $C stays."; there "$C/cleanup.sh"
end

begin "--all, answered yes: the clone goes last, after everything else"
new_clone c13
cleanup_run '\nyes\n' --all
rc 0; has "The clone at $C is deleted."; gone "$C"; there "$T/c13-outside"
end

begin "a clone that is the home folder is refused"
new_clone c14
OUT="$(printf '' | env HOME="$C" PATH="$TPATH" VOT2G_BREW_PATHS="$B/brew" "$BASH_BIN" "$C/cleanup.sh" --yes 2>&1)"; RC=$?
rc 1; has "which is / or your home folder, so cleanup will not touch it."; there "$C/worktrees/313"
end

begin "a home folder inside the clone is refused"
new_clone c15
mkdir -p "$C/home"
OUT="$(printf '' | env HOME="$C/home" PATH="$TPATH" VOT2G_BREW_PATHS="$B/brew" "$BASH_BIN" "$C/cleanup.sh" --yes 2>&1)"; RC=$?
rc 1; has "your home folder is inside the clone"; there "$C/worktrees/313"
end

# ---------------------------------------------------------------- cleanup's package lists agree with deps.sh
begin "cleanup's package lists agree with scripts/vot2g/deps.sh on a build branch"
DEPS=""; FROM=""
for ref in 313 origin/313 publish/313 origin/publish/313; do
    DEPS="$(git -C "$SRC" show "$ref:scripts/vot2g/deps.sh" 2>/dev/null)" && [[ -n $DEPS ]] && { FROM="$ref"; break; }
done
OUT=""
if [[ -n $DEPS ]]; then
    cat > "$T/deps_lists.py" <<'PYEOF'
import re, sys
pm, text = sys.argv[1], sys.stdin.read()
block = re.search(r'^case "\$PM" in\n(.*?)^esac', text, re.S | re.M).group(1)
parts = re.split(r'^    ([a-z-]+)\)', block, flags=re.M)
words = set()
for name, body in zip(parts[1::2], parts[2::2]):
    if name == pm:
        for m in re.finditer(r'pkgs\+?=\(([^)]*)\)', body):
            words.update(m.group(1).split())
print(" ".join(sorted(words)))
PYEOF
    for pm in brew apt-get dnf pacman zypper; do
        want="$(python3 -I "$T/deps_lists.py" "$pm" <<< "$DEPS" 2>/dev/null)"
        have="$(PM="$pm" OS=Darwin bash -c "$(sed -n '/^deps_pkgs() {/,/^}/p' "$SRC/cleanup.sh"); deps_pkgs" | tr ' ' '\n' | grep . | LC_ALL=C sort -u | paste -sd' ' -)"
        # Homebrew on Linux adds cmake and make (and cleanup lists them there only); compare without them.
        [[ $pm == brew ]] && want="$(tr ' ' '\n' <<< "$want" | grep -vx -e cmake -e make | paste -sd' ' -)"
        [[ $want == "$have" ]] || fail "$pm: deps.sh ($FROM) installs [$want], cleanup.sh lists [$have]"
    done
    (( VERBOSE )) && echo "  (deps.sh read from branch $FROM)"
else
    echo "  (no build branch with scripts/vot2g/deps.sh in this clone: skipped)"
fi
end

echo "cleanup tests: $PASSED passed, $FAILED failed"
[[ $FAILED == 0 ]]
