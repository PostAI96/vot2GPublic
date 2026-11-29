#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 AirPortSettings.axbundle (src/AirPortSettingsAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/AirPortSettings.axbundle/AirPortSettings
# and runs scripts/m6/check_airportsettings_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=AirPortSettings
LABEL=airportsettings_ax
LINK=()
S=src/AirPortSettingsAX
SRCS=(
  $S/AirPortSettingsAX.m
  $S/APSAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
