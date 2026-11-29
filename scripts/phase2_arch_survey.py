#!/usr/bin/env python3
"""Phase 2 architecture and instruction survey (ARMv7, Thumb-2, NEON, VFPv3, VFPv2) across 3GS VoiceOver binaries."""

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
VOT_3GS = os.path.join(ROOT, "vot/3gs_3.1.3")
TMP_TEXT = os.path.join(ROOT, "tmp_rootfs/extracted_text")
from vo2g_paths import llvm_objdump  # noqa: E402 (scripts/ is on sys.path above)
LLVM_OBJDUMP = llvm_objdump()

NEON_MNEMONICS = {
    "vld1", "vst1", "vld2", "vst2", "vld3", "vst3", "vld4", "vst4",
    "vext", "vtbl", "vtbx", "vzip", "vuzp", "vtrn", "vrev16", "vrev32", "vrev64",
    "vqadd", "vqsub", "vqabs", "vqneg", "vqdmulh", "vqrdmulh", "vqdmull", "vqdmlal", "vqdmlsl",
    "vpadd", "vpaddl", "vpadal", "vpmax", "vpmin", "vhadd", "vhsub", "vrhadd",
    "vshl", "vshr", "vsra", "vrshr", "vrsra", "vsli", "vsri", "vqshl", "vqrshl",
    "vqshlu", "vshll", "vshrn", "vrshrn", "vqshrn", "vqrshrn", "vqshrun", "vqrshrun",
    "vmovn", "vqmovn", "vqmovun", "vmovl", "vabal", "vabdl", "vaba", "vabd",
    "vmull", "vmlal", "vmlsl", "vceq", "vcge", "vcgt", "vcle", "vclt", "vcnt",
    "vbsl", "vbit", "vbif", "vorr", "vand", "veor", "vorn", "vbic", "vmvn",
    "vrecpe", "vrsqrte", "vrecps", "vrsqrts", "vdup", "vswp",
}
SIMD_SUFFIX_RE = re.compile(r"\.(i8|i16|i32|i64|s8|s16|s32|s64|u8|u16|u32|u64|p8|p16|8|16|32|64)\b")
QREG_RE = re.compile(r"\bq(?:[0-9]|1[0-5])\b")
D16_31_RE = re.compile(r"\bd(?:1[6-9]|2[0-9]|3[0-1])\b")
VFPV2_REG_RE = re.compile(r"\b(?:s(?:[0-9]|[12][0-9]|3[01])|d(?:[0-9]|1[0-5]))\b")
IMM_HASH_RE = re.compile(r"#")
ARMV7_INT_MNEMONICS = {
    "movw", "movt", "sdiv", "udiv", "bfi", "bfc", "ubfx", "sbfx",
    "rbit", "dmb", "dsb", "isb", "cbz", "cbnz", "tbb", "tbh", "orn",
    "mls", "udiv", "sdiv", "pli", "clrex", "yield", "wfe", "wfi", "sev",
}
IT_RE = re.compile(r"^it[te]{0,3}$")
LINE_RE = re.compile(r"^\s*([0-9a-fA-F]+):\s+([0-9a-fA-F ]+?)\s{2,}(.+)$")
PC_LIT_RE = re.compile(r"\[pc(?:,\s*#-?0x[0-9a-fA-F]+)?\]\s*@\s*0x([0-9a-fA-F]+)")
BLX_IMM_RE = re.compile(r"^0x([0-9a-fA-F]+)\b")


