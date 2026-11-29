#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MediaPlayerFramework.axbundle (src/MediaPlayerFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MediaPlayerFramework.axbundle/MediaPlayerFramework
# and runs scripts/m6/check_mediaplayerframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MediaPlayerFramework
LABEL=mediaplayerframework_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/MediaPlayerFrameworkAX
SRCS=(
  $S/MediaPlayerFrameworkAX.m
  $S/MPFAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
