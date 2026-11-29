#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 MobileTimer.axbundle (scripts/m6/axbundle_check.py).
NAME=MobileTimer
LABEL=mobiletimer_ax
HOST=apps/MobileTimer.app/MobileTimer
DUMPS=MobileTimer.h,fw_UIKit.h,fw_Foundation.h
# Partial port (Milestone 6 step 1: glue and the app-level label); empty once complete.
CLASSES=""
PARTIAL=""
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
