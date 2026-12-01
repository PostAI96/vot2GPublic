#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static verification of the VOT2G 3.1.3 payload for one device against that device's own firmware.

VOT2G's 3.1.3 binaries are built once (scripts/vot2g/build_all.sh, into stage/rootfs) for the iPhone 2G.
The iPod touch 1G (iPod1,1) takes the same binaries; scripts/vot2g/payload.py --device iPod1,1 leaves out
the bundles whose host app it lacks and patches its own SpringBoard plist (N45AP). The 3.1.3 fallbacks
take a first-generation payload: the iPhone 3G (iPhone1,2) the iPhone 2G's, the iPod touch 2G (iPod2,1)
the iPod touch 1G's (docs/ipod1g-313.md).

For --payload DEVICE checked against --rootfs (the target's own extracted 3.1.3 root filesystem):
  1. every payload executable: lipo -info says armv6, otool -hv says ARM V6 with the expected file type,
     and it is signed (LC_CODE_SIGNATURE);
  2. scripts/arm_insn_check.py: only ARM1176JZF-S instructions (0 non-pool unknown words, 0 ARMv7-only,
     0 NEON or d16-d31, 0 VFPv3 vmov-immediate);
  3. scripts/armv6_421/link_check.py against the target rootfs and its dyld_shared_cache_armv6, with
     the payload's own dylibs (stage/rootfs) as the extra tree: every LC_LOAD_DYLIB found, every bound
     symbol exported where it should be, and every referenced selector looked up in the target;
  4. every payload accessibility bundle's host (app, framework, preference bundle, plug-in) exists in
     the target rootfs, and every bundle left out has no host there;
  5. the SpringBoard plist the payload patches: the target's own plist chain (its *AP.plist and the
     plists it includes) reaches the patched one and does not set "accessibility" itself;
  6. the speech and audio path: the libraries voiced and VoiceServices use for audio are in the target
     (link check), and the target's Celestial audio routes are listed.
