#!/usr/bin/env python3
"""Deep static checks shared by the VOT2G Milestone 6 Tier A app-bundle check scripts
(scripts/m6/check_<name>_ax.sh: Preferences, MobilePhone, MobileMusicPlayer, MobileSafari, MobileSMS,
MobileMail, MobileAddressBook). The shell wrapper does the Mach-O header, signature, linked-library and
m3_parity checks; this script does the rest and prints PASS / FAIL / INFO lines, then exits with the
number of FAIL lines.

Against the 3GS bundle (--ref):
  1. __cfstring: ours minus the "VOT2G: " trace strings == the 3GS set byte for byte
     (partial port: a subset, the missing count reported).
  2. exports: exactly the 3GS set (partial: a subset); the non-ObjC exports listed separately.
  3. imports: every symbol we import is a 3GS import (or one of the trace's own), bound the same way
     (flat lookup or the same two-level library); full port: every 3GS import is ours too
     (__objc_empty_vtable aside, which clang does not emit).
Against the 2G (--host: the stock 2G app executable, --dsc: the 2G dyld shared cache):
  4. every flat-namespace import resolves in an image the app has loaded: the app itself, its
     load-command closure in the 2G cache, and our Milestone 1-3 libraries (sdk/tbd_vo2g); every
     two-level import is exported by that library on the 2G (sdk/tbd).
  5. every safe-category target class (from APPAX_DEFINE_SAFE_CATEGORY(Name, @"Target") in the sources)
     and every class named by NSClassFromString(@"...") / handleFailoversForClassNamed:@"..." exists in
     that closure (classes listed with --known-missing are reported as INFO with the reason); every
     category method either overrides a 2G method of the same type encoding or adds a selector (INFO).
  6. every key-value key the sources read with safeValueForKey: / valueForKey: / safeValueForKeyPath:
     exists on the 2G as an ivar, accessor or property, or is a method of this bundle.
"""

import argparse
import json
import os
import re
import struct
import sys

ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
from macho_objc_dump import MachOImage  # noqa: E402
from inspect_dsc import DyldSharedCache  # noqa: E402
from m3_parity import cfstrings  # noqa: E402

# Imports the VOT2G trace adds (AppAXTrace: open/fchmod/write/close/access, snprintf, getpid,
# getprogname, CFAbsoluteTimeGetCurrent; [NSString alloc] for the message).
TRACE_IMPORTS = {
    "_access", "_close", "_fchmod", "_getpid", "_getprogname", "_open", "_snprintf", "_write",
    "_CFAbsoluteTimeGetCurrent", "_NSStringFromClass", "_OBJC_CLASS_$_NSString", "_NSClassFromString",
    "_fopen", "_fclose", "_fprintf",  # the Tier B trace (first worker's style) appends with stdio
}
# Selectors only the VOT2G trace sends (AppAXTrace, the bundle-loaded and +accessibilityBundles lines).
TRACE_SELECTORS = {"UTF8String", "initWithFormat:arguments:", "mainBundle", "bundleIdentifier", "alloc", "release", "count"}
# Imports the 3GS has that clang does not emit for our ObjC (a thumb-era runtime data symbol).
REF_ONLY_OK = {"__objc_empty_vtable"}

FAILS = 0


def ok(msg):
    print(f"PASS {msg}")


def fail(msg):
    global FAILS
    FAILS += 1
    print(f"FAIL {msg}")


def info(msg):
    print(f"INFO {msg}")


def imports_of(img):
    """{symbol: library} with library '<flat-namespace>' or a dylib basename."""
    out = {}
    for (_o, lib, sym, _w) in img.bindings.values():
        if not sym:
            continue
        out[sym] = lib if lib == "<flat-namespace>" else os.path.basename(lib)
    for (_ord, lib, sym, _w) in img.symbols["undefs"]:
        if sym and sym not in out:
            out[sym] = "<flat-namespace>" if lib in ("<flat/dynamic>", "<flat-namespace>") else os.path.basename(lib)
    return out


def tbd_symbols(path):
    syms = set()
    for ln in open(path):
        m = re.match(r"\s*-\s*'([^']+)'", ln) or re.match(r"\s*-\s*(\S+)\s*$", ln)
        if m:
            syms.add(m.group(1))
    return syms


