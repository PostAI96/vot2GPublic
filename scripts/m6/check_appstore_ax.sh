#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 AppStore.axbundle (the whole 3GS bundle). Tier B
# completion (second worker): uses scripts/m6/tierA_apps_ax_common.sh (see there for what is checked),
# because one key the categories read, _accessibilityContentLanguage, is answered on the 3GS by
# iTunesStoreUIFramework.axbundle's UIApplication category, not by the app (the first worker's
# axbundle_check.py has no way to say so). Ends with "=== appstore_ax static checks: hard failures = N".
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=AppStore
AX_LABEL=appstore_ax
AX_LIBS="libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/tierb_ref2g/apps/AppStore.app/AppStore}"
AX_PROVIDED_KEYS="_accessibilityContentLanguage=iTunesStoreUIFramework"
appax_run_checks
exit $?
