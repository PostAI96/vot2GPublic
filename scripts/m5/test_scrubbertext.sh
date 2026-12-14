#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G: host test of which texts of an element the rotor's Characters and Words walk
# (src/VoiceOverTouch/VOTScrubberText.h): builds src/tests/test_scrubbertext.c with this machine's own
# compiler (not the armv6 one) and runs it. Needs no phone and no firmware.
# Ends with "test_scrubbertext: fails=N"; exits N (127 when no host compiler is found).
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
OUT="$ROOT/build/m5"
mkdir -p "$OUT"
CC_HOST="${CC_HOST:-}"
if [[ -z $CC_HOST ]]; then
  for c in /usr/bin/clang /usr/bin/cc "$(command -v cc 2>/dev/null)" "$(command -v gcc 2>/dev/null)"; do
    [[ -n $c && -x $c ]] && { CC_HOST="$c"; break; }
  done
fi
[[ -n $CC_HOST ]] || { echo "test_scrubbertext: no host C compiler (set CC_HOST)"; exit 127; }
"$CC_HOST" -std=c99 -Wall -Wextra -Werror -O1 -o "$OUT/test_scrubbertext_host" "$ROOT/src/tests/test_scrubbertext.c" \
  || { echo "test_scrubbertext: compiling the host test failed"; exit 1; }
"$OUT/test_scrubbertext_host"
