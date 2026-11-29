#!/usr/bin/env python3
"""Mach-O loader, import binder, VFS/C/CF/math stubs, and Unicorn harness base."""

from __future__ import annotations

import math
import os
import re
import struct
from collections import deque
from typing import Callable

import capstone
import lief
from unicorn import (
    UC_ARCH_ARM,
    UC_ERR_INSN_INVALID,
    UC_HOOK_CODE,
    UC_HOOK_MEM_WRITE,
    UC_MODE_ARM,
    UC_MODE_THUMB,
    UC_PROT_EXEC,
    UC_PROT_NONE,
    UC_PROT_READ,
    UC_PROT_WRITE,
    Uc,
    UcError,
)
from unicorn import arm_const as a

PAGE_SIZE = 0x1000

IMPORT_DATA_BASE = 0x18000000
IMPORT_DATA_SIZE = 0x00010000

STUB_BASE = 0x20000000
STUB_SIZE = 0x00010000
HELPER_BASE = 0x20010000
HELPER_SIZE = 0x00001000
STOP_ADDR = 0x20010800
CALLBACK_BASE = 0x20020000
CALLBACK_SIZE = 0x00001000

HEAP_BASE = 0x30000000
HEAP_SIZE = 32 * 1024 * 1024  # 32 MB

STACK_BASE = 0x40000000
STACK_SIZE = 4 * 1024 * 1024  # 4 MB

OUTPUT_BASE = 0x50000000
OUTPUT_SIZE = 1 * 1024 * 1024  # 1 MB

ARM_BX_LR = b"\x1e\xff\x2f\xe1"

# Position-independent ARMv6 comb/insertion qsort(base, n, size, compar),
# compiled for armv6-apple-ios3.1.3 (-marm -Os) with blx compar support.
QSORT_ADDR = HELPER_BASE
QSORT_BYTES = (
    b"\xf0@-\xe9\x0cp\x8d\xe2\x00\r-\xe9\x0c\xd0M\xe2\x02\x00Q\xe3\n\x00\x8d\xe9"
    b"I\x00\x00:\x02P\xa0\xe1\x00\x00R\xe3F\x00\x00\n\x04\xb0\x9d\xe5\x00\x80\xa0\xe1"
    b"\x0b\x01\x8b\xe0\x14\x11\x9f\xe5\x80\x00\xa0\xe1\r\x00P\xe3\x90\x11\x82\xe0"
    b'"\xb1\xa0\xe1\x01\xb0\xa03\t\x00K\xe2\x02\x00P\xe3\x04\x00\x9d\xe5\x0b\xb0\xa03'
    b"\x00\x00[\xe1\x17\x00\x00*\x95\x0b\n\xe0\x08`\xa0\xe1\x0b@\xa0\xe1\x0b\x00D\xe0"
    b"\x94\x85!\xe0\x90\x85 \xe0\x08 \x9d\xe52\xff/\xe1\x01\x00P\xe3\x08\x00\x00\xba"
    b"\x06\x00\xa0\xe1\x05\x10\xa0\xe1\n0\xd0\xe7\x00 \xd0\xe5\x01\x10Q\xe2\n \xc0\xe7"
    b"\x000\xc0\xe5\x01\x00\x80\xe2\xf8\xff\xff\x1a\x04\x00\x9d\xe5\x01@\x84\xe2"
    b"\x05`\x86\xe0\x00\x00T\xe1\xea\xff\xff:\x01\x00[\xe3\xd8\xff\xff\x8a\x00\xa0e\xe2"
    b"\x01\xb0\xa0\xe3\x08`\xa0\xe1\x00`\x8d\xe5\x0b@\xa0\xe1\x94\x85!\xe0\x01@D\xe2"
    b"\x08 \x9d\xe5\x94\x85 \xe02\xff/\xe1\x01\x00P\xe3\x0b\x00\x00\xba\x05\x00\x86\xe0"
    b"\x00\x10\xa0\xe3\x01 \xd6\xe7\x010\xd0\xe7\x01 \xc0\xe7\x010\xc6\xe7\x01\x10\x81\xe2"
    b"\x01\x00U\xe1\xf8\xff\xff\x1a\n`\x86\xe0\x00\x00T\xe3\xec\xff\xff\x1a\x00`\x9d\xe5"
    b"\x04\x00\x9d\xe5\x01\xb0\x8b\xe2\x05`\x86\xe0\x00\x00[\xe1\xe4\xff\xff\x1a"
    b"\x18\xd0G\xe2\x00\r\xbd\xe8\xf0\x80\xbd\xe8O\xec\xc4N"
)

VFS_TTS_PREFIX = "/System/Library/PrivateFrameworks/VoiceServices.framework/TTSResources"


class UnknownImportError(RuntimeError):
    """Raised when emulated code hits an import without an implemented stub."""

    def __init__(self, symbol: str, lr: int, stub_addr: int):
        super().__init__(f"Unknown import hit: {symbol} at stub 0x{stub_addr:08x} (LR=0x{lr:08x})")
        self.symbol = symbol
        self.lr = lr
        self.stub_addr = stub_addr


class EmulationFaultError(RuntimeError):
    """Raised when Unicorn hits an invalid instruction or memory fault."""

    def __init__(self, uc_err: UcError, pc: int, lr: int, insn_bytes: bytes = b""):
        super().__init__(
            f"CPU fault {uc_err} (errno={uc_err.errno}) at PC=0x{pc:08x} LR=0x{lr:08x}"
        )
        self.uc_err = uc_err
        self.pc = pc
        self.lr = lr
        self.insn_bytes = insn_bytes


def page_down(addr: int) -> int:
    return addr & ~(PAGE_SIZE - 1)


def page_up(addr: int) -> int:
    return (addr + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)


def build_default_rune_locale_32() -> bytes:
    """Build exact 32-bit Darwin _DefaultRuneLocale table (offset 0x34 to __runetype)."""
    header = b"RuneMagA" + b"NONE".ljust(32, b"\x00") + struct.pack("<3I", 0, 0, 0xFFFD)
    assert len(header) == 0x34
    runetype = []
    maplower = []
    mapupper = []
    for c in range(256):
        v = 0
        if c < 0x20 or c == 0x7F:
            v |= 0x00000200
        if 0x20 <= c <= 0x7E:
            v |= 0x00040000
        if 0x21 <= c <= 0x7E:
            v |= 0x00000800
        if c in (9, 10, 11, 12, 13, 32):
            v |= 0x00004000
        if c in (9, 32):
            v |= 0x00020000
        if ord("0") <= c <= ord("9"):
            v |= 0x00000400 | 0x00010000 | (c - ord("0"))
        if ord("A") <= c <= ord("Z"):
            v |= 0x00000100 | 0x00008000
            if c <= ord("F"):
                v |= 0x00010000 | (10 + c - ord("A"))
        if ord("a") <= c <= ord("z"):
            v |= 0x00000100 | 0x00001000
            if c <= ord("f"):
                v |= 0x00010000 | (10 + c - ord("a"))
        if (0x21 <= c <= 0x2F) or (0x3A <= c <= 0x40) or (0x5B <= c <= 0x60) or (0x7B <= c <= 0x7E):
            v |= 0x00002000
        runetype.append(v)
        maplower.append(c + 32 if 65 <= c <= 90 else c)
        mapupper.append(c - 32 if 97 <= c <= 122 else c)
    return header + struct.pack("<256I256I256I", *runetype, *maplower, *mapupper)


def parse_macho_slice(path: str):
    """Parse Mach-O file in memory without modifying original file."""
    with open(path, "rb") as f:
        raw = f.read()
    parsed = lief.MachO.parse(list(raw))
    if parsed is None:
        raise ValueError(f"LIEF failed to parse Mach-O: {path}")
    if len(parsed) == 0:
        raise ValueError(f"No Mach-O slice found in: {path}")
    if len(parsed) == 1:
        return parsed.at(0), raw
    for i in range(len(parsed)):
        b = parsed.at(i)
        if b.header.cpu_type == lief.MachO.Header.CPU_TYPE.ARM:
            return b, raw
    return parsed.at(0), raw


def collect_macho_bindings(binary) -> dict[int, str]:
    """Collect slot_va -> symbol_name from dyld_info and fallback dysymtab indirect syms."""
    slot_map: dict[int, str] = {}
    if binary.has_dyld_info:
        for bind in binary.dyld_info.bindings:
            if bind.symbol and bind.symbol.name:
                slot_map[bind.address] = bind.symbol.name

    # Fallback / supplement for classic Mach-O binaries without dyld_info bindings
    if binary.has_dynamic_symbol_command and binary.has_symbol_command:
        indirect = list(binary.dynamic_symbol_command.indirect_symbols)
        for sec in binary.sections:
            if sec.type in (
                lief.MachO.Section.TYPE.LAZY_SYMBOL_POINTERS,
                lief.MachO.Section.TYPE.NON_LAZY_SYMBOL_POINTERS,
            ):
                count = sec.size // 4
                start_idx = sec.reserved1
                for i in range(count):
                    slot_va = sec.virtual_address + i * 4
                    if slot_va in slot_map:
                        continue
                    idx_pos = start_idx + i
                    if idx_pos >= len(indirect):
                        continue
                    sym = indirect[idx_pos]
                    if getattr(sym, "name", None):
                        slot_map[slot_va] = sym.name
    return slot_map


