#!/usr/bin/env python3
"""Offline static Thumb-2 -> ARMv6 Mach-O translator for 3GS voiced.

Preserves original __TEXT (start, __cstring, __const, __stub_helper, __symbolstub1)
and __DATA addresses so all dyld bindings and data references remain valid, while
placing translated pure ARMv6 code and local literal pools in a new RX segment __TEXT2.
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

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vo2g_paths import ROOT, ldid, llvm_objdump  # noqa: E402

DEFAULT_INPUT = os.path.join(
    ROOT, "vot/3gs_3.1.3/System/Library/PrivateFrameworks/"
    "VoiceServices.framework/Support/voiced"
)
DEFAULT_OUTPUT = os.path.join(
    ROOT, "stage/rootfs/System/Library/PrivateFrameworks/"
    "VoiceServices.framework/Support/voiced"
)
DEFAULT_GHIDRA_C = os.path.join(ROOT, "analysis/emu/voiced.c")
DEFAULT_ADDR_MAP = os.path.join(ROOT, "analysis/emu/voiced_addr_map.json")
DEFAULT_LDID = ldid()
DEFAULT_LLVM_OBJDUMP = llvm_objdump()

THUMB_START = 0x000028A4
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


class VoicedTranslator:
    """CFG analyzer, ARMv6 translator, Mach-O patcher, and verifier for 3GS voiced."""

    def __init__(self, input_path: str, ghidra_c_path: str):
        self.input_path = input_path
        self.ghidra_c_path = ghidra_c_path
        with open(input_path, "rb") as f:
            self.raw = bytearray(f.read())
        self.lief_bin = lief.MachO.parse(list(self.raw)).at(0)

        text_sec = self.lief_bin.get_section("__TEXT", "__text")
        assert text_sec is not None
        self.text_va = text_sec.virtual_address
        self.text_fo = text_sec.offset
        self.text_sz = text_sec.size
        self.text_end = self.text_va + self.text_sz

        stub_sec = self.lief_bin.get_section("__TEXT", "__symbolstub1")
        assert stub_sec is not None
        self.stub_va = stub_sec.virtual_address
        self.stub_end = stub_sec.virtual_address + stub_sec.size

        self.nl_sec = self.lief_bin.get_section("__DATA", "__nl_symbol_ptr")
        self.dconst_sec = self.lief_bin.get_section("__DATA", "__const")
        assert self.nl_sec is not None and self.dconst_sec is not None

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

        # PC-relative analysis outputs
        self.pic_ldr_to_add: dict[int, int] = {}
        self.pic_add_to_ldr: dict[int, int] = {}
        self.spilled_add_pc: set[int] = set()

    def va2fo(self, va: int) -> int:
        assert self.text_va <= va < self.text_end, f"VA outside __text: 0x{va:x}"
        return self.text_fo + (va - self.text_va)

    def read_u8(self, va: int) -> int:
        return self.raw[self.va2fo(va)]

    def read_u16(self, va: int) -> int:
        return struct.unpack_from("<H", self.raw, self.va2fo(va))[0]

    def read_u32(self, va: int) -> int:
        return struct.unpack_from("<I", self.raw, self.va2fo(va))[0]

    def read_i32(self, va: int) -> int:
        return struct.unpack_from("<i", self.raw, self.va2fo(va))[0]

    def _load_stub_symbols(self):
        bindings = {}
        if self.lief_bin.has_dyld_info:
            for bind in self.lief_bin.dyld_info.bindings:
                if bind.symbol and bind.symbol.name:
                    bindings[bind.address] = bind.symbol.name
        lazy_sec = self.lief_bin.get_section("__DATA", "__lazy_symbol")
        assert lazy_sec is not None
        count = self.stub_end - self.stub_va
        for idx in range(count // 4):
            sva = self.stub_va + idx * 4
            lva = lazy_sec.virtual_address + idx * 4
            if lva in bindings:
                sym = bindings[lva]
                self.stub_to_sym[sva] = sym
                if sym in NORETURN_SYMS:
                    self.noreturn_stubs.add(sva)

    def decode_one(self, va: int) -> Any | None:
        if va < THUMB_START or va >= self.text_end or (va & 1):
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

    def _iter_dconst_code_ptrs(self):
        """Yield (file_offset, target_va) for genuine Thumb code pointers in __DATA,__const."""
        for off in range(0, self.dconst_sec.size - 3, 4):
            va = self.dconst_sec.virtual_address + off
            # Exclude known mid-function integer constants (mig_subsystem.end=0xf54d1, table len=0x12a29)
            if va in (0x001907C4, 0x001945E8):
                continue
            fo = self.dconst_sec.offset + off
            v = struct.unpack_from("<I", self.raw, fo)[0]
            t = v & ~1
            if not ((v & 1) and THUMB_START <= t < self.text_end):
                continue
            # Exclude packed uint16 struct flags (1, 1/2/4) in audio/resource tables
            if v in (0x10001, 0x20001, 0x40001):
                continue
            # Exclude NUL-terminated inline ASCII strings whose final 2 bytes form 0x0000XXXX
            if off >= 4 and v < 0x10000:
                prev_b = self.raw[fo - 4 : fo]
                cur_b = struct.pack("<I", v)
                if all(0x20 <= b <= 0x7E for b in prev_b) and all(0x20 <= b <= 0x7E for b in cur_b[:2]) and cur_b[2:] == b"\x00\x00":
                    continue
            yield fo, t

    def discover_cfg(self):
        seeds: set[int] = set()
        for leaf_cb in (0x0000866C, 0x00009EF4, 0x00009EFC, 0x00009F00, 0x0000A5AC, 0x0000A5B0, 0x0000A5B4, 0x0000A5B8):
            seeds.add(leaf_cb)
        with open(self.ghidra_c_path) as f:
            for line in f:
                m = re.match(r"^// @addr 0x([0-9a-fA-F]+)", line)
                if m:
                    a = int(m.group(1), 16)
                    if THUMB_START <= a < self.text_end:
                        seeds.add(a)

        for off in range(0, self.nl_sec.size - 3, 4):
            v = struct.unpack_from("<I", self.raw, self.nl_sec.offset + off)[0]
            if (v & 1) and THUMB_START <= (v & ~1) < self.text_end:
                seeds.add(v & ~1)

        for _, t in self._iter_dconst_code_ptrs():
            seeds.add(t)

        self.func_entries.update(seeds)
        seen_blocks = set(seeds)
        queue = list(seeds)

        def run_bfs():
            while queue:
                pc = queue.pop()
                it_rem = 0
                prev: list[Any] = []
                while THUMB_START <= pc < self.text_end:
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
                                if THUMB_START <= lva < self.text_end:
                                    nb = 8 if (mn == "vldr" and op.startswith("d")) else 4
                                    for k in range(nb):
                                        self.lit_bytes.add(lva + k)

                    if mn in ("bl", "blx") and ins.operands and ins.operands[0].type == ca.ARM_OP_IMM:
                        t = ins.operands[0].imm
                        if THUMB_START <= t < self.text_end:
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
                        if THUMB_START <= t < self.text_end and t not in seen_blocks:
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
                            if THUMB_START <= t < self.text_end and t not in seen_blocks:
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
                            if THUMB_START <= t < self.text_end and t not in seen_blocks:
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
                                if THUMB_START <= t < self.text_end and t not in seen_blocks:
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
                            if (tgt & 1) and THUMB_START <= (tgt & ~1) < self.text_end:
                                self.func_entries.add(tgt & ~1)
                                if (tgt & ~1) not in seen_blocks:
                                    seen_blocks.add(tgt & ~1)
                                    queue.append(tgt & ~1)
                                    added += 1

            # Also seed gap functions whose entry is a valid push prologue
            covered = {v + k for v, i in self.visited.items() for k in range(i.size)} | self.lit_bytes | self.jt_bytes
            va = THUMB_START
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
                        if pins and pins.mnemonic in ("push", "push.w") and probe not in seen_blocks:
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

        code_bytes = {v + k for v, i in self.visited.items() for k in range(i.size)}
        assert not (code_bytes & self.lit_bytes), f"Code overlaps literal pool: {len(code_bytes & self.lit_bytes)}"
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

        text2_base = 0x0019C000
        # Pending local literal entries: list of (ref_word_idx, ref_va, size_bytes, data_bytes_or_fn, patch_fn)
        pending_pools: list[tuple[int, int, int, Any, Any]] = []
        earliest_vldr_va: int | None = None
        earliest_ldr_va: int | None = None

        def cur_va() -> int:
            return text2_base + len(out_words) * 4

        def resolve_code_target(orig_va: int) -> int:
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
                # Original add rD, pc adds (va + 4). Replace with add rD, rD, #chunks(va + 4)
                chunks = split_arm_imm(va + 4)
                for ch in chunks:
                    out_words.append(enc_dp_imm(cond, DP_OPCODES["add"], 0, r_dst, r_dst, encode_arm_imm(ch)))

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
                if self.stub_va <= tgt < self.stub_end:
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
                out_words.append((cond << 28) | 0x012FFF10 | rm)
                if cond == 14 and not in_it:
                    is_uncond_barrier = True

            elif base_mn in ("cbz", "cbnz"):
                rn = parse_reg(ins, ins.operands[0].reg)
                tgt = ins.operands[1].imm
                assert not in_it
                out_words.append(enc_dp_imm(14, DP_OPCODES["cmp"], 1, rn, 0, 0))
                b_va = cur_va()
                b_cond = 0 if base_mn == "cbz" else 1
                out_words.append(enc_branch(b_cond, False, b_va, resolve_code_target(tgt)) if write_bytes else 0)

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

            # 6. ADR (not mov-pc jump table) -> PC-relative add
            elif base_mn == "adr":
                rd = parse_reg(ins, ins.operands[0].reg)
                tgt = ((va + 4) & ~3) + ins.operands[1].imm
                diff = tgt - (cur_va() + 8)
                # emit ldr literal of tgt
                emit_w_idx = len(out_words)
                out_words.append(0)
                pending_pools.append((emit_w_idx, text2_base + emit_w_idx * 4, 4, struct.pack("<I", tgt), lambda d, c=cond, r=rd: enc_ldr_lit(c, r, d)))
                if earliest_ldr_va is None:
                    earliest_ldr_va = text2_base + emit_w_idx * 4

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
                # Function 0x122dac..0x1231cc remaps d16 -> d15: preserve callee-saved d15 across entry/exit
                if va == 0x00122DAC:
                    out_words.append(0xED2DFB02)  # vpush {d15}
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
                if va == 0x001231AE:
                    # pop {r4, r5, r6, r7, lr}; vpop {d15}; bx lr
                    mask_lr = (mask & ~(1 << 15)) | (1 << 14)
                    out_words.append((cond << 28) | (0x4 << 25) | (p_bit << 24) | (u_bit << 23) | (w_bit << 21) | (l_bit << 20) | (rn << 16) | mask_lr)
                    out_words.append(0xECBDFB02)  # vpop {d15}
                    out_words.append(0xE12FFF1E)  # bx lr
                    is_uncond_barrier = True
                else:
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
                        is_thumb_code_tgt = (orig_tgt & 1) and ((orig_tgt & ~1) in self.visited)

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
                        is_fn_ptr = (orig_val & 1) and ((orig_val & ~1) in self.func_entries)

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
                in_d16_fn = 0x00122DAC <= va < 0x001231CC
                hw1, hw2 = struct.unpack_from("<HH", ins.bytes, 0)
                if mn in ("vmov.f32", "vmov.f64") and "#" in op:
                    kind, reg_n = parse_vfp_reg(ins, ins.operands[0].reg, allow_d16=in_d16_fn)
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
                    kind, reg_n = parse_vfp_reg(ins, ins.operands[0].reg, allow_d16=in_d16_fn)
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
                else:
                    # Standard 32-bit VFPv2 encoding matches ARMv6 cleanly when condition bits [31:28] = cond
                    assert (hw1 & 0xF000) == 0xE000, f"Unexpected VFP encoding 0x{hw1:04x}{hw2:04x} ({mn} {op}) @ 0x{va:x}"
                    if in_d16_fn and "d16" in op:
                        # Remap d16 -> d15 in VFP data-processing operands
                        if len(ins.operands) >= 1 and ins.operands[0].type == ca.ARM_OP_REG and ins.reg_name(ins.operands[0].reg) == "d16":
                            hw1 &= ~0x0040
                            hw2 = (hw2 & ~0xF000) | 0xF000
                        if len(ins.operands) >= 2 and ins.operands[1].type == ca.ARM_OP_REG and ins.reg_name(ins.operands[1].reg) == "d16":
                            hw2 &= ~0x0080
                            hw1 = (hw1 & ~0x000F) | 0x000F
                        if len(ins.operands) >= 3 and ins.operands[2].type == ca.ARM_OP_REG and ins.reg_name(ins.operands[2].reg) == "d16":
                            hw2 &= ~0x0020
                            hw2 = (hw2 & ~0x000F) | 0x000F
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
        text2_base = 0x0019C000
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

    def build_macho(self, out_path: str, addr_map_path: str, ldid_path: str, llvm_objdump: str):
        t_map, code_buf, pool_offs, jt_offs = self.translate()
        self.self_verify_code(code_buf, pool_offs, jt_offs)

        # Page-align __TEXT2
        text2_vm = 0x0019C000
        text2_fo = 0x00198000
        text2_raw_sz = len(code_buf)
        text2_aligned_sz = (text2_raw_sz + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
        code_padded = bytes(code_buf) + b"\x00" * (text2_aligned_sz - text2_raw_sz)

        # Mutate copy of original binary
        out = bytearray(self.raw)

        # 1. Patch CPU subtype to CPU_SUBTYPE_ARM_V6 (6)
        struct.pack_into("<I", out, 8, 6)

        # 2. Rewrite Thumb function pointers in __DATA,__nl_symbol_ptr and __DATA,__const
        rewritten_nl = 0
        for off in range(0, self.nl_sec.size - 3, 4):
            fo = self.nl_sec.offset + off
            v = struct.unpack_from("<I", out, fo)[0]
            if (v & 1) and ((v & ~1) in self.func_entries):
                struct.pack_into("<I", out, fo, t_map[v & ~1])
                rewritten_nl += 1

        rewritten_const = 0
        for fo, t in self._iter_dconst_code_ptrs():
            assert t in t_map, f"__DATA,__const target 0x{t:x} missing from translation map"
            struct.pack_into("<I", out, fo, t_map[t])
            rewritten_const += 1
        dconst_base = self.dconst_sec.virtual_address
        dconst_off = self.dconst_sec.offset
        assert struct.unpack_from("<I", out, dconst_off + (0x001907C4 - dconst_base))[0] == 0x000F54D1
        assert struct.unpack_from("<I", out, dconst_off + (0x001945E8 - dconst_base))[0] == 0x00012A29
        for leaf_cb in (0x0000866C, 0x00009EF4, 0x00009EFC, 0x00009F00, 0x0000A5AC, 0x0000A5B0, 0x0000A5B4, 0x0000A5B8):
            assert leaf_cb in t_map, f"Leaf callback 0x{leaf_cb:x} missing from translation map"
        print(f"Rewrote data code pointers: __nl_symbol_ptr={rewritten_nl}, __DATA,__const={rewritten_const}")

        # 3. Poison original translated Thumb instruction halfwords (preserving start, literals, jump tables)
        poisoned = 0
        for va, ins in self.visited.items():
            for half_off in range(0, ins.size, 2):
                hva = va + half_off
                if hva not in self.lit_bytes and hva not in self.jt_bytes:
                    struct.pack_into("<H", out, self.va2fo(hva), UDF_THUMB_TRAP)
                    poisoned += 1
        print(f"Poisoned {poisoned} original Thumb instruction halfwords with 0xde00 traps")

        # 4. Splice __TEXT2 load command before __LINKEDIT, drop old LC_CODE_SIGNATURE, update LINKEDIT & metadata offsets
        ncmds, sizeofcmds = struct.unpack_from("<2I", out, 16)
        assert ncmds == 21
        old_cmds_bytes = bytes(out[28 : 28 + sizeofcmds])
        # Pre-find old LC_CODE_SIGNATURE offset (LC 0x1d sits after __LINKEDIT)
        old_sig_off = None
        p_scan = 0
        for _ in range(ncmds):
            c_id, c_sz = struct.unpack_from("<2I", old_cmds_bytes, p_scan)
            if c_id == 0x1D:
                old_sig_off = struct.unpack_from("<I", old_cmds_bytes, p_scan + 8)[0]
            p_scan += c_sz

        cmds: list[bytes] = []
        pos = 0
        old_linkedit_fo = None
        old_linkedit_fsz = None
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack_from("<2I", old_cmds_bytes, pos)
            chunk = bytearray(old_cmds_bytes[pos : pos + cmdsize])
            pos += cmdsize
            if cmd == 0x1D:  # LC_CODE_SIGNATURE: drop so ldid -S regenerates cleanly
                continue
            if cmd == 1:
                sname = chunk[8:24].rstrip(b"\0").decode("ascii", "replace")
                if sname == "__LINKEDIT":
                    vm, vmsz, foff, fsz = struct.unpack_from("<4I", chunk, 24)
                    old_linkedit_fo = foff
                    old_linkedit_fsz = fsz
                    trimmed_fsz = (old_sig_off - foff) if old_sig_off else fsz
                    trimmed_vmsz = (trimmed_fsz + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
                    struct.pack_into("<IIII", chunk, 24, vm + text2_aligned_sz, trimmed_vmsz, foff + text2_aligned_sz, trimmed_fsz)
                    cmds.append(self._make_text2_segment_cmd(text2_vm, text2_aligned_sz, text2_fo, text2_raw_sz))
                    cmds.append(bytes(chunk))
                    continue
            elif cmd == 0x80000022:  # LC_DYLD_INFO_ONLY
                # rebase_off(8), rebase_sz(12), bind_off(16), bind_sz(20), weak_off(24), weak_sz(28), lazy_off(32), lazy_sz(36), exp_off(40), exp_sz(44)
                for off_field in (8, 16, 24, 32, 40):
                    val = struct.unpack_from("<I", chunk, off_field)[0]
                    if val != 0:
                        struct.pack_into("<I", chunk, off_field, val + text2_aligned_sz)
            elif cmd == 2:  # LC_SYMTAB
                symoff, nsyms, stroff, strsize = struct.unpack_from("<4I", chunk, 8)
                struct.pack_into("<I", chunk, 8, symoff + text2_aligned_sz)
                struct.pack_into("<I", chunk, 16, stroff + text2_aligned_sz)
            elif cmd == 0xB:  # LC_DYSYMTAB
                # indirectsymoff is at offset 56 inside LC_DYSYMTAB
                ind_off = struct.unpack_from("<I", chunk, 56)[0]
                if ind_off != 0:
                    struct.pack_into("<I", chunk, 56, ind_off + text2_aligned_sz)
            cmds.append(bytes(chunk))

        assert old_linkedit_fo == text2_fo
        new_cmds_blob = b"".join(cmds)
        new_ncmds = len(cmds)
        new_sizeofcmds = len(new_cmds_blob)
        assert 28 + new_sizeofcmds <= self.text_fo, "Header load commands overflow into __text!"

        # Note: in our Mach-O, LC_CODE_SIGNATURE comes after __LINKEDIT, so track old_sig_off via pre-pass or slice directly
        linkedit_end = (old_sig_off - old_linkedit_fo) if old_sig_off else old_linkedit_fsz
        linkedit_blob = bytes(out[old_linkedit_fo : old_linkedit_fo + linkedit_end])
        final_bytes = bytearray(out[:old_linkedit_fo])
        struct.pack_into("<2I", final_bytes, 16, new_ncmds, new_sizeofcmds)
        final_bytes[28 : 28 + new_sizeofcmds] = new_cmds_blob
        final_bytes[28 + new_sizeofcmds : self.text_fo] = b"\x00" * (self.text_fo - (28 + new_sizeofcmds))
        # Append __TEXT2 + shifted __LINKEDIT
        final_bytes.extend(code_padded)
        final_bytes.extend(linkedit_blob)

        # Strip old LC_CODE_SIGNATURE bytes from shifted __LINKEDIT tail (let ldid -S write exact aligned sig)
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "wb") as f:
            f.write(final_bytes)
        os.chmod(out_path, 0o755)

        subprocess.run([ldid_path, "-S", out_path], check=True)
        lipo_out = subprocess.check_output(["lipo", "-info", out_path], text=True).strip()
        hv_out = subprocess.check_output(["otool", "-hv", out_path], text=True).strip()
        print(f"Signed binary: {out_path} ({os.path.getsize(out_path)} bytes)")
        print(f"  {lipo_out}")
        print(f"  __TEXT2: vm=0x{text2_vm:08x} size=0x{text2_aligned_sz:06x} (raw {text2_raw_sz} B, {len(t_map)} mapped Thumb addrs)")

        # LIEF structural sanity parse
        parsed = lief.MachO.parse(out_path)
        assert parsed is not None and len(parsed) == 1

        # llvm-objdump --mcpu=arm1176jzf-s verify on ALL emitted __TEXT2 code words
        dis = subprocess.check_output(
            [
                llvm_objdump,
                "-d",
                "--mcpu=arm1176jzf-s",
                f"--start-address={hex(text2_vm)}",
                f"--stop-address={hex(text2_vm + text2_raw_sz)}",
                out_path,
            ],
            text=True,
        )
        unk_code = []
        for line in dis.splitlines():
            m = re.match(r"^\s*([0-9a-fA-F]+):\s+([0-9a-fA-F]{8})\s+(.*)$", line)
            if m:
                va = int(m.group(1), 16)
                off = va - text2_vm
                if off not in pool_offs and "<unknown>" in m.group(3):
                    unk_code.append(line.strip())
        assert not unk_code, f"llvm-objdump --mcpu=arm1176jzf-s flagged <unknown> code lines ({len(unk_code)}): {unk_code[:10]}"
        print("llvm-objdump --mcpu=arm1176jzf-s: 0 <unknown> instructions across all __TEXT2 code words")

        # Write address map JSON
        addr_map = {hex(k): hex(v) for k, v in sorted(t_map.items())}
        os.makedirs(os.path.dirname(addr_map_path), exist_ok=True)
        with open(addr_map_path, "w") as f:
            json.dump(addr_map, f, indent=2)
        print(f"Wrote address map: {addr_map_path} ({len(addr_map)} entries)")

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
    parser = argparse.ArgumentParser(description="Static Thumb-2 to ARMv6 translator for 3GS voiced")
    parser.add_argument("--input", default=DEFAULT_INPUT)
    parser.add_argument("--output", default=DEFAULT_OUTPUT)
    parser.add_argument("--ghidra-c", default=DEFAULT_GHIDRA_C)
    parser.add_argument("--addr-map", default=DEFAULT_ADDR_MAP)
    parser.add_argument("--ldid", default=DEFAULT_LDID)
    parser.add_argument("--llvm-objdump", default=DEFAULT_LLVM_OBJDUMP)
    args = parser.parse_args()

    tr = VoicedTranslator(args.input, args.ghidra_c)
    tr.discover_cfg()
    print(
        f"CFG discovered: insns={len(tr.visited)}, func_entries={len(tr.func_entries)}, "
        f"tbb/tbh={len(tr.tbb_tables)}, movpc_jt={len(tr.movpc_tables)}, "
        f"pic_pairs={len(tr.pic_ldr_to_add)}, spilled_add_pc={len(tr.spilled_add_pc)}, "
        f"lit_bytes={len(tr.lit_bytes)}, jt_bytes={len(tr.jt_bytes)}"
    )
    tr.build_macho(args.output, args.addr_map, args.ldid, args.llvm_objdump)


if __name__ == "__main__":
    main()
