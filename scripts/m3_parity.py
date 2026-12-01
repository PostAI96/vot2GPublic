#!/usr/bin/env python3
"""Static parity checks for rebuilt armv6 components against the iPhone 3GS 3.1.3 originals.

Two modes, usable together:

  --headers analysis/headers_3gs/X.h   Compare Objective-C metadata (classes, superclasses,
                                       instance sizes, ivar names/types/offsets/sizes, method
                                       names and type encodings, categories) with the class-dump
                                       style header that macho_objc_dump.py produced from the 3GS
                                       binary. Works offline from the repo alone.

  --reference <3GS binary>             Also compare exported symbols, linked dylibs (and weak
                                       flags) and __cfstring values with the original binary
                                       (a standalone Mach-O, a decached dylib, or a
                                       dyld_shared_cache with --reference-cache-image).

  --allow FILE --allow-source BIN      A flagged build (Touch Typing's vot, SecureCharacter's
                                       UIKit.axbundle): add the entries of FILE (scripts/m5/
                                       touchtyping_allow.txt, securecharacter_allow_uikit.txt), as BIN
                                       (the iPad's 3.2 binary, or its resolved snapshot) has them, to
                                       the 3GS reference before comparing, category methods included;
                                       an entry BIN lacks is a hard failure.

Exit status is 0 when every hard check matches, 1 otherwise. Protocol metadata and method
ordering are reported but never fail the run: the runtime keeps the first protocol definition it
sees by name, and method order only affects lookup speed.
"""

import argparse
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inspect_dsc import DyldSharedCache  # noqa: E402
from macho_objc_dump import MachOImage  # noqa: E402

HDR_CLASS = re.compile(r"^@interface (\S+) : (\S+)(?: <[^>]*>)? // instanceSize=(\d+)$")
HDR_ROOTCLASS = re.compile(r"^@interface (\S+)(?: <[^>]*>)? // instanceSize=(\d+)$")
HDR_CATEGORY = re.compile(r"^@interface (\S+) \((\S+)\)(?: <[^>]*>)?$")
HDR_PROTOCOL = re.compile(r"^@protocol (\S+)(?: <[^>]*>)?$")
HDR_IVAR = re.compile(r"^\s+(.+) (\S+); // offset=(0x[0-9a-f]+|\?) size=(\d+)$")
HDR_METHOD = re.compile(r"^([+-]) \((.*)\) (\S+); // imp=0x[0-9a-f]+$")


def parse_header(path):
    """Parse a macho_objc_dump.py header into {'classes', 'categories', 'protocols'}."""
    classes, categories, protocols = {}, {}, {}
    cur = None
    for raw in open(path, encoding="utf-8"):
        line = raw.rstrip("\n")
        m = HDR_CLASS.match(line)
        if m:
            cur = {"kind": "class", "name": m.group(1), "superclass": m.group(2),
                   "instance_size": int(m.group(3)), "ivars": [], "class_methods": [], "instance_methods": []}
            classes[cur["name"]] = cur
            continue
        m = HDR_ROOTCLASS.match(line)
        if m:
            cur = {"kind": "class", "name": m.group(1), "superclass": None,
                   "instance_size": int(m.group(2)), "ivars": [], "class_methods": [], "instance_methods": []}
            classes[cur["name"]] = cur
            continue
        m = HDR_CATEGORY.match(line)
        if m:
            cur = {"kind": "category", "class_name": m.group(1), "name": m.group(2),
                   "class_methods": [], "instance_methods": []}
            categories[(cur["class_name"], cur["name"])] = cur
            continue
        m = HDR_PROTOCOL.match(line)
        if m:
            cur = {"kind": "protocol", "name": m.group(1), "class_methods": [], "instance_methods": [],
                   "optional_class_methods": [], "optional_instance_methods": [], "_optional": False}
            protocols[cur["name"]] = cur
            continue
        if line == "@optional" and cur is not None and cur["kind"] == "protocol":
            cur["_optional"] = True
            continue
        if line == "@end":
            cur = None
            continue
        if cur is None:
            continue
        m = HDR_IVAR.match(line)
        if m and cur["kind"] == "class":
            off = None if m.group(3) == "?" else int(m.group(3), 16)
            cur["ivars"].append({"type": m.group(1).strip(), "name": m.group(2), "offset": off,
                                 "size": int(m.group(4))})
            continue
        m = HDR_METHOD.match(line)
        if m:
            key = "class_methods" if m.group(1) == "+" else "instance_methods"
            if cur.get("_optional"):
                key = "optional_" + key
            cur[key].append({"name": m.group(3), "types": m.group(2)})
    return {"classes": classes, "categories": categories, "protocols": protocols}


