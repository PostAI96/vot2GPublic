#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn a dylib extracted from an iOS 4.2.1 dyld_shared_cache (extract_dsc_dylib.py) back into a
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

Stored fixup table (VoiceDial.vsplugin, docs/voice-control-421.md): the result of step 1 for one
extract, kept as a JSON file of file offsets and fixup kinds (no bytes of the image), so that the
image can be made standalone from one cache. It applies only to the extract whose SHA-1 it records,
and only when every location it lists holds a word of the recorded kind; otherwise --table exits 3
and the caller falls back to diffing two caches.

Usage: standalone_dylib.py --a A.dylib --b B.dylib --cache-a dyld_shared_cache_of_A --out OUT [--report J]
         two copies; add --write-table T --cache-b CACHE_OF_B --image /path/in/cache --sources NAME_A NAME_B
         to also write (and self-check) the stored fixup table
       standalone_dylib.py --table T --a A.dylib --cache-a dyld_shared_cache_of_A --out OUT [--report J]
         from the stored table (exit 3: it does not apply to A)
       standalone_dylib.py --table T --check-cache --cache-a dyld_shared_cache_of_A
         extract the table's image from the cache and only check that the table applies (exit 0 or 3)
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


# --- Stored fixup tables (the two-copy diff, kept as a file) -----------------------------------------
# A table records, for one image extracted from one cache, every word the two-copy diff found moved
# (file offsets in the extract) and what kind of word it is, plus the SHA-1 of the extract it belongs
# to. With it, the second cache is not needed: the moved words are known without diffing. Offsets and
# fixup kinds only; no bytes of the image. Kinds:
#   text_pc_delta            __TEXT word that moved by (DATA shift - TEXT shift): a TEXT->DATA PC delta
#   ptr_to_TEXT, ptr_to_DATA __DATA word that moved by the TEXT / DATA shift: an in-image pointer
#   bound_external           a bind target (moved because the other cache prebound it elsewhere)
#   uniqued_string           a pointer to a selector string the cache builder uniqued into another image
#   objc_walked              Objective-C metadata handled by the structural walk (not by the diff)
#   objc_const_unreferenced  dead __objc_const words the cache builder left behind
#   outside_sections         __DATA padding between sections (never read)
TABLE_FORMAT = 1
TABLE_KINDS = ("text_pc_delta", "ptr_to_TEXT", "ptr_to_DATA", "bound_external", "uniqued_string", "objc_walked",
               "objc_const_unreferenced", "outside_sections")
EXIT_TABLE_MISMATCH = 3  # --table / --check-cache: the table does not apply (fall back to two caches)


class TableMismatch(Exception):
    pass


def git_blob_sha1(path):
    """What `git hash-object` prints for path (the tool's version, independent of any commit)."""
    import hashlib
    data = open(path, "rb").read()
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def sha1_hex(data):
    import hashlib
    return hashlib.sha1(data).hexdigest()


def scan_ranges(A):
    """File-offset ranges whose words the two-copy diff compares: __TEXT after the load commands, __DATA."""
    out = []
    for segname in ("__TEXT", "__DATA"):
        S = A.seg[segname]
        start = S["fo"]
        if segname == "__TEXT":
            start = min(c["off"] for c in S["sects"] if c["size"])  # skip header + load commands
        out.append((segname, start, S["fo"] + S["fsz"] - 3))
    return out


def diff_moved(A, B):
    """Two-copy diff: {file offset: (B word - A word) mod 2^32} for every word that differs."""
    moved = {}
    for _seg, lo, hi in scan_ranges(A):
        for fo in range(lo, hi, 4):
            x, y = u32(A.raw, fo), u32(B.raw, fo)
            if x != y:
                moved[fo] = (y - x) & 0xFFFFFFFF
    return moved


def moved_from_table(A, table):
    """The same {file offset: delta} from a stored table. Deltas are known for the kinds the code
    patches by delta; for the others only the location matters (None never equals a shift)."""
    dT, dD = int(table["dT"], 16), int(table["dD"], 16)
    delta = {"text_pc_delta": (dD - dT) & 0xFFFFFFFF, "ptr_to_TEXT": dT, "ptr_to_DATA": dD}
    kinds, moved = {}, {}
    ranges = {seg: (lo, hi) for seg, lo, hi in scan_ranges(A)}
    for kind, offs in table["fixups"].items():
        if kind not in TABLE_KINDS:
            raise TableMismatch(f"unknown fixup kind {kind!r}")
        seg = "__TEXT" if kind == "text_pc_delta" else "__DATA"
        lo, hi = ranges[seg]
        for fo in offs:
            if not (lo <= fo < hi) or (fo - lo) % 4 or fo in kinds:
                raise TableMismatch(f"{kind} location 0x{fo:x} is not a distinct aligned word of {seg}")
            kinds[fo] = kind
            moved[fo] = delta.get(kind)
    return dT, dD, moved, kinds


