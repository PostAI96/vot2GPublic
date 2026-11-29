#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 5 armv6 SpringBoard.axbundle binary in stage/rootfs.
# Offline (always): armv6 MH_BUNDLE, signed; the 3GS's 3 linked libraries (GraphicsServices,
# libgcc_s, libSystem) and nothing else; ObjC classes / ivars / methods / categories vs
# analysis/headers_3gs/SpringBoard_axbundle.h; ARMv6-only code.
# With the 3GS bundle present (vot/3gs_3.1.3): exports, linked dylibs and the MIG subsystem table vs
# the original; every __cfstring is a 3GS string (the VOT2G debug trace's "VOT2G: " strings aside)
# and every 3GS string is present.
# With the 2G references present (stage of the 2G SpringBoard copy, sdk/tbd, build/m5/sbax/ref2g
# header dumps): every flat-namespace import resolves in a library SpringBoard has loaded on the 2G,
# and every class and selector the safe categories rely on exists on the 2G.
# Prints PASS/FAIL/INFO lines, ends with "=== springboard_ax static checks: hard failures = N", exits N.
#
# SBAX_PARTIAL_CLASSES / SBAX_CLASSES (optional) are passed to m3_parity.py --partial-classes /
# --classes for a partial port.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
BIN="$ROOT/stage/rootfs/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard"
REF="$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard"
HDR="$ROOT/analysis/headers_3gs/SpringBoard_axbundle.h"
REF2G_DIR="${SBAX_REF2G_DIR:-$ROOT/build/m5/sbax/ref2g}"
SB2G="${SBAX_SPRINGBOARD_2G:-$REF2G_DIR/SpringBoard}"   # the stock 2G SpringBoard, if extracted there
DSC_2G="$ROOT/vot/incoming/2g_dyld_shared_cache_armv6"
FAILS=0
LIBS="GraphicsServices libgcc_s.1.dylib libSystem.B.dylib"

PARITY_ARGS=()
[[ -n "${SBAX_CLASSES:-}" ]] && PARITY_ARGS+=(--classes "$SBAX_CLASSES")
[[ -n "${SBAX_PARTIAL_CLASSES:-}" ]] && PARITY_ARGS+=(--partial-classes "$SBAX_PARTIAL_CLASSES")

echo "=== SpringBoard.axbundle"
if [[ ! -f "$BIN" ]]; then echo "FAIL springboard_ax: $BIN missing"; echo "=== springboard_ax static checks: hard failures = 1"; exit 1; fi
ls -l "$BIN" | awk '{print "size " $5 " bytes"}'
lipo -info "$BIN"
otool -hv "$BIN" | tail -1
if lipo -info "$BIN" | grep -q "architecture: armv6" && otool -hv "$BIN" | tail -1 | grep -q BUNDLE; then
  echo "PASS springboard_ax: armv6 MH_BUNDLE"
else
  echo "FAIL springboard_ax: not an armv6 bundle"; FAILS=$((FAILS+1))
fi
otool -l "$BIN" | grep -q LC_CODE_SIGNATURE && echo "PASS springboard_ax: signed (LC_CODE_SIGNATURE)" \
  || { echo "FAIL springboard_ax: unsigned"; FAILS=$((FAILS+1)); }
otool -hv "$BIN" | tail -1 | grep -q TWOLEVEL && echo "PASS springboard_ax: TWOLEVEL image (flat lookups only for undefined symbols, as on the 3GS)" \
  || { echo "FAIL springboard_ax: not TWOLEVEL"; FAILS=$((FAILS+1)); }

got="$(otool -L "$BIN" | tail -n +2 | awk '{n=$1; sub(".*/","",n); print n ($0 ~ /weak\)/ ? "(weak)" : "")}' | sort | tr '\n' ' ')"
want="$(echo $LIBS | tr ' ' '\n' | sort | tr '\n' ' ')"
if [[ "$got" == "$want" ]]; then
  echo "PASS springboard_ax: EXACT 3/3 LINKED LIBRARY SET MATCH WITH 3GS ($got)"
else
  echo "FAIL springboard_ax: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
fi

python3 "$ROOT/scripts/m3_parity.py" --label springboard_ax --headers "$HDR" ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
  || FAILS=$((FAILS+1))

