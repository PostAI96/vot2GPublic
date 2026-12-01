#!/usr/bin/env bash
# Static checks for the VOT2G UIKit.axbundle in stage/rootfs (scripts/m5/build_uikit_ax.sh). Since
# Milestone 6 the bundle is the whole 3GS bundle, and every check below is EXACT, with no allowance
# for classes still to be ported.
# Offline: armv6 MH_BUNDLE, signed, two-level, the 3GS bundle's 13 linked libraries, the ObjC metadata
# of every class and category against analysis/headers_3gs/UIKit_axbundle.h, ARMv6-only code.
# With the 3GS bundle present (vot/3gs_3.1.3): the same metadata against the binary, all exports and
# all __cfstring values (the flag-gated "VOT2G: " debug-trace formats aside), the selectors and
# imported classes referenced, and a per-function reference check: for every method and C function
# the SET of selectors, CFStrings, classes, ivars, bound symbols and called functions it references is
# compared with the 3GS function of the same name (the known differences are listed below with their
# reason; anything else fails).
# With the 2G dyld shared cache present (vot/incoming): every safe category's target class exists in
# the 2G UIKit, WebCore or WebKit.
# VOT2G_SECURE_CHARACTER=1 (SecureCharacter, the iPad's 3.2 secure text entry sound): the 3GS reference
# also gets what scripts/m5/securecharacter_allow_uikit.txt lists (two UIKeyboardImpl category methods
# with their encodings, three selectors, the announcement constant's CFString), resolved from the
# iPad's 3.2 UIKit.axbundle and AXRuntime (vot/ipad_3.2, from scripts/vot2g/firmware.sh --ipad) when
# they are here, which must then still match the committed snapshot
# securecharacter_allow_uikit_resolved.txt; without them, from that snapshot. The two methods'
# reference sets are compared with the iPad's when its bundle is here. Nothing else may differ.
# Prints PASS/FAIL/INFO lines and exits with the number of hard failures.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
BIN="${UIKAX_BIN:-$ROOT/stage/rootfs/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit}"
REF="$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit"
HDR="$ROOT/analysis/headers_3gs/UIKit_axbundle.h"
DSC_2G="$ROOT/vot/incoming/2g_dyld_shared_cache_armv6"
REF2G_DIR="${UIKAX_REF2G_DIR:-$ROOT/build/m6/uikitax/ref2g}"
FAILS=0
SC=0; [[ ${VOT2G_SECURE_CHARACTER:-0} == 1 ]] && SC=1
SC_ALLOW="$ROOT/scripts/m5/securecharacter_allow_uikit.txt"
SC_SNAPSHOT="$ROOT/scripts/m5/securecharacter_allow_uikit_resolved.txt"
IPAD="${VOT2G_SECURE_CHARACTER_REF:-$ROOT/vot/ipad_3.2}"
SC_IPAD_BIN="$IPAD/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit"
SC_IPAD_AX="$IPAD/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime"
SC_ARGS=(); SC_PY_ALLOW=""; SC_PY_SRC=""; SC_PY_IPAD=""; SC_METHODS=0
UIKAX_LIBS="Foundation GraphicsServices CoreGraphics CoreFoundation UIAccessibility QuartzCore UIKit WebCore AXRuntime libicucore.A.dylib libgcc_s.1.dylib libSystem.B.dylib libobjc.A.dylib"

