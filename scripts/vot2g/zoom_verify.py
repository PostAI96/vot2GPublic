#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks of VOT2G's opt-in Zoom for iPhone OS 3.1.3 (bootstrap.sh --zoom yes; docs/zoom-313.md).

What scripts/vot2g/build_zoom.sh makes, in build/zoom/:
  ZoomTouch.bundle/ZoomTouch               the 3GS's 3.1.3 ZoomTouch, translated Thumb-2 -> ARMv6
  ZoomTouch.report.json                    the translator's report (entries, address map)
  AccessibilitySettings.bundle/AccessibilitySettings   built with -DVO2G_HIDE_ZOOM=0 (Zoom row shown)

Checks (each prints OK or FAIL; exit status 1 on any FAIL):
  static    the input is the 3GS 7E18 ZoomTouch (SHA-1); the translation is a signed armv6 MH_BUNDLE;
            scripts/arm_insn_check.py finds no ARMv7-only instruction in its ARM code (__text2, symbol
            stubs, stub helper); every original Thumb entry is a "bx pc; [nop]; b" trampoline to its
            translation, or ARMv6 Thumb-1 left in place; every section other than the code ones is
            byte-identical to Apple's; the Zoom AccessibilitySettings is signed armv6 and has the Zoom-row
            marker, the payload's own (stage/rootfs) does not;
  adr       every PC-relative address computation (adr, and ADR's 32-bit forms, which Capstone prints as
            addw/subw rd, pc, #imm) is emulated in the translation (Unicorn, ARM1176) and must give the
            address the original computes;
  target    per --target NAME=ROOTFS[,CACHE] (ROOTFS "-": no root filesystem, the cache only):
            scripts/armv6_421/link_check.py with stage/rootfs as the installed tree (VOT2G's rewritten
            ScreenReaderCore and libAccessibility come from there, not from Apple), SpringBoard as the
            host; then Objective-C, class by class: for every class ZoomTouch uses by name (its imported
            classes, its superclasses, the ones it looks up with NSClassFromString), each selector
            ZoomTouch sends that the class (or a superclass) implements on the 3GS must also be
            implemented by that class (or a superclass) on the target. Reference: the 3GS's dyld cache,
            its SpringBoard (--ref-springboard) and its AccessibilitySettingsLoader. Also listed: selectors
            no class on the target implements at all (information);
  difftest  scripts/armv6_421/difftest.py: every function entry run as the original (Cortex-A8) and as
            the translation (ARM1176) with the same random inputs, compared (calls, registers, memory).

Usage: zoom_verify.py [--root DIR] [--zoom-dir DIR] [--target NAME=ROOTFS[,CACHE] ...]
                      [--ref-cache FILE] [--ref-springboard FILE] [--trials N] [--skip-adr] [--skip-difftest]
                      [--only static,adr,target,difftest] [--out FILE]

The adr check and the difftest run code in Unicorn (pip unicorn, which scripts/vot2g/deps.sh installs by
default). Without it, --skip-adr --skip-difftest leave them out (scripts/vot2g/build_zoom.sh does so, with a
warning); asked for anyway, each fails with a sentence saying so, and the summary line is still printed.
"""
import argparse
import hashlib
import json
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
T421 = os.path.join(ROOT, "scripts", "armv6_421")
sys.path.insert(0, os.path.join(ROOT, "scripts"))
sys.path.insert(0, T421)

ZT_REL = "System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch"
AS_REL = "System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"
LOADER_REL = "System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader"
SB_REL = "System/Library/CoreServices/SpringBoard.app/SpringBoard"
CACHE_REL = "System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv6"
# The iPhone 3GS (iPhone2,1) iPhone OS 3.1.3 (7E18) ZoomTouch, the only input this is checked against.
ZT_SHA1 = "556da046fb2e38f6f554d45725fb213314557b61"
ZOOM_MARKER = b"VOT2G Zoom row: shown\0"
# Classes ZoomTouch finds at run time by name (NSClassFromString), from its CFStrings.
BY_NAME = ("SpringBoard", "SBAwayController", "SBPowerDownController", "SBTelephonyManager", "TripleHomeController")


def sha1(path):
    with open(path, "rb") as f:
        return hashlib.sha1(f.read()).hexdigest()


def sh(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


class Log:
    def __init__(self):
        self.lines, self.fails = [], 0

    def __call__(self, ok, text, sub=()):
        if ok is None:
            line = "INFO " + text
        else:
            line = ("OK   " if ok else "FAIL ") + text
            self.fails += not ok
        print(line, flush=True)
        self.lines.append(line)
        for s in sub:
            print("     " + s)
            self.lines.append("     " + s)


# ------------------------------------------------------------------ static
def segments(path):
    import lief
    lief.logging.disable()
    return lief.MachO.parse(path).at(0)


def arm_ranges(b):
    return [(s.name, s.virtual_address, s.virtual_address + s.size) for s in b.sections
            if s.name in ("__text2", "__symbolstub1", "__picsymbolstub4", "__stub_helper", "__symbol_stub4") and s.size]


def va2fo(b, va):
    for seg in b.segments:
        if seg.virtual_address <= va < seg.virtual_address + seg.file_size:
            return seg.file_offset + va - seg.virtual_address
    return None


def is_signed_armv6(path):
    raw = open(path, "rb").read(28)
    magic, cpu, sub, ftype, ncmds, _sz, _fl = struct.unpack("<7I", raw)
    if magic != 0xFEEDFACE or cpu != 12 or (sub & 0xFFFFFF) != 6:
        return False, "not a thin armv6 Mach-O"
    data = open(path, "rb").read()
    off = 28
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", data, off)
        if cmd == 0x1D:
            return True, "armv6, filetype %d, signed" % ftype
        off += size
    return False, "armv6 but no LC_CODE_SIGNATURE"


def check_static(a, log):
    from thumb2_armv6 import thumb1_v6_ok
    import capstone
    zt, orig, rep_path, as_zoom = a.zt, a.orig, a.report, a.as_zoom
    h = sha1(orig)
    log(h == ZT_SHA1, "input %s is the 3GS 3.1.3 (7E18) ZoomTouch (SHA-1 %s)" % (os.path.relpath(orig, a.root), h))
    ok, why = is_signed_armv6(zt)
    hv = sh(["otool", "-hv", zt]).stdout.strip().splitlines()[-1].split()
    log(ok and "BUNDLE" in hv, "translated ZoomTouch: %s; otool -hv: %s" % (why, " ".join(hv[:5])))
    b = segments(zt)
    objdump = ["--objdump=" + os.environ["LLVM_OBJDUMP"]] if os.environ.get("LLVM_OBJDUMP") else []
    for name, lo, hi in arm_ranges(b):
        r = sh([sys.executable, os.path.join(ROOT, "scripts", "arm_insn_check.py")] + objdump +
               ["--objdump-arg=--start-address=%s" % hex(lo), "--objdump-arg=--stop-address=%s" % hex(hi), zt])
        first = (r.stdout.strip().splitlines() or [r.stderr.strip()[:200]])[0]
        log(r.returncode == 0, "arm_insn_check %s [0x%x,0x%x): %s" % (name, lo, hi, first.split(": ", 1)[-1]))
    # trampolines and native Thumb-1 entries
    rep = json.load(open(rep_path))
    raw = open(zt, "rb").read()
    m = {int(k, 16): int(v, 16) for k, v in rep["map"].items()}
    entries = sorted(int(x, 16) for x in rep["entries"])
    native = {int(x, 16) for x in rep.get("native_entries", [])}
    cs_t = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB)
    n_t = n_n = 0
    bad = []
    for i, e in enumerate(entries):
        fo = va2fo(b, e)
        if e in native:
            nxt = entries[i + 1] if i + 1 < len(entries) else e + 64
            good = True
            for ins in cs_t.disasm(raw[fo:fo + (nxt - e)], e):
                if not thumb1_v6_ok(ins):
                    good = False
                    break
                if ins.mnemonic == "bx" or (ins.mnemonic == "pop" and "pc" in ins.op_str):
                    break
            n_n += good
            if not good:
                bad.append("native 0x%x is not ARMv6 Thumb-1" % e)
            continue
        h0, h1 = struct.unpack_from("<HH", raw, fo)
        arm_at = e + 4 if (e & 3) == 0 else e + 2
        w = struct.unpack_from("<I", raw, va2fo(b, arm_at))[0]
        tgt = arm_at + 8 + (((w & 0xFFFFFF) ^ 0x800000) - 0x800000) * 4
        if h0 == 0x4778 and ((e & 3) or h1 == 0x46C0) and (w >> 24) == 0xEA and tgt == m.get(e):
            n_t += 1
        else:
            bad.append("entry 0x%x: no trampoline to its translation" % e)
    log(not bad and n_t + n_n == len(entries),
        "%d entries: %d trampolines and %d native Thumb-1 functions verified" % (len(entries), n_t, n_n), bad[:10])
    # every non-code section unchanged
    ob = segments(orig)
    oraw = open(orig, "rb").read()
    code = {"__text", "__symbolstub1", "__stub_helper"}
    same, diff = 0, []
    for s in ob.sections:
        if s.name in code or not s.size or not s.offset:   # code, or zero-fill (__bss, __common)
            continue
        ns = b.get_section(s.name)
        a_bytes = oraw[s.offset:s.offset + s.size]
        n_bytes = raw[ns.offset:ns.offset + ns.size] if ns is not None and ns.virtual_address == s.virtual_address else None
        if a_bytes == n_bytes:
            same += 1
        else:
            diff.append("%s,%s" % (s.segment_name, s.name))
    log(not diff, "%d data and metadata sections byte-identical to Apple's at the same addresses" % same, diff)
    # AccessibilitySettings: the Zoom variant and the payload's own
    ok, why = is_signed_armv6(as_zoom)
    has = ZOOM_MARKER in open(as_zoom, "rb").read()
    log(ok and has, "Zoom AccessibilitySettings %s: %s; Zoom-row marker %s"
        % (os.path.relpath(as_zoom, a.root), why, "present" if has else "MISSING"))
    staged = os.path.join(a.stage, AS_REL)
    if os.path.isfile(staged):
        log(ZOOM_MARKER not in open(staged, "rb").read(), "the payload's own AccessibilitySettings (stage/rootfs) has no Zoom-row marker")


lief = None


# ------------------------------------------------------------------ adr sites
def check_adr(a, log):
    import capstone
    try:
        import difftest as D
        from unicorn import UC_ARCH_ARM, UC_MODE_ARM, Uc
        from unicorn import arm_const as A
    except ImportError as e:
        # Unicorn runs every address computation; without it the check cannot run, which is a failure
        # unless it was left out on purpose (--skip-adr, as build_zoom.sh does without unicorn).
        log(False, "adr: cannot run without unicorn (%s); scripts/vot2g/deps.sh installs it, or leave the "
                   "check out with --skip-adr" % e)
        return
    rep = json.load(open(a.report))
    m = {int(k, 16): int(v, 16) for k, v in rep["map"].items()}
    ob = segments(a.orig)
    oraw = open(a.orig, "rb").read()
    text = ob.get_section("__text")
    cs = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB | capstone.CS_MODE_V8)
    cs.detail = True
    uc = Uc(UC_ARCH_ARM, UC_MODE_ARM)
    uc.ctl_set_cpu_model(A.UC_CPU_ARM_1176)
    D.map_image(uc, a.zt)
    regs = [getattr(A, "UC_ARM_REG_R%d" % i) for i in range(13)]
    checked, bad, jt = 0, [], 0

    def at(va):
        fo = text.offset + va - text.virtual_address
        return next(cs.disasm(oraw[fo:fo + 4], va, 1), None)
    # only the instructions the translator reached (its address map), never literal-pool data
    for va in sorted(v for v in m if text.virtual_address <= v < text.virtual_address + text.size):
        ins = at(va)
        if ins is None:
            continue
        ops = ins.operands
        if ins.mnemonic.startswith("adr"):
            off = ops[1].imm
        elif ins.mnemonic in ("addw", "subw") and len(ops) == 3 and ops[1].type == capstone.arm.ARM_OP_REG \
                and ops[1].reg == capstone.arm.ARM_REG_PC:
            off = -ops[2].imm if ins.mnemonic == "subw" else ops[2].imm
        else:
            continue
        nxt = ins.address + ins.size
        i1 = at(nxt)
        i2 = i1 and at(nxt + i1.size)
        if i1 is not None and i2 is not None and i1.mnemonic == "add.w" and i2.mnemonic == "mov" \
                and i2.op_str.startswith("pc"):
            jt += 1   # a mov-pc jump table: translated as a whole (table base), covered by difftest
            continue
        if nxt not in m:
            bad.append("0x%x: the next instruction has no translation" % ins.address)
            continue
        want = ((ins.address + 4) & ~3) + off
        rd = ops[0].reg - capstone.arm.ARM_REG_R0
        for r in regs:
            uc.reg_write(r, 0xA5A5A5A5)
        try:
            uc.emu_start(m[ins.address], m[nxt], count=16)
            got = uc.reg_read(regs[rd])
        except Exception as e:  # noqa: BLE001
            got = "fault %s" % e
        checked += 1
        if got != want:
            bad.append("0x%x %s %s: translation gives %s, original 0x%x" % (ins.address, ins.mnemonic, ins.op_str,
                                                                          got if isinstance(got, str) else hex(got), want))
    log(not bad and checked > 0, "%d PC-relative address computations (adr, adr.w as addw/subw pc) give the original's "
        "address in the translation (%d more are mov-pc jump-table bases, translated as a whole)" % (checked, jt), bad)


# ------------------------------------------------------------------ objc model
class ObjC:
    """Class name -> superclass name and implemented selector names (instance and class methods together),
    merged over every image added (categories included)."""

    def __init__(self):
        self.cls = {}

    def add(self, img):
        try:
            meta = img.parse_objc()
        except Exception:  # noqa: BLE001
            return
        for c in meta["classes"]:
            e = self.cls.setdefault(c["name"], {"super": None, "m": set()})
            if c.get("superclass"):
                e["super"] = c["superclass"]
            e["m"].update(x["name"] for x in c["instance_methods"] + c["class_methods"])
        for c in meta["categories"]:
            e = self.cls.setdefault(c["class_name"], {"super": None, "m": set()})
            e["m"].update(x["name"] for x in c["instance_methods"] + c["class_methods"])

    def add_path(self, path):
        from macho_objc_dump import MachOImage
        try:
            img = MachOImage(path)
        except Exception:  # noqa: BLE001
            return
        self.add(img)
        img.close()

    def add_cache(self, cache):
        from inspect_dsc import DyldSharedCache
        from macho_objc_dump import MachOImage
        dsc = DyldSharedCache(cache)
        f = open(cache, "rb")
        for im in dsc.images:
            try:
                self.add(MachOImage(cache, dsc=dsc, image_path=im["path"], shared_file=f))
            except Exception:  # noqa: BLE001
                pass
        f.close()

    def chain(self, name):
        seen = []
        while name and name in self.cls and name not in seen:
            seen.append(name)
            name = self.cls[name]["super"]
        return seen

    def implements(self, name, sel):
        return any(sel in self.cls[c]["m"] for c in self.chain(name))

    def anywhere(self):
        out = set()
        for e in self.cls.values():
            out |= e["m"]
        return out


def cfstrings(img):
    """The CFString constants of an image (ZoomTouch names KVC keys and selectors this way: valueForKey:
    @"isMakingEmergencyCall", NSSelectorFromString)."""
    out = set()
    data = img.read_section_bytes("__DATA", "__cfstring") or b""
    for i in range(0, len(data) - 15, 16):
        _isa, _flags, ptr, n = struct.unpack_from("<4I", data, i)
        try:
            v = img.read_cstring_va(ptr)
        except Exception:  # noqa: BLE001
            continue
        if v and len(v) == n:
            out.add(v)
    return out


def zt_classes(zt_path):
    """(classes ZoomTouch uses by name, its own ObjC model)."""
    from macho_objc_dump import MachOImage
    img = MachOImage(zt_path)
    used = set(BY_NAME)
    for _lib, sym, _weak in img.all_imported_symbols():
        for p in ("_OBJC_CLASS_$_", "_OBJC_METACLASS_$_"):
            if sym.startswith(p):
                used.add(sym[len(p):])
    own = ObjC()
    own.add(img)
    for e in own.cls.values():
        if e["super"]:
            used.add(e["super"])
    img.close()
    return sorted(used), own


_REF = None


def reference(a):
    global _REF
    if _REF is None:
        ref = ObjC()
        ref.add_cache(a.ref_cache)
        if a.ref_springboard:
            ref.add_path(a.ref_springboard)
        ref.add_path(os.path.join(a.rootfs_3gs, LOADER_REL))
        _REF = ref
    return _REF


def check_target(a, log, spec):
    import link_check as L
    name, rest = spec.split("=", 1)
    rootfs, _, cache = rest.partition(",")
    if rootfs == "-":
        rootfs = os.path.join(a.zoom_dir, "empty-rootfs")
        os.makedirs(rootfs, exist_ok=True)
    cache = cache or os.path.join(rootfs, CACHE_REL)
    sb = os.path.join(rootfs, SB_REL)
    tgt = L.Target(rootfs, cache, [a.stage])
    host = ["/" + SB_REL] if os.path.isfile(sb) else []
    r = L.check_binary(tgt, a.zt, host, want_sel=False)
    libs = ["%s (%s)" % (x["path"], {"extra": "VOT2G's own build in stage/rootfs", "cache": "dyld cache",
                                     "rootfs": "root filesystem"}.get(x["found"], "MISSING")) for x in r["libs"]]
    log(not (r["missing_libs"] or r["missing_syms"]),
        "%s: link_check: %d libraries, %d missing; %d bound symbols, %d missing (%d weak missing); SpringBoard %s"
        % (name, len(r["libs"]), len(r["missing_libs"]), r["nsyms"], len(r["missing_syms"]), len(r["missing_weak_syms"]),
           "present" if host else "not given (cache only)"),
        libs + ["missing library: " + x for x in r["missing_libs"]] + ["missing symbol: " + x for x in r["missing_syms"]])
    # symbols ZoomTouch takes from VOT2G's rewritten libraries, by name
    from macho_objc_dump import MachOImage
    img = MachOImage(a.zt)
    vot2g_libs = {x["path"] for x in r["libs"] if x["found"] == "extra"}
    from_vot2g = sorted("%s: %s" % (os.path.basename(lib), sym) for lib, sym, _w in img.all_imported_symbols() if lib in vot2g_libs)
    sels = L.selrefs(img)
    # plus CFStrings that name a method of some 3GS class (KVC keys, NSSelectorFromString): checked the same way
    ref_all = reference(a).anywhere()
    by_string = {v for v in cfstrings(img) if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_:]*", v) and v in ref_all} - sels
    sels = sels | by_string
    img.close()
    log(None, "%s: %d selectors from __objc_selrefs, and %d method names ZoomTouch uses as strings: %s"
        % (name, len(sels) - len(by_string), len(by_string), ", ".join(sorted(by_string))))
    log(None, "%s: %d symbols come from VOT2G's rewritten libraries, all resolved above" % (name, len(from_vot2g)), from_vot2g)
    # Objective-C, class by class
    used, own = zt_classes(a.zt)
    ref = reference(a)
    tm = ObjC()
    tm.add_cache(cache)
    if host:
        tm.add_path(sb)
    for dp, _dn, fns in os.walk(a.stage):
        for fn in fns:
            p = os.path.join(dp, fn)
            if not os.path.islink(p) and L.is_macho(p):
                tm.add_path(p)
    for model in (ref, tm):
        for k, v in own.cls.items():
            model.cls.setdefault(k, v)
    rows, missing_cls, missing = [], [], []
    for c in used:
        if c not in ref.cls:
            continue
        if c not in tm.cls:
            if c in BY_NAME and not host and c != "TripleHomeController":
                rows.append("%s: not checked (no SpringBoard given)" % c)
                continue
            missing_cls.append(c)
            continue
        need = sorted(s for s in sels if ref.implements(c, s))
        own_need = [s for s in need if not ref.implements("NSObject", s)]
        lack = [s for s in need if not tm.implements(c, s) or (c, s) in a.drop]
        rows.append("%s (%s): implements %d of the selectors ZoomTouch sends on the 3GS (%d beyond NSObject's); %s"
                    % (c, " < ".join(tm.chain(c)[1:]) or "root", len(need), len(own_need),
                       "all present on %s" % name if not lack else "MISSING on %s: %s" % (name, ", ".join(lack))))
        missing += ["%s %s" % (c, s) for s in lack]
    log(not missing and not missing_cls, "%s: Objective-C class by class (%d classes ZoomTouch uses by name)" % (name, len(used)),
        rows + ["class missing on the target: " + c for c in missing_cls])
    # Families: objects ZoomTouch gets back from calls (CAWindowServer's displays, layers, contexts...) are
    # of classes it never names. For each selector it sends, every class of these families that
    # implements it on the 3GS must implement it on the target too (or be absent there: reported).
    fam_rows, fam_bad = [], []
    for fam, pre in (("QuartzCore (CA*)", ("CA",)), ("ScreenReaderCore, VOT2G's rewrite (SCRC*)", ("SCRC",)),
                     ("SpringBoard (SB*, SpringBoard)", ("SB", "SpringBoard"))):
        pairs = sorted((c, s) for c in ref.cls if c.startswith(pre) for s in sels if s in ref.cls[c]["m"])
        lack = [(c, s) for c, s in pairs if (c in tm.cls and not tm.implements(c, s)) or (c, s) in a.drop]
        gone = sorted({c for c, _s in pairs if c not in tm.cls})
        if fam.startswith("SpringBoard") and not host:
            fam_rows.append("%s: not checked (no SpringBoard given)" % fam)
            continue
        fam_rows.append("%s: %d (class, selector) pairs ZoomTouch can reach on the 3GS, in %d classes; %s%s"
                        % (fam, len(pairs), len({c for c, _s in pairs}),
                           "all implemented on %s" % name if not lack else "MISSING: " + ", ".join("%s %s" % x for x in lack),
                           ("; classes absent on %s: %s" % (name, ", ".join(gone))) if gone else ""))
        fam_rows += ["  " + c + ": " + ", ".join(s for c2, s in pairs if c2 == c) for c in sorted({c for c, _s in pairs})
                     if fam.startswith("QuartzCore")]
        fam_bad += lack + [(c, "(class absent)") for c in gone]
    log(not fam_bad, "%s: Objective-C by class family (selectors ZoomTouch sends)" % name, fam_rows)
    nowhere = sorted(sels - tm.anywhere())
    log(None, "%s: %d of the %d selectors ZoomTouch sends are implemented by no class on the target%s"
        % (name, len(nowhere), len(sels), " (SpringBoard not given)" if not host else ""), nowhere[:40])


# ------------------------------------------------------------------ difftest
def check_difftest(a, log):
    out = os.path.join(a.zoom_dir, "difftest.json")
    r = subprocess.run([sys.executable, os.path.join(T421, "difftest.py"), "--orig", a.orig, "--new", a.zt,
                        "--report", a.report, "--trials", str(a.trials), "--seed", str(a.seed), "--json", out],
                       capture_output=True, text=True)
    try:
        res = json.load(open(out))["result"]
    except (OSError, ValueError, KeyError):
        log(False, "difftest did not run: %s" % (r.stderr.strip()[-400:] or r.stdout.strip()[-400:]))
        return
    log(r.returncode == 0 and res["mismatch"] == 0,
        "difftest (seed %d): %d functions, %d runs: %d identical, %d faulted identically, %d timed out in both, "
        "%d inconclusive (a random pointer read changed code bytes), %d the emulator could not run as the original, "
        "%d MISMATCHES" % (a.seed, res["functions"], res["runs"], res["same"], res["same_both_fault"], res["same_both_timeout"],
                           res["inconclusive_read_code"], res["orig_emulator_invalid_insn"], res["mismatch"]))


def main():
    global lief
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=ROOT)
    ap.add_argument("--zoom-dir")
    ap.add_argument("--stage")
    ap.add_argument("--orig", help="Apple's ZoomTouch (default: <root>/vot/3gs_3.1.3/...)")
    ap.add_argument("--target", action="append", default=[], help="NAME=ROOTFS[,CACHE] (repeatable; ROOTFS - for none)")
    ap.add_argument("--ref-cache", help="the 3GS 3.1.3 dyld cache (default <root>/tmp_rootfs/3gs_dyld_shared_cache_armv7)")
    ap.add_argument("--ref-springboard", help="the 3GS 3.1.3 SpringBoard executable (for SpringBoard's classes)")
    ap.add_argument("--trials", type=int, default=8)
    ap.add_argument("--seed", type=int, default=313)
    ap.add_argument("--only", default="static,adr,target,difftest")
    ap.add_argument("--skip-adr", action="store_true", help="leave out the adr check (it needs unicorn)")
    ap.add_argument("--skip-difftest", action="store_true", help="leave out the difftest (it needs unicorn)")
    ap.add_argument("--out", help="also write the results here (default <zoom-dir>/verify.txt)")
    ap.add_argument("--test-drop", action="append", default=[], metavar="CLASS:SELECTOR",
                    help="testing only (scripts/vot2g/test_zoom.sh): treat this method as missing on every target")
    a = ap.parse_args()
    import lief as _lief
    lief = _lief
    lief.logging.disable()
    a.root = os.path.abspath(a.root)
    a.zoom_dir = a.zoom_dir or os.path.join(a.root, "build", "zoom")
    a.stage = a.stage or os.path.join(a.root, "stage", "rootfs")
    a.rootfs_3gs = os.path.join(a.root, "vot", "3gs_3.1.3")
    a.orig = a.orig or os.path.join(a.rootfs_3gs, ZT_REL)
    a.zt = os.path.join(a.zoom_dir, "ZoomTouch.bundle", "ZoomTouch")
    a.report = os.path.join(a.zoom_dir, "ZoomTouch.report.json")
    a.as_zoom = os.path.join(a.zoom_dir, "AccessibilitySettings.bundle", "AccessibilitySettings")
    a.ref_cache = a.ref_cache or os.path.join(a.root, "tmp_rootfs", "3gs_dyld_shared_cache_armv7")
    a.drop = {tuple(x.split(":", 1)) for x in a.test_drop}
    only = set(a.only.split(","))
    if a.skip_adr:
        only.discard("adr")
        log_skipped = ["adr"]
    else:
        log_skipped = []
    if a.skip_difftest:
        only.discard("difftest")
        log_skipped.append("difftest")
    for p in (a.orig, a.zt, a.report):
        if not os.path.isfile(p):
            raise SystemExit("missing %s (scripts/vot2g/build_zoom.sh makes build/zoom)" % p)
    log = Log()
    if log_skipped:
        log(None, "left out on purpose: %s" % ", ".join(log_skipped))
    if "static" in only:
        check_static(a, log)
    if "adr" in only:
        check_adr(a, log)
    if "target" in only:
        for spec in a.target:
            check_target(a, log, spec)
    if "difftest" in only:
        check_difftest(a, log)
    summary = "zoom_verify: %d checks failed" % log.fails if log.fails else "zoom_verify: all checks passed"
    print(summary)
    out = a.out or os.path.join(a.zoom_dir, "verify.txt")
    with open(out, "w") as f:
        f.write("\n".join(log.lines + [summary]) + "\n")
    sys.exit(1 if log.fails else 0)


if __name__ == "__main__":
    main()
