#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Test of VoiceDial.vsplugin's stored fixup table (voicedial_fixups.json, standalone_dylib.py --table).

  scripts/armv6_421/test_fixup_table.py [-v]

Needs the 4.2.1 votdiff extractions (VOT421_VOTDIFF, default ../votdiff next to the repo, as
build_421.py): the iPhone 3GS cache, and for the two-copy comparisons the iPhone 4's; without them only
the table's own checks run and the rest is reported as skipped. Works in a temporary folder; reads the
caches, never writes to them. Standard library only. Checks:
  - the table is well formed (format, kinds, sorted distinct offsets) and names the 3GS extract;
  - the table path gives the same bytes as the two-copy path (and as the table's recorded result);
  - a tampered extract (wrong SHA-1) is refused (exit 3), and build_421.py then takes the two-copy path,
    with the same bytes; with the iPhone 4 cache missing it stops and says to get it;
  - with the SHA-1 check passed (the table's SHA-1 set to a tampered extract's), a tampered pointer
    location is refused by the validation alone: a pointer of the wrong kind, a PC delta out of range, an
    in-image pointer the table does not list; and a tampered table on the real extract (a location moved,
    a kind changed, an entry dropped or added) is refused;
  - --check-cache (what firmware_421.sh runs) passes on the 3GS cache and refuses a cache without the image;
  - firmware_421.sh --voice-control --dry-run skips the iPhone 4 firmware when the 3GS copy matches and
    fetches it when it does not; without --voice-control it does neither.
"""
import copy
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
os.environ.setdefault("LDID", "ldid")            # build_421.py would otherwise ask tool_paths.sh
os.environ.setdefault("LLVM_OBJDUMP", "llvm-objdump")
import build_421 as B  # noqa: E402
import standalone_dylib as S  # noqa: E402

VOTDIFF = os.environ.get("VOT421_VOTDIFF", os.path.join(os.path.dirname(ROOT), "votdiff"))
PLUGIN = "VoiceDial.vsplugin"
REL = "System/Library/VoiceServices/PlugIns/VoiceDial.vsplugin/VoiceDial"
SD = os.path.join(HERE, "standalone_dylib.py")
PASS = FAIL = SKIP = 0
VERBOSE = "-v" in sys.argv


def check(desc, ok, detail=""):
    global PASS, FAIL
    if ok:
        PASS += 1
        if VERBOSE:
            print("PASS: " + desc)
    else:
        FAIL += 1
        print("FAIL: " + desc + (f" ({detail})" if detail else ""))


def skip(desc):
    global SKIP
    SKIP += 1
    print("SKIP: " + desc)


def sha1(p):
    return hashlib.sha1(open(p, "rb").read()).hexdigest()


def cache(d):
    return os.path.join(VOTDIFF, d, "tmp_rootfs", "dyld_shared_cache_armv7")


def sd(*args):
    r = subprocess.run([sys.executable, "-I", SD] + list(args), capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def write_json(p, t):
    with open(p, "w") as f:
        json.dump(t, f)
    return p


def main():
    plug = B.VC["plugins"][PLUGIN]
    tpath = os.path.join(HERE, plug["fixup_table"])
    table = json.load(open(tpath))
    src = plug["caches"]

    # --- the table on its own
    check("table format", table.get("format") == S.TABLE_FORMAT)
    check("table image is VoiceDial", table["image"] == "/" + REL)
    check("table extract comes from the first cache", table["extract"]["from"] == src[0])
    check("table reference is the second cache", table["reference"]["from"] == src[1])
    check("table kinds are the known ones", set(table["fixups"]) == set(S.TABLE_KINDS))
    allo = [o for v in table["fixups"].values() for o in v]
    check("table offsets distinct, aligned, sorted per kind",
          len(allo) == len(set(allo)) and all(o % 4 == 0 for o in allo)
          and all(v == sorted(v) for v in table["fixups"].values()))
    check("build_421.py finds the table for VoiceDial only",
          B.fixup_table(REL) == tpath and B.fixup_table("System/Library/VoiceServices/PlugIns/iPod.vsplugin/iPod") is None)

    if not os.path.isfile(cache(src[0])):
        skip(f"everything that reads the caches: no {cache(src[0])}")
        return
    with tempfile.TemporaryDirectory() as td:
        ext0 = os.path.join(td, "x0", "VoiceDial")
        os.makedirs(os.path.dirname(ext0))
        S.extract_image(cache(src[0]), table["image"], ext0)
        check("3GS extract has the table's SHA-1", sha1(ext0) == table["extract"]["sha1"], sha1(ext0))

        # --- table path
        out_t = os.path.join(td, "VoiceDial.table")
        rc, log = sd("--table", tpath, "--a", ext0, "--cache-a", cache(src[0]), "--out", out_t)
        check("table path builds", rc == 0, log[-300:])
        check("table path gives the table's recorded result",
              rc == 0 and sha1(out_t) == table["result"]["standalone_sha1"])

        # --- two-copy path
        have_b = os.path.isfile(cache(src[1]))
        if have_b:
            ext1 = os.path.join(td, "x1", "VoiceDial")
            os.makedirs(os.path.dirname(ext1))
            S.extract_image(cache(src[1]), table["image"], ext1)
            out_2 = os.path.join(td, "VoiceDial.2copy")
            rc, log = sd("--a", ext0, "--b", ext1, "--cache-a", cache(src[0]), "--out", out_2)
            check("two-copy path builds", rc == 0, log[-300:])
            check("table path == two-copy path (byte-identical)",
                  rc == 0 and open(out_2, "rb").read() == open(out_t, "rb").read())
            # Regenerating the table from the two copies gives the committed table's fixups and result.
            regen = os.path.join(td, "regen.json")
            rc, log = sd("--a", ext0, "--b", ext1, "--cache-a", cache(src[0]), "--out", os.path.join(td, "r"),
                         "--write-table", regen, "--cache-b", cache(src[1]), "--image", table["image"],
                         "--sources", src[0], src[1])
            rt = json.load(open(regen)) if rc == 0 else {}
            check("regenerated table has the same fixups, shifts and result",
                  rc == 0 and all(rt.get(k) == table[k] for k in ("fixups", "dT", "dD", "result", "extract", "image")),
                  log[-300:])
        else:
            skip(f"two-copy comparisons: no {cache(src[1])}")

        # --- tampered extract: wrong SHA-1 -> refused
        tam = os.path.join(td, "tampered", "VoiceDial")
        os.makedirs(os.path.dirname(tam))
        A = S.Image(ext0)
        cstr = A.sect("__TEXT", "__cstring")
        raw = bytearray(A.raw)
        raw[cstr["off"] + 1] ^= 0x20  # one letter's case in a C string: not a fixup location
        open(tam, "wb").write(raw)
        rc, log = sd("--table", tpath, "--a", tam, "--cache-a", cache(src[0]), "--out", os.path.join(td, "o"))
        check("tampered extract (wrong SHA-1) refused with exit 3", rc == S.EXIT_TABLE_MISMATCH and "SHA-1" in log,
              log[-200:])
        check("refused table run writes no output", not os.path.exists(os.path.join(td, "o")))

        # --- SHA-1 check bypassed (table's SHA-1 = the tampered extract's): the validation alone
        kinds = {fo: k for k, v in table["fixups"].items() for fo in v}

        def bypass(desc, fo, value, expect):
            r2 = bytearray(A.raw)
            struct.pack_into("<I", r2, fo, value)
            p = os.path.join(td, "bypass", "VoiceDial")
            os.makedirs(os.path.dirname(p), exist_ok=True)
            open(p, "wb").write(r2)
            t2 = copy.deepcopy(table)
            t2["extract"]["sha1"] = hashlib.sha1(r2).hexdigest()
            rc, log = sd("--table", write_json(os.path.join(td, "t_bypass.json"), t2), "--a", p,
                         "--cache-a", cache(src[0]), "--out", os.path.join(td, "o"))
            check("hash matching, validation catches: " + desc,
                  rc == S.EXIT_TABLE_MISMATCH and expect in log and "SHA-1 is" not in log, log[-250:])

        T, D = A.seg["__TEXT"], A.seg["__DATA"]
        pt = table["fixups"]["ptr_to_TEXT"][0]
        pd = table["fixups"]["ptr_to_DATA"][0]
        tx = table["fixups"]["text_pc_delta"][0]
        bypass("a ptr_to_TEXT location holding a value outside the image", pt, 0x00001234, "does not hold a ptr_to_TEXT")
        bypass("a ptr_to_TEXT location holding a __DATA pointer", pt, D["vm"] + 8, "does not hold a ptr_to_TEXT")
        bypass("a ptr_to_DATA location holding a __TEXT pointer", pd, T["vm"] + 8, "does not hold a ptr_to_DATA")
        bypass("a text_pc_delta location holding 0", tx, 0, "does not hold a text_pc_delta")
        # an in-image pointer put where the table records nothing
        free = next(fo for fo in range(D["fo"] + D["fsz"] - 4, D["fo"], -4)
                    if fo not in kinds and A.sect_at(D["vm"] + fo - D["fo"]) is not None
                    and not (T["vm"] <= S.u32(A.raw, fo) < D["vm"] + D["vmsize"]))
        bypass("an in-image pointer the table does not list", free, T["vm"] + 0x100, "does not list")

        # --- tampered table on the real extract (SHA-1 matches)
        def bad_table(desc, mutate, expect):
            t2 = copy.deepcopy(table)
            mutate(t2)
            rc, log = sd("--table", write_json(os.path.join(td, "t_bad.json"), t2), "--a", ext0,
                         "--cache-a", cache(src[0]), "--out", os.path.join(td, "o"))
            check("tampered table refused: " + desc, rc == S.EXIT_TABLE_MISMATCH and expect in log, log[-250:])

        def move(t2):
            fx = t2["fixups"]["ptr_to_DATA"]
            fx[0] = free
        bad_table("a ptr_to_DATA location moved to another word", move, "does not hold a ptr_to_DATA")

        def rekind(t2):
            t2["fixups"]["ptr_to_TEXT"].remove(pt)
            t2["fixups"]["ptr_to_DATA"] = sorted(t2["fixups"]["ptr_to_DATA"] + [pt])
        bad_table("a ptr_to_TEXT entry relabelled ptr_to_DATA", rekind, "does not hold a ptr_to_DATA")

        bad_table("a ptr_to_TEXT entry dropped", lambda t2: t2["fixups"]["ptr_to_TEXT"].remove(pt), "does not list")
        bad_table("a bound_external entry dropped (caught by the result check)",
                  lambda t2: t2["fixups"]["bound_external"].pop(0), "result's SHA-1")
        bad_table("an entry added on a non-pointer word",
                  lambda t2: t2["fixups"]["ptr_to_TEXT"].append(free), "does not hold a ptr_to_TEXT")
        bad_table("an unknown kind", lambda t2: t2["fixups"].update(mystery=[free]), "unknown fixup kind")
        bad_table("a location outside __DATA", lambda t2: t2["fixups"]["ptr_to_DATA"].append(4), "not a distinct aligned")
        bad_table("a table without its extract record", lambda t2: t2.pop("extract"), "not a usable fixup table")
        garbled = os.path.join(td, "t_garbled.json")
        open(garbled, "w").write(open(tpath).read()[:500])
        rc, log = sd("--table", garbled, "--a", ext0, "--cache-a", cache(src[0]), "--out", os.path.join(td, "o"))
        check("tampered table refused: a truncated file", rc == S.EXIT_TABLE_MISMATCH and "not a usable" in log, log[-200:])

        # --- --check-cache, as firmware_421.sh runs it
        rc, log = sd("--table", tpath, "--check-cache", "--cache-a", cache(src[0]))
        check("--check-cache passes on the 3GS cache", rc == 0, log[-200:])
        other = cache("ipod3_4.2.1")
        if os.path.isfile(other):
            rc, log = sd("--table", tpath, "--check-cache", "--cache-a", other)
            check("--check-cache refuses a cache without VoiceDial (exit 3)", rc == S.EXIT_TABLE_MISMATCH, log[-200:])
        else:
            skip("--check-cache on a cache without VoiceDial: no iPod touch 3G cache")
        t2 = copy.deepcopy(table)
        t2["extract"]["sha1"] = "0" * 40
        badt = write_json(os.path.join(td, "t_wrong_sha.json"), t2)
        rc, log = sd("--table", badt, "--check-cache", "--cache-a", cache(src[0]))
        check("--check-cache refuses a table for another extract (exit 3)", rc == S.EXIT_TABLE_MISMATCH, log[-200:])

        # --- build_421.py's choice (cachedylib_standalone), in a temporary OUT and votdiff
        vd = os.path.join(td, "votdiff")
        for d in src:
            if os.path.isfile(cache(d)):
                os.makedirs(os.path.join(vd, d, "tmp_rootfs"))
                os.symlink(cache(d), os.path.join(vd, d, "tmp_rootfs", "dyld_shared_cache_armv7"))
        B.VOTDIFF, B.PY = vd, sys.executable
        saved_vc = B.VC

        def build(tbl, out_dir):
            B.OUT = os.path.join(td, out_dir)
            os.makedirs(os.path.join(B.OUT, "logs"))
            os.makedirs(os.path.join(B.OUT, "reports"))  # translate() makes it in a build
            vc = copy.deepcopy(saved_vc)
            vc["plugins"][PLUGIN]["fixup_table"] = tbl
            B.VC = vc
            log = os.path.join(B.OUT, "logs", "VoiceDial.log")
            open(log, "w").close()
            try:
                return B.cachedylib_standalone(REL, tuple(src), log), None
            except SystemExit as e:
                return (None, None), str(e)
            finally:
                B.VC = saved_vc

        (p, how), err = build(tpath, "out_table")
        check("build_421.py takes the table path with the committed table", how == "table" and p and
              sha1(p) == table["result"]["standalone_sha1"], f"{how} {err}")
        check("table path does not extract from the iPhone 4 cache",
              not os.path.exists(os.path.join(B.OUT, "decached", src[1])))
        if have_b:
            (p, how), err = build(badt, "out_fallback")
            check("build_421.py falls back to two caches when the table does not match", how == "two caches" and p
                  and sha1(p) == table["result"]["standalone_sha1"], f"{how} {err}")
        if have_b:  # the symlink in the temporary votdiff, not the cache
            os.unlink(os.path.join(vd, src[1], "tmp_rootfs", "dyld_shared_cache_armv7"))
        (p, how), err = build(badt, "out_nocache")
        check("fallback without the iPhone 4 cache stops and says how to get it",
              err is not None and src[1] in err and "firmware_421.sh --voice-control" in err, str(err))

        # --- firmware_421.sh: the iPhone 4 firmware only when the 3GS copy does not match (dry run, offline)
        fw = os.path.join(HERE, "firmware_421.sh")

        def fw_run(out, *extra):
            r = subprocess.run(["bash", fw, "--lik", os.path.join(td, "lik"), "--out", out, "--dry-run"] + list(extra),
                               capture_output=True, text=True)
            return r.returncode, r.stdout + r.stderr

        good = os.path.join(td, "fw_match")
        os.makedirs(os.path.join(good, "3gs_4.2.1", "tmp_rootfs"))
        os.symlink(cache(src[0]), os.path.join(good, "3gs_4.2.1", "tmp_rootfs", "dyld_shared_cache_armv7"))
        rc, log = fw_run(good, "--device", "iPhone1,2", "--voice-control")
        check("firmware_421.sh: 3GS copy matches -> no iPhone 4 firmware", rc == 0 and "is not needed" in log
              and "iPhone3,1" not in log, log[-300:])
        if os.path.isfile(other):
            bad = os.path.join(td, "fw_mismatch")
            os.makedirs(os.path.join(bad, "3gs_4.2.1", "tmp_rootfs"))
            os.symlink(other, os.path.join(bad, "3gs_4.2.1", "tmp_rootfs", "dyld_shared_cache_armv7"))
            rc, log = fw_run(bad, "--device", "iPhone1,2", "--voice-control")
            check("firmware_421.sh: 3GS copy does not match -> the iPhone 4 firmware is fetched",
                  rc == 0 and "does not match the stored fixup table" in log
                  and "Firmware: iPhone3,1 4.2.1" in log, log[-300:])
        rc, log = fw_run(good, "--device", "iPhone1,2")
        check("firmware_421.sh without --voice-control: no check, no iPhone 4 firmware",
              rc == 0 and "VoiceDial" not in log and "iPhone3,1" not in log)
        rc, log = fw_run(good, "--device", "iPod2,1", "--voice-control")
        check("firmware_421.sh --voice-control for the iPod touch 2G alone: no check, no iPhone 4 firmware",
              rc == 0 and "VoiceDial" not in log and "iPhone3,1" not in log)
        shutil.rmtree(vd, ignore_errors=True)


if __name__ == "__main__":
    main()
    print(f"{PASS} passed, {FAIL} failed" + (f", {SKIP} skipped" if SKIP else ""))
    sys.exit(1 if FAIL else 0)
