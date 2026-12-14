#!/usr/bin/env bash
# Static parity checks for the VOT2G Milestone 5 vot in stage/rootfs (modelled on m4_static_checks.sh).
# Offline (always): armv6, MH_EXECUTE, signed, the 3GS vot's 16 linked libraries, ObjC metadata of every
# ported class vs analysis/headers_3gs/vot.h, ARMv6-only code.
# With Stephen's 3GS vot present (vot/3gs_3.1.3): ObjC metadata vs the original binary, exports vs its
# export trie (only unported classes and crt1 globals may be missing, nothing extra), and every
# __cfstring a 3GS vot string apart from the flag-gated "VOT2G: " debug trace.
# VOT2G_TOUCH_TYPING=1 and/or VOT2G_DIRECT_TOUCH_TYPING=1 (the optional typing modes): the 3GS
# reference also gets what scripts/m5/touchtyping_allow.txt lists, taken from the iPad's 3.2 vot
# (vot/ipad_3.2, from scripts/vot2g/firmware.sh --ipad; VOT2G_TOUCH_TYPING_REF overrides) when it is
# here, which must then still match the committed snapshot scripts/m5/touchtyping_allow_resolved.txt;
# without the iPad firmware, from that snapshot. Nothing else may differ. The host test of the
# typing-mode decisions (scripts/m5/test_touchtyping.sh) runs too.
# VOT2G_SECURE_CHARACTER=1 (SecureCharacter, the iPad's 3.2 secure-field sound): the CFString check also
# allows what scripts/m5/securecharacter_allow_vot.txt lists (Sounds/SecureCharacter.aiff, a CFString of
# the iPad's vot, and the value of the announcement constant the iPad's vot imports, read from its 3.2
# AXRuntime), resolved from vot/ipad_3.2 when it is here (then it must match the committed snapshot
# securecharacter_allow_vot_resolved.txt), else from that snapshot; and scripts/m5/test_securecharacter.sh
# runs (vot's decisions, and its _handleAnnouncement: against the iPad's).
# VOT2G_PIEZO_EARCONS=1 (the iPod touch 1G's piezo earcons, VOT2G's own code): vot may also link IOKit
# and hold the CFStrings scripts/m5/piezo_allow_vot.txt lists (and must hold them); no export, class,
# method or selector is added; scripts/m5/test_piezo.sh runs (the dictionary, route rule and request order).
# VOT2G_BRAILLE_SCREEN_INPUT=1 (Braille Screen Input, docs/bsi-design.md milestone 2): it adds no class,
# method, ivar, export or CFString, so the same reference holds unchanged; vot must say it has it (and
# must not without the flag), export nothing of the core, and the host tests of the core
# (bsi/scripts/test_host.sh) and of vot's adapter (scripts/m5/test_bsi_adapter.sh) run too.
# Ends with "=== vot static checks: hard failures = N" and exits N.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
BIN="$ROOT/stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot"
REF="$ROOT/vot/3gs_3.1.3/System/Library/CoreServices/VoiceOverTouch.app/vot"
HDR="$ROOT/analysis/headers_3gs/vot.h"
FAILS=0
TT=0
[[ ${VOT2G_TOUCH_TYPING:-0} == 1 || ${VOT2G_DIRECT_TOUCH_TYPING:-0} == 1 ]] && TT=1
TT_MODES="standard"
[[ ${VOT2G_TOUCH_TYPING:-0} == 1 ]] && TT_MODES+=" touch"
[[ ${VOT2G_DIRECT_TOUCH_TYPING:-0} == 1 ]] && TT_MODES+=" direct"
BSI=0
[[ ${VOT2G_BRAILLE_SCREEN_INPUT:-0} == 1 ]] && BSI=1
BSI_MARKER='VOT2G braille screen input: '
TT_ALLOW="$ROOT/scripts/m5/touchtyping_allow.txt"
TT_SNAPSHOT="$ROOT/scripts/m5/touchtyping_allow_resolved.txt"
TT_SRC="${VOT2G_TOUCH_TYPING_REF:-$ROOT/vot/ipad_3.2/System/Library/CoreServices/VoiceOverTouch.app/vot}"
ALLOW_ARGS=()
TT_PY_ALLOW=""; TT_PY_SRC=""
SC=0; [[ ${VOT2G_SECURE_CHARACTER:-0} == 1 ]] && SC=1
SC_ALLOW="$ROOT/scripts/m5/securecharacter_allow_vot.txt"
SC_SNAPSHOT="$ROOT/scripts/m5/securecharacter_allow_vot_resolved.txt"
SC_IPAD="${VOT2G_SECURE_CHARACTER_REF:-$ROOT/vot/ipad_3.2}"
SC_IPAD_VOT="$SC_IPAD/System/Library/CoreServices/VoiceOverTouch.app/vot"
SC_IPAD_AX="$SC_IPAD/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime"
SC_PY_ALLOW=""; SC_PY_SRC=""
PZ=0; [[ ${VOT2G_PIEZO_EARCONS:-0} == 1 ]] && PZ=1
PZ_ALLOW="$ROOT/scripts/m5/piezo_allow_vot.txt"
PZ_DYLIB="/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit"
PARITY_ARGS=()

