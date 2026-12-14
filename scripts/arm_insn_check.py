#!/usr/bin/env python3
"""Check that an armv6 Mach-O contains only ARM1176JZF-S (ARMv6 + VFPv2) instructions.

Runs llvm-objdump with --mcpu=arm1176jzf-s over __TEXT,__text. Any word the ARMv6 decoder
cannot decode prints as <unknown>. Data words inside __text are not instructions and are counted separately:
literal-pool words (targets of ldr/vldr [pc, #imm]) and switch jump tables (clang's
"add rT, pc, #k / ldr rX, [rI, rT] / add pc, rX, rT" or "ldr pc, [pc, rI, lsl #2]", sized by the
bounding "cmp rI, #N" just before). Every other <unknown> is a real failure, as is any ARMv7-only
mnemonic or d16-d31 register that slips through.

Usage: arm_insn_check.py [--objdump PATH] [--objdump-arg ARG ...] <binary> [<binary> ...]
(--objdump-arg limits the check, e.g. to the __TEXT2,__text2 section of a translated binary.)
Exit status 0 only when every binary has 0 non-pool unknown words.
"""

import argparse
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vo2g_paths import llvm_objdump  # noqa: E402

DEFAULT_OBJDUMP = llvm_objdump()

LINE = re.compile(r"^\s*([0-9a-f]+):\s+([0-9a-f]{8})\s+(.*)$")
PC_LOAD = re.compile(r"\b(v?ldr[a-z.0-9]*)\s+([a-z0-9]+),\s*\[pc(?:,\s*#-?(?:0x)?[0-9a-f]+)?\]\s*@\s*0x([0-9a-f]+)")
ARMV7_ONLY = re.compile(r"^\s*(movw|movt|cbz|cbnz|it[te]*|bfi|bfc|ubfx|sbfx|rbit|mls|sdiv|udiv|dmb|dsb|isb|tbb|tbh|ldrexd|strexd)\b")
NEON_OR_HIGH_D = re.compile(r"\bd(1[6-9]|2[0-9]|3[01])\b|\bq[0-9]+\b|\.(i8|i16|i32|i64|s8|u8)\b")
VFP3_IMM = re.compile(r"^\s*vmov(\.f32|\.f64)\s+[sd][0-9]+,\s*#")
ADD_PC = re.compile(r"^\s*add[a-z]*\s+(r[0-9]+|r1[0-2]|ip),\s*pc,\s*#((?:0x)?[0-9a-f]+)")
JUMP_PC = re.compile(r"^\s*add[a-z]*\s+pc,")
LDR_PC_TABLE = re.compile(r"^\s*ldr[a-z]*\s+pc,\s*\[pc,\s*r[0-9]+,\s*lsl\s*#2\]")
CMP_IMM = re.compile(r"^\s*cmp\s+r[0-9]+,\s*#((?:0x)?[0-9a-f]+)")


def _int(text):
    return int(text, 16) if text.startswith("0x") else int(text)


def jump_table_words(words):
    """Return the set of addresses occupied by switch jump tables."""
    table = set()
    for i, (addr, _word, text) in enumerate(words):
        base = None
        if LDR_PC_TABLE.match(text):
            base = addr + 8
        else:
            m = ADD_PC.match(text)
            if m and any(JUMP_PC.match(t) for _a, _w, t in words[i + 1:i + 4]):
                base = addr + 8 + _int(m.group(2))
        if base is None:
            continue
        bound = None
        for _a, _w, t in reversed(words[max(0, i - 8):i]):
            c = CMP_IMM.match(t)
            if c:
                bound = _int(c.group(1))
                break
        if bound is None:
            continue
        for k in range(bound + 1):
            table.add(base + 4 * k)
    return table


def check(path, objdump, extra_args=()):
    out = subprocess.run([objdump, "-d", "--triple=armv6-apple-ios", "--mcpu=arm1176jzf-s", *extra_args, path],
                         check=True, capture_output=True, text=True).stdout
    words = []
    pool = set()
    for raw in out.splitlines():
        m = LINE.match(raw)
        if not m:
            continue
        addr, word, text = int(m.group(1), 16), m.group(2), m.group(3)
        words.append((addr, word, text))
        p = PC_LOAD.search(text)
        if p:
            target = int(p.group(3), 16)
            pool.add(target)
            if p.group(1).startswith("vldr") and p.group(2).startswith("d"):
                pool.add(target + 4)

    tables = jump_table_words(words)
    pool |= tables
    unknown_pool, unknown_real, v7, neon, vfp3 = [], [], [], [], []
    for addr, word, text in words:
        if text.startswith("<unknown>"):
            (unknown_pool if addr in pool else unknown_real).append((addr, word))
            continue
        if addr in pool:
            continue  # literal data that happens to decode as an instruction
        if ARMV7_ONLY.match(text):
            v7.append((addr, text))
        if NEON_OR_HIGH_D.search(text):
            neon.append((addr, text))
        if VFP3_IMM.match(text):
            vfp3.append((addr, text))

    name = os.path.basename(path)
    print(f"{name}: {len(words)} words disassembled with --mcpu=arm1176jzf-s; "
          f"data words (literal pools + {len(tables)} jump-table words) {len(pool)}; "
          f"<unknown> in data {len(unknown_pool)}; "
          f"non-pool <unknown> {len(unknown_real)}; ARMv7-only {len(v7)}; NEON/d16-d31 {len(neon)}; "
          f"VFPv3 vmov-immediate {len(vfp3)}")
    for addr, word in unknown_real[:20]:
        print(f"  NON-POOL UNKNOWN 0x{addr:x}: {word}")
    for addr, text in (v7 + neon + vfp3)[:20]:
        print(f"  NOT ARMv6 0x{addr:x}: {text}")
    return not (unknown_real or v7 or neon or vfp3)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--objdump", default=DEFAULT_OBJDUMP)
    ap.add_argument("--objdump-arg", action="append", default=[],
                    help="extra llvm-objdump argument, e.g. --objdump-arg=--section=__TEXT2,__text2 (repeatable)")
    ap.add_argument("binaries", nargs="+")
    args = ap.parse_args()
    ok = all([check(b, args.objdump, args.objdump_arg) for b in args.binaries])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
