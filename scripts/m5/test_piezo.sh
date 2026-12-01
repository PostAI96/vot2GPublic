#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of the iPod touch 1G piezo earcons (VOT2G_PIEZO_EARCONS=1; src/VoiceOverTouch/VOT2GPiezo.{h,m}).
# Needs no device and no firmware: a host clang with Foundation (macOS). Builds src/tests/test_piezo.m,
# which includes vot's own VOT2GPiezo.m with the IOKit calls recorded, against the committed dictionary
# scripts/earcons/VoiceOverBuzzToneSequences.plist, and runs it three ways: with the buzzer, without a
# "buzzer" service, and with every call refused. Ends with "test_piezo: N passed, M failed"; exits M>0.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
OUT="$ROOT/build/m5/test_piezo"
mkdir -p "$OUT"
CC_HOST="${CC_HOST:-/usr/bin/clang}"
[[ -x $CC_HOST ]] || { echo "test_piezo: no host clang (set CC_HOST)"; exit 127; }
DICT="$ROOT/scripts/earcons/VoiceOverBuzzToneSequences.plist"
[[ -f $DICT ]] || { echo "test_piezo: no dictionary at $DICT"; exit 1; }
"$CC_HOST" -fobjc-arc -fno-objc-arc -Wall -Wextra -Werror -Wno-deprecated-declarations -O1 \
  -DVOT2G_PIEZO_EARCONS=1 -DVOT2G_PIEZO_TEST_DICTIONARY="\"$DICT\"" \
  -o "$OUT/test_piezo" "$ROOT/src/tests/test_piezo.m" -framework Foundation -framework CoreFoundation \
  || { echo "test_piezo: compiling the host test failed"; exit 1; }
P=0; F=0
for mode in "" nobuzzer refused; do
  out="$("$OUT/test_piezo" $mode 2>&1)"; rc=$?
  echo "$out"
  P=$((P + $(echo "$out" | grep -c '^PASS'))); F=$((F + $(echo "$out" | grep -c '^FAIL')))
  [[ $rc == 0 ]] || [[ $(echo "$out" | grep -c '^FAIL') -gt 0 ]] || F=$((F + 1))
done
echo "test_piezo: $P passed, $F failed"
exit $(( F > 0 ? 1 : 0 ))
