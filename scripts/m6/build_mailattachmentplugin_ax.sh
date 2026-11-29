#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 MailAttachmentPlugin.axbundle (src/MailAttachmentPluginAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/MailAttachmentPlugin.axbundle/MailAttachmentPlugin
# and runs scripts/m6/check_mailattachmentplugin_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=MailAttachmentPlugin
LABEL=mailattachmentplugin_ax
LINK=(--framework UIKit --pframework GraphicsServices)
S=src/MailAttachmentPluginAX
SRCS=(
  $S/MailAttachmentPluginAX.m
  $S/MAPAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