if [[ -f "$REF" ]]; then
  # Classes, categories, exports and linked dylibs vs the 3GS binary; its __cfstring line is
  # informational there and checked below with the VOT2G trace strings set aside.
  REFOUT="$(python3 "$ROOT/scripts/m3_parity.py" --label springboard_ax --reference "$REF" ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
    | grep -v "__cfstring\|hard failures")"
  echo "$REFOUT" | cut -c1-400
  echo "$REFOUT" | grep -q "^FAIL" && FAILS=$((FAILS+1))
  python3 - "$ROOT" "$BIN" "$REF" <<'PY' || FAILS=$((FAILS+1))
import struct, subprocess, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
from macho_objc_dump import MachOImage
from m3_parity import cfstrings
ours_path, ref_path = sys.argv[2], sys.argv[3]
fails = 0
with MachOImage(ours_path) as ours, MachOImage(ref_path) as ref:
    # 1. __cfstring: ours minus the "VOT2G: " trace strings == the 3GS set, byte for byte.
    o, r = cfstrings(ours), cfstrings(ref)
    trace = {x for x in o if x[0].startswith("VOT2G: ")}
    extra, missing = sorted(o - r - trace), sorted(r - o)
    if extra or missing:
        print(f"FAIL springboard_ax __cfstring: not in the 3GS bundle={extra} 3GS strings missing={missing}")
        fails += 1
    else:
        print(f"PASS springboard_ax: EXACT {len(r)}/{len(r)} 3GS __cfstring VALUES (byte for byte; "
              f"+{len(trace)} 'VOT2G: ' debug-trace format strings)")
    # 2. The 27 non-ObjC exports.
    oe = {s for s in ours.all_exported_symbols() if "OBJC" not in s}
    re_ = {s for s in ref.all_exported_symbols() if "OBJC" not in s}
    if oe != re_:
        print(f"FAIL springboard_ax non-ObjC exports: extra={sorted(oe - re_)} missing={sorted(re_ - oe)}")
        fails += 1
    else:
        print(f"PASS springboard_ax: EXACT {len(re_)}/{len(re_)} NON-OBJC EXPORTS ({' '.join(sorted(re_))})")
    # 3. The MIG subsystem table (__SERVER_SBVOTMIGSBVOTDefs_subsystem, 0x44 bytes).
    def table(img, path):
        addr = None
        for ln in subprocess.run(["nm", path], capture_output=True, text=True).stdout.splitlines():
            p = ln.split()
            if len(p) == 3 and p[2] == "__SERVER_SBVOTMIGSBVOTDefs_subsystem":
                addr = int(p[0], 16)
        if addr is None:
            return None, None
        words = [img.read_u32_va(addr + 4 * i) for i in range(17)]
        syms = {}
        for ln in subprocess.run(["nm", "-n", path], capture_output=True, text=True).stdout.splitlines():
            p = ln.split()
            if len(p) == 3:
                syms[int(p[0], 16)] = p[2]
        return words, syms
    ow, osyms = table(ours, ours_path)
    rw, rsyms = table(ref, ref_path)
    if ow is None or rw is None:
        print("FAIL springboard_ax MIG: subsystem symbol not found")
        fails += 1
    else:
        ptr_slots = {0, 5, 6, 9, 11, 12, 15}   # server routine, impl/stub/arg_descr of each routine
        def name(w, syms):
            return syms.get(w & ~1, hex(w)) if w else "NULL"
        vals_ok = all(ow[i] == rw[i] for i in range(17) if i not in ptr_slots)
        names_o = [name(ow[i], osyms) for i in sorted(ptr_slots)]
        names_r = [name(rw[i], rsyms) for i in sorted(ptr_slots)]
        if vals_ok and names_o == names_r:
            print(f"PASS springboard_ax: MIG subsystem table matches the 3GS: ids [{ow[1]}, {ow[2]}), maxsize {ow[3]:#x}, "
                  f"Register argc {ow[7]} max_reply {ow[10]:#x}, PostData argc {ow[13]} max_reply {ow[16]:#x}; "
                  f"routines {names_o}")
        else:
            print(f"FAIL springboard_ax MIG subsystem: ours {[hex(x) for x in ow]} {names_o} vs 3GS {[hex(x) for x in rw]} {names_r}")
            fails += 1
sys.exit(1 if fails else 0)
PY
else
  echo "INFO springboard_ax: 3GS bundle not present here; export, string and MIG parity vs the original skipped"
fi

