#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Per-function reference sets of a 32-bit ARM Mach-O (armv6 ARM or armv7 Thumb-2 code).

signatures(path) -> {function name: set of (kind, value)}: for every function (nm's symbols in
__text; with objc_starts=True also the Objective-C methods of a stripped binary, named from its
metadata) the selectors, CFStrings, classes, ivars, bound symbols and called functions its code
references, resolved from the literal pool loads. scripts/m5/check_uikit_ax.sh compares these with
the 3GS's per function; SecureCharacter compares its additions with the iPad's 3.2 functions
(check_uikit_ax.sh, scripts/m5/test_securecharacter.sh).
"""

import os
import re
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from macho_objc_dump import MachOImage  # noqa: E402

OBJ = os.environ.get("LLVM_OBJDUMP", "llvm-objdump")


def load(path, objc_starts=False):
    img = MachOImage(path)
    S = {k[1]: v for k, v in img.sections.items()}
    thumb = struct.unpack("<I", img.read_at_offset(8, 4))[0] == 9   # armv7 = Thumb-2 code
    syms = {}
    for line in subprocess.run(["nm", "-n", path], capture_output=True, text=True).stdout.split("\n"):
        m = re.match(r"([0-9a-f]{8}) ([tTdDsSbB]) (.*)", line)
        if m:
            syms.setdefault(int(m.group(1), 16), m.group(3))
    ind = {}
    for line in subprocess.run(["otool", "-Iv", path], capture_output=True, text=True).stdout.split("\n"):
        m = re.match(r"0x([0-9a-f]+)\s+\S+\s+(\S+)", line)
        if m:
            ind[int(m.group(1), 16)] = m.group(2)
    if objc_starts:   # a stripped binary: name the methods from the Objective-C metadata (nm's names win)
        meta = img.parse_objc()
        for c in meta["classes"] + meta["categories"]:
            owner = c["class_name"] + "(" + c["name"] + ")" if "class_name" in c else c["name"]
            for key, sign in (("instance_methods", "-"), ("class_methods", "+")):
                for m in c.get(key, []):
                    if m.get("imp"):
                        syms.setdefault(m["imp"] & ~1, f"{sign}[{owner} {m['name']}]")
    return img, S, thumb, syms, ind

def describe(img, S, syms, ind, a):
    for n, v in S.items():
        if v["addr"] <= a < v["addr"] + v["size"]:
            break
    else:
        return None
    if n == "__cfstring":
        base = a - ((a - v["addr"]) % 16)
        _i, fl, ptr, ln = struct.unpack("<4I", img.read_at_offset(img.vmaddr_to_offset(base), 16))
        if fl == 0x7d0:
            return ("str", img.read_at_offset(img.vmaddr_to_offset(ptr), ln * 2).decode("utf-16-le", "replace"))
        return ("str", img.read_cstring_va(ptr, ln + 1))
    if n == "__objc_selrefs":
        return ("sel", img.read_cstring_va(img.read_u32_va(a), 300))
    if n in ("__objc_classrefs", "__objc_superrefs"):
        nm = img.bindings[a][2] if a in img.bindings else syms.get(img.read_u32_va(a), "?")
        return ("cls", nm.replace("_OBJC_CLASS_$_", "").replace("_OBJC_METACLASS_$_", ""))
    if n == "__nl_symbol_ptr":
        if a in img.bindings:
            return ("sym", img.bindings[a][2])
        return ("sym", ind.get(a, syms.get(img.read_u32_va(a), "?")))
    if n == "__objc_ivar" or (a in syms and syms[a].startswith("_OBJC_IVAR_$_")):
        return ("ivar", syms.get(a, hex(a)))
    return None

def signatures(path, objc_starts=False):
    img, S, thumb, syms, ind = load(path, objc_starts)
    text = S["__text"]
    starts = {a & ~1: n for a, n in syms.items() if text["addr"] <= a < text["addr"] + text["size"]}
    triple = "thumbv7-apple-ios" if thumb else "armv6-apple-ios"
    cpu = "cortex-a8" if thumb else "arm1176jzf-s"
    out = subprocess.run([OBJ, "-d", "--triple=" + triple, "--mcpu=" + cpu, "--section=__text", path],
                         capture_output=True, text=True).stdout
    sig, cur, reg = {}, None, {}
    for line in out.split("\n"):
        m = re.match(r"\s*([0-9a-f]+):\s+(?:[0-9a-f]{2,8} ?){1,4}\s+(\S+)\s*(.*)", line)
        if not m:
            continue
        addr = int(m.group(1), 16)
        if addr in starts:
            cur = starts[addr]; sig[cur] = set(); reg = {}
        if cur is None:
            continue
        op, ops = m.group(2), re.sub(r"\s*@.*", "", m.group(3))
        pcv = addr + (4 if thumb else 8)
        mm = re.match(r"(r\d+|lr|ip|r12), \[pc, #(-?0x[0-9a-f]+|-?\d+)\]$", ops)
        if op.startswith("ldr") and mm:
            lit = (pcv & ~3) + int(mm.group(2), 0) if thumb else pcv + int(mm.group(2), 0)
            try:
                reg[mm.group(1)] = img.read_u32_va(lit)
            except Exception:
                pass
            continue
        mm = re.match(r"(r\d+), #(0x[0-9a-f]+|\d+)$", ops)
        if op.startswith("movw") and mm:
            reg[mm.group(1)] = int(mm.group(2), 0); continue
        if op.startswith("movt") and mm and mm.group(1) in reg:
            reg[mm.group(1)] = (reg[mm.group(1)] & 0xffff) | (int(mm.group(2), 0) << 16); continue
        targets = []
        if thumb:
            mm = re.match(r"(r\d+), pc$", ops)
            if op == "add" and mm and mm.group(1) in reg:
                targets.append((reg[mm.group(1)] + pcv) & 0xffffffff)
        else:
            mm = re.match(r"(r\d+), pc, (r\d+)$", ops)
            if op.startswith("add") and mm and mm.group(2) in reg:
                targets.append((reg[mm.group(2)] + pcv) & 0xffffffff)
            mm = re.match(r"(r\d+), \[pc, (r\d+)\]$", ops)
            if op.startswith("ldr") and mm and mm.group(2) in reg:
                targets.append((reg[mm.group(2)] + pcv) & 0xffffffff)
        if op.startswith("b"):
            mm = re.match(r"#?(0x[0-9a-f]+)", ops)
            if mm:
                t = int(mm.group(1), 16)
                if t in ind:
                    sig[cur].add(("call", ind[t]))
                elif t in starts and starts[t] != cur and not starts[t].startswith(("-[", "+[")):
                    sig[cur].add(("call", starts[t]))
        for a in targets:
            d = describe(img, S, syms, ind, a)
            if d:
                sig[cur].add(d)
    return sig
