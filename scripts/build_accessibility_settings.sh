#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds AccessibilitySettings.bundle's executable (Milestone 3) with scripts/build_local.sh.
# One definition shared by scripts/build_m3.sh (the payload's own, into stage/rootfs, Zoom row
# hidden) and scripts/vot2g/build_zoom.sh (--zoom yes, into build/zoom, with -DVO2G_HIDE_ZOOM=0).
# With no extra flags the build_local.sh call is exactly the one build_m3.sh made before.
#
#   scripts/build_accessibility_settings.sh OUT [--cflag FLAG ...]
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
cd "$ROOT"
[[ $# -ge 1 ]] || { echo "usage: $0 OUT [--cflag FLAG ...]" >&2; exit 64; }
OUT="$1"; shift

S=src/AccessibilitySettings
"$ROOT/scripts/build_local.sh" --type bundle --out "$OUT" \
  --objc --cflag -Wall --cflag -Wextra --ldflag -no_objc_category_merging \
  --framework Foundation --framework UIKit --framework CoreFoundation --framework CoreGraphics \
  --pframework Preferences --pframework SpringBoardServices --pframework GraphicsServices \
  --pframework AXRuntime --pframework UIAccessibility --lib Accessibility \
  --ldflag -exported_symbols_list --ldflag "$ROOT/$S/exports.txt" \
  "$@" \
  $S/AccessibilitySettingsController.m $S/VoiceOverController.m $S/ZoomController.m $S/AXHeaderValueCell.m \
  $S/AccessibilityListController.m $S/TripleClickController.m $S/VoiceOverGestureHelpView.m
