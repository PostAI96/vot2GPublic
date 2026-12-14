#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The target's own SpringBoard device plist, with "accessibility" added to its capabilities.

Settings > General shows the Accessibility row only when the device has the "accessibility"
capability (Preferences.app's General.plist: the ACCESSIBILITY row has requiredCapabilities
["accessibility"]). SpringBoard reads the capabilities from its own device plist
(SpringBoard.app/<model>AP.plist). The ARMv7 4.2.1 devices have it (the 3GS's N88AP.plist); the
ARMv6 ones do not: the iPhone 3G's N82AP.plist and the iPod touch 2G's N72AP.plist are standalone
(no "include") and lack the key. The 3.1.3 payload solves the same thing for the M68AP/N45AP plists
(scripts/vot2g/payload.py, patched_m68ap).

This is the one file the 4.2.1 install tree replaces: build_421.py stages the target's own plist
with capabilities["accessibility"] = True, written back in the original's format (binary stays
binary), with the original's mode and nothing else changed, and records it in the manifest as
"PATCHED-TARGET <sha1> <rel>". Every other file the target already has is left alone
("KEPT-TARGET"). verify_421.py checks both (check_device_plist, check_nothing_else_replaced).
Standard library only, so the test (test_device_plist.py) runs without the translator's venv.
"""
import hashlib
import os
import plistlib
import stat

SB_APP = "System/Library/CoreServices/SpringBoard.app"
TAG = "PATCHED-TARGET"
DEFAULT_CAPS = ("accessibility",)
VOICE_CONTROL_CAP = "voice-control"


def rel_for(target_cfg):
    """Path of the target's device plist inside the root filesystem (targets.json springboard_plist)."""
    name = target_cfg.get("springboard_plist")
    if not name:
        raise SystemExit("targets.json: no springboard_plist for %s" % target_cfg.get("name", "this target"))
    return "%s/%s" % (SB_APP, name)


def _sha1(path):
    with open(path, "rb") as f:
        return hashlib.sha1(f.read()).hexdigest()


def _load(path):
    """(plist object, plistlib format) of a binary or XML plist."""
    with open(path, "rb") as f:
        raw = f.read()
    fmt = plistlib.FMT_BINARY if raw.startswith(b"bplist00") else plistlib.FMT_XML
    return plistlib.loads(raw), fmt


def _caps(pl, path):
    caps = pl.get("capabilities") if isinstance(pl, dict) else None
    if not isinstance(caps, dict):
        raise SystemExit("%s has no capabilities dictionary; not a SpringBoard device plist" % path)
    return caps


def patched(path, caps=DEFAULT_CAPS):
    """The plist at path with capabilities[c] = True for each c in caps, in the original's format."""
    if not os.path.isfile(path):
        raise SystemExit("the target's SpringBoard device plist is missing: %s" % path)
    pl, fmt = _load(path)
    for c in caps:
        _caps(pl, path)[c] = True
    # sort_keys=False keeps the original's key order; each new key is appended to capabilities.
    return plistlib.dumps(pl, fmt=fmt, sort_keys=False)


def stage(target_cfg, trg, dst, caps=DEFAULT_CAPS):
    """Write the patched plist into the install tree dst (from the target rootfs trg), with the
    original's mode. Returns its manifest line."""
    rel = rel_for(target_cfg)
    src = os.path.join(trg, rel)
    data = patched(src, caps)
    d = os.path.join(dst, rel)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    with open(d, "wb") as f:
        f.write(data)
    os.chmod(d, stat.S_IMODE(os.stat(src).st_mode))
    return "%s %s %s" % (TAG, _sha1(d), rel)


def _same(a, b):
    """Equal including types (plistlib gives True == 1, which must not pass for a plist)."""
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(_same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(_same(x, y) for x, y in zip(a, b))
    return a == b


def check_device_plist(target_cfg, tree, trg, manifest_lines, caps=DEFAULT_CAPS):
    """(ok, report lines): the staged device plist has capabilities[c] true for each c in caps, every
    other key equal to the target's original (so a capability not in caps, such as voice-control
    without the option, must be exactly as in the original, i.e. absent), the original's format and
    mode, and its manifest line."""
    rel = rel_for(target_cfg)
    staged, orig = os.path.join(tree, rel), os.path.join(trg, rel)
    out = []
    if not os.path.isfile(orig):
        return False, ["  FAIL device plist: the target's own %s is missing" % orig]
    if not os.path.isfile(staged):
        return False, ["  FAIL device plist: %s is not staged, so Settings > General has no Accessibility row" % rel]
    o, ofmt = _load(orig)
    s, sfmt = _load(staged)
    ocaps, scaps = _caps(o, orig), _caps(s, staged)
    acc = scaps.get("accessibility")
    ok_acc = all(scaps.get(c) is True for c in caps)
    rest_s = {k: v for k, v in s.items() if k != "capabilities"}
    rest_o = {k: v for k, v in o.items() if k != "capabilities"}
    caps_s = {k: v for k, v in scaps.items() if k not in caps}
    caps_o = {k: v for k, v in ocaps.items() if k not in caps}
    ok_rest = _same(rest_s, rest_o) and _same(caps_s, caps_o)
    ok_fmt = sfmt == ofmt
    mo, ms = stat.S_IMODE(os.stat(orig).st_mode), stat.S_IMODE(os.stat(staged).st_mode)
    ok_mode = mo == ms
    want = "%s %s %s" % (TAG, _sha1(staged), rel)
    ok_man = want in manifest_lines
    ok = ok_acc and ok_rest and ok_fmt and ok_mode and ok_man
    fmt_name = {plistlib.FMT_BINARY: "binary", plistlib.FMT_XML: "XML"}
    out.append("  %s device plist %s: capabilities.accessibility = %r (original: %s); every other key as in "
               "the target's own: %s; format %s (original %s); mode %04o (original %04o); manifest line: %s"
               % ("OK  " if ok else "FAIL", rel, acc,
                  repr(ocaps["accessibility"]) if "accessibility" in ocaps else "absent",
                  "yes" if ok_rest else "NO", fmt_name[sfmt], fmt_name[ofmt], ms, mo, "yes" if ok_man else "NO"))
    for c in caps:
        if c != "accessibility":
            out.append("    capabilities.%s = %r (original: %s)" % (c, scaps.get(c),
                       repr(ocaps[c]) if c in ocaps else "absent"))
    return ok, out


def check_nothing_else_replaced(target_cfg, tree, trg, manifest_lines):
    """(ok, report lines): the install tree replaces no file the target already has, except the
    device plist, which is the only PATCHED-TARGET line in the manifest."""
    rel_dp = rel_for(target_cfg)
    replaced = []
    for dp, _, fns in os.walk(tree):
        for fn in fns:
            rel = os.path.relpath(os.path.join(dp, fn), tree).replace(os.sep, "/")
            if rel != rel_dp and os.path.lexists(os.path.join(trg, rel)):
                replaced.append(rel)
    patched_lines = [m for m in manifest_lines if m.startswith(TAG + " ")]
    ok_man = len(patched_lines) == 1 and patched_lines[0].endswith(" " + rel_dp)
    ok = not replaced and ok_man
    line = ("  %s files the target already has: none replaced except %s, which must be the manifest's only "
            "PATCHED-TARGET line (found %d such lines%s)"
            % ("OK  " if ok else "FAIL", rel_dp, len(patched_lines), "" if ok_man else ", expected exactly that one"))
    if replaced:
        line += "; ALSO REPLACED: %s" % replaced[:10]
    return ok, [line]
