#!/usr/bin/env python3
"""Static checks shared by the VOT2G Milestone 6 Tier B app bundles and Tier A framework bundles
(scripts/m6/check_<name>_ax.sh call this; modelled on scripts/m5/check_telephonyui_ax.sh).

Offline: armv6 MH_BUNDLE, signed, TWOLEVEL; the 3GS bundle's linked libraries (and weak flags), read
from the 3GS binary itself; ObjC classes / ivars / methods / categories vs
analysis/headers_3gs/<Name>_axbundle.h and vs the 3GS binary; exports and __cfstring values vs the
3GS binary (the flag-gated "VOT2G: " trace formats aside); ARMv6-only code.
2G side: every flat-namespace import resolves in a library the host process has loaded on the 2G
(the 2G system libraries every UIKit app loads, our Milestone 1-3 libraries, and the 2G host
executable's own LC_LOAD_DYLIBs); every two-level import exists in the 2G library it is bound to;
every safe-category target class (paired as in the 3GS +_initializeSafeCategory bodies), every
plain-category class and every failover class exists on the 2G (header dumps of the 2G app and the
2G dyld cache frameworks made by macho_objc_dump.py); category methods that override a 2G method
keep its type encoding; every key-value key the categories read exists on the 2G or in the bundle.

A partial port passes --classes (the ported classes and Class(Category)s) and optionally
--partial-classes; missing exports are then allowed only for classes not yet ported and for the
C exports named in --pending-exports, and our __cfstring values must be a subset of the 3GS set.

Prints PASS/FAIL/INFO lines; the exit status is the number of hard failures."""
import argparse
import os
import re
import subprocess
import sys

ap = argparse.ArgumentParser()
ap.add_argument("--root", required=True)
ap.add_argument("--name", required=True, help="bundle name, e.g. MobileTimer")
ap.add_argument("--label", required=True, help="report label, e.g. mobiletimer_ax")
ap.add_argument("--src", required=True, help="source directory (src/<Name>AX)")
ap.add_argument("--host-exe", default="", help="2G host executable (app) whose LC_LOAD_DYLIBs count as loaded")
ap.add_argument("--dumps", default="", help="comma-separated 2G header dumps (macho_objc_dump.py --headers)")
ap.add_argument("--classes", default="", help="partial port: ported classes and Class(Category)s")
ap.add_argument("--partial-classes", default="")
ap.add_argument("--pending-exports", default="", help="partial port: non-ObjC exports not yet ported")
ap.add_argument("--extra-tbd", default="", help="comma-separated extra 2G tbds a host process loads")
ap.add_argument("--absent", default="", help="target classes verified absent from the 2G (their category installs nothing)")
args = ap.parse_args()

root = args.root
sys.path.insert(0, root + "/scripts")
from macho_objc_dump import MachOImage  # noqa: E402
from m3_parity import cfstrings  # noqa: E402

name, label = args.name, args.label
BIN = f"{root}/stage/rootfs/System/Library/AccessibilityBundles/{name}.axbundle/{name}"
REF = f"{root}/vot/3gs_3.1.3/System/Library/AccessibilityBundles/{name}.axbundle/{name}"
HDR = f"{root}/analysis/headers_3gs/{name.replace(' ', '_')}_axbundle.h"
DEC = None
# The committed decompile (private repository), else the one scripts/vot2g/build_all.sh makes.
for gdir in (f"{root}/analysis/ghidra", os.environ.get("VOT2G_GHIDRA_OUT", f"{root}/build/ghidra")):
    for tier in ("axbundles_tierB", "axbundles_tierA"):
        for base in (name, name.replace(" ", "_")):
            p = f"{gdir}/{tier}/{base}.c"
            if DEC is None and os.path.isfile(p):
                DEC = p
partial = bool(args.classes)
fails = 0


def out(s):
    print(s, flush=True)


def fail(s):
    global fails
    fails += 1
    out(f"FAIL {label}: {s}")


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout


