#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 Weather.axbundle (scripts/m6/axbundle_check.py).
NAME=Weather
LABEL=weather_ax
HOST=apps/Weather.app/Weather
DUMPS=Weather.h,fw_UIKit.h,fw_Foundation.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