def validate_table(A, table_kinds, fields, bound_va, local_str, cache_cstr, oc_rng):
    """Each location a stored table records must hold, in this extract, a word of the kind recorded:
    the invariants the two-copy diff establishes (standalone() then also re-derives every kind and
    requires the table's, and requires every in-image pointer in __DATA to be listed)."""
    T, D = A.seg["__TEXT"], A.seg["__DATA"]
    t_lo, t_hi = T["vm"], T["vm"] + T["vmsize"]
    d_lo, d_hi = D["vm"], D["vm"] + D["vmsize"]
    # A TEXT->DATA PC-relative delta: from somewhere in __TEXT to somewhere in __DATA.
    delta_lo, delta_hi = (d_lo - t_hi) & 0xFFFFFFFF, (d_hi - t_lo) & 0xFFFFFFFF
    for fo, kind in sorted(table_kinds.items()):
        x = u32(A.raw, fo)
        S = T if kind == "text_pc_delta" else D
        va = S["vm"] + fo - S["fo"]
        sec = A.sect_at(va)
        if kind == "text_pc_delta":
            ok = delta_lo <= x <= delta_hi
        elif kind == "ptr_to_TEXT":
            ok = t_lo <= x < t_hi and va not in fields
        elif kind == "ptr_to_DATA":
            ok = d_lo <= x < d_hi and va not in fields
        elif kind == "bound_external":
            ok = va in bound_va and va not in fields
        elif kind == "uniqued_string":
            ok = (not (t_lo <= x < t_hi or d_lo <= x < d_hi) and va not in bound_va and va not in fields
                  and cache_cstr(x) in local_str)
        elif kind == "objc_walked":
            ok = va in fields
        elif kind == "objc_const_unreferenced":
            ok = oc_rng[0] <= va < oc_rng[1] and va not in fields and va not in bound_va
        else:  # outside_sections
            ok = sec is None and va not in fields
        if not ok:
            raise TableMismatch(f"file offset 0x{fo:x} (0x{va:x}) does not hold a {kind} word (0x{x:08x})")


