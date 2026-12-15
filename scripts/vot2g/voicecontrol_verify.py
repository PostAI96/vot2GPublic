#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks of VOT2G's opt-in Voice Control for iPhone OS 3.1.3 (bootstrap.sh --voice-control yes;
docs/voicecontrol-313.md).

What scripts/vot2g/build_voicecontrol.sh makes, in build/voicecontrol/:
  rootfs/System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices   the 3GS's full VoiceServices
  rootfs/System/Library/VoiceServices/PlugIns/{iPod,Base,VoiceDial}.vsplugin/...   its recognition plug-ins
      (VoiceDial only when the 3GS 3.1.2 cache was there), all translated Thumb-2 -> ARMv6;
  armv7/, standalone/   the ARMv7 inputs (decached, and made standalone by standalone_dylib.py);
  <name>.report.json    the translator's reports, <name>.standalone.json standalone_dylib.py's.

Checks (each prints OK or FAIL; exit status 1 on any FAIL):
  static     the inputs are the 3GS 7E18 images (SHA-1), and the paired copies the iPod touch 3G 7E18 (or, for
             VoiceDial, the 3GS 7D11) ones; each standalone input is an ordinary slidable image (no cache
             flags, a rebase table); each translation is a signed armv6 image of the input's type and install
             name; scripts/arm_insn_check.py finds no ARMv7-only instruction in its ARM code; every Thumb entry is
             a trampoline to its translation or ARMv6 Thumb-1 left in place; every non-code section is
             byte-identical to the input's;
  adr        every PC-relative address computation (adr, adr.w) gives the original's address when emulated;
  interface  the two VoiceServices builds: VSSpeechSynthesizer has the same methods, superclass and instance
             variables in both; every symbol any payload binary (stage/rootfs), the plug-ins and, per target,
             SpringBoard and Preferences take from VoiceServices is exported by the 3GS build; none of them takes
             a symbol only VOT2G's rewrite exports; the string constants voiced, vot and the rest use
             (kVSServerSpeech*, kVSErrorDomain, ...) have the same values in both builds;
  speech     scripts/vot2g/vs_speech_wire.py: the speech requests (MIG messages to voiced) of the rewrite and of
             the translated 3GS VoiceServices, byte for byte; and of the ARMv7 original against its translation;
  target     per --target NAME=ROOTFS[,CACHE]: scripts/armv6_421/link_check.py for each translation, with
             build/voicecontrol/rootfs and stage/rootfs as the installed tree, SpringBoard as the host; then
             Objective-C class by class: every selector a translation sends to a class it names that the class
             implements on the 3GS must be implemented by that class on the target;
  difftest   scripts/armv6_421/difftest.py on each translation (original on Cortex-A8, translation on ARM1176,
             same random inputs, calls, registers and memory compared).

Usage: voicecontrol_verify.py [--root DIR] [--vc-dir DIR] [--target NAME=ROOTFS[,CACHE] ...] [--trials N]
                              [--skip-emulation] [--only static,adr,interface,speech,target,difftest] [--out FILE]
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
sys.path.insert(0, HERE)
import zoom_verify as Z  # noqa: E402  (is_signed_armv6, arm_ranges, va2fo, ObjC, cfstrings, Log, sha1, sh)

