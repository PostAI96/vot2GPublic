#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Compile-only check of the Braille Screen Input core for the original iPhone: builds bsi/src/*.c
# with the repository's armv6 compiler and the flags of scripts/build_local.sh (armv6-apple-ios3.1.3,
# ARM mode, -Os, no system headers), warnings as errors, then checks each object is an armv6 Mach-O
# and lists what it needs from outside. Allowed from outside: memcpy and memset only (the compiler
# may emit them for struct copies; every C library, libSystem included, has them), no division
# helpers. Outside this repository, CLANG (or PATH) is used. Exits with the number of failures.
set -uo pipefail
BSI="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$BSI/.." && pwd)"
if [[ -f $ROOT/scripts/tool_paths.sh ]]; then
  # shellcheck source=/dev/null
  source "$ROOT/scripts/tool_paths.sh"
fi
CLANG="${CLANG:-clang}"
OUT="${BSI_OUT:-$ROOT/build/bsi}/armv6"
mkdir -p "$OUT"
FLAGS=(--target=armv6-apple-ios3.1.3 -nostdlibinc -marm -Os -fno-stack-protector
  -std=c99 -Wall -Wextra -Werror -pedantic)
NM="$(dirname "$CLANG")/llvm-nm"; [[ -x $NM ]] || NM=nm
OTOOL="$(command -v otool 2>/dev/null || command -v llvm-otool 2>/dev/null || true)"
fails=0
echo "check_armv6: $CLANG ${FLAGS[*]}"
for src in "$BSI"/src/*.c; do
  obj="$OUT/$(basename "${src%.c}").o"
  if ! "$CLANG" "${FLAGS[@]}" -c "$src" -o "$obj"; then
    echo "FAIL compile $(basename "$src")"; fails=$((fails + 1)); continue
  fi
  hdr=""
  [[ -n $OTOOL ]] && hdr="$("$OTOOL" -hv "$obj" | tail -1 | awk '{print $1, $2, $3, $5}')"
  if [[ $hdr == *"ARM V6"* ]]; then
    echo "PASS $(basename "$obj"): $hdr, $(wc -c < "$obj" | tr -d ' ') bytes"
  else
    echo "FAIL $(basename "$obj") is not an armv6 object: ${hdr:-$(file -b "$obj")}"; fails=$((fails + 1))
  fi
  undef="$("$NM" -u "$obj" 2>/dev/null | awk '{print $NF}' | sort -u | tr '\n' ' ')"
  bad="$(for s in $undef; do [[ $s =~ ^_(memcpy|memset|bsi__[a-z_]+)$ ]] || printf '%s ' "$s"; done)"
  echo "     needs from outside: ${undef:-nothing}"
  if [[ -n $bad ]]; then
    echo "FAIL $(basename "$obj") needs symbols from outside the core: $bad"; fails=$((fails + 1))
  fi
done
echo "check_armv6: fails=$fails"
exit $fails
