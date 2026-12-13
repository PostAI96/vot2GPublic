#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline test of where scripts/tool_paths.sh (and its Python twin scripts/vo2g_paths.py) find Legacy
# iOS Kit's ldid and hfsplus, in the layouts the scripts are run from:
#   * a setup.sh clone, public layout: <clone>/worktrees/421, Legacy iOS Kit in <clone>/Legacy-iOS-Kit;
#   * a setup.sh clone, private layout: <clone>/worktrees/publish/421, the same;
#   * such a layout without git (found by the folder above worktrees/);
#   * a plain checkout with its own Legacy-iOS-Kit (the bootstrap's), which still comes first;
# plus LDID/HFSPLUS/VOT2G_LIK_DIR from the environment, and nothing found (bare names).
# Fake tools in temporary folders; no network, no device.
#   scripts/test_tool_paths.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$(command -v python3)"
fails=0; n=0
pass() { echo "PASS: $*"; n=$((n + 1)); }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); n=$((n + 1)); }
T="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-toolpaths.XXXXXX")"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "${T:?}"' EXIT
arch="$(uname -m)"; [[ $arch == aarch64 ]] && arch=arm64
if [[ "$(uname -s)" == Darwin ]]; then PLAT=bin/macos; else PLAT="bin/linux/$arch"; fi

fake_lik() { # <folder>: a Legacy-iOS-Kit with fake ldid and hfsplus for this platform
  mkdir -p "$1/$PLAT"
  printf '#!/bin/sh\nexit 0\n' > "$1/$PLAT/ldid"; cp "$1/$PLAT/ldid" "$1/$PLAT/hfsplus"
  chmod 755 "$1/$PLAT/ldid" "$1/$PLAT/hfsplus"
}
put_scripts() { # <checkout>: this branch's tool_paths.sh and vo2g_paths.py in its scripts/
  mkdir -p "$1/scripts"; cp "$HERE/tool_paths.sh" "$HERE/vo2g_paths.py" "$1/scripts/"
}
git_q() { git -c user.name=test -c user.email=test@example.invalid -c init.defaultBranch=main "$@" > /dev/null 2>&1; }
clone_with_worktree() { # <clone> <worktree path under it>: a git clone with a worktree, as setup.sh makes
  mkdir -p "$1"; git_q -C "$1" init; echo x > "$1/README"; git_q -C "$1" add README; git_q -C "$1" commit -m init
  git_q -C "$1" worktree add -b "wt$RANDOM" "$1/$2" || { echo "FAIL: git worktree add $1/$2"; exit 1; }
}
# What tool_paths.sh sets, from a clean environment (PATH without any ldid or hfsplus) plus <env...>.
sh_tools() { # <checkout> [VAR=value ...]
  local co="$1"; shift
  env -i HOME="$HOME" PATH=/usr/bin:/bin "$@" bash -c 'source "$1/scripts/tool_paths.sh"; printf "%s|%s\n" "$LDID" "$HFSPLUS"' _ "$co"
}
py_ldid() { # <checkout> [VAR=value ...]
  local co="$1"; shift
  env -i HOME="$HOME" PATH=/usr/bin:/bin "$@" "$PY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import vo2g_paths; print(vo2g_paths.ldid())' "$co/scripts"
}
check() { # <what> <checkout> <expected ldid> <expected hfsplus> [VAR=value ...]
  local what="$1" co="$2" el="$3" eh="$4" got pyl; shift 4
  got="$(sh_tools "$co" "$@")"
  [[ $got == "$el|$eh" ]] && pass "$what: tool_paths.sh LDID=$el HFSPLUS=${eh:-(none)}" || fail "$what: tool_paths.sh gave LDID|HFSPLUS = $got, expected $el|$eh"
  pyl="$(py_ldid "$co" "$@")"
  [[ $pyl == "$el" ]] && pass "$what: vo2g_paths.ldid() $el" || fail "$what: vo2g_paths.ldid() gave $pyl, expected $el"
}