class MachOEmulator:
    """Unicorn ARM/Thumb emulator harness for 32-bit iOS Mach-O binaries."""

    def __init__(
        self,
        binary_path: str,
        cpu_model: int,
        mode: int,
        tts_resources_dir: str,
        trace_divergence: bool = False,
        verbose_stubs: bool = False,
        voiced_log_mask: int = 0,
    ):
        self.binary_path = binary_path
        self.cpu_model = cpu_model
        self.mode = mode
        self.tts_resources_dir = os.path.abspath(tts_resources_dir)
        self.trace_divergence = trace_divergence
        self.verbose_stubs = verbose_stubs
        self.voiced_log_mask = voiced_log_mask

        self.binary, self._raw_file = parse_macho_slice(binary_path)
        self.uc = Uc(UC_ARCH_ARM, mode)
        self.uc.ctl_set_cpu_model(cpu_model)

        self.text_ranges: list[tuple[int, int]] = []
        self.cfstring_range: tuple[int, int] | None = None
        self.stub_map: dict[int, str] = {}
        self.sym_to_stub: dict[str, int] = {}
        self.data_imports: dict[str, int] = {}
        self.custom_callbacks: dict[int, Callable[[MachOEmulator, Uc], None]] = {}

        # Allocator state
        self._heap_ptr = HEAP_BASE
        self.allocations: dict[int, int] = {}
        self.free_blocks: list[tuple[int, int]] = []
        self._output_ptr = OUTPUT_BASE

        # VFS / FD state
        self._next_fd = 10
        self.fds: dict[int, object] = {}
        self.fd_paths: dict[int, str] = {}
        self.file_ptrs: dict[int, int] = {}

        # CoreFoundation & TLS object tables
        self._next_cf_id = 1
        self.cf_objects: dict[int, dict] = {}
        self.cf_refcounts: dict[int, int] = {}
        self._next_tls_key = 1
        self.tls: dict[int, int] = {}

        # Diagnostics & tracing
        self.insn_count = 0
        self.stub_call_count = 0
        self.called_stubs: dict[str, int] = {}
        self.unknown_import: tuple[str, int, int] | None = None
        self.abort_reason: str | None = None
        self.events: list[tuple] = []
        self.ring_buffer: deque[tuple[int, int, int]] = deque(maxlen=250)
        self._cs_arm = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_ARM)
        self._cs_thumb = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB)

        self._load_macho()
        self._setup_runtime()
        self._bind_imports()
        self._install_hooks()

    def _enable_vfp(self):
        cpacr = self.uc.reg_read(a.UC_ARM_REG_C1_C0_2)
        self.uc.reg_write(a.UC_ARM_REG_C1_C0_2, cpacr | (0xF << 20))
        self.uc.reg_write(a.UC_ARM_REG_FPEXC, 0x40000000)

    def _load_macho(self):
        mapped_pages: dict[int, int] = {}
        for seg in self.binary.segments:
            vm = seg.virtual_address
            vmsz = seg.virtual_size
            if vmsz == 0:
                continue
            p_start = page_down(vm)
            p_end = page_up(vm + vmsz)
            prot = int(seg.init_protection) & 7
            for p in range(p_start, p_end, PAGE_SIZE):
                mapped_pages[p] = mapped_pages.get(p, 0) | prot
            if (int(seg.init_protection) & 4) != 0:
                self.text_ranges.append((vm, vm + vmsz))

        # Merge contiguous pages and map
        sorted_pages = sorted(mapped_pages.keys())
        if sorted_pages:
            run_start = sorted_pages[0]
            run_prot = mapped_pages[run_start]
            run_end = run_start + PAGE_SIZE
            for p in sorted_pages[1:]:
                if p == run_end and mapped_pages[p] == run_prot:
                    run_end += PAGE_SIZE
                else:
                    self.uc.mem_map(run_start, run_end - run_start, run_prot or UC_PROT_NONE)
                    run_start = p
                    run_prot = mapped_pages[p]
                    run_end = p + PAGE_SIZE
            self.uc.mem_map(run_start, run_end - run_start, run_prot or UC_PROT_NONE)

        # Write segment file bytes + zero fill up to vmsize
        for seg in self.binary.segments:
            vmsz = seg.virtual_size
            if vmsz == 0:
                continue
            foff = seg.file_offset
            fsz = seg.file_size
            if fsz > 0:
                chunk = self._raw_file[foff : foff + fsz]
                if len(chunk) < vmsz:
                    chunk = chunk + b"\x00" * (vmsz - len(chunk))
                else:
                    chunk = chunk[:vmsz]
                self.uc.mem_write(seg.virtual_address, chunk)
            elif int(seg.init_protection) != 0:
                self.uc.mem_write(seg.virtual_address, b"\x00" * vmsz)

        cfsec = self.binary.get_section("__cfstring")
        if cfsec and cfsec.size > 0:
            self.cfstring_range = (cfsec.virtual_address, cfsec.virtual_address + cfsec.size)

    def _setup_runtime(self):
        self.uc.mem_map(IMPORT_DATA_BASE, IMPORT_DATA_SIZE, UC_PROT_READ | UC_PROT_WRITE)
        self.uc.mem_map(STUB_BASE, STUB_SIZE, UC_PROT_READ | UC_PROT_EXEC)
        self.uc.mem_map(HELPER_BASE, HELPER_SIZE, UC_PROT_READ | UC_PROT_EXEC)
        self.uc.mem_map(CALLBACK_BASE, CALLBACK_SIZE, UC_PROT_READ | UC_PROT_EXEC)
        self.uc.mem_map(HEAP_BASE, HEAP_SIZE, UC_PROT_READ | UC_PROT_WRITE)
        self.uc.mem_map(STACK_BASE, STACK_SIZE, UC_PROT_READ | UC_PROT_WRITE)
        self.uc.mem_map(OUTPUT_BASE, OUTPUT_SIZE, UC_PROT_READ | UC_PROT_WRITE)

        # Write guest ARM qsort and sentinel stop instruction
        self.uc.mem_write(QSORT_ADDR, QSORT_BYTES)
        self.uc.mem_write(STOP_ADDR, ARM_BX_LR)

        # Populate imported data area
        self.uc.mem_write(IMPORT_DATA_BASE, b"\x00" * IMPORT_DATA_SIZE)
        # File pointers & standard globals
        self.stderr_file = IMPORT_DATA_BASE + 0x0100
        self.stdout_file = IMPORT_DATA_BASE + 0x0110
        self.stdin_file = IMPORT_DATA_BASE + 0x0120
        self.stderrp_cell = IMPORT_DATA_BASE + 0x0140
        self.stdoutp_cell = IMPORT_DATA_BASE + 0x0144
        self.uc.mem_write(self.stderrp_cell, struct.pack("<I", self.stderr_file))
        self.uc.mem_write(self.stdoutp_cell, struct.pack("<I", self.stdout_file))

        self.errno_addr = IMPORT_DATA_BASE + 0x0200
        self.active_log_options_addr = IMPORT_DATA_BASE + 0x0210
        self.uc.mem_write(self.active_log_options_addr, struct.pack("<I", self.voiced_log_mask))

        self.cf_class_ref_addr = IMPORT_DATA_BASE + 0x0300
        self.k_cf_alloc_default = IMPORT_DATA_BASE + 0x0320
        self.k_cf_alloc_null = IMPORT_DATA_BASE + 0x0330
        self.k_cf_bool_true = IMPORT_DATA_BASE + 0x0340
        self.k_cf_bool_false = IMPORT_DATA_BASE + 0x0350
        self.k_cf_null = IMPORT_DATA_BASE + 0x0360
        self.k_cf_runloop_common = IMPORT_DATA_BASE + 0x0370
        self.k_cf_runloop_default = IMPORT_DATA_BASE + 0x0380
        self.k_cf_array_cb = IMPORT_DATA_BASE + 0x0390
        self.k_cf_dict_key_cb = IMPORT_DATA_BASE + 0x03B0
        self.k_cf_dict_val_cb = IMPORT_DATA_BASE + 0x03D0
        self.k_cf_set_cb = IMPORT_DATA_BASE + 0x03F0
        self.k_vs_framework_path_ptr = IMPORT_DATA_BASE + 0x0410
        self.k_vs_error_domain_ptr = IMPORT_DATA_BASE + 0x0414
        self.ndr_record_addr = IMPORT_DATA_BASE + 0x0420
        self.mach_task_self_addr = IMPORT_DATA_BASE + 0x0430

        # CFString pointers (kVSFrameworkPath is a CFStringRef symbol -> pointer to CFStringRef)
        fw_cfstr = self.make_cf_string("/System/Library/PrivateFrameworks/VoiceServices.framework")
        err_cfstr = self.make_cf_string("VSErrorDomain")
        self.uc.mem_write(self.k_vs_framework_path_ptr, struct.pack("<I", fw_cfstr))
        self.uc.mem_write(self.k_vs_error_domain_ptr, struct.pack("<I", err_cfstr))

        # 32-bit Darwin _DefaultRuneLocale at 0x18001000
        self.default_rune_locale_addr = IMPORT_DATA_BASE + 0x1000
        self.uc.mem_write(self.default_rune_locale_addr, build_default_rune_locale_32())

        self.data_imports = {
            "___stderrp": self.stderrp_cell,
            "___stdoutp": self.stdoutp_cell,
            "___ActiveLogOptions": self.active_log_options_addr,
            "__DefaultRuneLocale": self.default_rune_locale_addr,
            "___CFConstantStringClassReference": self.cf_class_ref_addr,
            "_kCFAllocatorDefault": self.k_cf_alloc_default,
            "_kCFAllocatorNull": self.k_cf_alloc_null,
            "_kCFBooleanTrue": self.k_cf_bool_true,
            "_kCFBooleanFalse": self.k_cf_bool_false,
            "_kCFNull": self.k_cf_null,
            "_kCFRunLoopCommonModes": self.k_cf_runloop_common,
            "_kCFRunLoopDefaultMode": self.k_cf_runloop_default,
            "_kCFTypeArrayCallBacks": self.k_cf_array_cb,
            "_kCFTypeDictionaryKeyCallBacks": self.k_cf_dict_key_cb,
            "_kCFTypeDictionaryValueCallBacks": self.k_cf_dict_val_cb,
            "_kCFTypeSetCallBacks": self.k_cf_set_cb,
            "_kVSFrameworkPath": self.k_vs_framework_path_ptr,
            "_kVSErrorDomain": self.k_vs_error_domain_ptr,
            "_NDR_record": self.ndr_record_addr,
            "_mach_task_self_": self.mach_task_self_addr,
        }

        self.uc.reg_write(a.UC_ARM_REG_SP, STACK_BASE + STACK_SIZE - 0x100)
        self._enable_vfp()

    def _bind_imports(self):
        bindings = collect_macho_bindings(self.binary)
        stub_idx = 0
        for slot_va, sym_name in sorted(bindings.items()):
            if sym_name in self.data_imports:
                target = self.data_imports[sym_name]
            elif sym_name.startswith("_kVS") or sym_name.startswith("__kCF"):
                # Non-lazy VoiceServices / CF constant pointer
                addr = IMPORT_DATA_BASE + 0x0500 + len(self.data_imports) * 4
                self.data_imports[sym_name] = addr
                cf = self.make_cf_string(sym_name)
                self.uc.mem_write(addr, struct.pack("<I", cf))
                target = addr
            elif sym_name == "_qsort":
                target = QSORT_ADDR
                self.sym_to_stub[sym_name] = QSORT_ADDR
                self.stub_map[QSORT_ADDR] = "_qsort"
            else:
                if sym_name not in self.sym_to_stub:
                    stub_addr = STUB_BASE + stub_idx * 4
                    stub_idx += 1
                    assert stub_addr + 4 <= STUB_BASE + STUB_SIZE
                    self.uc.mem_write(stub_addr, ARM_BX_LR)
                    self.sym_to_stub[sym_name] = stub_addr
                    self.stub_map[stub_addr] = sym_name
                target = self.sym_to_stub[sym_name]
            self.uc.mem_write(slot_va, struct.pack("<I", target))

    def register_callback(self, index: int, fn: Callable[[MachOEmulator, Uc], None]) -> int:
        """Register a Python callback in guest executable space (returns ARM-mode addr)."""
        addr = CALLBACK_BASE + index * 4
        assert addr + 4 <= CALLBACK_BASE + CALLBACK_SIZE
        self.uc.mem_write(addr, ARM_BX_LR)
        self.custom_callbacks[addr] = fn
        return addr

    def _install_hooks(self):
        self.uc.hook_add(UC_HOOK_CODE, self._on_stub_code, begin=STUB_BASE, end=STUB_BASE + STUB_SIZE)
        self.uc.hook_add(UC_HOOK_CODE, self._on_qsort_entry, begin=QSORT_ADDR, end=QSORT_ADDR + 4)
        self.uc.hook_add(
            UC_HOOK_CODE, self._on_callback_code, begin=CALLBACK_BASE, end=CALLBACK_BASE + CALLBACK_SIZE
        )
        if self.trace_divergence:
            for lo, hi in self.text_ranges:
                self.uc.hook_add(UC_HOOK_CODE, self._on_trace_insn, begin=lo, end=hi)
            self.uc.hook_add(
                UC_HOOK_MEM_WRITE, self._on_mem_write, begin=HEAP_BASE, end=HEAP_BASE + HEAP_SIZE
            )
            self.uc.hook_add(
                UC_HOOK_MEM_WRITE, self._on_mem_write, begin=OUTPUT_BASE, end=OUTPUT_BASE + OUTPUT_SIZE
            )

    def _on_trace_insn(self, uc: Uc, address: int, size: int, user_data):
        self.insn_count += 1
        cpsr = uc.reg_read(a.UC_ARM_REG_CPSR)
        self.ring_buffer.append((address, size, 1 if (cpsr & 0x20) else 0))

    def _on_mem_write(self, uc: Uc, access: int, address: int, size: int, value: int, user_data):
        cpsr = uc.reg_read(a.UC_ARM_REG_CPSR)
        if cpsr & 0x0600FC00:
            # Unicorn 2.1.4 TCG leaves stale IT bits in CPSR after UC_HOOK_MEM_WRITE inside
            # Thumb-2 IT blocks, causing subsequent blocks to mis-predicate instructions.
            uc.reg_write(a.UC_ARM_REG_CPSR, cpsr & ~0x0600FC00)
        pc = uc.reg_read(a.UC_ARM_REG_PC)
        self.events.append(("W", pc, address, size, value & ((1 << (size * 8)) - 1)))

    def _on_qsort_entry(self, uc: Uc, address: int, size: int, user_data):
        self.stub_call_count += 1
        self.called_stubs["_qsort"] = self.called_stubs.get("_qsort", 0) + 1
        if self.trace_divergence:
            r0, r1, r2, r3 = self.read_regs(4)
            lr = uc.reg_read(a.UC_ARM_REG_LR)
            self.events.append(("CALL", "_qsort", lr, (r0, r1, r2, r3)))

    def _on_callback_code(self, uc: Uc, address: int, size: int, user_data):
        fn = self.custom_callbacks.get(address)
        if fn is None:
            self.abort_reason = f"Unregistered callback at 0x{address:08x}"
            uc.emu_stop()
            return
        fn(self, uc)

    def _on_stub_code(self, uc: Uc, address: int, size: int, user_data):
        sym = self.stub_map.get(address)
        if sym is None:
            self.abort_reason = f"Unmapped stub at 0x{address:08x}"
            uc.emu_stop()
            return
        lr = uc.reg_read(a.UC_ARM_REG_LR)
        self.stub_call_count += 1
        self.called_stubs[sym] = self.called_stubs.get(sym, 0) + 1
        handler = STUB_HANDLERS.get(sym)
        if handler is None:
            r0, r1, r2, r3 = self.read_regs(4)
            msg = (
                f"[UNKNOWN IMPORT] {sym} at 0x{address:08x} LR=0x{lr:08x} "
                f"R0=0x{r0:08x} R1=0x{r1:08x} R2=0x{r2:08x} R3=0x{r3:08x}"
            )
            print(msg, flush=True)
            self.unknown_import = (sym, lr, address)
            self.abort_reason = msg
            uc.emu_stop()
            return
        if self.trace_divergence:
            args = self.read_regs(4)
            self.events.append(("CALL", sym, lr, args))
        if self.verbose_stubs:
            args = self.read_regs(4)
            print(f"  [STUB] {sym}(0x{args[0]:x}, 0x{args[1]:x}, 0x{args[2]:x}, 0x{args[3]:x}) LR=0x{lr:x}")
        handler(self, uc)

    def format_ring_buffer(self, trans_to_orig: dict[int, int] | None = None) -> list[str]:
        out = []
        for addr, sz, is_thumb in self.ring_buffer:
            try:
                raw = bytes(self.uc.mem_read(addr, min(sz, 4)))
            except Exception:
                raw = b""
            cs = self._cs_thumb if is_thumb else self._cs_arm
            insns = list(cs.disasm(raw, addr))
            orig_tag = ""
            if trans_to_orig:
                orig_pc = trans_to_orig.get(addr & ~1)
                if orig_pc is not None:
                    orig_tag = f" [orig 0x{orig_pc:08x}]"
            if insns:
                i = insns[0]
                out.append(f"0x{addr:08x} ({'T' if is_thumb else 'A'}): {i.mnemonic:8s} {i.op_str}{orig_tag}")
            else:
                out.append(f"0x{addr:08x} ({'T' if is_thumb else 'A'}): .bytes {raw.hex()}{orig_tag}")
        return out

    # ---------- Execution helpers ----------

    def call(self, addr: int, args: tuple[int, ...] = (), thumb: bool | None = None) -> int:
        """Invoke a guest function with softfp args (r0-r3 + stack) and return R0."""
        if thumb is None:
            thumb = self.mode == UC_MODE_THUMB
        start = (addr | 1) if thumb else (addr & ~1)

        sp = self.uc.reg_read(a.UC_ARM_REG_SP)
        sp_saved = sp
        if len(args) > 4:
            extra = args[4:]
            sp = (sp - len(extra) * 4) & ~7
            for idx, val in enumerate(extra):
                self.write_u32(sp + idx * 4, val & 0xFFFFFFFF)
        self.uc.reg_write(a.UC_ARM_REG_SP, sp)

        reg_ids = (a.UC_ARM_REG_R0, a.UC_ARM_REG_R1, a.UC_ARM_REG_R2, a.UC_ARM_REG_R3)
        for idx, reg_id in enumerate(reg_ids):
            val = args[idx] if idx < len(args) else 0
            self.uc.reg_write(reg_id, val & 0xFFFFFFFF)

        self.uc.reg_write(a.UC_ARM_REG_LR, STOP_ADDR)
        self.unknown_import = None
        self.abort_reason = None

        try:
            self.uc.emu_start(start, STOP_ADDR)
        except UcError as exc:
            pc = self.uc.reg_read(a.UC_ARM_REG_PC)
            lr = self.uc.reg_read(a.UC_ARM_REG_LR)
            try:
                bad = bytes(self.uc.mem_read(pc, 4))
            except Exception:
                bad = b""
            raise EmulationFaultError(exc, pc, lr, bad) from exc
        finally:
            self.uc.reg_write(a.UC_ARM_REG_SP, sp_saved)

        if self.unknown_import is not None:
            sym, lr, stub_addr = self.unknown_import
            raise UnknownImportError(sym, lr, stub_addr)
        if self.abort_reason is not None:
            raise RuntimeError(self.abort_reason)

        return self.uc.reg_read(a.UC_ARM_REG_R0)

    # ---------- Memory & Register Helpers ----------

    def read_regs(self, count: int = 4) -> tuple[int, ...]:
        ids = (a.UC_ARM_REG_R0, a.UC_ARM_REG_R1, a.UC_ARM_REG_R2, a.UC_ARM_REG_R3)
        return tuple(self.uc.reg_read(ids[i]) for i in range(count))

    def stack_arg(self, idx: int) -> int:
        sp = self.uc.reg_read(a.UC_ARM_REG_SP)
        return self.read_u32(sp + idx * 4)

    def read_u32(self, addr: int) -> int:
        return struct.unpack("<I", self.uc.mem_read(addr, 4))[0]

    def write_u32(self, addr: int, val: int):
        self.uc.mem_write(addr, struct.pack("<I", val & 0xFFFFFFFF))

    def read_cstr(self, addr: int, max_len: int = 4096) -> bytes:
        if addr == 0:
            return b""
        out = bytearray()
        cur = addr
        while len(out) < max_len:
            chunk = bytes(self.uc.mem_read(cur, min(256, max_len - len(out))))
            nul = chunk.find(b"\x00")
            if nul != -1:
                out.extend(chunk[:nul])
                break
            out.extend(chunk)
            cur += len(chunk)
        return bytes(out)

    def write_cstr(self, addr: int, s: str | bytes):
        raw = s.encode("utf-8") if isinstance(s, str) else s
        self.uc.mem_write(addr, raw + b"\x00")

    # ---------- Heap & Output Allocators ----------

    def heap_alloc(self, size: int) -> int:
        sz = max(int(size), 1)
        aligned = (sz + 7) & ~7
        # First-fit reuse from free_blocks
        for i, (addr, bsz) in enumerate(self.free_blocks):
            if bsz >= aligned:
                del self.free_blocks[i]
                if bsz > aligned + 16:
                    self.free_blocks.append((addr + aligned, bsz - aligned))
                    self.allocations[addr] = aligned
                else:
                    self.allocations[addr] = bsz
                return addr
        addr = self._heap_ptr
        if addr + aligned > HEAP_BASE + HEAP_SIZE:
            raise MemoryError(f"Emulator heap exhausted requesting {aligned} bytes")
        self._heap_ptr += aligned
        self.allocations[addr] = aligned
        return addr

    def heap_free(self, ptr: int):
        if ptr == 0:
            return
        sz = self.allocations.pop(ptr, None)
        if sz is not None:
            self.free_blocks.append((ptr, sz))

    def heap_realloc(self, ptr: int, new_size: int) -> int:
        if ptr == 0:
            return self.heap_alloc(new_size)
        if new_size == 0:
            self.heap_free(ptr)
            return 0
        old_sz = self.allocations.get(ptr, 0)
        if new_size <= old_sz:
            return ptr
        new_ptr = self.heap_alloc(new_size)
        if old_sz > 0:
            self.uc.mem_write(new_ptr, bytes(self.uc.mem_read(ptr, min(old_sz, new_size))))
        self.heap_free(ptr)
        return new_ptr

    def output_alloc(self, size: int) -> int:
        aligned = (size + 15) & ~15
        addr = self._output_ptr
        if addr + aligned > OUTPUT_BASE + OUTPUT_SIZE:
            raise MemoryError("Output buffer region exhausted")
        self._output_ptr += aligned
        self.uc.mem_write(addr, b"\x00" * aligned)
        return addr

    # ---------- VFS ----------

    def resolve_vfs_path(self, guest_path: str) -> str | None:
        norm = os.path.normpath(guest_path)
        if norm == VFS_TTS_PREFIX:
            return self.tts_resources_dir
        if norm.startswith(VFS_TTS_PREFIX + "/"):
            rel = norm[len(VFS_TTS_PREFIX) + 1 :]
            cand = os.path.normpath(os.path.join(self.tts_resources_dir, rel))
            if cand == self.tts_resources_dir or cand.startswith(self.tts_resources_dir + os.sep):
                return cand
        return None

    # ---------- CoreFoundation Object Table ----------

    def _alloc_cf_handle(self, obj: dict) -> int:
        cid = self._next_cf_id
        self._next_cf_id += 1
        # Place tagged CF object pointers in a recognizable non-zero range
        ptr = 0x3F000000 + cid * 16
        self.cf_objects[ptr] = obj
        self.cf_refcounts[ptr] = 1
        return ptr

    def make_cf_string(self, text: str, mutable: bool = False) -> int:
        return self._alloc_cf_handle({"type": "CFString", "text": text, "mutable": mutable})

    def make_cf_url(self, path: str, is_dir: bool = False) -> int:
        return self._alloc_cf_handle({"type": "CFURL", "path": path, "is_dir": is_dir})

    def make_cf_data(self, data: bytes) -> int:
        buf = self.heap_alloc(max(len(data), 1))
        if data:
            self.uc.mem_write(buf, data)
        return self._alloc_cf_handle({"type": "CFData", "bytes": data, "ptr": buf})

    def make_cf_array(self, items: list | None = None) -> int:
        return self._alloc_cf_handle({"type": "CFArray", "items": list(items or [])})

    def make_cf_dict(self, cstr_keys: bool = False) -> int:
        return self._alloc_cf_handle({"type": "CFDictionary", "items": {}, "cstr_keys": cstr_keys})

    def read_cf_string(self, ptr: int) -> str:
        if ptr == 0:
            return ""
        obj = self.cf_objects.get(ptr)
        if obj is not None:
            if obj["type"] == "CFString":
                return obj["text"]
            if obj["type"] == "CFURL":
                return obj["path"]
        # Check static __cfstring literal inside Mach-O __DATA,__cfstring
        if self.cfstring_range and self.cfstring_range[0] <= ptr < self.cfstring_range[1]:
            info = self.read_u32(ptr + 4)
            data_ptr = self.read_u32(ptr + 8)
            length = self.read_u32(ptr + 12)
            if info & 0x10:  # UTF-16
                raw = bytes(self.uc.mem_read(data_ptr, length * 2))
                return raw.decode("utf-16-le", errors="replace")
            raw = bytes(self.uc.mem_read(data_ptr, length))
            return raw.decode("utf-8", errors="replace")
        # Fallback: maybe a static CFString in general guest memory
        try:
            data_ptr = self.read_u32(ptr + 8)
            length = self.read_u32(ptr + 12)
            if 0 < data_ptr and length < 4096:
                raw = bytes(self.uc.mem_read(data_ptr, length))
                return raw.decode("utf-8", errors="replace")
        except Exception:
            pass
        raise KeyError(f"Unknown CFStringRef 0x{ptr:08x}")

    def cf_retain(self, ptr: int) -> int:
        if ptr in self.cf_refcounts:
            self.cf_refcounts[ptr] += 1
        return ptr

    def cf_release(self, ptr: int):
        if ptr in self.cf_refcounts:
            self.cf_refcounts[ptr] -= 1
            if self.cf_refcounts[ptr] <= 0:
                self.cf_refcounts.pop(ptr, None)
                obj = self.cf_objects.pop(ptr, None)
                if obj and obj["type"] == "CFData" and obj.get("ptr"):
                    self.heap_free(obj["ptr"])


