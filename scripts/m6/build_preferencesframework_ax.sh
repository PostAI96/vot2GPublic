#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 PreferencesFramework.axbundle (src/PreferencesFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/PreferencesFramework.axbundle/PreferencesFramework
# and runs scripts/m6/check_preferencesframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=PreferencesFramework
LABEL=preferencesframework_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/PreferencesFrameworkAX
SRCS=(
  $S/PreferencesFrameworkAX.m
  $S/PFAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
