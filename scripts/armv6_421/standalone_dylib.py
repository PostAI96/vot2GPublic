#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn a dylib extracted from an iOS 4.2.1 (or iPhone OS 3.1.3) dyld_shared_cache (extract_dsc_dylib.py) back into a
standalone, slidable dylib, so it can be translated (thumb2_armv6.py) and installed on a device whose
own cache lacks it (UIAccessibility and VoiceServices on the ARMv6 4.2.1 devices).

A cache image is laid out for the cache: __TEXT and __DATA sit hundreds of MB apart, it has no
rebase information (its address was fixed), its lazy pointers are prebound to other cache images,
the Objective-C selectors it references were uniqued into other images' strings, and its ObjC
metadata is flagged as already optimised. What this does:

1. Finds every pointer and every TEXT->DATA PC-relative delta exactly, by diffing two extractions of
   the same image from two caches (the iPod3,1 and iPhone2,1 4.2.1 caches put it at different
   addresses; the files are otherwise identical): a word that moved by the __TEXT shift is a pointer
   into __TEXT, by the __DATA shift a pointer into __DATA, by their difference a code delta.
2. Lays the image out compactly (__TEXT at 0, __DATA right after, __LINKEDIT after that) and patches
   those words for the new addresses; writes a rebase table covering every in-image pointer.
3. Pointers into other images that are bound by dyld stay (the bind entries rewrite them); pointers
   into other images that are NOT bound (selector strings uniqued by the cache builder) are pointed
   at the identical string inside the image itself (found in __objc_methname / __cstring / ...).
4. Lazy binds become ordinary binds (the prebound lazy pointers hold stale cache addresses).
5. The export trie and the symbol table get the new __DATA offsets.
6. Clears the "optimised by dyld" flags: __objc_imageinfo bit 3, method-list entsize flag bits,
   MH_PREBOUND / SPLIT_SEGS / in-cache header bits.

