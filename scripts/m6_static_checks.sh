#!/usr/bin/env bash
# Static checks for VOT2G Milestone 6: the Milestone 5 checks (now with the complete UIKit.axbundle),
# every scripts/m6/check_*_ax.sh, and the ARM1176 check on the M6 phone tools. Offline.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
cd "$ROOT" || exit 1
FAILS=0; SUMMARY=()
if "$ROOT/scripts/m5_static_checks.sh" > build/m6/m5_static_checks.log 2>&1; then SUMMARY+=("PASS milestone 5 components (incl. the complete UIKit.axbundle)")
else n=$?; FAILS=$((FAILS+n)); SUMMARY+=("FAIL milestone 5 components ($n; see build/m6/m5_static_checks.log)"); fi
shopt -s nullglob
for c in "$ROOT"/scripts/m6/check_*_ax.sh; do
  name="$(basename "$c" .sh)"; name="${name#check_}"
  echo; echo "######## $name"
  if bash "$c"; then SUMMARY+=("PASS $name"); else n=$?; FAILS=$((FAILS+n)); SUMMARY+=("FAIL $name ($n hard failures)"); fi
done
for b in build/m6/test_m6 build/m6/m6_profile; do
  if [[ -f "$b" ]] && python3 "$ROOT/scripts/arm_insn_check.py" "$b" > /dev/null; then SUMMARY+=("PASS $(basename "$b"): ARM1176 only")
  else FAILS=$((FAILS+1)); SUMMARY+=("FAIL $(basename "$b"): missing or not ARM1176-clean"); fi
done
echo; echo "######## summary"; printf '%s\n' "${SUMMARY[@]}"
echo "=== m6 static checks: hard failures = $FAILS"
exit $FAILS
