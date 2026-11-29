#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 Stocks.axbundle (src/StocksAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/Stocks.axbundle/Stocks
# and runs scripts/m6/check_stocks_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=Stocks
LABEL=stocks_ax
LINK=()
S=src/StocksAX
SRCS=(
  $S/StocksAX.m
  $S/StocksAXViews.m
  $S/STKAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