def classify_instruction(mnem, ops):
    base_mnem = mnem.split(".")[0].lower()
    full_mnem = mnem.lower()
    is_vfp = base_mnem.startswith("v") or base_mnem in ("fldd", "flds", "fstd", "fsts", "fmrx", "fmxr")

    # NEON check: q-registers, NEON-only mnemonics, or SIMD integer/vector suffixes (excluding scalar VFPv2 vcvt)
    if base_mnem in NEON_MNEMONICS or QREG_RE.search(ops):
        return "neon"
    if base_mnem == "vcvt" or (base_mnem.startswith("vcvt") and len(base_mnem) == 6 and base_mnem[4:] in ("eq", "ne", "cs", "hs", "cc", "lo", "mi", "pl", "vs", "vc", "hi", "ls", "ge", "lt", "gt", "le")):
        # Scalar VFP vcvt between f32/f64 and s32/u32 without #imm is VFPv2 (fsitos/ftosis/etc.)
        if D16_31_RE.search(ops):
            return "vfpv3"
        if IMM_HASH_RE.search(ops) or ".f16" in full_mnem:
            return "vfpv3"
        return "vfpv2"
    if SIMD_SUFFIX_RE.search(full_mnem) and not full_mnem.startswith(("vldr", "vstr", "vpush", "vpop", "vstm", "vldm")):
        if base_mnem != "vmov" or QREG_RE.search(ops) or re.search(r"\.(i|s|u|p)\d+", full_mnem):
            return "neon"

    # VFPv3-only check: d16-d31, or vmov.f32/f64 with immediate, or vcvt fixed-point
    if is_vfp:
        if D16_31_RE.search(ops):
            return "vfpv3"
        if base_mnem == "vmov" and (".f32" in full_mnem or ".f64" in full_mnem) and IMM_HASH_RE.search(ops):
            return "vfpv3"
        if VFPV2_REG_RE.search(ops) or base_mnem in ("vmrs", "vmsr", "fmrx", "fmxr"):
            return "vfpv2"
        return "vfpv2"

    # ARMv7 integer / Thumb-2 check
    if base_mnem in ARMV7_INT_MNEMONICS or IT_RE.match(base_mnem) or full_mnem.endswith(".w"):
        return "armv7_int"

    return "base"


