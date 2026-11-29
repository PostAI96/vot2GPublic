#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 PublishToMobileMe.axbundle (src/PublishToMobileMeAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/PublishToMobileMe.axbundle/PublishToMobileMe
# and runs scripts/m6/check_publishtomobileme_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=PublishToMobileMe
LABEL=publishtomobileme_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/PublishToMobileMeAX
SRCS=(
  $S/PublishToMobileMeAX.m
  $S/P2MMAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
