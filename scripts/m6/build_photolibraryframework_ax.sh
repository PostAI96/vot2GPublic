#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 PhotoLibraryFramework.axbundle (src/PhotoLibraryFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/PhotoLibraryFramework.axbundle/PhotoLibraryFramework
# and runs scripts/m6/check_photolibraryframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=PhotoLibraryFramework
LABEL=photolibraryframework_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/PhotoLibraryFrameworkAX
SRCS=(
  $S/PhotoLibraryFrameworkAX.m
  $S/PLAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
