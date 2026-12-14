#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline static Thumb-2 -> ARMv6 translator for Apple ARMv7 Mach-O images (VOT2G, iOS 4.2.1).

Generalised from scripts/translate_voiced.py (which translated the 3GS's 3.1.3 voiced and was
verified bit-exact on an ARM1176). Works on MH_EXECUTE (non-PIE), MH_BUNDLE and MH_DYLIB images:

* Every original section and address stays where it was (__cstring, __const, ObjC metadata,
  literal pools, jump tables, stubs, __DATA), so all dyld binds, rebases and data references remain
  valid. Translated ARM code and its own literal pools go into a new R-X segment __TEXT2 placed
  just before __LINKEDIT.
* Code in the new segment is position independent: branches are relative, PC-relative address
  computations (literal + add pc, movw/movt + add pc, adr) are recomputed relative to the new
  location, so bundles and dylibs can still slide.
* Each original Thumb function entry is overwritten with a Thumb->ARM trampoline
  ("bx pc" [+ nop] then ARM "b <translated>"), so every pointer to a function that lives in data
  (Objective-C method IMPs, callbacks, block invoke pointers) keeps working without being found
  and rewritten. Functions made only of ARMv6-valid Thumb-1 instructions that are too short for a
  trampoline (e.g. "movs r0, #1; bx lr") are left in place and run natively.
* The rest of the original Thumb code is poisoned with 0xde00 (udf) so a stray jump faults loudly.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import struct
import subprocess
import sys
from collections import Counter
from typing import Any

import capstone
from capstone import arm as ca
import lief

lief.logging.disable()

PAGE_SIZE = 0x1000
UDF_THUMB_TRAP = 0xDE00
ARM_NOP = 0xE1A00000

NORETURN_SYMS = {
    "___assert_rtn",
    "_abort",
    "_exit",
    "__exit",
    "___stack_chk_fail",
    "_err",
    "_errx",
    "_pthread_exit",
}

REG_NAMES = {
    **{f"r{i}": i for i in range(13)},
    "sb": 9,
    "sl": 10,
    "fp": 11,
    "ip": 12,
    "sp": 13,
    "lr": 14,
    "pc": 15,
}

COND_MAP = {
    "eq": 0,
    "ne": 1,
    "cs": 2,
    "hs": 2,
    "cc": 3,
    "lo": 3,
    "mi": 4,
    "pl": 5,
    "vs": 6,
    "vc": 7,
    "hi": 8,
    "ls": 9,
    "ge": 10,
    "lt": 11,
    "gt": 12,
    "le": 13,
    "al": 14,
}

DP_OPCODES = {
    "and": 0,
    "eor": 1,
    "sub": 2,
    "rsb": 3,
    "add": 4,
    "adc": 5,
    "sbc": 6,
    "rsc": 7,
    "tst": 8,
    "teq": 9,
    "cmp": 10,
    "cmn": 11,
    "orr": 12,
    "mov": 13,
    "bic": 14,
    "mvn": 15,
}

FLAG_OPS = {
    "adds",
    "subs",
    "rsbs",
    "ands",
    "orrs",
    "bics",
    "eors",
    "movs",
    "mvns",
    "lsls",
    "lsrs",
    "asrs",
    "adcs",
    "sbcs",
    "rors",
    "cmp",
    "cmn",
    "tst",
    "teq",
}

TEST_OPS = {"cmp", "cmn", "tst", "teq"}


def opt_reg(ins: Any, reg_id: int) -> int | None:
    return REG_NAMES.get(ins.reg_name(reg_id))


def parse_reg(ins: Any, reg_id: int) -> int:
    name = ins.reg_name(reg_id)
    if name not in REG_NAMES:
        raise ValueError(f"Unsupported GPR {name!r} in {ins.mnemonic} {ins.op_str} @ 0x{ins.address:x}")
    return REG_NAMES[name]


def parse_vfp_reg(ins: Any, reg_id: int, allow_d16: bool = False) -> tuple[str, int]:
    name = ins.reg_name(reg_id)
    if name.startswith("s") and name[1:].isdigit():
        return "s", int(name[1:])
    if name.startswith("d") and name[1:].isdigit():
        idx = int(name[1:])
        if idx == 16 and allow_d16:
            return "d", 15
        if idx >= 16:
            raise ValueError(f"ARMv6 lacks d{idx} @ 0x{ins.address:x}")
        return "d", idx
    raise ValueError(f"Unsupported VFP reg {name!r} @ 0x{ins.address:x}")


def strip_w(mn: str) -> str:
    return mn[:-2] if mn.endswith(".w") else mn


def split_base_cond(mn: str, forced_cond: int | None) -> tuple[str, int]:
    """Return (base_mnemonic_without_cond_or_dotw, arm_cond)."""
    base = strip_w(mn)
    if base.startswith("b") and base not in ("bic", "bics", "bfi", "bfc", "bkpt", "bl", "blx", "bx"):
        if base == "b":
            return "b", 14 if forced_cond is None else forced_cond
        if len(base) == 3 and base[1:] in COND_MAP:
            return "b", COND_MAP[base[1:]]
    return base, 14 if forced_cond is None else forced_cond


def encode_arm_imm(val: int) -> int | None:
    """Return 12-bit ARM rotated-8-bit immediate ((rot4 << 8) | imm8), or None."""
    v = val & 0xFFFFFFFF
    for rot4 in range(16):
        rot = rot4 * 2
        imm8 = v if rot == 0 else (((v << rot) | (v >> (32 - rot))) & 0xFFFFFFFF)
        if imm8 <= 0xFF:
            return (rot4 << 8) | imm8
    return None


def split_arm_imm(val: int) -> list[int]:
    """Decompose any unsigned 32-bit value (>0) into valid ARM rotated-8-bit chunks."""
    v = val & 0xFFFFFFFF
    if v == 0:
        return [0]
    if encode_arm_imm(v) is not None:
        return [v]
    chunks: list[int] = []
    rem = v
    while rem:
        lsb = (rem & -rem).bit_length() - 1
        pos = lsb & ~1
        chunk = rem & (0xFF << pos)
        assert encode_arm_imm(chunk) is not None
        chunks.append(chunk)
        rem &= ~chunk
    return chunks


def enc_dp_imm(cond: int, op: int, s: int, rn: int, rd: int, imm12: int) -> int:
    return (cond << 28) | (1 << 25) | (op << 21) | (s << 20) | (rn << 16) | (rd << 12) | imm12


def enc_dp_reg(cond: int, op: int, s: int, rn: int, rd: int, shift_imm: int, sh_type: int, rm: int) -> int:
    return (
        (cond << 28)
        | (op << 21)
        | (s << 20)
        | (rn << 16)
        | (rd << 12)
        | ((shift_imm & 0x1F) << 7)
        | ((sh_type & 3) << 5)
        | (rm & 0xF)
    )


def enc_dp_reg_shift_reg(cond: int, op: int, s: int, rn: int, rd: int, rs: int, sh_type: int, rm: int) -> int:
    return (
        (cond << 28)
        | (op << 21)
        | (s << 20)
        | (rn << 16)
        | (rd << 12)
        | ((rs & 0xF) << 8)
        | ((sh_type & 3) << 5)
        | (1 << 4)
        | (rm & 0xF)
    )


def enc_ldr_lit(cond: int, rd: int, delta: int) -> int:
    """Encode ARM LDR<cc> Rd, [pc, #±offset12] where delta = target - (ins_va + 8)."""
    u = 1 if delta >= 0 else 0
    off = abs(delta)
    assert off < 4096, f"LDR literal pool offset out of range: {delta}"
    return (cond << 28) | (1 << 26) | (1 << 24) | (u << 23) | (1 << 20) | (15 << 16) | (rd << 12) | off