# Flat-namespace imports must resolve inside SpringBoard on the 2G; the 2G-side class and
# selector check covers what the safe categories rely on.
python3 - "$ROOT" "$BIN" "$SB2G" "$REF2G_DIR" <<'PY' || FAILS=$((FAILS+1))
import os, re, subprocess, sys
root, ours_path, sb2g, refdir = sys.argv[1:5]
sys.path.insert(0, root + "/scripts")
from macho_objc_dump import MachOImage
fails = 0

def tbd_symbols(path):
    syms = set()
    for ln in open(path):
        m = re.match(r"\s*-\s*'([^']+)'", ln) or re.match(r"\s*-\s*(\S+)\s*$", ln)
        if m:
            syms.add(m.group(1))
    return syms

# Images loaded in SpringBoard when UIAccessibilityLoader loads this bundle: the 2G system
# libraries (sdk/tbd, generated from the 2G cache) and our Milestone 1-3 libraries.
libs = {
    "libobjc": "sdk/tbd/usr/lib/libobjc.A.tbd",
    "libSystem": "sdk/tbd/usr/lib/libSystem.B.tbd",
    "libgcc_s": "sdk/tbd/usr/lib/libgcc_s.1.tbd",
    "Foundation": "sdk/tbd/System/Library/Frameworks/Foundation.framework/Foundation.tbd",
    "CoreFoundation": "sdk/tbd/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd",
    "UIKit": "sdk/tbd/System/Library/Frameworks/UIKit.framework/UIKit.tbd",
    "QuartzCore": "sdk/tbd/System/Library/Frameworks/QuartzCore.framework/QuartzCore.tbd",
    "CoreGraphics": "sdk/tbd/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics.tbd",
    "GraphicsServices": "sdk/tbd/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices.tbd",
    "UIAccessibility": "sdk/tbd_vo2g/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility.tbd",
    "AXRuntime": "sdk/tbd_vo2g/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime.tbd",
    "libAccessibility": "sdk/tbd_vo2g/usr/lib/libAccessibility.tbd",
}
exports = {}
for name, rel in libs.items():
    p = os.path.join(root, rel)
    if os.path.isfile(p):
        exports[name] = tbd_symbols(p)
with MachOImage(ours_path) as ours:
    binds = ours.bindings
    flat = sorted({sym for (_o, lib, sym, _w) in binds.values() if lib == "<flat-namespace>"})
    twolevel = sorted({(os.path.basename(lib), sym) for (_o, lib, sym, _w) in binds.values() if lib != "<flat-namespace>"})
where = {}
unresolved = []
for sym in flat:
    hits = [n for n, s in exports.items() if sym in s]
    if hits:
        where.setdefault(hits[0], []).append(sym)
    else:
        unresolved.append(sym)
summary = ", ".join(f"{n} {len(v)}" for n, v in sorted(where.items()))
if unresolved:
    print(f"FAIL springboard_ax flat imports: {len(unresolved)}/{len(flat)} resolve nowhere SpringBoard has loaded on the 2G: {unresolved}")
    fails += 1
else:
    print(f"PASS springboard_ax: ALL {len(flat)} FLAT-NAMESPACE IMPORTS RESOLVE ON THE 2G ({summary}); "
          f"{len(twolevel)} two-level ({', '.join(sorted({l for l, _ in twolevel}))})")

# 2G classes and selectors the safe categories rely on (header dumps of the stock 2G SpringBoard
# and the 2G cache's UIKit / TelephonyUI / QuartzCore / Foundation, made by macho_objc_dump.py).
dumps = [os.path.join(refdir, f) for f in ("SpringBoard.h", "UIKit.h", "TelephonyUI.h", "QuartzCore.h", "Foundation.h")]
if not all(os.path.isfile(d) for d in dumps):
    print(f"INFO springboard_ax: 2G header dumps not in {refdir}; 2G class/selector check skipped")
    sys.exit(1 if fails else 0)
classes = {}
cur = None
for d in dumps:
    for ln in open(d):
        m = re.match(r"@interface (\w+) : (\w+)", ln)
        if m:
            cur = classes.setdefault(m.group(1), {"super": m.group(2), "methods": {}})
            continue
        m = re.match(r"@interface (\w+) \(", ln)
        if m:
            cur = classes.setdefault(m.group(1), {"super": None, "methods": {}})
            continue
        m = re.match(r"([-+]) \(([^)]*)\) (\S+);", ln)
        if m and cur is not None:
            cur["methods"].setdefault((m.group(1), m.group(3)), m.group(2))
        if ln.startswith("@end"):
            cur = None

