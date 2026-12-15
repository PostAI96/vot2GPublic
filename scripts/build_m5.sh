#!/usr/bin/env bash
# Builds VOT2G Milestone 5 (the touch layer) for armv6, then runs scripts/m5_static_checks.sh:
#   stage/rootfs/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard  (scripts/m5/build_springboard_ax.sh)
#   stage/rootfs/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit              (scripts/m5/build_uikit_ax.sh)
#   stage/rootfs/System/Library/AccessibilityBundles/TelephonyUIFramework.axbundle/... (scripts/m5/build_telephonyui_ax.sh)
#   stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot + build/m5/test_m4 (scripts/m5/build_vot.sh)
#   build/m5/test_m5 (the phone test) and build/m5/votctl,
# and stages the bundles' 3GS resources (scripts/stage_m5_resources.sh; Apple's files, gitignored).
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) builds the same and skips the static checks.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"
BUILD="$ROOT/scripts/build_local.sh"
OUT="$ROOT/build/m5"
mkdir -p "$OUT"

echo "== SpringBoard.axbundle"; "$ROOT/scripts/m5/build_springboard_ax.sh"
echo "== UIKit.axbundle";       "$ROOT/scripts/m5/build_uikit_ax.sh"
echo "== TelephonyUIFramework.axbundle"; "$ROOT/scripts/m5/build_telephonyui_ax.sh"
echo "== vot";                  "$ROOT/scripts/m5/build_vot.sh"

echo "== test_m5"
"$BUILD" --type exec --out "$OUT/test_m5" --objc --cflag -Wall --cflag -Wextra \
  --pframework AXRuntime --framework Foundation --framework CoreFoundation src/tests/test_m5.m

echo "== votctl"
"$BUILD" --type exec --out "$OUT/votctl" --cflag -Wall --cflag -Wextra --lib Accessibility --framework CoreFoundation \
  src/tests/votctl.c

echo "== 3GS resources of the two bundles"
"$ROOT/scripts/stage_m5_resources.sh"

if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
  echo "== m5 static checks: skipped (VOT2G_TESTING_OFF=1, bootstrap.sh --testing-off)"
else
  "$ROOT/scripts/m5_static_checks.sh"
fi
