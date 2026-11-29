#!/usr/bin/env python3
"""Inspect and compare classic dyld_v1 shared cache files for iPhone OS 3.x."""

import argparse
import os
import struct
import sys

CPU_TYPE_ARM = 12
CPU_SUBTYPES_ARM = {
    0: "arm (all)",
    5: "armv4t",
    6: "armv6",
    7: "armv5tej",
    8: "xscale",
    9: "armv7",
    10: "armv7f",
    11: "armv7s",
    12: "armv7k",
}

MH_MAGIC = 0xFEEDFACE


def decode_cpu(cputype, cpusubtype):
    base_sub = cpusubtype & 0x00FFFFFF
    if cputype == CPU_TYPE_ARM:
        sub_name = CPU_SUBTYPES_ARM.get(base_sub, f"unknown_arm_sub_{base_sub}")
        return f"ARM({cputype})/{sub_name}({cpusubtype})"
    return f"cpu({cputype})/sub({cpusubtype})"


class DyldSharedCache:
    """Parser for dyld_v1 shared cache files."""

    def __init__(self, path):
        self.path = path
        with open(path, "rb") as f:
            header = f.read(40)
            if len(header) < 40:
                raise ValueError(f"{path}: file too small for dyld_v1 header")
            (
                magic_raw,
                self.mapping_offset,
                self.mapping_count,
                self.images_offset,
                self.images_count,
                self.dyld_base_address,
            ) = struct.unpack("<16s4IQ", header)

            self.magic = magic_raw.split(b"\x00", 1)[0].decode("ascii", errors="replace")
            if not self.magic.startswith("dyld_v1"):
                raise ValueError(f"{path}: unexpected magic {self.magic!r}")

            f.seek(self.mapping_offset)
            self.mappings = []
            for _ in range(self.mapping_count):
                addr, size, file_off, max_prot, init_prot = struct.unpack(
                    "<3Q2I", f.read(32)
                )
                self.mappings.append((addr, size, file_off, max_prot, init_prot))

            f.seek(self.images_offset)
            raw_images = []
            for _ in range(self.images_count):
                addr, mod_time, inode, path_off, pad = struct.unpack(
                    "<3Q2I", f.read(32)
                )
                raw_images.append((addr, mod_time, inode, path_off))

            self.images = []
            for addr, mod_time, inode, path_off in raw_images:
                f.seek(path_off)
                buf = f.read(512)
                img_path = buf.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
                file_off = self.vmaddr_to_offset(addr)
                mach_info = self._read_macho_header(f, file_off) if file_off is not None else None
                self.images.append(
                    {
                        "path": img_path,
                        "vmaddr": addr,
                        "file_offset": file_off,
                        "macho": mach_info,
                    }
                )

    def vmaddr_to_offset(self, vmaddr):
        for addr, size, file_off, _, _ in self.mappings:
            if addr <= vmaddr < addr + size:
                return file_off + (vmaddr - addr)
        return None

    @staticmethod
    def _read_macho_header(f, file_off):
        f.seek(file_off)
        hdr = f.read(28)
        if len(hdr) < 28:
            return None
        magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags = struct.unpack(
            "<I2i4I", hdr
        )
        if magic != MH_MAGIC:
            return {"magic": hex(magic), "arch": "non-32bit-or-invalid"}
        return {
            "magic": hex(magic),
            "cputype": cputype,
            "cpusubtype": cpusubtype,
            "filetype": filetype,
            "arch": decode_cpu(cputype, cpusubtype),
        }


def format_cache_summary(label, dsc):
    lines = [
        f"=== {label}: {os.path.basename(dsc.path)} ===",
        f"magic: {dsc.magic!r}",
        f"mappingOffset: {dsc.mapping_offset}, mappingCount: {dsc.mapping_count}",
        f"imagesOffset: {dsc.images_offset}, imagesCount: {dsc.images_count}",
        f"dyldBaseAddress: {hex(dsc.dyld_base_address)}",
    ]
    arch_counts = {}
    for img in dsc.images:
        arch = img["macho"]["arch"] if img["macho"] else "unmapped"
        arch_counts[arch] = arch_counts.get(arch, 0) + 1
    lines.append("architecture counts:")
    for arch, count in sorted(arch_counts.items()):
        lines.append(f"  {arch}: {count}")
    return lines


def main():
    parser = argparse.ArgumentParser(description="Inspect dyld_v1 shared cache(s)")
    parser.add_argument("primary", help="Path to primary dyld_shared_cache")
    parser.add_argument("--compare", help="Optional second dyld_shared_cache to diff against")
    parser.add_argument("--output", help="Optional output file path")
    args = parser.parse_args()

    dsc1 = DyldSharedCache(args.primary)
    lines = format_cache_summary("PRIMARY", dsc1)
    lines.append("")

    if args.compare:
        dsc2 = DyldSharedCache(args.compare)
        lines.extend(format_cache_summary("COMPARE", dsc2))
        lines.append("")

        map1 = {img["path"]: img for img in dsc1.images}
        map2 = {img["path"]: img for img in dsc2.images}
        only1 = sorted(set(map1) - set(map2))
        only2 = sorted(set(map2) - set(map1))

        lines.append(f"=== ONLY IN PRIMARY ({len(only1)}) ===")
        for p in only1:
            arch = map1[p]["macho"]["arch"] if map1[p]["macho"] else "unmapped"
            lines.append(f"  [{arch}] {p}")
        lines.append("")
        lines.append(f"=== ONLY IN COMPARE ({len(only2)}) ===")
        for p in only2:
            arch = map2[p]["macho"]["arch"] if map2[p]["macho"] else "unmapped"
            lines.append(f"  [{arch}] {p}")
        lines.append("")

    lines.append(f"=== ALL PRIMARY IMAGES ({len(dsc1.images)}) ===")
    for img in dsc1.images:
        arch = img["macho"]["arch"] if img["macho"] else "unmapped"
        lines.append(f"  [{arch}] {img['path']} @ {hex(img['vmaddr'])}")

    output_text = "\n".join(lines) + "\n"
    if args.output:
        with open(args.output, "w") as f:
            f.write(output_text)
        print(f"Wrote {len(lines)} lines to {args.output}")
    else:
        sys.stdout.write(output_text)


if __name__ == "__main__":
    main()
