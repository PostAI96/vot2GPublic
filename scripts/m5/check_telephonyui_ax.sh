#!/usr/bin/env bash
# Static checks for the VOT2G Milestone 5 armv6 TelephonyUIFramework.axbundle binary in stage/rootfs.
# Offline (always): armv6 MH_BUNDLE, signed; the 3GS's 3 linked libraries (libAccessibility,
# libgcc_s, libSystem) and nothing else; ObjC classes / ivars / methods / categories vs
# analysis/headers_3gs/TelephonyUIFramework_axbundle.h; ARMv6-only code.
# With the 3GS bundle present (vot/3gs_3.1.3): exports and linked dylibs vs
# the original; every __cfstring is a 3GS string (the VOT2G debug trace's "VOT2G: " strings aside)
# and every 3GS string is present.
# With the 2G references present (stage of the 2G SpringBoard copy, sdk/tbd, build/m5/tpax/ref2g
# header dumps): every flat-namespace import resolves in a library a TelephonyUI host process (SpringBoard, MobilePhone) has loaded on the 2G,
# and every class and selector the safe categories rely on exists on the 2G.
# Prints PASS/FAIL/INFO lines, ends with "=== telephonyui_ax static checks: hard failures = N", exits N.
#
# TPAX_PARTIAL_CLASSES / TPAX_CLASSES (optional) are passed to m3_parity.py --partial-classes /
# --classes for a partial port.
set -uo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
BIN="$ROOT/stage/rootfs/System/Library/AccessibilityBundles/TelephonyUIFramework.axbundle/TelephonyUIFramework"
REF="$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles/TelephonyUIFramework.axbundle/TelephonyUIFramework"
HDR="$ROOT/analysis/headers_3gs/TelephonyUIFramework_axbundle.h"
REF2G_DIR="${TPAX_REF2G_DIR:-$ROOT/build/m5/tpax/ref2g}"
DSC_2G="$ROOT/vot/incoming/2g_dyld_shared_cache_armv6"
FAILS=0
LIBS="libAccessibility.dylib libgcc_s.1.dylib libSystem.B.dylib"

PARITY_ARGS=()
[[ -n "${TPAX_CLASSES:-}" ]] && PARITY_ARGS+=(--classes "$TPAX_CLASSES")
[[ -n "${TPAX_PARTIAL_CLASSES:-}" ]] && PARITY_ARGS+=(--partial-classes "$TPAX_PARTIAL_CLASSES")

echo "=== TelephonyUIFramework.axbundle"
if [[ ! -f "$BIN" ]]; then echo "FAIL telephonyui_ax: $BIN missing"; echo "=== telephonyui_ax static checks: hard failures = 1"; exit 1; fi
ls -l "$BIN" | awk '{print "size " $5 " bytes"}'
lipo -info "$BIN"
otool -hv "$BIN" | tail -1
if lipo -info "$BIN" | grep -q "architecture: armv6" && otool -hv "$BIN" | tail -1 | grep -q BUNDLE; then
  echo "PASS telephonyui_ax: armv6 MH_BUNDLE"
else
  echo "FAIL telephonyui_ax: not an armv6 bundle"; FAILS=$((FAILS+1))
fi
otool -l "$BIN" | grep -q LC_CODE_SIGNATURE && echo "PASS telephonyui_ax: signed (LC_CODE_SIGNATURE)" \
  || { echo "FAIL telephonyui_ax: unsigned"; FAILS=$((FAILS+1)); }
otool -hv "$BIN" | tail -1 | grep -q TWOLEVEL && echo "PASS telephonyui_ax: TWOLEVEL image (flat lookups only for undefined symbols, as on the 3GS)" \
  || { echo "FAIL telephonyui_ax: not TWOLEVEL"; FAILS=$((FAILS+1)); }

got="$(otool -L "$BIN" | tail -n +2 | awk '{n=$1; sub(".*/","",n); print n ($0 ~ /weak\)/ ? "(weak)" : "")}' | sort | tr '\n' ' ')"
want="$(echo $LIBS | tr ' ' '\n' | sort | tr '\n' ' ')"
if [[ "$got" == "$want" ]]; then
  echo "PASS telephonyui_ax: EXACT 3/3 LINKED LIBRARY SET MATCH WITH 3GS ($got)"
else
  echo "FAIL telephonyui_ax: linked libraries [$got] != 3GS [$want]"; FAILS=$((FAILS+1))
fi

python3 "$ROOT/scripts/m3_parity.py" --label telephonyui_ax --headers "$HDR" ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
  || FAILS=$((FAILS+1))

if [[ -f "$REF" ]]; then
  # Classes, categories, exports and linked dylibs vs the 3GS binary; its __cfstring line is
  # informational there and checked below with the VOT2G trace strings set aside.
  REFOUT="$(python3 "$ROOT/scripts/m3_parity.py" --label telephonyui_ax --reference "$REF" ${PARITY_ARGS[@]+"${PARITY_ARGS[@]}"} "$BIN" \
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
        print(f"FAIL telephonyui_ax __cfstring: not in the 3GS bundle={extra} 3GS strings missing={missing}")
        fails += 1
    else:
        print(f"PASS telephonyui_ax: EXACT {len(r)}/{len(r)} 3GS __cfstring VALUES (byte for byte; "
              f"+{len(trace)} 'VOT2G: ' debug-trace format strings)")
    # 2. The 2 non-ObjC exports (__Failover, _accessibilityLocalizedString).
    oe = {s for s in ours.all_exported_symbols() if "OBJC" not in s}
    re_ = {s for s in ref.all_exported_symbols() if "OBJC" not in s}
    if oe != re_:
        print(f"FAIL telephonyui_ax non-ObjC exports: extra={sorted(oe - re_)} missing={sorted(re_ - oe)}")
        fails += 1
    else:
        print(f"PASS telephonyui_ax: EXACT {len(re_)}/{len(re_)} NON-OBJC EXPORTS ({' '.join(sorted(re_))})")