def tbd_for(install_path):
    stems = [install_path.lstrip("/")]
    if install_path.endswith(".dylib"):
        stems.append(install_path.lstrip("/")[:-len(".dylib")])
    for base in ("sdk/tbd_vo2g", "sdk/tbd"):
        for stem in stems:
            p = os.path.join(ROOT, base, stem + ".tbd")
            if os.path.isfile(p):
                return p
    # Frameworks with Versions/A install names (IOKit) have the tbd at the top level.
    m = re.match(r"(.*\.framework)/Versions/[^/]+/(\w+)$", install_path)
    if m:
        p = os.path.join(ROOT, "sdk/tbd", m.group(1).lstrip("/"), m.group(2) + ".tbd")
        if os.path.isfile(p):
            return p
    return None


def host_closure(host_exe, dsc_path, cache_dir):
    """Images loaded in the app process: the executable, its load-command closure in the 2G cache,
    and the Milestone 1-3 libraries UIKit loads when accessibility is on. Cached as JSON."""
    cache = os.path.join(cache_dir, "closure.json")
    if os.path.isfile(cache) and os.path.getmtime(cache) >= os.path.getmtime(host_exe):
        return json.load(open(cache))
    dsc = DyldSharedCache(dsc_path)
    in_cache = {im["path"] for im in dsc.images}
    order, todo, seen = [], [], set()
    with MachOImage(host_exe) as exe:
        todo.extend(d["path"] for d in exe.dylibs if d["kind"] != "ID")
    # UIKit loads UIAccessibility (Milestone 3) when application accessibility is on; it links
    # AXRuntime and libAccessibility.
    todo.extend(["/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility",
                 "/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime",
                 "/usr/lib/libAccessibility.dylib"])
    missing = []
    while todo:
        p = todo.pop(0)
        if p in seen:
            continue
        seen.add(p)
        order.append(p)
        if p in in_cache:
            with MachOImage(dsc_path, dsc=dsc, image_path=p) as im:
                todo.extend(d["path"] for d in im.dylibs if d["kind"] != "ID")
        elif tbd_for(p) is None:
            missing.append(p)
    data = {"images": order, "in_cache": sorted(p for p in order if p in in_cache), "missing": missing}
    os.makedirs(cache_dir, exist_ok=True)
    json.dump(data, open(cache, "w"), indent=1)
    return data


def image_exports(path, dsc_path, dsc_holder):
    t = tbd_for(path)
    if t:
        return tbd_symbols(t)
    if dsc_holder.get("dsc") is None:
        dsc_holder["dsc"] = DyldSharedCache(dsc_path)
    try:
        with MachOImage(dsc_path, dsc=dsc_holder["dsc"], image_path=path) as im:
            return im.all_exported_symbols()
    except ValueError:
        return set()