echo "=== UIKit.axbundle"
if [[ ! -f "$BIN" ]]; then echo "FAIL uikit_ax: $BIN missing"; echo "=== uikit_ax static checks: hard failures = 1"; exit 1; fi
if [[ $SC == 1 ]]; then
  echo "INFO uikit_ax: SecureCharacter build (VOT2G_SECURE_CHARACTER=1): the 3GS reference plus scripts/m5/securecharacter_allow_uikit.txt, as the iPad's 3.2 UIKit.axbundle has it"
  if [[ -f $SC_IPAD_BIN && -f $SC_IPAD_AX ]]; then
    if cmp -s <(python3 "$ROOT/scripts/m5/touchtyping_allow.py" --snapshot --constants "$SC_IPAD_AX" "$SC_ALLOW" "$SC_IPAD_BIN") "$SC_SNAPSHOT"; then
      echo "PASS uikit_ax: the SecureCharacter allow-list snapshot matches the iPad's 3.2 UIKit.axbundle and AXRuntime"
    else
      echo "FAIL uikit_ax: scripts/m5/securecharacter_allow_uikit_resolved.txt no longer matches the iPad's 3.2 UIKit.axbundle and AXRuntime (renew it with touchtyping_allow.py --snapshot --constants)"; FAILS=$((FAILS+1))
    fi
    SC_PY_IPAD="$SC_IPAD_BIN"
  else
    echo "INFO uikit_ax: no iPad 3.2 UIKit.axbundle and AXRuntime here; the allow-list is taken from the committed snapshot securecharacter_allow_uikit_resolved.txt"
  fi
  SC_ARGS=(--allow "$SC_ALLOW" --allow-source "$SC_SNAPSHOT"); SC_PY_ALLOW="$SC_ALLOW"; SC_PY_SRC="$SC_SNAPSHOT"
  SC_METHODS="$(grep -c '^method' "$SC_SNAPSHOT")"
fi
# The secure text entry sound announcement's CFString is in the bundle exactly when it was built with SecureCharacter.
if grep -q -a 'AXAnnouncementTypeSecureTextEntrySound' "$BIN"; then
  [[ $SC == 1 ]] || { echo "FAIL uikit_ax: built with SecureCharacter, but VOT2G_SECURE_CHARACTER is not set"; FAILS=$((FAILS+1)); }
elif [[ $SC == 1 ]]; then
  echo "FAIL uikit_ax: VOT2G_SECURE_CHARACTER=1, but the bundle has no secure text entry sound announcement"; FAILS=$((FAILS+1))
fi
ls -l "$BIN" | awk '{print "size " $5 " bytes"}'
lipo -info "$BIN"
if lipo -info "$BIN" | grep -q "architecture: armv6" && otool -hv "$BIN" | tail -1 | grep -q BUNDLE; then
  echo "PASS uikit_ax: armv6 MH_BUNDLE"
else
  echo "FAIL uikit_ax: not an armv6 bundle"; FAILS=$((FAILS+1))
fi
if otool -l "$BIN" | grep -q LC_CODE_SIGNATURE; then
  echo "PASS uikit_ax: signed (LC_CODE_SIGNATURE)"
else
  echo "FAIL uikit_ax: unsigned"; FAILS=$((FAILS+1))
fi
if otool -hv "$BIN" | tail -1 | grep -q TWOLEVEL; then
  echo "PASS uikit_ax: two-level namespace, as the 3GS bundle"
else
  echo "FAIL uikit_ax: not two-level"; FAILS=$((FAILS+1))
fi

got="$(otool -L "$BIN" | tail -n +2 | awk '{n=$1; sub(".*/","",n); print n}' | sort | tr '\n' ' ')"
want="$(echo $UIKAX_LIBS | tr ' ' '\n' | sort | tr '\n' ' ')"
if [[ "$got" == "$want" ]]; then
  echo "PASS uikit_ax: EXACT 13/13 LINKED LIBRARY SET MATCH WITH 3GS"
else
  echo "FAIL uikit_ax: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
fi

# Full metadata parity (no class list: every class and category of the header must match exactly).
HDROUT="$(python3 "$ROOT/scripts/m3_parity.py" --label uikit_ax --headers "$HDR" ${SC_ARGS[@]+"${SC_ARGS[@]}"} "$BIN" | grep -v "order differs")"
echo "$HDROUT" | cut -c1-400
if echo "$HDROUT" | grep -q "^FAIL" || ! echo "$HDROUT" | grep -q "EXACT 211/211 CLASS MATCH" \
   || ! echo "$HDROUT" | grep -q "EXACT 112/112 CATEGORY MATCH"; then
  echo "FAIL uikit_ax: not EXACT 211/211 classes and 112/112 categories vs the header"; FAILS=$((FAILS+1))