out(f"=== {name}.axbundle" + (" (partial port)" if partial else ""))
if not os.path.isfile(BIN):
    fail(f"{BIN} missing")
    sys.exit(fails)
out(f"size {os.path.getsize(BIN)} bytes")
lipo = run(["lipo", "-info", BIN]).strip()
hv = run(["otool", "-hv", BIN]).strip().split("\n")[-1]
out(lipo)
out(hv)
if "architecture: armv6" in lipo and "BUNDLE" in hv:
    out(f"PASS {label}: armv6 MH_BUNDLE")
else:
    fail("not an armv6 bundle")
if "LC_CODE_SIGNATURE" in run(["otool", "-l", BIN]):
    out(f"PASS {label}: signed (LC_CODE_SIGNATURE)")
else:
    fail("unsigned")
if "TWOLEVEL" in hv:
    out(f"PASS {label}: TWOLEVEL image (flat lookups only for undefined symbols, as on the 3GS)")
else:
    fail("not TWOLEVEL")


def linked(path):
    res = []
    for ln in run(["otool", "-L", path]).split("\n")[1:]:
        ln = ln.strip()
        if not ln:
            continue
        res.append(os.path.basename(ln.split(" ")[0]) + ("(weak)" if "weak)" in ln else ""))
    return sorted(res)


ours_libs, ref_libs = linked(BIN), linked(REF)
if ours_libs == ref_libs:
    out(f"PASS {label}: EXACT {len(ref_libs)}/{len(ref_libs)} LINKED LIBRARY SET MATCH WITH 3GS ({' '.join(ref_libs)})")
else:
    fail(f"linked libraries {ours_libs} != 3GS {ref_libs}")

pargs = []
if args.classes:
    pargs += ["--classes", args.classes]
if args.partial_classes:
    pargs += ["--partial-classes", args.partial_classes]
parity = run(["python3", f"{root}/scripts/m3_parity.py", "--label", label, "--headers", HDR] + pargs + [BIN])
for ln in parity.strip().split("\n"):
    if "order differs" in ln or "hard failures" in ln:
        continue
    out(ln)
    if ln.startswith("FAIL"):
        fails += 1
refpar = run(["python3", f"{root}/scripts/m3_parity.py", "--label", label, "--reference", REF] + pargs + [BIN])
for ln in refpar.strip().split("\n"):
    if "order differs" in ln or "hard failures" in ln or "__cfstring" in ln:
        continue
    if partial and "exports:" in ln:
        continue
    out(ln[:600])
    if ln.startswith("FAIL"):
        fails += 1

with MachOImage(BIN) as ours, MachOImage(REF) as ref:
    o_exp, r_exp = ours.all_exported_symbols(), ref.all_exported_symbols()
    o_cf, r_cf = cfstrings(ours), cfstrings(ref)
    binds = ours.bindings
    ours_classes = set()
    for s in o_exp:
        m = re.match(r"_OBJC_CLASS_\$_(\w+)$", s)
        if m:
            ours_classes.add(m.group(1))

# Exports (non-ObjC exports listed explicitly).
o_c = sorted(s for s in o_exp if "OBJC" not in s)
r_c = sorted(s for s in r_exp if "OBJC" not in s)
if partial:
    ported = {c for c in args.classes.split(",") if c and "(" not in c}
    pending = set(filter(None, args.pending_exports.split(",")))

    def owner(sym):
        m = re.match(r"_OBJC_(?:METACLASS|CLASS|IVAR)_\$_([A-Za-z0-9_]+?)(?:\.|$)", sym)
        return m.group(1) if m else None
    missing = sorted(r_exp - o_exp)
    extra = sorted(o_exp - r_exp)
    bad = [s for s in missing if (owner(s) is None and s not in pending) or (owner(s) in ported)]
    later = sorted({owner(s) for s in missing} - {None})
    if extra or bad:
        fail(f"exports: not in the 3GS={extra} missing although ported={bad}")
    else:
        out(f"PASS {label}: {len(o_exp & r_exp)}/{len(r_exp)} 3GS EXPORTS PRESENT, 0 extra (non-ObjC: "
            f"{' '.join(o_c) or 'none'}; not yet: {len(later)} classes"
            f"{', C exports ' + ' '.join(sorted(pending & set(missing))) if pending & set(missing) else ''})")