# Public layout: <clone>/worktrees/421 (where Stephen ran build_firstboot.sh from, 2026-12-12).
clone_with_worktree "$T/pub" worktrees/421; fake_lik "$T/pub/Legacy-iOS-Kit"; put_scripts "$T/pub/worktrees/421"
check "public layout (worktrees/421)" "$T/pub/worktrees/421" "$T/pub/Legacy-iOS-Kit/$PLAT/ldid" "$T/pub/Legacy-iOS-Kit/$PLAT/hfsplus"
# The same, from another folder and through a relative path (the script's own place decides).
got="$(cd "$T/pub" && env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c 'source worktrees/421/scripts/tool_paths.sh; echo "$LDID"')"
[[ $got == "$T/pub/Legacy-iOS-Kit/$PLAT/ldid" ]] && pass "public layout, sourced by a relative path from the clone's top folder: $got" || fail "relative path: $got"

# Private layout: <clone>/worktrees/publish/421.
clone_with_worktree "$T/priv" worktrees/publish/421; fake_lik "$T/priv/Legacy-iOS-Kit"; put_scripts "$T/priv/worktrees/publish/421"
check "private layout (worktrees/publish/421)" "$T/priv/worktrees/publish/421" "$T/priv/Legacy-iOS-Kit/$PLAT/ldid" "$T/priv/Legacy-iOS-Kit/$PLAT/hfsplus"

# A worktree somewhere else than worktrees/: found by git's common dir alone.
clone_with_worktree "$T/other" ../other-wt/421; fake_lik "$T/other/Legacy-iOS-Kit"; put_scripts "$T/other-wt/421"
check "a worktree outside the clone (git's common dir)" "$T/other-wt/421" "$T/other/Legacy-iOS-Kit/$PLAT/ldid" "$T/other/Legacy-iOS-Kit/$PLAT/hfsplus"

# The same layout without git: the folder above worktrees/.
mkdir -p "$T/nogit/worktrees/publish/421"; fake_lik "$T/nogit/Legacy-iOS-Kit"; put_scripts "$T/nogit/worktrees/publish/421"
check "worktrees/ layout without git" "$T/nogit/worktrees/publish/421" "$T/nogit/Legacy-iOS-Kit/$PLAT/ldid" "$T/nogit/Legacy-iOS-Kit/$PLAT/hfsplus"

# A plain checkout with the bootstrap's own Legacy-iOS-Kit inside it, as before.
mkdir -p "$T/plain"; git_q -C "$T/plain" init; fake_lik "$T/plain/Legacy-iOS-Kit"; put_scripts "$T/plain"
check "plain checkout with its own Legacy-iOS-Kit" "$T/plain" "$T/plain/Legacy-iOS-Kit/$PLAT/ldid" "$T/plain/Legacy-iOS-Kit/$PLAT/hfsplus"

# The worktree's own Legacy-iOS-Kit comes before the clone's; the checkout's bin/ldid before both.
WT="$T/pub/worktrees/421"; fake_lik "$WT/Legacy-iOS-Kit"
check "a worktree with its own Legacy-iOS-Kit" "$WT" "$WT/Legacy-iOS-Kit/$PLAT/ldid" "$WT/Legacy-iOS-Kit/$PLAT/hfsplus"
mkdir -p "$WT/$PLAT"; cp "$WT/Legacy-iOS-Kit/$PLAT/ldid" "$WT/$PLAT/ldid"
check "the checkout's own bin/ldid first" "$WT" "$WT/$PLAT/ldid" "$WT/Legacy-iOS-Kit/$PLAT/hfsplus"
rm -rf "${WT:?}/bin" "${WT:?}/Legacy-iOS-Kit"

# The environment wins.
fake_lik "$T/mylik"
check "VOT2G_LIK_DIR first" "$WT" "$T/mylik/$PLAT/ldid" "$T/mylik/$PLAT/hfsplus" VOT2G_LIK_DIR="$T/mylik"
check "LDID and HFSPLUS from the environment" "$WT" "/x/ldid" "/x/hfsplus" LDID=/x/ldid HFSPLUS=/x/hfsplus

# Nothing anywhere: bare ldid (so the error names it) and no hfsplus.
mkdir -p "$T/none/worktrees/421"; put_scripts "$T/none/worktrees/421"
check "no Legacy iOS Kit anywhere" "$T/none/worktrees/421" "ldid" ""

echo; (( fails == 0 )) && echo "ALL $n TOOL PATH TESTS PASSED" || echo "$fails of $n FAILED"
exit $(( fails > 0 ))
