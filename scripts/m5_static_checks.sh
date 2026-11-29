#!/usr/bin/env bash
# Static checks for VOT2G Milestone 5: runs each component's checks and the ARM1176 check on the
# phone test, and prints one summary line per component. Offline; the 3GS comparisons need
# vot/3gs_3.1.3 (Stephen's 3GS root filesystem copy).
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
cd "$ROOT" || exit 1
FAILS=0
SUMMARY=()
for c in springboard_ax uikit_ax telephonyui_ax vot; do
  echo; echo "######## $c"
  if "$ROOT/scripts/m5/check_$c.sh"; then
    SUMMARY+=("PASS $c")
  else
    n=$?; FAILS=$((FAILS+n)); SUMMARY+=("FAIL $c ($n hard failures)")
  fi
done
echo; echo "######## phone test binaries"
for b in build/m5/test_m5 build/m5/test_m4 build/m5/votctl; do
  if [[ -f "$b" ]] && python3 "$ROOT/scripts/arm_insn_check.py" "$b"; then
    SUMMARY+=("PASS $(basename "$b"): ARM1176 only")
  else
    FAILS=$((FAILS+1)); SUMMARY+=("FAIL $(basename "$b"): missing or not ARM1176-clean")
  fi
done
echo; echo "######## summary"
printf '%s\n' "${SUMMARY[@]}"
echo "=== m5 static checks: hard failures = $FAILS"
exit $FAILS
