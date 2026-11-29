#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 AppStore.axbundle (src/AppStoreAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/AppStore.axbundle/AppStore
# and runs scripts/m6/check_appstore_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=AppStore
LABEL=appstore_ax
LINK=()
S=src/AppStoreAX
SRCS=(
  $S/AppStoreAX.m
  $S/AppStoreAXViews.m
  $S/ASAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
