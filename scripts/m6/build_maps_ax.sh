#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 Maps.axbundle (src/MapsAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/Maps.axbundle/Maps
# and runs scripts/m6/check_maps_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=Maps
LABEL=maps_ax
LINK=(--pframework GMM --framework MapKit)
S=src/MapsAX
SRCS=(
  $S/MapsAX.m
  $S/MAPSAXEmptyCategories.c
  $S/MAPSAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
