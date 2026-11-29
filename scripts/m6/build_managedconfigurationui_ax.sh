#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 ManagedConfigurationUI.axbundle (src/ManagedConfigurationUIAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/ManagedConfigurationUI.axbundle/ManagedConfigurationUI
# and runs scripts/m6/check_managedconfigurationui_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=ManagedConfigurationUI
LABEL=managedconfigurationui_ax
LINK=()
S=src/ManagedConfigurationUIAX
SRCS=(
  $S/ManagedConfigurationUIAX.m
  $S/MCUIAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
