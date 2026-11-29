#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 WirelessModemSettings.axbundle (src/WirelessModemSettingsAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/WirelessModemSettings.axbundle/WirelessModemSettings
# and runs scripts/m6/check_wirelessmodemsettings_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=WirelessModemSettings
LABEL=wirelessmodemsettings_ax
LINK=()
S=src/WirelessModemSettingsAX
SRCS=(
  $S/WirelessModemSettingsAX.m
  $S/WMSAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
