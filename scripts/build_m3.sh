#!/usr/bin/env bash
# Builds VOT2G Milestone 3 for armv6 into stage/rootfs and build/:
#   UIAccessibility.framework, AccessibilitySettingsLoader.bundle, AccessibilitySettings.bundle,
#   their Info.plists, sdk/tbd_vo2g/.../UIAccessibility.tbd, and build/m3/test_m3.
# Then runs the static checks (scripts/m3_static_checks.sh).
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Info.plists: Stephen's 3GS copies under vot/3gs_3.1.3 are used when present (exact Apple files);
# otherwise the VOT2G-authored ones in src/<component>/Info.plist (same keys, see projectRules.md).
# VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) builds the same and skips the static checks.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
STAGE="$ROOT/stage/rootfs"
OUT="$ROOT/build/m3"
REF="$ROOT/vot/3gs_3.1.3"
mkdir -p "$OUT"

UIA_REL="System/Library/PrivateFrameworks/UIAccessibility.framework"
LOADER_REL="System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle"
SETTINGS_REL="System/Library/PreferenceBundles/AccessibilitySettings.bundle"
mkdir -p "$STAGE/$UIA_REL" "$STAGE/$LOADER_REL" "$STAGE/$SETTINGS_REL"

COMMON=(--objc --cflag -Wall --cflag -Wextra --ldflag -no_objc_category_merging)

echo "== UIAccessibility.framework"
S=src/UIAccessibility
"$BUILD" --type dylib --out "$STAGE/$UIA_REL/UIAccessibility" \
  --install-name /$UIA_REL/UIAccessibility "${COMMON[@]}" \
  --framework UIKit --pframework AXRuntime --framework Foundation --framework CoreFoundation \
  --framework CoreGraphics --pframework GraphicsServices --framework QuartzCore \
  $S/UIAConstants.c $S/UIAccessibilityServer.m $S/UIAccessibilityLoader.m $S/NSObjectAccessibility.m \
  $S/UIAccessibilitySafeCategory.m $S/UIAccessibilityElementSuperCategory.m
python3 scripts/gen_vo2g_tbd.py "$STAGE/$UIA_REL/UIAccessibility"

echo "== AccessibilitySettingsLoader.bundle"
S=src/AccessibilitySettingsLoader
"$BUILD" --type bundle --out "$STAGE/$LOADER_REL/AccessibilitySettingsLoader" "${COMMON[@]}" \
  --lib lockdown --pframework VoiceServices --weak-lib Accessibility --framework Foundation --framework UIKit \
  --pframework SpringBoardServices --pframework GraphicsServices --framework CoreGraphics --framework CoreFoundation \
  $S/SpeakCorrections.m $S/AccessibilitySettingsLoader.m $S/TripleHomeController.m

echo "== AccessibilitySettings.bundle"
S=src/AccessibilitySettings
"$BUILD" --type bundle --out "$STAGE/$SETTINGS_REL/AccessibilitySettings" "${COMMON[@]}" \
  --framework Foundation --framework UIKit --framework CoreFoundation --framework CoreGraphics \
  --pframework Preferences --pframework SpringBoardServices --pframework GraphicsServices \
  --pframework AXRuntime --pframework UIAccessibility --lib Accessibility \
  --ldflag -exported_symbols_list --ldflag "$ROOT/$S/exports.txt" \
  $S/AccessibilitySettingsController.m $S/VoiceOverController.m $S/ZoomController.m $S/AXHeaderValueCell.m \
  $S/AccessibilityListController.m $S/TripleClickController.m $S/VoiceOverGestureHelpView.m

echo "== test_m3"
"$BUILD" --type exec --out "$OUT/test_m3" --objc --cflag -Wall --cflag -Wextra \
  --pframework UIAccessibility --pframework AXRuntime --lib Accessibility --framework Foundation --framework UIKit \
  --framework CoreFoundation --framework CoreGraphics --pframework GraphicsServices \
  src/tests/test_m3.m

echo "== Info.plists"
stage_plist() { # <rel dir> <src dir>
  if [[ -f "$REF/$1/Info.plist" ]]; then
    cp -f "$REF/$1/Info.plist" "$STAGE/$1/Info.plist"
    echo "  $1/Info.plist <- 3GS copy"
  else
    cp -f "$ROOT/$2/Info.plist" "$STAGE/$1/Info.plist"
    echo "  $1/Info.plist <- $2/Info.plist (VOT2G-authored)"
  fi
  chmod 644 "$STAGE/$1/Info.plist"
}
stage_plist "$UIA_REL" src/UIAccessibility
stage_plist "$LOADER_REL" src/AccessibilitySettingsLoader
stage_plist "$SETTINGS_REL" src/AccessibilitySettings

if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
  echo "== m3 static checks: skipped (VOT2G_TESTING_OFF=1, bootstrap.sh --testing-off)"
else
  "$ROOT/scripts/m3_static_checks.sh"
fi
