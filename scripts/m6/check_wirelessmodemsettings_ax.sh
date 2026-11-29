#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Static checks for the VOT2G Milestone 6 armv6 WirelessModemSettings.axbundle (scripts/m6/axbundle_check.py).
NAME=WirelessModemSettings
LABEL=wirelessmodemsettings_ax
HOST=bundles/WirelessModemSettings.bundle/WirelessModemSettings
DUMPS=WirelessModemSettings.h,fw_Preferences.h,fw_UIKit.h,fw_Foundation.h
# Partial port: the ported classes and Class(Category)s, and the C exports not yet ported.
# Both empty once the bundle is complete (exact parity then).
CLASSES=""
PARTIAL=""
# A Settings pane loads into Settings (Preferences.framework).
EXTRA_TBD=sdk/tbd/System/Library/PrivateFrameworks/Preferences.framework/Preferences.tbd
PENDING=""
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_check_lib.sh"
