#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Debug helper for difftest.py mismatches: re-run one function entry with the same inputs difftest
used (same seed, same entry list, same trial) in both images, record r0-r12/sp/flags at every original
instruction boundary (translated side mapped back through the report's address map), and print the
first original instruction after which the two disagree.
Usage: lockstep.py --orig O --new N --report R --entry 0xADDR [--trial T] [--seed S] [--max M]"""
import argparse
import json
import random
import struct
import sys
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import difftest as D  # noqa: E402
from unicorn import UC_HOOK_CODE, UC_HOOK_MEM_WRITE  # noqa: E402
from unicorn import arm_const as A  # noqa: E402

REGS = [getattr(A, f"UC_ARM_REG_R{i}") for i in range(13)] + [A.UC_ARM_REG_SP]

ap = argparse.ArgumentParser()
ap.add_argument("--orig", required=True)
ap.add_argument("--new", required=True)
ap.add_argument("--report", required=True)
ap.add_argument("--entry", required=True)
ap.add_argument("--trial", type=int, default=0)
ap.add_argument("--seed", type=int, default=421)
ap.add_argument("--max", type=int, default=0)
ap.add_argument("--peek", help="orig insn VA: print r0-r12 and the word at [rA + rB*4] given as A,B (e.g. 0x19d0:3,5)")
a = ap.parse_args()
rep = json.load(open(a.report))
fwd = {int(k, 16): int(v, 16) for k, v in rep["map"].items()}
inv = {}
for k, v in sorted(fwd.items()):
    inv.setdefault(v, k)  # first original insn mapped to a translated address
stubs = [(int(x, 16), int(y, 16)) for x, y in rep["stub_ranges"]]
entries = [int(x, 16) for x in rep["entries"]]
if a.max and len(entries) > a.max:
    step = len(entries) / a.max
    entries = [entries[int(i * step)] for i in range(a.max)]
# replay difftest's random stream up to the wanted run
rnd = random.Random(a.seed)
base_heap = bytearray(rnd.randbytes(D.HEAP_SZ))
for i in range(0, D.HEAP_SZ, 16):
    struct.pack_into("<I", base_heap, i, D.HEAP + rnd.randrange(0, D.HEAP_SZ - 0x400) & ~3)
stack_pat = rnd.randbytes(0x100)
target = int(a.entry, 16)
found = None
for e in entries:
    for t in range(2):
        hb = bytearray(base_heap)
        for _ in range(64):
            o = rnd.randrange(0, D.HEAP_SZ - 4) & ~3
            struct.pack_into("<I", hb, o, D.HEAP + rnd.randrange(0, D.HEAP_SZ - 0x400) & ~3 if rnd.random() < 0.5 else rnd.getrandbits(32))
        sp = D.STACK + D.STACK_SZ - 0x1000 - 8 * rnd.randrange(0, 64)
        regs = {A.UC_ARM_REG_SP: sp}
        for r in (A.UC_ARM_REG_R0, A.UC_ARM_REG_R1, A.UC_ARM_REG_R2, A.UC_ARM_REG_R3):
            regs[r] = D.HEAP + rnd.randrange(0, D.HEAP_SZ - 0x400) & ~3 if rnd.random() < 0.75 else rnd.randrange(0, 256)
        for r in (A.UC_ARM_REG_R4, A.UC_ARM_REG_R5, A.UC_ARM_REG_R6, A.UC_ARM_REG_R7, A.UC_ARM_REG_R8,
                  A.UC_ARM_REG_R9, A.UC_ARM_REG_R10, A.UC_ARM_REG_R11, A.UC_ARM_REG_R12):
            regs[r] = rnd.getrandbits(32)
        if e == target and t == a.trial:
            found = (bytes(hb), regs)
            break
    if found:
        break
assert found, "entry not in the difftest run"
heap, regs = found
stack = stack_pat * (D.STACK_SZ // 0x100)


peeked = {}


def trace(path, cpu, mapping):
    r = D.Runner(path, cpu, stubs)
    log = []

    def hk(uc, addr, size, _):
        o = mapping(addr)
        if o is not None and a.peek and o == int(a.peek.split(":")[0], 16) and not peeked.get(path):
            ra, rb = (int(x) for x in a.peek.split(":")[1].split(","))
            va = (uc.reg_read(REGS[ra]) + 4 * uc.reg_read(REGS[rb])) & 0xFFFFFFFF
            peeked[path] = 1
            print(f"PEEK {os.path.basename(path)} at 0x{o:x}: addr 0x{va:x} word {bytes(uc.mem_read(va, 4)).hex()} regs {[hex(uc.reg_read(x)) for x in REGS]}")
        if o is not None:
            cpsr = uc.reg_read(A.UC_ARM_REG_CPSR)
            log.append((o, addr, tuple(uc.reg_read(x) for x in REGS), cpsr >> 28))
    r.uc.hook_add(UC_HOOK_CODE, hk)
    writes = []
    cur = [None]

    def hk2(uc, addr, size, _):
        o = mapping(addr)
        if o is not None:
            cur[0] = o

    def hw(uc, access, addr, size, value, _):
        writes.append((cur[0], addr, size, value & ((1 << (8 * size)) - 1)))
    r.uc.hook_add(UC_HOOK_CODE, hk2)
    r.uc.hook_add(UC_HOOK_MEM_WRITE, hw)
    out = r.run(target, regs, heap, stack)
    log.append(writes)
    return log, out


print("sp", hex(regs[A.UC_ARM_REG_SP]), "r0", hex(regs[A.UC_ARM_REG_R0]))
lo, oo = trace(a.orig, A.UC_CPU_ARM_CORTEX_A8, lambda x: x if x in fwd else None)
ln, on = trace(a.new, A.UC_CPU_ARM_1176, lambda x: inv.get(x))
wo, wn = lo.pop(), ln.pop()
# writes to the stack below the caller's sp by the translation's own register spills are expected;
# compare writes at or above the lowest original stack pointer seen, and all non-stack writes
for k in range(min(len(wo), len(wn))):
    if wo[k][1:] != wn[k][1:]:
        print(f"first differing memory write #{k}: orig {wo[k][0] and hex(wo[k][0])} [0x{wo[k][1]:x}]={wo[k][3]:#x}/{wo[k][2]}  "
              f"new (orig insn {wn[k][0] and hex(wn[k][0])}) [0x{wn[k][1]:x}]={wn[k][3]:#x}/{wn[k][2]}")
        break
print(f"writes: orig {len(wo)}, new {len(wn)}")
print(f"orig: {len(lo)} steps, fault={oo['fault']}; new: {len(ln)} steps, fault={on['fault']}")
prev = None
pending = None  # (index, description) of a register difference not yet known to persist
n = min(len(lo), len(ln))
for i in range(n):
    (o1, _, r1, f1), (o2, pc2, r2, f2) = lo[i], ln[i]
    if o1 != o2:
        print(f"control flow diverged: orig at 0x{o1:x}, new at 0x{o2:x} (translated 0x{pc2:x}); previous orig insn 0x{prev:x}")
        if pending:
            print(f"  (earlier unresolved difference: {pending[1]})")
        break
    same = r1 == r2  # flags may legitimately differ where they are dead (e.g. after cbz)
    if not same and pending is None:
        diffs = [(f"r{k}" if k < 13 else "sp", hex(r1[k]), hex(r2[k])) for k in range(14) if r1[k] != r2[k]]
        pending = (i, f"before orig 0x{o1:x} (after 0x{prev:x}): {diffs} flags {f1:x}/{f2:x}")
    elif same:
        pending = None
    elif pending and i - pending[0] >= 10:
        print("persistent state difference starting " + pending[1])
        break
    prev = o1
else:
    print("no divergence found in the traced steps" + (f"; last unresolved: {pending[1]}" if pending else ""))