VS_REL = "System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices"
PLUGINS = "System/Library/VoiceServices/PlugIns"
SB_REL = "System/Library/CoreServices/SpringBoard.app/SpringBoard"
PREFS_REL = "Applications/Preferences.app/Preferences"
CACHE_REL = "System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv6"
VS_INSTALL = "/" + VS_REL
# name, phone path, ARMv7 input (relative to the vc dir, or "fw:" + firmware path), its SHA-1, the paired
# copy (or None) and its SHA-1, Mach-O type, required
IMAGES = [
    ("VoiceServices", VS_REL, "fw-decached:VoiceServices", "3bf4f26729a1a6b53b9cdb2a45ef38496182724c",
     "armv7/ipod3/VoiceServices", "bfc201f59c39e7ed9a95be0ecec0d3be9ba27220", "DYLIB", True),
    ("iPod", PLUGINS + "/iPod.vsplugin/iPod", "armv7/3gs/iPod", "2929cf3ed58619c1a893a92d569aa6504df25c8c",
     "armv7/ipod3/iPod", "d2c10d2946b84313faa972996bf71afcf2d74c90", "DYLIB", True),
    ("Base", PLUGINS + "/Base.vsplugin/Base", "fw:" + PLUGINS + "/Base.vsplugin/Base",
     "d3c3a849b9d3ce990d6d2d8fec4e9798c3657ef0", None, None, "BUNDLE", True),
    ("VoiceDial", PLUGINS + "/VoiceDial.vsplugin/VoiceDial", "armv7/3gs/VoiceDial", "6f91457388411fda04b5f7363c2b8f35dd0b959d",
     "armv7/3gs312/VoiceDial", "ea797162c4ef28ef314dd07a4a72e83daa2758f4", "DYLIB", False),
]
CODE_SECTIONS = {"__text", "__symbolstub1", "__picsymbolstub4", "__stub_helper", "__symbol_stub4"}


def images(a):
    """The images built, as dicts (VoiceDial only when its translation exists)."""
    out = []
    for name, rel, src, src_sha, pair, pair_sha, ftype, required in IMAGES:
        d = {"name": name, "rel": rel, "ftype": ftype, "src_sha": src_sha, "pair_sha": pair_sha,
             "out": os.path.join(a.vc_root, rel), "report": os.path.join(a.vc_dir, name + ".report.json")}
        if src.startswith("fw:"):
            d["src"] = os.path.join(a.rootfs_3gs, src[3:])
        elif src.startswith("fw-decached:"):
            d["src"] = os.path.join(a.root, "vot", "3gs_3.1.3_decached", src.split(":", 1)[1])
        else:
            d["src"] = os.path.join(a.vc_dir, src)
        d["pair"] = os.path.join(a.vc_dir, pair) if pair else None
        # what was translated: the standalone image for cache images, else the firmware file
        d["orig"] = os.path.join(a.vc_dir, "standalone", name) if pair else d["src"]
        if not required and not os.path.isfile(d["out"]):
            continue
        out.append(d)
    return out


# ------------------------------------------------------------------ static
def macho_header(path):
    raw = open(path, "rb").read(28)
    return struct.unpack("<7I", raw)


def install_name(path):
    raw = open(path, "rb").read()
    ncmds = struct.unpack_from("<I", raw, 16)[0]
    pos = 28
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", raw, pos)
        if cmd == 0xD:
            off = struct.unpack_from("<I", raw, pos + 8)[0]
            return raw[pos + off:pos + size].split(b"\0")[0].decode()
        pos += size
    return None


def load_commands(path):
    raw = open(path, "rb").read()
    ncmds = struct.unpack_from("<I", raw, 16)[0]
    pos, out = 28, []
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", raw, pos)
        out.append(cmd)
        pos += size
    return out


