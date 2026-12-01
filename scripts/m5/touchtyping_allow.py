#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The allow-lists of the optional iPhone OS 3.2 features, for the flagged builds' parity checks:
Touch Typing (scripts/m5/touchtyping_allow.txt, the flagged vot) and SecureCharacter
(scripts/m5/securecharacter_allow_vot.txt and scripts/m5/securecharacter_allow_uikit.txt, the
flagged vot and UIKit.axbundle).

Each entry must exist in the iPad's own 3.2 binary exactly as named (its vot, or its UIKit.axbundle);
method type encodings and ivar types are taken from that binary, so the flagged build is held to
Apple's 3.2 interface, not to ours. scripts/m3_parity.py (--allow/--allow-source) adds the entries to
the 3GS reference before it compares, and scripts/m5/check_vot.sh and check_uikit_ax.sh use the
allowed exports, CFStrings and selectors.

  touchtyping_allow.py [--constants LIB] <allow-list> <3.2 binary>
                                               print what is allowed; exit 1 if an entry is not in it
  touchtyping_allow.py --snapshot [--constants LIB] <allow-list> <3.2 binary>
                                               print the resolved snapshot (scripts/m5/
                                               touchtyping_allow_resolved.txt and the like)

Entries (one per line; # starts a comment):
  ivar     <Class> <name>               an ivar, appended after the class's 3GS ivars
  method   <Class> -<selector>          or +<selector>; <Class>(<Category>) for a category's method
  cfstring <value>                      a CFString of the 3.2 binary
  export   <symbol>                     an export of the 3.2 binary
  selector <name>                       a selector the 3.2 binary references (__objc_selrefs)
  constant <symbol>                     a CFString constant the 3.2 binary imports and VOT2G defines
                                        itself, because 3.1.3's libraries lack it: its value, from
                                        LIB (the iPad's 3.2 library that exports it, --constants),
                                        becomes an allowed CFString

The snapshot holds what resolve() takes from the 3.2 binary for each entry (ivar types and sizes,
method type encodings, CFString lengths, export and selector names, constant values): interface data
only, like the allow-list itself. It lets a flagged build be checked without the iPad firmware
(Direct Touch Typing alone needs no iPad IPSW); the check scripts use the 3.2 binaries themselves when
they are there and then also check that the snapshot still matches them.
"""

import copy
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from macho_objc_dump import MachOImage  # noqa: E402


def load(path):
    entries = []
    for n, raw in enumerate(open(path, encoding="utf-8"), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 2) if line.startswith(("ivar", "method")) else line.split(None, 1)
        if parts[0] in ("ivar", "method") and len(parts) == 3:
            entries.append((parts[0], parts[1], parts[2]))
        elif parts[0] in ("cfstring", "export", "selector", "constant") and len(parts) == 2:
            entries.append((parts[0], None, parts[1]))
        else:
            raise SystemExit(f"{path}:{n}: cannot read {raw.rstrip()!r}")
    return entries


SNAPSHOT_HEADER = "# touchtyping_allow resolved snapshot"


def is_snapshot(path):
    try:
        with open(path, "rb") as f:
            return f.read(len(SNAPSHOT_HEADER)) == SNAPSHOT_HEADER.encode()
    except OSError:
        return False


def snapshot_text(allowed, source="the iPad's 3.2 vot"):
    out = [SNAPSHOT_HEADER + f" (scripts/m5/touchtyping_allow.py --snapshot; from {source})"]
    for cls, ivars in allowed["ivars"].items():
        for iv in ivars:
            out.append("\t".join(("ivar", cls, iv["name"], iv["type"], str(iv["size"]))))
    for cls, methods in allowed["methods"].items():
        for key, m in methods:
            out.append("\t".join(("method", cls, ("+" if key == "class_methods" else "-") + m["name"], m["types"])))
    # A constant's value is an allowed CFString too; it is written once, as its constant line.
    constant_values = set(allowed["constants"].values())
    for value, n in sorted(allowed["cfstrings"] - constant_values):
        out.append("\t".join(("cfstring", value, str(n))))
    for e in sorted(allowed["exports"]):
        out.append("\t".join(("export", e)))
    for sel in sorted(allowed["selectors"]):
        out.append("\t".join(("selector", sel)))
    for sym, (value, n) in sorted(allowed["constants"].items()):
        out.append("\t".join(("constant", sym, value, str(n))))
    return "\n".join(out) + "\n"


def resolve_snapshot(entries, path):
    """resolve() from a snapshot instead of the 3.2 vot: every allow-list entry must be in it."""
    allowed = new_allowed()
    have = set()
    for raw in open(path, encoding="utf-8"):
        line = raw.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        f = line.split("\t")
        if f[0] == "ivar":
            allowed["ivars"].setdefault(f[1], []).append({"name": f[2], "type": f[3], "size": int(f[4])})
            have.add(("ivar", f[1], f[2]))
        elif f[0] == "method":
            key = "class_methods" if f[2].startswith("+") else "instance_methods"
            allowed["methods"].setdefault(f[1], []).append((key, {"name": f[2][1:], "types": f[3]}))
            have.add(("method", f[1], f[2]))
        elif f[0] == "cfstring":
            allowed["cfstrings"].add((f[1], int(f[2])))
            have.add(("cfstring", None, f[1]))
        elif f[0] == "export":
            allowed["exports"].add(f[1])
            have.add(("export", None, f[1]))
        elif f[0] == "selector":
            allowed["selectors"].add(f[1])
            have.add(("selector", None, f[1]))
        elif f[0] == "constant":
            allowed["constants"][f[1]] = (f[2], int(f[3]))
            allowed["cfstrings"].add((f[2], int(f[3])))
            have.add(("constant", None, f[1]))
    problems = [f"{k} {c + ' ' if c else ''}{n}: not in the snapshot {os.path.basename(path)}"
                for k, c, n in entries if (k, c, n) not in have]
    if len(have) != len(entries):
        problems.append(f"the snapshot {os.path.basename(path)} has {len(have)} entries, the allow-list {len(entries)}")
    return allowed, problems


def new_allowed():
    return {"ivars": {}, "methods": {}, "cfstrings": set(), "exports": set(), "selectors": set(),
            "constants": {}}


def split_category(cls):
    """"Class(Category)" -> ("Class", "Category"); "Class" -> ("Class", None)."""
    if cls.endswith(")") and "(" in cls:
        c, cat = cls[:-1].split("(", 1)
        return c, cat
    return cls, None


def selrefs(img):
    """The selector names a binary references (__objc_selrefs)."""
    out = set()
    for (seg, sect), v in img.sections.items():
        if sect == "__objc_selrefs":
            for a in range(v["addr"], v["addr"] + v["size"], 4):
                name = img.read_cstring_va(img.read_u32_va(a), 300)
                if name:
                    out.add(name)
    return out


def constant_value(lib, symbol):
    """(value, length) of the CFString constant symbol (a CFStringRef in __DATA) that lib exports,
    or None."""
    import struct
    with MachOImage(lib) as img:
        addr = next((a for a, _thumb, n in img.symbols["defined_funcs"] if n == symbol), None)
        if addr is None:
            return None
        ptr = img.read_u32_va(addr)
        off = img.vmaddr_to_offset(ptr)
        if off is None:
            return None
        _isa, flags, data, length = struct.unpack("<4I", img.read_at_offset(off, 16))
        if flags == 0x7d0:
            return (img.read_at_offset(img.vmaddr_to_offset(data), length * 2).decode("utf-16-le"), length)
        return (img.read_cstring_va(data, length + 1), length)


def resolve(entries, source, constants=None):
    """-> (allowed, problems). allowed = {"ivars": {cls: [ivar dict]}, "methods": {cls: [(kind, m)]}
    (cls may be "Class(Category)"), "cfstrings": {(value, length)}, "exports": {symbol},
    "selectors": {name}, "constants": {symbol: (value, length)}}, everything copied from source (the
    3.2 binary, or a snapshot of it), the constants' values from constants (the 3.2 library that
    exports them)."""
    if is_snapshot(source):
        return resolve_snapshot(entries, source)
    from m3_parity import cfstrings, meta_from_image
    allowed = new_allowed()
    problems = []
    name_of = os.path.basename(source)
    with MachOImage(source) as img:
        meta = meta_from_image(img)
        cfs = cfstrings(img)
        exports = img.all_exported_symbols()
        sels = selrefs(img)
        imports = {sym: lib for lib, sym, _weak in img.all_imported_symbols()}
    for kind, cls, name in entries:
        if kind == "method" and split_category(cls)[1] is not None:
            c = meta["categories"].get(split_category(cls))
            if c is None:
                problems.append(f"method {cls} {name}: no category {cls} in the 3.2 {name_of}")
                continue
            key = "class_methods" if name.startswith("+") else "instance_methods"
            m = next((x for x in c[key] if x["name"] == name[1:]), None)
            if m is None:
                problems.append(f"method {cls} {name}: not a method of the 3.2 {cls}")
            else:
                allowed["methods"].setdefault(cls, []).append((key, {"name": m["name"], "types": m["types"]}))
            continue
        if kind in ("ivar", "method"):
            c = meta["classes"].get(cls)
            if c is None:
                problems.append(f"{kind} {cls} {name}: no class {cls} in the 3.2 {name_of}")
                continue
            if kind == "ivar":
                iv = next((i for i in c["ivars"] if i["name"] == name), None)
                if iv is None:
                    problems.append(f"ivar {cls} {name}: not an ivar of the 3.2 {cls}")
                else:
                    allowed["ivars"].setdefault(cls, []).append(dict(iv))
            else:
                key = "class_methods" if name.startswith("+") else "instance_methods"
                sel = name[1:]
                m = next((x for x in c[key] if x["name"] == sel), None)
                if m is None:
                    problems.append(f"method {cls} {name}: not a method of the 3.2 {cls}")
                else:
                    allowed["methods"].setdefault(cls, []).append((key, {"name": m["name"], "types": m["types"]}))
        elif kind == "cfstring":
            hit = {x for x in cfs if x[0] == name}
            if not hit:
                problems.append(f"cfstring {name!r}: not a CFString of the 3.2 {name_of}")
            allowed["cfstrings"] |= hit
        elif kind == "export":
            if name not in exports:
                problems.append(f"export {name}: not exported by the 3.2 {name_of}")
            else:
                allowed["exports"].add(name)
        elif kind == "selector":
            if name not in sels:
                problems.append(f"selector {name}: not referenced by the 3.2 {name_of}")
            else:
                allowed["selectors"].add(name)
        elif kind == "constant":
            if name not in imports:
                problems.append(f"constant {name}: not imported by the 3.2 {name_of}")
            elif not constants:
                problems.append(f"constant {name}: no library to read its value from (--constants)")
            else:
                value = constant_value(constants, name)
                if value is None:
                    problems.append(f"constant {name}: not a CFString constant of {os.path.basename(constants)}")
                else:
                    allowed["constants"][name] = value
                    allowed["cfstrings"].add(value)
    return allowed, problems


def augment(ref, allowed):
    """A copy of a 3GS metadata dict (m3_parity format) with the allowed ivars appended (natural
    alignment, after the 3GS instance size) and the allowed methods added (to a category for
    "Class(Category)")."""
    out = copy.deepcopy(ref)
    for cls, ivars in allowed["ivars"].items():
        c = out["classes"].get(cls)
        if c is None:
            continue
        end = c["instance_size"]
        for iv in ivars:
            align = min(max(iv["size"], 1), 4)
            off = (end + align - 1) // align * align
            c["ivars"].append({"type": iv["type"], "name": iv["name"], "offset": off, "size": iv["size"]})
            end = off + iv["size"]
        c["instance_size"] = end
    for cls, methods in allowed["methods"].items():
        klass, cat = split_category(cls)
        c = out["classes"].get(cls) if cat is None else out["categories"].get((klass, cat))
        if c is None:
            continue
        for key, m in methods:
            c.setdefault(key, []).append(dict(m))
    return out


def main():
    args = sys.argv[1:]
    snapshot = bool(args) and args[0] == "--snapshot"
    if snapshot:
        args = args[1:]
    constants = None
    if len(args) >= 2 and args[0] == "--constants":
        constants, args = args[1], args[2:]
    if len(args) != 2:
        raise SystemExit(__doc__)
    allowed, problems = resolve(load(args[0]), args[1], constants)
    if snapshot:
        if problems:
            raise SystemExit("\n".join("PROBLEM " + p for p in problems))
        parent = os.path.basename(os.path.dirname(os.path.abspath(args[1])))
        label = "the iPad's 3.2 " + (parent if parent.endswith(".axbundle") else os.path.basename(args[1]))
        if constants:
            label += " and " + os.path.basename(constants)
        sys.stdout.write(snapshot_text(allowed, label))
        return 0
    for cls, ivars in allowed["ivars"].items():
        for iv in ivars:
            print(f"ivar {cls}.{iv['name']} {iv['type']}")
    for cls, methods in allowed["methods"].items():
        for key, m in methods:
            print(f"method {'+' if key == 'class_methods' else '-'}[{cls} {m['name']}] {m['types']}")
    for s, n in sorted(allowed["cfstrings"]):
        print(f"cfstring {s!r} ({n})")
    for e in sorted(allowed["exports"]):
        print(f"export {e}")
    for sel in sorted(allowed["selectors"]):
        print(f"selector {sel}")
    for sym, (value, n) in sorted(allowed["constants"].items()):
        print(f"constant {sym} = {value!r} ({n})")
    for p in problems:
        print("PROBLEM " + p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
