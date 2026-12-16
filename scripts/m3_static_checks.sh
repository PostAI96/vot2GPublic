#!/usr/bin/env bash
# Static parity checks for the three VOT2G Milestone 3 binaries in stage/rootfs.
# Offline (always): lipo arch, Mach-O type, linked-library set vs the 3GS (analysis/phase1_lipo_otool.txt
# and phase2_dependency_map.txt), ObjC classes/ivars/methods vs analysis/headers_3gs, ARMv6-only code.
# With Stephen's 3GS originals present (vot/3gs_3.1.3 and the 3GS dyld_shared_cache in tmp_rootfs/ or
# vot/incoming/): exports, weak flags and __cfstring values too. Exit status is non-zero if any hard check fails.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
STAGE="$ROOT/stage/rootfs"
DSC_3GS="${DSC_3GS:-$ROOT/tmp_rootfs/3gs_dyld_shared_cache_armv7}"
[[ -f "$DSC_3GS" ]] || DSC_3GS="$ROOT/vot/incoming/3gs_dyld_shared_cache_armv7"
FAILS=0

UIA="$STAGE/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility"
LOADER="$STAGE/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader"
SETTINGS="$STAGE/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"

UIA_LIBS="libobjc.A.dylib UIKit AXRuntime Foundation CoreFoundation CoreGraphics GraphicsServices QuartzCore libgcc_s.1.dylib libSystem.B.dylib"
LOADER_LIBS="liblockdown.dylib VoiceServices libAccessibility.dylib(weak) Foundation UIKit SpringBoardServices GraphicsServices CoreGraphics libgcc_s.1.dylib libSystem.B.dylib libobjc.A.dylib CoreFoundation"
SETTINGS_LIBS="libAccessibility.dylib AXRuntime UIAccessibility Foundation UIKit CoreFoundation Preferences libobjc.A.dylib SpringBoardServices CoreGraphics GraphicsServices libgcc_s.1.dylib libSystem.B.dylib"

check_one() { # <label> <binary> <header> <expected libs> <reference or "">
  local label="$1" bin="$2" hdr="$3" libs="$4" ref="$5"
  echo "=== $label"
  if [[ ! -f "$bin" ]]; then echo "FAIL $label: $bin missing"; FAILS=$((FAILS+1)); return; fi
  ls -l "$bin" | awk '{print "size " $5 " bytes"}'
  lipo -info "$bin"
  otool -hv "$bin" | tail -1
  if lipo -info "$bin" | grep -q "architecture: armv6"; then echo "PASS $label: armv6"; else echo "FAIL $label: not armv6"; FAILS=$((FAILS+1)); fi
  local got want
  got="$(otool -L "$bin" | tail -n +2 | awk '{print $1, $0 ~ /weak\)/ ? "(weak)" : ""}' | \
         awk -v self="$(otool -D "$bin" | tail -n +2)" '$1 != self {n=$1; sub(".*/","",n); print n $2}' | sort | tr '\n' ' ')"
  want="$(echo $libs | tr ' ' '\n' | sort | tr '\n' ' ')"
  if [[ "$got" == "$want" ]]; then
    echo "PASS $label: EXACT $(echo $libs | wc -w | tr -d ' ')/$(echo $libs | wc -w | tr -d ' ') LINKED LIBRARY SET MATCH WITH 3GS"
  else
    echo "FAIL $label: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
  fi
  echo "exports: $(nm -gU "$bin" | wc -l | tr -d ' ') ($(nm -gU "$bin" | grep -vc OBJC | tr -d ' ') non-ObjC)"
  python3 "$ROOT/scripts/m3_parity.py" --label "$label" --headers "$hdr" "$bin" || FAILS=$((FAILS+1))
  if [[ "$ref" == dsc:* ]]; then
    # dsc:<image path> = compare against the image inside the 3GS dyld_shared_cache, so selector
    # names (which live in the cache's shared string pool, outside a decached copy) resolve.
    if [[ -f "$DSC_3GS" ]]; then
      python3 "$ROOT/scripts/m3_parity.py" --label "$label" --reference "$DSC_3GS" \
        --reference-cache-image "${ref#dsc:}" "$bin" || FAILS=$((FAILS+1))
    else
      echo "INFO $label: 3GS dyld_shared_cache not present here ($DSC_3GS); export/cfstring parity skipped"
    fi
  elif [[ -n "$ref" && -f "$ref" ]]; then
    python3 "$ROOT/scripts/m3_parity.py" --label "$label" --reference "$ref" "$bin" || FAILS=$((FAILS+1))
  else
    echo "INFO $label: 3GS original not present here; export/cfstring parity skipped (${ref:-no path})"
  fi
  python3 "$ROOT/scripts/arm_insn_check.py" "$bin" || FAILS=$((FAILS+1))
}

check_one UIAccessibility "$UIA" "$ROOT/analysis/headers_3gs/UIAccessibility.h" "$UIA_LIBS" \
  "dsc:/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility"
# VOT2G's OpenGLES bundle fix (not in the 3GS framework; docs/opengles-bundle-fix.md): there, once, and before the walk.
echo "=== UIAccessibility: the OpenGLES bundle fix"
python3 "$ROOT/scripts/vot2g/test_ogl_fix.py" --static-only --binary "$UIA" -v || FAILS=$((FAILS+1))
check_one AccessibilitySettingsLoader "$LOADER" "$ROOT/analysis/headers_3gs/AccessibilitySettingsLoader.h" "$LOADER_LIBS" \
  "$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader"
check_one AccessibilitySettings "$SETTINGS" "$ROOT/analysis/headers_3gs/AccessibilitySettings.h" "$SETTINGS_LIBS" \
  "$ROOT/vot/3gs_3.1.3/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"

echo "=== m3 static checks: hard failures = $FAILS"
exit $FAILS
