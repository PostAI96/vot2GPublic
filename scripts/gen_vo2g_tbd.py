#!/usr/bin/env python3
"""Generate an armv6 .tbd link stub in sdk/tbd_vo2g/ from a built armv6 Mach-O dylib."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_2g_tbds import fmt_version, read_dylib_versions, write_tbd
from macho_objc_dump import MachOImage

ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "sdk/tbd_vo2g")


def vo2g_tbd_out_path(install_name):
    rel = install_name.lstrip("/")
    if rel.endswith(".dylib"):
        rel = rel[:-6] + ".tbd"
    else:
        rel = rel + ".tbd"
    return os.path.join(OUT_DIR, rel)


def main():
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <built_armv6_dylib_path>", file=sys.stderr)
        sys.exit(1)

    dylib_path = sys.argv[1]
    with MachOImage(dylib_path) as img:
        install_name = img.id_dylib
        if not install_name:
            raise ValueError(f"{dylib_path} has no LC_ID_DYLIB")
        cur_ver, compat_ver = read_dylib_versions(img)
        reexports = [d["path"] for d in img.dylibs if d["kind"] == "REEXPORT"]
        syms = sorted(img.all_exported_symbols())

    out_path = vo2g_tbd_out_path(install_name)
    write_tbd(out_path, install_name, cur_ver, compat_ver, reexports, syms)
    print(f"Wrote {out_path} (install-name={install_name}, current={cur_ver}, compat={compat_ver}, symbols={len(syms)})")


if __name__ == "__main__":
    main()
