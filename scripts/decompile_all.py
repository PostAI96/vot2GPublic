#!/usr/bin/env python3
"""Batch generate Ghidra annotations and decompile all 49 3GS VoiceOver binaries."""

import concurrent.futures
import glob
import os
import signal
import subprocess
import sys

# VO2G_ROOT: repo checkout (default: the folder above scripts/). VOT2G_GHIDRA_OUT: where the C output and
# INDEX.txt go (default analysis/ghidra, the committed copy; the bootstrap writes to build/ghidra so
# a fresh run can be diffed against it). VOT2G_ONLY: comma-separated target names to run (for a test).
# VOT2G_DECOMPILE_TIMEOUT: seconds one target may take before its Ghidra is killed (default 1800; the
# slowest target, vot, takes 2 to 5 minutes).
ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DSC_3GS = os.path.join(ROOT, "tmp_rootfs/3gs_dyld_shared_cache_armv7")
DECACHED = os.path.join(ROOT, "vot/3gs_3.1.3_decached")
VOT_3GS = os.path.join(ROOT, "vot/3gs_3.1.3")
OUT_BASE = os.environ.get("VOT2G_GHIDRA_OUT", os.path.join(ROOT, "analysis/ghidra"))
ANN_DIR = os.path.join(ROOT, "tmp_rootfs/ghidra_annotations")
FAIL_LOG_DIR = os.path.join(ROOT, "tmp_rootfs/ghidra_failed")   # full output of each failed target
TIMEOUT = int(os.environ.get("VOT2G_DECOMPILE_TIMEOUT", "1800"))


def kill_tree(pid):
    """SIGKILL pid and everything under it (decompile.sh, Ghidra's JVM, its native decompilers)."""
    ps = subprocess.run(["ps", "-A", "-o", "pid=,ppid="], capture_output=True, text=True).stdout
    kids = {}
    for line in ps.splitlines():
        f = line.split()
        if len(f) == 2 and f[0].isdigit() and f[1].isdigit():
            kids.setdefault(int(f[1]), []).append(int(f[0]))
    todo, tree = [pid], []
    while todo:
        q = todo.pop()
        tree.append(q)
        todo += kids.get(q, [])
    for q in reversed(tree):
        try:
            os.kill(q, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass


def run_bounded(cmd):
    """Run cmd; past TIMEOUT kill its whole process tree, so a hung Ghidra (seen once under x86_64
    emulation: the result written, then the JVM deadlocked) fails the target instead of the build
    waiting forever. Same process group as us, so Ctrl-C still reaches Ghidra."""
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        out, err = p.communicate(timeout=TIMEOUT)
        return p.returncode, out, err
    except subprocess.TimeoutExpired:
        kill_tree(p.pid)
        out, err = p.communicate()
        return 124, out, err + f"\ndecompile_all.py: no result after {TIMEOUT} s; killed Ghidra (VOT2G_DECOMPILE_TIMEOUT)\n"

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


def failure(grp, name, text):
    """Keep the whole output of a failed step (the JVM's "Picked up _JAVA_OPTIONS" lines alone can
    fill the last 600 characters) and return a short error that says where it is."""
    os.makedirs(FAIL_LOG_DIR, exist_ok=True)
    log_path = os.path.join(FAIL_LOG_DIR, f"{grp}_{name.replace(' ', '_')}.log")
    with open(log_path, "w") as f:
        f.write(text)
    useful = "\n".join(l for l in text.splitlines() if l.strip() and not l.startswith("Picked up _JAVA_OPTIONS"))
    return f"(full output: {os.path.relpath(log_path, ROOT)}) {useful[-400:]}"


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
        return (grp, name, out_c, 1, 0, 0, 0, failure(grp, name, p_ann.stdout + "\n" + p_ann.stderr))

    dec_cmd = [os.path.join(ROOT, "scripts/decompile.sh"), bpath, out_c, tsv]
    rc, out, err = run_bounded(dec_cmd)
    if rc != 0 or not os.path.isfile(out_c):
        return (grp, name, out_c, rc or 1, 0, 0, 0, failure(grp, name, out + "\n" + err))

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
                print(f"    ERR: {err[:400]}", flush=True)

    # A target that failed in the parallel pass gets one more try on its own: on a fresh Linux
    # install, one or two of the first parallel Ghidra starts have failed, then worked alone.
    failed = [r for r in results if r[3] != 0]
    if failed:
        print(f"Retrying {len(failed)} failed target(s) one at a time...", flush=True)
        by_key = {(t[0], t[1]): t for t in targets}
        for r in failed:
            res = process_one(by_key[(r[0], r[1])])
            results[results.index(r)] = res
            grp, name, out_c, rc, fcnt, lcnt, sz, err = res
            print(f"  [{'OK' if rc == 0 else f'FAIL({rc})'}] {grp}/{name} (retry): {fcnt} funcs, {lcnt} lines ({sz} B)", flush=True)
            if err:
                print(f"    ERR: {err[:400]}", flush=True)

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
