#!/usr/bin/env python3
"""Verify harness safety rails: unknown-import trap, UC_ERR_INSN_INVALID reporting, and --divergence mode."""

import os
import shutil
import subprocess
import sys
import tempfile

from unicorn import UC_ERR_INSN_INVALID, UC_MODE_ARM, UC_MODE_THUMB
from unicorn import arm_const as a

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from macho_loader import EmulationFaultError, MachOEmulator, UnknownImportError
from run_voiced import (
    DEFAULT_ORIG_VOICED,
    DEFAULT_TTS_RESOURCES,
    ORIG_ENTRYPOINTS,
    VoicedSession,
    find_first_divergence,
    print_divergence_report,
)


def test_unknown_import_trap():
    emu = MachOEmulator(
        DEFAULT_ORIG_VOICED,
        cpu_model=a.UC_CPU_ARM_CORTEX_A8,
        mode=UC_MODE_THUMB,
        tts_resources_dir=DEFAULT_TTS_RESOURCES,
    )
    # _AudioQueueNewOutput is intentionally unstubbed on the Vocalizer engine path
    stub = emu.sym_to_stub["_AudioQueueNewOutput"]
    try:
        emu.call(stub, (), thumb=False)
        raise AssertionError("Expected UnknownImportError for _AudioQueueNewOutput")
    except UnknownImportError as exc:
        assert exc.symbol == "_AudioQueueNewOutput"
        print(f"PASS unknown-import trap: {exc}")


def test_arm1176_invalid_insn_and_divergence():
    with tempfile.TemporaryDirectory() as tmp:
        # 1. Test UC_ERR_INSN_INVALID fault reporting on ARM1176 with an ARMv7 movw instruction
        bad_bin = os.path.join(tmp, "voiced_bad_insn")
        shutil.copyfile(DEFAULT_ORIG_VOICED, bad_bin)
        # Patch 0x7388 (fileoff 0x6388) with ARMv7 `movw r0, #1` (01 00 00 e3)
        with open(bad_bin, "r+b") as f:
            f.seek(0x6388)
            f.write(b"\x01\x00\x00\xe3\x1e\xff\x2f\xe1")

        sess_b_bad = VoicedSession(
            bad_bin,
            is_run_b=True,
            tts_resources_dir=DEFAULT_TTS_RESOURCES,
            entrypoints=ORIG_ENTRYPOINTS,
        )
        try:
            sess_b_bad.ensure_initialized()
            raise AssertionError("Expected UC_ERR_INSN_INVALID on ARM1176")
        except EmulationFaultError as exc:
            assert exc.uc_err.errno == UC_ERR_INSN_INVALID
            print(f"PASS ARM1176 UC_ERR_INSN_INVALID trap: {exc}")
        finally:
            sess_b_bad.close()

        # 2. Test --divergence mode (UC_HOOK_MEM_WRITE + stub calls + 200-insn Capstone ring buffer)
        # Mutate one constant inside FUN_000069dc's literal pool (0x6b14: 100.0f = 0x42c80000 -> 90.0f = 0x42b40000)
        # so the binary stays valid Thumb-2 and diverges inside set_params during rate/pitch calculation.
        div_bin = os.path.join(tmp, "voiced_div")
        shutil.copyfile(DEFAULT_ORIG_VOICED, div_bin)
        with open(div_bin, "rb") as f:
            raw = bytearray(f.read())
        # Verify 0x6b14 (fileoff 0x5b14) is 0x42c80000 (100.0f)
        idx = raw.find(b"\x00\x00\xc8\x42", 0x5a00, 0x5c00)
        assert idx != -1, "Could not locate 100.0f literal pool in 0x69dc"
        raw[idx : idx + 4] = b"\x00\x00\xb4\x42"  # 90.0f
        with open(div_bin, "wb") as f:
            f.write(raw)

        sess_a = VoicedSession(
            DEFAULT_ORIG_VOICED,
            is_run_b=False,
            tts_resources_dir=DEFAULT_TTS_RESOURCES,
            entrypoints=ORIG_ENTRYPOINTS,
            divergence=True,
        )
        # Use Cortex-A8 Thumb for this synthetic mutated binary to test divergence detection end-to-end
        sess_b = VoicedSession(
            div_bin,
            is_run_b=False,
            tts_resources_dir=DEFAULT_TTS_RESOURCES,
            entrypoints=ORIG_ENTRYPOINTS,
            divergence=True,
        )
        try:
            res_a = sess_a.synthesize("Hi.", rate=1.0, volume=0.8, pitch=0.7)
            res_b = sess_b.synthesize("Hi.", rate=1.0, volume=0.8, pitch=0.7)
            assert res_a["sha256"] != res_b["sha256"], "Mutated binary unexpectedly produced same SHA-256"
            tmap = {0x69DC: 0x69DC, 0x69FE: 0x69FE}
            div = find_first_divergence(sess_a.emu.events, sess_b.emu.events, tmap)
            assert div is not None, "Expected divergence event to be detected"
            assert len(sess_a.emu.ring_buffer) >= 200
            assert len(sess_b.emu.ring_buffer) >= 200
            print(f"PASS divergence detection: event #{div[0]} A={div[1]} B={div[2]}")
            print(
                f"PASS ring buffers populated: len(A)={len(sess_a.emu.ring_buffer)}, "
                f"len(B)={len(sess_b.emu.ring_buffer)}, events(A)={len(sess_a.emu.events)}, events(B)={len(sess_b.emu.events)}"
            )
            print_divergence_report(sess_a, sess_b, tmap)
        finally:
            sess_a.close()
            sess_b.close()


if __name__ == "__main__":
    test_unknown_import_trap()
    test_arm1176_invalid_insn_and_divergence()
    print("ALL HARNESS DIAGNOSTIC TESTS PASSED")
