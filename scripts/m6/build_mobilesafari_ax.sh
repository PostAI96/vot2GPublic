#!/usr/bin/env bash
# Builds the VOT2G Milestone 6 armv6 MobileSafari.axbundle binary (src/MobileSafariAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileSafari.axbundle/MobileSafari
# The binary only: the coordinator stages the 3GS Info.plist and .lproj folders.
#
# Linking follows the 3GS bundle (otool -L: UIKit, GraphicsServices, libgcc_s, libSystem): what
# UIKit exports on the 2G binds two-level to UIKit; everything else (libobjc, Foundation,
# UIAccessibility, ...) stays an undefined symbol that dyld resolves by flat lookup inside
# Safari: --no-libobjc, --framework UIKit --pframework GraphicsServices, plus -undefined dynamic_lookup (ld-classic warns once that
# dynamic_lookup is deprecated on iOS; that is expected). -no_objc_category_merging keeps the
# categories separate, as on the 3GS.
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Then runs scripts/m6/check_mobilesafari_ax.sh unless VOT2G_NO_CHECK=1.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
REL="System/Library/AccessibilityBundles/MobileSafari.axbundle"
OUT="$ROOT/stage/rootfs/$REL/MobileSafari"
LOG_DIR="$ROOT/build/m6/mobilesafariax"
mkdir -p "$(dirname "$OUT")" "$LOG_DIR"

S=src/MobileSafariAX
SRCS=(
  $S/MobileSafariAXViews.m
  $S/MobileSafariAX.m
  $S/MobileSafariAXChrome.m
  $S/MobileSafariAXTrace.m
)

echo "== MobileSafari.axbundle/MobileSafari (${#SRCS[@]} sources)"
"$BUILD" --type bundle --out "$OUT" --objc --no-libobjc \
  --framework UIKit --pframework GraphicsServices \
  --cflag -Wall --cflag -Wextra \
  --ldflag -undefined --ldflag dynamic_lookup \
  --ldflag -no_objc_category_merging \
  "${SRCS[@]}" 2>&1 | tee "$LOG_DIR/build.log"
status=${PIPESTATUS[0]}
if [[ $status -ne 0 ]]; then
  echo "build_mobilesafari_ax.sh: build failed ($status)" >&2
  exit $status
fi
warnings=$(grep -c "warning:" "$LOG_DIR/build.log" || true)
dl=$(grep -c "dynamic_lookup is deprecated" "$LOG_DIR/build.log" || true)
echo "== warnings: $warnings total ($dl of them the expected ld 'dynamic_lookup is deprecated' note)"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m6/check_mobilesafari_ax.sh"
fi
