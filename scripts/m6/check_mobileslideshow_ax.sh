#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 MobileSlideShow.axbundle (scripts/m6/axbundle_check.py).
NAME=MobileSlideShow
LABEL=mobileslideshow_ax
HOST=apps/MobileSlideShow.app/MobileSlideShow
DUMPS=MobileSlideShow.h,fw_UIKit.h,fw_Foundation.h,fw_PhotoLibrary.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
