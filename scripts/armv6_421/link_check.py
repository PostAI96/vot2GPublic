#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that Mach-O binaries would link on a target iOS rootfs (VOT2G, 4.2.1 on ARMv6).

For every binary given:
  * every LC_LOAD_DYLIB / LC_LOAD_WEAK_DYLIB must exist in the target: a file in --rootfs, an image
    in the target's dyld shared cache, or a file in one of the --extra trees (what we install);
  * every bound symbol (bind, weak bind, lazy bind) must be exported by the library its two-level
    ordinal names (following re-exports), or, for flat/dynamic lookup, by some image in the target
    (host executables included);
    (flat lookups are checked against every image of the target's shared cache plus the dylibs in
    --extra: an over-approximation of what the host process has loaded);
  * every Objective-C selector the binary references (__objc_selrefs) is looked up in the method
    names of all target images (information only: accessibility bundles call host-app methods by
    name and guard many of them, so a missing selector is reported, not failed).

Exit status 1 when a library or a non-weak symbol is missing.
Usage: link_check.py --rootfs DIR --cache FILE [--extra DIR ...] [--json OUT] BIN...
"""
import argparse
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from inspect_dsc import DyldSharedCache  # noqa: E402
from macho_objc_dump import MachOImage  # noqa: E402

MH_MAGIC = 0xFEEDFACE


def is_macho(path):
    try:
        with open(path, "rb") as f:
            return struct.unpack("<I", f.read(4))[0] == MH_MAGIC
    except (OSError, struct.error):
        return False


class Target:
    def __init__(self, rootfs, cache, extras):
        self.rootfs = rootfs
        self.extras = extras
        self.dsc = DyldSharedCache(cache)
        self.cache = cache
        self.cache_f = open(cache, "rb")
        self.cache_paths = {im["path"] for im in self.dsc.images}
        self._img = {}
        self._methnames = None

    def locate(self, install_path):
        """-> (kind, where) or None. Extras win (they are what we install over the rootfs)."""
        rel = install_path.lstrip("/")
        for e in self.extras:
            p = os.path.join(e, rel)
            if os.path.isfile(p) and is_macho(p):
                return ("extra", p)
        p = os.path.join(self.rootfs, rel)
        if os.path.isfile(p) and is_macho(p):
            return ("rootfs", p)
        if install_path in self.cache_paths:
            return ("cache", install_path)
        return None

    def image(self, install_path):
        if install_path in self._img:
            return self._img[install_path]
        loc = self.locate(install_path)
        img = None
        if loc:
            kind, where = loc
            if kind == "cache":
                img = MachOImage(self.cache, dsc=self.dsc, image_path=where, shared_file=self.cache_f)
            else:
                img = MachOImage(where)
        self._img[install_path] = img
        return img

    def exports(self, install_path, depth=0):
        img = self.image(install_path)
        if img is None or depth > 8:
            return set()
        out = set(img.all_exported_symbols())
        for d in img.dylibs:
            if d["kind"] == "REEXPORT":
                out |= self.exports(d["path"], depth + 1)
        return out

    def flat_pool(self):
        if getattr(self, "_flat", None) is None:
            pool = set()
            for p in sorted(self.cache_paths):
                pool |= self.exports(p)
            for e in self.extras:
                for dp, _dn, fns in os.walk(e):
                    for fn in fns:
                        fp = os.path.join(dp, fn)
                        if not os.path.islink(fp) and is_macho(fp):
                            img = MachOImage(fp)
                            if img.id_dylib:
                                pool |= img.all_exported_symbols()
                            img.close()
            self._flat = pool
        return self._flat

    def all_methnames(self):
        if self._methnames is not None:
            return self._methnames
        names = set()
        for p in sorted(self.cache_paths):
            try:
                img = self.image(p)
                names |= split_cstrings(img.read_section_bytes("__TEXT", "__objc_methname"))
            except Exception:
                pass
        for top in [self.rootfs] + self.extras:
            for dp, _dn, fns in os.walk(top):
                for fn in fns:
                    fp = os.path.join(dp, fn)
                    if os.path.islink(fp) or not is_macho(fp):
                        continue
                    try:
                        img = MachOImage(fp)
                        names |= split_cstrings(img.read_section_bytes("__TEXT", "__objc_methname"))
                        img.close()
                    except Exception:
                        pass
        self._methnames = names
        return names


def split_cstrings(buf):
    if not buf:
        return set()
    return {s.decode("utf-8", "replace") for s in bytes(buf).split(b"\0") if s}


def selrefs(img):
    out = set()
    sec = img.sections.get(("__DATA", "__objc_selrefs"))
    if not sec:
        return out
    data = img.read_section_bytes("__DATA", "__objc_selrefs") or b""
    for i in range(0, len(data) - 3, 4):
        va = struct.unpack_from("<I", data, i)[0]
        try:
            out.add(img.read_cstring_va(va))
        except Exception:
            pass
    return out


def check_binary(tgt, path, host_hint=None, want_sel=True):
    img = MachOImage(path)
    res = {"binary": path, "missing_libs": [], "missing_syms": [], "missing_weak_syms": [],
           "libs": [], "nsyms": 0, "missing_selectors": [], "nselectors": 0}
    for d in img.dylibs:
        loc = tgt.locate(d["path"])
        res["libs"].append({"path": d["path"], "kind": d["kind"], "found": loc[0] if loc else None})
        if loc is None:
            res["missing_libs"].append(d["path"])
    flat_pool = None
    for lib_path, sym, weak in img.all_imported_symbols():
        res["nsyms"] += 1
        if lib_path.startswith("<"):
            if lib_path in ("<main-executable>", "<flat-namespace>", "<flat/dynamic>"):
                # Flat / dynamic lookup searches every image loaded in the host process. Approximation:
                # every image of the target's shared cache, every dylib we install (--extra) and the
                # --host images. (Over-approximates: an image counts even if the host never loads it.)
                if flat_pool is None:
                    flat_pool = tgt.flat_pool()
                    for d in img.dylibs:
                        flat_pool = flat_pool | tgt.exports(d["path"])
                    for h in host_hint or []:
                        flat_pool = flat_pool | tgt.exports(h)
                ok = sym in flat_pool
            else:
                ok = sym in tgt.exports(img.id_dylib or "")
        else:
            ok = sym in tgt.exports(lib_path)
        if not ok:
            (res["missing_weak_syms"] if weak else res["missing_syms"]).append(f"{lib_path}: {sym}")
    if want_sel:
        sels = selrefs(img)
        res["nselectors"] = len(sels)
        names = tgt.all_methnames() | split_cstrings(img.read_section_bytes("__TEXT", "__objc_methname"))
        res["missing_selectors"] = sorted(s for s in sels if s not in names)
    img.close()
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rootfs", required=True)
    ap.add_argument("--cache", required=True)
    ap.add_argument("--extra", action="append", default=[])
    ap.add_argument("--host", action="append", default=[],
                    help="install path of an image whose exports satisfy flat lookups (repeatable)")
    ap.add_argument("--no-selectors", action="store_true")
    ap.add_argument("--json")
    ap.add_argument("bins", nargs="+")
    a = ap.parse_args()
    tgt = Target(a.rootfs, a.cache, a.extra)
    results, bad = [], 0
    for b in a.bins:
        r = check_binary(tgt, b, a.host, not a.no_selectors)
        results.append(r)
        status = "OK" if not (r["missing_libs"] or r["missing_syms"]) else "FAIL"
        bad += status == "FAIL"
        print(f"{status} {b}: libs={len(r['libs'])} missing_libs={len(r['missing_libs'])} "
              f"symbols={r['nsyms']} missing={len(r['missing_syms'])} missing_weak={len(r['missing_weak_syms'])} "
              f"selectors={r['nselectors']} selectors_not_in_target={len(r['missing_selectors'])}")
        for m in r["missing_libs"]:
            print(f"   missing library: {m}")
        for m in r["missing_syms"][:40]:
            print(f"   missing symbol:  {m}")
        if len(r["missing_syms"]) > 40:
            print(f"   ... {len(r['missing_syms']) - 40} more")
    if a.json:
        with open(a.json, "w") as f:
            json.dump(results, f, indent=1)
    print(f"link_check: {len(results)} binaries, {bad} failing")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