fi
nmeth="$(echo "$HDROUT" | sed -n 's/.*CLASS MATCH.* \([0-9]*\)\/[0-9]* method names.*/\1/p' | head -1)"
ncatm="$(echo "$HDROUT" | sed -n 's/.*CATEGORY MATCH (\([0-9]*\) methods).*/\1/p' | head -1)"
NMETHODS=$((843 + SC_METHODS))   # the 3GS's, plus SecureCharacter's two from the iPad's bundle
if [[ -n "$nmeth" && -n "$ncatm" && $((nmeth + ncatm)) -eq $NMETHODS ]]; then
  echo "PASS uikit_ax: EXACT $NMETHODS/$NMETHODS METHOD NAMES+TYPE ENCODINGS ($nmeth in classes, $ncatm in categories$( ((SC_METHODS)) && echo "; $SC_METHODS of them SecureCharacter's, as the iPad's 3.2 bundle has them"))"
else
  echo "FAIL uikit_ax: method count ${nmeth:-?}+${ncatm:-?} != $NMETHODS"; FAILS=$((FAILS+1))
fi

if [[ -f "$REF" ]]; then
  REFOUT="$(python3 "$ROOT/scripts/m3_parity.py" --label uikit_ax --reference "$REF" ${SC_ARGS[@]+"${SC_ARGS[@]}"} "$BIN" \
    | grep -v "__cfstring\|hard failures\|order differs")"
  echo "$REFOUT" | cut -c1-400
  if echo "$REFOUT" | grep -q "^FAIL" || ! echo "$REFOUT" | grep -q "EXACT 472/472 EXPORT SYMBOL MATCH"; then
    echo "FAIL uikit_ax: binary parity (classes, categories, 472 exports, dylibs) vs the 3GS"; FAILS=$((FAILS+1))
  fi
  python3 - "$ROOT" "$BIN" "$REF" "$SC_PY_ALLOW" "$SC_PY_SRC" "$SC_PY_IPAD" <<'PY' || FAILS=$((FAILS+1))
import os, re, struct, subprocess, sys
root, ours_path, ref_path, sc_allow, sc_src, sc_ipad = sys.argv[1:7]
sys.path.insert(0, root + "/scripts")
from macho_objc_dump import MachOImage
from m3_parity import cfstrings
OBJ = os.environ.get("LLVM_OBJDUMP", "llvm-objdump")
fails = 0
# SecureCharacter (VOT2G_SECURE_CHARACTER=1): its allowed CFStrings, selectors and methods, each one of
# the iPad's 3.2 UIKit.axbundle (scripts/m5/securecharacter_allow_uikit.txt).
sc = {"cfstrings": set(), "selectors": set(), "methods": {}, "constants": {}}
if sc_allow:
    sys.path.insert(0, root + "/scripts/m5")
    import touchtyping_allow
    sc = touchtyping_allow.resolve(touchtyping_allow.load(sc_allow), sc_src)[0]

# 1. __cfstring: ours minus the "VOT2G: " trace formats == the 3GS set, byte for byte.
with MachOImage(ours_path) as ours, MachOImage(ref_path) as ref:
    oc, rc = cfstrings(ours), cfstrings(ref)
trace = {x for x in oc if x[0].startswith("VOT2G: ")}
extra, missing = sorted(oc - rc - trace - sc["cfstrings"]), sorted((rc | sc["cfstrings"]) - oc)
if extra or missing:
    print(f"FAIL uikit_ax __cfstring: not 3GS strings={extra} 3GS strings missing={missing}")
    fails += 1