def meta_from_image(img):
    meta = img.parse_objc()
    return {
        "classes": {c["name"]: c for c in meta["classes"]},
        "categories": {(c["class_name"], c["name"]): c for c in meta["categories"]},
        "protocols": {p["name"]: p for p in meta["protocols"]},
        "class_order": [c["name"] for c in meta["classes"]],
        "category_order": [(c["class_name"], c["name"]) for c in meta["categories"]],
    }


class Report:
    def __init__(self):
        self.hard_failures = 0
        self.lines = []

    def ok(self, msg):
        self.lines.append(f"PASS {msg}")

    def fail(self, msg):
        self.hard_failures += 1
        self.lines.append(f"FAIL {msg}")

    def info(self, msg):
        self.lines.append(f"INFO {msg}")


FIELD_NAME = re.compile(r'(?<!@)"[^"]*"')


def norm_type(t):
    """Drop struct field names (clang emits them in ivar types, gcc 4.2 did not); keep @"Class"."""
    return FIELD_NAME.sub("", t or "")


BOOL_PTR = re.compile(r"\^c")


def norm_method_types(t):
    """gcc 4.2 encoded BOOL * as '^c'; clang 16+ encodes it as '*' (it no longer sees the BOOL
    typedef through the elaborated type). Same ABI and runtime behaviour, so compare them as equal."""
    return BOOL_PTR.sub("*", t or "")


def method_sigs(entry, normalize=True):
    out = set()
    for kind in ("class_methods", "instance_methods", "optional_class_methods", "optional_instance_methods"):
        sign = ("+" if "class" in kind else "-") + ("?" if kind.startswith("optional") else "")
        for m in entry.get(kind, []):
            types = norm_method_types(m["types"]) if normalize else m["types"]
            out.add(f"{sign}[{m['name']}] {types}")
    return out


def note_bool_ptr(ref_entry, our_entry, rep, where):
    raw_ref, raw_our = method_sigs(ref_entry, False), method_sigs(our_entry, False)
    diff = sorted(raw_ref - raw_our)
    if diff and method_sigs(ref_entry) == method_sigs(our_entry):
        rep.info(f"{where}: {len(diff)} method(s) differ only by BOOL * encoding ('^c' in 3GS, '*' from clang): "
                 + ", ".join(d.split(" ")[0] for d in diff))


def method_order(entry):
    return [("+" if k == "class_methods" else "-") + m["name"]
            for k in ("class_methods", "instance_methods") for m in entry.get(k, [])]


def filter_meta(meta, names):
    """Keep only the named classes and categories ("Class(Category)") of a metadata dict."""
    if names is None:
        return meta
    out = dict(meta)
    out["classes"] = {k: v for k, v in meta["classes"].items() if k in names}
    out["categories"] = {k: v for k, v in meta["categories"].items() if f"{k[0]}({k[1]})" in names}
    if "class_order" in meta:
        out["class_order"] = [c for c in meta["class_order"] if c in names]
    return out


