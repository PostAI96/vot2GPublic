#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MobileSlideShow.axbundle (src/MobileSlideShowAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileSlideShow.axbundle/MobileSlideShow
# and runs scripts/m6/check_mobileslideshow_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MobileSlideShow
LABEL=mobileslideshow_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/MobileSlideShowAX
SRCS=(
  $S/MobileSlideShowAX.m
  $S/MSSAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
