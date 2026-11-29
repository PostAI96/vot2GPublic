#!/usr/bin/env python3
"""Batch generate Ghidra annotations and decompile all 49 3GS VoiceOver binaries."""

import concurrent.futures
import glob
import os
import subprocess
import sys

# VO2G_ROOT: repo checkout (default: the folder above scripts/). VOT2G_GHIDRA_OUT: where the C output and
# INDEX.txt go (default analysis/ghidra, the committed copy; the bootstrap writes to build/ghidra so
# a fresh run can be diffed against it). VOT2G_ONLY: comma-separated target names to run (for a test).
ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DSC_3GS = os.path.join(ROOT, "tmp_rootfs/3gs_dyld_shared_cache_armv7")
DECACHED = os.path.join(ROOT, "vot/3gs_3.1.3_decached")
VOT_3GS = os.path.join(ROOT, "vot/3gs_3.1.3")
OUT_BASE = os.environ.get("VOT2G_GHIDRA_OUT", os.path.join(ROOT, "analysis/ghidra"))
ANN_DIR = os.path.join(ROOT, "tmp_rootfs/ghidra_annotations")

TIER_A_BUNDLES = {
    "Preferences",
    "PreferencesFramework",
    "MobilePhone",
    "TelephonyUIFramework",
    "MobileSMS",
    "ChatKitFramework",
    "MobileMail",
    "MessageUIFramework",
    "MobileSafari",
    "MobileMusicPlayer",
    "MobileAddressBook",
    "AddressBookUIFramework",
}

SKIP_3GS_HW_BUNDLES = {
    "Compass",
    "Nike",
    "VictoriaSettings",
    "SportsTrainerFramework",
}


def build_target_list():
    targets = []
    decached_specs = [
        ("libAccessibility", os.path.join(DECACHED, "libAccessibility.dylib"), "/usr/lib/libAccessibility.dylib"),
        ("AXRuntime", os.path.join(DECACHED, "AXRuntime"), "/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime"),
        ("ScreenReaderCore", os.path.join(DECACHED, "ScreenReaderCore"), "/System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore"),
        ("UIAccessibility", os.path.join(DECACHED, "UIAccessibility"), "/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility"),
        ("VoiceServices", os.path.join(DECACHED, "VoiceServices"), "/System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices"),
    ]
    for name, bpath, cpath in decached_specs:
        targets.append(("core", name, bpath, os.path.join(OUT_BASE, "core", name + ".c"), cpath))

    standalone_core = [
        ("AccessibilitySettingsLoader", VOT_3GS + "/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader"),
        ("AccessibilitySettings", VOT_3GS + "/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"),
        ("vot", VOT_3GS + "/System/Library/CoreServices/VoiceOverTouch.app/vot"),
        ("SpringBoard_axbundle", VOT_3GS + "/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard"),
        ("UIKit_axbundle", VOT_3GS + "/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit"),
    ]
    for name, bpath in standalone_core:
        targets.append(("core", name, bpath, os.path.join(OUT_BASE, "core", name + ".c"), None))

    for axdir in sorted(glob.glob(VOT_3GS + "/System/Library/AccessibilityBundles/*.axbundle")):
        bname = os.path.basename(axdir).replace(".axbundle", "")
        if bname in ("SpringBoard", "UIKit") or bname in SKIP_3GS_HW_BUNDLES:
            continue
        bpath = os.path.join(axdir, bname)
        if not os.path.isfile(bpath):
            continue
        grp = "axbundles_tierA" if bname in TIER_A_BUNDLES else "axbundles_tierB"
        out_name = bname.replace(" ", "_") + ".c"
        targets.append((grp, bname, bpath, os.path.join(OUT_BASE, grp, out_name), None))

    return targets