def compare_objc(ref, ours, rep, label, partial=()):
    """partial: classes ported in part (a later milestone adds the rest). Their superclass, size and
    ivars must match exactly and every method present must match a 3GS method; missing methods are
    only counted."""
    ref_classes, our_classes = ref["classes"], ours["classes"]
    missing = sorted(set(ref_classes) - set(our_classes))
    extra = sorted(set(our_classes) - set(ref_classes))
    if missing or extra:
        rep.fail(f"{label} classes: missing={missing} extra={extra}")
    exact = 0
    method_total = 0
    method_exact = 0
    for name in sorted(set(ref_classes) & set(our_classes)):
        r, o = ref_classes[name], our_classes[name]
        problems = []
        if (r["superclass"] or None) != (o["superclass"] or None):
            problems.append(f"superclass {o['superclass']} != {r['superclass']}")
        if r["instance_size"] != o["instance_size"]:
            problems.append(f"instanceSize {o['instance_size']} != {r['instance_size']}")
        r_iv = [(i["name"], i["offset"], i["size"]) for i in r["ivars"]]
        o_iv = [(i["name"], i["offset"], i["size"]) for i in o["ivars"]]
        if r_iv != o_iv:
            problems.append(f"ivars (name, offset, size) {o_iv} != {r_iv}")
        else:
            for ri, oi in zip(r["ivars"], o["ivars"]):
                if norm_type(ri["type"]) != norm_type(oi["type"]):
                    rep.info(f"{label} {name}.{ri['name']}: ivar type string {oi['type']!r} vs 3GS "
                             f"{ri['type']!r} (same offset and size)")
        rs, os_ = method_sigs(r), method_sigs(o)
        method_total += len(rs)
        method_exact += len(rs & os_)
        if name in partial:
            if os_ - rs:
                problems.append(f"methods not in the 3GS class (or with other encodings)={sorted(os_ - rs)}")
            if not problems:
                rep.info(f"{label} {name}: partial port, layout exact, {len(rs & os_)}/{len(rs)} 3GS methods present "
                         f"(not yet: {sorted(m.split(' ')[0] for m in rs - os_)})")
                exact += 1
            else:
                rep.fail(f"{label} class {name}: " + "; ".join(problems))
            continue
        if rs != os_:
            problems.append(f"methods missing={sorted(rs - os_)} extra={sorted(os_ - rs)}")
        else:
            note_bool_ptr(r, o, rep, f"{label} {name}")
            if method_order(r) != method_order(o):
                rep.info(f"{label} {name}: method order differs from 3GS (lookup-only difference)")
        if problems:
            rep.fail(f"{label} class {name}: " + "; ".join(problems))
        else:
            exact += 1
    if exact == len(ref_classes) and not extra:
        what = "CLASS MATCH" if not partial else f"CLASS LAYOUT MATCH, {len(partial)} partial"
        rep.ok(f"{label}: EXACT {exact}/{len(ref_classes)} {what} (superclass, instanceSize, ivars, "
               f"{method_exact}/{method_total} method names+type encodings)")

    ref_cats, our_cats = ref["categories"], ours["categories"]
    missing = sorted(set(ref_cats) - set(our_cats))
    extra = sorted(set(our_cats) - set(ref_cats))
    if missing or extra:
        rep.fail(f"{label} categories: missing={missing} extra={extra}")
    cat_exact = 0
    cat_methods = 0
    for key in sorted(set(ref_cats) & set(our_cats)):
        rs, os_ = method_sigs(ref_cats[key]), method_sigs(our_cats[key])
        cat_methods += len(rs)
        if rs != os_:
            rep.fail(f"{label} category {key[0]}({key[1]}): missing={sorted(rs - os_)} extra={sorted(os_ - rs)}")
        else:
            cat_exact += 1
            note_bool_ptr(ref_cats[key], our_cats[key], rep, f"{label} category {key[0]}({key[1]})")
            if method_order(ref_cats[key]) != method_order(our_cats[key]):
                rep.info(f"{label} category {key[0]}({key[1]}): method order differs from 3GS")
    if cat_exact == len(ref_cats) and not extra:
        rep.ok(f"{label}: EXACT {cat_exact}/{len(ref_cats)} CATEGORY MATCH ({cat_methods} methods)")

    if "class_order" in ref and ref["class_order"] != ours["class_order"]:
        rep.info(f"{label}: __objc_classlist order {ours['class_order']} vs 3GS {ref['class_order']}")

    ref_protos, our_protos = ref["protocols"], ours["protocols"]
    if set(ref_protos) != set(our_protos):
        rep.info(f"{label}: protocols {sorted(our_protos)} vs 3GS {sorted(ref_protos)}")
    for pname in sorted(set(ref_protos) & set(our_protos)):
        rs, os_ = method_sigs(ref_protos[pname]), method_sigs(our_protos[pname])
        if rs != os_:
            rep.info(f"{label}: protocol {pname} declares {len(os_)} methods vs 3GS {len(rs)} "
                     f"(runtime keeps the first {pname} it loads; informational)")


def cfstrings(img):
    """Return the set of (string, length) pairs in __DATA,__cfstring."""
    raw = img.read_section_bytes("__DATA", "__cfstring")
    out = set()
    if not raw:
        return out
    for i in range(0, len(raw) - 15, 16):
        _isa, flags, ptr, length = struct.unpack_from("<4I", raw, i)
        if flags & 0x4 == 0 and flags != 0x7c8:  # 0x7c8 = ASCII/UTF-8, 0x7d0 = UTF-16
            pass
        if flags == 0x7d0:
            off = img.vmaddr_to_offset(ptr)
            if off is None:
                continue
            data = img.read_at_offset(off, length * 2)
            out.add((data.decode("utf-16-le", errors="replace"), length))
        else:
            out.add((img.read_cstring_va(ptr, max_len=length + 1) or "", length))
    return out


