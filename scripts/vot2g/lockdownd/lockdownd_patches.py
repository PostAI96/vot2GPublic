#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The VOT2G lockdownd patches for iOS 4.2.1 (8C148) on the iPhone 3G (iPhone1,2) and the iPod
touch 2G (iPod2,1). Both devices have the same /usr/libexec/lockdownd (602,320 bytes, SHA-1 247ed5cf...).

Why: in that lockdownd, _twiddle_checkpoint removes SupportsAccessibility and AccessibilityLanguages
from the com.apple.mobile.iTunes domain for ProductType iPhone1,1, iPod1,1, iPod2,1, iPod2,2 and
iPhone1,2 (address 0xe0c4: five CFEqual tests, then the removal helper at 0xa50c called at 0xe150 and
0xe168). libAccessibility builds VoiceOver's Language Rotor list from AccessibilityLanguages, so on
these models the list stays empty. The values come from /System/Library/Lockdown/Checkpoint.xml
(SupportsAccessibility true, AccessibilityLanguages with 38 codes).

The change (addresses are virtual; file offset = address - 0x1000):
  0xe0c4  b0 12 1f e5  ldr r1, [pc, #-0x2b0]   ->   28 00 00 ea  b 0xe16c
That skips the five tests and the two removals. 0xe16c is where the code goes anyway when no test
matches (the next block: DBVersion, MinMacOSVersion, VideoCodecs, unchanged), every path reaches
0xe0c4 (from 0xdbf4, 0xdc0c and the fall-through after FamilyID), nothing else branches into
0xe0c8..0xe168, and the skipped code only uses r0-r2. FamilyID is set before 0xe0c4 and stays.
The code signature's page hash for page 13 (file 0xd000-0xdfff, hash slot at file offset 0x92348)
is updated to the new page's SHA-1, as Legacy iOS Kit's hacktivation patch does for its page 15.

Legacy iOS Kit's hacktivation patch for this lockdownd (its FirmwareBundles
Down_iPhone1,2_4.2.1_8C148.bundle/lockdownd.patch, SHA-1 7e7a2098...) changes 0x100a0
(05 00 00 1a bne -> d6 01 00 ea b 0x10800) and page 15's hash. The two changes touch different pages
and different hash slots, so they commute; the combined patch makes both.

Both patches are BSDIFF40 files with one control entry over the whole file (every byte "added" to the
old one, the extra block empty), so they hold only the differences of the edited bytes: they can be
made from the byte lists below without Apple's binary, and checked against it when it is at hand.

  lockdownd_patches.py make <dir>                     write the two patches from the byte lists
  lockdownd_patches.py check [<dir>]                  the committed patches equal what make writes (default: this folder)
  lockdownd_patches.py verify-stock <lockdownd> [--lik-hact-patch FILE]
                                                      check everything against Apple's binary (and Legacy iOS Kit's patch)
  lockdownd_patches.py patch <lockdownd> <out> [--hacktivate]
                                                      write the patched binary (with --hacktivate: both changes)