# ---------- printf / format string helper ----------

_FMT_RE = re.compile(r"%([#0\- +]*)(\*|\d+)?(?:\.(\*|\d+))?(hh|h|ll|l|z|t)?([diuoxXfFeEgGaAcspn%])")


def format_c_string(emu: MachOEmulator, fmt: str, arg_reader: Callable[[str], int]) -> str:
    """Format a C printf string pulling arguments sequentially via arg_reader(kind)."""
    out = []
    pos = 0
    for m in _FMT_RE.finditer(fmt):
        out.append(fmt[pos : m.start()])
        pos = m.end()
        flags, width_s, prec_s, length, conv = m.groups()
        if conv == "%":
            out.append("%")
            continue
        width = None
        if width_s == "*":
            width = struct.unpack("<i", struct.pack("<I", arg_reader("i")))[0]
        elif width_s:
            width = int(width_s)
        prec = None
        if prec_s == "*":
            prec = struct.unpack("<i", struct.pack("<I", arg_reader("i")))[0]
        elif prec_s is not None:
            prec = int(prec_s)

        if conv in ("d", "i"):
            val = arg_reader("q" if length == "ll" else "i")
            if length == "ll":
                val = struct.unpack("<q", struct.pack("<Q", val))[0]
            elif length == "h":
                val = struct.unpack("<h", struct.pack("<H", val & 0xFFFF))[0]
            else:
                val = struct.unpack("<i", struct.pack("<I", val & 0xFFFFFFFF))[0]
            s = str(val)
        elif conv in ("u", "x", "X", "o"):
            val = arg_reader("q" if length == "ll" else "i")
            if length == "h":
                val &= 0xFFFF
            elif length != "ll":
                val &= 0xFFFFFFFF
            if conv == "u":
                s = str(val)
            elif conv == "x":
                s = format(val, "x")
            elif conv == "X":
                s = format(val, "X")
            else:
                s = format(val, "o")
        elif conv == "p":
            val = arg_reader("i") & 0xFFFFFFFF
            s = f"0x{val:x}"
        elif conv == "c":
            val = arg_reader("i") & 0xFF
            s = chr(val)
        elif conv == "s":
            ptr = arg_reader("i")
            if ptr == 0:
                s = "(null)"
            else:
                raw = emu.read_cstr(ptr, max_len=prec if prec is not None else 4096)
                s = raw.decode("utf-8", errors="replace")
                if prec is not None:
                    s = s[:prec]
        elif conv in ("f", "F", "e", "E", "g", "G"):
            bits = arg_reader("d")
            val = struct.unpack("<d", struct.pack("<Q", bits))[0]
            p = 6 if prec is None else prec
            s = format(val, f".{p}{conv}")
        else:
            arg_reader("i")
            s = f"%{conv}"

        if width is not None and len(s) < abs(width):
            pad_char = "0" if ("0" in flags and "-" not in flags) else " "
            if "-" in flags or width < 0:
                s = s.ljust(abs(width))
            else:
                s = s.rjust(abs(width), pad_char)
        out.append(s)
    out.append(fmt[pos:])
    return "".join(out)


