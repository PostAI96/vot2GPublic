#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 iTunesStoreUIFramework.axbundle (src/iTunesStoreUIFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/iTunesStoreUIFramework.axbundle/iTunesStoreUIFramework
# and runs scripts/m6/check_itunesstoreuiframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=iTunesStoreUIFramework
LABEL=itunesstoreuiframework_ax
LINK=()
S=src/iTunesStoreUIFrameworkAX
SRCS=(
  $S/iTunesStoreUIFrameworkAX.m
  $S/SUAXEmptyCategories.c
  $S/SUAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
