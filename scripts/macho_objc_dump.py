#!/usr/bin/env python3
"""Parse 32-bit LE Mach-O binaries and dyld_v1 shared-cache images (imports, exports, ObjC 2.0 headers)."""

import argparse
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inspect_dsc import DyldSharedCache

MH_MAGIC = 0xFEEDFACE

LC_SEGMENT = 0x1
LC_SYMTAB = 0x2
LC_DYSYMTAB = 0xB
LC_LOAD_DYLIB = 0xC
LC_ID_DYLIB = 0xD
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022

N_STAB = 0xE0
N_TYPE = 0x0E
N_UNDF = 0x00
N_EXT = 0x01
N_WEAK_REF = 0x0040

BIND_OPCODE_MASK = 0xF0
BIND_IMMEDIATE_MASK = 0x0F
BIND_OPCODE_DONE = 0x00
BIND_OPCODE_SET_DYLIB_ORDINAL_IMM = 0x10
BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB = 0x20
BIND_OPCODE_SET_DYLIB_SPECIAL_IMM = 0x30
BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM = 0x40
BIND_OPCODE_SET_TYPE_IMM = 0x50
BIND_OPCODE_SET_ADDEND_SLEB = 0x60
BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB = 0x70
BIND_OPCODE_ADD_ADDR_ULEB = 0x80
BIND_OPCODE_DO_BIND = 0x90
BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB = 0xA0
BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED = 0xB0
BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB = 0xC0

EXPORT_SYMBOL_FLAGS_KIND_MASK = 0x03
EXPORT_SYMBOL_FLAGS_REEXPORT = 0x08
EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER = 0x10


def read_uleb128(buf, pos):
    result = 0
    shift = 0
    while pos < len(buf):
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if (b & 0x80) == 0:
            break
        shift += 7
    return result, pos


def read_sleb128(buf, pos):
    result = 0
    shift = 0
    b = 0
    while pos < len(buf):
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        shift += 7
        if (b & 0x80) == 0:
            break
    if (shift < 64) and (b & 0x40):
        result |= -(1 << shift)
    return result, pos


def read_cstring_from_buf(buf, pos):
    end = buf.find(b"\x00", pos)
    if end == -1:
        return buf[pos:].decode("utf-8", errors="replace"), len(buf)
    return buf[pos:end].decode("utf-8", errors="replace"), end + 1