def make_reg_va_reader(emu: MachOEmulator, uc: Uc, first_reg_idx: int):
    """Build sequential arg reader starting at register index `first_reg_idx` (0..3), then stack."""
    state = {"idx": first_reg_idx}
    reg_vals = emu.read_regs(4)
    sp = uc.reg_read(a.UC_ARM_REG_SP)

    def next_word() -> int:
        i = state["idx"]
        state["idx"] += 1
        if i < 4:
            return reg_vals[i]
        return emu.read_u32(sp + (i - 4) * 4)

    def reader(kind: str) -> int:
        if kind in ("d", "q"):
            lo = next_word()
            hi = next_word()
            return lo | (hi << 32)
        return next_word()

    return reader


def make_mem_va_reader(emu: MachOEmulator, va_ptr: int):
    """Build sequential arg reader reading from a guest va_list pointer."""
    state = {"ptr": va_ptr}

    def next_word() -> int:
        v = emu.read_u32(state["ptr"])
        state["ptr"] += 4
        return v

    def reader(kind: str) -> int:
        if kind in ("d", "q"):
            lo = next_word()
            hi = next_word()
            return lo | (hi << 32)
        return next_word()

    return reader


# ---------- Stub Implementations ----------


def _stub_malloc(emu: MachOEmulator, uc: Uc):
    sz = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, emu.heap_alloc(sz))


def _stub_calloc(emu: MachOEmulator, uc: Uc):
    n, sz = emu.read_regs(2)
    total = max(n * sz, 1)
    addr = emu.heap_alloc(total)
    uc.mem_write(addr, b"\x00" * total)
    uc.reg_write(a.UC_ARM_REG_R0, addr)


