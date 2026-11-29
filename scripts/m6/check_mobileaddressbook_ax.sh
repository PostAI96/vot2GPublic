#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 MobileAddressBook.axbundle binary in stage/rootfs (the whole
# 3GS bundle: AXMobileAddressBookGlue and UIApplication (MobileAddressBookAccessibility)). See
# scripts/m6/tierA_apps_ax_common.sh for what is checked. Ends with
# "=== mobileaddressbook_ax static checks: hard failures = N" and exits N.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=MobileAddressBook
AX_LABEL=mobileaddressbook_ax
AX_LIBS="UIKit GraphicsServices libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/mobileaddressbookax/ref2g/MobileAddressBook}"
appax_run_checks
exit $?
