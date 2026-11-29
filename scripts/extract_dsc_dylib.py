#!/usr/bin/env python3
"""Extract standalone 32-bit LE Mach-O dylibs from a classic dyld_v1 shared cache."""

import argparse
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inspect_dsc import DyldSharedCache

LC_SEGMENT = 0x1
LC_SYMTAB = 0x2
LC_DYSYMTAB = 0xB
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
LC_SEGMENT_SPLIT_INFO = 0x1E
S_ZEROFILL = 0x1
S_GB_ZEROFILL = 0xC


def page_align(n, page=0x1000):
    return (n + page - 1) & ~(page - 1)


def extract_dylib(dsc, cache_path, dylib_path, out_path):
    matches = [im for im in dsc.images if im["path"] == dylib_path]
    if not matches:
        raise ValueError(f"{dylib_path} not found in {cache_path}")
    hdr_off = matches[0]["file_offset"]

    with open(cache_path, "rb") as f:
        f.seek(hdr_off)
        magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags = struct.unpack(
            "<I2i4I", f.read(28)
        )
        if magic != 0xFEEDFACE:
            raise ValueError(f"Unsupported magic {hex(magic)} for {dylib_path}")

        segs = {}
        lc_positions = []
        pos = hdr_off + 28
        for _ in range(ncmds):
            f.seek(pos)
            cmd, cmdsize = struct.unpack("<2I", f.read(8))
            lc_positions.append((cmd, pos, cmdsize))
            if cmd == LC_SEGMENT:
                segname_b, vmaddr, vmsize, fileoff, filesize, maxp, initp, nsects, sflags = struct.unpack(
                    "<16s8I", f.read(48)
                )
                segname = segname_b.split(b"\x00", 1)[0].decode("ascii", errors="replace")
                sects = []
                spos = pos + 56
                for _ in range(nsects):
                    f.seek(spos)
                    sname_b, seg2_b, addr, size, offset, align, reloff, nreloc, secflags, r1, r2 = struct.unpack(
                        "<16s16s9I", f.read(68)
                    )
                    sects.append(
                        {
                            "pos_rel_hdr": spos - hdr_off,
                            "sname": sname_b.split(b"\x00", 1)[0].decode("ascii", errors="replace"),
                            "addr": addr,
                            "size": size,
                            "offset": offset,
                            "flags": secflags,
                        }
                    )
                    spos += 68
                segs[segname] = {
                    "pos_rel_hdr": pos - hdr_off,
                    "vmaddr": vmaddr,
                    "vmsize": vmsize,
                    "fileoff": fileoff,
                    "filesize": filesize,
                    "nsects": nsects,
                    "sects": sects,
                }
            pos += cmdsize

        text_seg = segs["__TEXT"]
        data_seg = segs.get("__DATA")
        link_seg = segs.get("__LINKEDIT")

        text_cache_off = dsc.vmaddr_to_offset(text_seg["vmaddr"])
        f.seek(text_cache_off)
        text_bytes = bytearray(f.read(text_seg["filesize"]))

        data_bytes = bytearray()
        new_data_off = len(text_bytes)
        if data_seg and data_seg["filesize"] > 0:
            data_cache_off = dsc.vmaddr_to_offset(data_seg["vmaddr"])
            f.seek(data_cache_off)
            data_bytes = bytearray(f.read(data_seg["filesize"]))

        new_linkedit_off = new_data_off + len(data_bytes)
        linkedit_bytes = bytearray()

        def append_linkedit(blob):
            nonlocal linkedit_bytes
            if not blob:
                return 0
            # 4-byte align entries
            while len(linkedit_bytes) % 4 != 0:
                linkedit_bytes.append(0)
            off = new_linkedit_off + len(linkedit_bytes)
            linkedit_bytes.extend(blob)
            return off

        # Patch __TEXT section offsets (relative to __TEXT file offset 0)
        struct.pack_into("<II", text_bytes, text_seg["pos_rel_hdr"] + 32, 0, len(text_bytes))
        for sec in text_seg["sects"]:
            sec_off = (sec["addr"] - text_seg["vmaddr"]) if sec["size"] > 0 else 0
            struct.pack_into("<I", text_bytes, sec["pos_rel_hdr"] + 40, sec_off)

        # Patch __DATA segment & section offsets
        if data_seg:
            struct.pack_into("<II", text_bytes, data_seg["pos_rel_hdr"] + 32, new_data_off, len(data_bytes))
            for sec in data_seg["sects"]:
                sec_type = sec["flags"] & 0xFF
                if sec["size"] > 0 and sec_type not in (S_ZEROFILL, S_GB_ZEROFILL):
                    sec_off = new_data_off + (sec["addr"] - data_seg["vmaddr"])
                else:
                    sec_off = 0
                struct.pack_into("<I", text_bytes, sec["pos_rel_hdr"] + 40, sec_off)

        # Rebuild __LINKEDIT load commands
        for cmd, lc_pos, cmdsize in lc_positions:
            rel = lc_pos - hdr_off
            if cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
                vals = list(struct.unpack_from("<10I", text_bytes, rel + 8))
                new_vals = []
                for idx in range(0, 10, 2):
                    old_off, sz = vals[idx], vals[idx + 1]
                    if sz > 0:
                        f.seek(old_off)
                        new_off = append_linkedit(f.read(sz))
                    else:
                        new_off = 0
                    new_vals.extend([new_off, sz])
                struct.pack_into("<10I", text_bytes, rel + 8, *new_vals)
            elif cmd == LC_SYMTAB:
                symoff, nsyms, stroff, strsize = struct.unpack_from("<4I", text_bytes, rel + 8)
                f.seek(symoff)
                raw_syms = f.read(nsyms * 12)
                f.seek(stroff)
                raw_strs = f.read(strsize)
                new_strtab = bytearray(b"\x00")
                str_remap = {0: 0}
                new_syms = bytearray()
                for i in range(nsyms):
                    strx, n_type, n_sect, n_desc, n_value = struct.unpack_from("<IBBHI", raw_syms, i * 12)
                    if strx not in str_remap:
                        if strx < len(raw_strs):
                            end = raw_strs.find(b"\x00", strx)
                            s = raw_strs[strx : end if end != -1 else len(raw_strs)]
                        else:
                            s = b""
                        str_remap[strx] = len(new_strtab)
                        new_strtab.extend(s + b"\x00")
                    new_syms.extend(struct.pack("<IBBHI", str_remap[strx], n_type, n_sect, n_desc, n_value))
                new_symoff = append_linkedit(new_syms)
                new_stroff = append_linkedit(new_strtab)
                struct.pack_into("<4I", text_bytes, rel + 8, new_symoff, nsyms, new_stroff, len(new_strtab))
            elif cmd == LC_DYSYMTAB:
                vals = list(struct.unpack_from("<18I", text_bytes, rel + 8))
                # Clear tables not packed here, keep indirectsyms
                ind_off, nind = vals[12], vals[13]
                new_ind_off = 0
                if nind > 0 and ind_off > 0:
                    f.seek(ind_off)
                    new_ind_off = append_linkedit(f.read(nind * 4))
                # toc(6,7), modtab(8,9), extref(10,11), indirect(12,13), extrel(14,15), locrel(16,17)
                for j in (6, 7, 8, 9, 10, 11, 14, 15, 16, 17):
                    vals[j] = 0
                vals[12] = new_ind_off
                vals[13] = nind
                struct.pack_into("<18I", text_bytes, rel + 8, *vals)
            elif cmd == LC_SEGMENT_SPLIT_INFO:
                old_off, sz = struct.unpack_from("<2I", text_bytes, rel + 8)
                new_off = 0
                if sz > 0 and old_off > 0:
                    f.seek(old_off)
                    new_off = append_linkedit(f.read(sz))
                struct.pack_into("<2I", text_bytes, rel + 8, new_off, sz)

        # Pad linkedit to 16 bytes
        while len(linkedit_bytes) % 16 != 0:
            linkedit_bytes.append(0)

        if link_seg:
            after_data_vm = (data_seg["vmaddr"] + data_seg["vmsize"]) if data_seg else (text_seg["vmaddr"] + text_seg["vmsize"])
            new_link_vm = page_align(after_data_vm)
            new_link_vmsz = max(0x1000, page_align(len(linkedit_bytes)))
            struct.pack_into(
                "<4I",
                text_bytes,
                link_seg["pos_rel_hdr"] + 24,
                new_link_vm,
                new_link_vmsz,
                new_linkedit_off,
                len(linkedit_bytes),
            )

        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "wb") as out:
            out.write(text_bytes)
            out.write(data_bytes)
            out.write(linkedit_bytes)

    return len(text_bytes) + len(data_bytes) + len(linkedit_bytes)


def main():
    parser = argparse.ArgumentParser(description="Decache 32-bit Mach-O dylibs from dyld_v1 shared cache")
    parser.add_argument("cache", help="Path to dyld_shared_cache")
    parser.add_argument("outdir", help="Output directory")
    parser.add_argument("images", nargs="+", help="Internal image paths to extract")
    args = parser.parse_args()

    dsc = DyldSharedCache(args.cache)
    for img_path in args.images:
        out_path = os.path.join(args.outdir, os.path.basename(img_path))
        sz = extract_dylib(dsc, args.cache, img_path, out_path)
        print(f"Extracted {img_path} -> {out_path} ({sz} bytes)")


if __name__ == "__main__":
    main()
