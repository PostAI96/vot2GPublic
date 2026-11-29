#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 iTunesStoreUIFramework.axbundle (scripts/m6/axbundle_check.py).
NAME=iTunesStoreUIFramework
LABEL=itunesstoreuiframework_ax
HOST=
DUMPS=fw_iTunesStoreUI.h,fw_iTunesStore.h,MobileStore.h,AppStore.h,fw_UIKit.h,fw_Foundation.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
# A framework bundle loads into the processes that have its framework loaded.
EXTRA_TBD=sdk/tbd/System/Library/PrivateFrameworks/iTunesStoreUI.framework/iTunesStoreUI.tbd,sdk/tbd/System/Library/PrivateFrameworks/iTunesStore.framework/iTunesStore.tbd
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
