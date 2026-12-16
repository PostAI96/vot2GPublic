#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tests UIAccessibility's OpenGLES bundle fix (src/UIAccessibility/UIAccessibilityLoader.m,
UIATakeOpenGLESBundleReference; docs/voicecontrol-313.md, "The OpenGLES bundle fix").

    scripts/vot2g/test_ogl_fix.py [--binary <UIAccessibility>] [--nofix-binary <--no-ogl-fix build>]
                                  [--static-only] [-v]

Without --binary it builds what it needs first, into a temporary folder, with scripts/build_m3.sh --uia-only
(a normal build and one with --no-ogl-fix); stage/rootfs is not touched.

Static checks (Python's standard library, otool, nm and llvm-objdump; --static-only runs only these, which is
what scripts/m3_static_checks.sh does on every build):
  * the normal build has the fix: its function, its once-flag, the framework path, and the imports it calls;
  * the fix function calls, in this order, OSAtomicCompareAndSwap32Barrier (once per process),
    CFURLCreateFromFileSystemRepresentation (with the path's 45 bytes, as a folder), CFBundleCreate (the
    reference it keeps) and CFRelease once (the URL; which object is checked in the emulator below), nothing else;
  * +[UIAccessibilityLoader _accessibilityStartServer] calls it exactly once, before its first
    -_loadAXBundleForBundle:didLoad: and -_accessibilityBundlesForBundle: (the walk) and before it installs the
    NSBundle hook (UIAccessibilityInstallSafeCategory), the only two places the walk runs;
  * the --no-ogl-fix build has none of it.
Emulator checks (Unicorn on the ARM1176 model, scripts/emu/macho_loader.py, with Python standing in for
CoreFoundation and libSystem; the fakes keep retain counts):
  * a CFBundle that NSBundle already holds (count 1) goes to 2 and is never released by the fix, so Apple's
    one release leaves it at 1, alive; a CFBundle not made yet is made with count 1, ours;
  * the URL is made from exactly /System/Library/Frameworks/OpenGLES.framework, as a folder, and released;
  * the bundle is kept in UIAOpenGLESBundle; a second call (the server started again) does nothing at all;
  * no URL: no bundle call, no crash.
