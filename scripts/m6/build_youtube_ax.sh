#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 YouTube.axbundle (src/YouTubeAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/YouTube.axbundle/YouTube
# and runs scripts/m6/check_youtube_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=YouTube
LABEL=youtube_ax
LINK=()
S=src/YouTubeAX
SRCS=(
  $S/YouTubeAX.m
  $S/YouTubeAXViews.m
  $S/YTAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