def analyze_disasm_lines(lines, text_start, text_end, skip_before=0):
    """Parse llvm-objdump lines, ignoring literal pool targets and prologue before skip_before."""
    parsed = []
    lit_addrs = set()
    blx_targets = set()

    for line in lines:
        m = LINE_RE.match(line)
        if not m:
            continue
        addr = int(m.group(1), 16)
        if addr < skip_before or addr >= text_end:
            continue
        hex_bytes = m.group(2).strip()
        rest = m.group(3).split("@")[0].strip()
        full_rest = m.group(3)
        parts = rest.split(None, 1)
        mnem = parts[0] if parts else ""
        ops = parts[1] if len(parts) > 1 else ""

        # Track literal pool targets referenced by [pc, ...] @ 0x...
        pm = PC_LIT_RE.search(full_rest)
        if pm and mnem.lower().startswith(("ldr", "vldr")):
            lit_addr = int(pm.group(1), 16)
            lit_addrs.add(lit_addr)
            lit_addrs.add(lit_addr + 2)
            if mnem.lower().startswith("vldr") and (".64" in mnem.lower() or re.search(r"\bd\d+", ops)):
                lit_addrs.add(lit_addr + 4)
                lit_addrs.add(lit_addr + 6)

        if mnem.lower() in ("blx", "blx.w"):
            bm = BLX_IMM_RE.match(ops.strip())
            if bm:
                tgt = int(bm.group(1), 16)
                if text_start <= tgt < text_end:
                    blx_targets.add(tgt)

        n_bytes = sum(len(tok) // 2 for tok in hex_bytes.split())
        parsed.append((addr, n_bytes, hex_bytes, mnem, ops, line.rstrip()))

    stats = {
        "total_insns": 0,
        "thumb16": 0,
        "thumb32": 0,
        "arm32": 0,
        "neon": 0,
        "vfpv3": 0,
        "vfpv2": 0,
        "armv7_int": 0,
        "unknown": 0,
        "lit_words_skipped": len(lit_addrs),
        "intra_text_blx_targets": sorted(blx_targets),
        "neon_samples": [],
        "vfpv3_samples": [],
    }

    for addr, n_bytes, hex_bytes, mnem, ops, raw_line in parsed:
        if addr in lit_addrs:
            continue
        if mnem == "<unknown>":
            stats["unknown"] += 1
            continue
        stats["total_insns"] += 1
        if n_bytes == 2:
            stats["thumb16"] += 1
        elif n_bytes == 4:
            if " " in hex_bytes:
                stats["thumb32"] += 1
            else:
                stats["arm32"] += 1

        cat = classify_instruction(mnem, ops)
        if cat == "neon":
            stats["neon"] += 1
            if len(stats["neon_samples"]) < 40:
                stats["neon_samples"].append(raw_line)
        elif cat == "vfpv3":
            stats["vfpv3"] += 1
            if len(stats["vfpv3_samples"]) < 40:
                stats["vfpv3_samples"].append(raw_line)
        elif cat == "vfpv2":
            stats["vfpv2"] += 1
        elif cat == "armv7_int":
            stats["armv7_int"] += 1
            if n_bytes == 4 and " " in hex_bytes:
                pass
        # Also count all 32-bit Thumb-2 encodings (even mov.w / ldr.w without suffix)
    return stats


def find_thumb_start_standalone(img):
    """Determine where Thumb code begins (after ARM crt0/dyld_stub_binding_helper in EXECUTE binaries)."""
    sec = img.sections.get(("__TEXT", "__text"))
    if not sec:
        return 0, 0
    start = sec["addr"]
    end = start + sec["size"]
    meta = img.parse_objc()
    imps = [m["imp"] for c in meta["classes"] for m in (c["class_methods"] + c["instance_methods"])]
    imps += [m["imp"] for c in meta["categories"] for m in (c["class_methods"] + c["instance_methods"])]
    thumb_imps = sorted((x & ~1) for x in imps if x & 1)
    if img.filetype == 0x2:  # MH_EXECUTE
        # crt0 start + dyld_stub_binding_helper is typically 0x78 bytes (or scan for bx r12 = 0xe12fff1c)
        raw = img.read_section_bytes("__TEXT", "__text")
        bx_off = raw[:0x200].find(b"\x1c\xff\x2f\xe1")
        if bx_off != -1:
            # Skip bx r12 + 2 literal words (12 bytes) -> start + bx_off + 12
            cand = start + bx_off + 12
            if thumb_imps and thumb_imps[0] < cand:
                return start, start
            return start, cand
    return start, start


def disasm_standalone(path):
    with MachOImage(path) as img:
        sec = img.sections.get(("__TEXT", "__text"))
        text_size = sec["size"] if sec else 0
        meta = img.parse_objc()
        imps = [m["imp"] for c in meta["classes"] for m in (c["class_methods"] + c["instance_methods"])]
        imps += [m["imp"] for c in meta["categories"] for m in (c["class_methods"] + c["instance_methods"])]
        thumb_cnt = sum(1 for x in imps if x & 1)
        arm_cnt = sum(1 for x in imps if x and not (x & 1))
        text_start, skip_before = find_thumb_start_standalone(img)
        text_end = text_start + text_size

    triple = "thumbv7-apple-darwin" if (thumb_cnt >= arm_cnt) else "armv7-apple-darwin"
    cmd = [LLVM_OBJDUMP, "-d", f"--triple={triple}"]
    if skip_before > text_start:
        cmd.append(f"--start-address=0x{skip_before:x}")
    cmd.append(path)
    p = subprocess.run(cmd, capture_output=True, text=True)
    stats = analyze_disasm_lines(p.stdout.splitlines(), text_start, text_end, skip_before=skip_before)
    stats["text_size"] = text_size
    stats["file_size"] = os.path.getsize(path)
    stats["classes"] = len(meta["classes"])
    stats["categories"] = len(meta["categories"])
    stats["methods"] = len(imps)
    stats["mode"] = triple
    return stats


def disasm_shared_cache_image(dsc, shared_f, cpath):
    with MachOImage(DSC_3GS, dsc=dsc, image_path=cpath, shared_file=shared_f) as img:
        sec = img.sections.get(("__TEXT", "__text"))
        text_size = sec["size"] if sec else 0
        text_start = sec["addr"] if sec else 0
        text_bytes = img.read_section_bytes("__TEXT", "__text")
        meta = img.parse_objc()
        imps = [m["imp"] for c in meta["classes"] for m in (c["class_methods"] + c["instance_methods"])]
        imps += [m["imp"] for c in meta["categories"] for m in (c["class_methods"] + c["instance_methods"])]
        thumb_imps = sum(1 for x in imps if x & 1)
        arm_imps = sum(1 for x in imps if x and not (x & 1))

        # Check N_ARM_THUMB_DEF (0x0008 in n_desc) for defined __text symbols
        sym_thumb = 0
        sym_arm = 0
        if img.symtab_info and img.symtab_info["nsyms"]:
            sym_data = img.read_at_offset(img.symtab_info["symoff"], img.symtab_info["nsyms"] * 12)
            for i in range(img.symtab_info["nsyms"]):
                _, n_type, n_sect, n_desc, _ = struct.unpack_from("<IBBHI", sym_data, i * 12)
                if (n_type & 0x0E) == 0x0E and n_sect == 1:
                    if n_desc & 0x0008:
                        sym_thumb += 1
                    else:
                        sym_arm += 1

    # Skip initial ARM dyld_stub_binding_helper if present (e.g. VoiceDial/iPod start with e52dc004)
    skip_before = text_start
    if text_bytes[:4] == b"\x04\xc0\x2d\xe5":
        # Find ldr pc, [pc, r12] (0xe79ff00c) + 1 word literal inside first 0x60 bytes
        idx = text_bytes[:0x60].find(b"\x0c\xf0\x9f\xe7")
        if idx != -1:
            skip_before = text_start + idx + 8

    os.makedirs(TMP_TEXT, exist_ok=True)
    blob_path = os.path.join(TMP_TEXT, os.path.basename(cpath) + ".o")
    hdr = struct.pack("<I2i4I", 0xFEEDFACE, 12, 9, 1, 1, 124, 0)
    seg = struct.pack("<2I16s8I", 1, 124, b"__TEXT\x00", text_start, len(text_bytes), 152, len(text_bytes), 7, 5, 1, 0)
    sect = struct.pack("<16s16s9I", b"__text\x00", b"__TEXT\x00", text_start, len(text_bytes), 152, 2, 0, 0, 0x80000400, 0, 0)
    with open(blob_path, "wb") as bf:
        bf.write(hdr + seg + sect + text_bytes)

    triple = "thumbv7-apple-darwin"
    cmd = [LLVM_OBJDUMP, "-d", f"--triple={triple}"]
    if skip_before > text_start:
        cmd.append(f"--start-address=0x{skip_before:x}")
    cmd.append(blob_path)
    p = subprocess.run(cmd, capture_output=True, text=True)
    stats = analyze_disasm_lines(p.stdout.splitlines(), text_start, text_start + text_size, skip_before=skip_before)
    stats["text_size"] = text_size
    stats["file_size"] = text_size
    stats["classes"] = len(meta["classes"])
    stats["categories"] = len(meta["categories"])
    stats["methods"] = len(imps)
    stats["mode"] = f"{triple} (objc thumb={thumb_imps}/arm={arm_imps}, n_desc thumb={sym_thumb}/arm={sym_arm})"
    return stats


def inspect_voiced_subsystems():
    """Identify subsystems and strings inside voiced (TTS vs Voice Recognition) and check ARM-mode blocks."""
    vpath = VOT_3GS + "/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced"
    p = subprocess.run(["strings", "-a", vpath], capture_output=True, text=True)
    all_strs = p.stdout.splitlines()
    src_paths = sorted({s for s in all_strs if "/SourceCache/" in s or s.endswith((".c", ".cpp", ".m", ".mm", ".h"))})
    tts_markers = [s for s in all_strs if re.search(r"vocalizer|svox|lh_|vauto|tts|samantha|bet2f16", s, re.I)]
    rec_markers = [s for s in all_strs if re.search(r"express|vocon|recogn|grammar|acoustic|pronun", s, re.I)]
    return src_paths, tts_markers[:40], rec_markers[:40]


def format_stats(label, st):
    lines = [
        f"=== {label} ===",
        f"  file_size={st['file_size']} bytes, __text={st['text_size']} bytes ({st['text_size']/1024:.1f} KB)",
        f"  ObjC: classes={st['classes']}, categories={st['categories']}, methods={st['methods']}",
        f"  Disasm mode: {st['mode']}",
        f"  Insns={st['total_insns']} (thumb16={st['thumb16']}, thumb32={st['thumb32']}, arm32={st['arm32']}, lit_words_skipped={st['lit_words_skipped']}, unknown={st['unknown']})",
        f"  Instruction classes: NEON={st['neon']}, VFPv3-only={st['vfpv3']}, VFPv2={st['vfpv2']}, ARMv7-int={st['armv7_int']}",
        f"  Intra-text BLX targets (ARM/Thumb mode switches): {len(st['intra_text_blx_targets'])}",
    ]
    if st["neon_samples"]:
        lines.append("  NEON samples:")
        for s in st["neon_samples"]:
            lines.append("    " + s)
    if st["vfpv3_samples"]:
        lines.append("  VFPv3 samples:")
        for s in st["vfpv3_samples"]:
            lines.append("    " + s)
    lines.append("")
    return lines


def main():
    out = [
        "======================================================================",
        "PHASE 2 BINARY SIZING & ARMv7 / THUMB-2 / NEON / VFPv3 SURVEY",
        "======================================================================",
        "",
    ]

    dsc = DyldSharedCache(DSC_3GS)
    shared_f = open(DSC_3GS, "rb")

    cache_libs = [
        "/usr/lib/libAccessibility.dylib",
        "/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime",
        "/System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore",
        "/System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility",
        "/System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices",
        "/System/Library/VoiceServices/PlugIns/VoiceDial.vsplugin/VoiceDial",
        "/System/Library/VoiceServices/PlugIns/iPod.vsplugin/iPod",
    ]
    for cp in cache_libs:
        print(f"Surveying cache image {cp}...")
        st = disasm_shared_cache_image(dsc, shared_f, cp)
        out.extend(format_stats(cp, st))
    shared_f.close()

    standalone_bins = [
        "/System/Library/CoreServices/VoiceOverTouch.app/vot",
        "/System/Library/PrivateFrameworks/VoiceServices.framework/Support/voiced",
        "/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader",
        "/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings",
        "/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit",
        "/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard",
        "/System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch",
        "/System/Library/VoiceServices/PlugIns/Base.vsplugin/Base",
    ]
    for rel in standalone_bins:
        print(f"Surveying standalone {rel}...")
        st = disasm_standalone(VOT_3GS + rel)
        out.extend(format_stats(rel, st))

    # Survey remaining 43 .axbundle binaries
    ax_bins = sorted(glob.glob(VOT_3GS + "/System/Library/AccessibilityBundles/*.axbundle/*"))
    ax_other = []
    for p in ax_bins:
        if os.path.isfile(p) and not os.path.islink(p):
            rel = "/" + os.path.relpath(p, VOT_3GS)
            if rel in standalone_bins:
                continue
            with open(p, "rb") as tf:
                if tf.read(4) == b"\xce\xfa\xed\xfe":
                    ax_other.append((rel, p))

    print(f"Surveying {len(ax_other)} remaining .axbundle binaries...")
    tot_text = 0
    tot_neon = 0
    tot_vfpv3 = 0
    tot_vfpv2 = 0
    tot_insns = 0
    tot_t32 = 0
    ax_lines = []
    for rel, fp in ax_other:
        st = disasm_standalone(fp)
        tot_text += st["text_size"]
        tot_neon += st["neon"]
        tot_vfpv3 += st["vfpv3"]
        tot_vfpv2 += st["vfpv2"]
        tot_insns += st["total_insns"]
        tot_t32 += st["thumb32"]
        ax_lines.append(
            f"  {os.path.basename(rel)}: __text={st['text_size']}B, insns={st['total_insns']}, t32={st['thumb32']}, neon={st['neon']}, vfpv3={st['vfpv3']}, vfpv2={st['vfpv2']}, blx_intra={len(st['intra_text_blx_targets'])}"
        )
        if st["neon_samples"]:
            for s in st["neon_samples"][:5]:
                ax_lines.append("    NEON: " + s)
        if st["vfpv3_samples"]:
            for s in st["vfpv3_samples"][:5]:
                ax_lines.append("    VFPv3: " + s)

    out.append(f"=== REMAINING {len(ax_other)} .axbundle BINARIES SUMMARY ===")
    out.append(
        f"  Combined __text={tot_text} bytes ({tot_text/1024:.1f} KB), insns={tot_insns}, thumb32={tot_t32}, NEON={tot_neon}, VFPv3-only={tot_vfpv3}, VFPv2={tot_vfpv2}"
    )
    out.extend(ax_lines)
    out.append("")

    # Inspect voiced subsystems
    src_paths, tts_m, rec_m = inspect_voiced_subsystems()
    out.append("=== VOICED SUBSYSTEM / ENGINE IDENTIFICATION ===")
    out.append(f"Source/file markers ({len(src_paths)}):")
    for s in src_paths[:60]:
        out.append("  " + s)
    out.append("TTS markers (sample):")
    for s in tts_m:
        out.append("  " + s)
    out.append("Recognition markers (sample):")
    for s in rec_m:
        out.append("  " + s)

    out_path = os.path.join(ROOT, "analysis/phase2_arch_survey.txt")
    with open(out_path, "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"Wrote {out_path}")


if __name__ == "__main__":
    main()
