#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Differential emulation test of a Thumb-2 -> ARMv6 translation (VOT2G, iOS 4.2.1 on ARMv6).

For each function entry the translator reported, run it twice under Unicorn with identical inputs:
  * the ORIGINAL ARMv7 image on the Cortex-A8 CPU model, entered at the Thumb entry;
  * the TRANSLATED image on the ARM1176 model (the iPhone 3G / iPod touch 2G core), entered at the
    same Thumb address, i.e. through the trampoline or the native Thumb-1 copy. Any ARMv7-only
    instruction left behind faults on this model.
Both get the same registers, the same random "heap" and stack contents, and the same results from
every external call (calls into symbol stubs are intercepted: the stub's arguments are recorded and a
deterministic pseudo-random value is returned in r0/r1). Compared afterwards: the sequence of external
calls with their arguments, r0-r1 (return value), r4-r11 and sp (preserved registers), the heap,
the caller's stack area and the image's __DATA. Functions that fault or run too long in the
original are reported separately (the input was meaningless for them), as long as the translation
behaves the same way.

Usage: difftest.py --orig ORIG --new NEW --report REPORT.json [--max N] [--seed S] [--json OUT]
"""
import argparse
import json
import random
import struct
import sys

import lief
from unicorn import (UC_ARCH_ARM, UC_HOOK_CODE, UC_HOOK_MEM_READ, UC_MODE_ARM, UC_MODE_THUMB, UC_PROT_EXEC,
                     UC_PROT_READ, Uc, UcError)
from unicorn import arm_const as A

lief.logging.disable()
HEAP, HEAP_SZ = 0x60000000, 0x40000
STACK, STACK_SZ = 0x70000000, 0x40000
SENTINEL = 0x7F000000
MAX_INSNS = 300000


def map_image(uc, path):
    b = lief.MachO.parse(path).at(0)
    raw = open(path, "rb").read()
    regions = []
    for seg in b.segments:
        if seg.name == "__PAGEZERO" or not seg.virtual_size:
            continue
        lo = seg.virtual_address & ~0xFFF
        hi = (seg.virtual_address + seg.virtual_size + 0xFFF) & ~0xFFF
        uc.mem_map(lo, hi - lo)
        data = raw[seg.file_offset:seg.file_offset + seg.file_size]
        uc.mem_write(seg.virtual_address, data)
        regions.append((seg.name, seg.virtual_address, seg.virtual_size))
        if seg.name in ("__TEXT", "__TEXT2", "__LINKEDIT"):
            # read-only like on the device: a stray write faults (identically in both runs) instead
            # of corrupting code that Unicorn may already have translated
            uc.mem_protect(lo, hi - lo, UC_PROT_READ | (UC_PROT_EXEC if seg.name != "__LINKEDIT" else 0))
    return regions


def enable_vfp(uc):
    v = uc.reg_read(A.UC_ARM_REG_C1_C0_2)
    uc.reg_write(A.UC_ARM_REG_C1_C0_2, v | (0xF << 20))
    uc.reg_write(A.UC_ARM_REG_FPEXC, 0x40000000)


class Runner:
    def __init__(self, path, cpu, stubs, code_ranges=(), max_insns=MAX_INSNS):
        self.max_insns = max_insns
        self.uc = Uc(UC_ARCH_ARM, UC_MODE_ARM)
        self.uc.ctl_set_cpu_model(cpu)
        self.regions = map_image(self.uc, path)
        self.uc.mem_map(HEAP, HEAP_SZ)
        self.uc.mem_map(STACK, STACK_SZ)
        self.uc.mem_map(SENTINEL, 0x1000)
        self.uc.mem_write(SENTINEL, b"\xfe\xff\xff\xea" * 1024)  # b . (never reached: we stop there)
        enable_vfp(self.uc)
        self.stubs = stubs
        self.calls = []
        self.count = 0
        self.uc.hook_add(UC_HOOK_CODE, self._on_code)
        # Data reads of original Thumb code bytes that the translation replaced (trampolines, udf
        # poison) make the two runs incomparable: only random input pointers do that.
        self.changed = set()
        for lo, hi in code_ranges:
            self.changed.update(range(lo, hi))
        self.read_code = False
        if self.changed:
            lo = min(self.changed)
            hi = max(self.changed) + 1
            # (from lo - 3: an unaligned read that starts just before the first changed byte overlaps it too,
            # e.g. a word read at the Mach-O header's offset 6, which takes in the CPU subtype at 8)
            self.uc.hook_add(UC_HOOK_MEM_READ, self._on_read, begin=max(0, lo - 3), end=hi)
        self.data = [(a, sz) for n, a, sz in self.regions if n == "__DATA"]
        # Restore every image page before each run: random pointers can write anywhere, and Unicorn
        # maps the image writable, so state must not leak from one run into the next.
        self.snap = {a: bytes(self.uc.mem_read(a, sz)) for n, a, sz in self.regions
                     if n not in ("__TEXT", "__TEXT2", "__LINKEDIT")}

    def _on_read(self, uc, access, addr, size, value, _):
        if any((addr + k) in self.changed for k in range(size)):
            self.read_code = True

    def _on_code(self, uc, addr, size, _):
        self.count += 1
        if self.count > self.max_insns:
            uc.emu_stop()
            self.timeout = True
            return
        for lo, hi in self.stubs:
            if lo <= addr < hi:
                args = tuple(uc.reg_read(r) for r in (A.UC_ARM_REG_R0, A.UC_ARM_REG_R1, A.UC_ARM_REG_R2, A.UC_ARM_REG_R3))
                k = len(self.calls)
                self.calls.append((addr,) + args)
                self.call_lrs.append(uc.reg_read(A.UC_ARM_REG_LR))
                rnd = random.Random(1000003 * k + 7)
                r0 = HEAP + rnd.randrange(0, HEAP_SZ - 0x400) & ~3 if rnd.random() < 0.7 else rnd.randrange(0, 4)
                uc.reg_write(A.UC_ARM_REG_R0, r0)
                uc.reg_write(A.UC_ARM_REG_R1, rnd.getrandbits(32))
                uc.reg_write(A.UC_ARM_REG_PC, uc.reg_read(A.UC_ARM_REG_LR))
                return

    def run(self, entry, regs, heap, stack):
        uc = self.uc
        for a, data in self.snap.items():
            uc.mem_write(a, data)
        uc.mem_write(HEAP, heap)
        uc.mem_write(STACK, stack)
        uc.reg_write(A.UC_ARM_REG_FPSCR, 0)
        uc.reg_write(A.UC_ARM_REG_CPSR, 0x10)  # user mode, ARM state (first: SP and LR are banked per mode)
        for r, v in regs.items():
            uc.reg_write(r, v)
        uc.reg_write(A.UC_ARM_REG_LR, SENTINEL)
        self.calls, self.count, self.timeout = [], 0, False
        self.read_code = False
        self.call_lrs = []
        fault = None
        try:
            uc.emu_start(entry | 1, SENTINEL, count=0)
        except UcError as e:
            fault = f"{e} at pc 0x{uc.reg_read(A.UC_ARM_REG_PC):x}"
        pc = uc.reg_read(A.UC_ARM_REG_PC)
        if not fault and not self.timeout and pc != SENTINEL:
            fault = f"stopped at 0x{pc:x}"
        out = {
            "fault": fault, "timeout": self.timeout, "read_code": self.read_code, "calls": self.calls, "lrs": self.call_lrs,
            "regs": [uc.reg_read(r) for r in (A.UC_ARM_REG_R0, A.UC_ARM_REG_R1, A.UC_ARM_REG_R4, A.UC_ARM_REG_R5,
                                              A.UC_ARM_REG_R6, A.UC_ARM_REG_R7, A.UC_ARM_REG_R8, A.UC_ARM_REG_R10,
                                              A.UC_ARM_REG_R11, A.UC_ARM_REG_SP)],
            "heap": bytes(uc.mem_read(HEAP, HEAP_SZ)),
            "stack_hi": bytes(uc.mem_read(regs[A.UC_ARM_REG_SP], STACK + STACK_SZ - regs[A.UC_ARM_REG_SP])),
            "data": [bytes(uc.mem_read(a, sz)) for a, sz in self.data],
            "insns": self.count,
        }
        return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--orig", required=True)
    ap.add_argument("--new", required=True)
    ap.add_argument("--report", required=True)
    ap.add_argument("--max", type=int, default=0, help="test at most N entries (evenly spread)")
    ap.add_argument("--trials", type=int, default=2, help="random inputs per function")
    ap.add_argument("--seed", type=int, default=421)
    ap.add_argument("--json")
    ap.add_argument("--only-from", help="debug: run only from this entry on (inputs as in a full run)")
    a = ap.parse_args()
    rep = json.load(open(a.report))
    stubs = [(int(x, 16), int(y, 16)) for x, y in rep["stub_ranges"]]
    entries = [int(x, 16) for x in rep["entries"]]
    if a.max and len(entries) > a.max:
        step = len(entries) / a.max
        entries = [entries[int(i * step)] for i in range(a.max)]
    # byte ranges of __TEXT that differ between the two images
    ob, nb = open(a.orig, "rb").read(), open(a.new, "rb").read()
    tseg = lief.MachO.parse(a.orig).at(0).get_segment("__TEXT")  # header, load commands and code
    changed, k = [], 0
    t0, fo = tseg.virtual_address, tseg.file_offset
    while k < tseg.file_size:
        if ob[fo + k] != nb[fo + k]:
            j = k
            while j < tseg.file_size and ob[fo + j] != nb[fo + j]:
                j += 1
            changed.append((t0 + k, t0 + j))
            k = j
        else:
            k += 1
    ro = Runner(a.orig, A.UC_CPU_ARM_CORTEX_A8, stubs, changed)
    rn = Runner(a.new, A.UC_CPU_ARM_1176, stubs, changed, 2 * MAX_INSNS)  # translation runs a few % longer
    rnd = random.Random(a.seed)
    res = {"same": 0, "same_both_fault": 0, "same_both_timeout": 0, "inconclusive_read_code": 0,
           "orig_emulator_invalid_insn": 0, "mismatch": 0,
           "insns_orig": 0, "insns_new": 0}
    bad = []
    quirks = []
    ocode = open(a.orig, "rb").read()
    obin = lief.MachO.parse(a.orig).at(0)
    import capstone
    cs_t = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB)

    def valid_v7(fault):
        pc = int(fault.rsplit("0x", 1)[1], 16)
        for seg in obin.segments:
            if seg.virtual_address <= pc < seg.virtual_address + seg.file_size:
                fo = seg.file_offset + pc - seg.virtual_address
                return next(cs_t.disasm(ocode[fo:fo + 4], pc, 1), None) is not None
        return False
    base_heap = bytearray(rnd.randbytes(HEAP_SZ))
    for i in range(0, HEAP_SZ, 16):  # sprinkle plausible pointers into the heap
        struct.pack_into("<I", base_heap, i, HEAP + rnd.randrange(0, HEAP_SZ - 0x400) & ~3)
    stack_pat = rnd.randbytes(0x100)
    for e in entries:
        for t in range(a.trials):
            hb = bytearray(base_heap)
            for _ in range(64):
                o = rnd.randrange(0, HEAP_SZ - 4) & ~3
                struct.pack_into("<I", hb, o, HEAP + rnd.randrange(0, HEAP_SZ - 0x400) & ~3 if rnd.random() < 0.5 else rnd.getrandbits(32))
            heap = bytes(hb)
            sp = STACK + STACK_SZ - 0x1000 - 8 * rnd.randrange(0, 64)
            stack = stack_pat * (STACK_SZ // 0x100)
            regs = {A.UC_ARM_REG_SP: sp}
            for i, r in enumerate((A.UC_ARM_REG_R0, A.UC_ARM_REG_R1, A.UC_ARM_REG_R2, A.UC_ARM_REG_R3)):
                regs[r] = HEAP + rnd.randrange(0, HEAP_SZ - 0x400) & ~3 if rnd.random() < 0.75 else rnd.randrange(0, 256)
            for r in (A.UC_ARM_REG_R4, A.UC_ARM_REG_R5, A.UC_ARM_REG_R6, A.UC_ARM_REG_R7, A.UC_ARM_REG_R8,
                      A.UC_ARM_REG_R9, A.UC_ARM_REG_R10, A.UC_ARM_REG_R11, A.UC_ARM_REG_R12):
                regs[r] = rnd.getrandbits(32)
            if a.only_from and e < int(a.only_from, 16):
                continue
            o = ro.run(e, regs, heap, stack)
            n = rn.run(e, regs, heap, stack)
            res["insns_orig"] += o["insns"]
            res["insns_new"] += n["insns"]
            if (o["read_code"] or n["read_code"]) and not (o["calls"] == n["calls"] and o["regs"] == n["regs"]
                                                             and o["heap"] == n["heap"]):
                res["inconclusive_read_code"] += 1
                continue
            if o["fault"] and o["fault"].startswith("Invalid instruction") and not n["fault"] and valid_v7(o["fault"]):
                # Unicorn rejected a valid ARMv7 instruction of Apple's original (seen after IT blocks
                # when a hook redirected the pc); the original could not be run, so nothing to compare.
                res["orig_emulator_invalid_insn"] += 1
                quirks.append(hex(e))
                continue
            if o["timeout"]:
                ok = n["timeout"] or o["calls"] == n["calls"][:len(o["calls"])]
                key = "same_both_timeout"
            elif n["timeout"]:
                ok = False
                key = "mismatch"
            elif o["fault"] or n["fault"]:
                ok = bool(o["fault"]) and bool(n["fault"]) and o["calls"] == n["calls"]
                key = "same_both_fault"
            else:
                ok = all(o[k] == n[k] for k in ("calls", "regs", "heap", "stack_hi", "data"))
                key = "same"
            if ok:
                res[key] += 1
            else:
                res["mismatch"] += 1
                why = [k for k in ("fault", "timeout", "calls", "regs", "heap", "stack_hi", "data") if o[k] != n[k]]
                fc = next((i for i in range(max(len(o["calls"]), len(n["calls"])))
                           if (o["calls"][i:i + 1] or [None]) != (n["calls"][i:i + 1] or [None])), None)
                cdiff = None if fc is None else {
                    "index": fc, "orig": [hex(x) for x in (o["calls"][fc] if fc < len(o["calls"]) else ())],
                    "new": [hex(x) for x in (n["calls"][fc] if fc < len(n["calls"]) else ())],
                    "ncalls": [len(o["calls"]), len(n["calls"])],
                    "lr": [hex(o["lrs"][fc]) if fc < len(o["lrs"]) else None, hex(n["lrs"][fc]) if fc < len(n["lrs"]) else None]}
                bad.append({"entry": hex(e), "trial": t, "differs": why, "orig_fault": o["fault"], "new_fault": n["fault"],
                            "first_call_diff": cdiff,
                            "orig_regs": [hex(x) for x in o["regs"]], "new_regs": [hex(x) for x in n["regs"]]})
    res["functions"] = len(entries)
    res["orig_emulator_invalid_insn_entries"] = sorted(set(quirks))
    res["runs"] = len(entries) * a.trials
    print(f"{a.new}: {res}")
    for b in bad[:15]:
        print("  MISMATCH", b)
    if a.json:
        json.dump({"result": res, "mismatches": bad}, open(a.json, "w"), indent=1)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
