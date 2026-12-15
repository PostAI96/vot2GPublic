#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Do two VoiceServices builds send voiced the same speech requests? (VOT2G Voice Control, 3.1.3)

With --voice-control yes the payload swaps VOT2G's speech-only VoiceServices rewrite (src/VoiceServices) for
the 3GS's own VoiceServices translated to ARMv6. voiced is the same file in both payloads, so what it is
asked to say, how fast, how high, how loud and in which language reaches it only through the Mach messages
VoiceServices' MIG client routines build. This runs those routines of each build in Unicorn, with the same
arguments, and compares the messages byte for byte:

  remote_VSSpeechBegin      (the text as UTF-16, voice, rate, pitch, volume, output file, marks, language,
                             fail-if-busy, maintain-input), over a fixed set of phrases and parameter values
  remote_VSSpeechSetRate / SetPitch / SetVolume, Pause / Stop (at next mark or now), Continue, IsActive
  remote_VSKeepAliveMaintain / Cancel (when both builds have them)

mach_msg is intercepted: the request is recorded, and a reply is written into the receive buffer (a
successful one, then a MIG error, then a malformed one), so the reply parsing (the returned code and the
"succeeded" byte) is compared too. Everything else the routines call (memset, memcpy, mig_strncpy, the
reply-port calls) is implemented here. The reference run can also be the untranslated ARMv7 original on
the Cortex-A8 model (--orig-v7), which checks the translation along the way.

What this does NOT cover: the Objective-C and CoreFoundation layers above these routines (how a
VSSpeechSynthesizer call becomes these arguments) and the notifications voiced sends back (mark ranges,
started/finished); docs/voicecontrol-313.md says how those are compared on a phone.