def check_static(a, log, im):
    import capstone
    from thumb2_armv6 import thumb1_v6_ok
    n = im["name"]
    h = Z.sha1(im["src"])
    log(h == im["src_sha"], "%s: input %s is the 3GS 3.1.3 (7E18) image (SHA-1 %s)" % (n, os.path.relpath(im["src"], a.root), h))
    if im["pair"]:
        h2 = Z.sha1(im["pair"])
        which = "the 3GS 3.1.2 (7D11)" if "3gs312" in im["pair"] else "the iPod touch 3G 3.1.3 (7E18)"
        log(h2 == im["pair_sha"], "%s: paired copy is %s cache's (SHA-1 %s)" % (n, which, h2))
        _m, _c, _s, _ft, _n, _sz, flags = macho_header(im["orig"])
        lcs = load_commands(im["orig"])
        rep = json.load(open(os.path.join(a.vc_dir, n + ".standalone.json")))
        log(not flags & (0x10 | 0x20 | 0x80000000) and 0x1E not in lcs and rep["rebases"] > 0,
            "%s: standalone input: header flags 0x%x (not prebound, not split-seg, not in a cache), %d rebases, %d binds "
            "(%d lazy made immediate), %d PIC stubs restored" % (n, flags, rep["rebases"], rep["binds"],
                                                                 rep["lazy_binds_made_immediate"],
                                                                 rep["counts"].get("picsymbolstub4_made_pic_again", 0)))
    ok, why = Z.is_signed_armv6(im["out"])
    hv = Z.sh(["otool", "-hv", im["out"]]).stdout.strip().splitlines()[-1].split()
    log(ok and im["ftype"] in hv, "%s: translation: %s; otool -hv: %s" % (n, why, " ".join(hv[:5])))
    if im["ftype"] == "DYLIB":
        nm = install_name(im["out"])
        log(nm == "/" + im["rel"], "%s: install name %s" % (n, nm))
    b = Z.segments(im["out"])
    objdump = ["--objdump=" + os.environ["LLVM_OBJDUMP"]] if os.environ.get("LLVM_OBJDUMP") else []
    for sname, lo, hi in Z.arm_ranges(b):
        r = Z.sh([sys.executable, os.path.join(ROOT, "scripts", "arm_insn_check.py")] + objdump +
                 ["--objdump-arg=--start-address=%s" % hex(lo), "--objdump-arg=--stop-address=%s" % hex(hi), im["out"]])
        first = (r.stdout.strip().splitlines() or [r.stderr.strip()[:200]])[0]
        log(r.returncode == 0, "%s: arm_insn_check %s [0x%x,0x%x): %s" % (n, sname, lo, hi, first.split(": ", 1)[-1]))
    rep = json.load(open(im["report"]))
    raw = open(im["out"], "rb").read()
    m = {int(k, 16): int(v, 16) for k, v in rep["map"].items()}
    entries = sorted(int(x, 16) for x in rep["entries"])
    native = {int(x, 16) for x in rep.get("native_entries", [])}
    cs_t = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB)
    n_t = n_n = 0
    bad = []
    for i, e in enumerate(entries):
        fo = Z.va2fo(b, e)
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
        w = struct.unpack_from("<I", raw, Z.va2fo(b, arm_at))[0]
        tgt = arm_at + 8 + (((w & 0xFFFFFF) ^ 0x800000) - 0x800000) * 4
        if h0 == 0x4778 and ((e & 3) or h1 == 0x46C0) and (w >> 24) == 0xEA and tgt == m.get(e):
            n_t += 1
        else:
            bad.append("entry 0x%x: no trampoline to its translation" % e)
    log(not bad and n_t + n_n == len(entries),
        "%s: %d entries: %d trampolines and %d native Thumb-1 functions verified" % (n, len(entries), n_t, n_n), bad[:10])
    ob = Z.segments(im["orig"])
    oraw = open(im["orig"], "rb").read()
    same, diff = 0, []
    for s in ob.sections:
        if s.name in CODE_SECTIONS or not s.size or not s.offset:
            continue
        ns = next((x for x in b.sections if x.name == s.name and x.segment_name == s.segment_name), None)
        a_bytes = oraw[s.offset:s.offset + s.size]
        n_bytes = raw[ns.offset:ns.offset + ns.size] if ns is not None and ns.virtual_address == s.virtual_address else None
        if a_bytes == n_bytes:
            same += 1
        else:
            diff.append("%s,%s" % (s.segment_name, s.name))
    log(not diff, "%s: %d data and metadata sections byte-identical to the input's at the same addresses" % (n, same), diff)