# Classes and categories that must match the 3GS exactly (M4's plus what M5 has finished).
DONE="VOTMain,VOTOutputRequest,VOTOutputAction,VOTOutputComponent,VOTOutputManager,VOTOutputRequestRunner,VOTConfiguration,VOTOutputTextComponent,VOTSound,VOTEvent,VOTOutputSoundComponent,VOTOutputSpeechComponent,VOTSpringBoardConnection,VOTDisplayManager,VOTGestureFactory,VOTWorkspace,VOTGestureEvent,VOTElementManager,VOTRotor,VOTCommandHelper,VOTScrubberMarker,VOTScrubber,VOTScrubberManager,VOTTesterHelper,NSValue(VOTSortAdditions),NSString(VOTStringExtras),NSObject(VOTScrubberDelegateCategory)"
# Ported in part: layout exact, every method present must be a 3GS method. A class in PARTIAL that turns
# out complete is reported as such. SCRCUIElement and VOTElement belong to the parallel VOTElement worker.
PARTIAL="SCRCUIElement,VOTElement"
# Classes ported only when time allowed: checked exactly when present, else their exports may be missing.
# (Empty now: every 3GS vot class is in DONE or PARTIAL.)
OPTIONAL=""
VOT_LIBS="VoiceServices AudioToolbox Foundation CoreFoundation libobjc.A.dylib GraphicsServices AppSupport CoreGraphics libicucore.A.dylib Celestial ScreenReaderCore AXRuntime libAccessibility.dylib SpringBoardServices libgcc_s.1.dylib libSystem.B.dylib"
[[ $PZ == 1 ]] && VOT_LIBS+=" IOKit" && PARITY_ARGS+=(--allow-dylib "$PZ_DYLIB")

echo "=== vot"
if [[ ! -f "$BIN" ]]; then echo "FAIL vot: $BIN missing"; echo "=== vot static checks: hard failures = 1"; exit 1; fi
if [[ $TT == 1 ]]; then
  echo "INFO vot: typing-mode build (modes: $TT_MODES): the 3GS reference plus scripts/m5/touchtyping_allow.txt, as the iPad's 3.2 vot has it"
  if [[ -f $TT_SRC ]]; then
    ALLOW_ARGS=(--allow "$TT_ALLOW" --allow-source "$TT_SRC"); TT_PY_ALLOW="$TT_ALLOW"; TT_PY_SRC="$TT_SRC"
    if cmp -s <(python3 "$ROOT/scripts/m5/touchtyping_allow.py" --snapshot "$TT_ALLOW" "$TT_SRC") "$TT_SNAPSHOT"; then
      echo "PASS vot: the allow-list snapshot matches the iPad's 3.2 vot"
    else
      echo "FAIL vot: scripts/m5/touchtyping_allow_resolved.txt no longer matches the iPad's 3.2 vot (renew it with touchtyping_allow.py --snapshot)"; FAILS=$((FAILS+1))
    fi
  elif [[ -f $TT_SNAPSHOT ]]; then
    echo "INFO vot: no iPad 3.2 vot here; the allow-list is taken from the committed snapshot touchtyping_allow_resolved.txt"
    ALLOW_ARGS=(--allow "$TT_ALLOW" --allow-source "$TT_SNAPSHOT"); TT_PY_ALLOW="$TT_ALLOW"; TT_PY_SRC="$TT_SNAPSHOT"
  else
    echo "FAIL vot: typing-mode build, but neither the iPad's 3.2 vot ($TT_SRC) nor the snapshot is here"; FAILS=$((FAILS+1))
  fi
  # The modes this vot says it has (kVOT2GTypingModesBuilt) must be the ones asked for.
  got_modes="$(strings -a "$BIN" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
  if [[ $got_modes == "$TT_MODES" ]]; then
    echo "PASS vot: typing modes built in: $got_modes"
  else
    echo "FAIL vot: typing modes built in '$got_modes', asked for '$TT_MODES'"; FAILS=$((FAILS+1))
  fi