else:
    print(f"PASS uikit_ax: EXACT {len(rc)}/{len(rc)} 3GS __cfstring VALUES (byte for byte; "
          f"+{len(trace)} 'VOT2G: ' debug-trace formats)"
          + (f"; +{len(sc['cfstrings'])} SecureCharacter: {' '.join(v for v, _n in sorted(sc['cfstrings']))} "
             f"(the value of the iPad's 3.2 AXRuntime constant {' '.join(sorted(sc['constants']))})" if sc_allow else ""))

# 2. Selectors and imported classes referenced by the code.
def refs(path):
    img = MachOImage(path)
    S = {k[1]: v for k, v in img.sections.items()}
    sels = set()
    v = S["__objc_selrefs"]
    for a in range(v["addr"], v["addr"] + v["size"], 4):
        sels.add(img.read_cstring_va(img.read_u32_va(a), 300))
    cls = set()
    for n in ("__objc_classrefs", "__objc_superrefs"):
        v = S.get(n)
        for a in range(v["addr"], v["addr"] + v["size"], 4) if v else ():
            if a in img.bindings:
                cls.add(img.bindings[a][2])
    return sels, cls
os_, oc_ = refs(ours_path)
rs_, rc_ = refs(ref_path)
TRACE_SELS = {"UTF8String", "initWithFormat:arguments:", "_accessibilityIsSystemWideServer"}  # UIKAXDebug.m, start trace
sc_missing = sorted(sc["selectors"] - os_)
if (rs_ - os_) or (os_ - rs_ - TRACE_SELS - sc["selectors"]) or sc_missing:
    print(f"FAIL uikit_ax selectors: 3GS-only={sorted(rs_ - os_)} ours-only={sorted(os_ - rs_ - TRACE_SELS - sc['selectors'])}"
          + (f" SecureCharacter selectors missing={sc_missing}" if sc_missing else ""))
    fails += 1
else:
    print(f"PASS uikit_ax: ALL {len(rs_)} 3GS SELECTORS REFERENCED, no other selector but the "
          f"{len(os_ - rs_ - sc['selectors'])} of the VOT2G trace ({' '.join(sorted(os_ - rs_ - sc['selectors']))})"
          + (f" and SecureCharacter's {len(sc['selectors'])}, as the iPad's 3.2 bundle references them "
             f"({' '.join(sorted(sc['selectors']))})" if sc_allow else ""))
# The 3GS gcc code also lists NSObject, UIResponder and UIScrollView as superrefs for [super ...] in
# plain categories; clang sends those through the category's own class with objc_msgSendSuper2.
SUPER_ONLY = {"_OBJC_CLASS_$_NSObject", "_OBJC_CLASS_$_UIResponder", "_OBJC_CLASS_$_UIScrollView"}
if (oc_ - rc_) or (rc_ - oc_ - SUPER_ONLY):
    print(f"FAIL uikit_ax imported classes: 3GS-only={sorted(rc_ - oc_ - SUPER_ONLY)} ours-only={sorted(oc_ - rc_)}")
    fails += 1
else:
    print(f"PASS uikit_ax: SAME {len(oc_)} IMPORTED CLASSES REFERENCED (3GS superref-only: "
          f"{' '.join(sorted(x.replace('_OBJC_CLASS_$_', '') for x in rc_ - oc_))})")

# 2b. Imported symbols (nm -m): the same set but for the VOT2G trace's libc calls, NSStringFromClass
# (trace), CGPointZero (clang zero-fills a struct returned from a nil receiver) and gcc's
# _objc_empty_vtable (not used by clang's metadata).
def imports(path):
    out = subprocess.run(["nm", "-m", path], capture_output=True, text=True).stdout
    return {re.sub(r" \(from .*", "", l.split("external ", 1)[1]) for l in out.split("\n") if "(undefined" in l}