def process_one(item):
    grp, name, bpath, out_c, cache_img = item
    os.makedirs(os.path.dirname(out_c), exist_ok=True)
    os.makedirs(ANN_DIR, exist_ok=True)
    tsv = os.path.join(ANN_DIR, f"{grp}_{name.replace(' ', '_')}.tsv")

    ann_cmd = ["python3", os.path.join(ROOT, "scripts/gen_ghidra_annotations.py"), bpath, tsv]
    if cache_img:
        ann_cmd.extend(["--dsc", DSC_3GS, "--cache-image", cache_img])
    p_ann = subprocess.run(ann_cmd, capture_output=True, text=True)
    if p_ann.returncode != 0:
        return (grp, name, out_c, 1, 0, 0, 0, p_ann.stderr.strip())

    dec_cmd = [os.path.join(ROOT, "scripts/decompile.sh"), bpath, out_c, tsv]
    p_dec = subprocess.run(dec_cmd, capture_output=True, text=True)
    if p_dec.returncode != 0 or not os.path.isfile(out_c):
        err = (p_dec.stdout + "\n" + p_dec.stderr)[-600:]
        return (grp, name, out_c, p_dec.returncode or 1, 0, 0, 0, err)

    with open(out_c, "r", errors="replace") as f:
        lines = f.readlines()
    func_cnt = sum(1 for l in lines if l.startswith("// @addr "))
    line_cnt = len(lines)
    size_b = os.path.getsize(out_c)
    return (grp, name, out_c, 0, func_cnt, line_cnt, size_b, "")


def main():
    targets = build_target_list()
    only = os.environ.get("VOT2G_ONLY")
    if only:
        keep = set(only.split(","))
        targets = [t for t in targets if t[1] in keep]
    workers = int(sys.argv[1]) if len(sys.argv) > 1 else 4
    print(f"Decompiling {len(targets)} targets with {workers} parallel Ghidra workers...")

    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
        fut_map = {ex.submit(process_one, t): t for t in targets}
        for fut in concurrent.futures.as_completed(fut_map):
            res = fut.result()
            results.append(res)
            grp, name, out_c, rc, fcnt, lcnt, sz, err = res
            status = "OK" if rc == 0 else f"FAIL({rc})"
            print(f"  [{status}] {grp}/{name}: {fcnt} funcs, {lcnt} lines ({sz} B)", flush=True)
            if err:
                print(f"    ERR: {err[:240]}", flush=True)

    results.sort(key=lambda r: (r[0], r[1].lower()))
    ok_cnt = sum(1 for r in results if r[3] == 0)
    tot_funcs = sum(r[4] for r in results)
    tot_lines = sum(r[5] for r in results)
    tot_bytes = sum(r[6] for r in results)

    idx_path = os.path.join(OUT_BASE, "INDEX.txt")
    lines = [
        "======================================================================",
        "GHIDRA 12.1.4 HEADLESS DECOMPILATION INDEX",
        "======================================================================",
        f"Targets attempted: {len(results)}",
        f"Targets succeeded: {ok_cnt}",
        f"Targets failed:    {len(results) - ok_cnt}",
        f"Total functions:   {tot_funcs}",
        f"Total C lines:     {tot_lines}",
        f"Total output size: {tot_bytes} bytes ({tot_bytes / (1024*1024):.2f} MB)",
        "",
    ]
    for grp, name, out_c, rc, fcnt, lcnt, sz, err in results:
        rel = os.path.relpath(out_c, ROOT)
        st = "OK" if rc == 0 else f"FAIL({rc})"
        lines.append(f"[{st}] {grp:15s} | {name:28s} | funcs={fcnt:4d} | lines={lcnt:6d} | size={sz:7d}B | {rel}")
        if err:
            lines.append(f"       ERROR: {err}")

    with open(idx_path, "w") as f:
        f.write("\n".join(lines) + "\n")
    print(f"Wrote {idx_path}: {ok_cnt}/{len(results)} OK, {tot_funcs} funcs, {tot_lines} lines.")


if __name__ == "__main__":
    main()
