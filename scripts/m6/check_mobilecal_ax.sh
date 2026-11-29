#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 MobileCal.axbundle (the whole 3GS bundle). Tier B
# completion (second worker): uses scripts/m6/tierA_apps_ax_common.sh (see there for what is checked),
# because the 3GS category -[CalendarContentViewAccessibility setCurrentView:] is encoded v12@0:4@8 while
# the 2G CalendarContentView method takes an int (v12@0:4i8): one 32-bit register either way, which the
# category forwards unchanged to the app's method before posting LayoutChanged; the first worker's
# axbundle_check.py has no way to accept that. Ends with "=== mobilecal_ax static checks: hard failures = N".
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=MobileCal
AX_LABEL=mobilecal_ax
AX_LIBS="Calendar libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/tierb_ref2g/apps/MobileCal.app/MobileCal}"
AX_ENCODING_OK="-[CalendarContentView setCurrentView:]=same 32-bit register (the 2G passes an int view type), forwarded unchanged to super"
appax_run_checks
exit $?
