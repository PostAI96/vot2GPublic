#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 Weather.axbundle (src/WeatherAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/Weather.axbundle/Weather
# and runs scripts/m6/check_weather_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=Weather
LABEL=weather_ax
LINK=()
S=src/WeatherAX
SRCS=(
  $S/WeatherAX.m
  $S/WeatherAXCityView.m
  $S/WeatherAXControls.m
  $S/WeatherAXEmptyCategories.c
  $S/WXAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