def dump_headers(path, dsc_path, cache_dir, is_cache_image):
    name = path.strip("/").replace("/", "_") + ".h"
    out = os.path.join(cache_dir, "dumps", name)
    if not os.path.isfile(out):
        os.makedirs(os.path.dirname(out), exist_ok=True)
        import subprocess
        cmd = [sys.executable, os.path.join(ROOT, "scripts/macho_objc_dump.py"), "--headers", "--output", out]
        if is_cache_image:
            cmd += ["--cache-image", path, dsc_path]
        else:
            cmd += [path]
        subprocess.run(cmd, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return out if os.path.isfile(out) else None


def parse_dump(path, classes, where):
    cur = None
    for ln in open(path, encoding="utf-8", errors="replace"):
        m = re.match(r"@interface (\w+) : (\w+)", ln)
        if m:
            cur = classes.setdefault(m.group(1), {"super": m.group(2), "methods": {}, "ivars": set(), "props": set()})
            if cur["super"] is None:
                cur["super"] = m.group(2)
            where.setdefault(m.group(1), os.path.basename(path))
            continue
        m = re.match(r"@interface (\w+) \(", ln)
        if m:
            cur = classes.setdefault(m.group(1), {"super": None, "methods": {}, "ivars": set(), "props": set()})
            continue
        m = re.match(r"@interface (\w+)(?: <[^>]*>)? // instanceSize", ln)
        if m:
            cur = classes.setdefault(m.group(1), {"super": None, "methods": {}, "ivars": set(), "props": set()})
            where.setdefault(m.group(1), os.path.basename(path))
            continue
        if ln.startswith("@protocol"):
            cur = None
            continue
        if cur is None:
            continue
        m = re.match(r"([-+]) \((.*)\) (\S+); // imp", ln)
        if m:
            cur["methods"].setdefault((m.group(1), m.group(3)), m.group(2))
            continue
        m = re.match(r"\s+.* (\w+); // offset=", ln)
        if m:
            cur["ivars"].add(m.group(1))
            continue
        m = re.match(r"@property \([^)]*\) .*?(\w+);", ln)
        if m:
            cur["props"].add(m.group(1))
            continue
        if ln.startswith("@end"):
            cur = None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", required=True)
    ap.add_argument("--bin", required=True)
    ap.add_argument("--ref", required=True, help="3GS bundle binary")
    ap.add_argument("--header", required=True, help="analysis/headers_3gs/<Name>_axbundle.h")
    ap.add_argument("--src", required=True, help="source directory (for safe-category targets and KVC keys)")
    ap.add_argument("--host", help="stock 2G app executable")
    ap.add_argument("--dsc", default=os.path.join(ROOT, "vot/incoming/2g_dyld_shared_cache_armv6"))
    ap.add_argument("--cache-dir", required=True, help="where the 2G closure and header dumps are cached")
    ap.add_argument("--partial", action="store_true", help="partial port: subsets allowed, missing counted")
    ap.add_argument("--known-missing", default="", help="Class=reason;Class=reason: 2G-absent classes (INFO)")
    ap.add_argument("--dead-keys", default="", help="key=reason;...: keys read only by a category whose target "
                    "class is absent on the 2G (listed with --known-missing), so never sent there (INFO)")
    ap.add_argument("--encoding-ok", default="", help="-[Class sel]=reason;...: category methods whose 3GS type "
                    "encoding differs from the 2G method only in a same-size, forwarded argument (INFO)")
    ap.add_argument("--provided-keys", default="", help="key=Provider;...: keys answered by another 3GS axbundle's "
                    "category (its analysis/headers_3gs/<Provider>_axbundle.h must define the selector)")
    ap.add_argument("--dict-keys", default="", help="comma-separated keys read with -valueForKey: from dictionaries the "
                    "app builds: each must occur as a string in the 2G app executable instead")
    args = ap.parse_args()
    label = args.label
    known_missing = dict(kv.split("=", 1) for kv in args.known_missing.split(";") if "=" in kv)
    encoding_ok = dict(kv.split("=", 1) for kv in args.encoding_ok.split(";") if "=" in kv)

    with MachOImage(args.bin) as ours, MachOImage(args.ref) as ref:
        # 1. __cfstring
        o, r = cfstrings(ours), cfstrings(ref)
        trace = {x for x in o if x[0].startswith("VOT2G: ")}
        extra, missing = sorted(o - r - trace), sorted(r - o)
        if extra or (missing and not args.partial):
            fail(f"{label} __cfstring: not in the 3GS bundle={extra} 3GS strings missing={missing}")
        elif missing:
            ok(f"{label}: {len(r) - len(missing)}/{len(r)} 3GS __cfstring VALUES present byte for byte, none foreign "
                f"(partial port: {len(missing)} not yet; +{len(trace)} 'VOT2G: ' trace formats)")
        else:
            ok(f"{label}: EXACT {len(r)}/{len(r)} 3GS __cfstring VALUES (byte for byte; +{len(trace)} 'VOT2G: ' trace formats)")

        # 2. exports
        oe, re_ = ours.all_exported_symbols(), ref.all_exported_symbols()
        if oe - re_ or (re_ - oe and not args.partial):
            fail(f"{label} exports: extra={sorted(oe - re_)} missing={sorted(re_ - oe)}")
        elif re_ - oe:
            ok(f"{label}: {len(oe)}/{len(re_)} 3GS EXPORTS present, none extra (partial port; not yet: "
                f"{len(re_ - oe)})")
        else:
            ok(f"{label}: EXACT {len(re_)}/{len(re_)} EXPORT SYMBOL MATCH")
        onx = sorted(s for s in oe if "OBJC" not in s)
        rnx = sorted(s for s in re_ if "OBJC" not in s)
        if onx == rnx:
            ok(f"{label}: EXACT {len(rnx)}/{len(rnx)} NON-OBJC EXPORTS ({' '.join(rnx)})")
        elif set(onx) <= set(rnx) and args.partial:
            ok(f"{label}: {len(onx)}/{len(rnx)} NON-OBJC EXPORTS ({' '.join(onx)}; not yet: "
                f"{' '.join(sorted(set(rnx) - set(onx)))})")
        else:
            fail(f"{label} non-ObjC exports {onx} != 3GS {rnx}")

        # 3. imports and how they bind
        oi, ri = imports_of(ours), imports_of(ref)
        foreign = sorted(s for s in oi if s not in ri and s not in TRACE_IMPORTS)
        rebound = sorted(f"{s} ({oi[s]} vs 3GS {ri[s]})" for s in oi if s in ri and oi[s] != ri[s])
        absent = sorted(s for s in ri if s not in oi and s not in REF_ONLY_OK)
        trace_used = sorted(s for s in oi if s not in ri and s in TRACE_IMPORTS)
        if foreign or rebound or (absent and not args.partial):
            fail(f"{label} imports: not imported by the 3GS={foreign} bound differently={rebound} 3GS imports missing={absent}")
        else:
            what = "ALL" if not absent else f"{len(ri) - len(absent) - len(REF_ONLY_OK & set(ri))} of the"
            ok(f"{label}: {what} {len(ri)} 3GS IMPORTS, each bound as on the 3GS (flat or the same library), no other "
                f"but {len(trace_used)} for the VOT2G trace ({' '.join(trace_used)}); 3GS-only: "
                f"{' '.join(sorted(REF_ONLY_OK & set(ri)))}"
                + (f"; partial port, not yet: {len(absent)}" if absent else ""))

        # 3b. selectors: every 3GS selector is referenced, and no other but the trace's.
        def selrefs(img):
            out = set()
            data = img.read_section_bytes("__DATA", "__objc_selrefs") or b""
            for i in range(0, len(data) - 3, 4):
                out.add(img.read_cstring_va(struct.unpack_from("<I", data, i)[0]))
            return out
        osel, rsel = selrefs(ours), selrefs(ref)
        sel_extra = sorted(osel - rsel - TRACE_SELECTORS)
        sel_missing = sorted(rsel - osel)
        if sel_extra or (sel_missing and not args.partial):
            fail(f"{label} selectors: not referenced by the 3GS={sel_extra} 3GS selectors missing={sel_missing}")
        elif sel_missing:
            ok(f"{label}: {len(rsel) - len(sel_missing)}/{len(rsel)} 3GS SELECTORS REFERENCED, no other but the trace's "
               f"(partial port: {len(sel_missing)} not yet)")
        else:
            ok(f"{label}: ALL {len(rsel)} 3GS SELECTORS REFERENCED, no other but {len(osel - rsel)} of the VOT2G trace "
               f"({' '.join(sorted(osel - rsel))})")

        flat = sorted(s for s, lib in oi.items() if lib == "<flat-namespace>")
        twolevel = sorted((lib, s) for s, lib in oi.items() if lib != "<flat-namespace>")

    if not args.host or not os.path.isfile(args.host) or not os.path.isfile(args.dsc):
        info(f"{label}: 2G app executable or 2G cache not present; 2G resolution checks skipped")
        return

    # 4. flat imports resolve in the app process on the 2G; two-level ones in their library.
    clos = host_closure(args.host, args.dsc, args.cache_dir)
    dsc_holder = {}
    exports = {}
    with MachOImage(args.host) as exe:
        exports[os.path.basename(args.host) + " (app)"] = exe.all_exported_symbols()
    for p in clos["images"]:
        exports[p] = image_exports(p, args.dsc, dsc_holder)
    if clos["missing"]:
        info(f"{label}: closure images with neither a 2G cache entry nor a tbd: {clos['missing']}")
    where, unresolved = {}, []
    for sym in flat:
        hits = [n for n, s in exports.items() if sym in s]
        if hits:
            where.setdefault(os.path.basename(hits[0]).split(" ")[0], []).append(sym)
        else:
            unresolved.append(sym)
    summary = ", ".join(f"{n} {len(v)}" for n, v in sorted(where.items()))
    if unresolved:
        fail(f"{label} flat imports: {len(unresolved)}/{len(flat)} resolve nowhere in the 2G app process: {unresolved}")
    else:
        ok(f"{label}: ALL {len(flat)} FLAT-NAMESPACE IMPORTS RESOLVE IN THE 2G {os.path.basename(args.host)} PROCESS "
           f"({summary}; {len(clos['images'])} images in its closure)")
    bad2 = []
    for lib, sym in twolevel:
        hit = [p for p in exports if os.path.basename(p) == lib]
        if not hit or sym not in exports[hit[0]]:
            t = tbd_for("/usr/lib/" + lib)
            if not (t and sym in tbd_symbols(t)):
                bad2.append(f"{sym} <- {lib}")
    if bad2:
        fail(f"{label} two-level imports not exported by that 2G library: {bad2}")
    else:
        ok(f"{label}: ALL {len(twolevel)} TWO-LEVEL IMPORTS EXPORTED BY THEIR 2G LIBRARY "
           f"({', '.join(sorted({l for l, _ in twolevel}))})")

    # 5. classes the bundle relies on exist in the 2G process.
    classes, cls_where = {}, {}
    d = dump_headers(args.host, args.dsc, args.cache_dir, False)
    if d:
        parse_dump(d, classes, cls_where)
    for p in clos["in_cache"]:
        d = dump_headers(p, args.dsc, args.cache_dir, True)
        if d:
            parse_dump(d, classes, cls_where)

    srcs = {}
    for f in sorted(os.listdir(args.src)):
        if f.endswith((".m", ".h", ".c")):
            srcs[f] = open(os.path.join(args.src, f)).read()
    allsrc = "\n".join(v for f, v in srcs.items() if f.endswith((".m", ".c")))
    targets = dict(re.findall(r'^APPAX_DEFINE_SAFE_CATEGORY\((\w+),\s*@"(\w+)"\)', allsrc, re.M))
    # Tier B sources (first worker's style): @implementation X + (void)_initializeSafeCategory { XX_INSTALL_ON(@"T"); }
    targets.update(dict(re.findall(r'@implementation (\w+)\s*\n\s*\+ \(void\)_initializeSafeCategory \{\s*\w+_INSTALL_ON\(@"(\w+)"\)',
                                   allsrc)))
    named = set(re.findall(r'NSClassFromString\(@"(\w+)"\)', allsrc)) | \
        set(re.findall(r'handleFailoversForClassNamed:@"(\w+)"', allsrc))

    def lookup(cls, kind, sel):
        seen = 0
        while cls in classes and seen < 40:
            enc = classes[cls]["methods"].get((kind, sel))
            if enc is not None:
                return cls, enc
            cls = classes[cls]["super"]
            seen += 1
        return None, None

    hdr = open(args.header).read()
    missing_cls, km, mismatched, added, checked = [], [], [], [], 0
    for cat, target in sorted(targets.items()):
        if target not in classes:
            (km if target in known_missing else missing_cls).append(target)
            continue
        m = re.search(r"@interface " + re.escape(cat) + r" \((\w+)\)\n(.*?)@end", hdr, re.S)
        if not m:
            continue
        for mm in re.finditer(r"([-+]) \((.*)\) (\S+); // imp", m.group(2)):
            kind, enc, sel = mm.groups()
            checked += 1
            owner, enc2g = lookup(target, kind, sel)
            if owner is None:
                added.append(f"{kind}[{target} {sel}]")
            elif re.sub(r"\d+", "", enc2g) != re.sub(r"\d+", "", enc):
                tag = f"{kind}[{target} {sel}]"
                if tag in encoding_ok:
                    info(f"{label}: {tag} 3GS {enc} vs 2G {owner} {enc2g}: {encoding_ok[tag]}")
                else:
                    mismatched.append(f"{tag} 3GS {enc} vs 2G {owner} {enc2g}")
    # Classes the bundle's plain categories extend (UIApplication, NSObject, ...).
    own_classes = set(re.findall(r"^@interface (\w+) : ", hdr, re.M))
    plain = sorted({m.group(1) for m in re.finditer(r"^@interface (\w+) \((\w+)\)$", hdr, re.M)
                    if m.group(1) not in own_classes})
    named |= set(plain)
    for c in sorted(named):
        if c not in classes:
            (km if c in known_missing else missing_cls).append(c)
    if missing_cls or mismatched:
        fail(f"{label} 2G classes/selectors: classes missing in the 2G app process {sorted(set(missing_cls))}; "
             f"type encodings differing {mismatched}")
    else:
        found = len(targets) - len([t for t in targets.values() if t in known_missing])
        ok(f"{label}: {found}/{len(targets)} SAFE-CATEGORY TARGET CLASSES AND ALL {len(named - set(known_missing))} "
           f"CLASSES NAMED BY STRING OR EXTENDED BY A PLAIN CATEGORY EXIST IN THE 2G APP PROCESS; {checked - len(added)}/{checked} category methods "
           f"override a 2G method with the same type encoding")
    for c in sorted(set(km)):
        info(f"{label}: class {c} is not in the 2G app process: {known_missing[c]}")
    if added:
        info(f"{label}: {len(added)} category methods add a selector the 2G class chain lacks: {added}")
    if targets:
        info(f"{label}: target classes found in: " + ", ".join(
            f"{t}={cls_where.get(t, '?').replace('.h', '')}" for t in sorted(set(targets.values())) if t in classes))

    # 6. key-value keys
    keys = set()
    for src in srcs.values():
        keys |= set(re.findall(r'(?:safeValueForKey|valueForKey|safeValueForKeyPath):\s*@"([^"]+)"', src))
    flat_keys = set()
    for k in keys:
        flat_keys |= set(k.split("."))
    ivars = set().union(*(c["ivars"] for c in classes.values())) if classes else set()
    names = set()
    for c in classes.values():
        names |= {sel.split(":")[0] for (_k, sel) in c["methods"]}
        names |= c["props"]
    own = set(re.findall(r"[-+] \(.*\) (\w+);", hdr))
    dict_keys = set(filter(None, args.dict_keys.split(",")))
    exe_bytes = open(args.host, "rb").read()
    dict_bad = sorted(k for k in dict_keys if k.encode() not in exe_bytes)
    if dict_bad:
        fail(f"{label} dictionary keys not found in the 2G app executable: {dict_bad}")
    elif dict_keys:
        ok(f"{label}: ALL {len(dict_keys)} DICTIONARY KEYS (read with -valueForKey: from the app's own dictionaries) "
           f"OCCUR IN THE 2G {os.path.basename(args.host)} EXECUTABLE ({' '.join(sorted(dict_keys))})")
    flat_keys -= dict_keys
    provided = dict(kv.split("=", 1) for kv in args.provided_keys.split(";") if "=" in kv)
    for key, provider in sorted(provided.items()):
        ph = os.path.join(ROOT, "analysis/headers_3gs", provider + "_axbundle.h")
        if os.path.isfile(ph) and re.search(r"\) " + re.escape(key) + r";", open(ph).read()):
            info(f"{label}: key {key} is answered by {provider}.axbundle's category on the 3GS "
                 f"(not by the app; nil from -safeValueForKey: until that bundle is loaded)")
            flat_keys.discard(key)
        else:
            fail(f"{label}: key {key}: {provider}.axbundle's 3GS header does not define it")
    dead = dict(kv.split("=", 1) for kv in args.dead_keys.split(";") if "=" in kv)
    for key, why in sorted(dead.items()):
        info(f"{label}: key {key} is read only by a category that is never installed on the 2G: {why}")
        flat_keys.discard(key)
    nokey = sorted(k for k in flat_keys if k not in ivars and k not in names and ("_" + k) not in ivars and k not in own)
    if nokey:
        fail(f"{label} KVC keys: {len(nokey)}/{len(flat_keys)} exist nowhere in the 2G app process or this bundle: {nokey}")
    elif flat_keys:
        ok(f"{label}: ALL {len(flat_keys)} KEY-VALUE KEYS THE BUNDLE READS EXIST IN THE 2G APP PROCESS "
           f"(ivar, accessor or property; {len(flat_keys & own)} defined by this bundle)")
    else:
        info(f"{label}: the bundle reads no key-value keys")


if __name__ == "__main__":
    main()
    sys.exit(FAILS)
