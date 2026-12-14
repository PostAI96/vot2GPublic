#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify the iOS 4.2.1 ARMv6 build (build_421.py output), per target. Writes
build/armv6_421/verify_<target>.txt and verify_shared.txt and prints a summary.

Per translated binary staged for a target:
  1. lipo -info says armv6; otool -hv says ARM V6 and the expected file type; the minimum OS version
     (LC_VERSION_MIN_IPHONEOS if present, else the bundle's Info.plist MinimumOSVersion);
  2. scripts/arm_insn_check.py finds no ARMv7-only instruction in the ARM code: __TEXT2 (translated
     code), the symbol stubs and stub helper, and an executable's crt start code;
  3. every trampoline at an original Thumb entry is "bx pc; [nop]; b <translation of that entry>",
     and every function left native decodes as ARMv6-valid Thumb-1 (capstone);
  4. link_check.py: every linked library exists in the target's 4.2.1 rootfs (disk or armv6 shared
     cache) or in the staged tree, every bound symbol resolves, selectors are looked up (info);
Per target (device_plist.py):
  the staged SpringBoard device plist (N82AP, N72AP) has capabilities.accessibility true and every
  other key, its format and its mode as in the target's own; no other staged file replaces one the
  target already has (the device plist is the manifest's only PATCHED-TARGET line);
  Voice Control (build_options.json, written by build_421.py): with --voice-control yes, the plist
  also has voice-control true, every plug-in of targets.json voice_control for the target is staged
  with its executable translated, and RecognitionResources holds exactly the listed English files,
  byte-identical to the ARMv7 firmware's; without it, the plist has no voice-control key and the tree
  has no VoiceServices plug-in and no RecognitionResources at all;
Shared (the binaries are identical for both targets):
  5. difftest.py: Unicorn differential run of the original (Cortex-A8) against the translation
     (ARM1176) for every function entry (capped for the biggest images).
Usage: verify_421.py [--skip-difftest] [--difftest-max N]
"""
import argparse
import bisect
import json
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import build_421 as B  # noqa: E402
import device_plist  # noqa: E402
from thumb2_armv6 import thumb1_v6_ok, iter_load_commands  # noqa: E402
import capstone  # noqa: E402
import lief  # noqa: E402

lief.logging.disable()
OUT = B.OUT
CS_T = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB)
CS_A = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_ARM)


def sh(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def report_for(rel):
    return json.load(open(os.path.join(OUT, "reports", B.safe(rel) + ".json")))


def build_options():
    p = os.path.join(OUT, "build_options.json")
    return json.load(open(p)) if os.path.exists(p) else {"voice_control": False}


def cache_plugin_rels():
    """Executables of the Voice Control plug-ins that come from shared caches (made standalone)."""
    return {f"{B.VS_PLUGINS}/{p}/{os.path.splitext(p)[0]}" for p, c in B.VC.get("plugins", {}).items()
            if not p.startswith("_") and "caches" in c}


def orig_input(rel):
    if rel.endswith("/UIAccessibility") or rel.endswith("/VoiceServices") or rel in cache_plugin_rels():
        return os.path.join(OUT, "standalone", os.path.basename(rel))
    for src in (B.IPOD3, B.GS3):
        p = os.path.join(src, "vot", "rootfs", rel)
        if os.path.exists(p):
            return p
    raise FileNotFoundError(rel)


def arm_ranges(path):
    """(name, lo, hi) ARM-mode code ranges in a translated image."""
    b = lief.MachO.parse(path).at(0)
    out = []
    for s in b.sections:
        if s.name in ("__text2", "__symbolstub1", "__picsymbolstub4", "__stub_helper", "__symbol_stub4") and s.size:
            out.append((s.name, s.virtual_address, s.virtual_address + s.size))
    raw = open(path, "rb").read()
    for cmd, pos, _ in iter_load_commands(raw):
        if cmd == 0x5:  # LC_UNIXTHREAD: crt start code (ARM) of an executable
            entry = struct.unpack_from("<I", raw, pos + 16 + 60)[0]
            fo = None
            for seg in b.segments:
                if seg.virtual_address <= entry < seg.virtual_address + seg.file_size:
                    fo = seg.file_offset + entry - seg.virtual_address
            for ins in CS_A.disasm(raw[fo:fo + 0x200], entry):
                if ins.mnemonic in ("b", "bx"):
                    out.append(("crt_start", entry, ins.address + 4))
                    break
    return out


def check_insns(path):
    lines, ok = [], True
    for name, lo, hi in arm_ranges(path):
        r = sh([B.PY, os.path.join(ROOT, "scripts", "arm_insn_check.py"), f"--objdump={B.OBJDUMP}",
                f"--objdump-arg=--start-address={hex(lo)}", f"--objdump-arg=--stop-address={hex(hi)}", path])
        first = r.stdout.strip().splitlines()[0] if r.stdout.strip() else r.stderr.strip()[:200]
        lines.append(f"    arm_insn_check {name} [0x{lo:x},0x{hi:x}): {first.split(': ', 1)[-1]}")
        ok &= r.returncode == 0
    return ok, lines


def check_entries(path, rep):
    raw = open(path, "rb").read()
    b = lief.MachO.parse(path).at(0)

    def fo(va):
        for seg in b.segments:
            if seg.virtual_address <= va < seg.virtual_address + seg.file_size:
                return seg.file_offset + va - seg.virtual_address
    m = {int(k, 16): int(v, 16) for k, v in rep["map"].items()}
    entries = sorted(int(x, 16) for x in rep["entries"])
    native = {int(x, 16) for x in rep.get("native_entries", [])}
    tramp_ok = tramp_bad = nat_ok = nat_bad = 0
    bad = []
    for i, e in enumerate(entries):
        if e in native:
            nxt = entries[i + 1] if i + 1 < len(entries) else e + 64
            good = True
            for ins in CS_T.disasm(raw[fo(e):fo(e) + (nxt - e)], e):
                if not thumb1_v6_ok(ins):
                    good = False
                    break
                if ins.mnemonic == "bx" or (ins.mnemonic == "pop" and "pc" in ins.op_str):
                    break
            nat_ok += good
            nat_bad += not good
            if not good:
                bad.append(f"native 0x{e:x}")
            continue
        if e not in m:
            continue
        o = fo(e)
        h0, h1 = struct.unpack_from("<HH", raw, o)
        arm_at = e + 4 if (e & 3) == 0 else e + 2
        if h0 != 0x4778 or ((e & 3) == 0 and h1 != 0x46C0):
            if rep["stats"].get("unpatched") and hex(e) in rep.get("unpatched_entries", []):
                continue
            tramp_bad += 1
            bad.append(f"no trampoline at 0x{e:x}")
            continue
        w = struct.unpack_from("<I", raw, fo(arm_at))[0]
        off = ((w & 0xFFFFFF) ^ 0x800000) - 0x800000
        tgt = arm_at + 8 + off * 4
        if (w >> 24) == 0xEA and tgt == m[e]:
            tramp_ok += 1
        else:
            tramp_bad += 1
            bad.append(f"trampoline 0x{e:x} -> 0x{tgt:x}, expected 0x{m[e]:x}")
    return (tramp_bad == 0 and nat_bad == 0), tramp_ok, nat_ok, bad


def min_os(path, rel):
    r = sh(["otool", "-l", path]).stdout
    m = re.search(r"LC_VERSION_MIN_IPHONEOS.*?version (\S+)", r, re.S)
    if m:
        return f"LC_VERSION_MIN_IPHONEOS {m.group(1)}"
    d = os.path.dirname(path)
    for cand in (d, os.path.dirname(d)):
        info = os.path.join(cand, "Info.plist")
        if os.path.exists(info):
            v = sh(["plutil", "-extract", "MinimumOSVersion", "raw", "-o", "-", info]).stdout.strip()
            if v:
                return f"no LC_VERSION_MIN (as in Apple's original); Info.plist MinimumOSVersion {v}"
    return "no LC_VERSION_MIN (as in Apple's original); no MinimumOSVersion key"


def check_voice_control(target, tree, man_lines, vc):
    """(ok, report lines) for --voice-control: present and complete when on, entirely absent when off."""
    t = B.CFG["targets"][target]
    src = os.path.join(B.VOTDIFF, t["armv7_source"], "vot", "rootfs")
    rr_dir = os.path.join(tree, B.VS_FW, "RecognitionResources")
    pl_dir = os.path.join(tree, B.VS_PLUGINS)
    staged_rr = sorted(os.path.relpath(os.path.join(dp, f), rr_dir) for dp, _, fs in os.walk(rr_dir) for f in fs)
    staged_pl = sorted(os.listdir(pl_dir)) if os.path.isdir(pl_dir) else []
    if not vc:
        ok = not staged_rr and not staged_pl
        return ok, [f"  {'OK  ' if ok else 'FAIL'} Voice Control off (the default): no VoiceServices plug-in staged "
                    f"({staged_pl or 'none'}), no RecognitionResources ({len(staged_rr)} files)"]
    out, ok = [], True
    want_pl = sorted(B.vc_plugins(target))
    translated = {l.split(" ", 2)[2] for l in man_lines if l.startswith("TRANSLATED")}
    for p in want_pl:
        exe = B.bundle_exec(src, f"{B.VS_PLUGINS}/{p}")
        good = exe in translated and os.path.isfile(os.path.join(tree, exe)) and \
            os.path.isfile(os.path.join(tree, B.VS_PLUGINS, p, "Info.plist"))
        ok &= good
        out.append(f"  {'OK  ' if good else 'FAIL'} Voice Control plug-in {p}: Info.plist staged, executable {exe} "
                   f"{'translated and staged' if good else 'MISSING or not translated'}")
    extra = sorted(set(staged_pl) - set(want_pl))
    ok &= not extra
    want_rr = sorted(B.VC["recognition_resources"])
    same = all(os.path.isfile(os.path.join(rr_dir, f)) and
               open(os.path.join(rr_dir, f), "rb").read() ==
               open(os.path.join(src, B.VS_FW, "RecognitionResources", f), "rb").read() for f in want_rr)
    good = staged_rr == want_rr and same
    ok &= good
    size = sum(os.path.getsize(os.path.join(rr_dir, f)) for f in staged_rr)
    out.append(f"  {'OK  ' if good else 'FAIL'} Voice Control recognition resources: {len(staged_rr)} files, {size} bytes "
               f"(wanted exactly {want_rr}; byte-identical to the ARMv7 firmware's: {'yes' if same else 'NO'})"
               + (f"; UNEXPECTED plug-ins {extra}" if extra else ""))
    return ok, out


def verify_target(target, lines, vc=False):
    t = B.CFG["targets"][target]
    tree = os.path.join(OUT, "rootfs", target)
    trg = os.path.join(B.VOTDIFF, t["rootfs"], "rootfs")
    cache = os.path.join(trg, "System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv6")
    man_lines = open(os.path.join(OUT, "rootfs", target + ".manifest")).read().splitlines()
    man = [l.split(" ", 2) for l in man_lines if l.startswith("TRANSLATED")]
    rels = sorted(x[2] for x in man)
    fails = 0
    lines.append(f"== {target}: {t['name']} -- {len(rels)} translated binaries staged")
    # Settings > General > Accessibility: the device plist, the one file replaced on purpose
    caps = device_plist.DEFAULT_CAPS + ((B.VC["capability"],) if vc else ())
    for ok, out in (device_plist.check_device_plist(t, tree, trg, man_lines, caps),
                    device_plist.check_nothing_else_replaced(t, tree, trg, man_lines),
                    check_voice_control(target, tree, man_lines, vc)):
        lines.extend(out)
        fails += not ok
    for rel in rels:
        p = os.path.join(tree, rel)
        lipo = sh(["lipo", "-info", p]).stdout.strip().split(" is architecture: ")[-1]
        hv = sh(["otool", "-hv", p]).stdout.strip().splitlines()[-1].split()
        rep = report_for(rel)
        ok_i, ins_lines = check_insns(p)
        ok_e, n_t, n_n, bad = check_entries(p, rep)
        ok_h = lipo == "armv6" and hv[1] == "ARM" and hv[2] == "V6"
        ok = ok_i and ok_e and ok_h
        fails += not ok
        lines.append(f"  {'OK  ' if ok else 'FAIL'} {rel}")
        lines.append(f"    lipo: {lipo}; otool -hv: {' '.join(hv[:5])}; {min_os(p, rel)}")
        lines.extend(ins_lines)
        lines.append(f"    entries: {n_t} trampolines verified, {n_n} native Thumb-1 functions verified"
                     + (f"; PROBLEMS {bad[:5]}" if bad else ""))
    # link check over the staged tree
    lc_json = os.path.join(OUT, f"linkcheck_{target}.json")
    hosts = ["/System/Library/Frameworks/UIKit.framework/UIKit"]
    r = sh([B.PY, os.path.join(HERE, "link_check.py"), "--rootfs", trg, "--cache", cache, "--extra", tree,
            "--json", lc_json] + sum([["--host", h] for h in hosts], []) + [os.path.join(tree, x) for x in rels])
    summary = r.stdout.strip().splitlines()
    lines.append(f"  link_check.py against the {target} 4.2.1 rootfs + staged tree: {summary[-1] if summary else r.stderr[-300:]}")
    lines.extend("    " + s for s in summary if not s.startswith("OK ") and not s.startswith("link_check"))
    res = json.load(open(lc_json))
    sel_total = sum(x["nselectors"] for x in res)
    sel_missing = sorted({s for x in res for s in x["missing_selectors"]})
    weak_missing = sorted({s for x in res for s in x["missing_weak_syms"]})
    lines.append(f"    selectors referenced: {sel_total}; distinct selectors found in no target image: {len(sel_missing)}"
                 + (f" (e.g. {sel_missing[:12]})" if sel_missing else ""))
    lines.append(f"    weak symbols not found (allowed): {len(weak_missing)} {weak_missing[:10]}")
    lines.append(f"    libraries per binary all found: {all(not x['missing_libs'] for x in res)}; "
                 f"total bound symbols checked: {sum(x['nsyms'] for x in res)}")
    fails += r.returncode != 0
    return fails


def difftest_all(lines, cap):
    rels = sorted({l.split(" ", 2)[2] for t in B.TARGETS
                   for l in open(os.path.join(OUT, "rootfs", t + ".manifest")).read().splitlines()
                   if l.startswith("TRANSLATED")})
    os.makedirs(os.path.join(OUT, "difftest"), exist_ok=True)
    tot = {"functions": 0, "runs": 0, "same": 0, "same_both_fault": 0, "same_both_timeout": 0,
           "inconclusive_read_code": 0, "orig_emulator_invalid_insn": 0, "mismatch": 0}
    bad = 0
    for rel in rels:
        rep_p = os.path.join(OUT, "reports", B.safe(rel) + ".json")
        jo = os.path.join(OUT, "difftest", B.safe(rel) + ".json")
        n = len(json.load(open(rep_p))["entries"])
        args = ["--max", str(cap)] if n > cap else []
        r = sh([B.PY, os.path.join(HERE, "difftest.py"), "--orig", orig_input(rel), "--new", os.path.join(OUT, "bin", rel),
                "--report", rep_p, "--json", jo] + args)
        try:
            res = json.load(open(jo))["result"]
        except Exception:
            lines.append(f"  ERROR {rel}: {r.stdout[-300:]} {r.stderr[-300:]}")
            bad += 1
            continue
        for k in tot:
            tot[k] += res.get(k, 0)
        st = "OK  " if res["mismatch"] == 0 else "FAIL"
        bad += res["mismatch"] != 0
        lines.append(f"  {st} {rel}: functions {res['functions']}{' (of %d)' % n if args else ''}, runs {res['runs']}, "
                     f"identical {res['same']}, both faulted identically {res['same_both_fault']}, "
                     f"both hit the step limit {res['same_both_timeout']}, inconclusive (random pointer read changed "
                     f"header/code bytes) {res.get('inconclusive_read_code', 0)}, original not runnable in Unicorn "
                     f"{res.get('orig_emulator_invalid_insn', 0)} {res.get('orig_emulator_invalid_insn_entries', '')}, "
                     f"MISMATCH {res['mismatch']}")
    lines.append(f"  difftest total: {tot}")
    return bad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--skip-difftest", action="store_true")
    ap.add_argument("--difftest-max", type=int, default=600)
    a = ap.parse_args()
    total = 0
    vc = bool(build_options().get("voice_control"))
    for target in B.TARGETS:
        lines = []
        f = verify_target(target, lines, vc)
        total += f
        lines.append(f"RESULT {target}: {'PASS' if f == 0 else 'FAIL (%d)' % f}")
        open(os.path.join(OUT, f"verify_{target}.txt"), "w").write("\n".join(lines) + "\n")
        print(lines[-1])
    if not a.skip_difftest:
        lines = ["== Differential emulation (shared binaries; original on Cortex-A8, translation on ARM1176)"]
        f = difftest_all(lines, a.difftest_max)
        total += f
        lines.append(f"RESULT difftest: {'PASS' if f == 0 else 'FAIL (%d binaries)' % f}")
        open(os.path.join(OUT, "verify_shared.txt"), "w").write("\n".join(lines) + "\n")
        print(lines[-2])
        print(lines[-1])
    sys.exit(1 if total else 0)


if __name__ == "__main__":
    main()
