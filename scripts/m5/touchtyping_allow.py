#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The Touch Typing allow-list (scripts/m5/touchtyping_allow.txt) for the flagged vot's parity checks.

Each entry must exist in the iPad's 3.2 vot exactly as named; method type encodings and ivar types
are taken from that binary, so the flagged build is held to Apple's 3.2 interface, not to ours.
scripts/m3_parity.py (--allow/--allow-source) adds the entries to the 3GS reference before it
compares, and scripts/m5/check_vot.sh uses the allowed exports and CFStrings.

  touchtyping_allow.py <allow-list> <3.2 vot>   print what is allowed; exit 1 if an entry is not in it
  touchtyping_allow.py --snapshot <allow-list> <3.2 vot>
                                               print the resolved snapshot (scripts/m5/
                                               touchtyping_allow_resolved.txt)

The snapshot holds what resolve() takes from the 3.2 vot for each entry (ivar types and sizes, method
type encodings, CFString lengths, export names): interface data only, like the allow-list itself. It
lets a typing-mode vot be checked without the iPad firmware (Direct Touch Typing alone needs no iPad
IPSW); scripts/m5/check_vot.sh uses the 3.2 vot itself when it is there and then also checks that the
snapshot still matches it.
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
        elif parts[0] in ("cfstring", "export") and len(parts) == 2:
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


def snapshot_text(allowed):
    out = [SNAPSHOT_HEADER + " (scripts/m5/touchtyping_allow.py --snapshot; from the iPad's 3.2 vot)"]
    for cls, ivars in allowed["ivars"].items():
        for iv in ivars:
            out.append("\t".join(("ivar", cls, iv["name"], iv["type"], str(iv["size"]))))
    for cls, methods in allowed["methods"].items():
        for key, m in methods:
            out.append("\t".join(("method", cls, ("+" if key == "class_methods" else "-") + m["name"], m["types"])))
    for value, n in sorted(allowed["cfstrings"]):
        out.append("\t".join(("cfstring", value, str(n))))
    for e in sorted(allowed["exports"]):
        out.append("\t".join(("export", e)))
    return "\n".join(out) + "\n"


def resolve_snapshot(entries, path):
    """resolve() from a snapshot instead of the 3.2 vot: every allow-list entry must be in it."""
    allowed = {"ivars": {}, "methods": {}, "cfstrings": set(), "exports": set()}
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
    problems = [f"{k} {c + ' ' if c else ''}{n}: not in the snapshot {os.path.basename(path)}"
                for k, c, n in entries if (k, c, n) not in have]
    if len(have) != len(entries):
        problems.append(f"the snapshot {os.path.basename(path)} has {len(have)} entries, the allow-list {len(entries)}")
    return allowed, problems


def resolve(entries, source):
    """-> (allowed, problems). allowed = {"ivars": {cls: [ivar dict]}, "methods": {cls: [(kind, m)]},
    "cfstrings": {(value, length)}, "exports": {symbol}}, everything copied from source (the 3.2 vot,
    or a snapshot of it)."""
    if is_snapshot(source):
        return resolve_snapshot(entries, source)
    from m3_parity import cfstrings, meta_from_image
    allowed = {"ivars": {}, "methods": {}, "cfstrings": set(), "exports": set()}
    problems = []
    with MachOImage(source) as img:
        meta = meta_from_image(img)
        cfs = cfstrings(img)
        exports = img.all_exported_symbols()
    for kind, cls, name in entries:
        if kind in ("ivar", "method"):
            c = meta["classes"].get(cls)
            if c is None:
                problems.append(f"{kind} {cls} {name}: no class {cls} in the 3.2 vot")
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
                problems.append(f"cfstring {name!r}: not a CFString of the 3.2 vot")
            allowed["cfstrings"] |= hit
        elif kind == "export":
            if name not in exports:
                problems.append(f"export {name}: not exported by the 3.2 vot")
            else:
                allowed["exports"].add(name)
    return allowed, problems


def augment(ref, allowed):
    """A copy of a 3GS metadata dict (m3_parity format) with the allowed ivars appended (natural
    alignment, after the 3GS instance size) and the allowed methods added."""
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
        c = out["classes"].get(cls)
        if c is None:
            continue
        for key, m in methods:
            c.setdefault(key, []).append(dict(m))
    return out


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--snapshot":
        allowed, problems = resolve(load(sys.argv[2]), sys.argv[3])
        if problems:
            raise SystemExit("\n".join("PROBLEM " + p for p in problems))
        sys.stdout.write(snapshot_text(allowed))
        return 0
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    allowed, problems = resolve(load(sys.argv[1]), sys.argv[2])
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
    for p in problems:
        print("PROBLEM " + p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