def standalone(A, cache_a, dT, dD, moved, input_name, table_kinds=None):
    """Make A standalone, given the moved words (diff_moved or moved_from_table).
    Returns (bytes, report, kinds). With table_kinds (a stored table), every recorded location is first
    checked against the extract (validate_table) and any disagreement raises TableMismatch."""
    assert [s["name"] for s in A.segs] == ["__TEXT", "__DATA", "__LINKEDIT"]
    T, D, L = A.seg["__TEXT"], A.seg["__DATA"], A.seg["__LINKEDIT"]
    assert T["fo"] < D["fo"] < L["fo"]
    newT = 0
    newD = (T["vmsize"] + PAGE - 1) & ~(PAGE - 1)
    newL = newD + ((D["vmsize"] + PAGE - 1) & ~(PAGE - 1))
    shT = (newT - T["vm"]) & 0xFFFFFFFF
    shD = (newD - D["vm"]) & 0xFFFFFFFF
    ddist = ((newD - newT) - (D["vm"] - T["vm"])) & 0xFFFFFFFF
    raw = bytearray(A.raw)
    rep = {"input": input_name, "dT": hex(dT), "dD": hex(dD), "newDATA": hex(newD), "counts": {}}
    cnt = rep["counts"]
    kinds = {}  # file offset -> table kind, for every moved word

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
    dsc = DyldSharedCache(cache_a)
    cf = open(cache_a, "rb")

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

    if table_kinds is not None:
        try:
            validate_table(A, table_kinds, fields, bound_va, local_str, cache_cstr, oc_rng)
        except (ValueError, IndexError, struct.error) as e:  # e.g. a "string" with no end in the cache
            raise TableMismatch(f"validation could not read a recorded location: {e!r}")

    rebases = []
    missing = []
    for va, kind in sorted(fields.items()):
        if kind == "ptr" and in_data(va):
            fo = A.fo(va)
            classify_value(va, u32(A.raw, fo), fo, (A.sect_at(va) or {"name": "?"})["name"])
    for fo in sorted(moved):  # every word that differs between the two caches' copies, in file order
        x = u32(A.raw, fo)
        segname = "__TEXT" if fo < D["fo"] else "__DATA"
        S = A.seg[segname]
        va = S["vm"] + fo - S["fo"]
        if va in fields:
            kinds[fo] = "objc_walked"
            continue  # walked ObjC metadata, handled above
        if oc_rng[0] <= va < oc_rng[1]:
            bump("objc_const_unwalked_differs")
        d = moved[fo]
        sec = A.sect_at(va)
        secn = sec["name"] if sec else "?"
        if segname == "__TEXT":
            assert d == (dD - dT) & 0xFFFFFFFF, f"unexpected TEXT difference at 0x{va:x} ({secn})"
            struct.pack_into("<I", raw, fo, (x + ddist) & 0xFFFFFFFF)
            bump("text_pc_delta:" + secn)
            kinds[fo] = "text_pc_delta"
            continue
        new_loc = (seg_idx["__DATA"], va - D["vm"])
        if sec is None:
            bump("data_outside_sections_left_as_is")  # padding between sections: never read
            kinds[fo] = "outside_sections"
            continue
        if d == dT:
            struct.pack_into("<I", raw, fo, (x + shT) & 0xFFFFFFFF)
            rebases.append(new_loc)
            bump("ptr_to_TEXT")
            kinds[fo] = "ptr_to_TEXT"
        elif d == dD:
            struct.pack_into("<I", raw, fo, (x + shD) & 0xFFFFFFFF)
            rebases.append(new_loc)
            bump("ptr_to_DATA")
            kinds[fo] = "ptr_to_DATA"
        elif va in bound_va:
            struct.pack_into("<I", raw, fo, 0)
            bump("bound_external")
            kinds[fo] = "bound_external"
        elif oc_rng[0] <= va < oc_rng[1]:
            # Not reached by the ObjC walk and not a pointer by the diff: dead words the cache
            # builder left behind when it rewrote lists (nothing in the image points at them).
            bump("objc_const_unreferenced_left_as_is")
            kinds[fo] = "objc_const_unreferenced"
        else:
            s = cache_cstr(x)
            kinds[fo] = "uniqued_string"
            if s in local_str:
                struct.pack_into("<I", raw, fo, (local_str[s] + shT) & 0xFFFFFFFF)
                rebases.append(new_loc)
                bump("uniqued_string_redirected:" + secn)
            else:
                missing.append((hex(va), secn, s[:60].decode("latin-1")))
    if table_kinds is not None and kinds != table_kinds:
        bad = sorted(fo for fo in kinds if kinds[fo] != table_kinds.get(fo))
        raise TableMismatch(f"{len(bad)} recorded locations are not what the table says, first at file offset "
                            f"0x{bad[0]:x} ({table_kinds.get(bad[0])} in the table, {kinds[bad[0]]} in the extract)")
    if missing and table_kinds is not None:
        raise TableMismatch(f"unbound external pointers with no local string: {missing[:3]} ({len(missing)})")
    assert not missing, f"unbound external pointers with no local string: {missing[:10]} ({len(missing)})"
    # Unchanged words in DATA that nevertheless point into the image would be pointers into
    # regions that did not move between caches -- impossible here; check none point in-image.
    # (With a table: an in-image pointer the table does not list.)
    for fo in range(D["fo"], D["fo"] + D["fsz"] - 3, 4):
        x = u32(A.raw, fo)
        if fo not in moved and (T["vm"] <= x < T["vm"] + T["vmsize"] or D["vm"] <= x < D["vm"] + D["vmsize"]):
            if table_kinds is not None:
                raise TableMismatch(f"in-image pointer the table does not list at file offset 0x{fo:x}")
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
    return bytes(raw), rep, kinds


def load_table(path):
    with open(path) as f:
        t = json.load(f)
    if t.get("format") != TABLE_FORMAT:
        raise TableMismatch(f"{path}: table format {t.get('format')!r}, this tool reads {TABLE_FORMAT}")
    return t


