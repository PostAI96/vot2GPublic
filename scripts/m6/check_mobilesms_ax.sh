#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 MobileSMS.axbundle binary in stage/rootfs (the whole
# 3GS bundle: AXMobileSMSGlue and UIApplication (MobileSMSAccessibility)). See
# scripts/m6/tierA_apps_ax_common.sh for what is checked. Ends with
# "=== mobilesms_ax static checks: hard failures = N" and exits N.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=MobileSMS
AX_LABEL=mobilesms_ax
AX_LIBS="libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/mobilesmsax/ref2g/MobileSMS}"
appax_run_checks
exit $?