Usage: vs_speech_wire.py --a VS_A --b VS_B [--a-cpu 1176|a8] [--b-cpu 1176|a8] [--json OUT] [-v]
Exit status 1 on any difference.
"""
import argparse
import itertools
import json
import struct
import sys

import lief
from unicorn import UC_ARCH_ARM, UC_HOOK_CODE, UC_MODE_ARM, UC_MODE_THUMB, Uc, UcError
from unicorn import arm_const as A

lief.logging.disable()

STUBS, STUBS_SZ = 0x7E000000, 0x10000     # one "bx lr" per imported function
DATAS, DATAS_SZ = 0x7E100000, 0x10000     # 64 bytes per imported data symbol
STACK, STACK_SZ = 0x70000000, 0x100000
ARGS, ARGS_SZ = 0x60000000, 0x40000       # argument strings and buffers
SENTINEL = 0x7F000000
REPLY_PORT = 0x1503
NDR = bytes([0, 0, 0, 0, 1, 0, 0, 0])

ROUTINES = ("remote_VSSpeechBegin", "remote_VSSpeechSetRate", "remote_VSSpeechSetPitch", "remote_VSSpeechSetVolume",
            "remote_VSSpeechPause", "remote_VSSpeechStop", "remote_VSSpeechContinue", "remote_VSSpeechIsActive",
            "remote_VSKeepAliveMaintain", "remote_VSKeepAliveCancel")


class Unhandled(Exception):
    pass


def symtab(raw):
    """{name without its leading underscore: (address, Thumb)} of the defined symbols (LC_SYMTAB)."""
    ncmds = struct.unpack_from("<I", raw, 16)[0]
    pos, out = 28, {}
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", raw, pos)
        if cmd == 0x2:
            symoff, nsyms, stroff, _strsize = struct.unpack_from("<4I", raw, pos + 8)
            for i in range(nsyms):
                strx, n_type, _sect, n_desc, value = struct.unpack_from("<IBBHI", raw, symoff + 12 * i)
                if (n_type & 0xE0) or (n_type & 0x0E) != 0x0E or not value:
                    continue
                name = raw[stroff + strx:raw.index(b"\0", stroff + strx)].decode("latin-1")
                out.setdefault(name[1:] if name.startswith("_") else name, (value, bool(n_desc & 0x8)))
        pos += size
    return out


class Image:
    def __init__(self, path, cpu):
        self.path = path
        b = lief.MachO.parse(path).at(0)
        self.uc = Uc(UC_ARCH_ARM, UC_MODE_ARM)
        self.uc.ctl_set_cpu_model(A.UC_CPU_ARM_1176 if cpu == "1176" else A.UC_CPU_ARM_CORTEX_A8)
        raw = open(path, "rb").read()
        self.snap = []
        for seg in b.segments:
            if seg.name == "__PAGEZERO" or not seg.virtual_size:
                continue
            lo = seg.virtual_address & ~0xFFF
            hi = (seg.virtual_address + seg.virtual_size + 0xFFF) & ~0xFFF
            self.uc.mem_map(lo, hi - lo)
            data = raw[seg.file_offset:seg.file_offset + seg.file_size]
            self.uc.mem_write(seg.virtual_address, data)
            if seg.name == "__DATA":
                self.data_seg = (seg.virtual_address, seg.virtual_size)
        for base, size in ((STUBS, STUBS_SZ), (DATAS, DATAS_SZ), (STACK, STACK_SZ), (ARGS, ARGS_SZ), (SENTINEL, 0x1000)):
            self.uc.mem_map(base, size)
        v = self.uc.reg_read(A.UC_ARM_REG_C1_C0_2)
        self.uc.reg_write(A.UC_ARM_REG_C1_C0_2, v | (0xF << 20))
        self.uc.reg_write(A.UC_ARM_REG_FPEXC, 0x40000000)
        # every bound pointer -> a stub (functions) or a data cell (data symbols)
        self.fn_at, self.fn_of, self.data_of = {}, {}, {}
        for bi in b.dyld_info.bindings if b.has_dyld_info else []:
            if not bi.has_symbol:
                continue
            name = bi.symbol.name
            if name.startswith("_") and (name[1:] in ("NDR_record", "__stack_chk_guard") or name.startswith(("_k", "__CF", "___CF"))):
                addr = self.data_of.setdefault(name, DATAS + 64 * len(self.data_of))
            else:
                if name not in self.fn_of:
                    a = STUBS + 8 * len(self.fn_of)
                    self.fn_of[name] = a
                    self.fn_at[a] = name
                    self.uc.mem_write(a, struct.pack("<I", 0xE12FFF1E))   # bx lr
                addr = self.fn_of[name]
            self.uc.mem_write(bi.address, struct.pack("<I", addr))
        for name, a in self.data_of.items():
            if name == "_NDR_record":
                self.uc.mem_write(a, NDR)
            elif name == "___stack_chk_guard":
                self.uc.mem_write(a, struct.pack("<I", 0x5A5AA5A5))
        self.uc.mem_write(SENTINEL, struct.pack("<I", 0xEAFFFFFE))
        self.sym = symtab(raw)
        self.data_snap = bytes(self.uc.mem_read(*self.data_seg))
        self.uc.hook_add(UC_HOOK_CODE, self._on_code, begin=STUBS, end=STUBS + STUBS_SZ)

    # ------------------------------------------------------------------ externals
    def _str(self, a, n=4096):
        out = bytearray()
        while len(out) < n:
            c = self.uc.mem_read(a + len(out), 1)[0]
            if not c:
                break
            out.append(c)
        return bytes(out)

    def _on_code(self, uc, addr, size, _):
        name = self.fn_at.get(addr)
        if name is None:
            return
        r = [uc.reg_read(getattr(A, "UC_ARM_REG_R%d" % i)) for i in range(4)]
        self.calls.append((name,) + tuple(r))
        ret = 0
        if name == "_memset":
            uc.mem_write(r[0], bytes([r[1] & 0xFF]) * r[2]); ret = r[0]
        elif name in ("___bzero", "_bzero"):
            uc.mem_write(r[0], b"\0" * r[1])
        elif name in ("_memcpy", "_memmove"):
            uc.mem_write(r[0], bytes(uc.mem_read(r[1], r[2])) if r[2] else b""); ret = r[0]
        elif name == "_strlen":
            ret = len(self._str(r[0], 1 << 20))
        elif name == "_mig_strncpy":
            # MIG: copies at most len-1 characters and a NUL; returns the count including the NUL (0 if len is 0)
            if r[2] == 0:
                ret = 0
            else:
                s = self._str(r[1], r[2])[: r[2] - 1]
                uc.mem_write(r[0], s + b"\0")
                ret = len(s) + 1
        elif name == "_mig_get_reply_port":
            ret = REPLY_PORT
        elif name in ("_mig_put_reply_port", "_mig_dealloc_reply_port"):
            self.events.append(("reply_port", name, r[0]))
        elif name == "_mach_msg":
            sp = uc.reg_read(A.UC_ARM_REG_SP)
            rcv_name, timeout, notify = struct.unpack("<3I", bytes(uc.mem_read(sp, 12)))
            msg, option, send_size, rcv_size = r
            sent = bytes(uc.mem_read(msg, send_size)) if option & 1 else b""
            self.events.append(("mach_msg", option, send_size, rcv_size, rcv_name, timeout, notify, sent))
            if option & 2:
                req_id = struct.unpack_from("<I", sent, 20)[0]
                uc.mem_write(msg, self.reply(req_id, rcv_size))
            ret = 0
        elif name == "___stack_chk_fail":
            raise Unhandled("__stack_chk_fail")
        else:
            raise Unhandled(name)
        uc.reg_write(A.UC_ARM_REG_R0, ret)

    def reply(self, req_id, rcv_size):
        kind = self.reply_kind
        if kind == "ok":       # simple reply: RetCode 0, "succeeded" byte set
            body = struct.pack("<IIIII", 0x12, 0x28, 0, 0, 0) + struct.pack("<I", req_id + 100) + NDR + struct.pack("<I", 0) + b"\x01\0\0\0"
        elif kind == "error":  # mig_reply_error_t with RetCode 5 (KERN_FAILURE)
            body = struct.pack("<IIIII", 0x12, 0x24, 0, 0, 0) + struct.pack("<I", req_id + 100) + NDR + struct.pack("<I", 5)
        else:                   # wrong reply id: MIG_REPLY_MISMATCH expected
            body = struct.pack("<IIIII", 0x12, 0x28, 0, 0, 0) + struct.pack("<I", req_id + 7) + NDR + struct.pack("<I", 0) + b"\x01\0\0\0"
        return body[:rcv_size]

    # ------------------------------------------------------------------ calls
    fill = b"\0"

    def call(self, routine, args, reply_kind):
        """args: 32-bit words (r0..r3 then the stack). Pointers into ARGS are prepared by the caller via put()."""
        uc = self.uc
        if routine not in self.sym:
            return None
        uc.mem_write(self.data_seg[0], self.data_snap)
        entry, thumb = self.sym[routine]
        self.events, self.calls = [], []
        self.reply_kind = reply_kind
        # the same stack contents for every run of every build, so bytes a routine leaves unwritten (MIG's
        # string padding) compare equal only when both builds leave the same ones unwritten
        uc.mem_write(STACK, self.fill * STACK_SZ)
        sp = STACK + STACK_SZ - 0x1000
        stack_args = args[4:]
        sp -= 4 * len(stack_args)
        sp &= ~7
        if stack_args:
            uc.mem_write(sp, struct.pack("<%dI" % len(stack_args), *stack_args))
        # the mode first: switching to user mode banks SP and LR
        uc.reg_write(A.UC_ARM_REG_CPSR, 0x10 | (0x20 if thumb or entry & 1 else 0))
        for i in range(13):
            uc.reg_write(getattr(A, "UC_ARM_REG_R%d" % i), args[i] if i < min(4, len(args)) else 0xA5A5A500 + i)
        uc.reg_write(A.UC_ARM_REG_SP, sp)
        uc.reg_write(A.UC_ARM_REG_LR, SENTINEL)

        try:
            uc.emu_start(entry | (1 if thumb else 0), SENTINEL, count=2_000_000)
        except UcError as e:
            return {"fault": str(e), "pc": hex(uc.reg_read(A.UC_ARM_REG_PC)), "events": self.events}
        except Unhandled as e:
            return {"unhandled": str(e), "events": self.events}
        return {"r0": uc.reg_read(A.UC_ARM_REG_R0), "events": self.events, "calls": self.calls}

    def put(self, data, at):
        self.uc.mem_write(ARGS + at, data)
        return ARGS + at

    def read(self, addr, n):
        return bytes(self.uc.mem_read(addr, n))


def f32(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


PHRASES = ["Hello, world.", "VoiceOver on", "Call 408-555-0192 at 3:45 PM for 1,234 items costing $56.78.",
           "Wait — really?! Yes; however: \"first\" (a) & [b], 100% done!", "Play songs by Simon & Garfunkel",
           "Été à Montréal", "日本語のテキスト", "",
           "x" * 900]
RATES = [0.5, 1.0, 1.6, 2.5, 4.0]
PITCHES = [0.0, 0.5, 0.85, 1.0]
VOLUMES = [0.0, 0.8, 1.0]
# The strings are what the only caller, _VSSpeechStart, can pass: never NULL ("" when unset), the language
# at most 31 bytes and the voice and output path at most 1023 (CFStringGetCString into 32- and 1024-byte
# buffers; a longer one fails and is sent as ""). (VOT2G's rewrite also turns NULL into ""; the original
# would hand NULL to mig_strncpy, so NULL is not a case either build is ever given.)
LANGS = ["", "en-US", "fr-FR", "de-DE", "ja-JP", "zh-HK", "x" * 31]
VOICES = ["", "Samantha", "v" * 1023]
OUTS = ["", "/var/mobile/Library/vot2g-speech/phrase.aiff", "/" + "d" * 1022]


def begin_cases():
    n = 0
    for i, (text, rate, pitch, vol, lang) in enumerate(itertools.product(PHRASES, RATES, PITCHES, VOLUMES, LANGS)):
        if i % 7:            # a fixed, deterministic seventh of the full product (and the rows below)
            continue
        yield dict(text=text, rate=rate, pitch=pitch, vol=vol, lang=lang, voice=VOICES[n % 3], out=OUTS[n % 3],
                   busy=n % 2, marks=(n // 2) % 2, maint=(n // 4) % 2)
        n += 1


def run_begin(img, c, reply_kind):
    text = c["text"].encode("utf-16-le")
    t = img.put(text + b"\0\0", 0x0)
    v = img.put(c["voice"].encode() + b"\0", 0x8000)
    o = img.put(c["out"].encode() + b"\0", 0x9000)
    lg = img.put(c["lang"].encode() + b"\0", 0xA000)
    succ = img.put(b"\x77", 0xB000)
    args = [0x1103, 0x2207, c["busy"], v, f32(c["rate"]), f32(c["pitch"]), f32(c["vol"]), t, len(text), o,
            c["marks"], lg, c["maint"], succ]
    r = img.call("remote_VSSpeechBegin", args, reply_kind)
    if r is not None and "r0" in r:
        r["succeeded"] = img.read(succ, 1)[0]
    return r


def run_simple(img, routine, extra, reply_kind):
    succ = img.put(b"\x77", 0xB000)
    if routine == "remote_VSSpeechIsActive":
        args = [0x1103, succ]
    elif routine == "remote_VSSpeechContinue":
        args = [0x1103, 0x2207, succ]
    elif routine == "remote_VSKeepAliveCancel":
        args = [0x1103, 0x2207]
    elif routine == "remote_VSKeepAliveMaintain":
        args = [0x1103, 0x2207, extra]
    else:
        args = [0x1103, 0x2207, extra, succ]
    r = img.call(routine, args, reply_kind)
    if r is not None and "r0" in r and routine not in ("remote_VSKeepAliveCancel", "remote_VSKeepAliveMaintain"):
        r["succeeded"] = img.read(succ, 1)[0]
    return r


def norm(r):
    """What must match: the return code, the succeeded byte, every mach_msg (options, send and receive sizes,
    the receive port, timeout and notify port, and the message bytes, none of which is an address), and the
    reply-port calls. One header field is not compared: msgh_size (bytes 4-7), which VOT2G's rewrite fills in
    and Apple's MIG code leaves alone, because the kernel sets it from mach_msg's send size (which is compared)."""
    if r is None:
        return None
    out = {k: r[k] for k in ("r0", "succeeded", "fault", "unhandled") if k in r}
    ev = []
    for e in r["events"]:
        if e[0] == "mach_msg" and len(e[-1]) >= 8:
            e = e[:-1] + (e[-1][:4] + b"\0\0\0\0" + e[-1][8:],)
        ev.append(tuple(x.hex() if isinstance(x, bytes) else x for x in e))
    out["events"] = ev
    return out


def unwritten_only(na, nb):
    """With the stack filled with 0xA5, where may two messages differ? Only in bytes one build leaves
    unwritten (still 0xA5) while the other writes 0: MIG's string padding, which Apple's code never writes,
    so on a 3GS those bytes are whatever was on the stack and voiced cannot depend on them. -> (ok, n bytes)"""
    if set(na) - {"events"} != set(nb) - {"events"} or any(na[k] != nb[k] for k in na if k != "events"):
        return False, 0
    if len(na["events"]) != len(nb["events"]):
        return False, 0
    n = 0
    for ea, eb in zip(na["events"], nb["events"]):
        if ea[:-1] != eb[:-1]:
            return False, 0
        if ea[-1] == eb[-1]:
            continue
        if not isinstance(ea[-1], str) or len(ea[-1]) != len(eb[-1]):
            return False, 0
        xa, xb = bytes.fromhex(ea[-1]), bytes.fromhex(eb[-1])
        for i in range(len(xa)):
            if xa[i] != xb[i]:
                if {xa[i], xb[i]} != {0xA5, 0x00}:
                    return False, 0
                n += 1
    return True, n


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--a", required=True, help="reference VoiceServices (e.g. VOT2G's rewrite, stage/rootfs)")
    ap.add_argument("--b", required=True, help="the other build (e.g. the translated 3GS VoiceServices)")
    ap.add_argument("--a-cpu", default="1176", choices=["1176", "a8"])
    ap.add_argument("--b-cpu", default="1176", choices=["1176", "a8"])
    ap.add_argument("--json")
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    ia, ib = Image(a.a, a.a_cpu), Image(a.b, a.b_cpu)
    rows, diffs, counts = [], [], {}
    cases = []
    for c in begin_cases():
        for rk in ("ok", "error", "mismatch"):
            cases.append(("remote_VSSpeechBegin", c, rk))
    for routine, values in (("remote_VSSpeechSetRate", [f32(x) for x in RATES + [0.1, 7.0]]),
                            ("remote_VSSpeechSetPitch", [f32(x) for x in PITCHES + [-1.0, 2.0]]),
                            ("remote_VSSpeechSetVolume", [f32(x) for x in VOLUMES + [-0.5, 1.5]]),
                            ("remote_VSSpeechPause", [0, 1, 2]), ("remote_VSSpeechStop", [0, 1, 2]),
                            ("remote_VSSpeechContinue", [0]), ("remote_VSSpeechIsActive", [0]),
                            ("remote_VSKeepAliveMaintain", [0, 1, 0xFFFFFFFF]), ("remote_VSKeepAliveCancel", [0])):
        for v in values:
            for rk in ("ok", "error", "mismatch"):
                cases.append((routine, v, rk))
    missing = {}
    padding = 0

    def one(img, routine, c, rk):
        return run_begin(img, c, rk) if routine == "remote_VSSpeechBegin" else run_simple(img, routine, c, rk)
    for routine, c, rk in cases:
        ia.fill = ib.fill = b"\0"
        ra, rb = one(ia, routine, c, rk), one(ib, routine, c, rk)
        if ra is None or rb is None:
            missing.setdefault(routine, ("a" if ra is None else "") + ("b" if rb is None else ""))
            continue
        na, nb = norm(ra), norm(rb)
        ia.fill = ib.fill = b"\xa5"
        pa, pb = norm(one(ia, routine, c, rk)), norm(one(ib, routine, c, rk))
        pad_ok, npad = unwritten_only(pa, pb)
        st = counts.setdefault(routine, {"cases": 0, "same": 0, "messages": 0, "unwritten_padding_bytes": 0})
        st["cases"] += 1
        bad = [k for k in ("fault", "unhandled") if k in na or k in nb or k in pa or k in pb]
        if na == nb and pad_ok and not bad:
            st["same"] += 1
            st["messages"] += sum(1 for e in na["events"] if e[0] == "mach_msg")
            st["unwritten_padding_bytes"] += npad
            padding += npad
        else:
            diffs.append({"routine": routine, "case": c if isinstance(c, dict) else c, "reply": rk, "a": na, "b": nb,
                          "a_fill_a5": pa, "b_fill_a5": pb})
    ok = not diffs and "remote_VSSpeechBegin" in counts
    for routine in ROUTINES:
        if routine in counts:
            s = counts[routine]
            rows.append("%s: %d cases, %d identical (%d request messages compared)" % (routine, s["cases"], s["same"], s["messages"]))
        else:
            rows.append("%s: not in %s" % (routine, {"a": "the first build", "b": "the second build", "ab": "either build"}
                                            .get(missing.get(routine, "ab"), "?")))
    for r in rows:
        print(r)
    for d in diffs[:5]:
        print("DIFFERENCE %s (%s reply): %s" % (d["routine"], d["reply"], json.dumps(d["case"], ensure_ascii=True)))
        if a.verbose:
            print("  a:", json.dumps(d["a"])[:2000])
            print("  b:", json.dumps(d["b"])[:2000])
    total = sum(s["cases"] for s in counts.values())
    same = sum(s["same"] for s in counts.values())
    print("speech wire: %d cases, %d identical, %d different (%d string-padding bytes one build leaves unwritten)"
          % (total, same, len(diffs), padding))
    if a.json:
        with open(a.json, "w") as f:
            json.dump({"counts": counts, "missing": missing, "differences": diffs[:50]}, f, indent=1, default=str)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