def apply_table(a_path, cache_a, table_path):
    """Build from a stored table: SHA-1 check, then validation, then the standalone image.
    Raises TableMismatch when the table does not apply to this extract."""
    try:
        table = load_table(table_path)
        data = open(a_path, "rb").read()
        want = table["extract"]["sha1"]
        got = sha1_hex(data)
        if got != want:
            raise TableMismatch(f"the extract's SHA-1 is {got}, not the table's {want}; extract_dsc_dylib.py git "
                                f"blob {table['extract']['tool_git_blob'][:12]} made the table's, "
                                f"{tool_blob_here()[:12]} is here")
        A = Image(a_path)
        dT, dD, moved, kinds = moved_from_table(A, table)
    except (KeyError, TypeError, ValueError, AttributeError) as e:  # a table that is not one (JSON, keys)
        raise TableMismatch(f"{table_path} is not a usable fixup table: {e!r}")
    out, rep, _ = standalone(A, cache_a, dT, dD, moved, a_path, table_kinds=kinds)
    # Last check: the bytes the two-copy method gave when the table was written. A difference means a
    # location or kind the checks above cannot see (e.g. a bind target left out) or a standalone_dylib.py
    # changed since; either way the two-copy method decides (regenerate the table with --write-table).
    if sha1_hex(out) != table["result"]["standalone_sha1"]:
        raise TableMismatch(f"the result's SHA-1 is {sha1_hex(out)}, the table recorded "
                            f"{table['result']['standalone_sha1']} (standalone_dylib.py git blob "
                            f"{table['generated_by']['tool_git_blob'][:12]} then, "
                            f"{git_blob_sha1(os.path.abspath(__file__))[:12]} now)")
    rep["method"] = "fixup table " + os.path.relpath(table_path, os.path.dirname(os.path.dirname(HERE)))
    return out, rep, table


def tool_blob_here():
    return git_blob_sha1(os.path.join(os.path.dirname(HERE), "extract_dsc_dylib.py"))


def extract_image(cache, image, out_path):
    """The image extracted from the cache exactly as build_421.py does (scripts/extract_dsc_dylib.py)."""
    from extract_dsc_dylib import extract_dylib
    import contextlib
    import io
    with contextlib.redirect_stdout(io.StringIO()):
        extract_dylib(DyldSharedCache(cache), cache, image, out_path)


def table_json(t):
    """The table as text: one key per line, the fixup offset lists wrapped, for review in a diff."""
    def wrap(nums, ind):
        lines, cur = [], ""
        for n in nums:
            s = str(n)
            if cur and len(cur) + len(s) + 2 > 110:
                lines.append(cur + ",")
                cur = ""
            cur = (cur + ", " + s) if cur else s
        if cur:
            lines.append(cur)
        return "[\n" + "\n".join(ind + "  " + ln for ln in lines) + "\n" + ind + "]"
    out = ["{"]
    keys = list(t)
    for i, k in enumerate(keys):
        comma = "," if i < len(keys) - 1 else ""
        if k == "fixups":
            out.append(' "fixups": {')
            ks = list(t[k])
            for j, kind in enumerate(ks):
                c2 = "," if j < len(ks) - 1 else ""
                out.append(f'  {json.dumps(kind)}: {wrap(t[k][kind], "  ")}{c2}')
            out.append(" }" + comma)
        else:
            body = json.dumps(t[k], indent=1).replace("\n", "\n ")
            out.append(f" {json.dumps(k)}: {body}{comma}")
    out.append("}")
    return "\n".join(out) + "\n"


def write_table(path, A, a_path, b_path, cache_a, cache_b, image, dT, dD, kinds, out, rep, sources):
    by_kind = {k: sorted(fo for fo, v in kinds.items() if v == k) for k in TABLE_KINDS}
    old_comment = []
    if os.path.exists(path):
        with open(path) as f:
            old_comment = json.load(f).get("_comment", [])
    t = {
        "_comment": old_comment or [
            "Stored fixup table (standalone_dylib.py --write-table; do not edit by hand): the result of the",
            "two-copy diff for one shared-cache image, so the build can make it standalone from one cache.",
            "Offsets and fixup kinds only, no bytes of Apple's image: 'fixups' lists, per kind, the file",
            "offsets of the words in the extract that differ between the two caches' copies (kinds:",
            "standalone_dylib.py, TABLE_KINDS). Used only when the extract's SHA-1 is extract.sha1 and every",
            "location holds a word of its kind; otherwise the build falls back to diffing two caches.",
        ],
        "format": TABLE_FORMAT,
        "image": image,
        "extract": {"from": sources[0], "cache_sha1": sha1_file(cache_a), "sha1": sha1_hex(A.raw), "size": len(A.raw),
                    "tool": "scripts/extract_dsc_dylib.py", "tool_git_blob": tool_blob_here(),
                    "inspect_dsc_git_blob": git_blob_sha1(os.path.join(os.path.dirname(HERE), "inspect_dsc.py"))},
        "reference": {"from": sources[1], "cache_sha1": sha1_file(cache_b),
                      "sha1": sha1_hex(open(b_path, "rb").read())},
        "generated_by": {"tool": "scripts/armv6_421/standalone_dylib.py",
                         "tool_git_blob": git_blob_sha1(os.path.abspath(__file__))},
        "dT": hex(dT),
        "dD": hex(dD),
        "result": {"standalone_sha1": sha1_hex(out), "standalone_size": len(out), "rebases": rep["rebases"],
                   "binds": rep["binds"], "lazy_binds_made_immediate": rep["lazy_binds_made_immediate"],
                   "counts": rep["counts"]},
        "fixups": by_kind,
    }
    text = table_json(t)
    assert json.loads(text) == t
    with open(path, "w") as f:
        f.write(text)
    return t