"""
import bz2
import hashlib
import os
import struct
import sys

SIZE = 602320
STOCK_SHA1 = "247ed5cfb08f51913ee878cacb3ca5358d340c8e"       # Apple's 4.2.1 lockdownd (both devices)
VOT2G_SHA1 = "c9f7097f6a2467bca18e0a06e3b65f55331f2f47"       # with the VOT2G change
HACT_SHA1 = "94f4785679e63032ec724abce54cf3792c2fe5f4"        # with Legacy iOS Kit's hacktivation only
COMBINED_SHA1 = "6ab41fee6b43a01c7a75c932f13b2f9f0618b6e1"    # with both
LIK_HACT_PATCH_SHA1 = "7e7a2098aea45a3aab94b9a31d09e8d2ec02c98e"
PATCHES = {  # file name -> (edit sets, SHA-1 of the patch file, SHA-1 of the result)
    "vot2g_lockdownd.patch": (("vot2g",), "19ac9b0b981a34c85ebec3d8696c84cffeaf7fc6", VOT2G_SHA1),
    "vot2g_hact_lockdownd.patch": (("vot2g", "hact"), "3d560b6afae86879c84d1705c3dc47bccf7f9782", COMBINED_SHA1),
}
# Code signature: SuperBlob at 598384 (LC_CODE_SIGNATURE dataoff), CodeDirectory at 598428, hash
# slots at CodeDirectory + 168, 20 bytes each, 4096-byte pages, code limit 598384.
CD_SLOTS = 598428 + 168
CODE_LIMIT = 598384
EDITS = {  # name -> [(file offset, old bytes, new bytes, what)]
    "vot2g": [
        (0xD0C4, "b0121fe5", "280000ea", "0xe0c4: ldr r1, [pc, #-0x2b0] -> b 0xe16c (keep the two accessibility keys)"),
        (CD_SLOTS + 13 * 20, "3cf327abd5c3a868f61ecd692fed22041f3b3bf9",
         "ee149de97f167645f3de46f40bf8821747aa6f2b", "code signature: hash of page 13"),
    ],
    "hact": [  # Legacy iOS Kit's hacktivation, for the combined patch
        (0xF0A0, "0500001a", "d60100ea", "0x100a0: bne 0x100bc -> b 0x10800 (Legacy iOS Kit's hacktivation)"),
        (CD_SLOTS + 15 * 20, "3ff1e38cf03dba684b5710062c676ae3d71a6db9",
         "295d5a4f6a68d9ba9b2a4013b7a91545def07798", "code signature: hash of page 15"),
    ],
}
HERE = os.path.dirname(os.path.abspath(__file__))


def sha1(b):
    return hashlib.sha1(b).hexdigest()


def offtout(x):
    r = bytearray(struct.pack("<Q", abs(x)))
    if x < 0:
        r[7] |= 0x80
    return bytes(r)


def offtin(b):
    v = struct.unpack("<Q", b)[0]
    return -(v & ~(1 << 63)) if v & (1 << 63) else v


def make_patch(sets):
    """BSDIFF40 with a single control entry (add SIZE bytes, no extra, no seek)."""
    diff = bytearray(SIZE)
    for s in sets:
        for off, old, new, _ in EDITS[s]:
            o, n = bytes.fromhex(old), bytes.fromhex(new)
            for i in range(len(o)):
                diff[off + i] = (n[i] - o[i]) & 0xFF
    ctrl = bz2.compress(offtout(SIZE) + offtout(0) + offtout(0), 9)
    data = bz2.compress(bytes(diff), 9)
    extra = bz2.compress(b"", 9)
    return b"BSDIFF40" + offtout(len(ctrl)) + offtout(len(data)) + offtout(SIZE) + ctrl + data + extra


def bspatch(old, patch):
    """Plain bspatch (what Legacy iOS Kit's ipsw tool and bspatch do)."""
    if patch[:8] != b"BSDIFF40":
        raise ValueError("not a BSDIFF40 patch")
    clen, dlen, nsize = offtin(patch[8:16]), offtin(patch[16:24]), offtin(patch[24:32])
    ctrl = bz2.decompress(patch[32:32 + clen])
    data = bz2.decompress(patch[32 + clen:32 + clen + dlen])
    extra = bz2.decompress(patch[32 + clen + dlen:])
    new = bytearray(nsize)
    op = np = cp = dp = ep = 0
    while np < nsize:
        x, y, z = (offtin(ctrl[cp + 8 * k:cp + 8 * k + 8]) for k in range(3))
        cp += 24
        for i in range(x):
            ob = old[op + i] if 0 <= op + i < len(old) else 0
            new[np + i] = (data[dp + i] + ob) & 0xFF
        np += x; op += x; dp += x
        new[np:np + y] = extra[ep:ep + y]
        np += y; ep += y; op += z
    return bytes(new)


def page_hash_ok(b):
    bad = []
    for p in range((CODE_LIMIT + 4095) // 4096):
        page = b[p * 4096:min((p + 1) * 4096, CODE_LIMIT)]
        if hashlib.sha1(page).digest() != b[CD_SLOTS + 20 * p:CD_SLOTS + 20 * p + 20]:
            bad.append(p)
    return bad


def apply_edits(stock, sets):
    """Apply the code edits to Apple's binary and recompute the page hashes (not taken from the lists)."""
    b = bytearray(stock)
    pages = set()
    for s in sets:
        for off, old, new, _ in EDITS[s]:
            o = bytes.fromhex(old)
            if b[off:off + len(o)] != o:
                raise ValueError("%s: bytes at 0x%x are %s, expected %s" % (s, off, b[off:off + len(o)].hex(), old))
            if off < CODE_LIMIT:
                b[off:off + len(o)] = bytes.fromhex(new)
                pages.add(off // 4096)
    for p in pages:
        b[CD_SLOTS + 20 * p:CD_SLOTS + 20 * p + 20] = hashlib.sha1(bytes(b[p * 4096:min((p + 1) * 4096, CODE_LIMIT)])).digest()
    return bytes(b)


def cmd_make(out):
    os.makedirs(out, exist_ok=True)
    for name, (sets, psha, _) in PATCHES.items():
        p = make_patch(sets)
        with open(os.path.join(out, name), "wb") as f:
            f.write(p)
        print("%s  %s (%d bytes)%s" % (sha1(p), name, len(p), "" if sha1(p) == psha else "  NOT the recorded %s" % psha))
    return 0


def cmd_check(d):
    fails = 0
    for name, (sets, psha, _) in PATCHES.items():
        path = os.path.join(d, name)
        try:
            have = open(path, "rb").read()
        except OSError as e:
            print("FAIL: %s: %s" % (path, e)); fails += 1; continue
        made = make_patch(sets)
        if have != made:
            print("FAIL: %s differs from what the byte lists make" % path); fails += 1
        elif sha1(have) != psha:
            print("FAIL: %s has SHA-1 %s, recorded %s" % (path, sha1(have), psha)); fails += 1
        else:
            print("PASS: %s (SHA-1 %s) is what the byte lists make" % (name, psha))
    return 1 if fails else 0


def cmd_verify_stock(path, lik):
    fails = 0

    def check(ok, what):
        nonlocal fails
        print(("PASS: " if ok else "FAIL: ") + what)
        if not ok:
            fails += 1
    stock = open(path, "rb").read()
    check(len(stock) == SIZE and sha1(stock) == STOCK_SHA1, "%s is Apple's 4.2.1 lockdownd (SHA-1 %s)" % (path, sha1(stock)))
    if fails:
        return 1
    check(page_hash_ok(stock) == [], "Apple's binary: every page hash in its code signature matches")
    for s in EDITS:
        for off, old, new, what in EDITS[s]:
            check(stock[off:off + len(old) // 2].hex() == old, "%s at 0x%x: %s" % (old, off, what))
    for name, (sets, psha, rsha) in PATCHES.items():
        edited = apply_edits(stock, sets)
        check(sha1(edited) == rsha, "%s by the edits, page hashes recomputed: SHA-1 %s" % ("+".join(sets), sha1(edited)))
        check(page_hash_ok(edited) == [], "%s: every page hash matches" % "+".join(sets))
        for s in sets:
            for off, old, new, what in EDITS[s]:
                check(edited[off:off + len(new) // 2].hex() == new, "%s: 0x%x is now %s" % ("+".join(sets), off, new))
        patch = open(os.path.join(HERE, name), "rb").read()
        check(sha1(patch) == psha and bspatch(stock, patch) == edited, "%s applied to Apple's binary gives that file" % name)
    if lik:
        lp = open(lik, "rb").read()
        check(sha1(lp) == LIK_HACT_PATCH_SHA1, "%s is Legacy iOS Kit's hacktivation patch (SHA-1 %s)" % (lik, sha1(lp)))
        hact = bspatch(stock, lp)
        check(sha1(hact) == HACT_SHA1 and hact == apply_edits(stock, ("hact",)),
              "Legacy iOS Kit's hacktivation patch makes exactly the 'hact' edits (SHA-1 %s)" % sha1(hact))
        vot = bspatch(stock, open(os.path.join(HERE, "vot2g_lockdownd.patch"), "rb").read())
        check(sha1(bspatch(vot, lp)) == COMBINED_SHA1, "Legacy iOS Kit's hacktivation on top of VOT2G's lockdownd gives the combined file")
        check(sha1(bspatch(hact, open(os.path.join(HERE, "vot2g_lockdownd.patch"), "rb").read())) == COMBINED_SHA1,
              "VOT2G's patch on top of the hacktivated lockdownd gives the combined file")
    print("ALL LOCKDOWND CHECKS PASSED" if not fails else "%d FAILED" % fails)
    return 1 if fails else 0


def cmd_patch(src, dst, hact):
    stock = open(src, "rb").read()
    if sha1(stock) != STOCK_SHA1:
        print("STOPPED: %s is not Apple's 4.2.1 lockdownd (SHA-1 %s, expected %s)" % (src, sha1(stock), STOCK_SHA1))
        return 1
    out = apply_edits(stock, ("vot2g", "hact") if hact else ("vot2g",))
    with open(dst, "wb") as f:
        f.write(out)
    os.chmod(dst, 0o755)
    print("%s  %s" % (sha1(out), dst))
    return 0


def main(a):
    if len(a) >= 2 and a[0] == "make":
        return cmd_make(a[1])
    if a and a[0] == "check":
        return cmd_check(a[1] if len(a) > 1 else HERE)
    if len(a) >= 2 and a[0] == "verify-stock":
        lik = a[a.index("--lik-hact-patch") + 1] if "--lik-hact-patch" in a else None
        return cmd_verify_stock(a[1], lik)
    if len(a) >= 3 and a[0] == "patch":
        return cmd_patch(a[1], a[2], "--hacktivate" in a)
    print(__doc__)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
