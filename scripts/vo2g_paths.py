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
    import glob
    versioned = sorted(glob.glob("/usr/bin/llvm-objdump-*"), key=lambda p: [int(x) for x in p.rsplit("-", 1)[1].split(".") if x.isdigit()])
    return _first(["/opt/homebrew/opt/llvm/bin/llvm-objdump", "/usr/local/opt/llvm/bin/llvm-objdump",
                   "/home/linuxbrew/.linuxbrew/opt/llvm/bin/llvm-objdump", _xcrun("llvm-objdump"),
                   shutil.which("llvm-objdump")] + versioned[-1:], "llvm-objdump")


def lik_dirs():
    """The Legacy iOS Kit folders to look in, in order, as tool_paths.sh's _vot2g_lik_dirs: VOT2G_LIK_DIR,
    ROOT/Legacy-iOS-Kit, and when ROOT is a git worktree of a clone (setup.sh's worktrees/<branch>:
    worktrees/421 in the public clone, worktrees/publish/421 in the private one), the clone's top folder
    (git's common dir, else the folder above worktrees/)."""
    dirs = [os.environ["VOT2G_LIK_DIR"]] if os.environ.get("VOT2G_LIK_DIR") else []
    dirs.append(os.path.join(ROOT, "Legacy-iOS-Kit"))
    try:
        common = subprocess.run(["git", "-C", ROOT, "rev-parse", "--git-common-dir"], capture_output=True,
                                text=True, timeout=20)
        if common.returncode == 0 and common.stdout.strip():
            top = os.path.realpath(os.path.join(ROOT, common.stdout.strip(), ".."))
            if top != os.path.realpath(ROOT):
                dirs.append(os.path.join(top, "Legacy-iOS-Kit"))
    except (OSError, subprocess.SubprocessError):
        pass
    if "/worktrees/" in ROOT:
        dirs.append(os.path.join(ROOT.split("/worktrees/", 1)[0], "Legacy-iOS-Kit"))
    return dirs


def ldid():
    if os.environ.get("LDID"):
        return os.environ["LDID"]
    arch = platform.machine().replace("aarch64", "arm64")
    plat = ["macos"] if platform.system() == "Darwin" else ["linux", arch]   # this platform's binaries only
    cands = [os.path.join(base, "bin", *plat, "ldid") for base in [ROOT] + lik_dirs()]
    return _first(cands + [shutil.which("ldid")], "ldid")
