#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MobileCal.axbundle (src/MobileCalAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileCal.axbundle/MobileCal
# and runs scripts/m6/check_mobilecal_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MobileCal
LABEL=mobilecal_ax
LINK=(--pframework Calendar)
S=src/MobileCalAX
SRCS=(
  $S/MobileCalAX.m
  $S/MobileCalAXViews.m
  $S/MCALAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
