#!/usr/bin/env python3
"""Phase 2 analysis: generate 3GS headers, 2G dependency/symbol gap map, and 3GS vs 2G host diff."""

import glob
import os
import re
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inspect_dsc import DyldSharedCache
from macho_objc_dump import MachOImage

ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DSC_3GS = os.path.join(ROOT, "tmp_rootfs/3gs_dyld_shared_cache_armv7")
DSC_2G = os.path.join(ROOT, "tmp_rootfs/2g_dyld_shared_cache_armv6")
VOT_3GS = os.path.join(ROOT, "vot/3gs_3.1.3")
VOT_2G = os.path.join(ROOT, "vot/2g_3.1.3")
HDR_DIR = os.path.join(ROOT, "analysis/headers_3gs")

DYLIB_ALIASES = {
    "/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit": "/System/Library/Frameworks/IOKit.framework/IOKit",
    "/System/Library/Frameworks/IOKit.framework/IOKit": "/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit",
    "/usr/lib/libSystem.dylib": "/usr/lib/libSystem.B.dylib",
    "/usr/lib/libobjc.dylib": "/usr/lib/libobjc.A.dylib",
    "/usr/lib/libicucore.dylib": "/usr/lib/libicucore.A.dylib",
    "/usr/lib/libsqlite3.0.dylib": "/usr/lib/libsqlite3.dylib",
}


def build_cache_index(dsc_path):
    """Load all MachOImage objects from a dyld_shared_cache and index exports + re-exports."""
    dsc = DyldSharedCache(dsc_path)
    shared_f = open(dsc_path, "rb")
    images = {}
    for entry in dsc.images:
        p = entry["path"]
        images[p] = MachOImage(dsc_path, dsc=dsc, image_path=p, shared_file=shared_f)

    # Map normalized / alias paths too
    path_lookup = {}
    for p, img in images.items():
        path_lookup[p] = img
        if img.id_dylib:
            path_lookup[img.id_dylib] = img
        if p in DYLIB_ALIASES:
            path_lookup[DYLIB_ALIASES[p]] = img

    # Compute effective exports including LC_REEXPORT_DYLIB chains
    effective_exports = {}

    def get_exports(p, seen=None):
        if p in effective_exports:
            return effective_exports[p]
        if seen is None:
            seen = set()
        img = path_lookup.get(p)
        if img is None or img.image_path in seen:
            return set()
        seen.add(img.image_path)
        syms = set(img.all_exported_symbols())
        for d in img.dylibs:
            if d["kind"] == "REEXPORT":
                syms |= get_exports(d["path"], seen)
        effective_exports[p] = syms
        effective_exports[img.image_path] = syms
        return syms

    global_exports = {}
    for p in list(images.keys()):
        syms = get_exports(p)
        for s in syms:
            global_exports.setdefault(s, set()).add(p)

    return dsc, images, path_lookup, effective_exports, global_exports


def resolve_2g_exports(lib_path, path_lookup_2g, effective_exports_2g):
    if lib_path in effective_exports_2g:
        return effective_exports_2g[lib_path]
    alt = DYLIB_ALIASES.get(lib_path)
    if alt and alt in effective_exports_2g:
        return effective_exports_2g[alt]
    # Basename match fallback
    base = os.path.basename(lib_path)
    for k, v in effective_exports_2g.items():
        if os.path.basename(k) == base:
            return v
    return None


def extract_cfstrings(img):
    """Extract string values from __DATA,__cfstring by reading its CFString struct pointers."""
    raw = img.read_section_bytes("__DATA", "__cfstring")
    if not raw:
        return []
    out = []
    # 32-bit CFString constant struct: isa(4), info(4), data_ptr(4), length(4) = 16 bytes
    for off in range(0, len(raw) - 15, 16):
        isa, info, data_ptr, length = struct.unpack_from("<4I", raw, off)
        # Skip UTF-16 CFStrings (info & 0x0790) or read ASCII/UTF-8 cstrings
        if data_ptr and length < 4096:
            s = img.read_cstring_va(data_ptr, max_len=length + 1)
            if s:
                out.append(s)
    return out


