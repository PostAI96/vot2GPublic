#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 Preferences.axbundle binary in stage/rootfs. See
# scripts/m6/tierA_apps_ax_common.sh for what is checked. Ends with
# "=== preferences_ax static checks: hard failures = N" and exits N.
#
# The whole 3GS bundle.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=Preferences
AX_LABEL=preferences_ax
AX_LIBS="UIKit GraphicsServices libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/preferencesax/ref2g/Preferences}"
appax_run_checks
exit $?
