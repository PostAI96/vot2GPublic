#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MobileStore.axbundle (src/MobileStoreAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileStore.axbundle/MobileStore
# and runs scripts/m6/check_mobilestore_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MobileStore
LABEL=mobilestore_ax
LINK=()
S=src/MobileStoreAX
SRCS=(
  $S/MobileStoreAX.m
  $S/MobileStoreAXViews.m
  $S/MSTOREAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
