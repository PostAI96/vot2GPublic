#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs Legacy iOS Kit's restore.sh with --vot2g, after making sure the VOT2G hooks are still in
# place. Legacy iOS Kit updates itself with "git reset --hard" when it finds a newer version, which
# removes the hooks; without them restore.sh would silently ignore --vot2g. This re-applies them.
#
#   scripts/vot2g/run_restore.sh [--lik <Legacy iOS Kit dir>] [any other restore.sh options]
# Default Legacy iOS Kit dir: the one bootstrap.sh cloned (./Legacy-iOS-Kit in this repo).
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
LIK="${VOT2G_LIK_DIR:-$VOT2G_REPO/Legacy-iOS-Kit}"
if [[ ${1:-} == --lik ]]; then LIK="$2"; shift 2; fi
[[ -f $LIK/restore.sh ]] || die "no Legacy iOS Kit at $LIK (run bootstrap.sh, or pass --lik <dir>)"
mkdir -p "$LIK/scripts/vot2g"
cmp -s "$VOT2G_LIB_DIR/restore_hooks.sh" "$LIK/scripts/vot2g/restore_hooks.sh" \
    || cp -f "$VOT2G_LIB_DIR/restore_hooks.sh" "$LIK/scripts/vot2g/restore_hooks.sh"
# The lockdownd patches the hooks use for 4.2.1, next to them.
mkdir -p "$LIK/scripts/vot2g/lockdownd"
for f in vot2g_lockdownd.patch vot2g_hact_lockdownd.patch SHA1SUMS; do
    cmp -s "$VOT2G_LIB_DIR/lockdownd/$f" "$LIK/scripts/vot2g/lockdownd/$f" \
        || cp -f "$VOT2G_LIB_DIR/lockdownd/$f" "$LIK/scripts/vot2g/lockdownd/$f" || die "could not copy lockdownd/$f into $LIK/scripts/vot2g"
done
if ! py "$VOT2G_LIB_DIR/patch_restore.py" --check "$LIK/restore.sh" > /dev/null; then
    info "re-applying the VOT2G hooks to $LIK/restore.sh"
    py "$VOT2G_LIB_DIR/patch_restore.py" "$LIK/restore.sh" || die "could not patch $LIK/restore.sh (see the message above)"
fi
bash -n "$LIK/restore.sh" || die "$LIK/restore.sh does not parse after patching"
[[ -s "$LIK/build/ipsw/vot2g.tar" || -n ${vot2g_tar:-} ]] || die "no payload at $LIK/build/ipsw/vot2g.tar (run bootstrap.sh)"
cd "$LIK" || exit 1
exec ./restore.sh --vot2g "$@"
