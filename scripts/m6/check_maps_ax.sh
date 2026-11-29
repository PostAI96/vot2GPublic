#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 Maps.axbundle (scripts/m6/axbundle_check.py).
NAME=Maps
LABEL=maps_ax
HOST=apps/Maps.app/Maps
DUMPS=Maps.h,fw_UIKit.h,fw_Foundation.h,fw_MapKit.h,fw_GMM.h
# Complete: no partial class list and no pending C exports (exact parity).
CLASSES=""
PARTIAL=""
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