elif strings -a "$BIN" | grep -q '^VOT2G typing modes:'; then
  echo "FAIL vot: built with typing modes, but neither VOT2G_TOUCH_TYPING nor VOT2G_DIRECT_TOUCH_TYPING is set"; FAILS=$((FAILS+1))
fi
if [[ $SC == 1 ]]; then
  echo "INFO vot: SecureCharacter build (VOT2G_SECURE_CHARACTER=1): the 3GS CFStrings plus scripts/m5/securecharacter_allow_vot.txt, as the iPad's 3.2 vot has them"
  if [[ -f $SC_IPAD_VOT && -f $SC_IPAD_AX ]]; then
    if cmp -s <(python3 "$ROOT/scripts/m5/touchtyping_allow.py" --snapshot --constants "$SC_IPAD_AX" "$SC_ALLOW" "$SC_IPAD_VOT") "$SC_SNAPSHOT"; then
      echo "PASS vot: the SecureCharacter allow-list snapshot matches the iPad's 3.2 vot and AXRuntime"
    else
      echo "FAIL vot: scripts/m5/securecharacter_allow_vot_resolved.txt no longer matches the iPad's 3.2 vot and AXRuntime (renew it with touchtyping_allow.py --snapshot --constants)"; FAILS=$((FAILS+1))
    fi
  else
    echo "INFO vot: no iPad 3.2 vot and AXRuntime here; the SecureCharacter allow-list is taken from the committed snapshot securecharacter_allow_vot_resolved.txt"
  fi
  SC_PY_ALLOW="$SC_ALLOW"; SC_PY_SRC="$SC_SNAPSHOT"
fi
# The secure character sound's path is in vot exactly when it was built with SecureCharacter.
if grep -q -a 'Sounds/SecureCharacter.aiff' "$BIN"; then
  [[ $SC == 1 ]] || { echo "FAIL vot: built with SecureCharacter, but VOT2G_SECURE_CHARACTER is not set"; FAILS=$((FAILS+1)); }
elif [[ $SC == 1 ]]; then
  echo "FAIL vot: VOT2G_SECURE_CHARACTER=1, but vot has no secure character sound"; FAILS=$((FAILS+1))
fi
# The piezo earcons' marker (the buzzer's property key) is in vot exactly when it was built with them.
if grep -q -a 'hertz_millisecs' "$BIN"; then
  if [[ $PZ == 1 ]]; then
    echo "INFO vot: piezo earcons build (VOT2G_PIEZO_EARCONS=1): IOKit and the CFStrings of scripts/m5/piezo_allow_vot.txt allowed"
  else
    echo "FAIL vot: built with the piezo earcons, but VOT2G_PIEZO_EARCONS is not set"; FAILS=$((FAILS+1))
  fi
elif [[ $PZ == 1 ]]; then
  echo "FAIL vot: VOT2G_PIEZO_EARCONS=1, but vot has no piezo earcons"; FAILS=$((FAILS+1))
fi
BSI_HAVE="$(strings -a "$BIN" | grep -c "$BSI_MARKER")"   # grep -c, not -q: with pipefail an early exit would read as "absent"
if [[ $BSI == 1 ]]; then
  if [[ $BSI_HAVE != 0 ]]; then
    echo "PASS vot: Braille Screen Input built in ($(strings -a "$BIN" | grep -o "$BSI_MARKER.*" | head -1))"
  else
    echo "FAIL vot: VOT2G_BRAILLE_SCREEN_INPUT=1, but vot does not say it has Braille Screen Input"; FAILS=$((FAILS+1))
  fi
  # The core and the adapter are hidden: nothing of them may be exported (also without the 3GS vot here).
  bsi_exports="$(nm -gU "$BIN" 2>/dev/null | grep -c -E ' _(bsi_|bsi__|VOTBSI)')"
  if [[ $bsi_exports == 0 ]]; then
    echo "PASS vot: no Braille Screen Input symbol exported"
  else
    echo "FAIL vot: $bsi_exports Braille Screen Input symbols exported"; FAILS=$((FAILS+1))
  fi
