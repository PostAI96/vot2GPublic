#!/usr/bin/env bash
# Builds the VOT2G Milestone 5 armv6 SpringBoard.axbundle binary (src/SpringBoardAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard
# The binary only: the coordinator stages the 3GS Info.plist, .lproj folders and png files.
#
# Linking follows the 3GS bundle (otool -L: GraphicsServices, libgcc_s, libSystem only). Everything
# else (libobjc, Foundation, UIKit, QuartzCore, CoreGraphics, UIAccessibility, AXRuntime,
# libAccessibility) stays an undefined symbol that dyld resolves by flat lookup inside SpringBoard:
# --no-libobjc plus -undefined dynamic_lookup. ld-classic warns once that dynamic_lookup is
# deprecated on iOS; that is expected. -no_objc_category_merging keeps the 58 categories separate,
# as on the 3GS (projectRules.md, Milestone 3 tooling).
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# VOT2G_SBAX_TRIPLE_HOME_WITHOUT_VOT (default 1): while vot is not capturing (capture mode 0: not yet
# connected, crashed, or failing its AX registration), still let the M3 TripleHomeController see every
# event, exactly as its own tap does without this bundle, so Triple-click Home stays a working off
# switch. 0 builds the unmodified 3GS behaviour (mode 0 passes everything through and Triple-click
# Home is dead until vot captures again). Coordinator's choice for the first phone test; see
# analysis/m5_notes_springboard_ax.md.
# Then runs scripts/m5/check_springboard_ax.sh unless VOT2G_NO_CHECK=1.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
REL="System/Library/AccessibilityBundles/SpringBoard.axbundle"
OUT="$ROOT/stage/rootfs/$REL/SpringBoard"
LOG_DIR="$ROOT/build/m5/sbax"
mkdir -p "$(dirname "$OUT")" "$LOG_DIR"

S=src/SpringBoardAX
# Link order follows the 3GS __text layout, so the class list comes out in the 3GS order.
SRCS=(
  $S/SBAXSpringBoard.m
  $S/SBVoiceOverTouchConnection.m
  $S/SBAXGlue.m
  $S/SBAXIconsAndStatusBar.m
  $S/SBAXVOTViews.m
  $S/SBAXStatusBarAndAlerts.m
  $S/SBAXInspector.m
  $S/SBAXAlertsAndAway.m
  $S/SBAXLockAndHome.m
  $S/SBAXTrace.m
)
present=()
for f in "${SRCS[@]}"; do
  [[ -f "$f" ]] && present+=("$f")
done

TRIPLE="${VOT2G_SBAX_TRIPLE_HOME_WITHOUT_VOT:-1}"
echo "== SpringBoard.axbundle/SpringBoard (${#present[@]} sources, SBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT=$TRIPLE)"
"$BUILD" --type bundle --out "$OUT" --objc --no-libobjc \
  --cflag -Wall --cflag -Wextra --cflag "-DSBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT=$TRIPLE" \
  --pframework GraphicsServices \
  --ldflag -undefined --ldflag dynamic_lookup \
  --ldflag -no_objc_category_merging \
  "${present[@]}" 2>&1 | tee "$LOG_DIR/build.log"
status=${PIPESTATUS[0]}
if [[ $status -ne 0 ]]; then
  echo "build_springboard_ax.sh: build failed ($status)" >&2
  exit $status
fi
warnings=$(grep -c "warning:" "$LOG_DIR/build.log" || true)
dl=$(grep -c "dynamic_lookup is deprecated" "$LOG_DIR/build.log" || true)
echo "== warnings: $warnings total ($dl of them the expected ld 'dynamic_lookup is deprecated' note)"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m5/check_springboard_ax.sh"
fi
