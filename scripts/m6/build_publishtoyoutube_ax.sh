#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 PublishToYouTube.axbundle (src/PublishToYouTubeAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/PublishToYouTube.axbundle/PublishToYouTube
# and runs scripts/m6/check_publishtoyoutube_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=PublishToYouTube
LABEL=publishtoyoutube_ax
LINK=()
S=src/PublishToYouTubeAX
SRCS=(
  $S/PublishToYouTubeAX.m
  $S/P2YTAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
