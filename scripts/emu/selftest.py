#!/usr/bin/env python3
"""Self-test for Unicorn CPU models (Cortex-A8 vs ARM1176) and VFP enable."""

import struct
import sys

import capstone
import unicorn
from unicorn import UC_ARCH_ARM, UC_ERR_INSN_INVALID, UC_MODE_ARM, UC_MODE_THUMB, Uc, UcError
from unicorn import arm_const as a

CODE_ADDR = 0x00010000
STOP_ADDR = 0x00010100

THUMB_MOVW_R0_1 = b"\x40\xf2\x01\x00\x70\x47"          # movw r0, #1; bx lr
ARM_MOVW_R0_1 = b"\x01\x00\x00\xe3\x1e\xff\x2f\xe1"    # movw r0, #1; bx lr
THUMB_VADD_S0_S1 = b"\x30\xee\x20\x0a\x70\x47"         # vadd.f32 s0, s0, s1; bx lr
ARM_VADD_S0_S1 = b"\x20\x0a\x30\xee\x1e\xff\x2f\xe1"   # vadd.f32 s0, s0, s1; bx lr


def disasm_str(mode, code):
    cs_mode = capstone.CS_MODE_THUMB if mode == UC_MODE_THUMB else capstone.CS_MODE_ARM
    cs = capstone.Cs(capstone.CS_ARCH_ARM, cs_mode)
    return "; ".join(f"{i.mnemonic} {i.op_str}".strip() for i in cs.disasm(code, CODE_ADDR))


def make_uc(cpu_model, mode, code, enable_vfp=False):
    uc = Uc(UC_ARCH_ARM, mode)
    uc.ctl_set_cpu_model(cpu_model)
    uc.mem_map(CODE_ADDR, 0x1000)
    uc.mem_write(CODE_ADDR, code)
    uc.reg_write(a.UC_ARM_REG_LR, STOP_ADDR | (1 if mode == UC_MODE_THUMB else 0))
    if enable_vfp:
        cpacr = uc.reg_read(a.UC_ARM_REG_C1_C0_2)
        uc.reg_write(a.UC_ARM_REG_C1_C0_2, cpacr | (0xF << 20))
        uc.reg_write(a.UC_ARM_REG_FPEXC, 0x40000000)
    return uc


def f32_to_u32(val):
    return struct.unpack("<I", struct.pack("<f", val))[0]


def u32_to_f32(bits):
    return struct.unpack("<f", struct.pack("<I", bits))[0]


def check_movw_mode(mode_name, mode, code):
    asm = disasm_str(mode, code)
    start = CODE_ADDR | (1 if mode == UC_MODE_THUMB else 0)

    uc_a8 = make_uc(a.UC_CPU_ARM_CORTEX_A8, mode, code)
    uc_a8.emu_start(start, STOP_ADDR)
    r0 = uc_a8.reg_read(a.UC_ARM_REG_R0)
    assert r0 == 1, f"Cortex-A8 {mode_name} movw expected R0=1, got {r0}"
    print(f"PASS Cortex-A8 {mode_name} [{asm}] -> R0={r0}")

    uc_1176 = make_uc(a.UC_CPU_ARM_1176, mode, code)
    try:
        uc_1176.emu_start(start, STOP_ADDR)
        raise AssertionError(f"ARM1176 {mode_name} unexpectedly executed movw r0, #1 without faulting")
    except UcError as exc:
        assert exc.errno == UC_ERR_INSN_INVALID, (
            f"ARM1176 {mode_name} movw expected UC_ERR_INSN_INVALID ({UC_ERR_INSN_INVALID}), "
            f"got {exc.errno} ({exc})"
        )
        print(f"PASS ARM1176 {mode_name} [{asm}] faulted with UC_ERR_INSN_INVALID (errno={exc.errno})")


def check_vfp_one(cpu_name, cpu_model, mode, code):
    asm = disasm_str(mode, code)
    start = CODE_ADDR | (1 if mode == UC_MODE_THUMB else 0)

    uc_off = make_uc(cpu_model, mode, code, enable_vfp=False)
    try:
        uc_off.emu_start(start, STOP_ADDR)
        raise AssertionError(f"{cpu_name} unexpectedly executed VFP instruction before VFP enable")
    except UcError as exc:
        assert exc.errno == UC_ERR_INSN_INVALID, (
            f"{cpu_name} before VFP enable expected UC_ERR_INSN_INVALID ({UC_ERR_INSN_INVALID}), "
            f"got {exc.errno} ({exc})"
        )
        print(f"PASS {cpu_name} [{asm}] before VFP enable faulted with UC_ERR_INSN_INVALID (errno={exc.errno})")

    uc_on = make_uc(cpu_model, mode, code, enable_vfp=True)
    uc_on.reg_write(a.UC_ARM_REG_S0, f32_to_u32(1.5))
    uc_on.reg_write(a.UC_ARM_REG_S1, f32_to_u32(2.25))
    uc_on.emu_start(start, STOP_ADDR)
    res = u32_to_f32(uc_on.reg_read(a.UC_ARM_REG_S0))
    assert res == 3.75, f"{cpu_name} expected S0=3.75, got {res}"
    print(f"PASS {cpu_name} [{asm}] after VFP enable -> S0={res}")


def main():
    print(
        f"Unicorn {unicorn.__version__}, LIEF, Capstone {capstone.__version__}, "
        f"ARM1176={a.UC_CPU_ARM_1176}, CORTEX_A8={a.UC_CPU_ARM_CORTEX_A8}"
    )
    check_movw_mode("Thumb", UC_MODE_THUMB, THUMB_MOVW_R0_1)
    check_movw_mode("ARM", UC_MODE_ARM, ARM_MOVW_R0_1)
    check_vfp_one("Cortex-A8 Thumb", a.UC_CPU_ARM_CORTEX_A8, UC_MODE_THUMB, THUMB_VADD_S0_S1)
    check_vfp_one("ARM1176 ARM", a.UC_CPU_ARM_1176, UC_MODE_ARM, ARM_VADD_S0_S1)
    print("ALL SELFTESTS PASSED")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"SELFTEST FAILED: {exc}", file=sys.stderr)
        sys.exit(1)