elif [[ $BSI_HAVE != 0 ]]; then
  echo "FAIL vot: built with Braille Screen Input, but VOT2G_BRAILLE_SCREEN_INPUT is not set"; FAILS=$((FAILS+1))
fi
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
  n_libs=$(echo $VOT_LIBS | wc -w | tr -d " "); echo "PASS vot: EXACT $n_libs/$n_libs LINKED LIBRARY SET MATCH WITH 3GS$([[ $PZ == 1 ]] && echo " (+ IOKit for the piezo earcons)")"
else
  echo "FAIL vot: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
fi

# Which optional classes are in our binary, and which PARTIAL classes are in fact complete.
read -r CLASSES PARTIAL_NOW NOT_YET < <(python3 - "$ROOT" "$BIN" "$HDR" "$DONE" "$PARTIAL" "$OPTIONAL" <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
from macho_objc_dump import MachOImage
from m3_parity import parse_header, meta_from_image, method_sigs
root, binp, hdr, done, partial, optional = sys.argv[1:7]
with MachOImage(binp) as img:
    ours = meta_from_image(img)
ref = parse_header(hdr)
def present(name):
    if "(" in name:
        c, cat = name[:-1].split("(")
        return (c, cat) in ours["categories"]
    return name in ours["classes"]
classes = done.split(",")
partial_now = []
for p in partial.split(","):
    classes.append(p)
    if p in ours["classes"] and p in ref["classes"] and method_sigs(ref["classes"][p]) <= method_sigs(ours["classes"][p]):
        continue          # complete: compared exactly
    partial_now.append(p)
not_yet = []
for o in filter(None, optional.split(",")):
    (classes if present(o) else not_yet).append(o)
print(",".join(classes), ",".join(partial_now) or "-", ",".join(not_yet) or "-")
PY
)
[[ "$PARTIAL_NOW" == "-" ]] && PARTIAL_NOW=""
echo "INFO vot: checked exactly: $(echo "$CLASSES" | tr ',' '\n' | grep -cv "^\($(echo "$PARTIAL_NOW" | sed 's/,/\\|/g')\)$") classes/categories; partial: ${PARTIAL_NOW:-none}; not ported: $NOT_YET"

python3 "$ROOT/scripts/m3_parity.py" --label vot --headers "$HDR" --classes "$CLASSES" --partial-classes "$PARTIAL_NOW" \
  ${ALLOW_ARGS[@]+"${ALLOW_ARGS[@]}"} ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
  || FAILS=$((FAILS+1))
if [[ -f "$REF" ]]; then
  REFOUT="$(python3 "$ROOT/scripts/m3_parity.py" --label vot --reference "$REF" --classes "$CLASSES" --partial-classes "$PARTIAL_NOW" \
    ${ALLOW_ARGS[@]+"${ALLOW_ARGS[@]}"} ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
    | grep -v "__cfstring\|exports:\|hard failures")"
  echo "$REFOUT"
  echo "$REFOUT" | grep -q "^FAIL" && FAILS=$((FAILS+1))
  # Exports: the 3GS vot's export trie lists every class and C global (its symbol table is stripped).
  # Ours must be a subset; what is missing must belong to a class not ported yet, or be a crt1 global.
  python3 - "$ROOT" "$BIN" "$REF" "$NOT_YET" "$TT_PY_ALLOW" "$TT_PY_SRC" <<'PY' || FAILS=$((FAILS+1))
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
from macho_objc_dump import MachOImage
with MachOImage(sys.argv[2]) as ours, MachOImage(sys.argv[3]) as ref:
    o, r = ours.all_exported_symbols(), ref.all_exported_symbols()
tt = set()
if sys.argv[5]:   # Touch Typing build: its allowed exports count as 3GS ones
    sys.path.insert(0, sys.argv[1] + "/scripts/m5")
    import touchtyping_allow
    tt = touchtyping_allow.resolve(touchtyping_allow.load(sys.argv[5]), sys.argv[6])[0]["exports"]
    r = r | tt
