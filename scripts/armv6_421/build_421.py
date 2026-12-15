#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build iOS 4.2.1 VoiceOver for the ARMv6 4.2.1 devices (iPhone 3G iPhone1,2; iPod touch 2G iPod2,1).

Input: the ARMv7 4.2.1 firmware extractions made by the votdiff pipeline (iPod3,1 and iPhone2,1),
nothing from git. Output (all under build/armv6_421/, which git ignores):
  bin/<rootfs path>          every translated binary (shared by both targets: the inputs are
                             byte-identical between the two ARMv7 devices, checked in step 0)
  reports/<name>.json        translator report per binary (stats, entries, address map)
  logs/<name>.log            translator output
  identity.txt               step 0: SHA-1 of every input in both ARMv7 firmwares
  rootfs/<target>/           what would be installed on that target: the translated binaries plus the
                             ARMv7 firmware's resources the target lacks (never replaces a file the
                             target already has, e.g. its own armv6 scrod or AccessibilitySettings),
                             plus one deliberate exception: the target's own SpringBoard device plist
                             (targets.json springboard_plist) with capabilities["accessibility"] = True,
                             so Settings > General shows Accessibility (device_plist.py)
  rootfs/<target>.manifest   every staged file, its SHA-1 and where it came from
  optional/<target>/         Voice Control plug-ins (built and verified, not part of the install tree)
  build_options.json         the options of the last run (verify_421.py reads --voice-control from it)

--voice-control yes (OPT-IN, default no; targets.json voice_control) adds Voice Control: the Base, iPod
and (iPhone 3G only) VoiceDial plug-ins in System/Library/VoiceServices/PlugIns, iPod and VoiceDial
extracted from two ARMv7 shared caches and made standalone (standalone_dylib.py) like UIAccessibility
(VoiceDial from the 3GS cache alone with its stored fixup table, voicedial_fixups.json, when it matches),
the English (US) recognition models in VoiceServices.framework/RecognitionResources/Express, and
capabilities["voice-control"] = True in the device plist. With "no" (the default) the install trees,
manifests and optional/ are byte-identical to a build without the option.