# ------------------------------------------------------------------ adr
def check_adr(a, log, im):
    import capstone
    try:
        import difftest as D
        from unicorn import UC_ARCH_ARM, UC_MODE_ARM, Uc
        from unicorn import arm_const as A
    except ImportError as e:
        # Without unicorn this check cannot run: a failure, unless left out with --skip-emulation.
        log(False, "%s: adr: cannot run without unicorn (%s); scripts/vot2g/deps.sh installs it, or leave the "
                   "emulation checks out with --skip-emulation" % (im["name"], e))
        return
    rep = json.load(open(im["report"]))
    m = {int(k, 16): int(v, 16) for k, v in rep["map"].items()}
    ob = Z.segments(im["orig"])
    oraw = open(im["orig"], "rb").read()
    text = ob.get_section("__text")
    cs = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB | capstone.CS_MODE_V8)
    cs.detail = True
    uc = Uc(UC_ARCH_ARM, UC_MODE_ARM)
    uc.ctl_set_cpu_model(A.UC_CPU_ARM_1176)
    D.map_image(uc, im["out"])
    regs = [getattr(A, "UC_ARM_REG_R%d" % i) for i in range(13)]
    checked, bad, jt = 0, [], 0

    def at(va):
        fo = text.offset + va - text.virtual_address
        return next(cs.disasm(oraw[fo:fo + 4], va, 1), None)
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
        if i1 is not None and i2 is not None and i1.mnemonic == "add.w" and i2.mnemonic == "mov" and i2.op_str.startswith("pc"):
            jt += 1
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
    log(not bad, "%s: %d PC-relative address computations (adr, adr.w) give the original's address in the translation "
        "(%d more are mov-pc jump-table bases, translated as a whole)" % (im["name"], checked, jt), bad)


# ------------------------------------------------------------------ interface
def exports(path):
    from macho_objc_dump import MachOImage
    img = MachOImage(path)
    e = img.all_exported_symbols()
    img.close()
    return e


def vs_imports(path):
    from macho_objc_dump import MachOImage
    try:
        img = MachOImage(path)
        s = sorted({sym for lib, sym, _w in img.all_imported_symbols() if lib == VS_INSTALL})
        img.close()
        return s
    except Exception:  # noqa: BLE001
        return []


def cfstring_constant(path, sym):
    """The text of an exported CFStringRef constant (the symbol's word points at a __cfstring entry)."""
    from macho_objc_dump import MachOImage
    img = MachOImage(path)
    try:
        e = (img.exports or {}).get(sym)
        if not e or "offset" not in e:
            return None
        addr = Z.segments(path).get_segment("__TEXT").virtual_address + e["offset"]   # offsets are from the header
        ptr = img.read_u32_va(addr)
        _isa, fl, sptr, ln = struct.unpack("<4I", img.read_at_offset(img.vmaddr_to_offset(ptr), 16))
        if fl == 0x7D0:
            return img.read_at_offset(img.vmaddr_to_offset(sptr), ln * 2).decode("utf-16-le", "replace")
        return img.read_cstring_va(sptr, ln + 1)
    except Exception:  # noqa: BLE001
        return None
    finally:
        img.close()


def objc_class(path, name):
    from macho_objc_dump import MachOImage
    img = MachOImage(path)
    meta = img.parse_objc()
    img.close()
    for c in meta["classes"]:
        if c["name"] == name:
            return c
    return None