def dump_headers(images_3gs):
    os.makedirs(HDR_DIR, exist_ok=True)
    cache_targets = {
        "AXRuntime.h": "/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime",
        "ScreenReaderCore.h": "/System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore",
        "UIAccessibility.h": "/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility",
        "VoiceServices.h": "/System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices",
        "VoiceDial.h": "/System/Library/VoiceServices/PlugIns/VoiceDial.vsplugin/VoiceDial",
        "iPod.h": "/System/Library/VoiceServices/PlugIns/iPod.vsplugin/iPod",
    }
    for fname, cpath in cache_targets.items():
        with open(os.path.join(HDR_DIR, fname), "w") as f:
            f.write(images_3gs[cpath].format_headers())

    libax = images_3gs["/usr/lib/libAccessibility.dylib"]
    with open(os.path.join(HDR_DIR, "libAccessibility_exports.txt"), "w") as f:
        f.write("// Exported symbols from /usr/lib/libAccessibility.dylib\n")
        for s in sorted(libax.all_exported_symbols()):
            f.write(s + "\n")

    standalone_targets = {
        "vot.h": VOT_3GS + "/System/Library/CoreServices/VoiceOverTouch.app/vot",
        "voiced.h": VOT_3GS + "/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced",
        "AccessibilitySettingsLoader.h": VOT_3GS + "/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader",
        "AccessibilitySettings.h": VOT_3GS + "/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings",
        "ZoomTouch.h": VOT_3GS + "/System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch",
        "UIKit_axbundle.h": VOT_3GS + "/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit",
        "SpringBoard_axbundle.h": VOT_3GS + "/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard",
        "Base_vsplugin.h": VOT_3GS + "/System/Library/VoiceServices/PlugIns/Base.vsplugin/Base",
    }
    for fname, bpath in standalone_targets.items():
        with MachOImage(bpath) as img:
            with open(os.path.join(HDR_DIR, fname), "w") as f:
                f.write(img.format_headers())

    # Index all 45 .axbundle binaries
    ax_paths = sorted(glob.glob(VOT_3GS + "/System/Library/AccessibilityBundles/*.axbundle/*"))
    ax_machos = []
    for p in ax_paths:
        if os.path.isfile(p) and not os.path.islink(p):
            with open(p, "rb") as tf:
                if tf.read(4) == b"\xce\xfa\xed\xfe":
                    ax_machos.append(p)

    idx_lines = [f"Total .axbundle Mach-O binaries: {len(ax_machos)}\n"]
    for p in ax_machos:
        rel = os.path.relpath(p, VOT_3GS)
        with MachOImage(p) as img:
            meta = img.parse_objc()
            cls_names = [c["name"] for c in meta["classes"]]
            cat_names = [f"{c['class_name']}({c['name']})" for c in meta["categories"]]
            mcount = sum(len(c["class_methods"]) + len(c["instance_methods"]) for c in meta["classes"]) + sum(
                len(c["class_methods"]) + len(c["instance_methods"]) for c in meta["categories"]
            )
            idx_lines.append(f"=== /{rel} ===")
            idx_lines.append(f"  Classes ({len(cls_names)}): {', '.join(cls_names)}")
            idx_lines.append(f"  Categories ({len(cat_names)}): {', '.join(cat_names)}")
            idx_lines.append(f"  Total ObjC methods: {mcount}")
            idx_lines.append("  Dylibs:")
            for d in img.dylibs:
                idx_lines.append(f"    [{d['kind']}] {d['path']}")
            idx_lines.append("")

    with open(os.path.join(HDR_DIR, "all_axbundles_index.txt"), "w") as f:
        f.write("\n".join(idx_lines))
    return ax_machos