Usage: standalone_dylib.py --a A.dylib --b B.dylib --cache-a dyld_shared_cache_of_A --out OUT [--report J]
"""
import argparse
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from inspect_dsc import DyldSharedCache  # noqa: E402

LC_SEGMENT, LC_SYMTAB, LC_DYSYMTAB = 0x1, 0x2, 0xB
LC_DYLD_INFO, LC_DYLD_INFO_ONLY = 0x22, 0x80000022
LC_SEGMENT_SPLIT_INFO, LC_FUNCTION_STARTS, LC_CODE_SIGNATURE = 0x1E, 0x26, 0x1D
PAGE = 0x1000


def u32(b, o):
    return struct.unpack_from("<I", b, o)[0]


def uleb(buf, p):
    r = s = 0
    while True:
        x = buf[p]
        p += 1
        r |= (x & 0x7F) << s
        s += 7
        if not x & 0x80:
            return r, p


def sleb(buf, p):
    r = s = 0
    while True:
        x = buf[p]
        p += 1
        r |= (x & 0x7F) << s
        s += 7
        if not x & 0x80:
            if x & 0x40:
                r -= 1 << s
            return r, p


def enc_uleb(v):
    out = bytearray()
    while True:
        b = v & 0x7F
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


class Image:
    def __init__(self, path):
        self.path = path
        self.raw = bytearray(open(path, "rb").read())
        self.segs = []      # dicts: name, vm, vmsize, fo, fsz, pos(lc offset), sects
        self.cmds = []      # (cmd, pos, size)
        ncmds = u32(self.raw, 16)
        pos = 28
        for _ in range(ncmds):
            cmd, size = struct.unpack_from("<2I", self.raw, pos)
            self.cmds.append((cmd, pos, size))
            if cmd == LC_SEGMENT:
                name = self.raw[pos + 8:pos + 24].rstrip(b"\0").decode()
                vm, vmsz, fo, fsz = struct.unpack_from("<4I", self.raw, pos + 24)
                nsect = u32(self.raw, pos + 48)
                sects = []
                for i in range(nsect):
                    sp = pos + 56 + 68 * i
                    sects.append({"name": self.raw[sp:sp + 16].rstrip(b"\0").decode(),
                                  "seg": self.raw[sp + 16:sp + 32].rstrip(b"\0").decode(),
                                  "addr": u32(self.raw, sp + 32), "size": u32(self.raw, sp + 36),
                                  "off": u32(self.raw, sp + 40), "flags": u32(self.raw, sp + 56), "pos": sp})
                self.segs.append({"name": name, "vm": vm, "vmsize": vmsz, "fo": fo, "fsz": fsz, "pos": pos,
                                  "sects": sects})
            pos += size
        self.seg = {s["name"]: s for s in self.segs}

    def sect(self, seg, name):
        for s in self.seg[seg]["sects"]:
            if s["name"] == name:
                return s
        return None

    def sect_at(self, va):
        for s in self.segs:
            for c in s["sects"]:
                if c["addr"] <= va < c["addr"] + c["size"]:
                    return c
        return None

    def fo(self, va):
        for s in self.segs:
            if s["vm"] <= va < s["vm"] + s["fsz"]:
                return s["fo"] + va - s["vm"]
        raise ValueError(hex(va))

    def dyld_info(self):
        for cmd, pos, _ in self.cmds:
            if cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
                return pos, struct.unpack_from("<10I", self.raw, pos + 8)
        raise ValueError("no LC_DYLD_INFO")


def decode_binds(img, off, size, lazy):
    """-> list of entries dict(seg, off, ord, sym, flags, type, addend) in stream order."""
    out = []
    buf = img.raw
    p, end = off, off + size
    seg = seg_off = 0
    ordv, sym, flags, typ, addend = 0, "", 0, 1, 0
    while p < end:
        b = buf[p]
        p += 1
        op, imm = b & 0xF0, b & 0x0F
        if op == 0x00:
            if not lazy:
                break
            continue
        elif op == 0x10:
            ordv = imm
        elif op == 0x20:
            ordv, p = uleb(buf, p)
        elif op == 0x30:
            ordv = -imm if imm else 0
            if imm:
                ordv = (imm | 0xF0) - 0x100
        elif op == 0x40:
            flags = imm
            e = buf.index(0, p)
            sym = buf[p:e].decode()
            p = e + 1
        elif op == 0x50:
            typ = imm
        elif op == 0x60:
            addend, p = sleb(buf, p)
        elif op == 0x70:
            seg = imm
            seg_off, p = uleb(buf, p)
        elif op == 0x80:
            v, p = uleb(buf, p)
            seg_off = (seg_off + v) & 0xFFFFFFFF
        elif op in (0x90, 0xA0, 0xB0, 0xC0):
            reps, skip = 1, 0
            if op == 0xC0:
                reps, p = uleb(buf, p)
                skip, p = uleb(buf, p)
            for _ in range(reps):
                out.append({"seg": seg, "off": seg_off, "ord": ordv, "sym": sym, "flags": flags, "type": typ,
                            "addend": addend})
                if op == 0x90:
                    seg_off += 4
                elif op == 0xA0:
                    v, p = uleb(buf, p)
                    seg_off += 4 + v
                elif op == 0xB0:
                    seg_off += 4 + imm * 4
                else:
                    seg_off += 4 + skip
        else:
            raise ValueError(f"bind opcode 0x{b:02x}")
    return out


def encode_binds(entries):
    out = bytearray()
    for e in entries:
        o = e["ord"]
        if o <= 0:
            out.append(0x30 | (o & 0x0F))
        elif o < 16:
            out.append(0x10 | o)
        else:
            out.append(0x20)
            out += enc_uleb(o)
        out.append(0x40 | e["flags"])
        out += e["sym"].encode() + b"\0"
        out.append(0x50 | e["type"])
        if e["addend"]:
            raise ValueError("addend binds not supported")
        out.append(0x70 | e["seg"])
        out += enc_uleb(e["off"])
        out.append(0x90)  # BIND_OPCODE_DO_BIND
    out.append(0x00)
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def encode_rebases(seg_offsets):
    """seg_offsets: list of (seg_index, offset), pointer type. Simple, valid opcode stream."""
    out = bytearray([0x11])  # REBASE_OPCODE_SET_TYPE_IMM | POINTER
    for seg, off in sorted(seg_offsets):
        out.append(0x20 | seg)
        out += enc_uleb(off)
        out.append(0x51)  # DO_REBASE_IMM_TIMES 1
    out.append(0x00)
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def parse_exports(img, off, size):
    buf = bytes(img.raw[off:off + size])
    out = []
    stack = [(0, "")]
    while stack:
        node, pre = stack.pop()
        ts, p = uleb(buf, node)
        if ts:
            flags, q = uleb(buf, p)
            if flags & 0x8:
                raise ValueError("re-export in trie not supported")
            addr, q = uleb(buf, q)
            out.append((pre, flags, addr))
        c = p + ts
        n = buf[c]
        c += 1
        for _ in range(n):
            e = buf.index(0, c)
            lab = buf[c:e].decode()
            c = e + 1
            child, c = uleb(buf, c)
            stack.append((child, pre + lab))
    return out


def encode_exports(entries):
    """Compressed trie (Mach-O export info). entries: (name, flags, addr)."""
    root = {"t": None, "kids": {}}
    for name, flags, addr in entries:
        n = root
        for ch in name:
            n = n["kids"].setdefault(ch, {"t": None, "kids": {}})
        n["t"] = (flags, addr)

    def compress(n):
        new = {}
        for lab, k in n["kids"].items():
            while k["t"] is None and len(k["kids"]) == 1:
                (l2, k2), = k["kids"].items()
                lab += l2
                k = k2
            compress(k)
            new[lab] = k
        n["kids"] = new
    compress(root)
    nodes = []

    def order(n):
        nodes.append(n)
        for lab in sorted(n["kids"]):
            order(n["kids"][lab])
    order(root)
    for n in nodes:
        n["off"] = 0
    while True:
        changed = False
        off = 0
        for n in nodes:
            if n["off"] != off:
                n["off"] = off
                changed = True
            off += len(node_bytes(n))
        if not changed:
            break
    out = b"".join(node_bytes(n) for n in nodes)
    out += b"\0" * ((-len(out)) % 4)
    return out


def node_bytes(n):
    term = b""
    if n["t"] is not None:
        term = enc_uleb(n["t"][0]) + enc_uleb(n["t"][1])
    b = enc_uleb(len(term)) + term + bytes([len(n["kids"])])
    for lab in sorted(n["kids"]):
        b += lab.encode() + b"\0" + enc_uleb(n["kids"][lab]["off"])
    return b


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--a", required=True)
    ap.add_argument("--b", required=True)
    ap.add_argument("--cache-a", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--report")
    a = ap.parse_args()
    A, B = Image(a.a), Image(a.b)
    assert len(A.raw) == len(B.raw) and [s["name"] for s in A.segs] == ["__TEXT", "__DATA", "__LINKEDIT"]
    T, D, L = A.seg["__TEXT"], A.seg["__DATA"], A.seg["__LINKEDIT"]
    dT = (B.seg["__TEXT"]["vm"] - T["vm"]) & 0xFFFFFFFF
    dD = (B.seg["__DATA"]["vm"] - D["vm"]) & 0xFFFFFFFF
    newT = 0
    newD = (T["vmsize"] + PAGE - 1) & ~(PAGE - 1)
    newL = newD + ((D["vmsize"] + PAGE - 1) & ~(PAGE - 1))
    shT = (newT - T["vm"]) & 0xFFFFFFFF
    shD = (newD - D["vm"]) & 0xFFFFFFFF
    ddist = ((newD - newT) - (D["vm"] - T["vm"])) & 0xFFFFFFFF
    raw = bytearray(A.raw)
    rep = {"input": a.a, "dT": hex(dT), "dD": hex(dD), "newDATA": hex(newD), "counts": {}}
    cnt = rep["counts"]

    def bump(k):
        cnt[k] = cnt.get(k, 0) + 1

    dpos, di = A.dyld_info()
    rebase_off, rebase_size, bind_off, bind_size, weak_off, weak_size, lazy_off, lazy_size, exp_off, exp_size = di
    assert rebase_size == 0 and weak_size == 0
    binds = decode_binds(A, bind_off, bind_size, False)
    lazies = decode_binds(A, lazy_off, lazy_size, True)
    seg_idx = {s["name"]: i for i, s in enumerate(A.segs)}
    bound_va = {A.segs[e["seg"]]["vm"] + e["off"] for e in binds + lazies}

    # Strings inside the image, for redirecting selector pointers that the cache uniqued elsewhere.
    local_str = {}
    for s in T["sects"]:
        if s["name"] in ("__objc_methname", "__cstring", "__objc_methtype", "__objc_classname"):
            data = bytes(A.raw[s["off"]:s["off"] + s["size"]])
            p = 0
            while p < len(data):
                e = data.find(b"\0", p)
                if e < 0:
                    break
                local_str.setdefault(data[p:e], s["addr"] + p)
                if s["name"] == "__objc_methname":
                    local_str[data[p:e]] = s["addr"] + p  # prefer methname
                p = e + 1
    dsc = DyldSharedCache(a.cache_a)
    cf = open(a.cache_a, "rb")

    def cache_cstr(va):
        o = dsc.vmaddr_to_offset(va)
        if o is None:
            return b"<not in cache: 0x%x>" % va
        cf.seek(o)
        b = cf.read(512)
        return b[:b.index(b"\0")]

    # Objective-C metadata in __objc_const is walked structurally: the cache builder sorted (and in
    # places rebuilt) method lists per cache, so the two extractions are not word-for-word comparable
    # there. Pointer fields are classified by the address they hold.
    def rdA(va):
        try:
            return u32(A.raw, A.fo(va))
        except ValueError:
            return None
    fields = {}  # va -> "ptr" | "data"

    why = {}

    def mark(va, n_ptr_offsets, size, tag="?"):
        for k in range(0, size, 4):
            fields.setdefault(va + k, "ptr" if k in n_ptr_offsets else "data")
            why.setdefault(va + k, f"{tag}@0x{va:x}+{k}")

    def in_data(va):
        return va is not None and D["vm"] <= va < D["vm"] + D["vmsize"]

    def walk_list(va, entsize_ptrs, has_entsize=True):
        if not in_data(va) or va in fields:
            return []
        if has_entsize:
            ent, n = rdA(va) & ~3, rdA(va + 4)
            mark(va, (), 8, "listhdr")
            out = []
            for i in range(n):
                e = va + 8 + i * ent
                mark(e, entsize_ptrs, ent, f"entry{i}/list0x{va:x}")
                out.append(e)
            return out
        n = rdA(va)
        mark(va, (), 4)
        for i in range(n):
            mark(va + 4 + 4 * i, (0,), 4)
        return [rdA(va + 4 + 4 * i) for i in range(n)]

    seen_proto = set()

    def walk_proto(pva):
        if not in_data(pva) or pva in seen_proto:
            return
        seen_proto.add(pva)
        for off in (12, 16, 20, 24):
            walk_list(rdA(pva + off), (0, 4, 8))
        walk_list(rdA(pva + 28), (0, 4))
        for q in walk_list(rdA(pva + 8), (), has_entsize=False):
            walk_proto(q)

    def walk_ro(ro):
        if not in_data(ro) or ro in fields:
            return
        mark(ro, (12, 16, 20, 24, 28, 32, 36), 40, "class_ro")
        walk_list(rdA(ro + 20), (0, 4, 8))
        walk_list(rdA(ro + 28), (0, 4, 8))
        walk_list(rdA(ro + 36), (0, 4))
        for q in walk_list(rdA(ro + 24), (), has_entsize=False):
            walk_proto(q)

    def walk_class(c):
        for k in (c, rdA(c) if in_data(c) else None):
            if in_data(k):
                walk_ro(rdA(k + 16) & ~3)
    cl = A.sect("__DATA", "__objc_classlist")
    for i in range((cl["size"] if cl else 0) // 4):
        walk_class(rdA(cl["addr"] + 4 * i))
    cat = A.sect("__DATA", "__objc_catlist")
    for i in range((cat["size"] if cat else 0) // 4):
        c = rdA(cat["addr"] + 4 * i)
        if in_data(c):
            mark(c, (0, 4, 8, 12, 16, 20), 24)
            walk_list(rdA(c + 8), (0, 4, 8))
            walk_list(rdA(c + 12), (0, 4, 8))
            walk_list(rdA(c + 20), (0, 4))
            for q in walk_list(rdA(c + 16), (), has_entsize=False):
                walk_proto(q)
    for nm in ("__objc_protolist", "__objc_protorefs"):
        pl = A.sect("__DATA", nm)
        for i in range((pl["size"] if pl else 0) // 4):
            walk_proto(rdA(pl["addr"] + 4 * i))
    oc = A.sect("__DATA", "__objc_const")
    oc_rng = (oc["addr"], oc["addr"] + oc["size"]) if oc else (0, 0)
    rep["objc_const_words_walked"] = sum(1 for v in fields if oc_rng[0] <= v < oc_rng[1])
    rep["objc_const_words_total"] = (oc_rng[1] - oc_rng[0]) // 4

    def classify_value(va, x, fo, secn):
        new_loc = (seg_idx["__DATA"], va - D["vm"])
        if x == 0:
            return
        if T["vm"] <= x < T["vm"] + T["vmsize"]:
            struct.pack_into("<I", raw, fo, (x + shT) & 0xFFFFFFFF)
            rebases.append(new_loc)
            bump("objc_ptr_to_TEXT")
        elif D["vm"] <= x < D["vm"] + D["vmsize"]:
            struct.pack_into("<I", raw, fo, (x + shD) & 0xFFFFFFFF)
            rebases.append(new_loc)
            bump("objc_ptr_to_DATA")
        elif va in bound_va:
            struct.pack_into("<I", raw, fo, 0)
            bump("bound_external")
        else:
            st = cache_cstr(x)
            if st in local_str:
                struct.pack_into("<I", raw, fo, (local_str[st] + shT) & 0xFFFFFFFF)
                rebases.append(new_loc)
                bump("uniqued_string_redirected:" + secn)
            else:
                missing.append((hex(va), secn, why.get(va, "diff"), hex(x)))

    rebases = []
    missing = []
    for va, kind in sorted(fields.items()):
        if kind == "ptr" and in_data(va):
            fo = A.fo(va)
            classify_value(va, u32(A.raw, fo), fo, (A.sect_at(va) or {"name": "?"})["name"])
    # The iPhone OS 3.1.x cache builder turns each 16-byte __picsymbolstub4 stub
    #     ldr ip, [pc, #4] ; add ip, pc, ip ; ldr pc, [ip] ; .long lazy_ptr - (stub + 12)
    # into an absolute one,
    #     ldr ip, [pc, #0] ; ldr pc, [ip] ; .long lazy_ptr ; nop
    # (an absolute pointer in __TEXT, which a slidable image cannot have). Put back the PIC form ld64
    # emits, for the new addresses. (The 4.2.1 caches leave the stubs PIC; then nothing matches here.)
    pic_stub_words = set()
    ps = A.sect("__TEXT", "__picsymbolstub4")
    if ps:
        for va in range(ps["addr"], ps["addr"] + ps["size"], 16):
            fo = A.fo(va)
            w = struct.unpack_from("<4I", A.raw, fo)
            if w[0] == 0xE59FC004 and w[1] == 0xE08FC00C and w[2] == 0xE59CF000:
                bump("picsymbolstub4_already_pic")
                continue
            assert (w[0], w[1], w[3]) == (0xE59FC000, 0xE59CF000, 0xE1A00000), \
                f"unexpected __picsymbolstub4 stub at 0x{va:x}: {[hex(x) for x in w]}"
            lazy = w[2]
            assert D["vm"] <= lazy < D["vm"] + D["vmsize"], f"stub at 0x{va:x} points outside __DATA"
            assert (u32(B.raw, fo + 8) - lazy) & 0xFFFFFFFF == dD, f"stub at 0x{va:x}: not a __DATA pointer"
            delta = ((lazy + shD) - (va + shT + 12)) & 0xFFFFFFFF
            struct.pack_into("<4I", raw, fo, 0xE59FC004, 0xE08FC00C, 0xE59CF000, delta)
            pic_stub_words.add(va + 8)
            bump("picsymbolstub4_made_pic_again")
    for segname in ("__TEXT", "__DATA"):
        S = A.seg[segname]
        start = S["fo"]
        if segname == "__TEXT":
            start = min(c["off"] for c in S["sects"] if c["size"])  # skip header + load commands
        for fo in range(start, S["fo"] + S["fsz"] - 3, 4):
            x, y = u32(A.raw, fo), u32(B.raw, fo)
            if x == y:
                continue
            va = S["vm"] + fo - S["fo"]
            if va in fields or va in pic_stub_words:
                continue  # walked ObjC metadata / PIC stubs, handled above
            if oc_rng[0] <= va < oc_rng[1]:
                bump("objc_const_unwalked_differs")
            d = (y - x) & 0xFFFFFFFF
            sec = A.sect_at(va)
            secn = sec["name"] if sec else "?"
            if segname == "__TEXT":
                assert d == (dD - dT) & 0xFFFFFFFF, f"unexpected TEXT difference at 0x{va:x} ({secn})"
                struct.pack_into("<I", raw, fo, (x + ddist) & 0xFFFFFFFF)
                bump("text_pc_delta:" + secn)
                continue
            new_loc = (seg_idx["__DATA"], va - D["vm"])
            if sec is None:
                bump("data_outside_sections_left_as_is")  # padding between sections: never read
                continue
            if d == dT:
                struct.pack_into("<I", raw, fo, (x + shT) & 0xFFFFFFFF)
                rebases.append(new_loc)
                bump("ptr_to_TEXT")
            elif d == dD:
                struct.pack_into("<I", raw, fo, (x + shD) & 0xFFFFFFFF)
                rebases.append(new_loc)
                bump("ptr_to_DATA")
            elif va in bound_va:
                struct.pack_into("<I", raw, fo, 0)
                bump("bound_external")
            elif oc_rng[0] <= va < oc_rng[1]:
                # Not reached by the ObjC walk and not a pointer by the diff: dead words the cache
                # builder left behind when it rewrote lists (nothing in the image points at them).
                bump("objc_const_unreferenced_left_as_is")
            else:
                s = cache_cstr(x)
                if s in local_str:
                    struct.pack_into("<I", raw, fo, (local_str[s] + shT) & 0xFFFFFFFF)
                    rebases.append(new_loc)
                    bump("uniqued_string_redirected:" + secn)
                else:
                    missing.append((hex(va), secn, s[:60].decode("latin-1")))
    assert not missing, f"unbound external pointers with no local string: {missing[:10]} ({len(missing)})"
    # Unchanged words in DATA that nevertheless point into the image would be pointers into
    # regions that did not move between caches -- impossible here; check none point in-image.
    for fo in range(D["fo"], D["fo"] + D["fsz"] - 3, 4):
        x = u32(A.raw, fo)
        if x == u32(B.raw, fo) and (T["vm"] <= x < T["vm"] + T["vmsize"] or D["vm"] <= x < D["vm"] + D["vmsize"]):
            raise AssertionError(f"in-image pointer that did not move at file offset 0x{fo:x}")

    # ObjC: not optimised any more.
    ii = A.sect("__DATA", "__objc_imageinfo")
    if ii:
        ver, flags = struct.unpack_from("<2I", raw, ii["off"])
        struct.pack_into("<2I", raw, ii["off"], ver, flags & ~0x8)
        rep["objc_imageinfo_flags"] = [hex(flags), hex(flags & ~0x8)]

    def rd_new(va_new):  # read from patched image at NEW address
        for nm, base in (("__TEXT", newT), ("__DATA", newD)):
            S = A.seg[nm]
            if base <= va_new < base + S["fsz"]:
                return u32(raw, S["fo"] + va_new - base)
        return None

    def fix_mlist(ml):
        if not ml:
            return
        fo = A.seg["__DATA"]["fo"] + ml - newD
        ent = u32(raw, fo)
        if ent & 3:
            struct.pack_into("<I", raw, fo, ent & ~3)
            bump("method_list_flags_cleared")

    def fix_class(c):
        for k in (c, rd_new(c)):
            if k is None or not (newD <= k < newD + D["fsz"]):
                continue
            ro = rd_new(k + 16) & ~3
            fix_mlist(rd_new(ro + 20))

    cl = A.sect("__DATA", "__objc_classlist")
    for i in range((cl["size"] if cl else 0) // 4):
        fix_class(rd_new(cl["addr"] - D["vm"] + newD + 4 * i))
    cat = A.sect("__DATA", "__objc_catlist")
    for i in range((cat["size"] if cat else 0) // 4):
        c = rd_new(cat["addr"] - D["vm"] + newD + 4 * i)
        fix_mlist(rd_new(c + 8))
        fix_mlist(rd_new(c + 12))
    pl = A.sect("__DATA", "__objc_protolist")
    for i in range((pl["size"] if pl else 0) // 4):
        p = rd_new(pl["addr"] - D["vm"] + newD + 4 * i)
        for f in (12, 16, 20, 24):
            fix_mlist(rd_new(p + f))

    # Symbol table values
    for cmd, pos, _ in A.cmds:
        if cmd == LC_SYMTAB:
            symoff, nsyms = struct.unpack_from("<2I", raw, pos + 8)
            for i in range(nsyms):
                o = symoff + 12 * i
                n_type, n_sect = raw[o + 4], raw[o + 5]
                v = u32(raw, o + 8)
                if (n_type & 0x0E) == 0x0E and v:
                    if D["vm"] <= v < D["vm"] + D["vmsize"]:
                        struct.pack_into("<I", raw, o + 8, (v + shD) & 0xFFFFFFFF)
                    elif T["vm"] <= v < T["vm"] + T["vmsize"]:
                        struct.pack_into("<I", raw, o + 8, (v + shT) & 0xFFFFFFFF)

    # Exports: offsets are from the mach header; DATA symbols move by ddist.
    exports = parse_exports(A, exp_off, exp_size)
    new_exports = []
    nd = 0
    for name, flags, addr in exports:
        va = T["vm"] + addr
        if D["vm"] <= va < D["vm"] + D["vmsize"]:
            addr = (addr + ddist) & 0xFFFFFFFF
            nd += 1
        new_exports.append((name, flags, addr))
    rep["exports"] = len(exports)
    rep["exports_in_DATA_moved"] = nd

    # New LINKEDIT tail: rebase, binds (lazy folded in), export trie
    lazy_as_binds = [dict(e, flags=e["flags"]) for e in lazies]
    rebase_blob = encode_rebases(rebases)
    bind_blob = encode_binds(binds + lazy_as_binds)
    exp_blob = encode_exports(new_exports)
    tail_fo = L["fo"] + L["fsz"]
    tail_fo += (-tail_fo) % 16
    raw = raw[:L["fo"] + L["fsz"]] + b"\0" * (tail_fo - (L["fo"] + L["fsz"]))
    r_off = len(raw)
    raw += rebase_blob
    b_off = len(raw)
    raw += bind_blob
    e_off = len(raw)
    raw += exp_blob
    struct.pack_into("<10I", raw, dpos + 8, r_off, len(rebase_blob), b_off, len(bind_blob), 0, 0, 0, 0,
                     e_off, len(exp_blob))
    # ldid wants the string table to end the file: move a copy of it after the new tables.
    for cmd, pos, _ in A.cmds:
        if cmd == LC_SYMTAB:
            stroff, strsize = struct.unpack_from("<2I", raw, pos + 16)
            blob = bytes(raw[stroff:stroff + strsize])
            raw += b"\0" * ((-len(raw)) % 4)
            struct.pack_into("<I", raw, pos + 16, len(raw))
            raw += blob
    rep["rebases"] = len(rebases)
    rep["binds"] = len(binds)
    rep["lazy_binds_made_immediate"] = len(lazies)

    # Segments / sections to the new addresses
    for nm, base in (("__TEXT", newT), ("__DATA", newD), ("__LINKEDIT", newL)):
        S = A.seg[nm]
        sh = (base - S["vm"]) & 0xFFFFFFFF
        struct.pack_into("<I", raw, S["pos"] + 24, base)
        if nm == "__LINKEDIT":
            fsz = len(raw) - S["fo"]
            struct.pack_into("<I", raw, S["pos"] + 36, fsz)
            struct.pack_into("<I", raw, S["pos"] + 28, (fsz + PAGE - 1) & ~(PAGE - 1))
        for c in S["sects"]:
            struct.pack_into("<I", raw, c["pos"] + 32, (c["addr"] + sh) & 0xFFFFFFFF)
    # Header flags: not prebound, not split-seg, not in a cache
    flags = u32(raw, 24)
    struct.pack_into("<I", raw, 24, flags & ~(0x10 | 0x20 | 0x80000000))
    rep["header_flags"] = [hex(flags), hex(u32(raw, 24))]
    # Drop LC_SEGMENT_SPLIT_INFO / code signature if present (would be stale)
    for cmd, pos, size in A.cmds:
        assert cmd not in (LC_SEGMENT_SPLIT_INFO, LC_CODE_SIGNATURE), f"unexpected load command 0x{cmd:x}"
    with open(a.out, "wb") as f:
        f.write(raw)
    print(json.dumps(rep, indent=1))
    if a.report:
        with open(a.report, "w") as f:
            json.dump(rep, f, indent=1)


if __name__ == "__main__":
    main()