def compare_reference(ref_img, our_img, rep, label, extra_dylibs=()):
    ref_exp, our_exp = ref_img.all_exported_symbols(), our_img.all_exported_symbols()
    missing, extra = sorted(ref_exp - our_exp), sorted(our_exp - ref_exp)
    if missing or extra:
        rep.fail(f"{label} exports: {len(ref_exp & our_exp)}/{len(ref_exp)} match, missing={missing} extra={extra}")
    else:
        rep.ok(f"{label}: EXACT {len(ref_exp)}/{len(ref_exp)} EXPORT SYMBOL MATCH (0 missing, 0 extra)")

    def libs(img):
        return {(d["path"], d["kind"]) for d in img.dylibs if d["kind"] != "ID"}
    ref_libs, our_libs = libs(ref_img), libs(our_img)
    # A flagged build may link more (--allow-dylib; the iPod touch 1G's piezo earcons link IOKit).
    ref_libs |= {(p, k) for (p, k) in our_libs if p in extra_dylibs}
    if ref_libs != our_libs:
        rep.fail(f"{label} linked dylibs: missing={sorted(ref_libs - our_libs)} extra={sorted(our_libs - ref_libs)}")
    else:
        rep.ok(f"{label}: EXACT {len(ref_libs)}/{len(ref_libs)} LINKED DYLIB MATCH (incl. weak flags)"
               + (f"; allowed in addition: {sorted(extra_dylibs)}" if extra_dylibs else ""))

    ref_cf, our_cf = cfstrings(ref_img), cfstrings(our_img)
    if ref_cf != our_cf:
        rep.info(f"{label} __cfstring: {len(ref_cf & our_cf)}/{len(ref_cf)} exact; "
                 f"3GS-only={sorted(ref_cf - our_cf)} ours-only={sorted(our_cf - ref_cf)}")
    else:
        rep.ok(f"{label}: EXACT {len(ref_cf)}/{len(ref_cf)} CFSTRING VALUE & LENGTH MATCH")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("binary", help="our rebuilt armv6 Mach-O")
    ap.add_argument("--headers", help="3GS header from analysis/headers_3gs/")
    ap.add_argument("--reference", help="original 3GS binary (or dyld_shared_cache)")
    ap.add_argument("--reference-cache-image", help="image path when --reference is a dyld_shared_cache")
    ap.add_argument("--label", help="name used in report lines")
    ap.add_argument("--classes", help="comma-separated classes and Class(Category)s to compare (default: all)")
    ap.add_argument("--partial-classes", default="", help="comma-separated classes ported in part")
    ap.add_argument("--allow", help="allow-list of additions (scripts/m5/touchtyping_allow.txt)")
    ap.add_argument("--allow-source", help="binary the allowed additions are taken from (the iPad's 3.2 vot)")
    ap.add_argument("--allow-dylib", action="append", default=[],
                    help="install name of a library a flagged build may link in addition to the 3GS ones")
    args = ap.parse_args()
    names = set(args.classes.split(",")) if args.classes else None
    partial = set(filter(None, args.partial_classes.split(",")))
    if not args.headers and not args.reference:
        ap.error("give --headers and/or --reference")

    label = args.label or os.path.basename(args.binary)
    rep = Report()
    allowed = None
    if args.allow or args.allow_source:
        if not (args.allow and args.allow_source and os.path.isfile(args.allow_source)):
            ap.error("--allow needs --allow-source with an existing binary")
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "m5"))
        import touchtyping_allow  # noqa: E402
        allowed, problems = touchtyping_allow.resolve(touchtyping_allow.load(args.allow), args.allow_source)
        for prob in problems:
            rep.fail(f"{label} allow-list: {prob}")
        n_m = sum(len(v) for v in allowed["methods"].values())
        n_i = sum(len(v) for v in allowed["ivars"].values())
        rep.info(f"{label}: allow-list {os.path.basename(args.allow)}: {n_m} methods and {n_i} ivars added to the 3GS "
                 f"reference, as {os.path.basename(args.allow_source)} (iPad 3.2) has them")

    def ref_meta(meta):
        meta = filter_meta(meta, names)
        return touchtyping_allow.augment(meta, allowed) if allowed is not None else meta

    with MachOImage(args.binary) as ours:
        our_meta = meta_from_image(ours)
        if args.headers:
            compare_objc(ref_meta(parse_header(args.headers)), our_meta, rep,
                         f"{label} vs {os.path.basename(args.headers)}", partial)
        if args.reference:
            dsc = DyldSharedCache(args.reference) if args.reference_cache_image else None
            with MachOImage(args.reference, dsc=dsc, image_path=args.reference_cache_image) as ref:
                compare_objc(ref_meta(meta_from_image(ref)), our_meta, rep, f"{label} vs 3GS binary", partial)
                compare_reference(ref, ours, rep, f"{label} vs 3GS binary", tuple(args.allow_dylib))
    for line in rep.lines:
        print(line)
    print(f"{label}: hard failures = {rep.hard_failures}")
    return 1 if rep.hard_failures else 0


if __name__ == "__main__":
    sys.exit(main())