def check_interface(a, log, ims):
    import link_check as L
    vs = next(im for im in ims if im["name"] == "VoiceServices")["out"]
    rw = os.path.join(a.stage, VS_REL)
    ca, cb = objc_class(rw, "VSSpeechSynthesizer"), objc_class(vs, "VSSpeechSynthesizer")

    def meths(c):
        return sorted(["-" + x["name"] for x in c["instance_methods"]] + ["+" + x["name"] for x in c["class_methods"]])

    def frame(t):
        """A method type encoding reduced to what the calling convention sees: each argument's frame offset
        and kind, with struct names, field names and what a pointer points to left out (VOT2G's compiler
        spells ^{__VSSpeech=} out in full and names {?=ii} _NSRange)."""
        t = re.sub(r'"[^"]*"', "", t)
        out, i = [], 0
        while i < len(t):
            if t.startswith("^{", i):            # a pointer to a struct: just a pointer
                depth, j = 0, i + 1
                while True:
                    depth += {"{": 1, "}": -1}.get(t[j], 0)
                    j += 1
                    if depth == 0:
                        break
                out.append("^v")
                i = j
            elif t[i] == "{":                    # a struct by value: its fields, unnamed
                k = t.index("=", i)
                out.append("{")
                i = k + 1
            else:
                out.append(t[i].lower() if t[i] in "IL" else t[i])
                i += 1
        return "".join(out)

    def types(c):
        return {("-" if k == "instance_methods" else "+") + x["name"]: x.get("types", "")
                for k in ("instance_methods", "class_methods") for x in c[k]}

    def ivars(c):
        return [(x["name"], x["type"], x["offset"], x["size"]) for x in c.get("ivars", [])]
    if ca is None or cb is None:
        log(False, "VSSpeechSynthesizer missing (rewrite: %s, 3GS: %s)" % (ca is not None, cb is not None))
    else:
        ma, mb = meths(ca), meths(cb)
        ta, tb = types(ca), types(cb)
        spelled = sorted(k for k in ta if k in tb and ta[k] != tb[k])
        frames = [k for k in spelled if frame(ta[k]) != frame(tb[k])]
        log(ma == mb and ca.get("superclass") == cb.get("superclass") and not frames,
            "VSSpeechSynthesizer: %d methods in VOT2G's rewrite, %d in the 3GS build, %s; superclass %s / %s; type encodings "
            "the same argument frames (%d spelled differently: struct names only)"
            % (len(ma), len(mb), "the same names" if ma == mb else "DIFFERENT", ca.get("superclass"), cb.get("superclass"),
               len(spelled)),
            ["only in the rewrite: " + x for x in sorted(set(ma) - set(mb))] + ["only in the 3GS: " + x for x in sorted(set(mb) - set(ma))]
            + ["%s: rewrite %s, 3GS %s" % (k, ta[k], tb[k]) for k in frames])
        ia, ib = ivars(ca), ivars(cb)
        log(ia == ib, "VSSpeechSynthesizer instance variables: %s (%d)" % ("the same names, types, offsets and sizes" if ia == ib
                                                                          else "DIFFERENT", len(ib)),
            [] if ia == ib else ["rewrite: %s" % ia, "3GS: %s" % ib])
    eo, er = exports(vs), exports(rw)
    users = []
    for dp, _dn, fns in os.walk(a.stage):
        for fn in fns:
            p = os.path.join(dp, fn)
            if not os.path.islink(p) and L.is_macho(p) and not p.endswith(VS_REL):
                s = vs_imports(p)
                if s:
                    users.append((os.path.relpath(p, a.stage), s))
    for im in ims:
        if im["name"] != "VoiceServices":
            s = vs_imports(im["out"])
            if s:
                users.append((im["rel"], s))
    for spec in a.target:
        name, rest = spec.split("=", 1)
        rootfs = rest.partition(",")[0]
        for rel in (SB_REL, PREFS_REL):
            p = os.path.join(rootfs, rel)
            if rootfs != "-" and os.path.isfile(p):
                users.append(("%s %s" % (name, rel), vs_imports(p)))
    rows, missing, rewrite_only = [], [], []
    for who, syms in users:
        funcs = [s for s in syms if not re.match(r"_k[A-Z]|___", s)]
        miss = [s for s in syms if s not in eo]
        only_rw = [s for s in syms if s in er - eo]
        rows.append("%s: %d symbols (%d functions, %d data), %s" % (who, len(syms), len(funcs), len(syms) - len(funcs),
                                                                   "all exported by the 3GS build" if not miss else "MISSING " + ", ".join(miss)))
        missing += miss
        rewrite_only += only_rw
    log(not missing, "every symbol taken from VoiceServices is exported by the translated 3GS build (%d exports)" % len(eo), rows)
    log(not rewrite_only, "%d symbols only VOT2G's rewrite exports (%s...); none is taken by anything above"
        % (len(er - eo), ", ".join(sorted(er - eo)[:4])), ["taken: " + s for s in sorted(set(rewrite_only))])
    consts = sorted({s for _w, syms in users for s in syms if s.startswith("_kVS")})
    diff, same = [], 0
    for s in consts:
        va, vb = cfstring_constant(rw, s), cfstring_constant(vs, s)
        if va is not None and va == vb:
            same += 1
        else:
            diff.append("%s: rewrite %r, 3GS %r" % (s, va, vb))
    log(not diff and same == len(consts), "%d CFString constants (kVS*) taken by these binaries have the same text in both builds"
        % same, diff)