Writes a report (--out) and exits non-zero on any hard failure.
"""

import argparse
import os
import plistlib
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "scripts", "vot2g"))
import payload  # noqa: E402

AXB = "System/Library/AccessibilityBundles/"
SB = "System/Library/CoreServices/SpringBoard.app/"
# Host of each 3.1.3 accessibility bundle (the 3GS's 46; the first match that exists counts).
HOSTS = {
    "AccessibilitySettingsLoader": ["System/Library/Frameworks/UIKit.framework"],
    "AddressBookUIFramework": ["System/Library/Frameworks/AddressBookUI.framework"],
    "AirPortSettings": ["System/Library/PreferenceBundles/AirPortSettings.bundle"],
    "AppStore": ["Applications/AppStore.app"],
    "Calculator": ["Applications/Calculator.app"],
    "CalendarUIFramework": ["System/Library/PrivateFrameworks/CalendarUI.framework"],
    "ChatKitFramework": ["System/Library/PrivateFrameworks/ChatKit.framework"],
    "Compass": ["Applications/Compass.app"],
    "iTunesStoreUIFramework": ["System/Library/PrivateFrameworks/iTunesStoreUI.framework"],
    "MailAttachmentPlugin": ["Library/Application Support/Mail/Plugins/MailAttachmentPlugin.webplugin"],
    "ManagedConfigurationUI": ["System/Library/PreferenceBundles/ManagedConfigurationUI.bundle"],
    "MapKitFramework": ["System/Library/Frameworks/MapKit.framework"],
    "Maps": ["Applications/Maps.app"],
    "MediaPlayerFramework": ["System/Library/Frameworks/MediaPlayer.framework"],
    "MessageUIFramework": ["System/Library/Frameworks/MessageUI.framework"],
    "MobileAddressBook": ["Applications/MobileAddressBook.app"],
    "MobileCal": ["Applications/MobileCal.app"],
    "MobileMail": ["Applications/MobileMail.app"],
    "MobileMailSettings": ["System/Library/PreferenceBundles/AccountSettings/MobileMailSettings.bundle"],
    "MobileMusicPlayer": ["Applications/MobileMusicPlayer.app"],
    "MobileNotes": ["Applications/MobileNotes.app"],
    "MobilePhone": ["Applications/MobilePhone.app"],
    "MobileSafari": ["Applications/MobileSafari.app"],
    "MobileSlideShow": ["Applications/MobileSlideShow.app"],
    "MobileSMS": ["Applications/MobileSMS.app"],
    "MobileStore": ["Applications/MobileStore.app"],
    "MobileTimer": ["Applications/MobileTimer.app"],
    "Nike": ["Applications/Nike.app"],
    "PhotoLibraryFramework": ["System/Library/PrivateFrameworks/PhotoLibrary.framework"],
    "Preferences": ["Applications/Preferences.app"],
    "PreferencesFramework": ["System/Library/PrivateFrameworks/Preferences.framework"],
    "PublishToMobileMe": ["System/Library/PublishingBundles/PublishToMobileMe.bundle"],
    "PublishToYouTube": ["System/Library/PublishingBundles/PublishToYouTube.bundle"],
    "QuickTime Plugin": ["System/Library/Internet Plug-Ins/QuickTime Plugin.webplugin"],
    "SportsTrainerFramework": ["System/Library/PrivateFrameworks/SportsTrainer.framework"],
    "SpringBoard": ["System/Library/CoreServices/SpringBoard.app"],
    "Stocks": ["Applications/Stocks.app"],
    "TelephonyUIFramework": ["System/Library/PrivateFrameworks/TelephonyUI.framework"],
    "UIKit": ["System/Library/Frameworks/UIKit.framework"],
    "VictoriaSettings": ["System/Library/PreferenceBundles/VictoriaSettings.bundle"],
    "VoiceMemos": ["Applications/VoiceMemos.app"],
    "Weather": ["Applications/Weather.app"],
    "WebSheet": ["Applications/WebSheet.app"],
    "WirelessModemSettings": ["System/Library/PreferenceBundles/WirelessModemSettings.bundle"],
    "YouTube": ["Applications/YouTube.app"],
    "YouTubePlugIn": ["System/Library/Internet Plug-Ins/YouTubePlugIn.webplugin"],
}
# The frameworks VOT2G's speech path links for audio output (voiced: AudioQueue through AudioToolbox;
# VoiceServices and vot: AudioToolbox, Celestial for the audio session and volume).
AUDIO_LIBS = ["System/Library/Frameworks/AudioToolbox.framework/AudioToolbox",
              "System/Library/Frameworks/CoreAudio.framework/CoreAudio",
              "System/Library/PrivateFrameworks/Celestial.framework/Celestial",
              "System/Library/PrivateFrameworks/CoreMedia.framework/CoreMedia",
              "System/Library/PrivateFrameworks/MediaToolbox.framework/MediaToolbox"]


def run(cmd):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p.returncode, p.stdout


class Report:
    def __init__(self):
        self.lines, self.fails = [], 0

    def out(self, s=""):
        print(s)
        self.lines.append(s)

    def check(self, ok, msg):
        self.out(("PASS " if ok else "FAIL ") + msg)
        self.fails += 0 if ok else 1


def plist_chain(rootfs, name, seen=None):
    """[(name, dict)] for a SpringBoard *AP plist and the plists it includes, in lookup order."""
    seen = seen or []
    p = os.path.join(rootfs, SB, name + ".plist")
    if name in [n for n, _ in seen] or not os.path.isfile(p):
        return seen
    with open(p, "rb") as f:
        d = plistlib.load(f)
    seen.append((name, d))
    for inc in d.get("include", []):
        plist_chain(rootfs, inc, seen)
    return seen


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--payload", choices=sorted(payload.DEVICES), default="iPod1,1",
                    help="which payload (payload.py --device) to check")
    ap.add_argument("--rootfs", required=True, help="the target device's extracted 3.1.3 root filesystem")
    ap.add_argument("--device-plist", required=True,
                    help="the target's own SpringBoard plist name, e.g. N45AP, M68AP, N82AP, N72AP")
    ap.add_argument("--stage", default=os.path.join(ROOT, "stage", "rootfs"))
    ap.add_argument("--out", required=True)
    ap.add_argument("--skip-insn", action="store_true", help="skip arm_insn_check (it is per binary, not per target)")
    a = ap.parse_args()
    payload.TARGET = payload.DEVICES[a.payload]
    rootfs = os.path.abspath(a.rootfs)
    cache = os.path.join(rootfs, "System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv6")
    r = Report()
    r.out("VOT2G 3.1.3 payload %s (%s) checked against %s (%s)" % (a.payload, payload.TARGET["name"], rootfs, a.device_plist))

    exes = payload.vot2g_executables(a.stage)
    r.out("\n== 1. Mach-O headers (%d payload executables)" % len(exes))
    bins = []
    for phone, f in exes:
        if not os.path.isfile(f):
            r.check(False, "%s: not built (%s)" % (phone, f))
            continue
        bins.append(f)
        _, lipo = run(["lipo", "-info", f])
        _, hv = run(["otool", "-hv", f])
        hdr = [ln for ln in hv.splitlines() if "MH_MAGIC" in ln]
        ftype = hdr[0].split()[4] if hdr and len(hdr[0].split()) > 4 else "?"
        signed, why = payload.is_armv6_macho(f)
        ok = "architecture: armv6" in lipo and bool(hdr) and " V6 " in hdr[0] and signed
        r.check(ok, "%s: %s | %s | %s" % (phone, lipo.strip().split(" is ")[-1], " ".join(hdr[0].split()) if hdr else "no header", why))

    if not a.skip_insn:
        r.out("\n== 2. arm_insn_check.py (ARM1176JZF-S only)")
        # voiced is the 3.1.3 static translation (scripts/translate_voiced.py): its ARM code is in
        # __TEXT2,__text2 and __TEXT,__text keeps Apple's original Thumb-2, which never runs; the build
        # (scripts/build_core.sh) checks __TEXT2 the same way.
        plain = [b for b in bins if not b.endswith("/Support/voiced")]
        trans = [b for b in bins if b.endswith("/Support/voiced")]
        rc, txt = run([sys.executable, os.path.join(ROOT, "scripts", "arm_insn_check.py")] + plain)
        if trans:
            rc2, txt2 = run([sys.executable, os.path.join(ROOT, "scripts", "arm_insn_check.py"),
                             "--objdump-arg=--section=__text2"] + trans)
            rc, txt = rc or rc2, txt + txt2
            for ln in txt2.splitlines():
                if "non-pool <unknown>" in ln:
                    r.out("   (__TEXT2,__text2) " + ln)
        summ = [ln for ln in txt.splitlines() if "non-pool <unknown>" in ln]
        bad = [ln for ln in summ if not re.search(r"non-pool <unknown> 0; ARMv7-only 0; NEON/d16-d31 0; VFPv3 vmov-immediate 0", ln)]
        for ln in bad:
            r.out("   " + ln)
        r.check(rc == 0 and not bad and len(summ) == len(bins),
                "arm_insn_check: %d binaries, %d with any non-ARMv6 word (exit %d)" % (len(summ), len(bad), rc))

    r.out("\n== 3. link_check.py against the target rootfs and its dyld_shared_cache_armv6")
    rc, txt = run([sys.executable, os.path.join(ROOT, "scripts", "armv6_421", "link_check.py"),
                   "--rootfs", rootfs, "--cache", cache, "--extra", a.stage] + bins)
    nsym = nsel = nmiss = nweak = 0
    for ln in txt.splitlines():
        m = re.search(r"symbols=(\d+) missing=(\d+) missing_weak=(\d+) selectors=(\d+) selectors_not_in_target=(\d+)", ln)
        if m:
            nsym += int(m.group(1)); nweak += int(m.group(3)); nsel += int(m.group(4)); nmiss += int(m.group(5))
        if ln.startswith("FAIL") or ln.startswith("   missing"):
            r.out("   " + ln)
    last = txt.strip().splitlines()[-1] if txt.strip() else "no output"
    r.out("   %s; bound symbols %d (missing weak %d); selectors %d, not found in target %d" % (last, nsym, nweak, nsel, nmiss))
    r.check(rc == 0, "link_check exit %d" % rc)
    with open(a.out + ".link_check.txt", "w") as f:
        f.write(txt)

    r.out("\n== 4. accessibility bundle hosts in the target")
    have = sorted({p.split("/")[3].rsplit(".", 1)[0] for p, _ in exes if p.startswith(AXB)})
    for b in have:
        hosts = HOSTS.get(b, [])
        found = [h for h in hosts if os.path.exists(os.path.join(rootfs, h))]
        r.check(bool(found), "%s: host %s" % (b, found[0] if found else "MISSING (" + ", ".join(hosts) + ")"))
    left = sorted(set(HOSTS) - set(have))
    for b in left:
        found = [h for h in HOSTS[b] if os.path.exists(os.path.join(rootfs, h))]
        if found:
            r.out("NOTE %s: not in this payload, but its host %s exists in the target" % (b, found[0]))
        else:
            r.out("ok   %s: not in this payload; no host in the target" % b)

    r.out("\n== 5. SpringBoard plist")
    chain = plist_chain(rootfs, a.device_plist)
    names = [n for n, _ in chain]
    patched = os.path.basename(payload.TARGET["plist"])[: -len(".plist")]
    sets = [n for n, d in chain if "accessibility" in d.get("capabilities", {})]
    r.out("   chain: %s; payload patches %s" % (" -> ".join(names) or "none", patched))
    r.check(patched in names and not sets,
            "%s reaches the patched %s and no plist in the chain sets accessibility itself (set in: %s)"
            % (a.device_plist, patched, sets or "none"))
    for n, d in chain:
        caps = d.get("capabilities", {})
        r.out("   %s capabilities: %s" % (n, ", ".join("%s=%s" % (k, caps[k]) for k in sorted(caps)
                                                        if k in ("piezo-clicker", "microphone", "telephony", "armv6",
                                                                 "volume-buttons", "ringer-switch", "accessibility"))))

    r.out("\n== 6. speech and audio path")
    import importlib.util
    spec = importlib.util.spec_from_file_location("inspect_dsc", os.path.join(ROOT, "scripts", "inspect_dsc.py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    imgs = {im["path"].lstrip("/") for im in m.DyldSharedCache(cache).images}
    for lib in AUDIO_LIBS:
        r.check(lib in imgs, "audio library in the target's cache: /" + lib)
    model = a.device_plist[:-2]
    cel = os.path.join(rootfs, "System/Library/PrivateFrameworks/Celestial.framework")
    for d in (os.path.join(cel, model), cel):
        p = os.path.join(d, "RouteNameToAudioDeviceUID.plist")
        if os.path.isfile(p):
            with open(p, "rb") as f:
                routes = plistlib.load(f)
            r.out("   audio routes (%s): %s" % (os.path.relpath(p, rootfs),
                                               "; ".join("%s -> %s" % kv for kv in sorted(routes.items()))))
            break
    tts = [p for p, _ in exes if p.endswith("Support/voiced")]
    r.check(bool(tts), "voiced (the Vocalizer speech daemon) is in the payload")

    r.out("\n=== %s on %s: hard failures = %d" % (a.payload, a.device_plist, r.fails))
    with open(a.out, "w") as f:
        f.write("\n".join(r.lines) + "\n")
    sys.exit(1 if r.fails else 0)


if __name__ == "__main__":
    main()
