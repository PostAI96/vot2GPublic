#!/usr/bin/env bash
# Builds the VOT2G Milestone 6 armv6 MobileSMS.axbundle binary (src/MobileSMSAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileSMS.axbundle/MobileSMS
# The binary only: the coordinator stages the 3GS Info.plist and .lproj folders.
#
# Linking follows the 3GS bundle (otool -L: libgcc_s, libSystem only). Everything else (libobjc,
# Foundation, UIKit, UIAccessibility) stays an undefined symbol that dyld resolves by flat lookup
# inside the Messages app: --no-libobjc plus -undefined dynamic_lookup (ld-classic warns once that
# dynamic_lookup is deprecated on iOS; that is expected). -no_objc_category_merging keeps the
# UIApplication category separate, as on the 3GS.
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Then runs scripts/m6/check_mobilesms_ax.sh unless VOT2G_NO_CHECK=1.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
REL="System/Library/AccessibilityBundles/MobileSMS.axbundle"
OUT="$ROOT/stage/rootfs/$REL/MobileSMS"
LOG_DIR="$ROOT/build/m6/mobilesmsax"
mkdir -p "$(dirname "$OUT")" "$LOG_DIR"

S=src/MobileSMSAX
SRCS=(
  $S/MobileSMSAX.m
  $S/MobileSMSAXTrace.m
)

echo "== MobileSMS.axbundle/MobileSMS (${#SRCS[@]} sources)"
"$BUILD" --type bundle --out "$OUT" --objc --no-libobjc \
  --cflag -Wall --cflag -Wextra \
  --ldflag -undefined --ldflag dynamic_lookup \
  --ldflag -no_objc_category_merging \
  "${SRCS[@]}" 2>&1 | tee "$LOG_DIR/build.log"
status=${PIPESTATUS[0]}
if [[ $status -ne 0 ]]; then
  echo "build_mobilesms_ax.sh: build failed ($status)" >&2
  exit $status
fi
warnings=$(grep -c "warning:" "$LOG_DIR/build.log" || true)
dl=$(grep -c "dynamic_lookup is deprecated" "$LOG_DIR/build.log" || true)
echo "== warnings: $warnings total ($dl of them the expected ld 'dynamic_lookup is deprecated' note)"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m6/check_mobilesms_ax.sh"
fi