def generate_dependency_map(images_3gs, path_lookup_2g, effective_exports_2g, global_exports_2g, ax_machos):
    missing_3gs_stack_libs = {
        "/usr/lib/libAccessibility.dylib",
        "/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime",
        "/System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore",
        "/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility",
        "/System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices",
    }
    stack_exports = {}
    for p in missing_3gs_stack_libs:
        stack_exports[p] = images_3gs[p].all_exported_symbols()

    # Components to analyze
    components = []
    for p in sorted(missing_3gs_stack_libs):
        components.append((p, images_3gs[p]))
    for p in [
        "/System/Library/VoiceServices/PlugIns/VoiceDial.vsplugin/VoiceDial",
        "/System/Library/VoiceServices/PlugIns/iPod.vsplugin/iPod",
    ]:
        components.append((p, images_3gs[p]))

    standalone = [
        ("/System/Library/CoreServices/VoiceOverTouch.app/vot", VOT_3GS + "/System/Library/CoreServices/VoiceOverTouch.app/vot"),
        ("/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced", VOT_3GS + "/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced"),
        ("/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader", VOT_3GS + "/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader"),
        ("/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings", VOT_3GS + "/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"),
        ("/System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch", VOT_3GS + "/System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch"),
        ("/System/Library/VoiceServices/PlugIns/Base.vsplugin/Base", VOT_3GS + "/System/Library/VoiceServices/PlugIns/Base.vsplugin/Base"),
    ]
    opened = []
    for label, fp in standalone:
        im = MachOImage(fp)
        opened.append(im)
        components.append((label, im))
    for fp in ax_machos:
        label = "/" + os.path.relpath(fp, VOT_3GS)
        im = MachOImage(fp)
        opened.append(im)
        components.append((label, im))

    # Also check 2G SpringBoard exports for <main-executable> symbols if any
    sb_2g = MachOImage(VOT_2G + "/System/Library/CoreServices/SpringBoard.app/SpringBoard")
    sb_2g_exports = sb_2g.all_exported_symbols()
    sb_2g.close()

    shared_framework_gaps = []   # (component, target_lib, sym, weak, found_elsewhere_on_2g)
    stack_gaps = []              # (component, target_lib, sym, weak)
    other_missing_dylib_syms = []
    plugin_cross_refs = []

    lines = [
        "======================================================================",
        "PHASE 2 DEPENDENCY MAP & 2G SYMBOL GAP ANALYSIS",
        "======================================================================",
        "",
    ]

    for comp_name, img in components:
        lines.append(f"### {comp_name}")
        lines.append("Linked dylibs:")
        for d in img.dylibs:
            dp = d["path"]
            on_2g = resolve_2g_exports(dp, path_lookup_2g, effective_exports_2g) is not None
            tag = "[PRESENT ON 2G]" if on_2g else "[MISSING ON 2G]"
            lines.append(f"  - ({d['kind']}) {dp}  {tag}")

        imports = img.all_imported_symbols()
        missing_stack = []
        missing_shared = []
        missing_other = []

        for lib_path, sym, is_weak in imports:
            if lib_path in missing_3gs_stack_libs:
                in_3gs_lib = sym in stack_exports[lib_path]
                missing_stack.append((lib_path, sym, is_weak, in_3gs_lib))
                stack_gaps.append((comp_name, lib_path, sym, is_weak))
            elif lib_path == "<flat/dynamic>" or lib_path == "<flat-namespace>":
                if sym not in global_exports_2g and sym not in sb_2g_exports:
                    found_in_stack = [k for k, v in stack_exports.items() if sym in v]
                    if found_in_stack:
                        missing_stack.append((found_in_stack[0], sym, is_weak, True))
                    else:
                        missing_shared.append((lib_path, sym, is_weak, []))
                        shared_framework_gaps.append((comp_name, lib_path, sym, is_weak, []))
            elif lib_path == "<main-executable>":
                if sym not in sb_2g_exports and sym not in global_exports_2g:
                    missing_shared.append((lib_path, sym, is_weak, []))
                    shared_framework_gaps.append((comp_name, lib_path, sym, is_weak, []))
            else:
                exp_2g = resolve_2g_exports(lib_path, path_lookup_2g, effective_exports_2g)
                if exp_2g is None:
                    missing_other.append((lib_path, sym, is_weak))
                    other_missing_dylib_syms.append((comp_name, lib_path, sym, is_weak))
                else:
                    if sym not in exp_2g:
                        elsewhere = sorted(global_exports_2g.get(sym, set()))
                        missing_shared.append((lib_path, sym, is_weak, elsewhere))
                        shared_framework_gaps.append((comp_name, lib_path, sym, is_weak, elsewhere))

        lines.append(f"Total unique imported symbols: {len(imports)}")
        lines.append(f"  - From 3GS-only AX/VS stack libs: {len(missing_stack)}")
        lines.append(f"  - Missing from 2G-present shared frameworks: {len(missing_shared)}")
        if missing_other:
            lines.append(f"  - From other 3GS-only dylibs: {len(missing_other)}")
        for lib_path, sym, is_weak, elsewhere in missing_shared:
            w = " [WEAK]" if is_weak else ""
            ew = f" (note: exported on 2G by {elsewhere})" if elsewhere else ""
            lines.append(f"      MISSING IN 2G {lib_path}: {sym}{w}{ew}")
        for lib_path, sym, is_weak in missing_other:
            w = " [WEAK]" if is_weak else ""
            lines.append(f"      FROM OTHER 3GS LIB {lib_path}: {sym}{w}")

        # Check strings/dylibs for VoiceDial, iPod, Base.vsplugin, ZoomTouch
        strs = img.extract_strings()
        for pat in ("VoiceDial", "iPod.vsplugin", "Base.vsplugin", "ZoomTouch", "SportsTrainer"):
            hits = [s for s in strs if pat.lower() in s.lower()]
            if hits:
                plugin_cross_refs.append((comp_name, pat, hits[:8]))
        lines.append("")

    for im in opened:
        im.close()

    # Summary sections at top/bottom
    summary = [
        "======================================================================",
        "SUMMARY OF GAPS IN 2G SHARED SYSTEM FRAMEWORKS",
        "======================================================================",
        f"Total symbol gaps in frameworks that ALREADY exist on 2G: {len(shared_framework_gaps)}",
        "",
    ]
    by_target = {}
    for comp, tlib, sym, weak, ew in shared_framework_gaps:
        by_target.setdefault(tlib, []).append((comp, sym, weak, ew))
    for tlib in sorted(by_target):
        summary.append(f"Target 2G library: {tlib} ({len(by_target[tlib])} missing symbol references)")
        unique_syms = {}
        for comp, sym, weak, ew in by_target[tlib]:
            unique_syms.setdefault(sym, []).append((comp, weak, ew))
        for sym in sorted(unique_syms):
            refs = unique_syms[sym]
            comps = ", ".join(os.path.basename(r[0]) + (" [WEAK]" if r[1] else "") for r in refs)
            ew = refs[0][2]
            ew_s = f" | present elsewhere on 2G in {ew}" if ew else ""
            summary.append(f"  - {sym}  <- used by: {comps}{ew_s}")
        summary.append("")

    summary.append("=== SEPARABILITY CHECK (VoiceDial / iPod / Base.vsplugin / ZoomTouch references) ===")
    if not plugin_cross_refs:
        summary.append("  No cross-references found.")
    else:
        for comp, pat, hits in plugin_cross_refs:
            summary.append(f"  {comp} mentions {pat!r}: {hits}")
    summary.append("")

    out_path = os.path.join(ROOT, "analysis/phase2_dependency_map.txt")
    with open(out_path, "w") as f:
        f.write("\n".join(summary + lines) + "\n")
    return len(shared_framework_gaps), by_target, plugin_cross_refs


