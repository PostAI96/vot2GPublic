#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the VOT2G Milestone 1 and 2 components for armv6 into stage/rootfs (until now these had no
# build script; the committed binaries were built by hand, as recorded in projectRules.md):
#   /usr/lib/libAccessibility.dylib                                       (M1.1)
#   /System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore  (M1.2)
#   /System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime       (M1.3)
#   /System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices (M2, the speech subset)
#   /System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced (M2, the 3GS voiced
#     statically translated to armv6 by scripts/translate_voiced.py; needs the 3GS voiced from
#     vot/3gs_3.1.3 and analysis/emu/voiced.c)
# The libraries each link exactly the libraries, in the order, that projectRules.md and otool -L of
# the committed builds show. Then each one's exported symbols are compared with the 3GS original
# (when vot/3gs_3.1.3_decached is present) and every binary goes through scripts/arm_insn_check.py.
#
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN),
# plus VOT2G_VOICED_C (Ghidra's voiced.c, whose "// @addr" lines seed the translation; default
# analysis/emu/voiced.c), LLVM_OBJDUMP and VOT2G_PYTHON (a Python with capstone and lief, for translate_voiced.py;
# the bootstrap makes one in .venv-vot2g). VOT2G_SKIP_VOICED=1 leaves the current voiced alone (a
# developer shortcut; scripts/vot2g/build_all.sh never sets it, so the payload is always rebuilt).
# VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) builds the same and skips the checks.
set -euo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"
BUILD="$ROOT/scripts/build_local.sh"
STAGE="$ROOT/stage/rootfs"
PF=System/Library/PrivateFrameworks
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # LDID and the other tool locations
LLVM_OBJDUMP="${LLVM_OBJDUMP:-/opt/homebrew/opt/llvm/bin/llvm-objdump}"
export LLVM_OBJDUMP
W=(--cflag -Wall --cflag -Wextra)
mkdir -p "$ROOT/build/core"

echo "== libAccessibility.dylib"
"$BUILD" --type dylib --out "$STAGE/usr/lib/libAccessibility.dylib" --install-name /usr/lib/libAccessibility.dylib "${W[@]}" \
  --framework CoreFoundation --pframework SpringBoardServices --lib lockdown \
  src/libAccessibility/libAccessibility.c

echo "== ScreenReaderCore.framework"
S=src/ScreenReaderCore
"$BUILD" --type dylib --out "$STAGE/$PF/ScreenReaderCore.framework/ScreenReaderCore" \
  --install-name /$PF/ScreenReaderCore.framework/ScreenReaderCore --objc "${W[@]}" \
  --framework Foundation --framework CoreFoundation --framework CoreGraphics --pframework Symbolication --lib icucore.A \
  $S/SCRCArgumentParser.m $S/SCRCException.m $S/SCRCGestureEvent.m $S/SCRCGestureFactory.m $S/SCRCIndexMap.m \
  $S/SCRCMath.c $S/SCRCTargetSelector.m $S/SCRCThread.m

echo "== AXRuntime.framework"
S=src/AXRuntime
"$BUILD" --type dylib --out "$STAGE/$PF/AXRuntime.framework/AXRuntime" \
  --install-name /$PF/AXRuntime.framework/AXRuntime --objc "${W[@]}" \
  --framework Foundation --framework CoreFoundation --framework CoreGraphics --pframework AppSupport \
  $S/AXAttributedString.m $S/AXConstants.c $S/AXMIG.c $S/AXSerialize.c $S/AXTypes.c $S/AXUIElement.c $S/MSHMIGSource.c

echo "== VoiceServices.framework"
S=src/VoiceServices
"$BUILD" --type dylib --out "$STAGE/$PF/VoiceServices.framework/VoiceServices" \
  --install-name /$PF/VoiceServices.framework/VoiceServices --objc "${W[@]}" \
  --framework CoreFoundation --framework Foundation --pframework AppSupport \
  $S/VSConstants.c $S/VSMIGClient.c $S/VSPreferences.c $S/VSRecognitionStubs.c $S/VSSpeech.c \
  $S/VSSpeechSynthesizer.m $S/VSUtilities.c

