#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of the Braille Screen Input core: builds bsi/tests/test_bsi.c with the core, using this
# machine's own C compiler (not the armv6 one), warnings as errors, with the address and
# undefined-behaviour sanitizers when the compiler has them (BSI_NO_SANITIZE=1 leaves them out),
# and runs it. Needs no phone and no firmware. Ends with "test_bsi: passes=N fails=M"; exits M
# (127 when no host compiler is found).
set -uo pipefail
BSI="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${BSI_OUT:-$BSI/../build/bsi}"
mkdir -p "$OUT"
CC_HOST="${CC_HOST:-}"
if [[ -z $CC_HOST ]]; then
  for c in /usr/bin/clang /usr/bin/cc "$(command -v cc 2>/dev/null)" "$(command -v gcc 2>/dev/null)"; do
    [[ -n $c && -x $c ]] && { CC_HOST="$c"; break; }
  done
fi
[[ -n $CC_HOST ]] || { echo "test_bsi: no host C compiler (set CC_HOST)"; exit 127; }
FLAGS=(-std=c99 -Wall -Wextra -Werror -pedantic -Wshadow -Wconversion -Wno-sign-conversion -O1 -g)
SRCS=("$BSI/tests/test_bsi.c" "$BSI/src/bsi_engine.c" "$BSI/src/bsi_ueb1.c")
SAN=()
if [[ ${BSI_NO_SANITIZE:-0} != 1 ]] && echo 'int main(void){return 0;}' |
  "$CC_HOST" -x c -fsanitize=address,undefined -o "$OUT/san_probe" - 2>/dev/null; then
  SAN=(-fsanitize=address,undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer)
fi
"$CC_HOST" "${FLAGS[@]}" ${SAN[@]+"${SAN[@]}"} -o "$OUT/test_bsi_host" "${SRCS[@]}" ||
  { echo "test_bsi: compiling the host test failed"; exit 1; }
echo "test_bsi: built with $CC_HOST${SAN[0]:+ (address and undefined-behaviour sanitizers)}"
"$OUT/test_bsi_host"
