#!/usr/bin/env bash
# Builds the VOT2G UIKit.axbundle for armv6, the whole 3GS bundle since Milestone 6 (Milestone 5 core,
# text and keyboard; Milestone 6 tables, web and PDF, pickers and media):
#   stage/rootfs/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit
# Binary only: the coordinator stages the 3GS Info.plist and .lproj folders next to it.
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Then run scripts/m5/check_uikit_ax.sh for the static checks.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUNDLE_REL="System/Library/AccessibilityBundles/UIKit.axbundle"
OUT="$ROOT/stage/rootfs/$BUNDLE_REL/UIKit"
LOG="$ROOT/build/m6/uikitax/build.log"
mkdir -p "$(dirname "$OUT")" "$(dirname "$LOG")"

S=src/UIKitAX
SRCS=(
  $S/UIKAXDebug.m
  $S/UIAccessibilityBundle.m
  $S/UIApplicationAccessibility.m
  $S/UIViewAccessibility.m
)
# Family files: Milestone 5 (core, text, keyboard), then Milestone 6 (tables, web and PDF, pickers
# and media). All are required.
for f in UIKAXScrollAndWindows.m UIKAXElements.m UIKAXNavigation.m UIKAXControls.m UIKAXAlertsAndImages.m \
         UIKAXText.m UIKAXKeyboard.m UIKAXTableShared.m UIKAXTableCells.m UIKAXTableViews.m UIKAXWeb.m \
         UIKAXPickersAndMedia.m UIKAXEmptyCategories.c; do
  [[ -f "$S/$f" ]] || { echo "missing $S/$f" >&2; exit 1; }
  SRCS+=("$S/$f")
done

# VOT2G_SECURE_CHARACTER=1: SecureCharacter, the iPad's 3.2 secure text entry sound announcement
# (src/include/VOT2GSecureCharacter.h; build vot with it too). check_uikit_ax.sh then allows what
# scripts/m5/securecharacter_allow_uikit.txt lists. Without it the bundle is the exact 3GS port.
FLAGS=()
if [[ ${VOT2G_SECURE_CHARACTER:-0} == 1 ]]; then
  FLAGS+=(--cflag -DVOT2G_SECURE_CHARACTER=1)
  echo "== SecureCharacter: on (VOT2G_SECURE_CHARACTER=1)"
fi

# The 3GS bundle links exactly these 13 libraries (otool -L); WebCore (WebThreadLock) and libicucore
# (uscript_getScript) are used by the web and PDF code.
"$ROOT/scripts/build_local.sh" --type bundle --out "$OUT" --objc \
  --cflag -Wall --cflag -Wextra --ldflag -no_objc_category_merging ${FLAGS[@]+"${FLAGS[@]}"} \
  --framework Foundation --pframework GraphicsServices --framework CoreGraphics --framework CoreFoundation \
  --pframework UIAccessibility --framework QuartzCore --framework UIKit --pframework WebCore \
  --pframework AXRuntime --lib icucore.A \
  "${SRCS[@]}" 2>&1 | tee "$LOG"
echo "warnings: $(grep -c 'warning:' "$LOG" || true)"