# ------------------------------------------------------------------ speech
def check_speech(a, log, ims):
    vs = next(im for im in ims if im["name"] == "VoiceServices")
    rw = os.path.join(a.stage, VS_REL)
    for label, args in (("VOT2G's rewrite (stage/rootfs) against the translated 3GS VoiceServices, both on the ARM1176",
                         ["--a", rw, "--b", vs["out"]]),
                        ("the ARMv7 original (Cortex-A8) against its translation (ARM1176)",
                         ["--a", vs["orig"], "--a-cpu", "a8", "--b", vs["out"]])):
        out = os.path.join(a.vc_dir, "speech_wire_%s.json" % ("rewrite" if "rewrite" in label else "original"))
        r = subprocess.run([sys.executable, "-B", os.path.join(HERE, "vs_speech_wire.py")] + args + ["--json", out],
                           capture_output=True, text=True)
        lines = r.stdout.strip().splitlines()
        log(r.returncode == 0, "speech requests to voiced, %s: %s" % (label, lines[-1] if lines else r.stderr.strip()[-300:]),
            lines[:-1])


# ------------------------------------------------------------------ target
_REF = None


def reference(a, ims):
    global _REF
    if _REF is None:
        ref = Z.ObjC()
        ref.add_cache(a.ref_cache)
        sb3 = os.path.join(a.vc_fw, "3gs", SB_REL)
        if os.path.isfile(sb3):
            ref.add_path(sb3)
        for im in ims:
            ref.add_path(im["orig"])
        _REF = ref
    return _REF


def used_classes(path, ref):
    from macho_objc_dump import MachOImage
    img = MachOImage(path)
    used = set()
    for _lib, sym, _weak in img.all_imported_symbols():
        for p in ("_OBJC_CLASS_$_", "_OBJC_METACLASS_$_"):
            if sym.startswith(p):
                used.add(sym[len(p):])
    own = Z.ObjC()
    own.add(img)
    for e in own.cls.values():
        if e["super"]:
            used.add(e["super"])
    by_name = {v for v in Z.cfstrings(img) if v in ref.cls}     # NSClassFromString(@"...")
    img.close()
    return sorted(used | by_name), own, by_name


