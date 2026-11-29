#!/usr/bin/env python3
"""Generate armv6 .tbd link stubs in sdk/tbd/ from 2G dyld_shared_cache_armv6."""

import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inspect_dsc import DyldSharedCache
from macho_objc_dump import MachOImage, LC_ID_DYLIB

# VO2G_ROOT: repo checkout (default: the folder above scripts/). VOT2G_TBD_OUT: output folder (default sdk/tbd).
ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DSC_2G = os.path.join(ROOT, "tmp_rootfs/2g_dyld_shared_cache_armv6")
OUT_DIR = os.environ.get("VOT2G_TBD_OUT", os.path.join(ROOT, "sdk/tbd"))


def fmt_version(v):
    return f"{(v >> 16) & 0xFFFF}.{(v >> 8) & 0xFF}.{v & 0xFF}"


def read_dylib_versions(img):
    pos = img.header_offset + 28
    hdr = img.read_at_offset(img.header_offset, 28)
    _, _, _, _, ncmds, _, _ = struct.unpack("<I2i4I", hdr)
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack("<2I", img.read_at_offset(pos, 8))
        if cmd == LC_ID_DYLIB:
            _, _, cur_ver, compat_ver = struct.unpack("<4I", img.read_at_offset(pos + 8, 16))
            return fmt_version(cur_ver), fmt_version(compat_ver)
        pos += cmdsize
    return "1.0.0", "1.0.0"


def yaml_quote(s):
    return "'" + s.replace("'", "''") + "'"


def tbd_out_path(install_name):
    rel = install_name.lstrip("/")
    if rel.endswith(".dylib"):
        rel = rel[:-6] + ".tbd"
    else:
        rel = rel + ".tbd"
    return os.path.join(OUT_DIR, rel)


def write_tbd(out_path, install_name, cur_ver, compat_ver, reexports, symbols):
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    lines = [
        "--- !tapi-tbd",
        "tbd-version:     4",
        "targets:         [ armv6-ios ]",
        f"install-name:    {yaml_quote(install_name)}",
        f"current-version: {cur_ver}",
        f"compatibility-version: {compat_ver}",
    ]
    if reexports:
        lines.append("reexported-libraries:")
        lines.append("  - targets: [ armv6-ios ]")
        lines.append("    libraries:")
        for r in reexports:
            lines.append(f"      - {yaml_quote(r)}")
    if symbols:
        lines.append("exports:")
        lines.append("  - targets: [ armv6-ios ]")
        lines.append("    symbols:")
        for s in symbols:
            lines.append(f"      - {yaml_quote(s)}")
    lines.append("...")
    with open(out_path, "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    dsc = DyldSharedCache(DSC_2G)
    sf = open(DSC_2G, "rb")
    count = 0

    for entry in dsc.images:
        cpath = entry["path"]
        with MachOImage(DSC_2G, dsc=dsc, image_path=cpath, shared_file=sf) as img:
            install_name = img.id_dylib or cpath
            cur_ver, compat_ver = read_dylib_versions(img)
            reexports = [d["path"] for d in img.dylibs if d["kind"] == "REEXPORT"]
            syms = sorted(img.all_exported_symbols())
            if cpath == "/usr/lib/libSystem.B.dylib" and "dyld_stub_binder" not in syms:
                syms = sorted(set(syms) | {"dyld_stub_binder"})

        out_path = tbd_out_path(cpath)
        write_tbd(out_path, install_name, cur_ver, compat_ver, reexports, syms)
        count += 1

        # Create convenience alias .tbd files if install_name differs or standard symlinks exist
        if install_name != cpath:
            alt_path = tbd_out_path(install_name)
            write_tbd(alt_path, install_name, cur_ver, compat_ver, reexports, syms)

    sf.close()

    # Create standard iPhoneOS 3.1.3 symlink aliases matching /usr/lib and IOKit
    aliases = [
        ("usr/lib/libSystem.tbd", "libSystem.B.tbd"),
        ("usr/lib/libobjc.tbd", "libobjc.A.tbd"),
        ("usr/lib/libicucore.tbd", "libicucore.A.tbd"),
        ("usr/lib/libsqlite3.0.tbd", "libsqlite3.tbd"),
        ("System/Library/Frameworks/IOKit.framework/IOKit.tbd", "Versions/A/IOKit.tbd"),
    ]
    for dst_rel, target in aliases:
        dst = os.path.join(OUT_DIR, dst_rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if os.path.lexists(dst):
            os.unlink(dst)
        os.symlink(target, dst)

    print(f"Generated {count} .tbd stubs in {OUT_DIR} (+ {len(aliases)} symlink aliases).")


if __name__ == "__main__":
    main()