def diff_objc_images(name, img3, img2, include_method_diffs=True):
    """Compare ObjC classes, categories, dylibs, exports, and AX strings between 3GS and 2G."""
    out = [f"======================================================================", f"HOST DIFF: {name}", f"======================================================================"]
    d3 = {d["path"] for d in img3.dylibs}
    d2 = {d["path"] for d in img2.dylibs}
    out.append(f"Linked dylibs: 3GS={len(d3)}, 2G={len(d2)}, 3GS-only={sorted(d3 - d2)}, 2G-only={sorted(d2 - d3)}")

    e3 = img3.all_exported_symbols()
    e2 = img2.all_exported_symbols()
    e3_only = sorted(e3 - e2)
    e2_only = sorted(e2 - e3)
    out.append(f"Exports: 3GS={len(e3)}, 2G={len(e2)}, 3GS-only={len(e3_only)}, 2G-only={len(e2_only)}")
    if e3_only:
        out.append("  Exports 3GS-only (up to 150):")
        for s in e3_only[:150]:
            out.append(f"    + {s}")
    if e2_only:
        out.append("  Exports 2G-only (up to 100):")
        for s in e2_only[:100]:
            out.append(f"    - {s}")

    m3 = img3.parse_objc()
    m2 = img2.parse_objc()
    c3 = {c["name"]: c for c in m3["classes"]}
    c2 = {c["name"]: c for c in m2["classes"]}
    c3_only = sorted(set(c3) - set(c2))
    c2_only = sorted(set(c2) - set(c3))
    out.append(f"ObjC classes: 3GS={len(c3)}, 2G={len(c2)}, 3GS-only={len(c3_only)}, 2G-only={len(c2_only)}")
    if c3_only:
        out.append("  Classes 3GS-only: " + ", ".join(c3_only))
    if c2_only:
        out.append("  Classes 2G-only: " + ", ".join(c2_only))

    cat3 = {f"{c['class_name']}({c['name']})": c for c in m3["categories"]}
    cat2 = {f"{c['class_name']}({c['name']})": c for c in m2["categories"]}
    cat3_only = sorted(set(cat3) - set(cat2))
    cat2_only = sorted(set(cat2) - set(cat3))
    out.append(f"ObjC categories: 3GS={len(cat3)}, 2G={len(cat2)}, 3GS-only={len(cat3_only)}, 2G-only={len(cat2_only)}")
    if cat3_only:
        out.append("  Categories 3GS-only: " + ", ".join(cat3_only))
    if cat2_only:
        out.append("  Categories 2G-only: " + ", ".join(cat2_only))

    # Method diffs on shared classes & categories
    changed_classes = []
    for cname in sorted(set(c3) & set(c2)):
        s3 = {f"+{m['name']}" for m in c3[cname]["class_methods"]} | {f"-{m['name']}" for m in c3[cname]["instance_methods"]}
        s2 = {f"+{m['name']}" for m in c2[cname]["class_methods"]} | {f"-{m['name']}" for m in c2[cname]["instance_methods"]}
        add = sorted(s3 - s2)
        rem = sorted(s2 - s3)
        if add or rem:
            changed_classes.append((cname, add, rem))
    out.append(f"Shared ObjC classes with method changes: {len(changed_classes)}")
    if include_method_diffs:
        for cname, add, rem in changed_classes:
            out.append(f"  {cname}: +{len(add)} -{len(rem)}")
            for m in add[:40]:
                out.append(f"    + {m}")
            for m in rem[:40]:
                out.append(f"    - {m}")

    # Check accessibility / VoiceOver strings in __cstring and __cfstring
    kw = re.compile(r"accessibility|voiceover|axruntime|zoomtouch|voiceservices|voiced|screenreader|assistive|tripleclick|whiteonblack|monoaudio", re.I)
    s3_all = set(img3.extract_strings()) | set(extract_cfstrings(img3))
    s2_all = set(img2.extract_strings()) | set(extract_cfstrings(img2))
    ax3 = sorted(s for s in s3_all if kw.search(s))
    ax2 = sorted(s for s in s2_all if kw.search(s))
    ax_only3 = sorted(set(ax3) - set(ax2))
    ax_only2 = sorted(set(ax2) - set(ax3))
    out.append(f"AX/VoiceOver strings: 3GS={len(ax3)}, 2G={len(ax2)}, 3GS-only={len(ax_only3)}, 2G-only={len(ax_only2)}")
    out.append("  Strings in BOTH 3GS and 2G (sample/all up to 80):")
    for s in sorted(set(ax3) & set(ax2))[:80]:
        out.append(f"    [BOTH] {s}")
    if ax_only3:
        out.append("  Strings ONLY in 3GS:")
        for s in ax_only3[:80]:
            out.append(f"    [3GS-ONLY] {s}")
    if ax_only2:
        out.append("  Strings ONLY in 2G:")
        for s in ax_only2[:80]:
            out.append(f"    [2G-ONLY] {s}")
    out.append("")
    return out