Environment: VOT421_VOTDIFF (default: ../votdiff next to the repo), VOT421_PYTHON (default:
.venv-armv6/bin/python), plus LDID / LLVM_OBJDUMP as found by scripts/tool_paths.sh.
Usage: build_421.py [--only NAME] [--skip-existing] [--voice-control yes|no]
"""
import argparse
import glob
import hashlib
import json
import os
import shutil
import subprocess
import sys

import device_plist

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
VOTDIFF = os.environ.get("VOT421_VOTDIFF", os.path.join(os.path.dirname(ROOT), "votdiff"))
PY = os.environ.get("VOT421_PYTHON", os.path.join(ROOT, ".venv-armv6", "bin", "python"))
OUT = os.path.join(ROOT, "build", "armv6_421")
IPOD3, GS3 = os.path.join(VOTDIFF, "ipod3_4.2.1"), os.path.join(VOTDIFF, "3gs_4.2.1")
AXB = "System/Library/AccessibilityBundles"
CFG = json.load(open(os.path.join(HERE, "targets.json")))
VC = CFG.get("voice_control", {})
VS_PLUGINS = "System/Library/VoiceServices/PlugIns"
VS_FW = "System/Library/PrivateFrameworks/VoiceServices.framework"
EXIT_TABLE_MISMATCH = 3  # standalone_dylib.py --table: the stored fixup table does not apply (its EXIT_TABLE_MISMATCH)
# VOT421_TARGETS="iPhone1,2" (space-separated) stages and verifies only those targets (setup.sh builds
# for one device, and only that device's firmware is then extracted). Default: every target.
TARGETS = [t for t in CFG["targets"] if t in (os.environ.get("VOT421_TARGETS") or " ".join(CFG["targets"])).split()]


def tool(name, default):
    v = os.environ.get(name)
    if v:
        return v
    out = subprocess.run(["bash", "-c", f"source '{ROOT}/scripts/tool_paths.sh' >/dev/null 2>&1; echo ${name}"],
                         capture_output=True, text=True).stdout.strip()
    return out or default


LDID, OBJDUMP = tool("LDID", "ldid"), tool("LLVM_OBJDUMP", "llvm-objdump")


def sha1(p):
    h = hashlib.sha1()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def is_macho(p):
    try:
        with open(p, "rb") as f:
            return f.read(4) == b"\xce\xfa\xed\xfe"
    except OSError:
        return False


def bundle_exec(rootfs, rel_bundle):
    info = os.path.join(rootfs, rel_bundle, "Info.plist")
    out = subprocess.run(["plutil", "-extract", "CFBundleExecutable", "raw", "-o", "-", info],
                         capture_output=True, text=True)
    name = out.stdout.strip() or os.path.splitext(os.path.basename(rel_bundle))[0]
    return f"{rel_bundle}/{name}"


def ghidra_for(rel):
    name = os.path.basename(rel)
    special = {f"{AXB}/SpringBoard.axbundle/SpringBoard": "core/SpringBoard_axbundle.c",
               f"{AXB}/UIKit.axbundle/UIKit": "core/UIKit_axbundle.c"}
    if rel in special:
        return [os.path.join(IPOD3, "ghidra", special[rel])]
    hits = sorted(glob.glob(os.path.join(IPOD3, "ghidra", "*", name + ".c")))
    return hits[:1]


def vc_plugins(target=None):
    """Voice Control plug-ins (name -> targets.json entry) for target, or for any target being built."""
    out = {}
    for p, c in VC.get("plugins", {}).items():
        if p.startswith("_"):
            continue
        if (target in c["targets"]) if target else any(t in c["targets"] for t in TARGETS):
            out[p] = c
    return out


def cache_path(votdiff_dir):
    return os.path.join(VOTDIFF, votdiff_dir, "tmp_rootfs", "dyld_shared_cache_armv7")


def jobs(voice_control=False):
    """(kind, rel path of the executable, source rootfs) for everything to translate.
    kind "cachedylib" (only with voice_control): an image of two ARMv7 shared caches; source is the
    pair of votdiff extraction names (targets.json voice_control plugins caches)."""
    r7 = os.path.join(IPOD3, "vot", "rootfs")
    g7 = os.path.join(GS3, "vot", "rootfs")
    out = [("exe", "System/Library/CoreServices/VoiceOverTouch.app/vot", r7),
           ("exe", "System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced", r7),
           ("bundle", "System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch", r7)]
    bundles = set(CFG["common_bundles"])
    for t in CFG["targets"].values():
        bundles |= set(t["extra_bundles"])
    for b in sorted(bundles):
        out.append(("bundle", bundle_exec(r7, f"{AXB}/{b}"), r7))
    for p in CFG["vsplugins_common"]:
        out.append(("bundle", bundle_exec(r7, f"System/Library/VoiceServices/PlugIns/{p}"), r7))
    for p, tg in CFG["optional_vsplugins"].items():
        if p.startswith("_"):
            continue
        src = r7 if os.path.isdir(os.path.join(r7, "System/Library/VoiceServices/PlugIns", p)) else g7
        out.append(("bundle", bundle_exec(src, f"System/Library/VoiceServices/PlugIns/{p}"), src))
    out.append(("dylib", "System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility", None))
    out.append(("dylib", "System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices", None))
    if voice_control:
        for p, c in sorted(vc_plugins().items()):
            if "caches" not in c:
                continue  # a standalone file (Base), already translated above (optional_vsplugins)
            src = os.path.join(VOTDIFF, c["caches"][0], "vot", "rootfs")
            out.append(("cachedylib", bundle_exec(src, f"{VS_PLUGINS}/{p}"), tuple(c["caches"])))
    return out


def safe(rel):
    return rel.replace("/", "_").replace(" ", "_")


def run(cmd, log):
    with open(log, "a") as f:
        f.write("$ " + " ".join(cmd) + "\n")
        f.flush()
        r = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT)
    return r.returncode


def step0_identity(js):
    lines = ["# SHA-1 of every translated input in the iPod3,1 and iPhone2,1 4.2.1 firmwares", ""]
    same = diff = only = 0
    for kind, rel, src in js:
        if kind == "cachedylib":
            if fixup_table(rel):
                lines.append(f"CACHE   {rel}: extracted from the {src[0]} shared cache at build time (decached/), "
                             f"made standalone with the stored fixup table {os.path.basename(fixup_table(rel))} "
                             f"when it matches, otherwise from the diff with the {src[1]} cache's copy")
                continue
            lines.append(f"CACHE   {rel}: extracted from the {src[0]} and {src[1]} shared caches at build time "
                         f"(decached/), differs by load address, compared after relocation in reports/")
            continue
        if kind == "dylib":
            a = os.path.join(IPOD3, "vot", "decached", os.path.basename(rel))
            b = os.path.join(GS3, "vot", "decached", os.path.basename(rel))
            lines.append(f"CACHE   {rel}: extracted from each device's shared cache; differs by load address "
                         f"(iPod3,1 {sha1(a)[:12]}, iPhone2,1 {sha1(b)[:12]}), compared after relocation in reports/")
            continue
        a = os.path.join(IPOD3, "vot", "rootfs", rel)
        b = os.path.join(GS3, "vot", "rootfs", rel)
        if os.path.exists(a) and os.path.exists(b):
            ha, hb = sha1(a), sha1(b)
            tag = "SAME   " if ha == hb else "DIFFERS"
            same += ha == hb
            diff += ha != hb
            lines.append(f"{tag} {ha} {hb} {rel}")
        else:
            only += 1
            lines.append(f"ONLY   {sha1(a if os.path.exists(a) else b)} in {'iPod3,1' if os.path.exists(a) else 'iPhone2,1'} {rel}")
    lines.append("")
    lines.append(f"identical: {same}, different: {diff}, present on one device only: {only}")
    open(os.path.join(OUT, "identity.txt"), "w").write("\n".join(lines) + "\n")
    print(lines[-1])
    if diff:
        sys.exit("inputs differ between the two ARMv7 devices; per-device builds would be needed")


def fixup_table(rel):
    """The stored fixup table of a shared-cache plug-in (targets.json voice_control plugins fixup_table)."""
    for p, c in VC.get("plugins", {}).items():
        if not p.startswith("_") and rel.startswith(f"{VS_PLUGINS}/{p}/") and c.get("fixup_table"):
            return os.path.join(HERE, c["fixup_table"])
    return None


def extract_from_cache(d, rel, log, hint="firmware_421.sh --voice-control"):
    """rel's image extracted from the d extraction's shared cache (scripts/extract_dsc_dylib.py), or None."""
    c = cache_path(d)
    if not os.path.isfile(c):
        sys.exit(f"--voice-control: {rel} needs the {d} shared cache at {c} ({hint})")
    od = os.path.join(OUT, "decached", d)
    os.makedirs(od, exist_ok=True)
    if run([PY, "-I", os.path.join(ROOT, "scripts", "extract_dsc_dylib.py"), c, od, "/" + rel], log):
        return None
    return os.path.join(od, os.path.basename(rel))


def cachedylib_standalone(rel, src, log):
    """A Voice Control plug-in that exists only inside ARMv7 shared caches, made standalone (ARMv7):
    extracted from the first cache, then made standalone from the stored fixup table when there is one
    and it matches that extract (SHA-1 and every recorded location), otherwise from the diff of the
    copies in both caches. -> (path, "table" | "two caches"), path None on failure."""
    name = os.path.basename(rel)
    v7 = os.path.join(OUT, "standalone", name)
    os.makedirs(os.path.dirname(v7), exist_ok=True)
    rep = os.path.join(OUT, "reports", safe(rel) + ".standalone.json")
    sd = os.path.join(HERE, "standalone_dylib.py")
    ext0 = extract_from_cache(src[0], rel, log)
    if ext0 is None:
        return None, "two caches"
    table = fixup_table(rel)
    if table:
        n0 = sum(1 for _ in open(log))
        rc = run([PY, "-I", sd, "--table", table, "--a", ext0, "--cache-a", cache_path(src[0]), "--out", v7,
                  "--report", rep], log)
        if rc == 0:
            print(f"{name}: made standalone from the stored fixup table ({os.path.basename(table)}), "
                  f"so the {src[1]} shared cache was not needed.", flush=True)
            return v7, "table"
        if rc != EXIT_TABLE_MISMATCH:
            return None, "table"
        why = [ln.split(":", 1)[1].strip() for ln in list(open(log))[n0:] if ln.startswith("TABLE MISMATCH:")]
        print(f"{name}: the stored fixup table does not match this copy ({why[0] if why else 'see ' + log}), "
              f"so it is made standalone from the {src[0]} and {src[1]} shared caches instead.", flush=True)
    ext1 = extract_from_cache(src[1], rel, log, "firmware_421.sh --voice-control gets it when the stored fixup "
                              "table does not match the copy in its cache" if table else
                              "firmware_421.sh --voice-control")
    if ext1 is None:
        return None, "two caches"
    rc = run([PY, "-I", sd, "--a", ext0, "--b", ext1, "--cache-a", cache_path(src[0]), "--out", v7,
              "--report", rep], log)
    return (None if rc else v7), "two caches"


def translate(js, only, skip_existing):
    os.makedirs(os.path.join(OUT, "reports"), exist_ok=True)
    os.makedirs(os.path.join(OUT, "logs"), exist_ok=True)
    fails = []
    for kind, rel, src in js:
        name = os.path.basename(rel)
        if only and name != only:
            continue
        out = os.path.join(OUT, "bin", rel)
        rep = os.path.join(OUT, "reports", safe(rel) + ".json")
        log = os.path.join(OUT, "logs", safe(rel) + ".log")
        if skip_existing and os.path.exists(out) and os.path.exists(rep):
            continue
        os.makedirs(os.path.dirname(out), exist_ok=True)
        open(log, "w").close()
        args = []
        if kind == "cachedylib":
            inp, _how = cachedylib_standalone(rel, src, log)
            if inp is None:
                fails.append(rel)
                continue
        elif kind == "dylib":
            a = os.path.join(IPOD3, "vot", "decached", name)
            b = os.path.join(GS3, "vot", "decached", name)
            v7 = os.path.join(OUT, "standalone", name)
            os.makedirs(os.path.dirname(v7), exist_ok=True)
            rc = run([PY, "-I", os.path.join(HERE, "standalone_dylib.py"), "--a", a, "--b", b, "--cache-a",
                      os.path.join(IPOD3, "tmp_rootfs", "dyld_shared_cache_armv7"), "--out", v7,
                      "--report", os.path.join(OUT, "reports", safe(rel) + ".standalone.json")], log)
            if rc:
                fails.append(rel)
                continue
            text_vm = subprocess.run(["otool", "-l", a], capture_output=True, text=True).stdout
            base = int(text_vm.split("segname __TEXT")[1].split("vmaddr")[1].split()[0], 16)
            args = ["--ghidra-bias", hex((-base) & 0xFFFFFFFF)]
            inp = v7
        else:
            inp = os.path.join(src, rel)
        for g in ghidra_for(rel):
            args += ["--ghidra-c", g]
        rc = run([PY, os.path.join(HERE, "thumb2_armv6.py"), "--input", inp, "--output", out, "--report", rep,
                  "--ldid", LDID, "--llvm-objdump", OBJDUMP] + args, log)
        print(("OK   " if rc == 0 else "FAIL ") + rel, flush=True)
        if rc:
            fails.append(rel)
    return fails


def stage(target, voice_control=False):
    t = CFG["targets"][target]
    src = os.path.join(VOTDIFF, t["armv7_source"], "vot", "rootfs")
    trg = os.path.join(VOTDIFF, t["rootfs"], "rootfs")
    dst = os.path.join(OUT, "rootfs", target)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    dirs = ["System/Library/CoreServices/VoiceOverTouch.app",
            "System/Library/PrivateFrameworks/UIAccessibility.framework",
            "System/Library/PrivateFrameworks/VoiceServices.framework",
            "System/Library/SpringBoardPlugins/ZoomTouch.bundle"]
    dirs += [f"{AXB}/{b}" for b in CFG["common_bundles"] + t["extra_bundles"]]
    dirs += [f"System/Library/VoiceServices/PlugIns/{p}" for p in CFG["vsplugins_common"]]
    files = ["System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist",
             "System/Library/LaunchDaemons/com.apple.voiced.plist",
             # the two frameworks' executables come from the ARMv7 shared cache, not from a file
             "System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility",
             "System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices"]
    vcp = vc_plugins(target) if voice_control else {}
    for p, c in sorted(vcp.items()):
        dirs.append(f"{VS_PLUGINS}/{p}")
        if "caches" in c:  # its executable comes from the shared caches (translated), not from a file
            files.append(bundle_exec(src, f"{VS_PLUGINS}/{p}"))
    manifest = []
    manifest_rels = set()
    skip_parts = ("_CodeSignature", "CodeResources", "RecognitionResources")

    def put(rel, wanted=False):
        # wanted: a file asked for by name (--voice-control's recognition models) inside a folder that
        # skip_parts otherwise leaves out (RecognitionResources)
        s = os.path.join(src, rel)
        if rel in manifest_rels:
            return
        manifest_rels.add(rel)
        if (not wanted and any(p in rel.split("/") for p in skip_parts)) or os.path.islink(s):
            return
        if os.path.exists(os.path.join(trg, rel)):
            manifest.append(f"KEPT-TARGET {rel}")  # the target already has it: never replace
            return
        d = os.path.join(dst, rel)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        built = os.path.join(OUT, "bin", rel)
        if os.path.exists(built):
            shutil.copy2(built, d)
            manifest.append(f"TRANSLATED {sha1(d)} {rel}")
        elif is_macho(s):
            raise SystemExit(f"untranslated Mach-O would be staged: {rel}")
        else:
            shutil.copy2(s, d)
            manifest.append(f"COPIED-ARMV7-FW {sha1(d)} {rel}")
    for dr in dirs:
        base = os.path.join(src, dr)
        assert os.path.isdir(base), base
        for dp, dn, fns in os.walk(base):
            dn[:] = [x for x in dn if x not in skip_parts]
            for fn in fns:
                put(os.path.relpath(os.path.join(dp, fn), src))
    for f in files:
        put(f)
    if voice_control:
        for f in VC["recognition_resources"]:
            rel = f"{VS_FW}/RecognitionResources/{f}"
            if not os.path.isfile(os.path.join(src, rel)):
                raise SystemExit(f"--voice-control: {rel} is missing from {src}")
            put(rel, wanted=True)
    # The one exception to "never replace": the target's own SpringBoard device plist, with
    # capabilities["accessibility"] = True (otherwise unchanged, same format and mode), so that
    # Settings > General shows the Accessibility row. Fails when the plist or its capabilities are
    # missing. Staged on every run, including --skip-existing (bootstrap_421.sh --reuse-build).
    dp_rel = device_plist.rel_for(t)
    if dp_rel in manifest_rels:
        raise SystemExit(f"{dp_rel} would be staged twice")
    manifest_rels.add(dp_rel)
    caps = device_plist.DEFAULT_CAPS + ((VC["capability"],) if voice_control else ())
    manifest.append(device_plist.stage(t, trg, dst, caps))
    # Optional Voice Control plug-ins, outside the install tree (unless --voice-control staged them)
    for p, tgs in CFG["optional_vsplugins"].items():
        if p.startswith("_") or target not in tgs or p in vcp:
            continue
        rel_dir = f"System/Library/VoiceServices/PlugIns/{p}"
        for b in glob.glob(os.path.join(OUT, "bin", rel_dir, "*")):
            d = os.path.join(OUT, "optional", target, rel_dir, os.path.basename(b))
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copy2(b, d)
    open(os.path.join(OUT, "rootfs", target + ".manifest"), "w").write("\n".join(sorted(manifest)) + "\n")
    n_tr = sum(1 for m in manifest if m.startswith("TRANSLATED"))
    n_cp = sum(1 for m in manifest if m.startswith("COPIED"))
    n_kept = sum(1 for m in manifest if m.startswith("KEPT"))
    print(f"{target}: staged {n_tr} translated binaries and {n_cp} resource files; "
          f"{n_kept} files left to the target's own copies; patched the target's {dp_rel} "
          f"(capabilities: {', '.join(caps)})")
    if voice_control:
        n_rr = sum(1 for m in manifest if "/RecognitionResources/" in m)
        print(f"{target}: --voice-control yes: plug-ins {', '.join(sorted(vcp))}; {n_rr} recognition resource files "
              f"(English, US)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only")
    ap.add_argument("--skip-existing", action="store_true")
    ap.add_argument("--no-stage", action="store_true")
    ap.add_argument("--voice-control", choices=("yes", "no"), default="no",
                    help="OPT-IN: add Voice Control (targets.json voice_control); default no")
    a = ap.parse_args()
    vc = a.voice_control == "yes"
    os.makedirs(OUT, exist_ok=True)
    js = jobs(vc)
    step0_identity(js)
    fails = translate(js, a.only, a.skip_existing)
    if fails:
        sys.exit(f"translation failed: {fails}")
    if not a.no_stage and not a.only:
        for t in TARGETS:
            stage(t, vc)
        with open(os.path.join(OUT, "build_options.json"), "w") as f:
            json.dump({"voice_control": vc, "targets": TARGETS}, f, indent=1)
            f.write("\n")


if __name__ == "__main__":
    main()
