#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Ghidra decompile of the iPod touch 3G's iOS 4.2.1 VoiceOver, for the 4.2.1 translator's function
starts (build_421.py reads <build>/ghidra/*/<name>.c). The same pipeline as 3.1.3
(scripts/decompile_all.py, unchanged), with only its module-level paths pointed at a 4.2.1 extraction
made by firmware_421.sh, and the three ScreenReaderOutput libraries that 4.2.1 adds as extra "core"
targets. This is votdiff/_tools/run_decompile.py, which made the decompiles the 4.2.1 build was
verified with, moved into the repository; the scripts it drives are byte-identical to the copies it used.

  decompile_421.py <build dir, e.g. vot/421/ipod3_4.2.1> [workers]
"""
import os
import sys
import time

B = os.path.abspath(sys.argv[1])
workers = sys.argv[2] if len(sys.argv) > 2 else "2"
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import decompile_all as d  # noqa: E402

d.DSC_3GS = os.path.join(B, "tmp_rootfs/dyld_shared_cache_armv7")
d.DECACHED = os.path.join(B, "vot/decached")
d.VOT_3GS = os.path.join(B, "vot/rootfs")
d.OUT_BASE = os.path.join(B, "ghidra")
d.ANN_DIR = os.path.join(B, "tmp_rootfs/ghidra_annotations")
d.FAIL_LOG_DIR = os.path.join(B, "tmp_rootfs/ghidra_failed")

EXTRA = [
    ("ScreenReaderOutput", "/System/Library/PrivateFrameworks/ScreenReaderOutput.framework/ScreenReaderOutput"),
    ("ScreenReaderOutputServer", "/System/Library/PrivateFrameworks/ScreenReaderOutputServer.framework/ScreenReaderOutputServer"),
    ("ScreenReaderBrailleDriver", "/System/Library/PrivateFrameworks/ScreenReaderBrailleDriver.framework/ScreenReaderBrailleDriver"),
]
_orig = d.build_target_list


def build_target_list():
    t = _orig()
    for name, cpath in EXTRA:
        bpath = os.path.join(d.DECACHED, name)
        if os.path.isfile(bpath):
            t.append(("core", name, bpath, os.path.join(d.OUT_BASE, "core", name + ".c"), cpath))
    for item in t:
        if not os.path.isfile(item[2]):
            print(f"  MISSING INPUT {item[0]}/{item[1]}: {item[2]}", flush=True)
    return t


d.build_target_list = build_target_list
sys.argv = [sys.argv[0], workers]
t0 = time.time()
d.main()
print(f"ELAPSED {time.time() - t0:.0f} s", flush=True)