def generate_host_diff(images_3gs, images_2g):
    out = [
        "======================================================================",
        "PHASE 2 HOST & SYSTEM FRAMEWORK DIFF (3GS vs 2G iPhone OS 3.1.3 7E18)",
        "======================================================================",
        "",
    ]
    # Plists
    for label, ppath in [
        ("2G M68AP.plist", VOT_2G + "/System/Library/CoreServices/SpringBoard.app/M68AP.plist"),
        ("3GS N88AP.plist", VOT_3GS + "/System/Library/CoreServices/SpringBoard.app/N88AP.plist"),
        ("2G General.plist", VOT_2G + "/Applications/Preferences.app/General.plist"),
        ("3GS General.plist", VOT_3GS + "/Applications/Preferences.app/General.plist"),
    ]:
        p = subprocess.run(["plutil", "-p", ppath], capture_output=True, text=True)
        out.append(f"=== {label} ===")
        out.append(p.stdout.strip())
        out.append("")

    # Host standalone binaries
    for label, rel in [
        ("SpringBoard.app/SpringBoard", "/System/Library/CoreServices/SpringBoard.app/SpringBoard"),
        ("Preferences.app/Preferences", "/Applications/Preferences.app/Preferences"),
    ]:
        with MachOImage(VOT_3GS + rel) as im3, MachOImage(VOT_2G + rel) as im2:
            out.extend(diff_objc_images(label, im3, im2, include_method_diffs=True))

    # Shared-cache host frameworks
    cache_pairs = [
        ("UIKit", "/System/Library/Frameworks/UIKit.framework/UIKit"),
        ("Preferences.framework", "/System/Library/PrivateFrameworks/Preferences.framework/Preferences"),
        ("GraphicsServices", "/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices"),
        ("SpringBoardServices", "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices"),
        ("AppSupport", "/System/Library/PrivateFrameworks/AppSupport.framework/AppSupport"),
        ("WebCore", "/System/Library/PrivateFrameworks/WebCore.framework/WebCore"),
        ("WebKit", "/System/Library/PrivateFrameworks/WebKit.framework/WebKit"),
    ]
    for label, cpath in cache_pairs:
        out.extend(diff_objc_images(label, images_3gs[cpath], images_2g[cpath], include_method_diffs=True))

    out_path = os.path.join(ROOT, "analysis/phase2_host_diff.txt")
    with open(out_path, "w") as f:
        f.write("\n".join(out) + "\n")


def main():
    print("Indexing 3GS and 2G shared caches...")
    _, images_3gs, _, _, _ = build_cache_index(DSC_3GS)
    _, images_2g, path_lookup_2g, effective_exports_2g, global_exports_2g = build_cache_index(DSC_2G)

    print("Dumping 3GS ObjC headers...")
    ax_machos = dump_headers(images_3gs)

    print("Building dependency map and 2G symbol gap report...")
    n_gaps, by_target, _ = generate_dependency_map(
        images_3gs, path_lookup_2g, effective_exports_2g, global_exports_2g, ax_machos
    )

    print("Generating 3GS vs 2G host diff...")
    generate_host_diff(images_3gs, images_2g)

    print(f"Done. Shared-framework symbol gaps on 2G: {n_gaps} across {len(by_target)} target libs.")
    for tlib, items in sorted(by_target.items()):
        uniq = sorted({x[1] for x in items})
        print(f"  {tlib}: {len(uniq)} unique symbols -> {uniq[:10]}")


if __name__ == "__main__":
    main()
