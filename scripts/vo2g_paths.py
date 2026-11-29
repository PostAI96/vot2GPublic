# SPDX-License-Identifier: GPL-3.0-or-later
"""Default locations for the VOT2G Python scripts, found on this machine rather than hard-coded
(the Python twin of scripts/tool_paths.sh). Environment variables win: VO2G_ROOT, LLVM_OBJDUMP, LDID."""

import os
import platform
import shutil
import subprocess

SCRIPTS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(SCRIPTS))


def _first(cands, fallback):
    for c in cands:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return fallback


def _xcrun(tool):
    try:
        return subprocess.run(["xcrun", "--find", tool], capture_output=True, text=True, timeout=20).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def llvm_objdump():
    if os.environ.get("LLVM_OBJDUMP"):
        return os.environ["LLVM_OBJDUMP"]
    return _first(["/opt/homebrew/opt/llvm/bin/llvm-objdump", "/usr/local/opt/llvm/bin/llvm-objdump",
                   "/home/linuxbrew/.linuxbrew/opt/llvm/bin/llvm-objdump", _xcrun("llvm-objdump"),
                   shutil.which("llvm-objdump")], "llvm-objdump")


def ldid():
    if os.environ.get("LDID"):
        return os.environ["LDID"]
    arch = platform.machine().replace("aarch64", "arm64")
    cands = []
    for base in (ROOT, os.path.join(ROOT, "Legacy-iOS-Kit")):
        cands += [os.path.join(base, "bin", "macos", "ldid"), os.path.join(base, "bin", "linux", arch, "ldid")]
    return _first(cands + [shutil.which("ldid")], "ldid")
