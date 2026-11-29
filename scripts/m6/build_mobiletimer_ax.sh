#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MobileTimer.axbundle (the Clock app; src/MobileTimerAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileTimer.axbundle/MobileTimer
# and runs scripts/m6/check_mobiletimer_ax.sh. Linking follows the 3GS bundle (otool -L: UIKit,
# libgcc_s, libSystem); see scripts/m6/axbundle_build_lib.sh.
NAME=MobileTimer
LABEL=mobiletimer_ax
LINK=(--framework UIKit)
S=src/MobileTimerAX
SRCS=(
  $S/MobileTimerAX.m
  $S/MobileTimerAXViews.m
  $S/MTAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
