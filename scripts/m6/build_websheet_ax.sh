#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 WebSheet.axbundle (src/WebSheetAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/WebSheet.axbundle/WebSheet
# and runs scripts/m6/check_websheet_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=WebSheet
LABEL=websheet_ax
LINK=()
S=src/WebSheetAX
SRCS=(
  $S/WebSheetAX.m
  $S/WSAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