def _stub_realloc(emu: MachOEmulator, uc: Uc):
    ptr, sz = emu.read_regs(2)
    uc.reg_write(a.UC_ARM_REG_R0, emu.heap_realloc(ptr, sz))


def _stub_free(emu: MachOEmulator, uc: Uc):
    ptr = uc.reg_read(a.UC_ARM_REG_R0)
    emu.heap_free(ptr)


def _stub_malloc_size(emu: MachOEmulator, uc: Uc):
    ptr = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, emu.allocations.get(ptr, 0))


def _stub_memcpy(emu: MachOEmulator, uc: Uc):
    dst, src, n = emu.read_regs(3)
    if n > 0:
        data = bytes(uc.mem_read(src, n))
        uc.mem_write(dst, data)
    uc.reg_write(a.UC_ARM_REG_R0, dst)


def _stub_memset(emu: MachOEmulator, uc: Uc):
    dst, val, n = emu.read_regs(3)
    if n > 0:
        uc.mem_write(dst, bytes([val & 0xFF]) * n)
    uc.reg_write(a.UC_ARM_REG_R0, dst)


def _stub_memcmp(emu: MachOEmulator, uc: Uc):
    p1, p2, n = emu.read_regs(3)
    if n == 0:
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    b1 = bytes(uc.mem_read(p1, n))
    b2 = bytes(uc.mem_read(p2, n))
    res = -1 if b1 < b2 else (1 if b1 > b2 else 0)
    uc.reg_write(a.UC_ARM_REG_R0, res & 0xFFFFFFFF)


def _stub_memchr(emu: MachOEmulator, uc: Uc):
    ptr, ch, n = emu.read_regs(3)
    if n > 0:
        data = bytes(uc.mem_read(ptr, n))
        idx = data.find(bytes([ch & 0xFF]))
        if idx != -1:
            uc.reg_write(a.UC_ARM_REG_R0, ptr + idx)
            return
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_strlen(emu: MachOEmulator, uc: Uc):
    s = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, len(emu.read_cstr(s, max_len=1024 * 1024)))


def _stub_strcpy(emu: MachOEmulator, uc: Uc):
    dst, src = emu.read_regs(2)
    raw = emu.read_cstr(src, max_len=1024 * 1024)
    uc.mem_write(dst, raw + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, dst)


def _stub_strlcpy(emu: MachOEmulator, uc: Uc):
    dst, src, size = emu.read_regs(3)
    raw = emu.read_cstr(src, max_len=1024 * 1024)
    if size > 0:
        copy = raw[: size - 1]
        uc.mem_write(dst, copy + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, len(raw))


def _stub_strncpy(emu: MachOEmulator, uc: Uc):
    dst, src, n = emu.read_regs(3)
    raw = emu.read_cstr(src, max_len=n)
    out = raw[:n].ljust(n, b"\x00")
    if n > 0:
        uc.mem_write(dst, out)
    uc.reg_write(a.UC_ARM_REG_R0, dst)


def _stub_strcat(emu: MachOEmulator, uc: Uc):
    dst, src = emu.read_regs(2)
    d_raw = emu.read_cstr(dst, max_len=1024 * 1024)
    s_raw = emu.read_cstr(src, max_len=1024 * 1024)
    uc.mem_write(dst + len(d_raw), s_raw + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, dst)


def _stub_strncat(emu: MachOEmulator, uc: Uc):
    dst, src, n = emu.read_regs(3)
    d_raw = emu.read_cstr(dst, max_len=1024 * 1024)
    s_raw = emu.read_cstr(src, max_len=n)[:n]
    uc.mem_write(dst + len(d_raw), s_raw + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, dst)


def _stub_strcmp(emu: MachOEmulator, uc: Uc):
    s1, s2 = emu.read_regs(2)
    b1 = emu.read_cstr(s1, max_len=1024 * 1024)
    b2 = emu.read_cstr(s2, max_len=1024 * 1024)
    res = -1 if b1 < b2 else (1 if b1 > b2 else 0)
    uc.reg_write(a.UC_ARM_REG_R0, res & 0xFFFFFFFF)


def _stub_strncmp(emu: MachOEmulator, uc: Uc):
    s1, s2, n = emu.read_regs(3)
    if n == 0:
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    b1 = emu.read_cstr(s1, max_len=n)[:n]
    b2 = emu.read_cstr(s2, max_len=n)[:n]
    res = -1 if b1 < b2 else (1 if b1 > b2 else 0)
    uc.reg_write(a.UC_ARM_REG_R0, res & 0xFFFFFFFF)


def _stub_strchr(emu: MachOEmulator, uc: Uc):
    s, ch = emu.read_regs(2)
    ch &= 0xFF
    raw = emu.read_cstr(s, max_len=1024 * 1024)
    if ch == 0:
        uc.reg_write(a.UC_ARM_REG_R0, s + len(raw))
        return
    idx = raw.find(bytes([ch]))
    uc.reg_write(a.UC_ARM_REG_R0, (s + idx) if idx != -1 else 0)


def _stub_strrchr(emu: MachOEmulator, uc: Uc):
    s, ch = emu.read_regs(2)
    ch &= 0xFF
    raw = emu.read_cstr(s, max_len=1024 * 1024)
    if ch == 0:
        uc.reg_write(a.UC_ARM_REG_R0, s + len(raw))
        return
    idx = raw.rfind(bytes([ch]))
    uc.reg_write(a.UC_ARM_REG_R0, (s + idx) if idx != -1 else 0)


def _stub_strstr(emu: MachOEmulator, uc: Uc):
    hay, needle = emu.read_regs(2)
    hb = emu.read_cstr(hay, max_len=1024 * 1024)
    nb = emu.read_cstr(needle, max_len=1024 * 1024)
    idx = hb.find(nb)
    uc.reg_write(a.UC_ARM_REG_R0, (hay + idx) if idx != -1 else 0)


def _stub_strpbrk(emu: MachOEmulator, uc: Uc):
    s, accept = emu.read_regs(2)
    sb = emu.read_cstr(s, max_len=1024 * 1024)
    ab = set(emu.read_cstr(accept, max_len=1024))
    for i, b in enumerate(sb):
        if b in ab:
            uc.reg_write(a.UC_ARM_REG_R0, s + i)
            return
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_strspn(emu: MachOEmulator, uc: Uc):
    s, accept = emu.read_regs(2)
    sb = emu.read_cstr(s, max_len=1024 * 1024)
    ab = set(emu.read_cstr(accept, max_len=1024))
    cnt = 0
    for b in sb:
        if b not in ab:
            break
        cnt += 1
    uc.reg_write(a.UC_ARM_REG_R0, cnt)


def _parse_int_prefix(s: str, base: int, signed: bool):
    i = 0
    while i < len(s) and s[i].isspace():
        i += 1
    sign = 1
    if i < len(s) and s[i] in "+-":
        if s[i] == "-":
            sign = -1
        i += 1
    if base == 0:
        if s[i : i + 2].lower() == "0x":
            base = 16
            i += 2
        elif s[i : i + 1] == "0":
            base = 8
        else:
            base = 10
    elif base == 16 and s[i : i + 2].lower() == "0x":
        i += 2
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"[:base]
    start = i
    while i < len(s) and s[i].lower() in digits:
        i += 1
    if i == start:
        return 0, 0
    val = sign * int(s[start:i], base)
    if signed:
        val = max(-0x80000000, min(0x7FFFFFFF, val)) & 0xFFFFFFFF
    else:
        val &= 0xFFFFFFFF
    return val, i


def _stub_strtol(emu: MachOEmulator, uc: Uc):
    s_ptr, endptr, base = emu.read_regs(3)
    raw = emu.read_cstr(s_ptr, max_len=256).decode("latin1")
    val, consumed = _parse_int_prefix(raw, base, signed=True)
    if endptr:
        emu.write_u32(endptr, s_ptr + consumed)
    uc.reg_write(a.UC_ARM_REG_R0, val)


def _stub_strtoul(emu: MachOEmulator, uc: Uc):
    s_ptr, endptr, base = emu.read_regs(3)
    raw = emu.read_cstr(s_ptr, max_len=256).decode("latin1")
    val, consumed = _parse_int_prefix(raw, base, signed=False)
    if endptr:
        emu.write_u32(endptr, s_ptr + consumed)
    uc.reg_write(a.UC_ARM_REG_R0, val)


def _stub_atoi(emu: MachOEmulator, uc: Uc):
    s_ptr = uc.reg_read(a.UC_ARM_REG_R0)
    raw = emu.read_cstr(s_ptr, max_len=128).decode("latin1")
    val, _ = _parse_int_prefix(raw, 10, signed=True)
    uc.reg_write(a.UC_ARM_REG_R0, val)


def _stub_maskrune(emu: MachOEmulator, uc: Uc):
    c, f = emu.read_regs(2)
    if c < 0 or c >= 256:
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    rt = emu.read_u32(emu.default_rune_locale_addr + 0x34 + c * 4)
    uc.reg_write(a.UC_ARM_REG_R0, 1 if (rt & f) else 0)


def _stub_tolower(emu: MachOEmulator, uc: Uc):
    c = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, (c + 32) if 65 <= c <= 90 else c)


def _stub_toupper(emu: MachOEmulator, uc: Uc):
    c = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, (c - 32) if 97 <= c <= 122 else c)


# Compiler runtime integer division intrinsics
def _stub_divsi3(emu: MachOEmulator, uc: Uc):
    r0, r1 = emu.read_regs(2)
    a_s = struct.unpack("<i", struct.pack("<I", r0))[0]
    b_s = struct.unpack("<i", struct.pack("<I", r1))[0]
    if b_s == 0:
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    q = abs(a_s) // abs(b_s)
    if (a_s < 0) ^ (b_s < 0):
        q = -q
    uc.reg_write(a.UC_ARM_REG_R0, q & 0xFFFFFFFF)


def _stub_modsi3(emu: MachOEmulator, uc: Uc):
    r0, r1 = emu.read_regs(2)
    a_s = struct.unpack("<i", struct.pack("<I", r0))[0]
    b_s = struct.unpack("<i", struct.pack("<I", r1))[0]
    if b_s == 0:
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    q = abs(a_s) // abs(b_s)
    if (a_s < 0) ^ (b_s < 0):
        q = -q
    rem = a_s - q * b_s
    uc.reg_write(a.UC_ARM_REG_R0, rem & 0xFFFFFFFF)


