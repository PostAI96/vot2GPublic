#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Test of the 4.2.1 device plist patch (device_plist.py): Settings > General > Accessibility.

  scripts/armv6_421/test_device_plist.py [-v]
      Self-contained: makes stand-in target root filesystems in a temporary folder (binary and XML
      device plists written here, nothing from Apple) and checks staging and the verify checks,
      including that a tree without the patched plist (the build before this fix) FAILS.
  scripts/armv6_421/test_device_plist.py --target iPhone1,2 --tree DIR --rootfs DIR --manifest FILE
      Runs verify_421.py's two device plist checks on a real install tree (build/armv6_421/rootfs/<target>)
      against the target's own extracted 4.2.1 rootfs; exit 1 when either fails.
Standard library only.
"""
import argparse
import json
import os
import plistlib
import stat
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import device_plist as D  # noqa: E402

CFG = json.load(open(os.path.join(HERE, "targets.json")))
PASS = FAIL = 0
VERBOSE = False


def check(desc, ok):
    global PASS, FAIL
    if ok:
        PASS += 1
        if VERBOSE:
            print("PASS: " + desc)
    else:
        FAIL += 1
        print("FAIL: " + desc)


def raises(fn):
    try:
        fn()
    except SystemExit as e:
        return str(e)
    return None


def fake_rootfs(root, target, data, fmt=plistlib.FMT_BINARY, mode=0o644):
    t = CFG["targets"][target]
    p = os.path.join(root, D.rel_for(t))
    os.makedirs(os.path.dirname(p), exist_ok=True)
    if data is not None:
        with open(p, "wb") as f:
            f.write(plistlib.dumps(data, fmt=fmt, sort_keys=False) if not isinstance(data, bytes) else data)
        os.chmod(p, mode)
    # a file the target already has, to check the never-replace rule
    other = os.path.join(root, "System/Library/AccessibilityBundles/AccessibilitySettings.bundle/Info.plist")
    os.makedirs(os.path.dirname(other), exist_ok=True)
    open(other, "wb").write(b"target's own")
    return t


SAMPLE = {"capabilities": {"armv6": True, "telephony-maximum-generation": 3, "marketing-name": "Stand-in",
                           "piezo-clicker": False, "volume-buttons": True},
          "iconState": {"buttonBar": ["com.example.a", "com.example.b"],
                        "iconLists": [["com.example.c", {"defaultDisplayName": "Folder", "iconLists": [["x"]]}]]}}


def self_test():
    with tempfile.TemporaryDirectory(prefix="vot2g-device-plist-") as tmp:
        for target, want in (("iPhone1,2", "N82AP.plist"), ("iPod2,1", "N72AP.plist")):
            check(f"targets.json names {want} for {target}",
                  CFG["targets"][target].get("springboard_plist") == want)

        # 1. Binary original, as on both ARMv6 4.2.1 firmwares.
        trg, dst = os.path.join(tmp, "trg1"), os.path.join(tmp, "dst1")
        t = fake_rootfs(trg, "iPhone1,2", SAMPLE)
        rel = D.rel_for(t)
        before_ok, before = D.check_device_plist(t, dst, trg, [])
        check("before the fix (nothing staged) the device plist check FAILS", not before_ok)
        check("  and says Settings has no Accessibility row", "no Accessibility row" in before[0])
        line = D.stage(t, trg, dst)
        staged = os.path.join(dst, rel)
        raw = open(staged, "rb").read()
        got = plistlib.loads(raw)
        check("the staged plist is binary, like the original", raw.startswith(b"bplist00"))
        check("capabilities.accessibility is true", got["capabilities"].get("accessibility") is True)
        rest = dict(got["capabilities"]); rest.pop("accessibility")
        check("every other capability is unchanged", D._same(rest, SAMPLE["capabilities"]))
        check("every other key is unchanged", D._same(got["iconState"], SAMPLE["iconState"]))
        check("the key order is kept, accessibility appended",
              list(got["capabilities"]) == list(SAMPLE["capabilities"]) + ["accessibility"])
        check("the mode is the original's", stat.S_IMODE(os.stat(staged).st_mode) == 0o644)
        check("the manifest line is PATCHED-TARGET <sha1> <rel>",
              line.startswith("PATCHED-TARGET ") and line.endswith(" " + rel) and len(line.split()[1]) == 40)
        ok, out = D.check_device_plist(t, dst, trg, [line])
        check("after the fix the device plist check passes", ok)
        ok, out = D.check_nothing_else_replaced(t, dst, trg, [line, "KEPT-TARGET x"])
        check("the never-replace check accepts exactly the device plist", ok)
        check("the original in the target rootfs is not modified",
              "accessibility" not in plistlib.load(open(os.path.join(trg, rel), "rb"))["capabilities"])

        # 2. The checks catch what they should.
        ok, _ = D.check_device_plist(t, dst, trg, [])
        check("a missing manifest line fails the check", not ok)
        bad = os.path.join(dst, "System/Library/AccessibilityBundles/AccessibilitySettings.bundle/Info.plist")
        os.makedirs(os.path.dirname(bad), exist_ok=True)
        open(bad, "wb").write(b"replaced")
        ok, out = D.check_nothing_else_replaced(t, dst, trg, [line])
        check("any other file the target has, when staged, fails the never-replace check", not ok and "ALSO REPLACED" in out[0])
        os.remove(bad)
        ok, _ = D.check_nothing_else_replaced(t, dst, trg, [line, line.replace(rel, "System/x")])
        check("a second PATCHED-TARGET line fails the never-replace check", not ok)
        for desc, mutate in (("a changed capability", lambda d: d["capabilities"].update({"armv6": False})),
                             ("an int turned into a bool", lambda d: d["capabilities"].update(
                                 {"telephony-maximum-generation": True})),
                             ("a removed key", lambda d: d.pop("iconState")),
                             ("accessibility false", lambda d: d["capabilities"].update({"accessibility": False}))):
            d = plistlib.loads(raw)
            mutate(d)
            open(staged, "wb").write(plistlib.dumps(d, fmt=plistlib.FMT_BINARY))
            os.chmod(staged, 0o644)
            ok, _ = D.check_device_plist(t, dst, trg, ["PATCHED-TARGET %s %s" % (D._sha1(staged), rel)])
            check(f"{desc} fails the device plist check", not ok)
        open(staged, "wb").write(plistlib.dumps(plistlib.loads(raw), fmt=plistlib.FMT_XML))
        ok, _ = D.check_device_plist(t, dst, trg, ["PATCHED-TARGET %s %s" % (D._sha1(staged), rel)])
        check("an XML plist in place of a binary original fails the check", not ok)
        open(staged, "wb").write(raw)
        os.chmod(staged, 0o755)
        ok, _ = D.check_device_plist(t, dst, trg, [line])
        check("a different mode fails the check", not ok)

        # 3. XML original stays XML; mode follows the original.
        trg, dst = os.path.join(tmp, "trg3"), os.path.join(tmp, "dst3")
        t = fake_rootfs(trg, "iPod2,1", SAMPLE, fmt=plistlib.FMT_XML, mode=0o600)
        line = D.stage(t, trg, dst)
        staged = os.path.join(dst, D.rel_for(t))
        check("an XML original is written back as XML", open(staged, "rb").read().startswith(b"<?xml"))
        check("the mode follows the original (0600)", stat.S_IMODE(os.stat(staged).st_mode) == 0o600)
        check("the XML case passes the check", D.check_device_plist(t, dst, trg, [line])[0])

        # 4. Clear failures.
        trg = os.path.join(tmp, "trg4")
        t = fake_rootfs(trg, "iPhone1,2", None)
        msg = raises(lambda: D.stage(t, trg, os.path.join(tmp, "dst4")))
        check("a missing device plist stops the build with a clear message", bool(msg) and "missing" in msg)
        trg = os.path.join(tmp, "trg5")
        t = fake_rootfs(trg, "iPhone1,2", {"iconState": {}})
        msg = raises(lambda: D.stage(t, trg, os.path.join(tmp, "dst5")))
        check("a plist with no capabilities dictionary stops the build", bool(msg) and "no capabilities" in msg)
        trg = os.path.join(tmp, "trg6")
        t = fake_rootfs(trg, "iPhone1,2", {"capabilities": ["not", "a", "dict"]})
        msg = raises(lambda: D.stage(t, trg, os.path.join(tmp, "dst6")))
        check("a capabilities entry that is not a dictionary stops the build", bool(msg) and "no capabilities" in msg)
        msg = raises(lambda: D.rel_for({"name": "x"}))
        check("a target without springboard_plist in targets.json stops the build", bool(msg))
    print(f"{PASS} passed, {FAIL} failed")
    return FAIL == 0


def real(a):
    t = CFG["targets"][a.target]
    man = open(a.manifest).read().splitlines()
    ok = True
    for fn in (D.check_device_plist, D.check_nothing_else_replaced):
        r, out = fn(t, a.tree, a.rootfs, man)
        print("\n".join(out))
        ok &= r
    print(f"RESULT {a.target} device plist: {'PASS' if ok else 'FAIL'}")
    return ok


def main():
    global VERBOSE
    ap = argparse.ArgumentParser()
    ap.add_argument("-v", action="store_true")
    ap.add_argument("--target", choices=sorted(CFG["targets"]))
    ap.add_argument("--tree")
    ap.add_argument("--rootfs")
    ap.add_argument("--manifest")
    a = ap.parse_args()
    VERBOSE = a.v
    if a.target:
        if not (a.tree and a.rootfs and a.manifest):
            ap.error("--target needs --tree, --rootfs and --manifest")
        sys.exit(0 if real(a) else 1)
    sys.exit(0 if self_test() else 1)


if __name__ == "__main__":
    main()
