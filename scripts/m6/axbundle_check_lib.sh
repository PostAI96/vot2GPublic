# Sourced by the VOT2G Milestone 6 scripts/m6/check_<name>_ax.sh scripts. The caller sets NAME, LABEL,
# HOST (the 2G host executable, relative to build/m6/tierb_ref2g/, or "" for a framework bundle),
# DUMPS (2G header dumps in build/m6/tierb_ref2g/, comma-separated) and, for a partial port,
# CLASSES / PARTIAL / PENDING (ported classes and Class(Category)s, partially ported classes, C
# exports not yet ported). The 2G references are made by scripts/m6/make_ref2g_tierb.sh.
# SRCDIR (optional) overrides the source directory (default src/<NAME>AX).
# Runs scripts/m6/axbundle_check.py and ends with "=== <LABEL> static checks: hard failures = N".
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
REF2G="${M6_REF2G_DIR:-$ROOT/build/m6/tierb_ref2g}"
if [[ ! -f "$REF2G/fw_UIKit.h" && -x "$ROOT/scripts/m6/make_ref2g_tierb.sh" ]]; then
  "$ROOT/scripts/m6/make_ref2g_tierb.sh" >/dev/null 2>&1 || true
fi
dumps=""
for d in $(echo "${DUMPS:-}" | tr ',' ' '); do dumps="${dumps:+$dumps,}$REF2G/$d"; done
host=""
[[ -n "${HOST:-}" ]] && host="$REF2G/$HOST"
python3 "$ROOT/scripts/m6/axbundle_check.py" --root "$ROOT" --name "$NAME" --label "$LABEL" \
  --src "$ROOT/${SRCDIR:-src/${NAME}AX}" --host-exe "$host" --dumps "$dumps" \
  --classes "${CLASSES:-}" --partial-classes "${PARTIAL:-}" --pending-exports "${PENDING:-}" \
  --extra-tbd "${EXTRA_TBD:-}" --absent "${ABSENT_ON_2G:-}"
FAILS=$?
echo "=== $LABEL static checks: hard failures = $FAILS"
exit $FAILS
