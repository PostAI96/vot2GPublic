#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 6 armv6 MobileMusicPlayer.axbundle binary in stage/rootfs. See
# scripts/m6/tierA_apps_ax_common.sh for what is checked. Ends with
# "=== mobilemusicplayer_ax static checks: hard failures = N" and exits N.
#
# The whole 3GS bundle.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/scripts/m6/tierA_apps_ax_common.sh"
AX_NAME=MobileMusicPlayer
AX_LABEL=mobilemusicplayer_ax
AX_LIBS="libgcc_s.1.dylib libSystem.B.dylib"
AX_HOST="${AX_HOST_2G:-$ROOT/build/m6/mobilemusicplayerax/ref2g/MobileMusicPlayer}"
# Target classes absent on the 2G that are absent from the 3GS 3.1.3 iPod app and the 3GS dyld cache
# too (grep -c of both: 0), so the 3GS categories were dead there as well; installCategoryOnClassNamed:
# logs and returns for them.
AX_KNOWN_MISSING="MusicAlbumCell=not in the 3GS iPod app or 3GS cache either (a dead category on the 3GS too);NowPlayingAlbumBackCell=not in the 3GS iPod app or 3GS cache either (a dead category on the 3GS too)"
appax_run_checks
exit $?
