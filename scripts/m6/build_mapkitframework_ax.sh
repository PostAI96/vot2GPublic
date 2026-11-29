#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MapKitFramework.axbundle (src/MapKitFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MapKitFramework.axbundle/MapKitFramework
# and runs scripts/m6/check_mapkitframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MapKitFramework
LABEL=mapkitframework_ax
LINK=()
S=src/MapKitFrameworkAX
SRCS=(
  $S/MapKitFrameworkAX.m
  $S/MKAXEmptyCategories.c
  $S/MKAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