else:
    if o_c != r_c:
        fail(f"non-ObjC exports {o_c} != 3GS {r_c}")
    else:
        out(f"PASS {label}: EXACT {len(r_c)}/{len(r_c)} NON-OBJC EXPORTS ({' '.join(r_c)})")

# __cfstring values.
trace = {x for x in o_cf if x[0].startswith("VOT2G: ")}
extra_cf, missing_cf = sorted(o_cf - r_cf - trace), sorted(r_cf - o_cf)
if extra_cf:
    fail(f"__cfstring not in the 3GS bundle: {extra_cf}")
elif partial:
    out(f"PASS {label}: {len(o_cf - trace)}/{len(o_cf - trace)} CFSTRINGS ARE 3GS {name}.axbundle STRINGS "
        f"(byte for byte; +{len(trace)} 'VOT2G: ' debug-trace formats; the 3GS has {len(r_cf)})")
elif missing_cf:
    fail(f"__cfstring: 3GS strings missing {missing_cf}")
else:
    out(f"PASS {label}: EXACT {len(r_cf)}/{len(r_cf)} 3GS __cfstring VALUES (byte for byte; "
        f"+{len(trace)} 'VOT2G: ' debug-trace format strings)")


# ---- 2G side ----
def tbd_symbols(path):
    syms = set()
    for ln in open(path):
        m = re.match(r"\s*-\s*'([^']+)'", ln) or re.match(r"\s*-\s*(\S+)\s*$", ln)
        if m:
            syms.add(m.group(1))
        for mm in re.finditer(r"'([^']+)'", ln) if "[" in ln and "symbols" in ln else []:
            syms.add(mm.group(1))
    return syms


def tbd_for_install_name(inst):
    rel = inst.lstrip("/")
    base = os.path.splitext(rel)[0] if rel.endswith(".dylib") else rel
    for top in ("sdk/tbd_vo2g", "sdk/tbd"):
        for cand in (base + ".tbd", rel + ".tbd"):
            p = os.path.join(root, top, cand)
            if os.path.isfile(p):
                return p
    return None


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
host_libs = []
if args.host_exe and os.path.isfile(args.host_exe):
    for ln in run(["otool", "-L", args.host_exe]).split("\n")[1:]:
        ln = ln.strip()
        if ln:
            host_libs.append(ln.split(" ")[0])
    for inst in host_libs:
        t = tbd_for_install_name(inst)
        if t:
            libs.setdefault(os.path.basename(inst), os.path.relpath(t, root))
# The 2G UIKit's own LC_LOAD_DYLIBs (macho_objc_dump.py --imports --cache-image UIKit on the 2G cache),
# so loaded in every UIKit process.
for inst in ("/System/Library/Frameworks/AudioToolbox.framework/AudioToolbox",
             "/System/Library/Frameworks/AddressBook.framework/AddressBook",
             "/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration",
             "/System/Library/PrivateFrameworks/ImageIO.framework/ImageIO",
             "/System/Library/PrivateFrameworks/AppSupport.framework/AppSupport",
             "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",
             "/System/Library/PrivateFrameworks/CoreText.framework/CoreText",
             "/System/Library/PrivateFrameworks/WebCore.framework/WebCore",
             "/System/Library/PrivateFrameworks/WebKit.framework/WebKit",
             "/System/Library/PrivateFrameworks/JavaScriptCore.framework/JavaScriptCore",
             "/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit",
             "/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices",
             "/usr/lib/libicucore.A.dylib"):
    t = tbd_for_install_name(inst)
    if t:
        libs.setdefault(os.path.basename(inst), os.path.relpath(t, root))
