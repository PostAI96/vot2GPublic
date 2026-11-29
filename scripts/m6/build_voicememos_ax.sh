#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 VoiceMemos.axbundle (src/VoiceMemosAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/VoiceMemos.axbundle/VoiceMemos
# and runs scripts/m6/check_voicememos_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=VoiceMemos
LABEL=voicememos_ax
LINK=()
S=src/VoiceMemosAX
SRCS=(
  $S/VoiceMemosAX.m
  $S/VoiceMemosAXViews.m
  $S/VMAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
