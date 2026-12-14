#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Report how much of an ARMv7 image's Thumb __text the translator discovered (code + literal pools +
jump tables) and list the larger uncovered gaps that are not just padding. Uses the translator's
discovery only (no output written).  Usage: coverage.py <input> [--ghidra-c F ...]"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from thumb2_armv6 import Thumb2Translator  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("input")
ap.add_argument("--ghidra-c", action="append", default=[])
ap.add_argument("--show", type=int, default=15)
a = ap.parse_args()
tr = Thumb2Translator(a.input, a.ghidra_c)
tr.discover_cfg()
cov = {v + k for v, i in tr.visited.items() for k in range(i.size)} | tr.lit_bytes | tr.jt_bytes
gaps, va = [], tr.thumb_start
while va < tr.text_end:
    if va in cov:
        va += 1
        continue
    g = va
    while va < tr.text_end and va not in cov:
        va += 1
    body = bytes(tr.raw[tr.va2fo(g):tr.va2fo(g) + (va - g)])
    if body.strip(b"\0") and body.replace(b"\x00\xbf", b"").replace(b"\xc0\x46", b"").strip(b"\0"):
        gaps.append((g, va - g))
n = tr.text_end - tr.thumb_start
print(f"{os.path.basename(a.input)}: Thumb text {n} bytes, covered {len(cov)} ({100.0 * len(cov) / n:.2f}%), "
      f"non-padding gaps {len(gaps)} totalling {sum(x for _, x in gaps)} bytes")
for g, sz in sorted(gaps, key=lambda x: -x[1])[:a.show]:
    print(f"  gap 0x{g:x} +{sz}")