sys.exit(1 if fails else 0)
PY
else
  echo "INFO telephonyui_ax: 3GS bundle not present here; export, string and MIG parity vs the original skipped"
fi

# Flat-namespace imports must resolve inside a TelephonyUI host process on the 2G; the 2G-side class and
# selector check covers what the safe categories rely on.
python3 - "$ROOT" "$BIN" "$REF2G_DIR" <<'PY' || FAILS=$((FAILS+1))
import os, re, subprocess, sys
root, ours_path, refdir = sys.argv[1:4]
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

# Images loaded in the host process when UIAccessibilityLoader loads this bundle: the 2G system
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
    print(f"FAIL telephonyui_ax flat imports: {len(unresolved)}/{len(flat)} resolve nowhere a TelephonyUI host process (SpringBoard, MobilePhone) has loaded on the 2G: {unresolved}")
    fails += 1
else:
    print(f"PASS telephonyui_ax: ALL {len(flat)} FLAT-NAMESPACE IMPORTS RESOLVE ON THE 2G ({summary}); "
          f"{len(twolevel)} two-level ({', '.join(sorted({l for l, _ in twolevel}))})")

# 2G classes and selectors the safe categories rely on (header dumps of the 2G cache's TelephonyUI / UIKit / Foundation
# and the stock 2G SpringBoard (for SBAwayView/SBAwayController keys), made by macho_objc_dump.py).
dumps = [os.path.join(refdir, f) for f in ("TelephonyUI.h", "UIKit.h", "Foundation.h", "SpringBoard.h")]
if not all(os.path.isfile(d) for d in dumps):
    print(f"INFO telephonyui_ax: 2G header dumps not in {refdir}; 2G class/selector check skipped")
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

hdr = open(os.path.join(root, "analysis/headers_3gs/TelephonyUIFramework_axbundle.h")).read()
# target class of each safe category, from the 3GS strings: <Name>Accessibility -> installCategoryOnClassNamed:@"<target>"
# target class = category name minus "Accessibility" (3GS strings: TPLockTextView, ..., TPCallWaitingButton)
targets = {}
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
    print(f"FAIL telephonyui_ax 2G classes/selectors: target classes missing on the 2G {missing_classes}; "
          f"type encodings differing {mismatched}")
    fails += 1
else:
    print(f"PASS telephonyui_ax: ALL {ncat} SAFE-CATEGORY TARGET CLASSES EXIST ON THE 2G; {checked - len(added)}/{checked} "
          f"category methods override a 2G method with the same type encoding")
# Key-value keys the categories read with -safeValueForKey: / -valueForKey: (ivars like _closeBox, or
# accessors): each must exist as an ivar, method or property somewhere in the 2G dumps, unless this
# bundle defines it itself.
alltext = "".join(open(d).read() for d in dumps)
ivars = set(re.findall(r"\s(_\w+); // offset=", alltext))
names = set(re.findall(r"\) (\w+)[:;]", alltext)) | set(re.findall(r"@property \([^)]*\) (\w+);", alltext))
own = set(re.findall(r"[-+] \(\S+\) (\w+);", hdr))
keys = set()
srcdir = os.path.join(root, "src/TelephonyUIAX")
for f in sorted(os.listdir(srcdir)) if os.path.isdir(srcdir) else []:
    if f.endswith(".m"):
        src = open(os.path.join(srcdir, f)).read()
        keys |= set(re.findall(r'(?:safeValueForKey|safeValueForKeyPath|valueForKey):\s*@"([^"]+)"', src))
        keys |= set(re.findall(r'forKey:@"(_\w+)"', src))
nokey = sorted(k for k in keys if k not in ivars and k not in names and ("_" + k) not in ivars and k not in own)
if nokey:
    print(f"FAIL telephonyui_ax KVC keys: {len(nokey)}/{len(keys)} exist nowhere on the 2G or in this bundle: {nokey}")
    fails += 1
elif keys:
    print(f"PASS telephonyui_ax: ALL {len(keys)} KEY-VALUE KEYS THE CATEGORIES READ EXIST ON THE 2G "
          f"(as an ivar, accessor or property; {len(keys & own)} defined by this bundle)")
print(f"INFO telephonyui_ax: {len(added)} category methods add a selector the 2G class chain lacks "
      f"(UIAccessibility's NSObject(NSObjectAccessibility) methods and the bundle's own helpers): {added}")
sys.exit(1 if fails else 0)
PY

python3 "$ROOT/scripts/arm_insn_check.py" "$BIN" || FAILS=$((FAILS+1))

echo "=== telephonyui_ax static checks: hard failures = $FAILS"
exit $FAILS
