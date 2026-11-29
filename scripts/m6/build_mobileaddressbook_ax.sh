#!/usr/bin/env bash
# Builds the VOT2G Milestone 6 armv6 MobileAddressBook.axbundle binary (src/MobileAddressBookAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileAddressBook.axbundle/MobileAddressBook
# The binary only: the coordinator stages the 3GS Info.plist and .lproj folders.
#
# Linking follows the 3GS bundle (otool -L: UIKit, GraphicsServices, libgcc_s, libSystem): the
# UIApplication class reference binds two-level to UIKit; everything else (libobjc, Foundation)
# stays an undefined symbol that dyld resolves by flat lookup inside the Contacts app: --no-libobjc,
# --framework UIKit --pframework GraphicsServices, plus -undefined dynamic_lookup (ld-classic warns once that
# dynamic_lookup is deprecated on iOS; that is expected). -no_objc_category_merging keeps the
# UIApplication category separate, as on the 3GS.
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Then runs scripts/m6/check_mobileaddressbook_ax.sh unless VOT2G_NO_CHECK=1.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
REL="System/Library/AccessibilityBundles/MobileAddressBook.axbundle"
OUT="$ROOT/stage/rootfs/$REL/MobileAddressBook"
LOG_DIR="$ROOT/build/m6/mobileaddressbookax"
mkdir -p "$(dirname "$OUT")" "$LOG_DIR"

S=src/MobileAddressBookAX
SRCS=(
  $S/MobileAddressBookAX.m
  $S/MobileAddressBookAXTrace.m
)

echo "== MobileAddressBook.axbundle/MobileAddressBook (${#SRCS[@]} sources)"
"$BUILD" --type bundle --out "$OUT" --objc --no-libobjc \
  --framework UIKit --pframework GraphicsServices \
  --cflag -Wall --cflag -Wextra \
  --ldflag -undefined --ldflag dynamic_lookup \
  --ldflag -no_objc_category_merging \
  "${SRCS[@]}" 2>&1 | tee "$LOG_DIR/build.log"
status=${PIPESTATUS[0]}
if [[ $status -ne 0 ]]; then
  echo "build_mobileaddressbook_ax.sh: build failed ($status)" >&2
  exit $status
fi
warnings=$(grep -c "warning:" "$LOG_DIR/build.log" || true)
dl=$(grep -c "dynamic_lookup is deprecated" "$LOG_DIR/build.log" || true)
echo "== warnings: $warnings total ($dl of them the expected ld 'dynamic_lookup is deprecated' note)"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m6/check_mobileaddressbook_ax.sh"
fi