def _stub_udivsi3(emu: MachOEmulator, uc: Uc):
    r0, r1 = emu.read_regs(2)
    uc.reg_write(a.UC_ARM_REG_R0, (r0 // r1) if r1 else 0)


def _stub_umodsi3(emu: MachOEmulator, uc: Uc):
    r0, r1 = emu.read_regs(2)
    uc.reg_write(a.UC_ARM_REG_R0, (r0 % r1) if r1 else 0)


# Softfp math stubs (args/returns in R0/R1)
def _read_double_r01(uc: Uc) -> float:
    r0 = uc.reg_read(a.UC_ARM_REG_R0)
    r1 = uc.reg_read(a.UC_ARM_REG_R1)
    return struct.unpack("<d", struct.pack("<II", r0, r1))[0]


def _write_double_r01(uc: Uc, val: float):
    r0, r1 = struct.unpack("<II", struct.pack("<d", val))
    uc.reg_write(a.UC_ARM_REG_R0, r0)
    uc.reg_write(a.UC_ARM_REG_R1, r1)


def _stub_floor(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, float(math.floor(_read_double_r01(uc))))


def _stub_ceil(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, float(math.ceil(_read_double_r01(uc))))


def _stub_sqrt(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, math.sqrt(_read_double_r01(uc)))


def _stub_sin(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, math.sin(_read_double_r01(uc)))


def _stub_cos(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, math.cos(_read_double_r01(uc)))


def _stub_exp(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, math.exp(_read_double_r01(uc)))


def _stub_log(emu: MachOEmulator, uc: Uc):
    _write_double_r01(uc, math.log(_read_double_r01(uc)))


def _stub_pow(emu: MachOEmulator, uc: Uc):
    x = _read_double_r01(uc)
    r2 = uc.reg_read(a.UC_ARM_REG_R2)
    r3 = uc.reg_read(a.UC_ARM_REG_R3)
    y = struct.unpack("<d", struct.pack("<II", r2, r3))[0]
    _write_double_r01(uc, math.pow(x, y))


def _stub_lroundf(emu: MachOEmulator, uc: Uc):
    r0 = uc.reg_read(a.UC_ARM_REG_R0)
    x = struct.unpack("<f", struct.pack("<I", r0))[0]
    res = int(x + 0.5) if x >= 0.0 else int(x - 0.5)
    uc.reg_write(a.UC_ARM_REG_R0, res & 0xFFFFFFFF)


# Printf / formatting stubs
def _stub_sprintf(emu: MachOEmulator, uc: Uc):
    dst, fmt_ptr = emu.read_regs(2)
    fmt = emu.read_cstr(fmt_ptr).decode("utf-8", errors="replace")
    text = format_c_string(emu, fmt, make_reg_va_reader(emu, uc, 2))
    raw = text.encode("utf-8")
    uc.mem_write(dst, raw + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, len(raw))


def _stub_vsprintf(emu: MachOEmulator, uc: Uc):
    dst, fmt_ptr, va = emu.read_regs(3)
    fmt = emu.read_cstr(fmt_ptr).decode("utf-8", errors="replace")
    text = format_c_string(emu, fmt, make_mem_va_reader(emu, va))
    raw = text.encode("utf-8")
    uc.mem_write(dst, raw + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, len(raw))


def _stub_vsnprintf(emu: MachOEmulator, uc: Uc):
    dst, size, fmt_ptr, va = emu.read_regs(4)
    fmt = emu.read_cstr(fmt_ptr).decode("utf-8", errors="replace")
    text = format_c_string(emu, fmt, make_mem_va_reader(emu, va))
    raw = text.encode("utf-8")
    if size > 0:
        uc.mem_write(dst, raw[: size - 1] + b"\x00")
    uc.reg_write(a.UC_ARM_REG_R0, len(raw))


def _stub_fprintf(emu: MachOEmulator, uc: Uc):
    stream, fmt_ptr = emu.read_regs(2)
    fmt = emu.read_cstr(fmt_ptr).decode("utf-8", errors="replace")
    text = format_c_string(emu, fmt, make_reg_va_reader(emu, uc, 2))
    if emu.voiced_log_mask and stream in (emu.stderr_file, emu.stdout_file):
        print(f"  [VOICED] {text}", end="" if text.endswith("\n") else "\n")
    uc.reg_write(a.UC_ARM_REG_R0, len(text.encode("utf-8")))


def _stub_printf(emu: MachOEmulator, uc: Uc):
    fmt_ptr = uc.reg_read(a.UC_ARM_REG_R0)
    fmt = emu.read_cstr(fmt_ptr).decode("utf-8", errors="replace")
    text = format_c_string(emu, fmt, make_reg_va_reader(emu, uc, 1))
    if emu.voiced_log_mask:
        print(f"  [VOICED] {text}", end="" if text.endswith("\n") else "\n")
    uc.reg_write(a.UC_ARM_REG_R0, len(text.encode("utf-8")))


def _stub_putchar(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, uc.reg_read(a.UC_ARM_REG_R0) & 0xFF)


def _stub_fputc(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, uc.reg_read(a.UC_ARM_REG_R0) & 0xFF)


# POSIX / stdio / VFS file stubs
def _write_stat32(emu: MachOEmulator, buf_ptr: int, is_dir: bool, size: int):
    emu.uc.mem_write(buf_ptr, b"\x00" * 108)
    mode = 0o040755 if is_dir else 0o100644
    emu.uc.mem_write(buf_ptr + 8, struct.pack("<H", mode))
    emu.uc.mem_write(buf_ptr + 0x3C, struct.pack("<q", size))


def _stub_stat(emu: MachOEmulator, uc: Uc):
    path_ptr, buf_ptr = emu.read_regs(2)
    gpath = emu.read_cstr(path_ptr).decode("utf-8", errors="replace")
    hpath = emu.resolve_vfs_path(gpath)
    if hpath is None or not os.path.exists(hpath):
        emu.write_u32(emu.errno_addr, 2)
        uc.reg_write(a.UC_ARM_REG_R0, 0xFFFFFFFF)
        return
    is_dir = os.path.isdir(hpath)
    sz = 0 if is_dir else os.path.getsize(hpath)
    _write_stat32(emu, buf_ptr, is_dir, sz)
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_open(emu: MachOEmulator, uc: Uc):
    path_ptr, flags = emu.read_regs(2)
    gpath = emu.read_cstr(path_ptr).decode("utf-8", errors="replace")
    hpath = emu.resolve_vfs_path(gpath)
    if hpath is None or not os.path.isfile(hpath) or (flags & 3) != 0:
        emu.write_u32(emu.errno_addr, 2)
        uc.reg_write(a.UC_ARM_REG_R0, 0xFFFFFFFF)
        return
    fd = emu._next_fd
    emu._next_fd += 1
    emu.fds[fd] = open(hpath, "rb")
    emu.fd_paths[fd] = hpath
    uc.reg_write(a.UC_ARM_REG_R0, fd)


def _stub_close(emu: MachOEmulator, uc: Uc):
    fd = uc.reg_read(a.UC_ARM_REG_R0)
    fobj = emu.fds.pop(fd, None)
    emu.fd_paths.pop(fd, None)
    if fobj is not None:
        fobj.close()
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_fopen(emu: MachOEmulator, uc: Uc):
    path_ptr, mode_ptr = emu.read_regs(2)
    gpath = emu.read_cstr(path_ptr).decode("utf-8", errors="replace")
    mode = emu.read_cstr(mode_ptr).decode("utf-8", errors="replace")
    hpath = emu.resolve_vfs_path(gpath)
    if hpath is None or not os.path.isfile(hpath) or "w" in mode or "a" in mode or "+" in mode:
        emu.write_u32(emu.errno_addr, 2)
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    fd = emu._next_fd
    emu._next_fd += 1
    emu.fds[fd] = open(hpath, "rb")
    emu.fd_paths[fd] = hpath
    fptr = emu.heap_alloc(16)
    emu.write_u32(fptr, fd)
    emu.file_ptrs[fptr] = fd
    uc.reg_write(a.UC_ARM_REG_R0, fptr)


def _stub_fclose(emu: MachOEmulator, uc: Uc):
    fptr = uc.reg_read(a.UC_ARM_REG_R0)
    fd = emu.file_ptrs.pop(fptr, None)
    if fd is not None:
        fobj = emu.fds.pop(fd, None)
        emu.fd_paths.pop(fd, None)
        if fobj is not None:
            fobj.close()
    emu.heap_free(fptr)
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_fread(emu: MachOEmulator, uc: Uc):
    ptr, size, nmemb, fptr = emu.read_regs(4)
    fd = emu.file_ptrs.get(fptr)
    if fd is None or size == 0 or nmemb == 0:
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    data = emu.fds[fd].read(size * nmemb)
    if data:
        uc.mem_write(ptr, data)
    uc.reg_write(a.UC_ARM_REG_R0, len(data) // size)


def _stub_fwrite(emu: MachOEmulator, uc: Uc):
    ptr, size, nmemb, fptr = emu.read_regs(4)
    if fptr in (emu.stderr_file, emu.stdout_file):
        if emu.voiced_log_mask and size * nmemb > 0:
            raw = bytes(uc.mem_read(ptr, size * nmemb)).decode("utf-8", errors="replace")
            print(f"  [VOICED] {raw}", end="" if raw.endswith("\n") else "\n")
        uc.reg_write(a.UC_ARM_REG_R0, nmemb)
        return
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_fseek(emu: MachOEmulator, uc: Uc):
    fptr, off_u, whence = emu.read_regs(3)
    fd = emu.file_ptrs.get(fptr)
    if fd is None:
        uc.reg_write(a.UC_ARM_REG_R0, 0xFFFFFFFF)
        return
    off_s = struct.unpack("<i", struct.pack("<I", off_u))[0]
    emu.fds[fd].seek(off_s, whence)
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_ftell(emu: MachOEmulator, uc: Uc):
    fptr = uc.reg_read(a.UC_ARM_REG_R0)
    fd = emu.file_ptrs.get(fptr)
    uc.reg_write(a.UC_ARM_REG_R0, emu.fds[fd].tell() if fd is not None else 0xFFFFFFFF)


def _stub_ferror(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_fileno(emu: MachOEmulator, uc: Uc):
    fptr = uc.reg_read(a.UC_ARM_REG_R0)
    fd = emu.file_ptrs.get(fptr, -1)
    uc.reg_write(a.UC_ARM_REG_R0, fd & 0xFFFFFFFF)


def _stub_fstat(emu: MachOEmulator, uc: Uc):
    fd, buf_ptr = emu.read_regs(2)
    hpath = emu.fd_paths.get(fd)
    if hpath is None or not os.path.exists(hpath):
        emu.write_u32(emu.errno_addr, 9)
        uc.reg_write(a.UC_ARM_REG_R0, 0xFFFFFFFF)
        return
    _write_stat32(emu, buf_ptr, False, os.path.getsize(hpath))
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_mmap(emu: MachOEmulator, uc: Uc):
    _addr, length, _prot, _flags = emu.read_regs(4)
    fd = emu.stack_arg(0)
    off_lo = emu.stack_arg(1)
    off_hi = emu.stack_arg(2)
    offset = off_lo | (off_hi << 32)
    fobj = emu.fds.get(fd)
    if fobj is None:
        uc.reg_write(a.UC_ARM_REG_R0, 0xFFFFFFFF)
        return
    cur = fobj.tell()
    fobj.seek(offset, os.SEEK_SET)
    data = fobj.read(length)
    fobj.seek(cur, os.SEEK_SET)
    mem = emu.heap_alloc(max(length, 1))
    if len(data) < length:
        data = data + b"\x00" * (length - len(data))
    if data:
        uc.mem_write(mem, data)
    uc.reg_write(a.UC_ARM_REG_R0, mem)


def _stub_munmap(emu: MachOEmulator, uc: Uc):
    addr = uc.reg_read(a.UC_ARM_REG_R0)
    emu.heap_free(addr)
    uc.reg_write(a.UC_ARM_REG_R0, 0)


# Error / pthread / time / sys stubs
def _stub_error(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, emu.errno_addr)


def _stub_strerror(emu: MachOEmulator, uc: Uc):
    err = uc.reg_read(a.UC_ARM_REG_R0)
    msg = os.strerror(err) if 0 <= err < 200 else f"error {err}"
    ptr = emu.heap_alloc(len(msg) + 1)
    emu.write_cstr(ptr, msg)
    uc.reg_write(a.UC_ARM_REG_R0, ptr)


def _stub_return_zero(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_pthread_key_create(emu: MachOEmulator, uc: Uc):
    key_ptr = uc.reg_read(a.UC_ARM_REG_R0)
    k = emu._next_tls_key
    emu._next_tls_key += 1
    emu.write_u32(key_ptr, k)
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_pthread_getspecific(emu: MachOEmulator, uc: Uc):
    k = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, emu.tls.get(k, 0))


def _stub_pthread_setspecific(emu: MachOEmulator, uc: Uc):
    k, val = emu.read_regs(2)
    emu.tls[k] = val
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_ftime(emu: MachOEmulator, uc: Uc):
    tp = uc.reg_read(a.UC_ARM_REG_R0)
    if tp:
        uc.mem_write(tp, struct.pack("<IHhh", 1700000000, 0, 0, 0))
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_times(emu: MachOEmulator, uc: Uc):
    tp = uc.reg_read(a.UC_ARM_REG_R0)
    if tp:
        uc.mem_write(tp, struct.pack("<4I", 0, 0, 0, 0))
    uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_time(emu: MachOEmulator, uc: Uc):
    tloc = uc.reg_read(a.UC_ARM_REG_R0)
    t = 1700000000
    if tloc:
        emu.write_u32(tloc, t)
    uc.reg_write(a.UC_ARM_REG_R0, t)


def _stub_sysconf(emu: MachOEmulator, uc: Uc):
    name = uc.reg_read(a.UC_ARM_REG_R0)
    if name == 29:  # _SC_PAGESIZE on Darwin
        uc.reg_write(a.UC_ARM_REG_R0, 4096)
    elif name == 3:  # _SC_CLK_TCK on Darwin
        uc.reg_write(a.UC_ARM_REG_R0, 100)
    else:
        uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_assert_rtn(emu: MachOEmulator, uc: Uc):
    fn, file_p, line, msg_p = emu.read_regs(4)
    fn_s = emu.read_cstr(fn).decode("utf-8", errors="replace")
    file_s = emu.read_cstr(file_p).decode("utf-8", errors="replace")
    msg_s = emu.read_cstr(msg_p).decode("utf-8", errors="replace")
    emu.abort_reason = f"Assertion failed: ({msg_s}), function {fn_s}, file {file_s}, line {line}"
    uc.emu_stop()


def _stub_abort(emu: MachOEmulator, uc: Uc):
    lr = uc.reg_read(a.UC_ARM_REG_LR)
    emu.abort_reason = f"abort() called from LR=0x{lr:08x}"
    uc.emu_stop()


def _stub_exit(emu: MachOEmulator, uc: Uc):
    code = uc.reg_read(a.UC_ARM_REG_R0)
    emu.abort_reason = f"exit({code}) called"
    uc.emu_stop()


# CoreFoundation & VoiceServices stubs for VSVocalizer.c
def _stub_cf_retain(emu: MachOEmulator, uc: Uc):
    ptr = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, emu.cf_retain(ptr))


def _stub_cf_release(emu: MachOEmulator, uc: Uc):
    ptr = uc.reg_read(a.UC_ARM_REG_R0)
    emu.cf_release(ptr)


def _stub_cf_string_create_with_cstr(emu: MachOEmulator, uc: Uc):
    _alloc, cstr_ptr, _enc = emu.read_regs(3)
    s = emu.read_cstr(cstr_ptr).decode("utf-8", errors="replace")
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_string(s))


def _stub_cf_string_create_mutable_copy(emu: MachOEmulator, uc: Uc):
    _alloc, _max_len, src = emu.read_regs(3)
    s = emu.read_cf_string(src)
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_string(s, mutable=True))


def _stub_cf_string_append(emu: MachOEmulator, uc: Uc):
    dst, src = emu.read_regs(2)
    obj = emu.cf_objects[dst]
    obj["text"] += emu.read_cf_string(src)


def _stub_cf_string_compare(emu: MachOEmulator, uc: Uc):
    s1, s2, _opts = emu.read_regs(3)
    a_s = emu.read_cf_string(s1)
    b_s = emu.read_cf_string(s2)
    res = -1 if a_s < b_s else (1 if a_s > b_s else 0)
    uc.reg_write(a.UC_ARM_REG_R0, res & 0xFFFFFFFF)


def _stub_cf_string_get_length(emu: MachOEmulator, uc: Uc):
    ptr = uc.reg_read(a.UC_ARM_REG_R0)
    s = emu.read_cf_string(ptr)
    # UTF-16 code unit length
    uc.reg_write(a.UC_ARM_REG_R0, len(s.encode("utf-16-le")) // 2)


def _stub_cf_string_get_max_size_for_enc(emu: MachOEmulator, uc: Uc):
    length, enc = emu.read_regs(2)
    if enc == 0x100:  # kCFStringEncodingUTF16
        uc.reg_write(a.UC_ARM_REG_R0, length * 2 + 4)
    else:
        uc.reg_write(a.UC_ARM_REG_R0, length * 4 + 4)


def _stub_cf_string_get_bytes(emu: MachOEmulator, uc: Uc):
    cfstr, range_loc, range_len, enc = emu.read_regs(4)
    loss_byte = emu.stack_arg(0)
    is_ext = emu.stack_arg(1)
    buf_ptr = emu.stack_arg(2)
    max_buf = emu.stack_arg(3)
    used_ptr = emu.stack_arg(4)

    s = emu.read_cf_string(cfstr)
    u16 = s.encode("utf-16-le")
    sub = u16[range_loc * 2 : (range_loc + range_len) * 2].decode("utf-16-le", errors="replace")
    if enc == 0x100:
        encoded = sub.encode("utf-16-le")
    else:
        encoded = sub.encode("utf-8")
    n = min(len(encoded), max_buf)
    if buf_ptr and n > 0:
        uc.mem_write(buf_ptr, encoded[:n])
    if used_ptr:
        emu.write_u32(used_ptr, n)
    uc.reg_write(a.UC_ARM_REG_R0, len(sub.encode("utf-16-le")) // 2)


def _stub_cf_string_get_fs_rep(emu: MachOEmulator, uc: Uc):
    cfstr, buf_ptr, max_buf = emu.read_regs(3)
    raw = emu.read_cf_string(cfstr).encode("utf-8")
    if len(raw) + 1 <= max_buf:
        uc.mem_write(buf_ptr, raw + b"\x00")
        uc.reg_write(a.UC_ARM_REG_R0, 1)
    else:
        uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_cf_string_get_max_fs_rep(emu: MachOEmulator, uc: Uc):
    cfstr = uc.reg_read(a.UC_ARM_REG_R0)
    raw = emu.read_cf_string(cfstr).encode("utf-8")
    uc.reg_write(a.UC_ARM_REG_R0, len(raw) + 4)


def _stub_cf_url_create_with_fs_path(emu: MachOEmulator, uc: Uc):
    _alloc, path_cf, _style, is_dir = emu.read_regs(4)
    path = emu.read_cf_string(path_cf)
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_url(path, bool(is_dir)))


def _stub_cf_url_create_from_fs_rep(emu: MachOEmulator, uc: Uc):
    _alloc, buf_ptr, buf_len, is_dir = emu.read_regs(4)
    raw = bytes(uc.mem_read(buf_ptr, buf_len)) if (buf_ptr and buf_len > 0) else b""
    path = raw.rstrip(b"\x00").decode("utf-8", errors="replace")
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_url(path, bool(is_dir)))


def _stub_cf_url_copy_append_path_comp(emu: MachOEmulator, uc: Uc):
    _alloc, url_ptr, comp_cf, is_dir = emu.read_regs(4)
    base_path = emu.cf_objects[url_ptr]["path"]
    comp = emu.read_cf_string(comp_cf)
    joined = base_path.rstrip("/") + "/" + comp.lstrip("/")
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_url(joined, bool(is_dir)))