for lib in usr/lib/libAccessibility.dylib $PF/ScreenReaderCore.framework/ScreenReaderCore \
           $PF/AXRuntime.framework/AXRuntime $PF/VoiceServices.framework/VoiceServices; do
  python3 scripts/gen_vo2g_tbd.py "$STAGE/$lib" > /dev/null
done

VOICED_SRC="$ROOT/vot/3gs_3.1.3/$PF/VoiceServices.framework/Support/voiced"
if [[ "${VOT2G_SKIP_VOICED:-0}" == "1" ]]; then
  echo "== voiced: skipped (VOT2G_SKIP_VOICED=1); the committed build stays"
elif [[ -f "$VOICED_SRC" ]]; then
  echo "== voiced (static Thumb-2 -> armv6 translation of the 3GS voiced)"
  "${VOT2G_PYTHON:-python3}" scripts/translate_voiced.py --input "$VOICED_SRC" \
    --output "$STAGE/$PF/VoiceServices.framework/Support/voiced" \
    --ghidra-c "${VOT2G_VOICED_C:-$ROOT/analysis/emu/voiced.c}" --addr-map "$ROOT/build/core/voiced_addr_map.json" \
    --ldid "$LDID" --llvm-objdump "$LLVM_OBJDUMP" > "$ROOT/build/core/translate_voiced.log" 2>&1 \
    || { tail -20 "$ROOT/build/core/translate_voiced.log"; exit 1; }
  tail -3 "$ROOT/build/core/translate_voiced.log"
else
  echo "== voiced: $VOICED_SRC not found; run scripts/vot2g/firmware.sh first (or VOT2G_SKIP_VOICED=1 to keep the current voiced)" >&2
  exit 1
fi

if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
  echo "== checks: skipped (VOT2G_TESTING_OFF=1, bootstrap.sh --testing-off)"
  exit 0
fi
echo "== checks"
fails=0
DEC="$ROOT/vot/3gs_3.1.3_decached"
exports() { nm -gU "$1" 2>/dev/null | awk '{print $NF}' | sort -u; }
check_exports() { # <ours> <3GS original>
  [[ -f "$2" ]] || { echo "  (no 3GS original at $2: export comparison skipped)"; return 0; }
  local missing extra
  missing="$(comm -13 <(exports "$1") <(exports "$2") | wc -l | tr -d ' ')"
  extra="$(comm -23 <(exports "$1") <(exports "$2") | wc -l | tr -d ' ')"
  if [[ $missing == 0 && $extra == 0 ]]; then
    echo "  PASS $(basename "$1"): exports match the 3GS original ($(exports "$1" | wc -l | tr -d ' ') symbols)"
  else
    echo "  FAIL $(basename "$1"): $missing 3GS exports missing, $extra extra"; fails=$((fails + 1))
  fi
}
check_exports "$STAGE/usr/lib/libAccessibility.dylib" "$DEC/libAccessibility.dylib"
check_exports "$STAGE/$PF/ScreenReaderCore.framework/ScreenReaderCore" "$DEC/ScreenReaderCore"
check_exports "$STAGE/$PF/AXRuntime.framework/AXRuntime" "$DEC/AXRuntime"
for b in usr/lib/libAccessibility.dylib $PF/ScreenReaderCore.framework/ScreenReaderCore $PF/AXRuntime.framework/AXRuntime \
         $PF/VoiceServices.framework/VoiceServices; do
  if python3 scripts/arm_insn_check.py --objdump "$LLVM_OBJDUMP" "$STAGE/$b" > "$ROOT/build/core/insn_$(basename "$b").txt" 2>&1; then
    echo "  PASS $(basename "$b"): ARM1176 only"
  else
    echo "  FAIL $(basename "$b"): see build/core/insn_$(basename "$b").txt"; fails=$((fails + 1))
  fi
done
echo "=== core build checks: hard failures = $fails"
exit $(( fails > 0 ))
