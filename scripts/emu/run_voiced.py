#!/usr/bin/env python3
"""Run original (Thumb-2/Cortex-A8) and/or translated (ARMv6/ARM1176) voiced in Unicorn."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import struct
import sys
import time
import wave

import capstone
from unicorn import UC_ERR_INSN_INVALID, UC_HOOK_CODE, UC_MODE_ARM, UC_MODE_THUMB
from unicorn import arm_const as a

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from macho_loader import (
    EmulationFaultError,
    MachOEmulator,
    UnknownImportError,
)

_ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
DEFAULT_ORIG_VOICED = os.path.join(
    _ROOT, "vot/3gs_3.1.3/System/Library/PrivateFrameworks/"
    "VoiceServices.framework/Support/voiced"
)
DEFAULT_TTS_RESOURCES = os.path.join(_ROOT, "analysis/emu/tts_resources")
DEFAULT_OUT_DIR = os.path.join(_ROOT, "analysis/emu")

# Verified VSVocalizer.c entry addresses in original 3GS voiced
ORIG_ENTRYPOINTS = {
    "init": 0x00007388,        # VSVocalizerInitialize(CFStringRef lang, char force, void* instToClose)
    "open": 0x00007044,        # VSVocalizerOpenInstance(uint32 inst[2], char** voice, void* userData)
    "set_params": 0x000069DC,  # VSVocalizerSetRateVolumePitch(uint32 inst[2], float rate, float vol, float pitch)
    "speak": 0x00006870,       # VSVocalizerSpeakText(uint32 inst[2], CFStringRef text, void* cb, void* ctx)
    "close": 0x00006B74,       # VSVocalizerCloseInstance(uint32 inst[2])
    "deinit": 0x00006C68,      # VSVocalizerTeardown()
}

SAMPLE_RATE = 16000
SAMPLE_WIDTH = 2
CHANNELS = 1

FIXED_TEST_SUITE = [
    {
        "name": "short",
        "text": "Hello, world.",
        "rate": 1.0,
        "volume": 0.8,
        "pitch": 0.5,
    },
    {
        "name": "numbers",
        "text": "Call 408-555-0192 at 3:45 PM for 1,234 items costing $56.78.",
        "rate": 1.0,
        "volume": 0.8,
        "pitch": 0.5,
    },
    {
        "name": "punctuation",
        "text": "Wait — really?! Yes; however: \"first\" (a) & [b], 100% done!",
        "rate": 1.0,
        "volume": 0.8,
        "pitch": 0.5,
    },
    {
        "name": "paragraph",
        "text": (
            "VoiceOver speaks the items on the screen as you explore them with your finger. "
            "Tap once to select an item, double-tap to activate it, and swipe left or right "
            "with one finger to move between elements on OS X and iPhone OS 3.1.3."
        ),
        "rate": 1.0,
        "volume": 0.8,
        "pitch": 0.5,
    },
    {
        "name": "rate_pitch",
        "text": "Speaking faster with a higher pitch works cleanly.",
        "rate": 1.6,
        "volume": 0.8,
        "pitch": 0.85,
    },
]


def f32_bits(val: float) -> int:
    return struct.unpack("<I", struct.pack("<f", val))[0]


def load_addr_map(path: str | None) -> tuple[dict[int, int], dict[int, int]]:
    """Load orig->trans and trans->orig address maps from JSON or TSV."""
    orig_to_trans: dict[int, int] = {}
    trans_to_orig: dict[int, int] = {}
    if not path:
        return orig_to_trans, trans_to_orig
    if path.endswith(".json"):
        with open(path) as f:
            raw = json.load(f)
        for k, v in raw.items():
            ok = int(k, 0) if isinstance(k, str) else int(k)
            ov = int(v, 0) if isinstance(v, str) else int(v)
            orig_to_trans[ok & ~1] = ov & ~1
            trans_to_orig[ov & ~1] = ok & ~1
    else:
        with open(path) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split()
                if len(parts) >= 2:
                    ok = int(parts[0], 0)
                    ov = int(parts[1], 0)
                    orig_to_trans[ok & ~1] = ov & ~1
                    trans_to_orig[ov & ~1] = ok & ~1
    return orig_to_trans, trans_to_orig


def write_wav(path: str, pcm_bytes: bytes, sample_rate: int = SAMPLE_RATE):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(CHANNELS)
        wf.setsampwidth(SAMPLE_WIDTH)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm_bytes)


class VoicedSession:
    """Persistent initialized Vocalizer engine session inside Unicorn."""

    def __init__(
        self,
        binary_path: str,
        is_run_b: bool,
        tts_resources_dir: str,
        entrypoints: dict[str, int] | None = None,
        divergence: bool = False,
        count_insns: bool = False,
        verbose_stubs: bool = False,
        voiced_log_mask: int = 0,
    ):
        self.binary_path = binary_path
        self.is_run_b = is_run_b
        self.cpu_model = a.UC_CPU_ARM_1176 if is_run_b else a.UC_CPU_ARM_CORTEX_A8
        self.mode = UC_MODE_ARM if is_run_b else UC_MODE_THUMB
        self.thumb = not is_run_b
        self.entrypoints = dict(entrypoints or ORIG_ENTRYPOINTS)

        self.emu = MachOEmulator(
            binary_path=binary_path,
            cpu_model=self.cpu_model,
            mode=self.mode,
            tts_resources_dir=tts_resources_dir,
            trace_divergence=divergence,
            verbose_stubs=verbose_stubs,
            voiced_log_mask=voiced_log_mask,
        )

        self._count_hook = None
        self._fast_insn_count = 0
        if count_insns and not divergence:
            def _count_cb(uc, addr, size, user_data):
                self._fast_insn_count += 1
            for lo, hi in self.emu.text_ranges:
                self._count_hook = self.emu.uc.hook_add(UC_HOOK_CODE, _count_cb, begin=lo, end=hi)

        # Reusable output PCM & marker buffers inside OUTPUT_BASE
        self.pcm_buf_cap = 16384
        self.pcm_buf_ptr = self.emu.output_alloc(self.pcm_buf_cap)
        self.mrk_buf_cap = 0x480
        self.mrk_buf_ptr = self.emu.output_alloc(self.mrk_buf_cap)
        self.collected_pcm = bytearray()
        self.callback_events: list[int] = []

        self.cb_addr = self.emu.register_callback(0, self._pcm_callback)
        self.inst_ptr = self.emu.heap_alloc(8)
        self.emu.uc.mem_write(self.inst_ptr, b"\x00" * 8)
        self.voice_ptr_cell = self.emu.heap_alloc(4)
        self.emu.write_u32(self.voice_ptr_cell, 0)

        self._initialized = False

    def _pcm_callback(self, emu: MachOEmulator, uc):
        _obj, _magic, _user, p_msg = emu.read_regs(4)
        msg_type = emu.read_u32(p_msg)
        self.callback_events.append(msg_type)
        if msg_type == 8:
            buf_desc = emu.read_u32(p_msg + 8)
            emu.write_u32(buf_desc + 4, self.pcm_buf_cap)
            emu.write_u32(buf_desc + 8, self.pcm_buf_ptr)
            emu.write_u32(buf_desc + 12, self.mrk_buf_cap)
            emu.write_u32(buf_desc + 16, self.mrk_buf_ptr)
        elif msg_type == 0x10:
            buf_desc = emu.read_u32(p_msg + 8)
            nbytes = emu.read_u32(buf_desc + 4)
            pcm_ptr = emu.read_u32(buf_desc + 8)
            if nbytes > 0 and pcm_ptr != 0:
                self.collected_pcm.extend(bytes(uc.mem_read(pcm_ptr, nbytes)))
        uc.reg_write(a.UC_ARM_REG_R0, 0)

    def ensure_initialized(self):
        if self._initialized:
            return
        t0 = time.perf_counter()
        insn_before = self.total_insn_count()
        stubs_before = self.emu.stub_call_count
        lang_cf = self.emu.make_cf_string("en-US")
        rc = self.emu.call(self.entrypoints["init"], (lang_cf, 1, 0), thumb=self.thumb)
        self.emu.cf_release(lang_cf)
        if rc != 0:
            raise RuntimeError(f"VSVocalizer init failed with rc=0x{rc:08x}")

        rc = self.emu.call(self.entrypoints["open"], (self.inst_ptr, self.voice_ptr_cell, 0), thumb=self.thumb)
        if rc != 0:
            raise RuntimeError(f"VSVocalizer open failed with rc=0x{rc:08x}")
        self.init_stats = {
            "insns": self.total_insn_count() - insn_before,
            "stubs": self.emu.stub_call_count - stubs_before,
            "elapsed_sec": time.perf_counter() - t0,
        }
        self._initialized = True

    def total_insn_count(self) -> int:
        return self.emu.insn_count if self.emu.trace_divergence else self._fast_insn_count

    def synthesize(self, text: str, rate: float = 1.0, volume: float = 0.8, pitch: float = 0.5) -> dict:
        self.ensure_initialized()
        self.collected_pcm.clear()
        self.callback_events.clear()
        self.emu.events.clear()
        self.emu.ring_buffer.clear()

        insn_before = self.total_insn_count()
        stubs_before = self.emu.stub_call_count
        t0 = time.perf_counter()

        rc = self.emu.call(
            self.entrypoints["set_params"],
            (self.inst_ptr, f32_bits(rate), f32_bits(volume), f32_bits(pitch)),
            thumb=self.thumb,
        )
        if rc != 0:
            raise RuntimeError(f"VSVocalizer set_params failed with rc=0x{rc:08x}")

        text_cf = self.emu.make_cf_string(text)
        rc = self.emu.call(
            self.entrypoints["speak"],
            (self.inst_ptr, text_cf, self.cb_addr, 0),
            thumb=self.thumb,
        )
        self.emu.cf_release(text_cf)
        if rc != 0:
            raise RuntimeError(f"VSVocalizer speak failed with rc=0x{rc:08x}")

        elapsed = time.perf_counter() - t0
        pcm = bytes(self.collected_pcm)
        insns = self.total_insn_count() - insn_before
        stubs = self.emu.stub_call_count - stubs_before
        return {
            "pcm": pcm,
            "samples": len(pcm) // SAMPLE_WIDTH,
            "duration_sec": (len(pcm) / SAMPLE_WIDTH) / SAMPLE_RATE,
            "sha256": hashlib.sha256(pcm).hexdigest(),
            "insns": insns,
            "stub_calls": stubs,
            "elapsed_sec": elapsed,
            "voice": self.emu.read_cstr(self.emu.read_u32(self.voice_ptr_cell)).decode("utf-8", "replace"),
        }

    def close(self):
        if self._initialized:
            try:
                self.emu.call(self.entrypoints["close"], (self.inst_ptr,), thumb=self.thumb)
                self.emu.call(self.entrypoints["deinit"], (), thumb=self.thumb)
            except Exception:
                pass
            self._initialized = False
        for fobj in list(self.emu.fds.values()):
            try:
                fobj.close()
            except Exception:
                pass
        self.emu.fds.clear()


def report_fault(label: str, exc: EmulationFaultError, emu_a: MachOEmulator | None, trans_to_orig: dict[int, int]):
    print(f"FAULT in {label}: {exc}")
    if exc.uc_err.errno == UC_ERR_INSN_INVALID:
        cs = capstone.Cs(
            capstone.CS_ARCH_ARM,
            capstone.CS_MODE_ARM if label == "Run B" else capstone.CS_MODE_THUMB,
        )
        b_insns = list(cs.disasm(exc.insn_bytes, exc.pc))
        b_asm = f"{b_insns[0].mnemonic} {b_insns[0].op_str}".strip() if b_insns else f".bytes {exc.insn_bytes.hex()}"
        print(f"  UC_ERR_INSN_INVALID at 0x{exc.pc:08x}: bytes={exc.insn_bytes.hex()} disasm={b_asm}")
        orig_addr = trans_to_orig.get(exc.pc & ~1)
        if orig_addr and emu_a is not None:
            orig_bytes = bytes(emu_a.uc.mem_read(orig_addr, 4))
            o_insns = list(emu_a._cs_thumb.disasm(orig_bytes, orig_addr))
            o_asm = f"{o_insns[0].mnemonic} {o_insns[0].op_str}".strip() if o_insns else f".bytes {orig_bytes.hex()}"
            print(f"  Mapped original address 0x{orig_addr:08x}: bytes={orig_bytes.hex()} disasm={o_asm}")


def _call_scalar_mismatch(sym: str, args_a: tuple[int, ...], args_b: tuple[int, ...]) -> bool:
    if sym == "_malloc":
        return args_a[0] != args_b[0]
    if sym == "_calloc":
        return args_a[:2] != args_b[:2]
    if sym == "_realloc":
        return args_a[1] != args_b[1]
    if sym in ("_memcpy", "_memmove", "_memcmp", "_strncmp", "_strncpy", "_strncat"):
        return args_a[2] != args_b[2]
    if sym == "_memset":
        return args_a[1:] != args_b[1:]
    if sym in ("_lroundf", "_floor", "_sqrt", "_sin", "_cos", "_exp", "_log"):
        return args_a[:2] != args_b[:2] if sym != "_lroundf" else args_a[0] != args_b[0]
    return False


def find_first_divergence(events_a: list[tuple], events_b: list[tuple], trans_to_orig: dict[int, int]):
    n = min(len(events_a), len(events_b))
    for i in range(n):
        ea = events_a[i]
        eb = events_b[i]
        if ea[0] != eb[0]:
            return i, ea, eb
        if ea[0] == "CALL":
            if ea[1] != eb[1] or _call_scalar_mismatch(ea[1], ea[3], eb[3]):
                return i, ea, eb
        elif ea[0] == "W":
            val_b = eb[4]
            if ea[3] == 4 and (val_b & ~1) in trans_to_orig:
                mapped_val = trans_to_orig[val_b & ~1] | (val_b & 1)
                if mapped_val != ea[4] and (mapped_val & ~1) != (ea[4] & ~1):
                    return i, ea, eb
            elif ea[3] != eb[3] or ea[4] != val_b:
                return i, ea, eb
            pc_b_orig = trans_to_orig.get(eb[1])
            if pc_b_orig is not None and pc_b_orig != ea[1]:
                return i, ea, eb
    if len(events_a) != len(events_b):
        return n, events_a[n] if n < len(events_a) else None, events_b[n] if n < len(events_b) else None
    return None


def print_divergence_report(sess_a: VoicedSession, sess_b: VoicedSession, trans_to_orig: dict[int, int]):
    div = find_first_divergence(sess_a.emu.events, sess_b.emu.events, trans_to_orig)
    if div is None:
        print("No stub/memory-write divergence captured before end of run.")
    else:
        idx, ea, eb = div
        print(f"First divergence at event #{idx}:")
        print(f"  Run A: {ea}")
        if eb and eb[0] == "W":
            orig_pc = trans_to_orig.get(eb[1])
            print(f"  Run B: {eb} (mapped orig PC={f'0x{orig_pc:08x}' if orig_pc else 'unmapped'})")
        else:
            print(f"  Run B: {eb}")

    print("--- Last 200 instructions of Run A ---")
    for line in list(sess_a.emu.format_ring_buffer())[-200:]:
        print(" ", line)
    print("--- Last 200 instructions of Run B (mapped to orig when available) ---")
    for line in list(sess_b.emu.format_ring_buffer(trans_to_orig))[-200:]:
        print(" ", line)


def resolve_b_entrypoints(orig_to_trans: dict[int, int], args) -> dict[str, int]:
    ep = {}
    overrides = {
        "init": args.init_addr,
        "open": args.open_addr,
        "set_params": args.params_addr,
        "speak": args.speak_addr,
        "close": args.close_addr,
        "deinit": args.deinit_addr,
    }
    for k, orig_addr in ORIG_ENTRYPOINTS.items():
        if overrides.get(k) is not None:
            ep[k] = overrides[k]
        elif orig_addr in orig_to_trans:
            ep[k] = orig_to_trans[orig_addr]
        else:
            ep[k] = orig_addr
    return ep


def parse_hex_int(s: str) -> int:
    return int(s, 0)


def main():
    parser = argparse.ArgumentParser(description="Run original and/or translated voiced in Unicorn")
    parser.add_argument("--binary-a", default=DEFAULT_ORIG_VOICED, help="Reference Thumb-2 voiced binary")
    parser.add_argument("--binary-b", default=None, help="Candidate ARMv6 voiced binary for Run B")
    parser.add_argument("--addr-map", default=None, help="Address map JSON/TSV from orig to translated")
    parser.add_argument("--tts-resources", default=DEFAULT_TTS_RESOURCES, help="Copied TTSResources directory")
    parser.add_argument("--out-dir", default=DEFAULT_OUT_DIR, help="Output directory for WAV files")
    parser.add_argument("--mode", choices=("A", "B", "compare"), default="A", help="Which run(s) to execute")
    parser.add_argument("--suite", action="store_true", help="Run fixed 5-sentence test suite")
    parser.add_argument("--text", default="Hello, world.", help="Single input sentence")
    parser.add_argument("--name", default="single", help="Output filename prefix for single run")
    parser.add_argument("--rate", type=float, default=1.0)
    parser.add_argument("--volume", type=float, default=0.8)
    parser.add_argument("--pitch", type=float, default=0.5)
    parser.add_argument("--count-insns", action="store_true", help="Count executed instructions")
    parser.add_argument("--divergence", action="store_true", help="Enable trace ring buffer & mem-write log")
    parser.add_argument("--verbose-stubs", action="store_true", help="Log every stub invocation")
    parser.add_argument("--print-used-stubs", action="store_true", help="Print all imported stubs called")
    parser.add_argument("--voiced-log-mask", type=int, default=0, help="Value for ___ActiveLogOptions")
    parser.add_argument("--init-addr", type=parse_hex_int, default=None)
    parser.add_argument("--open-addr", type=parse_hex_int, default=None)
    parser.add_argument("--params-addr", type=parse_hex_int, default=None)
    parser.add_argument("--speak-addr", type=parse_hex_int, default=None)
    parser.add_argument("--close-addr", type=parse_hex_int, default=None)
    parser.add_argument("--deinit-addr", type=parse_hex_int, default=None)
    args = parser.parse_args()

    if args.mode in ("B", "compare") and not args.binary_b:
        parser.error("--binary-b is required for --mode B or --mode compare")

    orig_to_trans, trans_to_orig = load_addr_map(args.addr_map)
    tests = FIXED_TEST_SUITE if args.suite else [
        {"name": args.name, "text": args.text, "rate": args.rate, "volume": args.volume, "pitch": args.pitch}
    ]

    sess_a = None
    sess_b = None
    if args.mode in ("A", "compare"):
        sess_a = VoicedSession(
            args.binary_a,
            is_run_b=False,
            tts_resources_dir=args.tts_resources,
            entrypoints=ORIG_ENTRYPOINTS,
            divergence=args.divergence,
            count_insns=args.count_insns,
            verbose_stubs=args.verbose_stubs,
            voiced_log_mask=args.voiced_log_mask,
        )
    if args.mode in ("B", "compare"):
        ep_b = resolve_b_entrypoints(orig_to_trans, args)
        sess_b = VoicedSession(
            args.binary_b,
            is_run_b=True,
            tts_resources_dir=args.tts_resources,
            entrypoints=ep_b,
            divergence=args.divergence,
            count_insns=args.count_insns,
            verbose_stubs=args.verbose_stubs,
            voiced_log_mask=args.voiced_log_mask,
        )

    all_passed = True
    try:
        for tc in tests:
            name = tc["name"]
            res_a = None
            res_b = None

            if sess_a is not None:
                try:
                    res_a = sess_a.synthesize(tc["text"], tc["rate"], tc["volume"], tc["pitch"])
                    wav_a = os.path.join(args.out_dir, f"ref_runA_{name}.wav")
                    write_wav(wav_a, res_a["pcm"])
                    print(
                        f"Run A [{name}]: wav={wav_a} voice={res_a['voice']} "
                        f"samples={res_a['samples']} duration={res_a['duration_sec']:.3f}s "
                        f"sha256={res_a['sha256']} insns={res_a['insns']} "
                        f"stubs={res_a['stub_calls']} wall={res_a['elapsed_sec']:.3f}s"
                    )
                except EmulationFaultError as exc:
                    report_fault("Run A", exc, sess_a.emu, {})
                    all_passed = False
                    break
                except UnknownImportError as exc:
                    print(f"STOPPED Run A [{name}]: {exc}", file=sys.stderr)
                    all_passed = False
                    break

            if sess_b is not None:
                try:
                    res_b = sess_b.synthesize(tc["text"], tc["rate"], tc["volume"], tc["pitch"])
                    wav_b = os.path.join(args.out_dir, f"cand_runB_{name}.wav")
                    write_wav(wav_b, res_b["pcm"])
                    print(
                        f"Run B [{name}]: wav={wav_b} voice={res_b['voice']} "
                        f"samples={res_b['samples']} duration={res_b['duration_sec']:.3f}s "
                        f"sha256={res_b['sha256']} insns={res_b['insns']} "
                        f"stubs={res_b['stub_calls']} wall={res_b['elapsed_sec']:.3f}s"
                    )
                except EmulationFaultError as exc:
                    report_fault("Run B", exc, sess_a.emu if sess_a else None, trans_to_orig)
                    all_passed = False
                    break
                except UnknownImportError as exc:
                    print(f"STOPPED Run B [{name}]: {exc}", file=sys.stderr)
                    all_passed = False
                    break

            if res_a is not None and res_b is not None:
                matched = res_a["pcm"] == res_b["pcm"]
                if matched:
                    print(f"COMPARE [{name}]: PASS (identical {res_a['samples']} samples, sha256={res_a['sha256']})")
                else:
                    print(
                        f"COMPARE [{name}]: FAIL (Run A samples={res_a['samples']} sha256={res_a['sha256']}, "
                        f"Run B samples={res_b['samples']} sha256={res_b['sha256']})"
                    )
                    all_passed = False
                    if args.divergence:
                        print_divergence_report(sess_a, sess_b, trans_to_orig)
    finally:
        for lbl, sess in (("Run A", sess_a), ("Run B", sess_b)):
            if sess and getattr(sess, "init_stats", None):
                st = sess.init_stats
                print(
                    f"{lbl} init+open: insns={st['insns']} stubs={st['stubs']} wall={st['elapsed_sec']:.3f}s"
                )
            if sess and args.print_used_stubs:
                items = sorted(sess.emu.called_stubs.items())
                print(f"{lbl} called stubs ({len(items)} unique):")
                for sym, cnt in items:
                    print(f"  {sym}: {cnt}")
        if sess_a:
            sess_a.close()
        if sess_b:
            sess_b.close()

    sys.exit(0 if all_passed else 1)


if __name__ == "__main__":
    main()
