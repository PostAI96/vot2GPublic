#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 AddressBookUIFramework.axbundle (src/AddressBookUIFrameworkAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/AddressBookUIFramework.axbundle/AddressBookUIFramework
# and runs scripts/m6/check_addressbookuiframework_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=AddressBookUIFramework
LABEL=addressbookuiframework_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/AddressBookUIFrameworkAX
SRCS=(
  $S/AddressBookUIFrameworkAX.m
  $S/ABUIAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