oi, ri = imports(ours_path), imports(ref_path)
OURS_EXTRA = {"_access", "_open", "_write", "_close", "_fchmod", "_getpid", "_getprogname", "_snprintf",
              "_NSStringFromClass", "_CGPointZero"}
# VOT2G crash fix (a deliberate deviation, -[UITableViewSectionElement accessibilityChildren]): its
# @try/@catch brings Objective-C exception handling, the same imports SpringBoard.axbundle's @try uses.
CRASH_FIX_EXTRA = {"_OBJC_EHTYPE_$_NSException", "__Unwind_SjLj_Register", "__Unwind_SjLj_Resume",
                   "__Unwind_SjLj_Unregister", "___objc_personality_v0", "_objc_begin_catch", "_objc_end_catch"}
if oi & CRASH_FIX_EXTRA:
    print(f"INFO uikit_ax imports: {len(oi & CRASH_FIX_EXTRA)} for the VOT2G crash fix's @try/@catch "
          f"(deliberate deviation from the 3GS): {' '.join(sorted(oi & CRASH_FIX_EXTRA))}")
OURS_EXTRA |= CRASH_FIX_EXTRA
if (oi - ri - OURS_EXTRA) or (ri - oi - {"__objc_empty_vtable"}):
    print(f"FAIL uikit_ax imports: ours-only={sorted(oi - ri - OURS_EXTRA)} 3GS-only={sorted(ri - oi - {'__objc_empty_vtable'})}")
    fails += 1
else:
    print(f"PASS uikit_ax: ALL {len(ri & oi)} 3GS IMPORTS AND NO OTHERS (but {len(oi - ri)} for the trace and clang: "
          f"{' '.join(sorted(oi - ri))}; 3GS-only: {' '.join(sorted(ri - oi))})")

# 3. Per-function reference sets (selectors, CFStrings, classes, ivars, bound symbols, callees):
# scripts/func_refs.py.
from func_refs import signatures

hdr = open(root + "/analysis/headers_3gs/UIKit_axbundle.h").read()
rootsubs = set(re.findall(r"^@interface (\S+) : NSObject\b", hdr, re.M))
MSG = {"_objc_msgSend", "_objc_msgSendSuper2", "_objc_msgSend_stret", "_objc_msgSendSuper2_stret", "dyld_stub_binder"}
def norm(x):
    k, v = x
    if k == "call" and v.startswith("___"):
        v = v[1:]   # our static helpers carry one more leading underscore than the 3GS's
    if (k, v) == ("call", "_UIKAXInstallCategoryOnClassNamed"):
        return ("sel", "installCategoryOnClassNamed:")   # VOT2G wrapper of the same message (trace)
    return (k, v)
def keep(x):
    if x[0] == "call" and x[1] in MSG:
        return False
    if x[0] == "str" and x[1].startswith("VOT2G: ") or x == ("call", "_UIKAXTrace"):
        return False
    if x[0] == "ivar":   # clang folds the ivar offsets of direct NSObject subclasses into immediates
        m = re.match(r"_OBJC_IVAR_\$_(.+?)\.", x[1])
        if m and m.group(1) in rootsubs:
            return False
    return True
