#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 ChatKitFramework.axbundle (scripts/m6/axbundle_check.py).
NAME=ChatKitFramework
LABEL=chatkitframework_ax
HOST=
DUMPS=fw_ChatKit.h,fw_UIKit.h,fw_Foundation.h,fw_MessageUI.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
# CKTextView is in neither the 2G ChatKit (dyld cache strings) nor the 2G MobileSMS executable.
ABSENT_ON_2G=CKTextView
# A framework bundle loads into the processes that have its framework loaded.
EXTRA_TBD=sdk/tbd/System/Library/PrivateFrameworks/ChatKit.framework/ChatKit.tbd
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