def check_target(a, log, spec, ims):
    import link_check as L
    from macho_objc_dump import MachOImage
    name, rest = spec.split("=", 1)
    # (device names and so root filesystem folders have commas: a folder is taken whole, else the cache follows the last comma)
    rootfs, cache = (rest, "") if os.path.isdir(rest) else rest.rpartition(",")[::2]
    if rootfs == "-":
        rootfs = os.path.join(a.vc_dir, "empty-rootfs")
        os.makedirs(rootfs, exist_ok=True)
    cache = cache or os.path.join(rootfs, CACHE_REL)
    sb = os.path.join(rootfs, SB_REL)
    tgt = L.Target(rootfs, cache, [a.vc_root, a.stage])
    host = ["/" + SB_REL] if os.path.isfile(sb) else []
    ref = reference(a, ims)
    tm = Z.ObjC()
    tm.add_cache(cache)
    if host:
        tm.add_path(sb)
    for tree in (a.stage, a.vc_root):
        for dp, _dn, fns in os.walk(tree):
            for fn in fns:
                p = os.path.join(dp, fn)
                if not os.path.islink(p) and L.is_macho(p) and not (tree == a.stage and p.endswith(VS_REL)):
                    tm.add_path(p)
    for im in ims:
        if im["name"] == "VoiceDial" and name.startswith("iPod"):
            log(None, "%s: VoiceDial: not checked (an iPod touch payload leaves VoiceDial out)" % name)
            continue
        r = L.check_binary(tgt, im["out"], host, want_sel=False)
        libs = ["%s (%s)" % (x["path"], {"extra": "VOT2G's build (build/voicecontrol or stage/rootfs)", "cache": "dyld cache",
                                         "rootfs": "root filesystem"}.get(x["found"], "MISSING")) for x in r["libs"]]
        log(not (r["missing_libs"] or r["missing_syms"]),
            "%s: %s: link_check: %d libraries, %d missing; %d bound symbols, %d missing (%d weak missing)"
            % (name, im["name"], len(r["libs"]), len(r["missing_libs"]), r["nsyms"], len(r["missing_syms"]), len(r["missing_weak_syms"])),
            libs + ["missing library: " + x for x in r["missing_libs"]] + ["missing symbol: " + x for x in r["missing_syms"]])
        img = MachOImage(im["out"])
        sels = L.selrefs(img)
        img.close()
        used, own, by_name = used_classes(im["out"], ref)
        rows, missing, missing_cls = [], [], []
        for c in used:
            if c not in ref.cls:
                continue
            if c not in tm.cls:
                if c in by_name and not host:
                    rows.append("%s: not checked (looked up by name; no SpringBoard given)" % c)
                    continue
                missing_cls.append(c)
                continue
            need = sorted(s for s in sels if ref.implements(c, s))
            lack = [s for s in need if not tm.implements(c, s) or (c, s) in a.drop]
            if lack:
                rows.append("%s: MISSING on %s: %s" % (c, name, ", ".join(lack)))
            missing += ["%s %s" % (c, s) for s in lack]
        log(not missing and not missing_cls,
            "%s: %s: Objective-C class by class: %d classes it uses by name, %d selectors; %s"
            % (name, im["name"], len(used), len(sels), "every method the 3GS class has is on the target" if not missing and not missing_cls
               else "%d methods and %d classes missing" % (len(missing), len(missing_cls))),
            rows + ["class missing on the target: " + c for c in missing_cls])
        nowhere = sorted(sels - tm.anywhere() - ref.anywhere())
        if nowhere:
            log(None, "%s: %s: %d selectors no class implements on the 3GS or the target (delegate callbacks and the like): %s"
                % (name, im["name"], len(nowhere), ", ".join(nowhere[:12])))