class MachOImage:
    """Represents a 32-bit LE Mach-O standalone binary or dyld_v1 shared-cache image."""

    def __init__(self, path, dsc=None, image_path=None, shared_file=None):
        self.file_path = path
        self.dsc = dsc
        self.image_path = image_path or path
        self.segments = []
        self.sections = {}  # (segname, sectname) -> dict
        self.dylibs = []    # 1-based list of dicts: path, kind
        self.id_dylib = None
        self.symtab_info = None
        self.dysymtab_info = None
        self.dyld_info = None
        self._owns_file = shared_file is None
        self._f = shared_file if shared_file is not None else open(path, "rb")

        if dsc is not None:
            match = [im for im in dsc.images if im["path"] == image_path]
            if not match:
                raise ValueError(f"Image {image_path} not found in {path}")
            self.header_offset = match[0]["file_offset"]
        else:
            self.header_offset = 0

        self._parse_header_and_load_commands()
        self.exports = self._parse_exports()
        self.bindings = self._parse_all_bindings()
        self.symbols = self._parse_symtab()

    def close(self):
        if self._owns_file and self._f and not self._f.closed:
            self._f.close()

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.close()

    def vmaddr_to_offset(self, vmaddr):
        if vmaddr == 0:
            return None
        if self.dsc is not None:
            return self.dsc.vmaddr_to_offset(vmaddr)
        for seg in self.segments:
            if seg["vmaddr"] <= vmaddr < seg["vmaddr"] + seg["vmsize"]:
                off = seg["fileoff"] + (vmaddr - seg["vmaddr"])
                return off
        return None

    def read_at_offset(self, off, size):
        self._f.seek(off)
        return self._f.read(size)

    def read_u32_va(self, vmaddr):
        off = self.vmaddr_to_offset(vmaddr)
        if off is None:
            return None
        data = self.read_at_offset(off, 4)
        if len(data) < 4:
            return None
        return struct.unpack("<I", data)[0]

    def read_cstring_va(self, vmaddr, max_len=1024):
        off = self.vmaddr_to_offset(vmaddr)
        if off is None:
            return None
        data = self.read_at_offset(off, max_len)
        return data.split(b"\x00", 1)[0].decode("utf-8", errors="replace")

    def read_section_bytes(self, segname, sectname):
        sec = self.sections.get((segname, sectname))
        if not sec or sec["size"] == 0:
            return b""
        off = self.vmaddr_to_offset(sec["addr"]) if self.dsc is not None else sec["offset"]
        if off is None:
            return b""
        return self.read_at_offset(off, sec["size"])

    def _parse_header_and_load_commands(self):
        hdr = self.read_at_offset(self.header_offset, 28)
        magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags = struct.unpack(
            "<I2i4I", hdr
        )
        if magic != MH_MAGIC:
            raise ValueError(f"{self.image_path}: unsupported magic {hex(magic)}")
        self.cputype = cputype
        self.cpusubtype = cpusubtype
        self.filetype = filetype

        pos = self.header_offset + 28
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack("<2I", self.read_at_offset(pos, 8))
            if cmd == LC_SEGMENT:
                seg_hdr = self.read_at_offset(pos + 8, 48)
                segname_b, vmaddr, vmsize, fileoff, filesize, maxp, initp, nsects, sflags = struct.unpack(
                    "<16s8I", seg_hdr
                )
                segname = segname_b.split(b"\x00", 1)[0].decode("ascii", errors="replace")
                self.segments.append(
                    {
                        "name": segname,
                        "vmaddr": vmaddr,
                        "vmsize": vmsize,
                        "fileoff": fileoff,
                        "filesize": filesize,
                    }
                )
                spos = pos + 56
                for _ in range(nsects):
                    sec_b = self.read_at_offset(spos, 68)
                    sname_b, seg2_b, addr, size, offset, align, reloff, nreloc, flags, r1, r2 = struct.unpack(
                        "<16s16s9I", sec_b
                    )
                    sname = sname_b.split(b"\x00", 1)[0].decode("ascii", errors="replace")
                    seg2 = seg2_b.split(b"\x00", 1)[0].decode("ascii", errors="replace")
                    self.sections[(seg2, sname)] = {
                        "addr": addr,
                        "size": size,
                        "offset": offset,
                        "flags": flags,
                        "reserved1": r1,
                        "reserved2": r2,
                    }
                    spos += 68
            elif cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB, LC_LOAD_UPWARD_DYLIB):
                name_off = struct.unpack("<I", self.read_at_offset(pos + 8, 4))[0]
                raw = self.read_at_offset(pos + name_off, cmdsize - name_off)
                dpath = raw.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
                kind = {
                    LC_LOAD_DYLIB: "LOAD",
                    LC_LOAD_WEAK_DYLIB: "WEAK",
                    LC_REEXPORT_DYLIB: "REEXPORT",
                    LC_LOAD_UPWARD_DYLIB: "UPWARD",
                }[cmd]
                self.dylibs.append({"path": dpath, "kind": kind})
            elif cmd == LC_ID_DYLIB:
                name_off = struct.unpack("<I", self.read_at_offset(pos + 8, 4))[0]
                raw = self.read_at_offset(pos + name_off, cmdsize - name_off)
                self.id_dylib = raw.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
            elif cmd == LC_SYMTAB:
                symoff, nsyms, stroff, strsize = struct.unpack("<4I", self.read_at_offset(pos + 8, 16))
                self.symtab_info = {
                    "symoff": symoff,
                    "nsyms": nsyms,
                    "stroff": stroff,
                    "strsize": strsize,
                }
            elif cmd == LC_DYSYMTAB:
                vals = struct.unpack("<18I", self.read_at_offset(pos + 8, 72))
                self.dysymtab_info = {
                    "ilocalsym": vals[0],
                    "nlocalsym": vals[1],
                    "iextdefsym": vals[2],
                    "nextdefsym": vals[3],
                    "iundefsym": vals[4],
                    "nundefsym": vals[5],
                    "indirectsymoff": vals[12],
                    "nindirectsyms": vals[13],
                    "extreloff": vals[14],
                    "nextrel": vals[15],
                }
            elif cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
                vals = struct.unpack("<10I", self.read_at_offset(pos + 8, 40))
                self.dyld_info = {
                    "rebase_off": vals[0],
                    "rebase_size": vals[1],
                    "bind_off": vals[2],
                    "bind_size": vals[3],
                    "weak_bind_off": vals[4],
                    "weak_bind_size": vals[5],
                    "lazy_bind_off": vals[6],
                    "lazy_bind_size": vals[7],
                    "export_off": vals[8],
                    "export_size": vals[9],
                }
            pos += cmdsize

    def _parse_exports(self):
        exports = {}
        if not self.dyld_info or self.dyld_info["export_size"] == 0:
            return exports
        buf = self.read_at_offset(self.dyld_info["export_off"], self.dyld_info["export_size"])
        stack = [(0, "")]
        visited = set()
        while stack:
            node_off, prefix = stack.pop()
            if node_off >= len(buf) or node_off in visited:
                continue
            visited.add(node_off)
            term_size, pos = read_uleb128(buf, node_off)
            if term_size != 0:
                flags, tpos = read_uleb128(buf, pos)
                if flags & EXPORT_SYMBOL_FLAGS_REEXPORT:
                    ord_val, tpos = read_uleb128(buf, tpos)
                    imp_name, tpos = read_cstring_from_buf(buf, tpos)
                    exports[prefix] = {"flags": flags, "reexport_ordinal": ord_val, "reexport_name": imp_name or prefix}
                else:
                    sym_off, tpos = read_uleb128(buf, tpos)
                    exports[prefix] = {"flags": flags, "offset": sym_off}
            child_pos = pos + term_size
            if child_pos >= len(buf):
                continue
            child_count = buf[child_pos]
            child_pos += 1
            for _ in range(child_count):
                edge, child_pos = read_cstring_from_buf(buf, child_pos)
                child_off, child_pos = read_uleb128(buf, child_pos)
                stack.append((child_off, prefix + edge))
        return exports

    def _decode_bind_stream(self, off, size, is_weak=False, is_lazy=False):
        entries = []
        if size == 0:
            return entries
        buf = self.read_at_offset(off, size)
        pos = 0
        lib_ordinal = 0
        sym_name = ""
        sym_flags = 0
        bind_type = 1
        address = 0
        while pos < len(buf):
            opcode = buf[pos] & BIND_OPCODE_MASK
            imm = buf[pos] & BIND_IMMEDIATE_MASK
            pos += 1
            if opcode == BIND_OPCODE_DONE:
                if not is_lazy:
                    break
            elif opcode == BIND_OPCODE_SET_DYLIB_ORDINAL_IMM:
                lib_ordinal = imm
            elif opcode == BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB:
                lib_ordinal, pos = read_uleb128(buf, pos)
            elif opcode == BIND_OPCODE_SET_DYLIB_SPECIAL_IMM:
                lib_ordinal = 0 if imm == 0 else (imm - 16)
            elif opcode == BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM:
                sym_flags = imm
                sym_name, pos = read_cstring_from_buf(buf, pos)
            elif opcode == BIND_OPCODE_SET_TYPE_IMM:
                bind_type = imm
            elif opcode == BIND_OPCODE_SET_ADDEND_SLEB:
                _, pos = read_sleb128(buf, pos)
            elif opcode == BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB:
                seg_off, pos = read_uleb128(buf, pos)
                seg_vm = self.segments[imm]["vmaddr"] if imm < len(self.segments) else 0
                address = (seg_vm + seg_off) & 0xFFFFFFFF
            elif opcode == BIND_OPCODE_ADD_ADDR_ULEB:
                delta, pos = read_uleb128(buf, pos)
                address = (address + delta) & 0xFFFFFFFF
            elif opcode == BIND_OPCODE_DO_BIND:
                entries.append((address, lib_ordinal, sym_name, is_weak or bool(sym_flags & 1)))
                address = (address + 4) & 0xFFFFFFFF
            elif opcode == BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB:
                delta, pos = read_uleb128(buf, pos)
                entries.append((address, lib_ordinal, sym_name, is_weak or bool(sym_flags & 1)))
                address = (address + 4 + delta) & 0xFFFFFFFF
            elif opcode == BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED:
                entries.append((address, lib_ordinal, sym_name, is_weak or bool(sym_flags & 1)))
                address = (address + 4 + imm * 4) & 0xFFFFFFFF
            elif opcode == BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB:
                count, pos = read_uleb128(buf, pos)
                skip, pos = read_uleb128(buf, pos)
                for _ in range(count):
                    entries.append((address, lib_ordinal, sym_name, is_weak or bool(sym_flags & 1)))
                    address = (address + 4 + skip) & 0xFFFFFFFF
        return entries

    def _parse_all_bindings(self):
        vm_map = {}
        if not self.dyld_info:
            return vm_map
        all_entries = []
        all_entries.extend(self._decode_bind_stream(self.dyld_info["bind_off"], self.dyld_info["bind_size"], False, False))
        all_entries.extend(self._decode_bind_stream(self.dyld_info["weak_bind_off"], self.dyld_info["weak_bind_size"], True, False))
        all_entries.extend(self._decode_bind_stream(self.dyld_info["lazy_bind_off"], self.dyld_info["lazy_bind_size"], False, True))
        for addr, lib_ord, sym_name, is_weak in all_entries:
            lib_path = self._resolve_ordinal(lib_ord)
            vm_map[addr] = (lib_ord, lib_path, sym_name, is_weak)
        return vm_map

    def _resolve_ordinal(self, lib_ord):
        if 1 <= lib_ord <= len(self.dylibs):
            return self.dylibs[lib_ord - 1]["path"]
        if lib_ord == 0:
            return self.id_dylib or self.image_path
        if lib_ord == -1:
            return "<main-executable>"
        if lib_ord == -2:
            return "<flat-namespace>"
        return f"<ordinal:{lib_ord}>"

    def _parse_symtab(self):
        defined_ext = set()
        defined_funcs = []  # (addr_no_thumb, is_thumb, name)
        undefs = []         # (lib_ord, lib_path, name, is_weak)
        if not self.symtab_info or self.symtab_info["nsyms"] == 0:
            return {"defined_ext": defined_ext, "defined_funcs": defined_funcs, "undefs": undefs}

        symoff = self.symtab_info["symoff"]
        nsyms = self.symtab_info["nsyms"]
        stroff = self.symtab_info["stroff"]
        strsize = self.symtab_info["strsize"]

        sym_data = self.read_at_offset(symoff, nsyms * 12)
        str_data = self.read_at_offset(stroff, strsize)

        for i in range(nsyms):
            strx, n_type, n_sect, n_desc, n_value = struct.unpack_from("<IBBHI", sym_data, i * 12)
            if n_type & N_STAB:
                continue
            if strx >= len(str_data):
                continue
            end = str_data.find(b"\x00", strx)
            name = str_data[strx:end if end != -1 else len(str_data)].decode("utf-8", errors="replace")
            ntype = n_type & N_TYPE
            is_ext = bool(n_type & N_EXT)
            if ntype == N_UNDF and is_ext:
                lib_ord = (n_desc >> 8) & 0xFF
                # Two-level namespace: 0 = self/flat, 255 = dynamic, 1..N = dylib
                lib_path = self._resolve_ordinal(lib_ord) if lib_ord not in (0, 255) else "<flat/dynamic>"
                undefs.append((lib_ord, lib_path, name, bool(n_desc & N_WEAK_REF)))
            elif ntype != N_UNDF:
                if is_ext:
                    defined_ext.add(name)
                if n_value != 0 and n_sect != 0:
                    defined_funcs.append((n_value & ~1, bool(n_value & 1), name))
        return {"defined_ext": defined_ext, "defined_funcs": defined_funcs, "undefs": undefs}

    def all_exported_symbols(self):
        """Return set of exported symbol names (from dyld export trie, falling back to external symbols)."""
        if self.exports:
            return set(self.exports.keys())
        return set(self.symbols["defined_ext"])

    def all_imported_symbols(self):
        """Return deduplicated list of (lib_path, sym_name, is_weak) from dyld bindings + symtab undefs."""
        seen = {}
        for _, lib_ord, lib_path, sym_name, is_weak in self._iter_bindings_sorted():
            if not sym_name:
                continue
            key = (lib_path, sym_name)
            if key not in seen:
                seen[key] = is_weak
            else:
                seen[key] = seen[key] and is_weak
        for lib_ord, lib_path, sym_name, is_weak in self.symbols["undefs"]:
            if not sym_name:
                continue
            # Prefer specific ordinal from dyld bindings if already recorded
            if any(k[1] == sym_name for k in seen):
                continue
            key = (lib_path, sym_name)
            if key not in seen:
                seen[key] = is_weak
        return sorted((lib_path, sym_name, weak) for (lib_path, sym_name), weak in seen.items())

    def _iter_bindings_sorted(self):
        for addr in sorted(self.bindings):
            lib_ord, lib_path, sym_name, is_weak = self.bindings[addr]
            yield addr, lib_ord, lib_path, sym_name, is_weak

    def extract_strings(self):
        """Return list of C strings from __TEXT,__cstring."""
        raw = self.read_section_bytes("__TEXT", "__cstring")
        if not raw:
            return []
        return [s.decode("utf-8", errors="replace") for s in raw.split(b"\x00") if s]

    # ---------- Objective-C 2.0 Metadata Parser ----------

    def _parse_method_list(self, vmaddr):
        if not vmaddr:
            return []
        off = self.vmaddr_to_offset(vmaddr)
        if off is None:
            return []
        entsize_flags, count = struct.unpack("<2I", self.read_at_offset(off, 8))
        entsize = entsize_flags & ~3
        if entsize == 0:
            entsize = 12
        methods = []
        data = self.read_at_offset(off + 8, count * entsize)
        for i in range(count):
            name_va, types_va, imp_va = struct.unpack_from("<3I", data, i * entsize)
            mname = self.read_cstring_va(name_va) or "?"
            mtypes = self.read_cstring_va(types_va) or ""
            methods.append({"name": mname, "types": mtypes, "imp": imp_va})
        return methods

    def _parse_ivar_list(self, vmaddr):
        if not vmaddr:
            return []
        off = self.vmaddr_to_offset(vmaddr)
        if off is None:
            return []
        entsize, count = struct.unpack("<2I", self.read_at_offset(off, 8))
        if entsize == 0:
            entsize = 20
        ivars = []
        data = self.read_at_offset(off + 8, count * entsize)
        for i in range(count):
            off_ptr, name_va, type_va, align, size = struct.unpack_from("<5I", data, i * entsize)
            iname = self.read_cstring_va(name_va) or "?"
            itype = self.read_cstring_va(type_va) or ""
            ivar_off = self.read_u32_va(off_ptr)
            ivars.append({"name": iname, "type": itype, "offset": ivar_off, "size": size})
        return ivars

    def _parse_property_list(self, vmaddr):
        if not vmaddr:
            return []
        off = self.vmaddr_to_offset(vmaddr)
        if off is None:
            return []
        entsize, count = struct.unpack("<2I", self.read_at_offset(off, 8))
        if entsize == 0:
            entsize = 8
        props = []
        data = self.read_at_offset(off + 8, count * entsize)
        for i in range(count):
            name_va, attr_va = struct.unpack_from("<2I", data, i * entsize)
            pname = self.read_cstring_va(name_va) or "?"
            pattr = self.read_cstring_va(attr_va) or ""
            props.append({"name": pname, "attributes": pattr})
        return props

    def _parse_protocol_ref_list(self, vmaddr):
        if not vmaddr:
            return []
        off = self.vmaddr_to_offset(vmaddr)
        if off is None:
            return []
        count = struct.unpack("<I", self.read_at_offset(off, 4))[0]
        if count == 0 or count > 4096:
            return []
        ptrs = struct.unpack(f"<{count}I", self.read_at_offset(off + 4, count * 4))
        names = []
        for p in ptrs:
            poff = self.vmaddr_to_offset(p)
            if poff is None:
                continue
            _, name_va = struct.unpack("<2I", self.read_at_offset(poff, 8))
            pname = self.read_cstring_va(name_va)
            if pname:
                names.append(pname)
        return names

    def _resolve_class_ref(self, ptr_field_va, ptr_val):
        if ptr_field_va in self.bindings:
            sym = self.bindings[ptr_field_va][2]
            for prefix in ("_OBJC_CLASS_$_", "_OBJC_METACLASS_$_"):
                if sym.startswith(prefix):
                    return sym[len(prefix):]
            return sym
        if ptr_val == 0:
            return None
        off = self.vmaddr_to_offset(ptr_val)
        if off is None:
            return f"0x{ptr_val:x}"
        vals = struct.unpack("<5I", self.read_at_offset(off, 20))
        ro_va = vals[4] & ~3
        ro_off = self.vmaddr_to_offset(ro_va)
        if ro_off is None:
            return f"0x{ptr_val:x}"
        ro_vals = struct.unpack("<10I", self.read_at_offset(ro_off, 40))
        return self.read_cstring_va(ro_vals[4]) or f"0x{ptr_val:x}"

    def parse_objc(self):
        """Parse classes, categories, and protocols from ObjC 2.0 sections."""
        classes = []
        categories = []
        protocols = []

        # 1. Protocols
        psec = self.sections.get(("__DATA", "__objc_protolist"))
        pbytes = self.read_section_bytes("__DATA", "__objc_protolist")
        if pbytes:
            count = len(pbytes) // 4
            ptrs = struct.unpack(f"<{count}I", pbytes[: count * 4])
            seen_proto = set()
            for pva in ptrs:
                if pva in seen_proto:
                    continue
                seen_proto.add(pva)
                poff = self.vmaddr_to_offset(pva)
                if poff is None:
                    continue
                isa, name_va, protos_va, inst_m, cls_m, opt_inst_m, opt_cls_m, inst_p = struct.unpack(
                    "<8I", self.read_at_offset(poff, 32)
                )
                pname = self.read_cstring_va(name_va) or "?"
                protocols.append(
                    {
                        "name": pname,
                        "protocols": self._parse_protocol_ref_list(protos_va),
                        "instance_methods": self._parse_method_list(inst_m),
                        "class_methods": self._parse_method_list(cls_m),
                        "optional_instance_methods": self._parse_method_list(opt_inst_m),
                        "optional_class_methods": self._parse_method_list(opt_cls_m),
                        "properties": self._parse_property_list(inst_p),
                    }
                )

        # 2. Classes
        cbytes = self.read_section_bytes("__DATA", "__objc_classlist")
        if cbytes:
            count = len(cbytes) // 4
            ptrs = struct.unpack(f"<{count}I", cbytes[: count * 4])
            for cva in ptrs:
                coff = self.vmaddr_to_offset(cva)
                if coff is None:
                    continue
                isa_va, super_va, cache_va, vtable_va, data_va = struct.unpack(
                    "<5I", self.read_at_offset(coff, 20)
                )
                ro_va = data_va & ~3
                ro_off = self.vmaddr_to_offset(ro_va)
                if ro_off is None:
                    continue
                ro = struct.unpack("<10I", self.read_at_offset(ro_off, 40))
                cname = self.read_cstring_va(ro[4]) or f"Class_{cva:x}"
                super_name = self._resolve_class_ref(cva + 4, super_va)
                inst_methods = self._parse_method_list(ro[5])
                adopted_protos = self._parse_protocol_ref_list(ro[6])
                ivars = self._parse_ivar_list(ro[7])
                props = self._parse_property_list(ro[9])

                class_methods = []
                if isa_va:
                    moff = self.vmaddr_to_offset(isa_va)
                    if moff is not None:
                        mvals = struct.unpack("<5I", self.read_at_offset(moff, 20))
                        mro_off = self.vmaddr_to_offset(mvals[4] & ~3)
                        if mro_off is not None:
                            mro = struct.unpack("<10I", self.read_at_offset(mro_off, 40))
                            class_methods = self._parse_method_list(mro[5])

                classes.append(
                    {
                        "name": cname,
                        "superclass": super_name,
                        "instance_size": ro[2],
                        "protocols": adopted_protos,
                        "ivars": ivars,
                        "properties": props,
                        "class_methods": class_methods,
                        "instance_methods": inst_methods,
                    }
                )

        # 3. Categories
        catbytes = self.read_section_bytes("__DATA", "__objc_catlist")
        if catbytes:
            count = len(catbytes) // 4
            ptrs = struct.unpack(f"<{count}I", catbytes[: count * 4])
            for catva in ptrs:
                catoff = self.vmaddr_to_offset(catva)
                if catoff is None:
                    continue
                name_va, cls_va, inst_m, cls_m, protos_va, inst_p = struct.unpack(
                    "<6I", self.read_at_offset(catoff, 24)
                )
                cat_name = self.read_cstring_va(name_va) or "?"
                cls_name = self._resolve_class_ref(catva + 4, cls_va) or "?"
                categories.append(
                    {
                        "name": cat_name,
                        "class_name": cls_name,
                        "protocols": self._parse_protocol_ref_list(protos_va),
                        "instance_methods": self._parse_method_list(inst_m),
                        "class_methods": self._parse_method_list(cls_m),
                        "properties": self._parse_property_list(inst_p),
                    }
                )

        return {"protocols": protocols, "classes": classes, "categories": categories}

    def format_headers(self):
        """Format parsed ObjC 2.0 metadata as class-dump-style Objective-C headers."""
        meta = self.parse_objc()
        lines = [
            f"// Generated by macho_objc_dump.py from {self.image_path}",
            f"// Classes: {len(meta['classes'])}, Categories: {len(meta['categories'])}, Protocols: {len(meta['protocols'])}",
            "",
        ]
        for p in meta["protocols"]:
            inh = f" <{', '.join(p['protocols'])}>" if p["protocols"] else ""
            lines.append(f"@protocol {p['name']}{inh}")
            for prop in p["properties"]:
                lines.append(f"@property ({prop['attributes']}) {prop['name']};")
            for m in p["class_methods"]:
                lines.append(f"+ ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            for m in p["instance_methods"]:
                lines.append(f"- ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            if p["optional_class_methods"] or p["optional_instance_methods"]:
                lines.append("@optional")
                for m in p["optional_class_methods"]:
                    lines.append(f"+ ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
                for m in p["optional_instance_methods"]:
                    lines.append(f"- ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            lines.append("@end\n")

        for c in meta["classes"]:
            sup = f" : {c['superclass']}" if c["superclass"] else ""
            prot = f" <{', '.join(c['protocols'])}>" if c["protocols"] else ""
            lines.append(f"@interface {c['name']}{sup}{prot} // instanceSize={c['instance_size']}")
            if c["ivars"]:
                lines.append("{")
                for iv in c["ivars"]:
                    off_s = f"0x{iv['offset']:x}" if iv["offset"] is not None else "?"
                    lines.append(f"    {iv['type']} {iv['name']}; // offset={off_s} size={iv['size']}")
                lines.append("}")
            for prop in c["properties"]:
                lines.append(f"@property ({prop['attributes']}) {prop['name']};")
            for m in c["class_methods"]:
                lines.append(f"+ ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            for m in c["instance_methods"]:
                lines.append(f"- ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            lines.append("@end\n")

        for cat in meta["categories"]:
            prot = f" <{', '.join(cat['protocols'])}>" if cat["protocols"] else ""
            lines.append(f"@interface {cat['class_name']} ({cat['name']}){prot}")
            for prop in cat["properties"]:
                lines.append(f"@property ({prop['attributes']}) {prop['name']};")
            for m in cat["class_methods"]:
                lines.append(f"+ ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            for m in cat["instance_methods"]:
                lines.append(f"- ({m['types']}) {m['name']}; // imp=0x{m['imp']:x}")
            lines.append("@end\n")

        return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description="Dump ObjC 2.0 headers and imports/exports from Mach-O or dyld_v1 cache")
    parser.add_argument("binary", help="Path to standalone Mach-O or dyld_shared_cache")
    parser.add_argument("--cache-image", help="Internal path inside dyld_shared_cache")
    parser.add_argument("--headers", action="store_true", help="Print ObjC headers")
    parser.add_argument("--imports", action="store_true", help="Print imported libraries and symbols")
    parser.add_argument("--exports", action="store_true", help="Print exported symbols")
    parser.add_argument("--output", help="Write output to file")
    args = parser.parse_args()

    dsc = DyldSharedCache(args.binary) if args.cache_image else None
    with MachOImage(args.binary, dsc=dsc, image_path=args.cache_image) as img:
        out = []
        if args.headers or (not args.imports and not args.exports):
            out.append(img.format_headers())
        if args.imports:
            out.append("=== DYLIBS ===")
            for i, d in enumerate(img.dylibs, 1):
                out.append(f"  [{i}] ({d['kind']}) {d['path']}")
            out.append("=== IMPORTS ===")
            for lib_path, sym, weak in img.all_imported_symbols():
                w = " [WEAK]" if weak else ""
                out.append(f"  {sym} <- {lib_path}{w}")
        if args.exports:
            out.append("=== EXPORTS ===")
            for sym in sorted(img.all_exported_symbols()):
                out.append(f"  {sym}")
        text = "\n".join(out) + "\n"
        if args.output:
            with open(args.output, "w") as f:
                f.write(text)
        else:
            sys.stdout.write(text)


if __name__ == "__main__":
    main()