Prints PASS/FAIL lines (FAIL always, PASS with -v), then "test_ogl_fix: N passed, M failed".
"""

import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
PATH = "/System/Library/Frameworks/OpenGLES.framework"
FIX_FN = "_UIATakeOpenGLESBundleReference"
FIX_CALLS = ["_OSAtomicCompareAndSwap32Barrier", "_CFURLCreateFromFileSystemRepresentation", "_CFBundleCreate", "_CFRelease"]


class Report:
    def __init__(self, verbose):
        self.verbose = verbose
        self.passed = 0
        self.failed = 0

    def check(self, desc, ok, detail=""):
        if ok:
            self.passed += 1
            if self.verbose:
                print("PASS: " + desc)
        else:
            self.failed += 1
            print("FAIL: " + desc + (("\n      " + str(detail).replace("\n", "\n      ")) if detail else ""))


# ---------------------------------------------------------------- static
def find_objdump():
    for c in (os.environ.get("LLVM_OBJDUMP"), "/opt/homebrew/opt/llvm/bin/llvm-objdump", "/usr/local/opt/llvm/bin/llvm-objdump",
              shutil.which("llvm-objdump")):
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    try:
        out = subprocess.run(["xcrun", "--find", "llvm-objdump"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                             universal_newlines=True).stdout.strip()
        if out:
            return out
    except OSError:
        pass
    return None


def run(cmd):
    return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True).stdout


class MachO:
    """Just enough of a thin 32-bit Mach-O: segments (vmaddr -> file offset), to read literals and strings."""

    def __init__(self, path):
        with open(path, "rb") as f:
            self.data = f.read()
        magic, _ct, _cs, _ft, ncmds = struct.unpack_from("<5I", self.data, 0)
        if magic != 0xFEEDFACE:
            raise ValueError("not a thin 32-bit Mach-O")
        self.segs = []
        off = 28
        for _ in range(ncmds):
            cmd, size = struct.unpack_from("<2I", self.data, off)
            if cmd == 0x1:
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<4I", self.data, off + 24)
                self.segs.append((vmaddr, vmsize, fileoff, filesize))
            off += size

    def off(self, va):
        for vmaddr, _vmsize, fileoff, filesize in self.segs:
            if vmaddr <= va < vmaddr + filesize:
                return fileoff + va - vmaddr
        return None

    def u32(self, va):
        o = self.off(va)
        return None if o is None else struct.unpack_from("<I", self.data, o)[0]

    def cstr(self, va):
        o = self.off(va)
        if o is None:
            return None
        end = self.data.find(b"\0", o)
        return self.data[o:end].decode("latin-1") if end >= 0 else None


def stub_names(binary):
    names = {}
    for line in run(["otool", "-Iv", binary]).splitlines():
        m = re.match(r"\s*0x([0-9a-fA-F]+)\s+\d+\s+(\S+)", line)
        if m:
            names[int(m.group(1), 16)] = m.group(2)
    return names


def functions(dis):
    """llvm-objdump -d text -> {name: [(addr, mnemonic, operands)]}"""
    out, cur = {}, None
    for line in dis.splitlines():
        m = re.match(r"^[0-9a-f]+ <(.+)>:$", line)
        if m:
            cur = out.setdefault(m.group(1), [])
            continue
        m = re.match(r"^\s+([0-9a-f]+):\s+(\S+)\s*(.*)$", line)
        if m and cur is not None:
            cur.append((int(m.group(1), 16), m.group(2), m.group(3)))
    return out


def calls(insns, stubs, macho):
    """[(addr, callee)] for every bl, the callee named through the stub table; objc_msgSend gets its selector."""
    lit, sel, out = {}, {}, []
    for addr, mn, ops in insns:
        m = re.match(r"(r\d+), \[pc, #(-?0x[0-9a-f]+|-?\d+)\]\s+@ 0x([0-9a-f]+)", ops)
        if mn == "ldr" and m:
            lit[m.group(1)] = macho.u32(int(m.group(3), 16))
            continue
        m = re.match(r"(r\d+), \[pc, (r\d+)\]$", ops)
        if mn == "ldr" and m and lit.get(m.group(2)) is not None:
            ref = (lit[m.group(2)] + addr + 8) & 0xFFFFFFFF
            p = macho.u32(ref)
            sel[m.group(1)] = macho.cstr(p) if p is not None else None
            continue
        m = re.match(r"0x([0-9a-f]+)(?: <([^>]+)>)?", ops)
        if mn == "bl" and m:
            target = int(m.group(1), 16)
            name = stubs.get(target) or (m.group(2) or "").split("+")[0] or hex(target)
            if name == "_objc_msgSend":
                name += "(" + str(sel.get("r1")) + ")"
            out.append((addr, name))
    return out


def static_checks(rep, binary, nofix):
    od = find_objdump()
    if od is None:
        rep.check("llvm-objdump found (LLVM_OBJDUMP, Homebrew llvm, the PATH or xcrun)", False)
        return
    nm = run(["nm", "-m", binary])
    stubs = stub_names(binary)
    imports = set(stubs.values())
    rep.check("the fix function is there (%s)" % FIX_FN, re.search(r"non-external %s$" % FIX_FN, nm, re.M) is not None)
    rep.check("its once-per-process flag and the pointer it keeps are there (sOpenGLESBundleTaken, UIAOpenGLESBundle)",
              "_sOpenGLESBundleTaken" in nm and "_UIAOpenGLESBundle" in nm)
    rep.check("UIAOpenGLESBundle is not exported", re.search(r"\bexternal _UIAOpenGLESBundle\b", nm) is None
              or "non-external" in [l for l in nm.splitlines() if "_UIAOpenGLESBundle" in l][0])
    rep.check("it imports what the fix calls: %s" % ", ".join(FIX_CALLS), all(c in imports for c in FIX_CALLS),
              sorted(set(FIX_CALLS) - imports))
    with open(binary, "rb") as f:
        raw = f.read()
    rep.check("the framework path is in the file: %s" % PATH, (PATH + "\0").encode() in raw)
    macho = MachO(binary)
    fns = functions(run([od, "-d", "--no-show-raw-insn", "--triple=armv6-apple-ios", binary]))
    fix = fns.get(FIX_FN, [])
    seq = [c for _a, c in calls(fix, stubs, macho)]
    rep.check("the fix calls exactly %s, in that order (no CFRetain needed: CFBundleCreate's +1 is the reference)"
              % " -> ".join(FIX_CALLS), seq == FIX_CALLS, seq)
    # the CFURLCreateFromFileSystemRepresentation call gets r2 = 45 (the path's length) and r3 = 1 (a folder)
    before = []
    for addr, mn, ops in fix:
        if mn == "bl" and stubs.get(int(ops.split()[0], 16) if ops.startswith("0x") else -1) == "_CFURLCreateFromFileSystemRepresentation":
            break
        before.append((mn, ops))
    regs = {}
    for mn, ops in before:
        m = re.match(r"(r\d), #(0x[0-9a-f]+|\d+)$", ops)
        if mn == "mov" and m:
            regs[m.group(1)] = int(m.group(2), 0)
    rep.check("the URL is made from the path's %d bytes, as a folder (r2=%d, r3=1)" % (len(PATH), len(PATH)),
              regs.get("r2") == len(PATH) and regs.get("r3") == 1, regs)
    start = fns.get("+[UIAccessibilityLoader _accessibilityStartServer]", [])
    sc = calls(start, stubs, macho)
    names = [c for _a, c in sc]
    idx = lambda pred: next((i for i, c in enumerate(names) if pred(c)), None)  # noqa: E731
    i_fix = idx(lambda c: c == FIX_FN)
    i_load = idx(lambda c: c == "_objc_msgSend(_loadAXBundleForBundle:didLoad:)")
    i_walk = idx(lambda c: c == "_objc_msgSend(_accessibilityBundlesForBundle:)")
    i_hook = idx(lambda c: c == "_UIAccessibilityInstallSafeCategory")
    rep.check("_accessibilityStartServer calls the fix exactly once", names.count(FIX_FN) == 1, names)
    rep.check("... before its first -_loadAXBundleForBundle:didLoad:, the walk (-_accessibilityBundlesForBundle:) and the NSBundle hook",
              None not in (i_fix, i_load, i_walk, i_hook) and i_fix < i_load < i_walk < i_hook,
              "fix %s, load %s, walk %s, hook %s: %s" % (i_fix, i_load, i_walk, i_hook, names))
    others = [n for n, ins in fns.items() if n not in (FIX_FN, "+[UIAccessibilityLoader _accessibilityStartServer]")
              and any(c == FIX_FN for _a, c in calls(ins, stubs, macho))]
    rep.check("nothing else calls the fix", not others, others)
    if nofix:
        nm0 = run(["nm", "-m", nofix])
        with open(nofix, "rb") as f:
            raw0 = f.read()
        rep.check("the --no-ogl-fix build has none of it (function, flag, path, CFBundleCreate import)",
                  FIX_FN not in nm0 and "_sOpenGLESBundleTaken" not in nm0 and PATH.encode() not in raw0
                  and "_CFBundleCreate" not in set(stub_names(nofix).values()))


# ---------------------------------------------------------------- emulator
CFBUNDLE_TYPE = 0x22
CFURL_TYPE = 0x1D


def emulator_checks(rep, binary):
    sys.path.insert(0, os.path.join(REPO, "scripts", "emu"))
    import lief  # noqa: E402
    from unicorn import UC_MODE_ARM  # noqa: E402
    from unicorn import arm_const as a  # noqa: E402

    import macho_loader as ml  # noqa: E402

    tmp = tempfile.mkdtemp(prefix="vot2g-oglfix.")
    parsed = lief.parse(binary)  # kept: its symbols are only valid while the parsed binary is alive
    sym = {s.name: s.value for s in parsed.symbols if s.value}

    def ret(uc, v):
        uc.reg_write(a.UC_ARM_REG_R0, v & 0xFFFFFFFF)

    class World:
        """The fake process: objects in emulator memory, and their retain counts."""

        def __init__(self, emu):
            self.emu = emu
            self.rc = {}

        def obj(self, words, size=None):
            size = size or max(len(words) * 4, 16)
            p = self.emu.heap_alloc(size)
            self.emu.uc.mem_write(p, b"\0" * size)
            self.emu.uc.mem_write(p, struct.pack("<%dI" % len(words), *words))
            return p

    class CF:
        """CoreFoundation's side: objects with retain counts, CFBundleCreate's one-bundle-per-folder table."""

        def __init__(self, world, existing_rc=None, url_fails=False):
            self.w = world
            self.calls = []
            self.url_fails = url_fails
            self.bundle = None
            if existing_rc is not None:  # NSBundle (the walk) made it already
                self.bundle = world.obj([0, CFBUNDLE_TYPE << 8], 0x40)
                world.rc[self.bundle] = existing_rc
            self.urls = {}
            self.released = []

        def create(self, url):
            if url not in self.urls or self.urls[url] != PATH:
                raise AssertionError("CFBundleCreate on a URL that is not OpenGLES.framework's")
            if self.bundle is None:
                self.bundle = self.w.obj([0, CFBUNDLE_TYPE << 8], 0x40)
                self.w.rc[self.bundle] = 1
            else:
                self.w.rc[self.bundle] += 1
            return self.bundle

    def install(world, cf):
        def s_cas(e, uc):
            old, new, ptr, _ = e.read_regs(4)
            cf.calls.append("CAS")
            if e.read_u32(ptr) == old:
                e.write_u32(ptr, new)
                ret(uc, 1)
            else:
                ret(uc, 0)

        def s_url_fsr(e, uc):
            _alloc, buf, n, isdir = e.read_regs(4)
            path = bytes(uc.mem_read(buf, n)).decode("latin-1")
            cf.calls.append(("URLfsr", path, n, isdir))
            if cf.url_fails:
                ret(uc, 0)
                return
            u = world.obj([0, CFURL_TYPE << 8])
            world.rc[u] = 1
            cf.urls[u] = path if isdir == 1 else path + "(file)"
            ret(uc, u)

        def s_create(e, uc):
            _alloc, u, _, _ = e.read_regs(4)
            cf.calls.append(("Create", u))
            ret(uc, cf.create(u))

        def s_release(e, uc):
            o = e.read_regs(1)[0]
            cf.calls.append(("Release", o))
            cf.released.append(o)
            if world.rc.get(o, 0) <= 0:
                e.abort_reason = "CFRelease on 0x%x, whose count is already %d" % (o, world.rc.get(o, 0))
                uc.emu_stop()
                return
            world.rc[o] -= 1

        ml.STUB_HANDLERS.update({
            "_OSAtomicCompareAndSwap32Barrier": s_cas, "_CFURLCreateFromFileSystemRepresentation": s_url_fsr,
            "_CFBundleCreate": s_create, "_CFRelease": s_release,
        })

    def fresh(**kw):
        emu = ml.MachOEmulator(binary, a.UC_CPU_ARM_1176, UC_MODE_ARM, tts_resources_dir=tmp)
        w = World(emu)
        cf = CF(w, **kw)
        install(w, cf)
        return emu, w, cf

    def call(emu, name):
        return emu.call(sym[name], (), thumb=False)

    missing = [s for s in (FIX_FN, "_UIAOpenGLESBundle", "_sOpenGLESBundleTaken") if s not in sym]
    rep.check("the normal build has the symbols the emulator test calls", not missing, missing)
    if missing:
        return
    emu, w, cf = fresh(existing_rc=1)
    call(emu, FIX_FN)
    b = cf.bundle
    rep.check("a CFBundle NSBundle already holds (count 1) is at 2 after the fix", w.rc[b] == 2, w.rc[b])
    rep.check("the fix never releases the bundle", b not in cf.released, cf.calls)
    urls = [c for c in cf.calls if isinstance(c, tuple) and c[0] == "URLfsr"]
    rep.check("the URL is made from %s (%d bytes), as a folder" % (PATH, len(PATH)), urls == [("URLfsr", PATH, len(PATH), 1)], urls)
    rel = [c[1] for c in cf.calls if isinstance(c, tuple) and c[0] == "Release"]
    rep.check("the URL is released, and nothing else", len(rel) == 1 and rel[0] in cf.urls and w.rc[rel[0]] == 0, cf.calls)
    rep.check("the bundle is kept in UIAOpenGLESBundle", emu.read_u32(sym["_UIAOpenGLESBundle"]) == b)
    w.rc[b] -= 1  # Apple's _eagl_init_once: CFRelease(CFBundleGetBundleWithIdentifier("com.apple.opengles"))
    rep.check("after Apple's one release the bundle is still alive (count 1, NSBundle's)", w.rc[b] == 1, w.rc[b])
    n = len(cf.calls)
    call(emu, FIX_FN)
    rep.check("called again (the server restarted), it does nothing but find its flag set",
              cf.calls[n:] == ["CAS"] and w.rc[b] == 1, cf.calls[n:])

    emu, w, cf = fresh()
    call(emu, FIX_FN)
    b = cf.bundle
    rep.check("a CFBundle not made yet is made, with count 1 (ours)", b is not None and w.rc[b] == 1)
    w.rc[b] += 1  # the walk: NSBundle's CFBundleCreate finds it and retains it
    w.rc[b] -= 1  # Apple's release
    rep.check("then NSBundle's reference and Apple's release leave it at 1, alive", w.rc[b] == 1)

    emu, w, cf = fresh(url_fails=True)
    call(emu, FIX_FN)
    rep.check("no URL: no CFBundleCreate, nothing released, nothing kept, no crash",
              not any(isinstance(c, tuple) and c[0] in ("Create", "Release") for c in cf.calls)
              and emu.read_u32(sym["_UIAOpenGLESBundle"]) == 0, cf.calls)


def build(out, *opts):
    b = subprocess.run(["bash", os.path.join(REPO, "scripts", "build_m3.sh"), "--uia-only", out] + list(opts),
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
    if b.returncode != 0 or not os.path.isfile(out):
        print(b.stdout[-3000:])
        print("STOPPED: build_m3.sh --uia-only %s %s failed (exit %d)" % (out, " ".join(opts), b.returncode))
        sys.exit(1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--binary", help="a normal UIAccessibility (default: build one now)")
    ap.add_argument("--nofix-binary", help="a --no-ogl-fix UIAccessibility (default: build one now, unless --binary is given)")
    ap.add_argument("--static-only", action="store_true", help="only the static checks (no emulator; standard library only)")
    ap.add_argument("-v", action="store_true")
    args = ap.parse_args()
    if args.binary is None:
        d = tempfile.mkdtemp(prefix="vot2g-oglfix-build.")
        args.binary = os.path.join(d, "normal", "UIAccessibility")
        build(args.binary)
        args.nofix_binary = args.nofix_binary or os.path.join(d, "nofix", "UIAccessibility")
        build(args.nofix_binary, "--no-ogl-fix")
    rep = Report(args.v)
    static_checks(rep, args.binary, args.nofix_binary)
    if not args.static_only:
        emulator_checks(rep, args.binary)
    print("test_ogl_fix: %d passed, %d failed" % (rep.passed, rep.failed))
    return 0 if rep.failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
