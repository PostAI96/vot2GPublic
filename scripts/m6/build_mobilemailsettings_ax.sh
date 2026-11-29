#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MobileMailSettings.axbundle (src/MobileMailSettingsAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MobileMailSettings.axbundle/MobileMailSettings
# and runs scripts/m6/check_mobilemailsettings_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MobileMailSettings
LABEL=mobilemailsettings_ax
LINK=()
S=src/MobileMailSettingsAX
SRCS=(
  $S/MobileMailSettingsAX.m
  $S/MMSAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