later_classes = tuple(c for c in sys.argv[4].split(",") if c not in ("-", "") and "(" not in c)
crt1 = {"_NXArgc", "_NXArgv", "___progname", "_environ", "start"}
def is_later(sym):
    return any(sym.endswith("_$_" + c) or ("_$_" + c + ".") in sym for c in later_classes)
extra = sorted(o - r - {"_start"})
missing = r - o
later = sorted(s for s in missing if is_later(s))
startup = sorted(s for s in missing if s in crt1)
other = sorted(missing - set(later) - set(startup))
if extra or other:
    print(f"FAIL vot exports: not in the 3GS vot={extra} missing (not an unported class, not crt1)={other}")
    sys.exit(1)
print(f"PASS vot: {len(o & r)}/{len(r)} 3GS EXPORTS PRESENT, 0 extra (not ported yet: {len(later)} symbols of "
      f"{len(later_classes)} classes; crt1 globals our sdk/crt1.S does not define: {startup}; our entry point is _start)"
      + (f"; +{len(tt)} Touch Typing exports of the iPad's 3.2 vot" if tt else ""))
PY
  # Every CFString must be a 3GS vot CFString, except the flag-gated VOT2G debug trace.
  PZ_PY_ALLOW=""; [[ $PZ == 1 ]] && PZ_PY_ALLOW="$PZ_ALLOW"
  python3 - "$ROOT" "$BIN" "$REF" "$TT_PY_ALLOW" "$TT_PY_SRC" "$SC_PY_ALLOW" "$SC_PY_SRC" "$PZ_PY_ALLOW" <<'PY' || FAILS=$((FAILS+1))
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
from macho_objc_dump import MachOImage
from m3_parity import cfstrings
with MachOImage(sys.argv[2]) as ours, MachOImage(sys.argv[3]) as ref:
    o, r = cfstrings(ours), cfstrings(ref)
sc = set()
if sys.argv[6]:   # SecureCharacter build: its allowed CFStrings (the iPad's 3.2 vot and AXRuntime)
    sys.path.insert(0, sys.argv[1] + "/scripts/m5")
    import touchtyping_allow
    sc = touchtyping_allow.resolve(touchtyping_allow.load(sys.argv[6]), sys.argv[7])[0]["cfstrings"]
    missing_sc = sorted(sc - o)
    if missing_sc:
        print(f"FAIL vot __cfstring: SecureCharacter build without its CFStrings {missing_sc}")
        sys.exit(1)
tt = set()
if sys.argv[4]:   # Touch Typing build: its allowed CFStrings (each one of the iPad's 3.2 vot)
    sys.path.insert(0, sys.argv[1] + "/scripts/m5")
    import touchtyping_allow
    tt = touchtyping_allow.resolve(touchtyping_allow.load(sys.argv[4]), sys.argv[5])[0]["cfstrings"]
    missing_tt = sorted(tt - o)
    if missing_tt:
        print(f"FAIL vot __cfstring: Touch Typing build without its CFStrings {missing_tt}")
        sys.exit(1)
    r = r | tt
r = r | sc
pz = set()
if sys.argv[8]:   # piezo earcons build: VOT2G's own CFStrings (scripts/m5/piezo_allow_vot.txt), each one required
    for line in open(sys.argv[8], encoding="utf-8"):
        line = line.strip()
        if line.startswith("cfstring "):
            v = line[len("cfstring "):]
            pz.add((v, len(v)))
    missing_pz = sorted(pz - o)
    if missing_pz:
        print(f"FAIL vot __cfstring: piezo earcons build without its CFStrings {missing_pz}")
        sys.exit(1)
    pz = pz - r          # those the 3GS vot has anyway are not counted as additions
    r = r | pz
allowed = {x for x in o if x[0].startswith("VOT2G: ")}   # the flag-gated VOT2G debug trace
extra = sorted(o - r - allowed)
if extra:
    print(f"FAIL vot __cfstring: {len(o)} strings, not in the 3GS vot: {extra}")
    sys.exit(1)
