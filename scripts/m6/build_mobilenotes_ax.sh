#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MobileNotes.axbundle (src/MobileNotesAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileNotes.axbundle/MobileNotes
# and runs scripts/m6/check_mobilenotes_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MobileNotes
LABEL=mobilenotes_ax
LINK=()
S=src/MobileNotesAX
SRCS=(
  $S/MobileNotesAX.m
  $S/MobileNotesAXViews.m
  $S/NOTESAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
