#!/usr/bin/env bash
# shellcheck disable=SC2034  # NAME, LABEL, SRCS, ... are read by the axbundle_*_lib.sh it sources
# Builds the VOT2G Milestone 6 armv6 Calculator.axbundle (src/CalculatorAX/) into
#   stage/rootfs/System/Library/AccessibilityBundles/Calculator.axbundle/Calculator
# and runs scripts/m6/check_calculator_ax.sh. Linking follows the 3GS bundle (otool -L of the 3GS binary);
# see scripts/m6/axbundle_build_lib.sh.
NAME=Calculator
LABEL=calculator_ax
LINK=()
S=src/CalculatorAX
SRCS=(
  $S/CalculatorAX.m
  $S/CalculatorAXKeypad.m
  $S/CALCAXTrace.m
)
source "$(dirname "${BASH_SOURCE[0]}")/axbundle_build_lib.sh"