# ------------------------------------------------------------------ difftest
def check_difftest(a, log, im):
    out = os.path.join(a.vc_dir, im["name"] + ".difftest.json")
    r = subprocess.run([sys.executable, "-B", os.path.join(T421, "difftest.py"), "--orig", im["orig"], "--new", im["out"],
                        "--report", im["report"], "--trials", str(a.trials), "--seed", str(a.seed), "--json", out],
                       capture_output=True, text=True)
    try:
        res = json.load(open(out))["result"]
    except (OSError, ValueError, KeyError):
        log(False, "%s: difftest did not run: %s" % (im["name"], (r.stderr.strip()[-400:] or r.stdout.strip()[-400:])))
        return None
    log(r.returncode == 0 and res["mismatch"] == 0,
        "%s: difftest (seed %d): %d functions, %d runs: %d identical, %d faulted identically, %d timed out in both, "
        "%d inconclusive (a random pointer read changed code bytes), %d the emulator could not run as the original, "
        "%d MISMATCHES" % (im["name"], a.seed, res["functions"], res["runs"], res["same"], res["same_both_fault"],
                           res["same_both_timeout"], res["inconclusive_read_code"], res["orig_emulator_invalid_insn"], res["mismatch"]))
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=ROOT)
    ap.add_argument("--vc-dir")
    ap.add_argument("--stage")
    ap.add_argument("--target", action="append", default=[], help="NAME=ROOTFS[,CACHE] (repeatable; ROOTFS - for none)")
    ap.add_argument("--ref-cache", help="the 3GS 3.1.3 dyld cache (default <root>/vot/incoming/3gs_dyld_shared_cache_armv7)")
    ap.add_argument("--trials", type=int, default=8)
    ap.add_argument("--seed", type=int, default=313)
    ap.add_argument("--only", default="static,adr,interface,speech,target,difftest")
    ap.add_argument("--skip-emulation", action="store_true", help="skip adr, speech and difftest (no unicorn)")
    ap.add_argument("--out", help="also write the results here (default <vc-dir>/verify.txt)")
    ap.add_argument("--test-drop", action="append", default=[], metavar="CLASS:SELECTOR",
                    help="testing only (scripts/vot2g/test_voicecontrol.sh): treat this method as missing on every target")
    a = ap.parse_args()
    import lief
    lief.logging.disable()
    a.root = os.path.abspath(a.root)
    a.vc_dir = a.vc_dir or os.path.join(a.root, "build", "voicecontrol")
    a.vc_root = os.path.join(a.vc_dir, "rootfs")
    a.vc_fw = os.path.join(a.root, "vot", "voicecontrol")
    a.stage = a.stage or os.path.join(a.root, "stage", "rootfs")
    a.rootfs_3gs = os.path.join(a.root, "vot", "3gs_3.1.3")
    a.ref_cache = a.ref_cache or os.path.join(a.root, "vot", "incoming", "3gs_dyld_shared_cache_armv7")
    if not os.path.isfile(a.ref_cache):
        a.ref_cache = os.path.join(a.root, "tmp_rootfs", "3gs_dyld_shared_cache_armv7")
    a.drop = {tuple(x.split(":", 1)) for x in a.test_drop}
    only = set(a.only.split(","))
    if a.skip_emulation:
        only -= {"adr", "speech", "difftest"}
    ims = images(a)
    for im in ims:
        for p in (im["src"], im["orig"], im["out"], im["report"]):
            if not os.path.isfile(p):
                raise SystemExit("missing %s (scripts/vot2g/build_voicecontrol.sh makes build/voicecontrol)" % p)
    log = Z.Log()
    log(None, "images: %s" % ", ".join(im["name"] for im in ims) +
        ("" if any(im["name"] == "VoiceDial" for im in ims) else " (no VoiceDial: built only with the 3GS 3.1.2 cache)"))
    for im in ims:
        if "static" in only:
            check_static(a, log, im)
        if "adr" in only:
            check_adr(a, log, im)
    if "interface" in only:
        check_interface(a, log, ims)
    if "speech" in only:
        check_speech(a, log, ims)
    if "target" in only:
        for spec in a.target:
            check_target(a, log, spec, ims)
    if "difftest" in only:
        tot = {"functions": 0, "runs": 0, "mismatch": 0}
        for im in ims:
            res = check_difftest(a, log, im)
            if res:
                for k in tot:
                    tot[k] += res[k]
        log(None, "difftest in all: %d functions, %d runs, %d mismatches" % (tot["functions"], tot["runs"], tot["mismatch"]))
    summary = "voicecontrol_verify: %d checks failed" % log.fails if log.fails else "voicecontrol_verify: all checks passed"
    print(summary)
    out = a.out or os.path.join(a.vc_dir, "verify.txt")
    with open(out, "w") as f:
        f.write("\n".join(log.lines + [summary]) + "\n")
    sys.exit(1 if log.fails else 0)


if __name__ == "__main__":
    main()
