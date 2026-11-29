#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 CalendarUIFramework.axbundle (src/CalendarUIFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/CalendarUIFramework.axbundle/CalendarUIFramework
# and runs scripts/m6/check_calendaruiframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=CalendarUIFramework
LABEL=calendaruiframework_ax
LINK=(--pframework Calendar --pframework CalendarUI)
S=src/CalendarUIFrameworkAX
SRCS=(
  $S/CalendarUIFrameworkAX.m
  $S/CUIAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