for t in filter(None, args.extra_tbd.split(",")):
    libs.setdefault(os.path.splitext(os.path.basename(t))[0], t)
exports = {}
for n, rel in libs.items():
    p = os.path.join(root, rel)
    if os.path.isfile(p):
        exports[n] = tbd_symbols(p)
flat = sorted({sym for (_o, lib, sym, _w) in binds.values() if lib == "<flat-namespace>"})
twolevel = sorted({(lib, sym) for (_o, lib, sym, _w) in binds.values() if lib != "<flat-namespace>"})
where, unresolved = {}, []
for sym in flat:
    hits = [n for n, s in exports.items() if sym in s]
    if hits:
        where.setdefault(hits[0], []).append(sym)
    else:
        unresolved.append(sym)
summary = ", ".join(f"{n} {len(v)}" for n, v in sorted(where.items()))
host = os.path.basename(args.host_exe) if args.host_exe else "the host"
if unresolved:
    fail(f"flat imports: {len(unresolved)}/{len(flat)} resolve nowhere {host} has loaded on the 2G: {unresolved}")
else:
    out(f"PASS {label}: ALL {len(flat)} FLAT-NAMESPACE IMPORTS RESOLVE ON THE 2G ({summary})")
bad2 = []
for lib, sym in twolevel:
    t = tbd_for_install_name(lib)
    if t is None or sym not in tbd_symbols(t):
        bad2.append(f"{sym} <- {lib}")
if bad2:
    fail(f"two-level imports missing from the 2G library they bind to: {bad2}")
else:
    out(f"PASS {label}: ALL {len(twolevel)} TWO-LEVEL IMPORTS EXIST IN THE 2G LIBRARY THEY BIND TO "
        f"({', '.join(sorted({os.path.basename(lib) for lib, _ in twolevel}))})")

dumps = [d for d in args.dumps.split(",") if d]
missing_dumps = [d for d in dumps if not os.path.isfile(d)]
if not dumps or missing_dumps:
    out(f"INFO {label}: 2G header dumps missing {missing_dumps}; 2G class/selector/key checks skipped")
