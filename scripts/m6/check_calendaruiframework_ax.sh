#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 CalendarUIFramework.axbundle (scripts/m6/axbundle_check.py).
NAME=CalendarUIFramework
LABEL=calendaruiframework_ax
HOST=
DUMPS=MobileCal.h,fw_CalendarUI.h,fw_Calendar.h,fw_UIKit.h,fw_Foundation.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
# A framework bundle loads into the processes that have its framework loaded.
EXTRA_TBD=sdk/tbd/System/Library/PrivateFrameworks/CalendarUI.framework/CalendarUI.tbd,sdk/tbd/System/Library/PrivateFrameworks/Calendar.framework/Calendar.tbd
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
