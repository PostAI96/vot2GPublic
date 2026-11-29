#!/usr/bin/env bash
# Builds the VOT2G Milestone 6 armv6 MobilePhone.axbundle binary (src/MobilePhoneAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobilePhone.axbundle/MobilePhone
# The binary only: the coordinator stages the 3GS Info.plist and .lproj folders.
#
# Linking follows the 3GS bundle (otool -L: libgcc_s, libSystem only). Everything else (libobjc,
# Foundation, UIKit, UIAccessibility) stays an undefined symbol that dyld resolves by flat lookup
# inside the Phone app: --no-libobjc plus -undefined dynamic_lookup (ld-classic warns once that
# dynamic_lookup is deprecated on iOS; that is expected). -no_objc_category_merging keeps the
# UIApplication category separate, as on the 3GS.
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Then runs scripts/m6/check_mobilephone_ax.sh unless VOT2G_NO_CHECK=1.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
REL="System/Library/AccessibilityBundles/MobilePhone.axbundle"
OUT="$ROOT/stage/rootfs/$REL/MobilePhone"
LOG_DIR="$ROOT/build/m6/mobilephoneax"
mkdir -p "$(dirname "$OUT")" "$LOG_DIR"

S=src/MobilePhoneAX
SRCS=(
  $S/MobilePhoneAXDialer.m
  $S/MobilePhoneAX.m
  $S/MobilePhoneAXLists.m
  $S/MobilePhoneAXTrace.m
)

echo "== MobilePhone.axbundle/MobilePhone (${#SRCS[@]} sources)"
"$BUILD" --type bundle --out "$OUT" --objc --no-libobjc \
  --cflag -Wall --cflag -Wextra \
  --ldflag -undefined --ldflag dynamic_lookup \
  --ldflag -no_objc_category_merging \
  "${SRCS[@]}" 2>&1 | tee "$LOG_DIR/build.log"
status=${PIPESTATUS[0]}
if [[ $status -ne 0 ]]; then
  echo "build_mobilephone_ax.sh: build failed ($status)" >&2
  exit $status
fi
warnings=$(grep -c "warning:" "$LOG_DIR/build.log" || true)
dl=$(grep -c "dynamic_lookup is deprecated" "$LOG_DIR/build.log" || true)
echo "== warnings: $warnings total ($dl of them the expected ld 'dynamic_lookup is deprecated' note)"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m6/check_mobilephone_ax.sh"
fi