# Known differences, each with its reason (a VOT2G change or a code shape this reader cannot follow).
EXPECTED = {
    "+[UIAccessibilityBundle _accessibilityStartServer]": "VOT2G: install list skips missing classes; start trace",
    "-[UIApplicationAccessibility(SafeCategory) _accessibilityInitialize]": "VOT2G: trace",
    "-[UIApplicationAccessibility(SafeCategory) accessibilityDisable]": "VOT2G: trace",
    "-[UIApplicationAccessibility(SafeCategory) _accessibilitySummaryElement]": "VOT2G: leak fix (retain/autorelease)",
    "-[UIApplicationAccessibility(SafeCategory) accessibilityAttributeValue:]": "switch dispatch through a selector table",
    "-[UIApplicationAccessibility(SafeCategory) _accessibilityMainWindow]": "3GS function range ends in the next function's string",
    "-[UIAccessibilityElementKBKey accessibilityLabel]": "switch over a string table",
    "-[UIAccessibilityElementRomanKBKey accessibilityLabel]": "switch over a string table",
    "-[UITabBarButtonAccessibility(SafeCategory) accessibilityLabel]": "switch over a string table",
    "-[UITableViewCellEditControlAccessibility(SafeCategory) accessibilityLabel]": "if-chain turned into a string table",
    "-[UIKeyboardLayoutEmojiAccessibility(SafeCategory) _accessibilityChildren]": "trait constant loaded once by clang",
    "-[UIPageControlAccessibility(SafeCategory) _accessibilityHitTest:withEvent:]": "clang zero-fills a nil stret (CGPointZero)",
    "-[UIKeyboardLayoutRomanAccessibility(SafeCategory) handleHandEvent:]": "shared static helper _UIKAXHandleHandEvent",
    "-[UIKeyboardLayoutStarAccessibility(SafeCategory) handleHandEvent:]": "shared static helper _UIKAXHandleHandEvent",
    "-[UITableViewAccessibility(Accessibility) dealloc]": "VOT2G: also removes the status-bar orientation observer",
    "-[WebPDFViewAccessibility(SafeCategory) _accessibilityPages]": "static helper _isCJK factored out (calls uscript_getScript)",
    "-[UITableViewSectionElement accessibilityChildren]": "VOT2G crash fix, deviates from the 3GS on purpose: checks the "
        "section against numberOfSections and catches exceptions (SpringBoard's Spotlight table, 2026-11-29)",
}
ours, ref = signatures(ours_path), signatures(ref_path)
nchk, unexpected, expected_seen = 0, [], []
for f in sorted(ref):
    if f not in ours:
        continue
    nchk += 1
    r = {norm(x) for x in ref[f] if keep(x)}
    o = {norm(x) for x in ours[f] if keep(x)}
    if r != o:
        (expected_seen if f in EXPECTED else unexpected).append((f, r - o, o - r))
for f, ro, oo in unexpected:
    print(f"FAIL uikit_ax refs {f}: only 3GS={sorted(ro)} only ours={sorted(oo)}")
methods = sum(1 for f in ref if f.startswith(("-[", "+[")))
if unexpected or nchk < 840:
    fails += 1
    print(f"FAIL uikit_ax: per-function references: {len(unexpected)} unexpected differences, {nchk} functions compared")
else:
    print(f"PASS uikit_ax: PER-FUNCTION REFERENCE SETS MATCH THE 3GS: {nchk} functions compared "
          f"({methods} 3GS methods), {len(expected_seen)} known differences:")
    for f, ro, oo in expected_seen:
        print(f"INFO uikit_ax refs {f}: {EXPECTED[f]}")

# 4. SecureCharacter's methods, which the 3GS lacks: each must be in ours, and reference what the iPad's
# 3.2 method of the same name does (when the iPad's bundle is here), with these deliberate differences:
# the announcement constant is VOT2G's own CFString of the same value (3.1.3's AXRuntime lacks it), and
# the iPad's ValueChanged post stays in 3.1.3's text views (UIKAXText.m), so it is not repeated here.
SC_EXPECTED = {("sym", "_UIAccessibilityValueChangedNotification"):
               "the iPad also posts ValueChanged here; VOT2G keeps 3.1.3's posts in the text views"}
sc_funcs = [f"{'+' if k == 'class_methods' else '-'}[{cls} {m['name']}]"
            for cls, methods in sc["methods"].items() for k, m in methods]
for f in sc_funcs:
    if f not in ours:
        print(f"FAIL uikit_ax refs {f}: SecureCharacter method missing")
        fails += 1
