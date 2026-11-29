# Shared body of the VOT2G Milestone 6 Tier A app-bundle check scripts (scripts/m6/check_<name>_ax.sh).
# Source it, set the variables below, then call appax_run_checks; it prints PASS/FAIL/INFO lines and
# "=== <label> static checks: hard failures = N", and returns N.
#
#   AX_NAME        bundle / executable name (MobileSMS)
#   AX_LABEL       report label (mobilesms_ax)
#   AX_LIBS        the 3GS bundle's linked libraries, basenames (otool -L)
#   AX_HOST        the stock 2G app executable (copied out of vot/incoming/2g_3.1.3_root.dmg)
#   AX_CLASSES     optional m3_parity --classes list (partial port)
#   AX_PARTIAL     optional m3_parity --partial-classes list
#   AX_KNOWN_MISSING  optional "Class=reason;..." for target classes absent on the 2G (INFO, not FAIL)
#   AX_DEAD_KEYS      optional "key=reason;..." for keys read only by such a never-installed category (INFO)
#   AX_IS_PARTIAL  1 while the bundle is a partial port (exports / strings / imports may be subsets)
#   AX_ENCODING_OK optional "-[Class sel]=reason;..." for a 3GS category encoding that differs from the 2G
#                  method only in a same-size argument the category forwards unchanged (INFO, with the reason)
#   AX_PROVIDED_KEYS optional "key=ProviderBundle;..." for keys another 3GS axbundle's category answers
#   AX_DICT_KEYS   optional comma list of keys read from the app's own dictionaries (checked as strings in
#                  the 2G app executable instead of as ivars / accessors)
#
# Offline (always): armv6 MH_BUNDLE, signed, TWOLEVEL; the 3GS's linked libraries and nothing else;
# ObjC classes / ivars / methods / categories vs analysis/headers_3gs/<Name>_axbundle.h and the 3GS
# binary; ARMv6-only code (arm_insn_check.py). With the 3GS bundle present: exports, __cfstring values
# and imports vs the original (scripts/m6/tierA_apps_ax_check.py). With the 2G executable and cache
# present: flat imports resolve in the 2G app process, target classes, type encodings and KVC keys.

appax_run_checks() {
  local ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
  export PYTHONDONTWRITEBYTECODE=1
  source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
  export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
  local BIN="$ROOT/stage/rootfs/System/Library/AccessibilityBundles/$AX_NAME.axbundle/$AX_NAME"
  local REF="$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles/$AX_NAME.axbundle/$AX_NAME"
  local HDR="$ROOT/analysis/headers_3gs/${AX_NAME}_axbundle.h"
  local LC; LC="$(echo "$AX_NAME" | tr 'A-Z' 'a-z')"
  local CACHE_DIR="$ROOT/build/m6/${LC}ax/ref2g"
  local FAILS=0
  local L="$AX_LABEL"

  local PARITY_ARGS=()
  [[ -n "${AX_CLASSES:-}" ]] && PARITY_ARGS+=(--classes "$AX_CLASSES")
  [[ -n "${AX_PARTIAL:-}" ]] && PARITY_ARGS+=(--partial-classes "$AX_PARTIAL")

  echo "=== $AX_NAME.axbundle"
  if [[ ! -f "$BIN" ]]; then
    echo "FAIL $L: $BIN missing"; echo "=== $L static checks: hard failures = 1"; return 1
  fi
  ls -l "$BIN" | awk '{print "size " $5 " bytes"}'
  lipo -info "$BIN"
  otool -hv "$BIN" | tail -1
  if lipo -info "$BIN" | grep -q "architecture: armv6" && otool -hv "$BIN" | tail -1 | grep -q BUNDLE; then
    echo "PASS $L: armv6 MH_BUNDLE"
  else
    echo "FAIL $L: not an armv6 bundle"; FAILS=$((FAILS+1))
  fi
  if otool -l "$BIN" | grep -q LC_CODE_SIGNATURE; then echo "PASS $L: signed (LC_CODE_SIGNATURE)"
  else echo "FAIL $L: unsigned"; FAILS=$((FAILS+1)); fi
  if otool -hv "$BIN" | tail -1 | grep -q TWOLEVEL; then
    echo "PASS $L: TWOLEVEL image (flat lookups only for undefined symbols, as on the 3GS)"
  else echo "FAIL $L: not TWOLEVEL"; FAILS=$((FAILS+1)); fi

  local got want n
  got="$(otool -L "$BIN" | tail -n +2 | awk '{n=$1; sub(".*/","",n); print n ($0 ~ /weak\)/ ? "(weak)" : "")}' | sort | tr '\n' ' ')"
  want="$(echo $AX_LIBS | tr ' ' '\n' | sort | tr '\n' ' ')"
  n="$(echo $AX_LIBS | wc -w | tr -d ' ')"
  if [[ "$got" == "$want" ]]; then
    echo "PASS $L: EXACT $n/$n LINKED LIBRARY SET MATCH WITH 3GS ($got)"
  else
    echo "FAIL $L: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
  fi

  python3 "$ROOT/scripts/m3_parity.py" --label "$L" --headers "$HDR" ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
    | grep -v "hard failures" | tee "$CACHE_DIR.parity_hdr.log" | cut -c1-600
  grep -q "^FAIL" "$CACHE_DIR.parity_hdr.log" && FAILS=$((FAILS+1))

  if [[ -f "$REF" ]]; then
    # Classes, categories and linked dylibs vs the 3GS binary; exports and __cfstring are checked by
    # tierA_apps_ax_check.py (which allows subsets during a partial port and sets the trace aside).
    python3 "$ROOT/scripts/m3_parity.py" --label "$L" --reference "$REF" ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
      | grep -v "__cfstring\|hard failures\|EXPORT SYMBOL\| exports: " | tee "$CACHE_DIR.parity_ref.log" | cut -c1-600
    grep -q "^FAIL" "$CACHE_DIR.parity_ref.log" && FAILS=$((FAILS+1))
    local PY_ARGS=(--label "$L" --bin "$BIN" --ref "$REF" --header "$HDR" --src "$ROOT/src/${AX_NAME}AX"
                   --host "$AX_HOST" --cache-dir "$CACHE_DIR")
    [[ "${AX_IS_PARTIAL:-0}" == "1" ]] && PY_ARGS+=(--partial)
    [[ -n "${AX_KNOWN_MISSING:-}" ]] && PY_ARGS+=(--known-missing "$AX_KNOWN_MISSING")
    [[ -n "${AX_DEAD_KEYS:-}" ]] && PY_ARGS+=(--dead-keys "$AX_DEAD_KEYS")
    [[ -n "${AX_DICT_KEYS:-}" ]] && PY_ARGS+=(--dict-keys "$AX_DICT_KEYS")
    [[ -n "${AX_PROVIDED_KEYS:-}" ]] && PY_ARGS+=(--provided-keys "$AX_PROVIDED_KEYS")
    [[ -n "${AX_ENCODING_OK:-}" ]] && PY_ARGS+=(--encoding-ok "$AX_ENCODING_OK")
    python3 "$ROOT/scripts/m6/tierA_apps_ax_check.py" "${PY_ARGS[@]}" | cut -c1-900
    local rc=${PIPESTATUS[0]}
    FAILS=$((FAILS+rc))
  else
    echo "INFO $L: 3GS bundle not present here; export, string, import and 2G checks skipped"
  fi

  python3 "$ROOT/scripts/arm_insn_check.py" "$BIN" || FAILS=$((FAILS+1))

  echo "=== $L static checks: hard failures = $FAILS"
  return $FAILS
}
