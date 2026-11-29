#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 MobileStore.axbundle (the whole 3GS bundle). Tier B
# completion (second worker): uses scripts/m6/tierA_apps_ax_common.sh (see there for what is checked),
# because the first worker's axbundle_check.py has no way to say that
#   - two of the 3GS bundle's safe categories (MSTrackCellContentsAccessibility,
#     MSAlbumPropertiesViewAccessibility) target classes the 2G MobileStore lacks; the 3GS glue never
#     installs either of them (its +accessibilityInitializeBundle installs the other 14), so they are
#     carried for parity and never touch a class (and _itemCountsLabel is read only by the second);
#   - _accessibilityContentLanguage is answered on the 3GS by iTunesStoreUIFramework.axbundle's
#     UIApplication category, not by the app.
# Ends with "=== mobilestore_ax static checks: hard failures = N".
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=MobileStore
AX_LABEL=mobilestore_ax
AX_LIBS="libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/tierb_ref2g/apps/MobileStore.app/MobileStore}"
AX_KNOWN_MISSING="MSTrackCellContents=not in the 2G MobileStore, and the 3GS glue never installs MSTrackCellContentsAccessibility;MSAlbumPropertiesView=not in the 2G MobileStore, and the 3GS glue never installs MSAlbumPropertiesViewAccessibility"
AX_DEAD_KEYS="_itemCountsLabel=MSAlbumPropertiesViewAccessibility (never installed, MSAlbumPropertiesView is not in the 2G MobileStore)"
AX_PROVIDED_KEYS="_accessibilityContentLanguage=iTunesStoreUIFramework"
appax_run_checks
exit $?