def sha1_file(p):
    import hashlib
    h = hashlib.sha1()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--a", help="the image extracted from --cache-a (the copy that is made standalone)")
    ap.add_argument("--b", help="two-copy method: the same image extracted from another cache")
    ap.add_argument("--cache-a", required=True)
    ap.add_argument("--out")
    ap.add_argument("--report")
    ap.add_argument("--table", help="stored fixup table: build from --a and the table, no --b "
                    f"(exit {EXIT_TABLE_MISMATCH} when it does not apply)")
    ap.add_argument("--check-cache", action="store_true",
                    help="with --table and no --a: extract the table's image from --cache-a and only check "
                    f"that the table applies (exit 0) or not (exit {EXIT_TABLE_MISMATCH})")
    ap.add_argument("--write-table", help="two-copy method: also write the stored fixup table to this file "
                    "(needs --cache-b, --image, --sources)")
    ap.add_argument("--cache-b")
    ap.add_argument("--image", help="the image's path in the caches, e.g. /System/Library/.../VoiceDial")
    ap.add_argument("--sources", nargs=2, metavar=("A_NAME", "B_NAME"), help="names of the two extractions")
    a = ap.parse_args()
    if a.table:
        if a.b or a.write_table:
            ap.error("--table builds from one copy: no --b or --write-table")
        try:
            if a.check_cache:
                import tempfile
                table = load_table(a.table)
                with tempfile.TemporaryDirectory() as td:
                    ext = os.path.join(td, os.path.basename(table["image"]))
                    try:
                        extract_image(a.cache_a, table["image"], ext)
                    except (ValueError, OSError) as e:
                        raise TableMismatch(f"could not extract {table['image']} from {a.cache_a}: {e}")
                    apply_table(ext, a.cache_a, a.table)
                print(f"fixup table {os.path.basename(a.table)} applies to the {table['image']} in {a.cache_a}")
                return
            if not (a.a and a.out):
                ap.error("--table needs --a and --out (or --check-cache)")
            out, rep, table = apply_table(a.a, a.cache_a, a.table)
        except TableMismatch as e:
            print(f"TABLE MISMATCH: {e}")
            sys.exit(EXIT_TABLE_MISMATCH)
    else:
        if not (a.a and a.b and a.out):
            ap.error("the two-copy method needs --a, --b and --out (or use --table)")
        A, B = Image(a.a), Image(a.b)
        assert len(A.raw) == len(B.raw) and [s["name"] for s in A.segs] == ["__TEXT", "__DATA", "__LINKEDIT"]
        dT = (B.seg["__TEXT"]["vm"] - A.seg["__TEXT"]["vm"]) & 0xFFFFFFFF
        dD = (B.seg["__DATA"]["vm"] - A.seg["__DATA"]["vm"]) & 0xFFFFFFFF
        out, rep, kinds = standalone(A, a.cache_a, dT, dD, diff_moved(A, B), a.a)
        rep["method"] = "two copies"
        if a.write_table:
            if not (a.cache_b and a.image and a.sources):
                ap.error("--write-table needs --cache-b, --image and --sources")
            write_table(a.write_table, A, a.a, a.b, a.cache_a, a.cache_b, a.image, dT, dD, kinds, out, rep, a.sources)
            # Self-check: the table just written must apply to this extract and give the same bytes.
            again, _, _ = apply_table(a.a, a.cache_a, a.write_table)
            assert again == out, "the table does not reproduce the two-copy output"
            rep["table_written"] = a.write_table
    with open(a.out, "wb") as f:
        f.write(out)
    print(json.dumps(rep, indent=1))
    if a.report:
        with open(a.report, "w") as f:
            json.dump(rep, f, indent=1)


if __name__ == "__main__":
    main()