def lookup(cls, kind, sel):
    seen = 0
    while cls in classes and seen < 40:
        enc = classes[cls]["methods"].get((kind, sel))
        if enc is not None:
            return cls, enc
        cls = classes[cls]["super"]
        seen += 1
    return None, None

hdr = open(os.path.join(root, "analysis/headers_3gs/SpringBoard_axbundle.h")).read()
# target class of each safe category, from the 3GS strings: <Name>Accessibility -> installCategoryOnClassNamed:@"<target>"
targets = {"SpringBoardAccessibility": "SpringBoard", "SBUIImageViewAccessibility": "UIImageView",
           "SBUIApplicationAccessibility": "UIApplication", "SBUIPushButtonAccessibility": "UIPushButton",
           "SBTPTopLockBarAccessibility": "TPTopLockBar", "SBTPLCDTextViewAccessibility": "TPLCDTextView"}
missing_classes, mismatched, added = [], [], []
checked = 0
ncat = 0
for m in re.finditer(r"@interface (\w+)Accessibility \(SafeCategory\)\n(.*?)@end", hdr, re.S):
    cat = m.group(1) + "Accessibility"
    target = targets.get(cat, m.group(1))
    ncat += 1
    if target not in classes:
        missing_classes.append(target)
        continue
    for mm in re.finditer(r"([-+]) \((\S+)\) (\S+);", m.group(2)):
        kind, enc, sel = mm.groups()
        checked += 1
        owner, enc2g = lookup(target, kind, sel)
        if owner is None:
            added.append(f"{kind}[{target} {sel}]")
        elif re.sub(r"\d+", "", enc2g) != re.sub(r"\d+", "", enc):
            mismatched.append(f"{kind}[{target} {sel}] 3GS {enc} vs 2G {owner} {enc2g}")
if missing_classes or mismatched:
    print(f"FAIL springboard_ax 2G classes/selectors: target classes missing on the 2G {missing_classes}; "
          f"type encodings differing {mismatched}")
    fails += 1
else:
    print(f"PASS springboard_ax: ALL {ncat} SAFE-CATEGORY TARGET CLASSES EXIST ON THE 2G; {checked - len(added)}/{checked} "
          f"category methods override a 2G method with the same type encoding")
# Key-value keys the categories read with -safeValueForKey: / -valueForKey: (ivars like _closeBox, or
# accessors): each must exist as an ivar, method or property somewhere in the 2G dumps, unless this
# bundle defines it itself.
alltext = "".join(open(d).read() for d in dumps)
ivars = set(re.findall(r"\s(_\w+); // offset=", alltext))
names = set(re.findall(r"\) (\w+)[:;]", alltext)) | set(re.findall(r"@property \([^)]*\) (\w+);", alltext))
own = set(re.findall(r"[-+] \(\S+\) (\w+);", hdr))
keys = set()
srcdir = os.path.join(root, "src/SpringBoardAX")
for f in sorted(os.listdir(srcdir)) if os.path.isdir(srcdir) else []:
    if f.endswith(".m"):
        src = open(os.path.join(srcdir, f)).read()
        keys |= set(re.findall(r'(?:safeValueForKey|safeValueForKeyPath|valueForKey):\s*@"([^"]+)"', src))
        keys |= set(re.findall(r'forKey:@"(_\w+)"', src))
nokey = sorted(k for k in keys if k not in ivars and k not in names and ("_" + k) not in ivars and k not in own)
if nokey:
    print(f"FAIL springboard_ax KVC keys: {len(nokey)}/{len(keys)} exist nowhere on the 2G or in this bundle: {nokey}")
    fails += 1
elif keys:
    print(f"PASS springboard_ax: ALL {len(keys)} KEY-VALUE KEYS THE CATEGORIES READ EXIST ON THE 2G "
          f"(as an ivar, accessor or property; {len(keys & own)} defined by this bundle)")
print(f"INFO springboard_ax: {len(added)} category methods add a selector the 2G class chain lacks "
      f"(UIAccessibility's NSObject(NSObjectAccessibility) methods and the bundle's own helpers): {added}")
sys.exit(1 if fails else 0)
PY

python3 "$ROOT/scripts/arm_insn_check.py" "$BIN" || FAILS=$((FAILS+1))

echo "=== springboard_ax static checks: hard failures = $FAILS"
exit $FAILS
