#!/usr/bin/env bash
# Builds VOT2G Milestone 6 for armv6 on top of Milestone 5, then runs scripts/m6_static_checks.sh:
#   everything scripts/build_m5.sh builds (SpringBoard.axbundle, the now complete UIKit.axbundle,
#   TelephonyUIFramework.axbundle, vot, test_m5, test_m4, votctl), every scripts/m6/build_*_ax.sh
#   (the Tier A app and framework bundles and the Tier B app bundles), build/m6/test_m6 and
#   build/m6/m6_profile, and the 3GS resources of every staged bundle (scripts/stage_m6_resources.sh).
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) builds the same and skips the static checks.
set -euo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"
BUILD="$ROOT/scripts/build_local.sh"
OUT="$ROOT/build/m6"
mkdir -p "$OUT"
echo "== Milestone 5 components"; "$ROOT/scripts/build_m5.sh" > "$OUT/build_m5.log" 2>&1 || { tail -30 "$OUT/build_m5.log"; exit 1; }
tail -1 "$OUT/build_m5.log"
shopt -s nullglob
for s in "$ROOT"/scripts/m6/build_*_ax.sh; do
  echo "== $(basename "$s")"
  VOT2G_NO_CHECK=1 bash "$s" > "$OUT/$(basename "$s" .sh).log" 2>&1 || { tail -30 "$OUT/$(basename "$s" .sh).log"; exit 1; }
done
echo "== test_m6"
"$BUILD" --type exec --out "$OUT/test_m6" --objc --cflag -Wall --cflag -Wextra \
  --pframework AXRuntime --framework Foundation --framework CoreFoundation src/tests/test_m6.m
echo "== m6_profile"
"$BUILD" --type exec --out "$OUT/m6_profile" --cflag -Wall --cflag -Wextra src/tests/m6_profile.c
# task_for_pid on another process needs the task_for_pid-allow entitlement on iPhone OS 3, even as root.
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # LDID and the other tool locations
[[ -x "$LDID" ]] && "$LDID" "-S$ROOT/src/tests/m6_profile.entitlements" "$OUT/m6_profile"
echo "== 3GS resources of every staged bundle"
"$ROOT/scripts/stage_m6_resources.sh"
if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
  echo "== m6 static checks: skipped (VOT2G_TESTING_OFF=1, bootstrap.sh --testing-off)"
else
  "$ROOT/scripts/m6_static_checks.sh"
fi