else:
    classes = {}
    cur = None
    for d in dumps:
        for ln in open(d):
            m = re.match(r"@interface (\w+) : (\w+)", ln)
            if m:
                cur = classes.setdefault(m.group(1), {"super": m.group(2), "methods": {}})
                if cur["super"] is None:
                    cur["super"] = m.group(2)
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

    src_text = ""
    for f in sorted(os.listdir(args.src)):
        if f.endswith(".m") or f.endswith(".h") or f.endswith(".c"):
            src_text += open(os.path.join(args.src, f)).read() + "\n"
    # Safe-category targets: ours (INSTALL_ON / installCategoryOnClassNamed: in each +_initializeSafeCategory)
    # paired against the 3GS decompile's +[X _initializeSafeCategory] bodies.
    ours_t = {}
    for m in re.finditer(r"@implementation (\w+)\s*\n(?:(?!@end).)*?\+ \(void\)_initializeSafeCategory \{(.*?)\n\}", src_text, re.S):
        mm = re.search(r'(?:INSTALL_ON\(|installCategoryOnClassNamed:)\s*@"(\w+)"', m.group(2))
        if mm:
            ours_t[m.group(1)] = mm.group(1)
    ref_t = {}
    dec = open(DEC).read() if DEC else ""
    for m in re.finditer(r"// @addr \S+ \+\[(\w+) _initializeSafeCategory\](.*?)(?=// @addr|\Z)", dec, re.S):
        mm = re.search(r'installCategoryOnClassNamed:",&cf_(\w+)', m.group(2))
        if mm:
            ref_t[m.group(1)] = mm.group(1)
    pair_bad = []
    for cat, tgt in sorted(ours_t.items()):
        lab = ref_t.get(cat)
        if lab is None or lab != re.sub(r"[^A-Za-z0-9]", "_", tgt):
            pair_bad.append(f"{cat} -> {tgt} (3GS cf_{lab})")
    if pair_bad:
        fail(f"safe-category targets differ from the 3GS +_initializeSafeCategory: {pair_bad}")
    hdr = open(HDR).read()
    missing_classes, mismatched, added, ptr_only, absent_ok = [], [], [], [], []

    def ptr_norm(e):
        """Pointer-sized argument kinds (id, Class, SEL, char *, any pointer) share one ARM ABI slot."""
        e = re.sub(r"\d+", "", e)
        e = re.sub(r"[rnNoORV](?=[\^@*#:])", "", e)  # const / in / out / bycopy ... qualifiers
        e = re.sub(r'@"[^"]*"', "@", e)
        e = re.sub(r"\^\{[^}]*\}", "P", e)
        e = re.sub(r"\^[a-zA-Z?]", "P", e)
        return re.sub(r"[@#:*]", "P", e)
    checked = 0
    ncat = 0
    for m in re.finditer(r"@interface (\w+) \((\w+)\)\n(.*?)@end", hdr, re.S):
        cat, catname, body = m.groups()
        if partial and f"{cat}({catname})" not in args.classes.split(","):
            continue
        target = ours_t.get(cat, cat)
        if cat in ours_t:
            pass
        elif re.search(rf"@interface {cat} : {cat}_super", hdr):
            target = ours_t.get(cat)
            if target is None:
                missing_classes.append(f"{cat} (no +_initializeSafeCategory target found in the source)")
                continue
        ncat += 1
        if target not in classes:
            if target in set(filter(None, args.absent.split(","))):
                absent_ok.append(f"{cat} -> {target}")
            else:
                missing_classes.append(target)
            continue
        for mm in re.finditer(r"([-+]) \((\S+)\) (\S+);", body):
            kind, enc, sel = mm.groups()
            checked += 1
            owner_cls, enc2g = lookup(target, kind, sel)
            if owner_cls is None:
                added.append(f"{kind}[{target} {sel}]")
            elif re.sub(r"\d+", "", enc2g) != re.sub(r"\d+", "", enc):
                if ptr_norm(enc2g) == ptr_norm(enc):
                    ptr_only.append(f"{kind}[{target} {sel}] 3GS {enc} vs 2G {enc2g}")
                else:
                    mismatched.append(f"{kind}[{target} {sel}] 3GS {enc} vs 2G {owner_cls} {enc2g}")
    if missing_classes or mismatched:
        fail(f"2G classes/selectors: target classes missing on the 2G {missing_classes}; "
             f"type encodings differing {mismatched}")
    else:
        plain = sorted({c for c in re.findall(r"@implementation (\w+) \(", src_text) if c not in ours_t})
        parts = []
        if ours_t:
            parts.append("safe categories on " + ", ".join(sorted(set(ours_t.values()))))
        if plain:
            parts.append("plain categories on " + ", ".join(plain))
        out(f"PASS {label}: ALL {ncat - len(absent_ok)} CATEGORY TARGET CLASSES EXIST ON THE 2G"
            f"{f' ({len(absent_ok)} more verified absent, see INFO)' if absent_ok else ''} ({'; '.join(parts)}); "
            f"{checked - len(added)}/{checked} category methods override a 2G method with the same type encoding")
    if absent_ok:
        out(f"INFO {label}: {len(absent_ok)} safe-category target classes do not exist on the 2G (checked against the "
            f"2G dyld cache and host executable; -installCategoryOnClassNamed: logs and installs nothing there, as "
            f"on any 3GS process without the class): {absent_ok}")
    out(f"INFO {label}: {len(added)} category methods add a selector the 2G class chain lacks: {added}")
    if ptr_only:
        out(f"INFO {label}: {len(ptr_only)} overrides differ from the 2G only in the kind of a pointer-sized "
            f"argument or return (same ABI): {ptr_only}")
    fo = sorted(set(re.findall(r'handleFailoversForClassNamed:@"(\w+)"', src_text)))
    # A failover class may be one of this bundle's own classes (MediaPlayerFramework registers its
    # MediaVolumeSliderAccessibility category class, as on the 3GS); it exists once the bundle loads.
    fo_own = [c for c in fo if c not in classes and c in ours_classes]
    fo_missing = [c for c in fo if c not in classes and c not in ours_classes]
    if fo:
        if fo_missing:
            fail(f"failover classes missing on the 2G: {fo_missing}")
        else:
            out(f"PASS {label}: ALL {len(fo)} FAILOVER CLASSES EXIST ON THE 2G ({', '.join(fo)}"
                f"{'; defined by this bundle: ' + ', '.join(fo_own) if fo_own else ''})")
    ncls = sorted(set(re.findall(r'NSClassFromString\(@"(\w+)"\)', src_text)))
    install = re.findall(r'InstallSafeCategory\(@"(\w+)"\)', src_text)
    ncls = [c for c in ncls if c not in install and c not in ours_t]
    ncls_missing = [c for c in ncls if c not in classes]
    if ncls:
        if ncls_missing:
            out(f"INFO {label}: NSClassFromString classes not in the 2G dumps (looked up at run time; "
                f"Nil then, as the 3GS code allows): {ncls_missing}")
        out(f"INFO {label}: {len(ncls) - len(ncls_missing)}/{len(ncls)} NSClassFromString classes exist on the 2G")
    # Key-value keys read with -safeValueForKey: / -valueForKey: / ...KeyPath:.
    alltext = "".join(open(d).read() for d in dumps)
    ivars = set(re.findall(r"\s(_?\w+); // offset=", alltext))
    names = set(re.findall(r"\) (\w+)[:;]", alltext)) | set(re.findall(r"@property \([^)]*\) (\w+);", alltext))
    own = set(re.findall(r"[-+] \(\S+\) (\w+);", hdr))
    # Methods every AX-enabled process has from our own UIKit.axbundle and UIAccessibility (3GS headers).
    for extra in ("UIKit_axbundle.h", "UIAccessibility.h"):
        ep = os.path.join(root, "analysis/headers_3gs", extra)
        if os.path.isfile(ep):
            names |= set(re.findall(r"[-+] \(\S+\) (\w+)[:;]", open(ep).read()))
    keys = set(re.findall(r'(?:safeValueForKey|valueForKey|safeValueForKeyPath|valueForKeyPath):\s*@"([^"]+)"', src_text))
    flat_keys = set()
    for k in keys:
        flat_keys |= set(k.split("."))
    nokey = sorted(k for k in flat_keys if k not in ivars and k not in names and ("_" + k) not in ivars and k not in own)
    if nokey:
        fail(f"KVC keys: {len(nokey)}/{len(flat_keys)} exist nowhere on the 2G or in this bundle: {nokey}")
    elif flat_keys:
        out(f"PASS {label}: ALL {len(flat_keys)} KEY-VALUE KEYS THE CATEGORIES READ EXIST ON THE 2G "
            f"(as an ivar, accessor or property; {len(flat_keys & own)} defined by this bundle)")
    if install:
        present = [c for c in install if c in ours_classes]
        skipped = [c for c in install if c not in ours_classes]
        out(f"INFO {label}: install list {len(present)}/{len(install)} safe categories in this build"
            + (f"; skipped at run time until ported: {skipped}" if skipped else " (the skip guard never fires)"))

arm = subprocess.run(["python3", f"{root}/scripts/arm_insn_check.py", BIN], capture_output=True, text=True)
for ln in arm.stdout.strip().split("\n"):
    out(ln)
if arm.returncode != 0:
    fails += 1
sys.exit(fails)