if sc_funcs and sc_ipad:
    ipad = signatures(sc_ipad)
    const = {("sym", s): ("str", v) for s, (v, _n) in sc["constants"].items()}
    for f in sc_funcs:
        if f not in ours:
            continue
        r = {const.get(norm(x), norm(x)) for x in ipad.get(f, ()) if keep(x)}
        o = {norm(x) for x in ours[f] if keep(x)}
        if not r:
            print(f"FAIL uikit_ax refs {f}: not a function of the iPad's 3.2 UIKit.axbundle")
            fails += 1
        elif (o - r) or (r - o - set(SC_EXPECTED)):
            print(f"FAIL uikit_ax refs {f}: only iPad 3.2={sorted(r - o)} only ours={sorted(o - r)}")
            fails += 1
        else:
            print(f"PASS uikit_ax refs {f}: the iPad's 3.2 references ({len(o)}), its constant as VOT2G's own CFString; "
                  + "; ".join(f"{k[1]} not referenced: {why}" for k, why in SC_EXPECTED.items() if k in r - o))
elif sc_funcs:
    print("INFO uikit_ax refs: no iPad 3.2 UIKit.axbundle here; SecureCharacter's methods not compared with the iPad's")
sys.exit(1 if fails else 0)
PY
else
  echo "INFO uikit_ax: 3GS UIKit.axbundle not present here; binary, export, string and reference parity skipped"
fi

# Every safe category's target class must exist on the 2G (class dumps of the 2G cache images).
if [[ -f "$DSC_2G" ]]; then
  mkdir -p "$REF2G_DIR"
  for img in Frameworks/UIKit.framework/UIKit PrivateFrameworks/WebCore.framework/WebCore PrivateFrameworks/WebKit.framework/WebKit; do
    out="$REF2G_DIR/$(basename "$img").h"
    [[ -s "$out" ]] || python3 "$ROOT/scripts/macho_objc_dump.py" "$DSC_2G" --cache-image "/System/Library/$img" --headers --output "$out" >/dev/null
  done
  python3 - "$ROOT" "$BIN" "$REF2G_DIR" <<'PY' || FAILS=$((FAILS+1))
import re, struct, subprocess, sys, os
root, ours_path, refdir = sys.argv[1:4]
sys.path.insert(0, root + "/scripts")
from macho_objc_dump import MachOImage
known = set()
for f in ("UIKit.h", "WebCore.h", "WebKit.h"):
    known |= set(re.findall(r"^@interface (\w+) : ", open(os.path.join(refdir, f)).read(), re.M))
# Targets: the CFString each +_initializeSafeCategory passes to -installCategoryOnClassNamed:,
# taken from our UIKAX_DEFINE_SAFE_CATEGORY uses in the sources (each also checked against the 3GS
# strings by the __cfstring check above).
src = ""
for f in sorted(os.listdir(root + "/src/UIKitAX")):
    if f.endswith(".m"):
        src += open(os.path.join(root, "src/UIKitAX", f)).read()
targets = re.findall(r'UIKAX_DEFINE_SAFE_CATEGORY\((\w+),\s*@"(\w+)"\)', src)
missing = sorted({t for _c, t in targets} - known)
if len(targets) != 96 or missing:
    print(f"FAIL uikit_ax 2G targets: {len(targets)} safe categories (96 expected), missing on the 2G: {missing}")
    sys.exit(1)
print(f"PASS uikit_ax: ALL {len(targets)} SAFE-CATEGORY TARGET CLASSES EXIST ON THE 2G "
      f"({len({t for _c, t in targets})} distinct, in the 2G UIKit / WebCore / WebKit)")
PY
else
  echo "INFO uikit_ax: 2G dyld shared cache not present here; 2G target class check skipped"
fi

python3 "$ROOT/scripts/arm_insn_check.py" "$BIN" || FAILS=$((FAILS+1))

echo "=== uikit_ax static checks: hard failures = $FAILS"
exit $FAILS