def enc_vldr_lit(cond: int, is_double: bool, reg_num: int, delta: int) -> int:
    """Encode ARM VLDR<cc> sD/dD, [pc, #±imm8*4] where delta = target - (ins_va + 8)."""
    u = 1 if delta >= 0 else 0
    off = abs(delta)
    assert off % 4 == 0 and (off // 4) <= 0xFF, f"VLDR literal offset out of range: {delta}"
    if is_double:
        vd = reg_num & 0xF
        d_bit = (reg_num >> 4) & 1
        cp = 0xB
    else:
        vd = reg_num >> 1
        d_bit = reg_num & 1
        cp = 0xA
    return (cond << 28) | 0x0D1F0000 | (u << 23) | (d_bit << 22) | (vd << 12) | (cp << 8) | (off // 4)


def enc_branch(cond: int, link: bool, src_va: int, dst_va: int) -> int:
    diff = dst_va - (src_va + 8)
    assert (diff & 3) == 0, f"Unaligned ARM branch target 0x{dst_va:x} from 0x{src_va:x}"
    imm24 = diff >> 2
    assert -0x800000 <= imm24 <= 0x7FFFFF, f"Branch out of 32MB range: 0x{src_va:x} -> 0x{dst_va:x}"
    return (cond << 28) | (0xB << 24 if link else 0xA << 24) | (imm24 & 0xFFFFFF)


def pick_scratch(exclude: set[int]) -> int:
    """Pick a safe GPR scratch register (caller-saved preferred, avoids sp/pc)."""
    for r in (12, 3, 2, 1, 0, 4, 5, 6, 7, 8, 9, 10, 11, 14):
        if r not in exclude:
            return r
    raise RuntimeError(f"No scratch register available outside {exclude}")


S_SYMBOL_STUBS = 0x8
LC_SEGMENT = 0x1
LC_SYMTAB = 0x2
LC_UNIXTHREAD = 0x5
LC_DYSYMTAB = 0xB
LC_CODE_SIGNATURE = 0x1D
LC_SEGMENT_SPLIT_INFO = 0x1E
LC_FUNCTION_STARTS = 0x26
LC_DATA_IN_CODE = 0x29
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
MH_EXECUTE, MH_DYLIB, MH_BUNDLE = 2, 6, 8
INDIRECT_SYMBOL_LOCAL = 0x80000000
INDIRECT_SYMBOL_ABS = 0x40000000


def iter_load_commands(raw: bytes):
    ncmds = struct.unpack_from("<I", raw, 16)[0]
    pos = 28
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", raw, pos)
        yield cmd, pos, size
        pos += size


def thumb1_v6_ok(ins: Any) -> bool:
    """True if this decoded Thumb instruction also executes, unchanged, on an ARMv6 (ARM1176) core."""
    mn = ins.mnemonic
    if ins.size == 4:
        if mn not in ("bl", "blx"):
            return False
        hw2 = struct.unpack_from("<H", ins.bytes, 2)[0]
        return (hw2 & 0x2800) == 0x2800  # J1 = J2 = 1: the Thumb-1 BL/BLX pair encoding
    if mn.startswith("it") or mn in ("cbz", "cbnz", "nop", "yield", "wfe", "wfi", "sev"):
        return False  # IT, CB{N}Z and the 0xbfx0 hints are ARMv6T2/ARMv7 only
    return True


class SeedInLiteralPool(Exception):
    def __init__(self, bad: set[int], n: int):
        super().__init__(f"code overlaps literal pool ({n} bytes); bogus entries {[hex(x) for x in sorted(bad)]}")
        self.bad = bad


class Thumb2Translator:
    def __init__(self, input_path: str, ghidra_c_paths: list[str], extra_seeds: list[int] | None = None,
                 ghidra_bias: int = 0):
        self.ghidra_bias = ghidra_bias
        self.input_path = input_path
        self.ghidra_c_paths = ghidra_c_paths
        self.extra_seeds = set(extra_seeds or [])
        with open(input_path, "rb") as f:
            self.raw = bytearray(f.read())
        magic, cputype, cpusub, self.filetype = struct.unpack_from("<4I", self.raw, 0)
        assert magic == 0xFEEDFACE and cputype == 12, "expects a thin 32-bit ARM Mach-O"
        self.lief_bin = lief.MachO.parse(input_path).at(0)

        text_sec = self.lief_bin.get_section("__TEXT", "__text")
        assert text_sec is not None
        self.text_va = text_sec.virtual_address
        self.text_fo = text_sec.offset
        self.text_sz = text_sec.size
        self.text_end = self.text_va + self.text_sz
        self.thumb_start = self.text_va

        # Symbol stub sections (ARM code: __symbolstub1, __picsymbolstub4, ...)
        self.stub_ranges: list[tuple[int, int]] = []
        self._stub_secs = []
        for cmd, pos, size in iter_load_commands(self.raw):
            if cmd != LC_SEGMENT:
                continue
            nsects = struct.unpack_from("<I", self.raw, pos + 48)[0]
            for i in range(nsects):
                sp = pos + 56 + i * 68
                sname = self.raw[sp : sp + 16].rstrip(b"\0").decode()
                segn = self.raw[sp + 16 : sp + 32].rstrip(b"\0").decode()
                addr, ssize, soff, _al, _ro, _nr, flags, r1, r2 = struct.unpack_from("<9I", self.raw, sp + 32)
                if (flags & 0xFF) == S_SYMBOL_STUBS:
                    self.stub_ranges.append((addr, addr + ssize))
                    self._stub_secs.append((sname, segn, addr, ssize, r1, r2))
        self.stub_va = min((a for a, _ in self.stub_ranges), default=0)
        self.stub_end = max((b for _, b in self.stub_ranges), default=0)

        self.nl_sec = self.lief_bin.get_section("__DATA", "__nl_symbol_ptr")
        self.dconst_sec = self.lief_bin.get_section("__DATA", "__const")

        self.cs = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB)
        self.cs.detail = True
        self.cs_arm = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_ARM)

        self.stub_to_sym: dict[int, str] = {}
        self.noreturn_stubs: set[int] = set()
        self._load_stub_symbols()

        # CFG analysis outputs
        self.visited: dict[int, Any] = {}
        self.lit_bytes: set[int] = set()
        self.jt_bytes: set[int] = set()
        self.tbb_tables: dict[int, tuple[str, int, int, list[int]]] = {}
        self.movpc_tables: dict[int, tuple[int, int, int, list[int]]] = {}
        self.movpc_skip: set[int] = set()
        self.func_entries: set[int] = set()
        self.data_code_ptrs: dict[int, int] = {}  # data VA -> Thumb code VA (odd pointer stored in data)

        # PC-relative analysis outputs
        self.pic_ldr_to_add: dict[int, int] = {}
        self.pic_add_to_ldr: dict[int, int] = {}
        self.spilled_add_pc: set[int] = set()

        # __TEXT2 placement: right after the last segment before __LINKEDIT
        self.linkedit = None
        last_end = 0
        for seg in self.lief_bin.segments:
            if seg.name == "__LINKEDIT":
                self.linkedit = seg
            elif seg.virtual_size:
                last_end = max(last_end, seg.virtual_address + seg.virtual_size)
        assert self.linkedit is not None
        self.text2_vm = (last_end + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
        self.text2_fo = self.linkedit.file_offset

    def is_stub(self, va: int) -> bool:
        return any(a <= va < b for a, b in self.stub_ranges)

    def va2fo(self, va: int) -> int:
        for seg in self.lief_bin.segments:
            if seg.virtual_address <= va < seg.virtual_address + seg.file_size:
                return seg.file_offset + (va - seg.virtual_address)
        raise ValueError(f"VA 0x{va:x} not file-backed")

    def read_u8(self, va: int) -> int:
        return self.raw[self.va2fo(va)]

    def read_u16(self, va: int) -> int:
        return struct.unpack_from("<H", self.raw, self.va2fo(va))[0]

    def read_u32(self, va: int) -> int:
        return struct.unpack_from("<I", self.raw, self.va2fo(va))[0]

    def read_i32(self, va: int) -> int:
        return struct.unpack_from("<i", self.raw, self.va2fo(va))[0]

    def _symtab(self):
        symoff = nsyms = stroff = 0
        indoff = nind = 0
        for cmd, pos, _ in iter_load_commands(self.raw):
            if cmd == LC_SYMTAB:
                symoff, nsyms, stroff, _ = struct.unpack_from("<4I", self.raw, pos + 8)
            elif cmd == LC_DYSYMTAB:
                indoff, nind = struct.unpack_from("<2I", self.raw, pos + 56)
        syms = []
        for i in range(nsyms):
            strx, n_type, n_sect, n_desc, n_value = struct.unpack_from("<IBBHI", self.raw, symoff + i * 12)
            end = self.raw.find(b"\0", stroff + strx)
            syms.append((self.raw[stroff + strx : end].decode("utf-8", "replace"), n_type, n_sect, n_desc, n_value))
        ind = [struct.unpack_from("<I", self.raw, indoff + 4 * i)[0] for i in range(nind)]
        return syms, ind

    def _load_stub_symbols(self):
        syms, ind = self._symtab()
        self._syms = syms
        for _sname, _segn, addr, ssize, r1, r2 in self._stub_secs:
            if not r2:
                continue
            for i in range(ssize // r2):
                k = r1 + i
                if k >= len(ind) or ind[k] & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS):
                    continue
                name = syms[ind[k]][0]
                sva = addr + i * r2
                self.stub_to_sym[sva] = name
                if name in NORETURN_SYMS:
                    self.noreturn_stubs.add(sva)

    def decode_one(self, va: int) -> Any | None:
        if va < self.thumb_start or va >= self.text_end or (va & 1):
            return None
        fo = self.va2fo(va)
        hw = struct.unpack_from("<H", self.raw, fo)[0]
        sz = 4 if (hw >> 11) in (0x1D, 0x1E, 0x1F) else 2
        if va + sz > self.text_end:
            return None
        ins = list(self.cs.disasm(bytes(self.raw[fo : fo + sz]), va, count=1))
        return ins[0] if ins else None

    @staticmethod
    def _find_jt_bound(idx_reg: int, prev: list[Any]) -> int | None:
        for pins in reversed(prev[-14:]):
            if pins.mnemonic in ("cmp", "cmp.w") and len(pins.operands) == 2:
                op0, op1 = pins.operands
                if op0.type == ca.ARM_OP_REG and op0.reg == idx_reg and op1.type == ca.ARM_OP_IMM:
                    pos = prev.index(pins)
                    for nins in prev[pos + 1 :]:
                        if nins.mnemonic in ("bhi", "bhi.w", "bls", "bls.w"):
                            return op1.imm + 1
                        if nins.mnemonic in ("bhs", "bhs.w", "bcs", "bcs.w", "bge", "bge.w", "blo", "blo.w", "bcc", "bcc.w"):
                            return op1.imm
        return None

    def rebase_addresses(self) -> list[int]:
        """Decode the dyld rebase opcodes (LC_DYLD_INFO[_ONLY]) into pointer VAs."""
        off = size = 0
        for cmd, pos, _ in iter_load_commands(self.raw):
            if cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
                off, size = struct.unpack_from("<2I", self.raw, pos + 8)
        segs = [s for s in self.lief_bin.segments]
        out, p, end = [], off, off + size
        seg_va = addr = 0

        def uleb(q):
            r = sh = 0
            while True:
                b = self.raw[q]
                q += 1
                r |= (b & 0x7F) << sh
                sh += 7
                if not b & 0x80:
                    return r, q
        while p < end:
            b = self.raw[p]
            p += 1
            op, imm = b & 0xF0, b & 0x0F
            if op == 0x00:
                break
            elif op == 0x10:  # SET_TYPE_IMM
                pass
            elif op == 0x20:  # SET_SEGMENT_AND_OFFSET_ULEB
                v, p = uleb(p)
                addr = segs[imm].virtual_address + v
            elif op == 0x30:  # ADD_ADDR_ULEB
                v, p = uleb(p)
                addr = (addr + v) & 0xFFFFFFFF
            elif op == 0x40:  # ADD_ADDR_IMM_SCALED
                addr += imm * 4
            elif op == 0x50:  # DO_REBASE_IMM_TIMES
                for _ in range(imm):
                    out.append(addr)
                    addr += 4
            elif op == 0x60:  # DO_REBASE_ULEB_TIMES
                n, p = uleb(p)
                for _ in range(n):
                    out.append(addr)
                    addr += 4
            elif op == 0x70:  # DO_REBASE_ADD_ADDR_ULEB
                v, p = uleb(p)
                out.append(addr)
                addr += 4 + v
            elif op == 0x80:  # DO_REBASE_ULEB_TIMES_SKIPPING_ULEB
                n, p = uleb(p)
                skip, p = uleb(p)
                for _ in range(n):
                    out.append(addr)
                    addr += 4 + skip
            else:
                raise ValueError(f"bad rebase opcode 0x{b:02x}")
        return out

    def _data_code_pointers(self) -> dict[int, int]:
        """Odd pointers into the Thumb text stored in data. Bundles/dylibs: exact, from the rebase
        table (lief). Executables (non-PIE, no rebase info): every aligned word of __DATA."""
        out: dict[int, int] = {}
        rebases = self.rebase_addresses() if self.filetype != MH_EXECUTE else []
        if rebases:
            cands = rebases
        else:
            cands = []
            for seg in self.lief_bin.segments:
                if seg.name in ("__DATA", "__OBJC", "__IMPORT"):
                    for va in range(seg.virtual_address, seg.virtual_address + seg.file_size - 3, 4):
                        cands.append(va)
        for va in cands:
            try:
                v = self.read_u32(va)
            except ValueError:
                continue
            if (v & 1) and self.thumb_start <= (v & ~1) < self.text_end:
                out[va] = v & ~1
        return out

    def discover_cfg(self):
        """Run discovery; a seed that turns out to sit in a literal pool (Ghidra sometimes makes a
        FUN_ out of pool words, the push-prologue gap scan can too) is dropped and discovery rerun."""
        self.bad_seeds: set[int] = set()
        for _attempt in range(8):
            try:
                return self._discover_cfg_once()
            except SeedInLiteralPool as e:
                if not e.bad or e.bad <= self.bad_seeds:
                    raise
                print(f"  dropping seeds in literal pools: {[hex(x) for x in sorted(e.bad)]}")
                self.bad_seeds |= e.bad
                self.visited, self.lit_bytes, self.jt_bytes = {}, set(), set()
                self.tbb_tables, self.movpc_tables, self.movpc_skip = {}, {}, set()
                self.func_entries = set()
                self.pic_ldr_to_add, self.pic_add_to_ldr, self.spilled_add_pc = {}, {}, set()
                self.lit_src = {}
        raise RuntimeError("seed cleanup did not converge")

    def _discover_cfg_once(self):
        seeds: set[int] = set()
        ghidra: set[int] = set()
        for path in self.ghidra_c_paths:
            with open(path, errors="replace") as f:
                for line in f:
                    m = re.match(r"^// @addr 0x([0-9a-fA-F]+)", line)
                    if m:
                        ghidra.add((int(m.group(1), 16) + self.ghidra_bias) & 0xFFFFFFFF)
        # Executables start with Apple's ARM-mode crt "start": keep it as ARM, translate from the
        # first Thumb function on.
        if self.filetype == MH_EXECUTE:
            entry = None
            for cmd, pos, _ in iter_load_commands(self.raw):
                if cmd == LC_UNIXTHREAD:
                    entry = struct.unpack_from("<I", self.raw, pos + 16 + 15 * 4)[0]  # r15 / pc
            if entry is not None and not (entry & 1) and self.text_va <= entry < self.text_end:
                # Thumb targets the ARM start code calls (blx #imm): main and friends
                # The ARM start code runs to its first unconditional b / bx (crt1: ... blx _main; b _exit).
                blx_t = []
                arm_end = None
                fo = self.va2fo(entry)
                for ins in self.cs_arm.disasm(bytes(self.raw[fo : fo + 0x200]), entry):
                    if ins.mnemonic == "blx" and ins.op_str.startswith("#"):
                        blx_t.append(int(ins.op_str[1:], 16) & ~1)
                    if ins.mnemonic in ("b", "bx"):
                        arm_end = ins.address + 4
                        break
                assert arm_end is not None and blx_t, "could not delimit the ARM start code"
                self.thumb_start = arm_end
                self.arm_entry = (entry, arm_end)
                bad_g = [a for a in ghidra if entry <= a < arm_end and a != entry]
                assert not bad_g, f"Ghidra functions inside the ARM start code: {bad_g}"
                ghidra |= {a for a in blx_t if a > entry}
        for a in ghidra:
            if self.thumb_start <= a < self.text_end and not (a & 1):
                seeds.add(a)
        for name, n_type, n_sect, n_desc, n_value in self._syms:
            if (n_type & 0x0E) == 0x0E and not (n_type & 0xE0) and n_value:  # N_SECT, not a stab
                a = n_value & ~1
                if (n_desc & 0x0008 or n_value & 1) and self.thumb_start <= a < self.text_end:
                    seeds.add(a)
        seeds |= {a for a in self.extra_seeds if self.thumb_start <= a < self.text_end}
        self.data_code_ptrs = self._data_code_pointers()
        self.unseeded_data_ptrs = {}
        self.data_ptr_entries = {}
        for dva, t in self.data_code_ptrs.items():
            ins = self.decode_one(t)
            if t in seeds or t in ghidra or (ins is not None and ins.mnemonic in ("push", "push.w")) or self.filetype != MH_EXECUTE:
                seeds.add(t)
            else:
                self.unseeded_data_ptrs[dva] = t

        self.ghidra_entries = ghidra
        seeds -= self.bad_seeds
        self.func_entries.update(seeds)
        seen_blocks = set(seeds)
        queue = list(seeds)

        def run_bfs():
            while queue:
                pc = queue.pop()
                it_rem = 0
                prev: list[Any] = []
                while self.thumb_start <= pc < self.text_end:
                    if pc in self.visited or pc in self.lit_bytes or pc in self.jt_bytes:
                        break
                    ins = self.decode_one(pc)
                    if ins is None:
                        break
                    self.visited[pc] = ins
                    prev.append(ins)
                    mn, op = ins.mnemonic, ins.op_str

                    if mn.startswith("it"):
                        it_rem = len(mn) - 1
                        pc += ins.size
                        continue
                    in_it = it_rem > 0
                    if it_rem > 0:
                        it_rem -= 1

                    if "[pc" in op and mn not in ("tbb", "tbh"):
                        for o in ins.operands:
                            if o.type == ca.ARM_OP_MEM and o.mem.base == ca.ARM_REG_PC:
                                lva = ((pc + 4) & ~3) + o.mem.disp
                                if self.thumb_start <= lva < self.text_end:
                                    nb = 8 if (mn == "vldr" and op.startswith("d")) else 4
                                    for k in range(nb):
                                        self.lit_bytes.add(lva + k)
                                    self.lit_src = getattr(self, "lit_src", {})
                                    self.lit_src.setdefault(lva, []).append(pc)

                    if mn in ("bl", "blx") and ins.operands and ins.operands[0].type == ca.ARM_OP_IMM:
                        t = ins.operands[0].imm
                        if self.thumb_start <= t < self.text_end:
                            self.func_entries.add(t)
                            if t not in seen_blocks:
                                seen_blocks.add(t)
                                queue.append(t)
                        if t in self.noreturn_stubs and not in_it:
                            break
                        pc += ins.size
                        continue

                    if mn in ("cbz", "cbnz"):
                        t = ins.operands[1].imm
                        if self.thumb_start <= t < self.text_end and t not in seen_blocks:
                            seen_blocks.add(t)
                            queue.append(t)
                        pc += ins.size
                        continue

                    if mn in ("tbb", "tbh"):
                        cnt = self._find_jt_bound(ins.operands[0].mem.index, prev)
                        assert cnt is not None, f"Unresolved jump table bound at 0x{pc:x}"
                        base = pc + 4
                        esz = 1 if mn == "tbb" else 2
                        tend = base + cnt * esz
                        for bva in range(base, tend + (tend & 1)):
                            self.jt_bytes.add(bva)
                        tgts = []
                        for i in range(cnt):
                            ov = self.read_u8(base + i) if mn == "tbb" else self.read_u16(base + i * 2)
                            t = base + ov * 2
                            tgts.append(t)
                            if self.thumb_start <= t < self.text_end and t not in seen_blocks:
                                seen_blocks.add(t)
                                queue.append(t)
                        self.tbb_tables[pc] = (mn, base, cnt, tgts)
                        break

                    base_mn = strip_w(mn)
                    is_br = base_mn == "b" or (
                        base_mn.startswith("b")
                        and base_mn not in ("bic", "bics", "bfi", "bfc", "bkpt", "bl", "blx", "bx")
                    )
                    if is_br:
                        if ins.operands and ins.operands[0].type == ca.ARM_OP_IMM:
                            t = ins.operands[0].imm
                            if self.thumb_start <= t < self.text_end and t not in seen_blocks:
                                seen_blocks.add(t)
                                queue.append(t)
                        if base_mn == "b" and not in_it:
                            break
                        pc += ins.size
                        continue

                    if mn == "mov" and ins.operands and ins.operands[0].type == ca.ARM_OP_REG and parse_reg(ins, ins.operands[0].reg) == 15:
                        if len(prev) >= 3 and prev[-2].mnemonic == "add.w" and prev[-3].mnemonic in ("addw", "adr"):
                            addw_ins = prev[-3]
                            idx_reg = prev[-2].operands[2].reg
                            cnt = self._find_jt_bound(idx_reg, prev[:-2])
                            assert cnt is not None, f"Unresolved mov-pc bound at 0x{pc:x}"
                            base = ((addw_ins.address + 4) & ~3) + addw_ins.operands[-1].imm
                            assert base == pc + 2, f"Unexpected mov-pc base 0x{base:x} != 0x{pc+2:x}"
                            tgts = []
                            for i in range(cnt):
                                eva = base + i * 4
                                for k in range(4):
                                    self.jt_bytes.add(eva + k)
                                eins = self.decode_one(eva)
                                assert eins is not None and strip_w(eins.mnemonic) == "b"
                                t = eins.operands[0].imm
                                tgts.append(t)
                                if self.thumb_start <= t < self.text_end and t not in seen_blocks:
                                    seen_blocks.add(t)
                                    queue.append(t)
                            self.movpc_tables[addw_ins.address] = (pc, base, cnt, tgts)
                            self.movpc_skip.add(prev[-2].address)
                            self.movpc_skip.add(pc)
                        break

                    if not in_it:
                        if mn == "bx":
                            break
                        if mn.startswith(("pop", "ldm")) and "pc" in op:
                            break
                        if mn.startswith(("ldr", "add")) and ins.operands and ins.operands[0].type == ca.ARM_OP_REG and parse_reg(ins, ins.operands[0].reg) == 15:
                            break
                    pc += ins.size

        run_bfs()

        def trace_pic_ldr(svas: list[int], idx: int, va: int, dst_reg: int) -> int | None:
            cur_reg = dst_reg
            for back in range(1, min(20, idx + 1)):
                pva = svas[idx - back]
                if va - pva > 64:
                    break
                pins = self.visited[pva]
                pmn = strip_w(pins.mnemonic)
                if pmn in ("bl", "blx", "bx", "b"):
                    break
                if pins.mnemonic in ("ldr", "ldr.w") and len(pins.operands) == 2 and pins.operands[0].type == ca.ARM_OP_REG and opt_reg(pins, pins.operands[0].reg) == cur_reg:
                    if pins.operands[1].type == ca.ARM_OP_MEM and pins.operands[1].mem.base == ca.ARM_REG_PC:
                        return pva
                    return None
                if pins.mnemonic in ("mov", "mov.w", "movs") and len(pins.operands) == 2 and pins.operands[0].type == ca.ARM_OP_REG and opt_reg(pins, pins.operands[0].reg) == cur_reg:
                    if pins.operands[1].type == ca.ARM_OP_REG and opt_reg(pins, pins.operands[1].reg) is not None:
                        cur_reg = opt_reg(pins, pins.operands[1].reg)
                        continue
                    return None
                if pmn in ("pop", "ldm", "ldmdb"):
                    start_i = 0 if pmn == "pop" else 1
                    if any(o.type == ca.ARM_OP_REG and opt_reg(pins, o.reg) == cur_reg for o in pins.operands[start_i:]):
                        return None
                elif pins.operands and pins.operands[0].type == ca.ARM_OP_REG and opt_reg(pins, pins.operands[0].reg) == cur_reg and pmn not in ("cmp", "cmn", "tst", "teq", "str", "strh", "strb"):
                    return None
            return None

        # Iteratively seed PIC odd targets + unreferenced push-prologue gap functions
        for _ in range(8):
            svas = sorted(self.visited.keys())
            added = 0
            for idx, va in enumerate(svas):
                ins = self.visited[va]
                if ins.mnemonic == "add" and len(ins.operands) == 2 and ins.operands[1].type == ca.ARM_OP_REG and opt_reg(ins, ins.operands[1].reg) == 15:
                    r_dst = opt_reg(ins, ins.operands[0].reg)
                    if r_dst is None:
                        continue
                    pva = trace_pic_ldr(svas, idx, va, r_dst)
                    if pva is not None:
                        pins = self.visited[pva]
                        lva = ((pva + 4) & ~3) + pins.operands[1].mem.disp
                        if lva + 4 <= self.text_end:
                            val = self.read_i32(lva)
                            tgt = (va + 4 + val) & 0xFFFFFFFF
                            if (tgt & 1) and self.thumb_start <= (tgt & ~1) < self.text_end:
                                self.func_entries.add(tgt & ~1)
                                if (tgt & ~1) not in seen_blocks:
                                    seen_blocks.add(tgt & ~1)
                                    queue.append(tgt & ~1)
                                    added += 1

            # Also seed gap functions whose entry is a valid push prologue
            covered = {v + k for v, i in self.visited.items() for k in range(i.size)} | self.lit_bytes | self.jt_bytes
            va = self.thumb_start
            while va < self.text_end:
                if va not in covered:
                    g_start = va
                    while va < self.text_end and va not in covered:
                        va += 1
                    if va - g_start >= 4:
                        probe = g_start + (g_start & 1)
                        while probe < va - 2 and self.read_u16(probe) in (0xBF00, 0x46C0):
                            probe += 2
                        pins = self.decode_one(probe)
                        if pins and pins.mnemonic in ("push", "push.w") and probe not in seen_blocks and probe not in self.bad_seeds:
                            self.func_entries.add(probe)
                            seen_blocks.add(probe)
                            queue.append(probe)
                            added += 1
                else:
                    va += 1

            if added:
                run_bfs()
            else:
                break

        # Data pointers that matched no seed (executables only): an already-discovered instruction
        # start becomes an entry (it needs a trampoline); a target in undiscovered bytes is seeded
        # (leaf callbacks have no push prologue); targets in literal pools or mid-instruction are data.
        for _ in range(4):
            code_bytes = {v + k for v, i in self.visited.items() for k in range(i.size)}
            new = []
            for dva, t in list(self.unseeded_data_ptrs.items()):
                if t in self.visited:
                    self.func_entries.add(t)
                    self.data_ptr_entries[dva] = t
                    del self.unseeded_data_ptrs[dva]
                elif t not in code_bytes and t not in self.lit_bytes and t not in self.jt_bytes \
                        and t not in self.bad_seeds and self.decode_one(t) is not None:
                    new.append(t)
                    self.data_ptr_entries[dva] = t
                    del self.unseeded_data_ptrs[dva]
            if not new:
                break
            for t in new:
                self.func_entries.add(t)
                seen_blocks.add(t)
                queue.append(t)
            run_bfs()
        code_bytes = {v + k for v, i in self.visited.items() for k in range(i.size)}
        ov = code_bytes & self.lit_bytes
        if ov:
            self.lit_src = getattr(self, "lit_src", {})
            for a in sorted(ov)[:12]:
                owner = max((v for v in self.visited if v <= a), default=None)
                print(f"  overlap 0x{a:x}: insn 0x{owner:x} {self.visited[owner].mnemonic} {self.visited[owner].op_str}; "
                      f"literal used by {[hex(x) for x in self.lit_src.get(a & ~3, [])][:4]}")
        if ov:
            bad = {e for e in self.func_entries if e in self.lit_bytes}
            raise SeedInLiteralPool(bad, len(ov))
        assert not (code_bytes & self.jt_bytes), f"Code overlaps jump table: {len(code_bytes & self.jt_bytes)}"

        # Resolve final PIC pairing across all discovered instructions
        svas = sorted(self.visited.keys())
        for idx, va in enumerate(svas):
            ins = self.visited[va]
            if ins.mnemonic == "add" and len(ins.operands) == 2 and ins.operands[1].type == ca.ARM_OP_REG and opt_reg(ins, ins.operands[1].reg) == 15:
                r_dst = opt_reg(ins, ins.operands[0].reg)
                assert r_dst is not None
                found_ldr = trace_pic_ldr(svas, idx, va, r_dst)
                if found_ldr is not None:
                    assert found_ldr not in self.pic_ldr_to_add, f"Shared PIC ldr @ 0x{found_ldr:x}"
                    self.pic_ldr_to_add[found_ldr] = va
                    self.pic_add_to_ldr[va] = found_ldr
                else:
                    self.spilled_add_pc.add(va)

    def _build_shift_imm_args(self, sh_type: int, sh_val: int) -> tuple[int, int]:
        if sh_type == 0:
            return 0, 0
        if sh_type == ca.ARM_SFT_LSL:
            assert 0 <= sh_val <= 31
            return sh_val, 0
        if sh_type == ca.ARM_SFT_LSR:
            assert 1 <= sh_val <= 32
            return (0 if sh_val == 32 else sh_val), 1
        if sh_type == ca.ARM_SFT_ASR:
            assert 1 <= sh_val <= 32
            return (0 if sh_val == 32 else sh_val), 2
        if sh_type == ca.ARM_SFT_ROR:
            assert 1 <= sh_val <= 31
            return sh_val, 3
        if sh_type == ca.ARM_SFT_RRX:
            return 0, 3
        raise ValueError(f"Unsupported shift type {sh_type} val {sh_val}")

    def _emit_dp_imm_with_fallback(
        self,
        cond: int,
        base_mn: str,
        s: int,
        rd: int,
        rn: int,
        val: int,
        emit_word: Any,
        emit_pool_ldr: Any,
    ):
        op = DP_OPCODES[base_mn]
        v = val & 0xFFFFFFFF
        imm12 = encode_arm_imm(v)
        if imm12 is not None:
            emit_word(enc_dp_imm(cond, op, s, rn, rd, imm12))
            return

        # Algebraic flips when exact single ARM immediate exists for negated/inverted value
        if base_mn in ("mov", "mvn"):
            inv12 = encode_arm_imm(~v & 0xFFFFFFFF)
            if inv12 is not None:
                flip_op = DP_OPCODES["mvn" if base_mn == "mov" else "mov"]
                emit_word(enc_dp_imm(cond, flip_op, s, 0, rd, inv12))
                return
        elif base_mn in ("add", "sub") and s == 0:
            neg = (-v) & 0xFFFFFFFF
            neg12 = encode_arm_imm(neg)
            if neg12 is not None:
                flip_op = DP_OPCODES["sub" if base_mn == "add" else "add"]
                emit_word(enc_dp_imm(cond, flip_op, 0, rn, rd, neg12))
                return

        # Multi-chunk add/sub when S == 0 (no temp register needed, preserves flags)
        if base_mn in ("add", "sub") and s == 0 and v != 0:
            chunks = split_arm_imm(v)
            cur_rn = rn
            for ch in chunks:
                c12 = encode_arm_imm(ch)
                assert c12 is not None
                emit_word(enc_dp_imm(cond, op, 0, cur_rn, rd, c12))
                cur_rn = rd
            return

        # 2-chunk mov + orr when S == 0 and <=2 chunks
        if base_mn == "mov" and s == 0:
            chunks = split_arm_imm(v)
            if len(chunks) <= 2:
                emit_word(enc_dp_imm(cond, DP_OPCODES["mov"], 0, 0, rd, encode_arm_imm(chunks[0])))
                if len(chunks) == 2:
                    emit_word(enc_dp_imm(cond, DP_OPCODES["orr"], 0, rd, rd, encode_arm_imm(chunks[1])))
                return

        # Literal pool fallback
        if base_mn == "mov":
            emit_pool_ldr(4, v, lambda d, c=cond, r=rd: enc_ldr_lit(c, r, d))
            if s:
                emit_word(enc_dp_reg(cond, DP_OPCODES["tst"], 1, rd, 0, 0, 0, rd))
            return
        if base_mn == "mvn":
            emit_pool_ldr(4, (~v) & 0xFFFFFFFF, lambda d, c=cond, r=rd: enc_ldr_lit(c, r, d))
            if s:
                emit_word(enc_dp_reg(cond, DP_OPCODES["tst"], 1, rd, 0, 0, 0, rd))
            return

        if base_mn not in TEST_OPS and rd != rn and rd not in (13, 15):
            # Safe to load constant directly into rd first
            emit_pool_ldr(4, v, lambda d, c=cond, r=rd: enc_ldr_lit(c, r, d))
            emit_word(enc_dp_reg(cond, op, s, rn, rd, 0, 0, rd))
            return

        # Stack-spill scratch register around pool load + operation
        assert rn != 13 and rd != 13, f"Unhandled SP large-imm {base_mn} {v:#x}"
        r_tmp = pick_scratch({rd, rn, 13, 15})
        emit_word((cond << 28) | 0x052D0004 | (r_tmp << 12))  # str<cc> rTmp, [sp, #-4]!
        emit_pool_ldr(4, v, lambda d, c=cond, r=r_tmp: enc_ldr_lit(c, r, d))
        emit_word(enc_dp_reg(cond, op, s, rn, 0 if base_mn in TEST_OPS else rd, 0, 0, r_tmp))
        emit_word((cond << 28) | 0x049D0004 | (r_tmp << 12))  # ldr<cc> rTmp, [sp], #4

    def _translate_one_stream(self, write_bytes: bool, prev_trans_va: dict[int, int] | None):
        """Translate all CFG instructions into ARMv6 words.

        Pass 1 (write_bytes=False): computes exact orig_va -> trans_va layout with local pools.
        Pass 2 (write_bytes=True): emits final 32-bit ARM words using prev_trans_va targets.
        """
        trans_va: dict[int, int] = {}
        out_words: list[int] = []
        pool_byte_offsets: set[int] = set()
        jt_byte_offsets: set[int] = set()

        text2_base = self.text2_vm
        # Pending local literal entries: list of (ref_word_idx, ref_va, size_bytes, data_bytes_or_fn, patch_fn)
        pending_pools: list[tuple[int, int, int, Any, Any]] = []
        earliest_vldr_va: int | None = None
        earliest_ldr_va: int | None = None

        def cur_va() -> int:
            return text2_base + len(out_words) * 4

        def resolve_code_target(orig_va: int) -> int:
            if self.is_stub(orig_va):
                return orig_va  # symbol stubs are ARM code and stay where they are
            if not write_bytes:
                return text2_base
            assert orig_va in prev_trans_va, f"Missing target translation for 0x{orig_va:x}"
            return prev_trans_va[orig_va]

        def flush_pools(need_branch: bool):
            nonlocal pending_pools, earliest_vldr_va, earliest_ldr_va
            if not pending_pools:
                return
            total_pool_bytes = sum(p[2] for p in pending_pools)
            assert total_pool_bytes % 4 == 0
            if need_branch:
                br_idx = len(out_words)
                br_va = cur_va()
                out_words.append(0)
                if write_bytes:
                    out_words[br_idx] = enc_branch(14, False, br_va, br_va + 4 + total_pool_bytes)

            for ref_idx, ref_va, sz, data_fn, patch_fn in pending_pools:
                p_va = cur_va()
                if write_bytes:
                    raw_pool = data_fn() if callable(data_fn) else data_fn
                    assert len(raw_pool) == sz
                    for w_off in range(0, sz, 4):
                        pool_byte_offsets.add(len(out_words) * 4)
                        out_words.append(struct.unpack_from("<I", raw_pool, w_off)[0])
                    out_words[ref_idx] = patch_fn(p_va - (ref_va + 8))
                else:
                    for _ in range(sz // 4):
                        pool_byte_offsets.add(len(out_words) * 4)
                        out_words.append(0)

            pending_pools.clear()
            earliest_vldr_va = None
            earliest_ldr_va = None

        def emit_or_queue_pool(sz: int, val_or_fn: Any, patch_fn: Any, is_vldr: bool = False):
            nonlocal earliest_vldr_va, earliest_ldr_va
            ref_idx = len(out_words)
            ref_va = cur_va()
            out_words.append(0)
            if callable(val_or_fn):
                data_arg = val_or_fn
            elif sz == 4:
                data_arg = struct.pack("<I", val_or_fn & 0xFFFFFFFF)
            else:
                data_arg = struct.pack("<Q", val_or_fn & 0xFFFFFFFFFFFFFFFF)
            pending_pools.append((ref_idx, ref_va, sz, data_arg, patch_fn))
            if is_vldr:
                if earliest_vldr_va is None:
                    earliest_vldr_va = ref_va
            else:
                if earliest_ldr_va is None:
                    earliest_ldr_va = ref_va

        svas = sorted(self.visited.keys())
        it_conds: list[int] = []

        for va in svas:
            if va in self.movpc_skip:
                # Mapped onto the movpc head instruction
                continue

            # Flush pool conservatively before offset limits can overflow
            if pending_pools:
                projected_pool_bytes = sum(p[2] for p in pending_pools) + 32
                if earliest_vldr_va is not None and (cur_va() + projected_pool_bytes - earliest_vldr_va) > 760:
                    flush_pools(need_branch=True)
                elif earliest_ldr_va is not None and (cur_va() + projected_pool_bytes - earliest_ldr_va) > 3000:
                    flush_pools(need_branch=True)

            ins = self.visited[va]
            mn = ins.mnemonic
            op = ins.op_str

            # Record mapping for this original VA
            trans_va[va] = cur_va()
            if va in self.dsave:
                out_words.append(0xED2D0B02 | (self.dsave[va][0] << 12))  # vpush {dK}
            dsv = next((v for f, v in self.dsave.items() if v[1] <= va < v[2]), None)

            if mn.startswith("it"):
                hw = self.read_u16(va)
                firstcond = (hw >> 4) & 0xF
                it_conds = [firstcond if c == "t" else (firstcond ^ 1) for c in mn[1:]]
                continue

            in_it = bool(it_conds)
            forced_cond = it_conds.pop(0) if in_it else None

            # Check fused mov-pc jump table (addw/adr + add.w + mov pc)
            if va in self.movpc_tables:
                mov_va, _orig_base, cnt, tgts = self.movpc_tables[va]
                addw_ins = ins
                addsh_ins = self.visited[va + ins.size]
                trans_va[addsh_ins.address] = cur_va()
                trans_va[mov_va] = cur_va()
                r_base = parse_reg(addw_ins, addw_ins.operands[0].reg)
                r_idx = parse_reg(addsh_ins, addsh_ins.operands[2].reg)
                assert r_base != r_idx
                # 1. add rBase, pc, #4 (pc reads +8, table starts at +12)
                out_words.append(enc_dp_imm(14, DP_OPCODES["add"], 0, 15, r_base, encode_arm_imm(4)))
                # 2. add rBase, rBase, rIdx, lsl #2
                out_words.append(enc_dp_reg(14, DP_OPCODES["add"], 0, r_base, r_base, 2, 0, r_idx))
                # 3. mov pc, rBase
                out_words.append(enc_dp_reg(14, DP_OPCODES["mov"], 0, 0, 15, 0, 0, r_base))
                for t in tgts:
                    w_va = cur_va()
                    jt_byte_offsets.add(len(out_words) * 4)
                    out_words.append(enc_branch(14, False, w_va, resolve_code_target(t)) if write_bytes else 0)
                flush_pools(need_branch=False)
                continue

            base_mn, cond = split_base_cond(mn, forced_cond)
            is_uncond_barrier = False

            # --- S bit rules (CRITICAL inside IT blocks) ---
            if base_mn in TEST_OPS:
                s_bit = 1
            elif in_it and ins.size == 2:
                s_bit = 0
            else:
                s_bit = 1 if base_mn in FLAG_OPS else 0

            # Normalize shift/S alias to canonical base op
            canon_mn = base_mn
            if canon_mn.endswith("s") and canon_mn not in ("mls", "bics", "vmrs") and canon_mn[:-1] in DP_OPCODES:
                canon_mn = canon_mn[:-1]
            elif canon_mn == "bics":
                canon_mn = "bic"
            elif canon_mn == "vmrs":
                pass

            # 1. NOP
            if base_mn == "nop":
                out_words.append((cond << 28) | 0x01A00000)

            # 2. PC-relative ADD rD, pc (PIC or spilled)
            elif va in self.pic_add_to_ldr:
                r_dst = parse_reg(ins, ins.operands[0].reg)
                out_words.append(enc_dp_reg(cond, DP_OPCODES["add"], 0, r_dst, r_dst, 0, 0, 15))

            elif va in self.spilled_add_pc:
                r_dst = parse_reg(ins, ins.operands[0].reg)
                # Original "add rD, pc" adds (va + 4) to a delta built elsewhere (movw/movt, a
                # spilled literal...). Stay position independent: add the ARM pc (here + 8), then
                # correct by the fixed distance between the two (both segments slide together).
                here = cur_va()
                out_words.append(enc_dp_reg(cond, DP_OPCODES["add"], 0, r_dst, r_dst, 0, 0, 15))
                corr = ((va + 4) - (here + 8)) & 0xFFFFFFFF
                if corr:
                    self._emit_dp_imm_with_fallback(cond, "add", 0, r_dst, r_dst, corr, out_words.append, emit_or_queue_pool)

            # 3. Branches / Calls / Returns / TBB / TBH / CBZ / CBNZ
            elif base_mn == "b":
                tgt = ins.operands[0].imm
                w_va = cur_va()
                out_words.append(enc_branch(cond, False, w_va, resolve_code_target(tgt)) if write_bytes else 0)
                if cond == 14 and not in_it:
                    is_uncond_barrier = True

            elif base_mn in ("bl", "blx") and ins.operands[0].type == ca.ARM_OP_IMM:
                tgt = ins.operands[0].imm
                w_va = cur_va()
                if self.is_stub(tgt):
                    # Target __symbolstub1 is ALREADY ARM: must call with ARM `bl`!
                    out_words.append(enc_branch(cond, True, w_va, tgt) if write_bytes else 0)
                    if tgt in self.noreturn_stubs and not in_it:
                        is_uncond_barrier = True
                else:
                    out_words.append(enc_branch(cond, True, w_va, resolve_code_target(tgt)) if write_bytes else 0)

            elif base_mn == "blx" and ins.operands[0].type == ca.ARM_OP_REG:
                rm = parse_reg(ins, ins.operands[0].reg)
                out_words.append((cond << 28) | 0x012FFF30 | rm)

            elif base_mn == "bx":
                rm = parse_reg(ins, ins.operands[0].reg)
                if dsv is not None and rm == 14:
                    out_words.append((cond << 28) | 0x0CBD0B02 | (dsv[0] << 12))  # vpop {dK}
                out_words.append((cond << 28) | 0x012FFF10 | rm)
                if cond == 14 and not in_it:
                    is_uncond_barrier = True

            elif base_mn in ("cbz", "cbnz"):
                rn = parse_reg(ins, ins.operands[0].reg)
                tgt = ins.operands[1].imm
                assert not in_it
                if va not in self.cbz_flags_live:
                    # Flags are dead after this point: cmp + beq/bne is exact.
                    out_words.append(enc_dp_imm(14, DP_OPCODES["cmp"], 1, rn, 0, 0))
                    b_va = cur_va()
                    b_cond = 0 if base_mn == "cbz" else 1
                    out_words.append(enc_branch(b_cond, False, b_va, resolve_code_target(tgt)) if write_bytes else 0)
                else:
                    # CB{N}Z leaves the flags alone and something downstream reads them: test without
                    # flags. ip = (clz(rn) >> 5) is 1 when rn == 0; jump through a 2-way table.
                    zero_first = base_mn == "cbz"
                    out_words.append(0xE52DC004)                                  # str ip, [sp, #-4]!
                    out_words.append(0xE16FCF10 | rn)                              # clz ip, rn
                    out_words.append(0xE1A0C2AC)                                   # mov ip, ip, lsr #5
                    out_words.append(0xE08FF18C)                                   # add pc, pc, ip, lsl #3
                    out_words.append(ARM_NOP)
                    out_words.append(0xE49DC004)                                   # ip == 0 (rn != 0): ldr ip, [sp], #4
                    b1 = cur_va()
                    t_nonzero = resolve_code_target(tgt) if not zero_first else b1 + 12
                    out_words.append(enc_branch(14, False, b1, t_nonzero) if write_bytes else 0)
                    out_words.append(0xE49DC004)                                   # ip == 1 (rn == 0): ldr ip, [sp], #4
                    b2 = cur_va()
                    t_zero = resolve_code_target(tgt) if zero_first else b2 + 4
                    out_words.append(enc_branch(14, False, b2, t_zero) if write_bytes else 0)

            elif base_mn in ("tbb", "tbh"):
                _, _tbase, cnt, tgts = self.tbb_tables[va]
                r_idx = parse_reg(ins, ins.operands[0].mem.index)
                out_words.append((14 << 28) | 0x008FF100 | r_idx)  # add pc, pc, rIdx, lsl #2
                out_words.append(ARM_NOP)
                for t in tgts:
                    w_va = cur_va()
                    jt_byte_offsets.add(len(out_words) * 4)
                    out_words.append(enc_branch(14, False, w_va, resolve_code_target(t)) if write_bytes else 0)
                is_uncond_barrier = True

            # 4. MOVW
            elif base_mn == "movw":
                rd = parse_reg(ins, ins.operands[0].reg)
                imm16 = ins.operands[1].imm & 0xFFFF
                self._emit_dp_imm_with_fallback(cond, "mov", 0, rd, 0, imm16, out_words.append, emit_or_queue_pool)

            # 4b. MOVT rd, #imm16: rd = (rd & 0xffff) | imm16 << 16 (ARMv6: two bic + up to two orr)
            elif base_mn == "movt":
                rd = parse_reg(ins, ins.operands[0].reg)
                hi = ins.operands[1].imm & 0xFFFF
                out_words.append(enc_dp_imm(cond, DP_OPCODES["bic"], 0, rd, rd, encode_arm_imm(0xFF000000)))
                out_words.append(enc_dp_imm(cond, DP_OPCODES["bic"], 0, rd, rd, encode_arm_imm(0x00FF0000)))
                if hi & 0xFF00:
                    out_words.append(enc_dp_imm(cond, DP_OPCODES["orr"], 0, rd, rd, encode_arm_imm((hi & 0xFF00) << 16)))
                if hi & 0x00FF:
                    out_words.append(enc_dp_imm(cond, DP_OPCODES["orr"], 0, rd, rd, encode_arm_imm((hi & 0x00FF) << 16)))

            # 5. Shift instructions (lsl/lsls, lsr/lsrs, asr/asrs, ror/rors)
            elif base_mn in ("lsl", "lsls", "lsr", "lsrs", "asr", "asrs", "ror", "rors"):
                sh_map = {"lsl": 0, "lsls": 0, "lsr": 1, "lsrs": 1, "asr": 2, "asrs": 2, "ror": 3, "rors": 3}
                sh_t = sh_map[base_mn]
                rd = parse_reg(ins, ins.operands[0].reg)
                if len(ins.operands) == 2:
                    rm = rd
                    sh_op = ins.operands[1]
                else:
                    rm = parse_reg(ins, ins.operands[1].reg)
                    sh_op = ins.operands[2]
                if sh_op.type == ca.ARM_OP_IMM:
                    imm = sh_op.imm
                    if sh_t == 0:
                        assert 0 <= imm <= 31
                        s_imm = imm
                    elif sh_t in (1, 2):
                        assert 1 <= imm <= 32
                        s_imm = 0 if imm == 32 else imm
                    else:
                        assert 1 <= imm <= 31
                        s_imm = imm
                    out_words.append(enc_dp_reg(cond, DP_OPCODES["mov"], s_bit, 0, rd, s_imm, sh_t, rm))
                else:
                    rs = parse_reg(ins, sh_op.reg)
                    out_words.append(enc_dp_reg_shift_reg(cond, DP_OPCODES["mov"], s_bit, 0, rd, rs, sh_t, rm))

            # 6. ADR (not mov-pc jump table) -> PC-relative add. Capstone prints ADR's 32-bit
            # encodings (T3 add, T2 subtract) as "addw/subw rd, pc, #imm" (3.1.3 ZoomTouch has one).
            elif base_mn == "adr" or (base_mn in ("addw", "subw") and len(ins.operands) == 3
                                      and ins.operands[1].type == ca.ARM_OP_REG
                                      and ins.operands[1].reg == ca.ARM_REG_PC):
                rd = parse_reg(ins, ins.operands[0].reg)
                off = ins.operands[-1].imm
                tgt = ((va + 4) & ~3) + (-off if base_mn == "subw" else off)
                if tgt in self.visited and tgt not in self.func_entries:
                    tgt = resolve_code_target(tgt)
                # Position independent: rd = pc(ARM, here + 8) + (tgt - (here + 8))
                here = cur_va()
                out_words.append(enc_dp_reg(cond, DP_OPCODES["mov"], 0, 0, rd, 0, 0, 15))
                corr = (tgt - (here + 8)) & 0xFFFFFFFF
                if corr:
                    self._emit_dp_imm_with_fallback(cond, "add", 0, rd, rd, corr, out_words.append, emit_or_queue_pool)

            # 7. Data processing (addw/add/sub/rsb/adc/and/orr/bic/eor/mov/mvn/cmp/cmn/tst/teq)
            elif canon_mn in DP_OPCODES or base_mn == "addw":
                c_mn = "add" if base_mn == "addw" else canon_mn
                d_op = DP_OPCODES[c_mn]
                if c_mn in TEST_OPS:
                    rd = 0
                    rn = parse_reg(ins, ins.operands[0].reg)
                    op2 = ins.operands[1]
                elif c_mn in ("mov", "mvn"):
                    rn = 0
                    rd = parse_reg(ins, ins.operands[0].reg)
                    op2 = ins.operands[1]
                else:
                    rd = parse_reg(ins, ins.operands[0].reg)
                    if len(ins.operands) == 2:
                        rn = rd
                        op2 = ins.operands[1]
                    else:
                        rn = parse_reg(ins, ins.operands[1].reg)
                        op2 = ins.operands[2]

                assert rn != 15, f"Unexpected raw PC in DP op @ 0x{va:x}: {mn} {op}"
                if op2.type == ca.ARM_OP_IMM:
                    self._emit_dp_imm_with_fallback(cond, c_mn, s_bit, rd, rn, op2.imm, out_words.append, emit_or_queue_pool)
                else:
                    rm = parse_reg(ins, op2.reg)
                    assert rm != 15, f"Unexpected Rm=pc @ 0x{va:x}: {mn} {op}"
                    s_imm, sh_t = self._build_shift_imm_args(op2.shift.type, op2.shift.value)
                    out_words.append(enc_dp_reg(cond, d_op, s_bit, rn, rd, s_imm, sh_t, rm))

            # 8. Multiply & ARMv6 sign/zero extend & byte swap
            elif base_mn == "mul":
                rd = parse_reg(ins, ins.operands[0].reg)
                if len(ins.operands) == 2:
                    rm, rs = rd, parse_reg(ins, ins.operands[1].reg)
                else:
                    rm, rs = parse_reg(ins, ins.operands[1].reg), parse_reg(ins, ins.operands[2].reg)
                out_words.append((cond << 28) | (rd << 16) | (rs << 8) | 0x90 | rm)

            elif base_mn == "mla":
                rd = parse_reg(ins, ins.operands[0].reg)
                rm = parse_reg(ins, ins.operands[1].reg)
                rs = parse_reg(ins, ins.operands[2].reg)
                ra = parse_reg(ins, ins.operands[3].reg)
                out_words.append((cond << 28) | (0x2 << 20) | (rd << 16) | (ra << 12) | (rs << 8) | 0x90 | rm)

            elif base_mn == "mls":
                rd = parse_reg(ins, ins.operands[0].reg)
                rn = parse_reg(ins, ins.operands[1].reg)
                rm = parse_reg(ins, ins.operands[2].reg)
                ra = parse_reg(ins, ins.operands[3].reg)
                if rd != ra:
                    out_words.append((cond << 28) | (rd << 16) | (rm << 8) | 0x90 | rn)
                    out_words.append(enc_dp_reg(cond, DP_OPCODES["sub"], 0, ra, rd, 0, 0, rd))
                else:
                    r_tmp = pick_scratch({rd, rn, rm, ra, 13, 15})
                    out_words.append((cond << 28) | 0x052D0004 | (r_tmp << 12))
                    out_words.append((cond << 28) | (r_tmp << 16) | (rm << 8) | 0x90 | rn)
                    out_words.append(enc_dp_reg(cond, DP_OPCODES["sub"], 0, ra, rd, 0, 0, r_tmp))
                    out_words.append((cond << 28) | 0x049D0004 | (r_tmp << 12))

            elif base_mn in ("umull", "smull"):
                rdlo = parse_reg(ins, ins.operands[0].reg)
                rdhi = parse_reg(ins, ins.operands[1].reg)
                rm = parse_reg(ins, ins.operands[2].reg)
                rs = parse_reg(ins, ins.operands[3].reg)
                opc = 0x8 if base_mn == "umull" else 0xC
                out_words.append((cond << 28) | (opc << 20) | (rdhi << 16) | (rdlo << 12) | (rs << 8) | 0x90 | rm)

            elif base_mn in ("smulbb", "smultb", "smulbt", "smultt"):
                rd = parse_reg(ins, ins.operands[0].reg)
                rm = parse_reg(ins, ins.operands[1].reg)
                rs = parse_reg(ins, ins.operands[2].reg)
                xy = {"smulbb": 0x8, "smultb": 0xA, "smulbt": 0xC, "smultt": 0xE}[base_mn]
                out_words.append((cond << 28) | 0x01600000 | (rd << 16) | (rs << 8) | (xy << 4) | rm)

            elif base_mn in ("sxth", "uxth", "sxtb", "uxtb", "sxtah", "uxtah", "sxtab", "uxtab"):
                rd = parse_reg(ins, ins.operands[0].reg)
                if len(ins.operands) == 2:
                    rn = 15
                    op_rm = ins.operands[1]
                else:
                    rn = parse_reg(ins, ins.operands[1].reg)
                    op_rm = ins.operands[2]
                rm = parse_reg(ins, op_rm.reg)
                rot_enc = 0
                if op_rm.shift.type == ca.ARM_SFT_ROR:
                    rot_enc = (op_rm.shift.value // 8) & 3
                base_hex = {
                    "sxth": 0x06B00070,
                    "sxtah": 0x06B00070,
                    "uxth": 0x06F00070,
                    "uxtah": 0x06F00070,
                    "sxtb": 0x06A00070,
                    "sxtab": 0x06A00070,
                    "uxtb": 0x06E00070,
                    "uxtab": 0x06E00070,
                }[base_mn]
                out_words.append((cond << 28) | base_hex | (rn << 16) | (rd << 12) | (rot_enc << 10) | rm)

            elif base_mn in ("rev", "rev16", "revsh"):
                rd = parse_reg(ins, ins.operands[0].reg)
                rm = parse_reg(ins, ins.operands[1].reg)
                b_hex = {"rev": 0x06BF0F30, "rev16": 0x06BF0FB0, "revsh": 0x06FF0FB0}[base_mn]
                out_words.append((cond << 28) | b_hex | (rd << 12) | rm)

            # 9. Block load/store (push, pop, ldm, stm, ldmdb, stmdb)
            elif base_mn in ("push", "pop", "ldm", "stm", "ldmdb", "stmdb"):
                if base_mn in ("push", "pop"):
                    rn = 13
                    l_bit = 1 if base_mn == "pop" else 0
                    p_bit = 1 if base_mn == "push" else 0
                    u_bit = 0 if base_mn == "push" else 1
                    w_bit = 1
                    reg_ops = ins.operands
                else:
                    rn = parse_reg(ins, ins.operands[0].reg)
                    l_bit = 1 if base_mn.startswith("ldm") else 0
                    p_bit = 1 if base_mn.endswith("db") else 0
                    u_bit = 0 if base_mn.endswith("db") else 1
                    w_bit = 1 if ins.writeback else 0
                    reg_ops = ins.operands[1:]
                mask = 0
                for ro in reg_ops:
                    mask |= 1 << parse_reg(ins, ro.reg)
                if dsv is not None and l_bit and (mask & (1 << 15)):
                    # pop {.., pc} -> pop {.., lr}; vpop {dK}; bx lr
                    mask_lr = (mask & ~(1 << 15)) | (1 << 14)
                    out_words.append((cond << 28) | (0x4 << 25) | (p_bit << 24) | (u_bit << 23) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | mask_lr)
                    out_words.append((cond << 28) | 0x0CBD0B02 | (dsv[0] << 12))
                    out_words.append((cond << 28) | 0x012FFF1E)
                    if cond == 14 and not in_it:
                        is_uncond_barrier = True
                elif True:
                    out_words.append((cond << 28) | (0x4 << 25) | (p_bit << 24) | (u_bit << 23) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | mask)
                    if l_bit and (mask & (1 << 15)) and cond == 14 and not in_it:
                        is_uncond_barrier = True

            # 10. Single word / byte / halfword / signed-byte load/store
            elif base_mn in ("ldr", "str", "ldrb", "strb", "ldrh", "strh", "ldrsh", "ldrsb"):
                rt = parse_reg(ins, ins.operands[0].reg)
                mem_op = ins.operands[1]
                assert mem_op.type == ca.ARM_OP_MEM
                mem = mem_op.mem
                rn = parse_reg(ins, mem.base)

                # PC-relative literal / PIC load
                if rn == 15:
                    assert base_mn in ("ldr",) and not ins.writeback and len(ins.operands) == 2
                    orig_lit_va = ((va + 4) & ~3) + mem.disp
                    if va in self.pic_ldr_to_add:
                        add_va = self.pic_ldr_to_add[va]
                        raw_off = self.read_i32(orig_lit_va)
                        orig_tgt = (add_va + 4 + raw_off) & 0xFFFFFFFF
                        is_thumb_code_tgt = bool((orig_tgt & 1) and ((orig_tgt & ~1) in self.visited)
                                                 and ((orig_tgt & ~1) not in self.func_entries))

                        def make_pic_delta(o_tgt=orig_tgt, a_va=add_va, is_code=is_thumb_code_tgt):
                            final_tgt = resolve_code_target(o_tgt & ~1) if is_code else o_tgt
                            arm_add_pc_val = resolve_code_target(a_va) + 8
                            delta = (final_tgt - arm_add_pc_val) & 0xFFFFFFFF
                            return struct.pack("<I", delta)

                        w_idx = len(out_words)
                        out_words.append(0)
                        pending_pools.append((w_idx, text2_base + w_idx * 4, 4, make_pic_delta, lambda d, c=cond, r=rt: enc_ldr_lit(c, r, d)))
                        if earliest_ldr_va is None:
                            earliest_ldr_va = text2_base + w_idx * 4
                    else:
                        orig_val = self.read_u32(orig_lit_va)
                        # Absolute literals are copied unchanged: a function pointer keeps pointing
                        # at the original entry (its trampoline); anything else may just be a number
                        # that happens to look like a code address (seen in vot: 0x1695d).
                        is_fn_ptr = False

                        def make_lit_word(o_val=orig_val, is_fn=is_fn_ptr):
                            v = resolve_code_target(o_val & ~1) if is_fn else o_val
                            return struct.pack("<I", v)

                        w_idx = len(out_words)
                        out_words.append(0)
                        pending_pools.append((w_idx, text2_base + w_idx * 4, 4, make_lit_word, lambda d, c=cond, r=rt: enc_ldr_lit(c, r, d)))
                        if earliest_ldr_va is None:
                            earliest_ldr_va = text2_base + w_idx * 4
                    continue

                is_byte_word = base_mn in ("ldr", "str", "ldrb", "strb")
                l_bit = 1 if base_mn.startswith("ldr") else 0
                if is_byte_word:
                    b_bit = 1 if base_mn.endswith("b") else 0
                    if len(ins.operands) == 3:
                        # Post-indexed: P=0, W=0
                        p_bit, w_bit = 0, 0
                        post_op = ins.operands[2]
                        if post_op.type == ca.ARM_OP_IMM:
                            u_bit = 1 if post_op.imm >= 0 else 0
                            off = abs(post_op.imm)
                            assert off < 4096
                            out_words.append((cond << 28) | (1 << 26) | (p_bit << 24) | (u_bit << 23) | (b_bit << 22) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | (rt << 12) | off)
                        else:
                            rm = parse_reg(ins, post_op.reg)
                            u_bit = 0 if post_op.subtracted else 1
                            s_imm, sh_t = self._build_shift_imm_args(post_op.shift.type, post_op.shift.value)
                            out_words.append((cond << 28) | (1 << 26) | (1 << 25) | (p_bit << 24) | (u_bit << 23) | (b_bit << 22) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | (rt << 12) | (s_imm << 7) | (sh_t << 5) | rm)
                    else:
                        p_bit = 1
                        w_bit = 1 if ins.writeback else 0
                        if mem.index != 0:
                            rm = parse_reg(ins, mem.index)
                            u_bit = 0 if mem_op.subtracted else 1
                            sh_t = mem_op.shift.type
                            sh_v = mem_op.shift.value
                            if sh_t == 0 and mem.lshift != 0:
                                sh_t = ca.ARM_SFT_LSL
                                sh_v = mem.lshift
                            s_imm, arm_sht = self._build_shift_imm_args(sh_t, sh_v)
                            out_words.append((cond << 28) | (1 << 26) | (1 << 25) | (p_bit << 24) | (u_bit << 23) | (b_bit << 22) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | (rt << 12) | (s_imm << 7) | (arm_sht << 5) | rm)
                        else:
                            u_bit = 1 if mem.disp >= 0 else 0
                            off = abs(mem.disp)
                            assert off < 4096
                            out_words.append((cond << 28) | (1 << 26) | (p_bit << 24) | (u_bit << 23) | (b_bit << 22) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | (rt << 12) | off)
                    if l_bit and rt == 15 and cond == 14 and not in_it:
                        is_uncond_barrier = True
                else:
                    # Halfword / signed-byte (ldrh, strh, ldrsh, ldrsb)
                    s_hw = 1 if base_mn in ("ldrsh", "ldrsb") else 0
                    h_hw = 0 if base_mn == "ldrsb" else 1
                    sh_bits = (s_hw << 6) | (h_hw << 5) | 0x90

                    def enc_misc_imm(p_b: int, u_b: int, w_b: int, base_r: int, off8: int) -> int:
                        assert 0 <= off8 <= 255
                        return (cond << 28) | (p_b << 24) | (u_b << 23) | (1 << 22) | (w_b << 21) | (l_bit << 20) | (base_r << 16) | (rt << 12) | ((off8 >> 4) << 8) | sh_bits | (off8 & 0xF)

                    def enc_misc_reg(p_b: int, u_b: int, w_b: int, base_r: int, idx_r: int) -> int:
                        return (cond << 28) | (p_b << 24) | (u_b << 23) | (w_b << 21) | (l_bit << 20) | (base_r << 16) | (rt << 12) | sh_bits | idx_r

                    if len(ins.operands) == 3:
                        p_bit, w_bit = 0, 0
                        post_op = ins.operands[2]
                        if post_op.type == ca.ARM_OP_IMM:
                            u_bit = 1 if post_op.imm >= 0 else 0
                            out_words.append(enc_misc_imm(p_bit, u_bit, w_bit, rn, abs(post_op.imm)))
                        else:
                            assert post_op.shift.type == 0
                            rm = parse_reg(ins, post_op.reg)
                            u_bit = 0 if post_op.subtracted else 1
                            out_words.append(enc_misc_reg(p_bit, u_bit, w_bit, rn, rm))
                    else:
                        p_bit = 1
                        w_bit = 1 if ins.writeback else 0
                        sh_t = mem_op.shift.type
                        sh_v = mem_op.shift.value
                        if sh_t == 0 and mem.lshift != 0:
                            sh_t = ca.ARM_SFT_LSL
                            sh_v = mem.lshift
                        if mem.index != 0:
                            rm = parse_reg(ins, mem.index)
                            if sh_t == 0 and mem.disp == 0:
                                u_bit = 0 if mem_op.subtracted else 1
                                out_words.append(enc_misc_reg(p_bit, u_bit, w_bit, rn, rm))
                            else:
                                assert not ins.writeback and not mem_op.subtracted and mem.disp == 0
                                s_imm, arm_sht = self._build_shift_imm_args(sh_t, sh_v)
                                if l_bit:
                                    out_words.append(enc_dp_reg(cond, DP_OPCODES["add"], 0, rn, rt, s_imm, arm_sht, rm))
                                    out_words.append(enc_misc_imm(1, 1, 0, rt, 0))
                                else:
                                    r_tmp = pick_scratch({rt, rn, rm, 13, 15})
                                    out_words.append((cond << 28) | 0x052D0004 | (r_tmp << 12))
                                    out_words.append(enc_dp_reg(cond, DP_OPCODES["add"], 0, rn, r_tmp, s_imm, arm_sht, rm))
                                    if rn == 13:
                                        out_words.append(enc_dp_imm(cond, DP_OPCODES["add"], 0, r_tmp, r_tmp, encode_arm_imm(4)))
                                    out_words.append(enc_misc_imm(1, 1, 0, r_tmp, 0))
                                    out_words.append((cond << 28) | 0x049D0004 | (r_tmp << 12))
                        elif abs(mem.disp) <= 255:
                            u_bit = 1 if mem.disp >= 0 else 0
                            out_words.append(enc_misc_imm(p_bit, u_bit, w_bit, rn, abs(mem.disp)))
                        else:
                            assert not ins.writeback and mem.disp > 255
                            disp = mem.disp
                            lo = disp & 0xFF
                            hi = disp - lo
                            if l_bit:
                                self._emit_dp_imm_with_fallback(cond, "add", 0, rt, rn, hi, out_words.append, emit_or_queue_pool)
                                out_words.append(enc_misc_imm(1, 1, 0, rt, lo))
                            else:
                                r_tmp = pick_scratch({rt, rn, 13, 15})
                                adj_disp = disp + (4 if rn == 13 else 0)
                                lo = adj_disp & 0xFF
                                hi = adj_disp - lo
                                out_words.append((cond << 28) | 0x052D0004 | (r_tmp << 12))
                                self._emit_dp_imm_with_fallback(cond, "add", 0, r_tmp, rn, hi, out_words.append, emit_or_queue_pool)
                                out_words.append(enc_misc_imm(1, 1, 0, r_tmp, lo))
                                out_words.append((cond << 28) | 0x049D0004 | (r_tmp << 12))

            # 11. VFP & lowered 2-lane NEON float32 d-register ops
            elif mn.startswith("v"):
                in_d16_fn = False
                dmap = self.dreg_remap.get(va, {})
                hw1, hw2 = struct.unpack_from("<HH", ins.bytes, 0)
                if mn in ("vmov.f32", "vmov.f64") and "#" in op:
                    kind, reg_n = self.vfp_reg(ins, ins.operands[0].reg, dmap)
                    fp_val = ins.operands[1].fp
                    if kind == "s":
                        raw_fp = struct.pack("<f", fp_val)
                        is_d = False
                    else:
                        raw_fp = struct.pack("<d", fp_val)
                        is_d = True
                    w_idx = len(out_words)
                    out_words.append(0)
                    pending_pools.append((w_idx, text2_base + w_idx * 4, len(raw_fp), raw_fp, lambda d, c=cond, idbl=is_d, rn=reg_n: enc_vldr_lit(c, idbl, rn, d)))
                    if earliest_vldr_va is None:
                        earliest_vldr_va = text2_base + w_idx * 4
                elif mn == "vldr" and "[pc" in op:
                    kind, reg_n = self.vfp_reg(ins, ins.operands[0].reg, dmap)
                    orig_lit_va = ((va + 4) & ~3) + ins.operands[1].mem.disp
                    is_d = kind == "d"
                    sz = 8 if is_d else 4
                    raw_fp = bytes(self.raw[self.va2fo(orig_lit_va) : self.va2fo(orig_lit_va) + sz])
                    w_idx = len(out_words)
                    out_words.append(0)
                    pending_pools.append((w_idx, text2_base + w_idx * 4, sz, raw_fp, lambda d, c=cond, idbl=is_d, rn=reg_n: enc_vldr_lit(c, idbl, rn, d)))
                    if earliest_vldr_va is None:
                        earliest_vldr_va = text2_base + w_idx * 4
                elif (hw1 & 0xEF00) == 0xEF00 and mn in ("vadd.f32", "vsub.f32", "vmul.f32"):
                    # Cortex-A8 NEON scalar/paired float32 on D0..D15 -> 2 VFPv2 scalar ops on S(2k), S(2k+1)
                    _, d_idx = parse_vfp_reg(ins, ins.operands[0].reg)
                    _, n_idx = parse_vfp_reg(ins, ins.operands[1].reg)
                    _, m_idx = parse_vfp_reg(ins, ins.operands[2].reg)
                    op_hex = {"vadd.f32": 0x0E300A00, "vsub.f32": 0x0E300A40, "vmul.f32": 0x0E200A00}[mn]
                    # NEON arithmetic always flushes denormals to zero and returns the default NaN;
                    # VFP does so only with FPSCR.FZ/DN set: set both around the two scalar ops.
                    c = cond << 28
                    out_words.append(c | 0x052DC004)  # str ip, [sp, #-4]!
                    out_words.append(c | 0x0EF1CA10)  # vmrs ip, fpscr
                    out_words.append(c | 0x052DC004)  # str ip, [sp, #-4]!
                    out_words.append(c | 0x038CC403)  # orr ip, ip, #0x03000000 (FZ | DN)
                    out_words.append(c | 0x0EE1CA10)  # vmsr fpscr, ip
                    for lane in (0, 1):
                        sd = 2 * d_idx + lane
                        sn = 2 * n_idx + lane
                        sm = 2 * m_idx + lane
                        w = (
                            (cond << 28)
                            | op_hex
                            | ((sd & 1) << 22)
                            | ((sn >> 1) << 16)
                            | ((sd >> 1) << 12)
                            | ((sn & 1) << 7)
                            | ((sm & 1) << 5)
                            | (sm >> 1)
                        )
                        out_words.append(w)
                    out_words.append(c | 0x049DC004)  # ldr ip, [sp], #4
                    out_words.append(c | 0x0EE1CA10)  # vmsr fpscr, ip (FPSCR restored)
                    out_words.append(c | 0x049DC004)  # ldr ip, [sp], #4
                else:
                    # Standard 32-bit VFPv2 encoding matches ARMv6 cleanly when condition bits [31:28] = cond
                    assert (hw1 & 0xF000) == 0xE000, f"Unexpected VFP encoding 0x{hw1:04x}{hw2:04x} ({mn} {op}) @ 0x{va:x}"
                    if dmap and re.search(r"\bd(1[6-9]|2[0-9]|3[01])\b", op):
                        hw1, hw2 = self.remap_high_d(ins, hw1, hw2, dmap)
                    else:
                        for o in ins.operands:
                            if o.type == ca.ARM_OP_REG:
                                rnm = ins.reg_name(o.reg)
                                if rnm[0] in ("d", "s") and rnm[1:].isdigit():
                                    parse_vfp_reg(ins, o.reg)
                    out_words.append((cond << 28) | ((hw1 & 0x0FFF) << 16) | hw2)

            else:
                raise NotImplementedError(f"Unhandled instruction @ 0x{va:x}: {mn} {op}")

            if is_uncond_barrier:
                flush_pools(need_branch=False)

        flush_pools(need_branch=False)
        return trans_va, out_words, pool_byte_offsets, jt_byte_offsets

    def translate(self) -> tuple[dict[int, int], bytearray, set[int], set[int]]:
        self.compute_dreg_remap()
        self.compute_cbz_flags()
        print("Pass 1: computing ARMv6 layout & local pools...")
        t1, _, _, _ = self._translate_one_stream(write_bytes=False, prev_trans_va=None)
        print("Pass 2: emitting patched ARMv6 instructions & pools...")
        t2, words, pool_offs, jt_offs = self._translate_one_stream(write_bytes=True, prev_trans_va=t1)
        assert t1 == t2, "Pass 1 vs Pass 2 layout drift!"
        code_buf = bytearray(len(words) * 4)
        for i, w in enumerate(words):
            struct.pack_into("<I", code_buf, i * 4, w)
        return t2, code_buf, pool_offs, jt_offs

    def self_verify_code(self, code_buf: bytearray, pool_offs: set[int], jt_offs: set[int]):
        """Verify every emitted ARMv6 instruction word with Capstone AND llvm-objdump."""
        text2_base = self.text2_vm
        bad = []
        for off in range(0, len(code_buf), 4):
            if off in pool_offs:
                continue
            word_bytes = bytes(code_buf[off : off + 4])
            ins = list(self.cs_arm.disasm(word_bytes, text2_base + off, count=1))
            if not ins:
                bad.append((hex(text2_base + off), word_bytes.hex(), "capstone_fail"))
                continue
            mn = ins[0].mnemonic
            if mn.startswith(("movw", "movt", "cb", "tbb", "tbh", "it")):
                bad.append((hex(text2_base + off), word_bytes.hex(), f"armv7:{mn} {ins[0].op_str}"))
        assert not bad, f"Capstone ARM verification failed ({len(bad)}): {bad[:10]}"
        print(f"Capstone ARMv6 verify: {len(code_buf)//4 - len(pool_offs)} code words OK, 0 faults")

    def vfp_reg(self, ins: Any, reg_id: int, dmap: dict[int, int]) -> tuple[str, int]:
        name = ins.reg_name(reg_id)
        if name.startswith("d") and name[1:].isdigit() and int(name[1:]) in dmap:
            return "d", dmap[int(name[1:])]
        return parse_vfp_reg(ins, reg_id)

    def remap_high_d(self, ins: Any, hw1: int, hw2: int, dmap: dict[int, int]) -> tuple[int, int]:
        """Rewrite d16-d31 operands of a double-precision VFP instruction to their low stand-ins.
        Field by operand role: 3 registers = Dd, Dn, Dm; 2 registers = Dd, Dm; vldr/vstr = Dd."""
        regs = [o for o in ins.operands if o.type == ca.ARM_OP_REG]
        names = [ins.reg_name(o.reg) for o in regs]
        assert all(n.startswith(("d", "s")) for n in names) and ins.mnemonic not in ("vpush", "vpop") \
            and not ins.mnemonic.startswith(("vldm", "vstm")), f"d16+ remap unsupported: {ins.mnemonic} {ins.op_str}"
        if ins.mnemonic in ("vldr", "vstr"):
            roles = ["d"]
        elif len(regs) == 3:
            roles = ["d", "n", "m"]
        elif len(regs) == 2:
            roles = ["d", "m"]
        else:
            raise AssertionError(f"d16+ remap unsupported: {ins.mnemonic} {ins.op_str}")
        for role, nm in zip(roles, names):
            if not (nm.startswith("d") and int(nm[1:]) >= 16):
                continue
            new = dmap[int(nm[1:])]
            assert new < 16
            if role == "d":
                hw1 &= ~0x0040
                hw2 = (hw2 & 0x0FFF) | (new << 12)
            elif role == "n":
                hw2 &= ~0x0080
                hw1 = (hw1 & ~0x000F) | new
            else:
                hw2 &= ~0x0020
                hw2 = (hw2 & ~0x000F) | new
        return hw1, hw2

    FLAG_READ_RE = re.compile(r"^(adc|sbc|rsc|rrx|mrs)")

    def flags_live_from(self, start_vas: list[int], budget: int = 400) -> bool:
        """Conservative: True if some path from start_vas reads NZCV before all four are rewritten.
        Calls and returns end a path (flags are not preserved across them by the ABI)."""
        work = [(v, 0) for v in start_vas]
        seen = set()
        steps = 0
        while work:
            va, it_left = work.pop()
            while True:
                if (va, it_left) in seen:
                    break
                seen.add((va, it_left))
                steps += 1
                if steps > budget:
                    return True
                ins = self.visited.get(va)
                if ins is None:
                    return True  # left the discovered code: assume live
                mn = ins.mnemonic
                base = strip_w(mn)
                if mn.startswith("it") or it_left:
                    return True  # IT reads the flags (and so does anything conditional in its block)
                if self.FLAG_READ_RE.match(base):
                    return True
                if base.startswith("b") and base not in ("b", "bl", "blx", "bx", "bic", "bics", "bfi", "bfc", "bkpt"):
                    return True  # conditional branch
                if base in ("bl", "blx"):
                    break  # call: flags dead
                if base == "bx" or (base.startswith(("pop", "ldm")) and "pc" in ins.op_str):
                    break  # return
                if base in ("cmp", "cmn") or (base in ("adds", "subs", "rsbs") and ins.size == 4) or \
                        (base in ("adds", "subs", "rsbs") and ins.size == 2):
                    break  # N, Z, C and V all written
                if base in ("tbb", "tbh") or (base.startswith(("ldr", "add", "mov")) and ins.operands and
                                               ins.operands[0].type == ca.ARM_OP_REG and parse_reg(ins, ins.operands[0].reg) == 15):
                    return True  # computed jump: give up
                if base in ("cbz", "cbnz"):
                    work.append((ins.operands[1].imm, 0))
                elif base == "b":
                    va = ins.operands[0].imm
                    continue
                va += ins.size
        return False

    def compute_cbz_flags(self):
        self.cbz_flags_live = set()
        for va, ins in self.visited.items():
            if ins.mnemonic in ("cbz", "cbnz"):
                if self.flags_live_from([va + ins.size, ins.operands[1].imm]):
                    self.cbz_flags_live.add(va)
        n = sum(1 for i in self.visited.values() if i.mnemonic in ("cbz", "cbnz"))
        print(f"  cbz/cbnz: {n}, flags live afterwards (flag-preserving sequence used): {len(self.cbz_flags_live)}")

    def compute_dreg_remap(self):
        """Per function that uses d16-d31 (VFPv3), pick unused caller-saved d0-d7 stand-ins.
        Safe under Apple's softfp ABI (d0-d7 carry no arguments; d16-d31 are caller-saved too, so the
        compiler never keeps them live across a call)."""
        import bisect
        self.dreg_remap: dict[int, dict[int, int]] = {}
        self.dreg_remap_funcs: dict[int, dict[int, int]] = {}
        self.dsave: dict[int, tuple[int, int, int]] = {}
        ents = sorted(self.func_entries)
        hi_re = re.compile(r"\bd(1[6-9]|2[0-9]|3[01])\b")
        funcs = {}
        for va, ins in self.visited.items():
            if ins.mnemonic.startswith("v") and hi_re.search(ins.op_str):
                f = ents[bisect.bisect_right(ents, va) - 1]
                funcs.setdefault(f, set())
        for f in funcs:
            i = ents.index(f)
            nxt = ents[i + 1] if i + 1 < len(ents) else self.text_end
            used, high = set(), set()
            body = [v for v in self.visited if f <= v < nxt]
            for v in body:
                for m in re.finditer(r"\b([sdq])([0-9]+)\b", self.visited[v].op_str):
                    k, n = m.group(1), int(m.group(2))
                    if k == "s":
                        used.add(n // 2)
                    elif k == "d":
                        (high if n >= 16 else used).add(n)
                    else:
                        used.update((2 * n, 2 * n + 1))
            free = [k for k in range(8) if k not in used]
            if len(free) < len(high):
                # Callee-saved d8-d15 stand-in: vpush at entry, vpop at every return. Only when the
                # function reads no stack arguments ([r7, #+n]) and returns only by pop {.., pc} / bx lr
                # (the 3.1.3 voiced fix, generalised).
                free_hi = [k for k in range(8, 16) if k not in used]
                assert len(free_hi) >= 1 and len(high) == 1, f"no free d register for {sorted(high)} in 0x{f:x}"
                for v in body:
                    ins = self.visited[v]
                    assert not re.search(r"\[r7, #[0-9]", ins.op_str), f"stack args in 0x{f:x}, cannot save d{free_hi[0]}"
                    mn = strip_w(ins.mnemonic)
                    if mn == "b" and ins.operands and ins.operands[0].type == ca.ARM_OP_IMM:
                        assert f < ins.operands[0].imm < nxt, f"tail call in 0x{f:x}, cannot save d{free_hi[0]}"
                self.dsave[f] = (free_hi[0], f, nxt)
                free = free_hi
            m = dict(zip(sorted(high), free))
            self.dreg_remap_funcs[f] = m
            for v in body:
                self.dreg_remap[v] = m
        if self.dreg_remap_funcs:
            print(f"  d16-d31 remapped: { {hex(f): m for f, m in self.dreg_remap_funcs.items()} }; saved: { {hex(f): v[0] for f, v in self.dsave.items()} }")

    def place_entry_patches(self, t_map: dict[int, int], out: bytearray) -> dict:
        """Trampolines at original Thumb entries; tiny Thumb-1-only functions stay native; poison the rest."""
        entries = sorted(e for e in self.func_entries if self.thumb_start <= e < self.text_end)
        svas = sorted(self.visited)
        import bisect
        tramp_bytes: set[int] = set()
        self.native_entries: set[int] = set()
        native_bytes: set[int] = set()
        stats = Counter()
        unpatched = []
        for i, e in enumerate(entries):
            nxt = entries[i + 1] if i + 1 < len(entries) else self.text_end
            lo = bisect.bisect_left(svas, e)
            hi = bisect.bisect_left(svas, nxt)
            body = [self.visited[v] for v in svas[lo:hi]]
            ibytes = {ins.address + k for ins in body for k in range(ins.size)}
            need = 8 if (e & 3) == 0 else 6
            # Alignment padding (Thumb nops) right after the function may hold the trampoline's tail.
            room = set(ibytes)
            if body:
                q = body[-1].address + body[-1].size
                while q + 2 <= nxt and q not in self.lit_bytes and q not in self.jt_bytes and q not in self.visited \
                        and self.read_u16(q) in (0xBF00, 0x46C0):
                    room.update((q, q + 1))
                    q += 2
            if all((e + k) in room and (e + k) not in self.lit_bytes and (e + k) not in self.jt_bytes for k in range(need)) \
                    and e in t_map:
                hws = [0x4778] + ([0x46C0] if need == 8 else [])  # bx pc ; (nop)
                for k, hw in enumerate(hws):
                    struct.pack_into("<H", out, self.va2fo(e + 2 * k), hw)
                arm_va = e + 2 * len(hws)
                assert (arm_va & 3) == 0
                struct.pack_into("<I", out, self.va2fo(arm_va), enc_branch(14, False, arm_va, t_map[e]))
                tramp_bytes.update(range(e, e + need))
                stats["trampolines"] += 1
                continue
            # Too short for a trampoline: can it run natively in Thumb-1 on ARMv6?
            ok = bool(body) and body[0].address == e
            for ins in body:
                if not thumb1_v6_ok(ins):
                    ok = False
                    break
                if ins.mnemonic.startswith("b") and ins.operands and ins.operands[0].type == ca.ARM_OP_IMM \
                        and ins.mnemonic not in ("bic", "bics", "bkpt"):
                    t = ins.operands[0].imm
                    if not (e <= t < nxt or t in self.func_entries or self.is_stub(t)):
                        ok = False
                        break
            if ok:
                native_bytes |= ibytes
                stats["native"] += 1
                self.native_entries.add(e)
            else:
                unpatched.append(e)
                stats["unpatched"] += 1
        poisoned = 0
        for va, ins in self.visited.items():
            for half_off in range(0, ins.size, 2):
                hva = va + half_off
                if hva in self.lit_bytes or hva in self.jt_bytes or hva in tramp_bytes or hva in native_bytes:
                    continue
                struct.pack_into("<H", out, self.va2fo(hva), UDF_THUMB_TRAP)
                poisoned += 1
        stats["poisoned_halfwords"] = poisoned
        data_targets = set(self.data_code_ptrs.values())
        self.unpatched_entries = unpatched
        self.unpatched_data_referenced = sorted(set(unpatched) & data_targets)
        return dict(stats)

    def build_macho(self, out_path: str, addr_map_path: str | None, ldid_path: str, llvm_objdump: str):
        t_map, code_buf, pool_offs, jt_offs = self.translate()
        self.self_verify_code(code_buf, pool_offs, jt_offs)

        # Text relocations would mean absolute pointers inside literal pools of a relocatable image;
        # those values are copied into __TEXT2 pools without a rebase entry, so refuse them.
        if self.filetype != MH_EXECUTE and self.lief_bin.has_dyld_info:
            tseg = self.lief_bin.get_segment("__TEXT")
            trel = [r for r in self.rebase_addresses()
                    if tseg.virtual_address <= r < tseg.virtual_address + tseg.virtual_size]
            assert not trel, f"text relocations present ({len(trel)}), not supported"

        text2_vm, text2_fo = self.text2_vm, self.text2_fo
        text2_raw_sz = len(code_buf)
        text2_aligned_sz = (text2_raw_sz + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
        code_padded = bytes(code_buf) + b"\x00" * (text2_aligned_sz - text2_raw_sz)

        out = bytearray(self.raw)
        struct.pack_into("<I", out, 8, 6)  # CPU_SUBTYPE_ARM_V6
        self.patch_stats = self.place_entry_patches(t_map, out)
        print(f"Entry patches: {self.patch_stats}; unpatched entries referenced from data: "
              f"{[hex(x) for x in self.unpatched_data_referenced]}")

        # Load commands: drop LC_CODE_SIGNATURE (ldid -S writes a new one), insert __TEXT2 before
        # __LINKEDIT, move __LINKEDIT up by the new segment's size, shift every __LINKEDIT file offset.
        ncmds, sizeofcmds = struct.unpack_from("<2I", out, 16)
        sh = text2_aligned_sz
        sig_off = None
        first_sect_fo = None
        for cmd, pos, size in iter_load_commands(self.raw):
            if cmd == LC_CODE_SIGNATURE:
                sig_off = struct.unpack_from("<I", self.raw, pos + 8)[0]
            if cmd == LC_SEGMENT:
                nsects = struct.unpack_from("<I", self.raw, pos + 48)[0]
                for i in range(nsects):
                    sp = pos + 56 + i * 68
                    ssize, soff = struct.unpack_from("<2I", self.raw, sp + 36)
                    flags = struct.unpack_from("<I", self.raw, sp + 64)[0]
                    if soff and ssize and (flags & 0xFF) not in (1, 0xC):
                        first_sect_fo = soff if first_sect_fo is None else min(first_sect_fo, soff)
        le_fo, le_fsz = self.linkedit.file_offset, self.linkedit.file_size
        assert le_fo == text2_fo
        cmds = []
        for cmd, pos, size in iter_load_commands(self.raw):
            chunk = bytearray(self.raw[pos : pos + size])
            if cmd == LC_CODE_SIGNATURE:
                continue
            if cmd == LC_SEGMENT and chunk[8:24].rstrip(b"\0") == b"__LINKEDIT":
                vm, vmsz, foff, fsz = struct.unpack_from("<4I", chunk, 24)
                new_fsz = (sig_off - foff) if sig_off else fsz
                new_vmsz = (new_fsz + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
                struct.pack_into("<4I", chunk, 24, text2_vm + sh, new_vmsz, foff + sh, new_fsz)
                cmds.append(self._make_text2_segment_cmd(text2_vm, text2_aligned_sz, text2_fo, text2_raw_sz))
            elif cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
                for f in (8, 16, 24, 32, 40):
                    v = struct.unpack_from("<I", chunk, f)[0]
                    if v:
                        struct.pack_into("<I", chunk, f, v + sh)
            elif cmd == LC_SYMTAB:
                for f in (8, 16):
                    v = struct.unpack_from("<I", chunk, f)[0]
                    if v:
                        struct.pack_into("<I", chunk, f, v + sh)
            elif cmd == LC_DYSYMTAB:
                for f in (32, 40, 48, 56, 64, 72):
                    v = struct.unpack_from("<I", chunk, f)[0]
                    if v:
                        struct.pack_into("<I", chunk, f, v + sh)
            elif cmd in (LC_SEGMENT_SPLIT_INFO, LC_FUNCTION_STARTS, LC_DATA_IN_CODE):
                v = struct.unpack_from("<I", chunk, 8)[0]
                if v:
                    struct.pack_into("<I", chunk, 8, v + sh)
            cmds.append(bytes(chunk))
        blob = b"".join(cmds)
        assert first_sect_fo is None or 28 + len(blob) <= first_sect_fo, "no room for the extra load command"
        final = bytearray(out[:le_fo])
        struct.pack_into("<2I", final, 16, len(cmds), len(blob))
        final[28 : 28 + sizeofcmds] = b"\0" * sizeofcmds
        final[28 : 28 + len(blob)] = blob
        final.extend(code_padded)
        le_end = (sig_off - le_fo) if sig_off else le_fsz
        final.extend(out[le_fo : le_fo + le_end])
        os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
        with open(out_path, "wb") as f:
            f.write(final)
        os.chmod(out_path, 0o755)

        if ldid_path:
            subprocess.run([ldid_path, "-S", out_path], check=True)
        print(f"Wrote {out_path} ({os.path.getsize(out_path)} bytes); "
              f"{subprocess.check_output(['lipo', '-info', out_path], text=True).strip()}")
        print(f"  __TEXT2: vm=0x{text2_vm:08x} size=0x{text2_aligned_sz:x} (raw {text2_raw_sz} B, {len(t_map)} mapped Thumb addrs)")
        parsed = lief.MachO.parse(out_path)
        assert parsed is not None and len(parsed) == 1

        dis = subprocess.check_output([llvm_objdump, "-d", "--mcpu=arm1176jzf-s", f"--start-address={hex(text2_vm)}",
                                       f"--stop-address={hex(text2_vm + text2_raw_sz)}", out_path], text=True)
        unk = []
        for line in dis.splitlines():
            m = re.match(r"^\s*([0-9a-fA-F]+):\s+([0-9a-fA-F]{8})\s+(.*)$", line)
            if m and (int(m.group(1), 16) - text2_vm) not in pool_offs and "<unknown>" in m.group(3):
                unk.append(line.strip())
        assert not unk, f"llvm-objdump --mcpu=arm1176jzf-s flagged <unknown> code ({len(unk)}): {unk[:10]}"
        print("  llvm-objdump --mcpu=arm1176jzf-s: 0 <unknown> instructions in __TEXT2 code words")
        if addr_map_path:
            os.makedirs(os.path.dirname(addr_map_path) or ".", exist_ok=True)
            with open(addr_map_path, "w") as f:
                json.dump({"input": self.input_path, "text2_vm": hex(text2_vm), "stats": self.patch_stats,
                           "func_entries": len(self.func_entries), "insns": len(self.visited),
                           "entries": [hex(x) for x in sorted(self.func_entries)],
                           "native_entries": [hex(x) for x in sorted(self.native_entries)],
                           "stub_ranges": [[hex(a), hex(b)] for a, b in self.stub_ranges],
                           "unpatched_entries": [hex(x) for x in self.unpatched_entries],
                           "unpatched_data_referenced": [hex(x) for x in self.unpatched_data_referenced],
                           "unseeded_data_ptrs": {hex(k): hex(v) for k, v in sorted(self.unseeded_data_ptrs.items())},
                           "map": {hex(k): hex(v) for k, v in sorted(t_map.items())}}, f, indent=0)

    @staticmethod
    def _make_text2_segment_cmd(vm: int, vmsz_aligned: int, foff: int, raw_code_sz: int) -> bytes:
        """Build 124-byte 32-bit LC_SEGMENT (__TEXT2) + 1 section (__text2)."""
        seg = struct.pack(
            "<II16s8I",
            1,  # LC_SEGMENT
            56 + 68,  # cmdsize = 124
            b"__TEXT2",
            vm,
            vmsz_aligned,
            foff,
            vmsz_aligned,
            5,  # maxprot R|X
            5,  # initprot R|X
            1,  # nsects
            0,  # flags
        )
        sec = struct.pack(
            "<16s16s9I",
            b"__text2",
            b"__TEXT2",
            vm,
            raw_code_sz,
            foff,
            2,  # align 2^2 = 4
            0,
            0,
            0x80000400,  # S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
            0,
            0,
        )
        return seg + sec


def main():
    ap = argparse.ArgumentParser(description="Static Thumb-2 -> ARMv6 translator for ARMv7 Mach-O images")
    ap.add_argument("--input", required=True)
    ap.add_argument("--output", required=True)
    ap.add_argument("--ghidra-c", action="append", default=[], help="Ghidra C file with // @addr lines (repeatable)")
    ap.add_argument("--seed", action="append", default=[], help="extra function entry VA (hex, repeatable)")
    ap.add_argument("--report", help="JSON report (stats, address map)")
    ap.add_argument("--ghidra-bias", default="0", help="hex value added to the Ghidra addresses (relocated images)")
    ap.add_argument("--ldid", default=os.environ.get("LDID", "ldid"))
    ap.add_argument("--llvm-objdump", default=os.environ.get("LLVM_OBJDUMP", "llvm-objdump"))
    a = ap.parse_args()
    tr = Thumb2Translator(a.input, a.ghidra_c, [int(x, 16) for x in a.seed], int(a.ghidra_bias, 16))
    tr.discover_cfg()
    print(f"CFG: insns={len(tr.visited)} func_entries={len(tr.func_entries)} tbb/tbh={len(tr.tbb_tables)} "
          f"movpc_jt={len(tr.movpc_tables)} pic_pairs={len(tr.pic_ldr_to_add)} add_pc_other={len(tr.spilled_add_pc)} "
          f"lit_bytes={len(tr.lit_bytes)} jt_bytes={len(tr.jt_bytes)} data_code_ptrs={len(tr.data_code_ptrs)} "
          f"unseeded_data_ptrs={len(tr.unseeded_data_ptrs)}")
    tr.build_macho(a.output, a.report, a.ldid, a.llvm_objdump)


if __name__ == "__main__":
    main()
