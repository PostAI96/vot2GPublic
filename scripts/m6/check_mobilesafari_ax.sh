#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 MobileSafari.axbundle binary in stage/rootfs. See
# scripts/m6/tierA_apps_ax_common.sh for what is checked. Ends with
# "=== mobilesafari_ax static checks: hard failures = N" and exits N.
#
# The whole 3GS bundle.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=MobileSafari
AX_LABEL=mobilesafari_ax
AX_LIBS="UIKit GraphicsServices libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/mobilesafariax/ref2g/MobileSafari}"
appax_run_checks
exit $?