def _stub_cf_url_get_fs_rep(emu: MachOEmulator, uc: Uc):
    url_ptr, _resolve_base, buf_ptr, max_buf = emu.read_regs(4)
    raw = emu.cf_objects[url_ptr]["path"].encode("utf-8")
    if len(raw) + 1 <= max_buf:
        uc.mem_write(buf_ptr, raw + b"\x00")
        uc.reg_write(a.UC_ARM_REG_R0, 1)
    else:
        uc.reg_write(a.UC_ARM_REG_R0, 0)


def _stub_cf_url_copy_fs_path(emu: MachOEmulator, uc: Uc):
    url_ptr, _style = emu.read_regs(2)
    path = emu.cf_objects[url_ptr]["path"]
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_string(path))


def _stub_cf_url_create_data_props(emu: MachOEmulator, uc: Uc):
    _alloc, url_ptr, data_out, props_out = emu.read_regs(4)
    gpath = emu.cf_objects[url_ptr]["path"]
    hpath = emu.resolve_vfs_path(gpath)
    if hpath is None or not os.path.isfile(hpath):
        if data_out:
            emu.write_u32(data_out, 0)
        uc.reg_write(a.UC_ARM_REG_R0, 0)
        return
    with open(hpath, "rb") as f:
        raw = f.read()
    if data_out:
        emu.write_u32(data_out, emu.make_cf_data(raw))
    if props_out:
        emu.write_u32(props_out, 0)
    uc.reg_write(a.UC_ARM_REG_R0, 1)


