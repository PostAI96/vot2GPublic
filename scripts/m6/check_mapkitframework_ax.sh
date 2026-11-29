#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 MapKitFramework.axbundle (scripts/m6/axbundle_check.py).
NAME=MapKitFramework
LABEL=mapkitframework_ax
HOST=
DUMPS=Maps.h,fw_MapKit.h,fw_GMM.h,fw_UIKit.h,fw_Foundation.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
# A framework bundle loads into the processes that have its framework loaded (Maps also links GMM).
EXTRA_TBD=sdk/tbd/System/Library/Frameworks/MapKit.framework/MapKit.tbd,sdk/tbd/System/Library/PrivateFrameworks/GMM.framework/GMM.tbd
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