print(f"PASS vot: {len(o - allowed)}/{len(o - allowed)} CFSTRINGS ARE 3GS vot STRINGS (byte for byte; "
      f"+{len(allowed)} flag-gated 'VOT2G: ' debug trace strings; the 3GS vot has {len(r - tt - sc - pz)}, "
      f"{len(r - o)} of them not used yet)"
      + (f"; +{len(tt)} Touch Typing strings of the iPad's 3.2 vot" if tt else "")
      + (f"; +{len(pz)} piezo earcons strings ({' '.join(v for v, _n in sorted(pz))})" if pz else "")
      + (f"; +{len(sc)} SecureCharacter strings, as the iPad's 3.2 vot and AXRuntime have them "
         f"({' '.join(v for v, _n in sorted(sc))})" if sc else ""))
PY
else
  echo "INFO vot: 3GS vot not present here; export/library parity vs the original skipped"
fi
python3 "$ROOT/scripts/arm_insn_check.py" "$BIN" || FAILS=$((FAILS+1))
# VOT2G: which texts the rotor's Characters and Words walk (label and value), on this machine.
STOUT="$(bash "$ROOT/scripts/m5/test_scrubbertext.sh" 2>&1)"; strc=$?
echo "$STOUT" | grep -E '^(FAIL|test_scrubbertext)' | sed 's/^/  /'
if [[ $strc == 0 ]]; then echo "PASS vot: scrubber text host test ($(echo "$STOUT" | grep -c '^PASS') checks)"
else echo "FAIL vot: scrubber text host test (exit $strc)"; FAILS=$((FAILS+1)); fi
if [[ $TT == 1 ]]; then
  # The Touch Typing decisions, on this machine (no phone needed).
  TTOUT="$(bash "$ROOT/scripts/m5/test_touchtyping.sh" 2>&1)"; ttrc=$?
  echo "$TTOUT" | grep -E '^(FAIL|test_touchtyping)' | sed 's/^/  /'
  if [[ $ttrc == 0 ]]; then echo "PASS vot: Touch Typing host test ($(echo "$TTOUT" | grep -c '^PASS') checks)"
  else echo "FAIL vot: Touch Typing host test (exit $ttrc)"; FAILS=$((FAILS+1)); fi
fi
if [[ $SC == 1 ]]; then
  # SecureCharacter's decisions on this machine, and this vot's _handleAnnouncement: against the iPad's.
  SCOUT="$(VOT2G_SECURE_CHARACTER_VOT="$BIN" bash "$ROOT/scripts/m5/test_securecharacter.sh" 2>&1)"; scrc=$?
  echo "$SCOUT" | grep -E '^(FAIL|test_securecharacter)' | sed 's/^/  /'
  if [[ $scrc == 0 ]]; then echo "PASS vot: SecureCharacter host test ($(echo "$SCOUT" | grep -c '^PASS') checks)"
  else echo "FAIL vot: SecureCharacter host test (exit $scrc)"; FAILS=$((FAILS+1)); fi
fi
if [[ $PZ == 1 ]]; then
  # The piezo earcons' decisions on this machine, with the IOKit calls mocked.
  PZOUT="$(bash "$ROOT/scripts/m5/test_piezo.sh" 2>&1)"; pzrc=$?
  echo "$PZOUT" | grep -E '^(FAIL|test_piezo)' | sed 's/^/  /'
  if [[ $pzrc == 0 ]]; then echo "PASS vot: piezo earcons host test ($(echo "$PZOUT" | grep -c '^PASS') checks)"
  else echo "FAIL vot: piezo earcons host test (exit $pzrc)"; FAILS=$((FAILS+1)); fi
fi

if [[ $BSI == 1 ]]; then
  # The Braille Screen Input core and vot's adapter decisions, on this machine (no phone needed).
  for t in "bsi/scripts/test_host.sh:test_bsi:the core" "scripts/m5/test_bsi_adapter.sh:test_bsi_adapter:vot's adapter"; do
    script="${t%%:*}"; rest="${t#*:}"; name="${rest%%:*}"; what="${rest#*:}"
    BOUT="$(bash "$ROOT/$script" 2>&1)"; brc=$?
    echo "$BOUT" | grep -E "^(FAIL|$name:)" | sed 's/^/  /'
    if [[ $brc == 0 ]]; then echo "PASS vot: Braille Screen Input host test of $what ($(echo "$BOUT" | sed -n "s/^$name: passes=\([0-9]*\).*/\1/p") checks)"
    else echo "FAIL vot: Braille Screen Input host test of $what (exit $brc)"; FAILS=$((FAILS+1)); fi
  done
fi

echo "=== vot static checks: hard failures = $FAILS"
exit $FAILS