def _stub_cf_data_create(emu: MachOEmulator, uc: Uc):
    _alloc, bytes_ptr, length = emu.read_regs(3)
    raw = bytes(uc.mem_read(bytes_ptr, length)) if (bytes_ptr and length > 0) else b""
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_data(raw))


def _stub_cf_data_get_length(emu: MachOEmulator, uc: Uc):
    data_ptr = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, len(emu.cf_objects[data_ptr]["bytes"]))


def _stub_cf_data_get_byte_ptr(emu: MachOEmulator, uc: Uc):
    data_ptr = uc.reg_read(a.UC_ARM_REG_R0)
    uc.reg_write(a.UC_ARM_REG_R0, emu.cf_objects[data_ptr]["ptr"])


def _stub_cf_array_create_mutable(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_array())


def _stub_cf_array_append(emu: MachOEmulator, uc: Uc):
    arr_ptr, val = emu.read_regs(2)
    emu.cf_objects[arr_ptr]["items"].append(val)


def _stub_cf_array_insert(emu: MachOEmulator, uc: Uc):
    arr_ptr, idx, val = emu.read_regs(3)
    emu.cf_objects[arr_ptr]["items"].insert(idx, val)


def _stub_cf_dict_create_mutable(emu: MachOEmulator, uc: Uc):
    _alloc, _cap, key_cb, _val_cb = emu.read_regs(4)
    # 0x190c10 in voiced uses C-string keys via custom keyCallBacks
    cstr_keys = key_cb not in (0, emu.k_cf_dict_key_cb)
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_dict(cstr_keys=cstr_keys))


def _dict_key(emu: MachOEmulator, d_obj: dict, key: int):
    if d_obj["cstr_keys"]:
        return emu.read_cstr(key)
    return key


def _stub_cf_dict_get_value(emu: MachOEmulator, uc: Uc):
    d_ptr, key = emu.read_regs(2)
    obj = emu.cf_objects[d_ptr]
    k = _dict_key(emu, obj, key)
    uc.reg_write(a.UC_ARM_REG_R0, obj["items"].get(k, 0))


def _stub_cf_dict_set_value(emu: MachOEmulator, uc: Uc):
    d_ptr, key, val = emu.read_regs(3)
    obj = emu.cf_objects[d_ptr]
    k = _dict_key(emu, obj, key)
    obj["items"][k] = val


def _stub_cf_dict_remove_value(emu: MachOEmulator, uc: Uc):
    d_ptr, key = emu.read_regs(2)
    obj = emu.cf_objects[d_ptr]
    k = _dict_key(emu, obj, key)
    obj["items"].pop(k, None)


def _stub_vs_file_exists_at_url(emu: MachOEmulator, uc: Uc):
    url_ptr = uc.reg_read(a.UC_ARM_REG_R0)
    gpath = emu.cf_objects[url_ptr]["path"]
    hpath = emu.resolve_vfs_path(gpath)
    uc.reg_write(a.UC_ARM_REG_R0, 1 if (hpath and os.path.isfile(hpath)) else 0)


def _stub_vs_prefs_default_lang(emu: MachOEmulator, uc: Uc):
    uc.reg_write(a.UC_ARM_REG_R0, emu.make_cf_string("en-US"))


STUB_HANDLERS: dict[str, Callable[[MachOEmulator, Uc], None]] = {
    "_malloc": _stub_malloc,
    "_calloc": _stub_calloc,
    "_realloc": _stub_realloc,
    "_free": _stub_free,
    "_malloc_size": _stub_malloc_size,
    "_memcpy": _stub_memcpy,
    "_memmove": _stub_memcpy,
    "_memset": _stub_memset,
    "_memcmp": _stub_memcmp,
    "_memchr": _stub_memchr,
    "_strlen": _stub_strlen,
    "_strcpy": _stub_strcpy,
    "_strlcpy": _stub_strlcpy,
    "_strncpy": _stub_strncpy,
    "_strcat": _stub_strcat,
    "_strncat": _stub_strncat,
    "_strcmp": _stub_strcmp,
    "_strncmp": _stub_strncmp,
    "_strchr": _stub_strchr,
    "_strrchr": _stub_strrchr,
    "_strstr": _stub_strstr,
    "_strpbrk": _stub_strpbrk,
    "_strspn": _stub_strspn,
    "_strtol": _stub_strtol,
    "_strtoul": _stub_strtoul,
    "_atoi": _stub_atoi,
    "___maskrune": _stub_maskrune,
    "___tolower": _stub_tolower,
    "___toupper": _stub_toupper,
    "___divsi3": _stub_divsi3,
    "___modsi3": _stub_modsi3,
    "___udivsi3": _stub_udivsi3,
    "___umodsi3": _stub_umodsi3,
    "_floor": _stub_floor,
    "_ceil": _stub_ceil,
    "_sqrt": _stub_sqrt,
    "_sin": _stub_sin,
    "_cos": _stub_cos,
    "_exp": _stub_exp,
    "_log": _stub_log,
    "_pow": _stub_pow,
    "_lroundf": _stub_lroundf,
    "_sprintf": _stub_sprintf,
    "_vsprintf": _stub_vsprintf,
    "_vsnprintf": _stub_vsnprintf,
    "_fprintf": _stub_fprintf,
    "_printf": _stub_printf,
    "_putchar": _stub_putchar,
    "_fputc": _stub_fputc,
    "_stat": _stub_stat,
    "_open": _stub_open,
    "_close": _stub_close,
    "_fopen": _stub_fopen,
    "_fclose": _stub_fclose,
    "_fread": _stub_fread,
    "_fwrite": _stub_fwrite,
    "_fseek": _stub_fseek,
    "_ftell": _stub_ftell,
    "_ferror": _stub_ferror,
    "_fileno": _stub_fileno,
    "_fstat": _stub_fstat,
    "_mmap": _stub_mmap,
    "_munmap": _stub_munmap,
    "___error": _stub_error,
    "_strerror": _stub_strerror,
    "_pthread_mutex_init": _stub_return_zero,
    "_pthread_mutex_destroy": _stub_return_zero,
    "_pthread_mutex_lock": _stub_return_zero,
    "_pthread_mutex_unlock": _stub_return_zero,
    "_pthread_key_create": _stub_pthread_key_create,
    "_pthread_getspecific": _stub_pthread_getspecific,
    "_pthread_setspecific": _stub_pthread_setspecific,
    "_ftime": _stub_ftime,
    "_times": _stub_times,
    "_time": _stub_time,
    "_sysconf": _stub_sysconf,
    "___assert_rtn": _stub_assert_rtn,
    "_abort": _stub_abort,
    "_exit": _stub_exit,
    "_CFRetain": _stub_cf_retain,
    "_CFRelease": _stub_cf_release,
    "_CFStringCreateWithCString": _stub_cf_string_create_with_cstr,
    "_CFStringCreateMutableCopy": _stub_cf_string_create_mutable_copy,
    "_CFStringAppend": _stub_cf_string_append,
    "_CFStringCompare": _stub_cf_string_compare,
    "_CFStringGetLength": _stub_cf_string_get_length,
    "_CFStringGetMaximumSizeForEncoding": _stub_cf_string_get_max_size_for_enc,
    "_CFStringGetBytes": _stub_cf_string_get_bytes,
    "_CFStringGetFileSystemRepresentation": _stub_cf_string_get_fs_rep,
    "_CFStringGetMaximumSizeOfFileSystemRepresentation": _stub_cf_string_get_max_fs_rep,
    "_CFURLCreateWithFileSystemPath": _stub_cf_url_create_with_fs_path,
    "_CFURLCreateFromFileSystemRepresentation": _stub_cf_url_create_from_fs_rep,
    "_CFURLCreateCopyAppendingPathComponent": _stub_cf_url_copy_append_path_comp,
    "_CFURLGetFileSystemRepresentation": _stub_cf_url_get_fs_rep,
    "_CFURLCopyFileSystemPath": _stub_cf_url_copy_fs_path,
    "_CFURLCreateDataAndPropertiesFromResource": _stub_cf_url_create_data_props,
    "_CFDataCreate": _stub_cf_data_create,
    "_CFDataGetLength": _stub_cf_data_get_length,
    "_CFDataGetBytePtr": _stub_cf_data_get_byte_ptr,
    "_CFArrayCreateMutable": _stub_cf_array_create_mutable,
    "_CFArrayAppendValue": _stub_cf_array_append,
    "_CFArrayInsertValueAtIndex": _stub_cf_array_insert,
    "_CFDictionaryCreateMutable": _stub_cf_dict_create_mutable,
    "_CFDictionaryGetValue": _stub_cf_dict_get_value,
    "_CFDictionarySetValue": _stub_cf_dict_set_value,
    "_CFDictionaryRemoveValue": _stub_cf_dict_remove_value,
    "_VSFileExistsAtURL": _stub_vs_file_exists_at_url,
    "_VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences": _stub_vs_prefs_default_lang,
}
