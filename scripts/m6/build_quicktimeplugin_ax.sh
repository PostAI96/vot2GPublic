#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 QuickTime Plugin.axbundle (src/QuickTime PluginAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/QuickTime Plugin.axbundle/QuickTime Plugin
# and runs scripts/m6/check_quicktimeplugin_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME="QuickTime Plugin"
LABEL=quicktimeplugin_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/QuickTimePluginAX
SRCS=(
  $S/QuickTimePluginAX.m
  $S/QTPAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
