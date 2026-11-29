#!/usr/bin/env python3
"""Generate Ghidra symbol/comment TSV annotations for 32-bit iOS Mach-O binaries (resolving shared-cache refs)."""

import argparse
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inspect_dsc import DyldSharedCache
from macho_objc_dump import MachOImage


def sanitize(s):
    s = re.sub(r"[^A-Za-z0-9_]", "_", s)
    s = re.sub(r"_+", "_", s).strip("_")
    return s[:64] if s else "sym"


def in_ranges(va, ranges):
    for lo, hi in ranges:
        if lo <= va < hi:
            return True
    return False


def main():
    parser = argparse.ArgumentParser(description="Generate Ghidra annotation TSV for Mach-O binary")
    parser.add_argument("binary", help="Standalone or decached Mach-O binary")
    parser.add_argument("out_tsv", help="Output TSV file")
    parser.add_argument("--dsc", help="Optional dyld_shared_cache to resolve external cache pointers")
    parser.add_argument("--cache-image", help="Image path inside --dsc if reading metadata from cache")
    args = parser.parse_args()

    dsc = DyldSharedCache(args.dsc) if args.dsc else None
    cache_file = open(args.dsc, "rb") if args.dsc else None

    img = MachOImage(args.binary)
    cache_img = MachOImage(args.dsc, dsc=dsc, image_path=args.cache_image, shared_file=cache_file) if (dsc and args.cache_image) else None
    meta_src = cache_img if cache_img is not None else img

    def read_bytes_any(va, size):
        off = img.vmaddr_to_offset(va)
        if off is not None:
            return img.read_at_offset(off, size)
        if cache_img is not None:
            coff = cache_img.vmaddr_to_offset(va)
            if coff is not None:
                return cache_img.read_at_offset(coff, size)
        return None

    def read_u32_any(va):
        v = img.read_u32_va(va)
        if v is not None:
            return v
        if cache_img is not None:
            return cache_img.read_u32_va(va)
        return None

    def read_cstr_any(va, max_len=512):
        s = img.read_cstring_va(va, max_len=max_len)
        if s is not None:
            return s
        if cache_img is not None:
            return cache_img.read_cstring_va(va, max_len=max_len)
        return None

    def resolve_class_name_any(va):
        if va in img.bindings:
            sym = img.bindings[va][2]
            for pfx in ("_OBJC_CLASS_$_", "_OBJC_METACLASS_$_"):
                if sym.startswith(pfx):
                    return sym[len(pfx):]
            return sym
        if cache_img is not None and va in cache_img.bindings:
            sym = cache_img.bindings[va][2]
            for pfx in ("_OBJC_CLASS_$_", "_OBJC_METACLASS_$_"):
                if sym.startswith(pfx):
                    return sym[len(pfx):]
            return sym
        ptr = read_u32_any(va)
        if not ptr:
            return None
        data_va = read_u32_any(ptr + 16)
        if not data_va:
            return None
        ro_va = data_va & ~3
        name_va = read_u32_any(ro_va + 16)
        if not name_va:
            return None
        return read_cstr_any(name_va)

    rows = []  # (addr, kind, label, comment)
    seen_labels = {}
    annotated_addrs = set()
    cstr_entries = {}  # va -> (kind, hex_with_nul)

    def add_row(addr, kind, base_label, comment):
        lbl = base_label
        cnt = seen_labels.get(lbl, 0)
        seen_labels[lbl] = cnt + 1
        if cnt > 0:
            lbl = f"{lbl}_{cnt}"
        annotated_addrs.add((addr, kind))
        rows.append((addr, kind, lbl, comment.replace("\t", " ").replace("\n", "\\n").replace("\r", "")))

    def add_cstr_if_external(va, kind, max_len=4096):
        if cache_img is None or va == 0 or va in cstr_entries:
            return
        if img.vmaddr_to_offset(va) is not None:
            return
        coff = cache_img.vmaddr_to_offset(va)
        if coff is None:
            return
        raw = cache_img.read_at_offset(coff, max_len)
        nul = raw.find(b"\x00")
        if nul == -1:
            return
        cstr_entries[va] = (kind, raw[: nul + 1].hex())

    # 1. ObjC methods (IMPs)
    meta = meta_src.parse_objc()
    for c in meta["classes"]:
        for m in c["class_methods"]:
            if m["imp"]:
                add_row(m["imp"] & ~1, "FUNC", f"+[{c['name']} {m['name']}]", m["types"])
        for m in c["instance_methods"]:
            if m["imp"]:
                add_row(m["imp"] & ~1, "FUNC", f"-[{c['name']} {m['name']}]", m["types"])
    for cat in meta["categories"]:
        for m in cat["class_methods"]:
            if m["imp"]:
                add_row(m["imp"] & ~1, "FUNC", f"+[{cat['class_name']}({cat['name']}) {m['name']}]", m["types"])
        for m in cat["instance_methods"]:
            if m["imp"]:
                add_row(m["imp"] & ~1, "FUNC", f"-[{cat['class_name']}({cat['name']}) {m['name']}]", m["types"])

    # 2. ObjC ivar offset variables in __DATA,__objc_const / __DATA,__objc_ivar
    ivar_ranges = []
    for sect in ("__objc_const", "__objc_ivar"):
        s = img.sections.get(("__DATA", sect))
        if s and s["size"] > 0:
            ivar_ranges.append((s["addr"], s["addr"] + s["size"]))
    clslist_bytes = meta_src.read_section_bytes("__DATA", "__objc_classlist")
    if clslist_bytes:
        for off in range(0, len(clslist_bytes) - 3, 4):
            cls_va = struct.unpack_from("<I", clslist_bytes, off)[0]
            data_va = read_u32_any(cls_va + 16)
            if not data_va:
                continue
            ro_va = data_va & ~3
            name_va = read_u32_any(ro_va + 16)
            cname = read_cstr_any(name_va) if name_va else None
            ivars_va = read_u32_any(ro_va + 28)
            if not (cname and ivars_va):
                continue
            hdr = read_bytes_any(ivars_va, 8)
            if not hdr or len(hdr) < 8:
                continue
            entsize, cnt = struct.unpack("<2I", hdr)
            if entsize < 12 or cnt > 4096:
                continue
            for i in range(cnt):
                ent = ivars_va + 8 + i * entsize
                off_ptr = read_u32_any(ent)
                in_va = read_u32_any(ent + 4)
                it_va = read_u32_any(ent + 8)
                iname = read_cstr_any(in_va) if in_va else None
                itype = read_cstr_any(it_va) if it_va else "?"
                if off_ptr and iname and in_ranges(off_ptr, ivar_ranges):
                    add_row(off_ptr, "LABEL", f"ivar_{sanitize(cname)}_{sanitize(iname)}", f"IVAR {cname}.{iname} ({itype})")

    # 3. __objc_selrefs
    sec = img.sections.get(("__DATA", "__objc_selrefs"))
    if sec and sec["size"] > 0:
        raw = img.read_section_bytes("__DATA", "__objc_selrefs")
        for off in range(0, len(raw) - 3, 4):
            slot_va = sec["addr"] + off
            str_va = struct.unpack_from("<I", raw, off)[0]
            sname = read_cstr_any(str_va)
            if sname:
                add_row(slot_va, "LABEL", "sel_" + sanitize(sname), f'SEL "{sname}"')
            add_cstr_if_external(str_va, "SEL")

    # 4. __objc_classrefs and __objc_superrefs
    for secname, pfx in (("__objc_classrefs", "cls_"), ("__objc_superrefs", "sup_")):
        sec = img.sections.get(("__DATA", secname))
        if sec and sec["size"] > 0:
            for off in range(0, sec["size"], 4):
                slot_va = sec["addr"] + off
                cname = resolve_class_name_any(slot_va)
                if cname:
                    add_row(slot_va, "LABEL", pfx + sanitize(cname), f"Class {cname}")

    # 5. __cfstring
    sec = img.sections.get(("__DATA", "__cfstring"))
    if sec and sec["size"] > 0:
        raw = img.read_section_bytes("__DATA", "__cfstring")
        for off in range(0, len(raw) - 15, 16):
            slot_va = sec["addr"] + off
            _, _, data_ptr, length = struct.unpack_from("<4I", raw, off)
            if data_ptr and length < 4096:
                txt = read_cstr_any(data_ptr, max_len=length + 1)
                if txt is not None:
                    add_row(slot_va, "LABEL", "CFSTR_" + sanitize(txt), f'@"{txt}"')
                add_cstr_if_external(data_ptr, "CFSTR", max_len=length + 16)

    # 6. Bindings (__nl_symbol_ptr, __la_symbol_ptr, __lazy_symbol)
    for addr, (_, lib_path, sym, is_weak) in sorted(img.bindings.items()):
        if sym:
            add_row(addr, "LABEL", "ptr_" + sanitize(sym), f"{sym} <- {os.path.basename(lib_path)}")

    # 7. Defined data/global symbol table entries
    data_ranges = []
    for (seg, sect), info in img.sections.items():
        if info["size"] <= 0:
            continue
        if (seg == "__DATA" and sect in ("__data", "__bss", "__common", "__const")) or (
            seg == "__TEXT" and sect == "__const"
        ):
            data_ranges.append((info["addr"], info["addr"] + info["size"]))

    labeled_data_vas = {addr for (addr, kind) in annotated_addrs if kind == "LABEL"}
    if img.symtab_info and img.symtab_info["nsyms"] > 0 and data_ranges:
        sym_data = img.read_at_offset(img.symtab_info["symoff"], img.symtab_info["nsyms"] * 12)
        str_data = img.read_at_offset(img.symtab_info["stroff"], img.symtab_info["strsize"])
        for i in range(img.symtab_info["nsyms"]):
            strx, n_type, n_sect, _, n_value = struct.unpack_from("<IBBHI", sym_data, i * 12)
            if (n_type & 0xE0) or (n_type & 0x0E) == 0 or n_value == 0:
                continue
            if n_value in labeled_data_vas or not in_ranges(n_value, data_ranges):
                continue
            if strx < len(str_data):
                end = str_data.find(b"\x00", strx)
                sname = str_data[strx : end if end != -1 else len(str_data)].decode("utf-8", errors="replace")
                if not sname or sname.startswith(("_OBJC_CLASS_$_", "_OBJC_METACLASS_$_", "_OBJC_IVAR_$_")):
                    continue
                labeled_data_vas.add(n_value)
                add_row(n_value, "LABEL", sanitize(sname), f"SYM {sname}")

    os.makedirs(os.path.dirname(args.out_tsv), exist_ok=True)
    with open(args.out_tsv, "w") as f:
        for addr, kind, lbl, cmt in rows:
            f.write(f"0x{addr:x}\t{kind}\t{lbl}\t{cmt}\n")
        for addr in sorted(cstr_entries):
            kind, hex_bytes = cstr_entries[addr]
            f.write(f"0x{addr:x}\tCSTR\t{kind}\t{hex_bytes}\n")

    img.close()
    if cache_img is not None:
        cache_img.close()
    if cache_file is not None:
        cache_file.close()
    print(f"Wrote {len(rows)} annotations (+ {len(cstr_entries)} CSTR overlays) to {args.out_tsv}")


if __name__ == "__main__":
    main()
