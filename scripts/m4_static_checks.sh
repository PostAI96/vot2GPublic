#!/usr/bin/env bash
# Static parity checks for the VOT2G Milestone 4 vot in stage/rootfs.
# Offline (always): armv6, MH_EXECUTE, the 3GS vot's 16 linked libraries, ObjC metadata of the
# Milestone 4 classes vs analysis/headers_3gs/vot.h, ARMv6-only code.
# With Stephen's 3GS vot present (vot/3gs_3.1.3): exports (only __mh_execute_header) and linked
# dylibs vs the original too; __cfstring differences are informational (M4 is part of vot).
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
BIN="$ROOT/stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot"
REF="$ROOT/vot/3gs_3.1.3/System/Library/CoreServices/VoiceOverTouch.app/vot"
HDR="$ROOT/analysis/headers_3gs/vot.h"
FAILS=0

# Milestone 4 classes; the partial ones get the rest of their methods in Milestone 5.
M4_CLASSES="VOTMain,VOTOutputRequest,VOTOutputAction,VOTOutputComponent,VOTOutputManager,VOTOutputRequestRunner,VOTConfiguration,VOTOutputTextComponent,VOTSound,VOTEvent,VOTOutputSoundComponent,VOTOutputSpeechComponent,VOTSpringBoardConnection,VOTDisplayManager,VOTGestureFactory,VOTWorkspace,SCRCUIElement,VOTElement,NSValue(VOTSortAdditions)"
M4_PARTIAL="VOTWorkspace,SCRCUIElement,VOTElement"
VOT_LIBS="VoiceServices AudioToolbox Foundation CoreFoundation libobjc.A.dylib GraphicsServices AppSupport CoreGraphics libicucore.A.dylib Celestial ScreenReaderCore AXRuntime libAccessibility.dylib SpringBoardServices libgcc_s.1.dylib libSystem.B.dylib"

echo "=== vot"
if [[ ! -f "$BIN" ]]; then echo "FAIL vot: $BIN missing"; exit 1; fi
ls -l "$BIN" | awk '{print "size " $5 " bytes"}'
lipo -info "$BIN"
otool -hv "$BIN" | tail -1
if lipo -info "$BIN" | grep -q "architecture: armv6" && otool -hv "$BIN" | tail -1 | grep -q EXECUTE; then
  echo "PASS vot: armv6 MH_EXECUTE"
else
  echo "FAIL vot: not an armv6 executable"; FAILS=$((FAILS+1))
fi
otool -l "$BIN" | grep -q LC_CODE_SIGNATURE && echo "PASS vot: signed (LC_CODE_SIGNATURE)" || { echo "FAIL vot: unsigned"; FAILS=$((FAILS+1)); }

got="$(otool -L "$BIN" | tail -n +2 | awk '{n=$1; sub(".*/","",n); print n}' | sort | tr '\n' ' ')"
want="$(echo $VOT_LIBS | tr ' ' '\n' | sort | tr '\n' ' ')"
if [[ "$got" == "$want" ]]; then
  echo "PASS vot: EXACT 16/16 LINKED LIBRARY SET MATCH WITH 3GS"
else
  echo "FAIL vot: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
fi

python3 "$ROOT/scripts/m3_parity.py" --label vot --headers "$HDR" --classes "$M4_CLASSES" --partial-classes "$M4_PARTIAL" "$BIN" \
  || FAILS=$((FAILS+1))
if [[ -f "$REF" ]]; then
  REFOUT="$(python3 "$ROOT/scripts/m3_parity.py" --label vot --reference "$REF" --classes "$M4_CLASSES" --partial-classes "$M4_PARTIAL" "$BIN" \
    | grep -v "__cfstring\|exports:\|hard failures")"
  echo "$REFOUT"
  echo "$REFOUT" | grep -q "^FAIL" && FAILS=$((FAILS+1))
  # Exports: the 3GS vot's export trie still lists every class and C global (its symbol table is
  # stripped). Ours must be a subset; what is missing must be Milestone 5 classes or crt1 globals.
  python3 - "$ROOT" "$BIN" "$REF" <<'PY' || FAILS=$((FAILS+1))
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
from macho_objc_dump import MachOImage
with MachOImage(sys.argv[2]) as ours, MachOImage(sys.argv[3]) as ref:
    o, r = ours.all_exported_symbols(), ref.all_exported_symbols()
m5 = ("VOTCommandHelper", "VOTElementManager", "VOTGestureEvent", "VOTRotor", "VOTScrubber", "VOTScrubberManager",
      "VOTScrubberMarker", "VOTTesterHelper")
crt1 = {"_NXArgc", "_NXArgv", "___progname", "_environ", "start"}
def is_m5(sym):
    return any(sym.endswith("_$_" + c) or ("_$_" + c + ".") in sym for c in m5)
extra = sorted(o - r - {"_start"})
missing = r - o
later = sorted(s for s in missing if is_m5(s))
startup = sorted(s for s in missing if s in crt1)
other = sorted(missing - set(later) - set(startup))
if extra or other:
    print(f"FAIL vot exports: not in the 3GS vot={extra} missing (not M5, not crt1)={other}")
    sys.exit(1)
print(f"PASS vot: {len(o & r)}/{len(r)} 3GS EXPORTS PRESENT, 0 extra (still to come with M5: {len(later)} symbols of "
      f"{len(m5)} classes; crt1 globals our sdk/crt1.S does not define: {startup}; our entry point is _start)")
PY
  # Every CFString of the M4 code must be a 3GS vot CFString, except the class names M4 looks up
  # by name until Milestone 5 ports them.
  python3 - "$ROOT" "$BIN" "$REF" <<'PY' || FAILS=$((FAILS+1))
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
from macho_objc_dump import MachOImage
from m3_parity import cfstrings
with MachOImage(sys.argv[2]) as ours, MachOImage(sys.argv[3]) as ref:
    o, r = cfstrings(ours), cfstrings(ref)
allowed = {("VOTCommandHelper", 16), ("VOTElementManager", 17)}
allowed |= {x for x in o if x[0].startswith("VOT2G: ")}   # the flag-gated VOT2G debug trace
extra = sorted(o - r - allowed)
if extra:
    print(f"FAIL vot __cfstring: {len(o)} strings, not in the 3GS vot: {extra}")
    sys.exit(1)
print(f"PASS vot: {len(o - allowed)}/{len(o - allowed)} CFSTRINGS ARE 3GS vot STRINGS (byte for byte; "
      f"+{len(o & allowed)} VOT2G additions: 2 M5 class names looked up by name and the 'VOT2G: ' debug trace; "
      f"the 3GS vot has {len(r)})")
PY
else
  echo "INFO vot: 3GS vot not present here; export/library parity vs the original skipped"
fi
python3 "$ROOT/scripts/arm_insn_check.py" "$BIN" || FAILS=$((FAILS+1))

echo "=== m4 static checks: hard failures = $FAILS"
exit $FAILS
