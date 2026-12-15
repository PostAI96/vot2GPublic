#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""VOT2G payload: which files go onto the iPhone 2G, where each one comes from, and the tar.

Two sources, never mixed up:
  * VOT2G's own armv6 builds (the executables) from stage/rootfs/, built from source on this
    machine by scripts/vot2g/build_all.sh (with a build stamp, tar packs only what it lists);
  * Apple's resources (plists, .lproj string tables, sounds, images, Vocalizer voices) from the
    USER'S OWN extracted iPhone 3GS (iPhone2,1) iPhone OS 3.1.3 (7E18) root filesystem. Apple's
    files are never committed; this script reads them from the firmware the user extracted.

Every firmware path below is relative to the root of that 3GS root filesystem. The executables
named for each component are skipped there (they are armv7 and VOT2G replaces them).

Commands:
  payload.py list    [--rootfs DIR]           print the firmware paths the payload reads
  payload.py report  --rootfs DIR [filters]   sizes: per component, per language, totals
  payload.py stage   --rootfs DIR [filters]   copy the Apple resources into stage/rootfs
  payload.py tar     --rootfs DIR --out FILE [filters]   write the payload tar (GNU format)
  payload.py stamp   --newer-than FILE --out FILE   after a build: check every VOT2G executable was
                                                  written after FILE, record their SHA-256
  payload.py split   --tar FILE --english-out FILE --languages-out FILE
                                                  a payload tar in two, for setup.sh's two-stage restore:
                                                  every file but the other languages' (byte for byte the
                                                  tar --english-only makes from the same build), and the
                                                  other languages' files (see "Two stages" below)

Device (default iPhone1,1):
  --device iPhone1,1|iPod1,1       which SpringBoard plist is patched (M68AP or N45AP) and which
                                    bundles are left out (iPod1,1: MobilePhone, MobileSMS, VoiceMemos,
                                    whose apps it lacks). The iPhone 3G on 3.1.3 takes the iPhone1,1
                                    payload, the iPod touch 2G on 3.1.3 the iPod1,1 one.
  --target-rootfs DIR              the device's own extracted 3.1.3 root filesystem, for its plist
                                    (iPod1,1 needs it: the 3GS firmware has no N45AP.plist)

Filters (default: every language):
  --lproj all|English,French,...   .lproj folders kept (English.lproj is always kept: it is the
                                    development region every bundle falls back to)
  --tts   all|en-US,fr-FR,...      TTSResources voice folders kept (common/ and en-US/ always:
                                    VoiceServices falls back to en-US)
  --english-only                   shorthand for --lproj English --tts en-US
  --direct-touch-typing auto|yes|no  Direct Touch Typing (default auto: on when the staged vot was
                                    built with VOT2G_DIRECT_TOUCH_TYPING=1): its name, in English, in
                                    every table; alone, it needs no iPad firmware (without one the
                                    rotor item and Standard typing get VOT2G's English words)
  --touch-typing auto|yes|no       Touch Typing (default auto: on when the staged vot was built with
                                    VOT2G_TOUCH_TYPING=1). On, each VoiceOverTouch.app/<lang>.lproj/
                                    VOTLocalizedStrings.strings gets the three typing-mode strings
                                    from the user's own iPad firmware (--ipad DIR, default
                                    vot/ipad_3.2, made by firmware.sh --ipad): that language's
                                    translation where the iPad has one, else the iPad's English;
                                    plus VOT2G's own "Direct Touch Typing" mode name, in English
  --secure-character auto|yes|no   SecureCharacter (default auto: on when the staged vot and
                                    UIKit.axbundle were built with VOT2G_SECURE_CHARACTER=1). On, the
                                    payload gets VoiceOverTouch.app/Sounds/SecureCharacter.aiff from
                                    the user's own iPad firmware (--ipad DIR, made by firmware.sh
                                    --ipad); it refuses without it, and when only one of vot and
                                    UIKit.axbundle has SecureCharacter
  --piezo-earcons auto|yes|no      the iPod touch 1G's piezo earcons, an add-on for --device iPod1,1
                                    only (default auto: on when the staged vot was built with
                                    VOT2G_PIEZO_EARCONS=1). On, the payload gets VOT2G's buzzer
                                    dictionary as VoiceOverTouch.app/VoiceOverBuzzToneSequences.plist
                                    (scripts/earcons/; docs/piezo-earcons.md); refused for any other
                                    device, and when the staged vot does not match the choice

Zoom (EXPERIMENTAL; default no; with no the payload is exactly what it is without the option):
  --zoom yes|no                    yes adds System/Library/SpringBoardPlugins/ZoomTouch.bundle: Apple's resources
                                    from the 3GS firmware plus ZoomTouch, the 3GS's own executable translated to
                                    ARMv6, and swaps in an AccessibilitySettings built with the Zoom row shown.
                                    Both come from build/zoom/ (scripts/vot2g/build_zoom.sh; docs/zoom-313.md),
                                    never from stage/rootfs. SpringBoard loads ZoomTouch when Zoom is turned on.

Voice Control (EXPERIMENTAL; default no; with no the payload is exactly what it is without the option):
  --voice-control yes|no           yes swaps VOT2G's speech-only VoiceServices for the 3GS's full VoiceServices
                                    translated to ARMv6, and adds its recognition plug-ins (Base and iPod, plus
                                    VoiceDial on the iPhones), the recognition data (RecognitionResources: en-US
                                    always, the other locales as --tts keeps their voices), SpringBoard's Voice
                                    Control strings (Jibbler.strings, as --lproj keeps them) and the capability
                                    "voice-control" in the device's SpringBoard plist. The executables come from
                                    build/voicecontrol/rootfs (scripts/vot2g/build_voicecontrol.sh; docs/voicecontrol-313.md),
                                    never from stage/rootfs. Refused for the iPod touch 1G, which has no microphone.
  --model MODEL                    the device itself (iPhone1,1, iPhone1,2, iPod1,1 or iPod2,1; default: --device),
                                    which Voice Control needs: the iPhones get VoiceDial and "voice-control" in M68AP
                                    (N82AP includes it), the iPod touch 2G gets it in its own N72AP (from
                                    --target-rootfs), never in N45AP, which the iPod touch 1G reads too

Two stages (split): the files of the languages other than English are, exactly as the filters above
choose them, those in a <Language>.lproj folder other than English.lproj, in a TTSResources/<voice>/
folder other than common/ and en-US/, and, with Voice Control, the RecognitionResources/Express/<locale>.bin
of those voices. Every other file, every executable, launchd job, option and setting among them, is the
same with or without them, so the English part plus the languages part is the whole payload, file for
file and byte for byte; split checks that before it ends. The languages part has its own parent folders,
as the tar on the phone and xpwn's hfs_untar need. A payload with English only is not split.

First boot (both default no; with both no the payload is exactly what it is without them):
  --triple-click yes|no            Triple-click Home set to toggle VoiceOver
  --voiceover-on yes|no            VoiceOver already running at the first boot after the restore or install
                                    Either one adds the first-boot job: System/Library/VOT2G/vot2g-firstboot
                                    (built by scripts/vot2g/build_firstboot.sh into build/firstboot/) and
                                    System/Library/LaunchDaemons/com.vot2g.firstboot.plist, which runs it once
                                    at boot with the choices as arguments. It only adds preferences that are
                                    not set yet (src/firstboot/vot2g_firstboot.c says what and why).

The tar is written for two consumers: xpwn's hfs_untar (Legacy iOS Kit's ipsw tool, which merges
it into the custom IPSW's root filesystem) and tar on the phone (a live install). hfs_untar reads
only ustar/GNU headers (no pax 'x' records), needs every parent directory before its files, takes
mode/uid/gid from the header, and treats the 100-byte header name field directly as a C string
without a length cap. Because an encoded path of exactly 100 bytes (or a 99-byte directory once '/'
is appended) fills header[0:100] with no NUL terminator and causes hfs_untar to read into the mode
field, GNU 'L' (GNUTYPE_LONGNAME) records must be emitted at >= 100 bytes: GNU format, sorted,
explicit directories, root:wheel, with GNU LongLink at >= 100 bytes.
"""

import argparse
import hashlib
import io
import os
import plistlib
import re
import stat
import struct
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))

AXB = "System/Library/AccessibilityBundles"
# 3GS-only hardware bundles VOT2G does not port (no compass, Nike+ or camera stack on the 2G).
SKIP_AXBUNDLES = {"Compass", "Nike", "VictoriaSettings", "SportsTrainerFramework"}
M68AP = "System/Library/CoreServices/SpringBoard.app/M68AP.plist"
N45AP = "System/Library/CoreServices/SpringBoard.app/N45AP.plist"
# The devices the 3.1.3 payload is for (--device). Every VOT2G binary and every Apple resource is the
# same for both: the iPod touch 1G's 3.1.3 root filesystem is byte-identical to the iPhone 2G's in every
# file they share, and their dyld caches share 267 images with identical UUIDs (docs/ipod1g-313.md).
# What differs: the SpringBoard plist whose capabilities get "accessibility" (N45AP is the iPod touch
# 1G's, and its own firmware or the iPod touch 3G's has it, not the 3GS's), and the accessibility bundles
# whose host app the device lacks (no Phone, Messages or Voice Memos app on the iPod touch 1G).
# The 3.1.3 fallbacks reuse these: the iPhone 3G's N82AP.plist has "include" => ["M68AP"] and the iPod
# touch 2G's N72AP.plist has "include" => ["N45AP"] (neither sets "accessibility" itself), so the patched
# first-generation plist turns the Accessibility pane on for them too.
DEVICES = {
    "iPhone1,1": {"name": "iPhone 2G", "plist": M68AP, "skip_axbundles": set()},
    "iPod1,1": {"name": "iPod touch 1G", "plist": N45AP,
                "skip_axbundles": {"MobilePhone", "MobileSMS", "VoiceMemos"}},
}
TARGET = DEVICES["iPhone1,1"]
TARGET_ROOTFS = None   # --target-rootfs: the device's own extracted root filesystem (its plist comes from there)
VOT_APP = "System/Library/CoreServices/VoiceOverTouch.app"
# Touch Typing: the keys of the typing-mode strings (the iPad's 3.2 VOTLocalizedStrings). Their
# text is never in this repository; tt_strings() reads it from the user's own iPad firmware.
TT_KEYS = ("TypingModeStandard", "TypingModeTouchTyping", "search.rotor.typing.mode")
TT_MARKER = b"TypingModeTouchTyping\0"   # in a vot built with VOT2G_TOUCH_TYPING=1
# Which typing modes a vot has: its C string "VOT2G typing modes: standard[ touch][ direct]".
TT_MODES_MARKER = re.compile(rb"VOT2G typing modes: ([a-z ]+)\0")
# VOT2G's own typing mode (not on the iPad): Direct Touch Typing, named as later iOS versions name it
# (Stephen's wording). No translation is known, so every language gets this English text.
TT_VOT2G_STRINGS = {"TypingModeDirectTouchTyping": "Direct Touch Typing"}
# Direct Touch Typing alone needs no iPad firmware: without it, the rotor item and Standard typing are
# spoken with VOT2G's own English words (with it, the iPad's, translated into its 9 languages).
TT_DIRECT_KEYS = ("TypingModeStandard", "search.rotor.typing.mode")
TT_VOT2G_FALLBACK = {"TypingModeStandard": "Standard typing", "search.rotor.typing.mode": "Typing mode"}
# SecureCharacter (the iPad's 3.2 secure-field sound): vot plays this sound, which only the iPad's
# firmware has (sc_sound() takes it from there), for the announcement UIKit.axbundle sends. A vot built
# with VOT2G_SECURE_CHARACTER=1 has the sound's path, the bundle the announcement's value.
SC_SOUND = VOT_APP + "/Sounds/SecureCharacter.aiff"
UIKIT_AX = AXB + "/UIKit.axbundle/UIKit"
SC_VOT_MARKER = b"Sounds/SecureCharacter.aiff\0"
SC_UIKIT_MARKER = b"AXAnnouncementTypeSecureTextEntrySound\0"
# Piezo earcons (the iPod touch 1G add-on, VOT2G_PIEZO_EARCONS=1): vot reads VOT2G's own buzzer dictionary
# (scripts/earcons/make_earcons.py made it; no Apple data) from its app folder. A vot built with them
# holds the buzzer's property key.
PZ_DICT = VOT_APP + "/VoiceOverBuzzToneSequences.plist"
PZ_SOURCE = "scripts/earcons/VoiceOverBuzzToneSequences.plist"
PZ_VOT_MARKER = b"hertz_millisecs\0"
PZ_DEVICES = ("iPod1,1",)
# The first-boot job (--triple-click, --voiceover-on): VOT2G's own program and its launchd plist.
FB_EXE = "System/Library/VOT2G/vot2g-firstboot"
FB_PLIST = "System/Library/LaunchDaemons/com.vot2g.firstboot.plist"
FB_LABEL = "com.vot2g.firstboot"
FB_COMPONENT = "first-boot job"
# Zoom (--zoom yes): ZoomTouch.bundle, and AccessibilitySettings built with the Zoom row (-DVO2G_HIDE_ZOOM=0).
# Both executables come from build/zoom/ (scripts/vot2g/build_zoom.sh), which stage/rootfs never holds; in
# the build stamp they are listed under ZOOM_STAMP_PREFIX + their phone path.
ZT_BUNDLE = "System/Library/SpringBoardPlugins/ZoomTouch.bundle"
ZT_EXE = ZT_BUNDLE + "/ZoomTouch"
AS_EXE = "System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"
ZOOM_MARKER = b"VOT2G Zoom row: shown\0"   # in an AccessibilitySettings built with the Zoom row
ZOOM_STAMP_PREFIX = "zoom:"
# Voice Control (--voice-control yes): the 3GS's VoiceServices and recognition plug-ins, translated, from
# build/voicecontrol/rootfs (scripts/vot2g/build_voicecontrol.sh), listed in the build stamp under VC_STAMP_PREFIX.
VS_FW = "System/Library/PrivateFrameworks/VoiceServices.framework"
VS_EXE = VS_FW + "/VoiceServices"
VC_PLUGINS = "System/Library/VoiceServices/PlugIns"
VC_PLUGIN_EXES = {"Base": VC_PLUGINS + "/Base.vsplugin/Base", "iPod": VC_PLUGINS + "/iPod.vsplugin/iPod",
                  "VoiceDial": VC_PLUGINS + "/VoiceDial.vsplugin/VoiceDial"}
VC_REC = "RecognitionResources/Express/"      # <locale>.bin, inside VS_FW
VC_JIBBLER = "System/Library/CoreServices/SpringBoard.app"   # <lang>.lproj/Jibbler.strings, from vot/voicecontrol/3gs
VC_STAMP_PREFIX = "voicecontrol:"
VC_CAPABILITY = "voice-control"
N72AP = "System/Library/CoreServices/SpringBoard.app/N72AP.plist"
MODELS = {"iPhone1,1": "iPhone1,1", "iPhone1,2": "iPhone1,1", "iPod1,1": "iPod1,1", "iPod2,1": "iPod1,1"}  # -> --device


def vc_files(root, model):
    """{phone path: file in build/voicecontrol/rootfs} of the Voice Control executables for this model."""
    r = os.path.join(root, "build", "voicecontrol", "rootfs")
    names = ["Base", "iPod"] + (["VoiceDial"] if model.startswith("iPhone") else [])
    out = {VS_EXE: os.path.join(r, VS_EXE)}
    for n in names:
        out[VC_PLUGIN_EXES[n]] = os.path.join(r, VC_PLUGIN_EXES[n])
    return out


def vc_all_files(root):
    r = os.path.join(root, "build", "voicecontrol", "rootfs")
    return {d: os.path.join(r, d) for d in [VS_EXE] + sorted(VC_PLUGIN_EXES.values())}


def zoom_files(root):
    """{phone path: file in build/zoom} of the two Zoom executables (build/ is never committed)."""
    z = os.path.join(root, "build", "zoom")
    return {ZT_EXE: os.path.join(z, "ZoomTouch.bundle", "ZoomTouch"),
            AS_EXE: os.path.join(z, "AccessibilitySettings.bundle", "AccessibilitySettings")}


def firstboot_exe(root):
    """Where scripts/vot2g/build_firstboot.sh puts the job (build/ is never committed)."""
    return os.path.join(root, "build", "firstboot", "vot2g-firstboot")


def firstboot_plist(triple_click, voiceover_on):
    """The job's launchd plist: run once at every boot (RunAtLoad, no KeepAlive), as root (no UserName;
    the job itself becomes mobile for the preferences), with the choices as arguments. XML, sorted."""
    args = ["/" + FB_EXE]
    if triple_click:
        args.append("--triple-click")
    if voiceover_on:
        args.append("--voiceover-on")
    return plistlib.dumps({"Label": FB_LABEL, "ProgramArguments": args, "RunAtLoad": True},
                          fmt=plistlib.FMT_XML, sort_keys=True)


class Component:
    """A firmware directory (bundle) or single file, plus the VOT2G executables that replace
    Apple's binaries inside it."""

    def __init__(self, path, exes=(), kind="bundle", skip_dirs=(), note=""):
        self.path = path          # relative to the 3GS rootfs (and to the 2G's / once installed)
        self.exes = list(exes)    # relative to self.path; taken from stage/rootfs, not firmware
        self.kind = kind          # "bundle" (directory), "file" (Apple file), "exe" (VOT2G file)
        self.skip_dirs = list(skip_dirs)
        self.note = note


def components(stage_root):
    """The full VOT2G component list. Accessibility bundles follow what is built in stage/rootfs,
    so a bundle appears here exactly when its armv6 executable exists."""
    comps = [
        Component("usr/lib/libAccessibility.dylib", kind="exe", note="M1.1"),
        Component("System/Library/PrivateFrameworks/AXRuntime.framework", ["AXRuntime"], note="M1.3"),
        Component("System/Library/PrivateFrameworks/ScreenReaderCore.framework", ["ScreenReaderCore"], note="M1.2"),
        Component("System/Library/PrivateFrameworks/UIAccessibility.framework", ["UIAccessibility"], note="M3"),
        # VoiceServices: the speech half only. RecognitionResources/ (Voice Control, 5.4 MB) is
        # not ported (VSRecognitionStubs.c), so it stays out of the payload.
        Component("System/Library/PrivateFrameworks/VoiceServices.framework",
                  ["VoiceServices", "Support/voiced"], skip_dirs=["RecognitionResources"],
                  note="M2: TTSResources/<locale>/ are the Vocalizer voices"),
        Component("System/Library/CoreServices/VoiceOverTouch.app", ["vot"], note="M4/M5"),
        Component("System/Library/PreferenceBundles/AccessibilitySettings.bundle", ["AccessibilitySettings"], note="M3"),
        Component(AXB + "/AccessibilitySettingsLoader.bundle", ["AccessibilitySettingsLoader"], note="M3"),
    ]
    stage_axb = os.path.join(stage_root, AXB)
    names = []
    if os.path.isdir(stage_axb):
        for d in os.listdir(stage_axb):
            if d.endswith(".axbundle"):
                b = d[: -len(".axbundle")]
                if b not in SKIP_AXBUNDLES and b not in TARGET["skip_axbundles"] and os.path.isfile(os.path.join(stage_axb, d, b)):
                    names.append(b)
    for b in sorted(names, key=str.lower):
        comps.append(Component(AXB + "/" + b + ".axbundle", [b], note="M5/M6"))
    comps += [
        Component("System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist", kind="file", note="M3"),
        Component("System/Library/LaunchDaemons/com.apple.voiced.plist", kind="file", note="M2"),
        Component(TARGET["plist"], kind="file",
                  note="patched: capabilities/accessibility = true (Settings shows the Accessibility pane)"),
    ]
    return comps


def parse_filter(value, always):
    if value is None or value == "all":
        return None
    keep = {v.strip().replace(".lproj", "") for v in value.split(",") if v.strip()}
    keep |= set(always)
    return keep


def lproj_of(relpath):
    for part in relpath.split("/"):
        if part.endswith(".lproj"):
            return part[: -len(".lproj")]
    return None


def tts_of(comp_path, relpath):
    if not comp_path.endswith("VoiceServices.framework"):
        return None
    parts = relpath.split("/")
    if len(parts) >= 3 and parts[0] == "TTSResources":
        return parts[1]
    return None


class Entry:
    def __init__(self, dest, src=None, data=None, mode=0o644, origin="apple", component="", lang=None, tts=None,
                 stamp_key=None):
        self.dest = dest          # path on the phone, relative to /
        self.stamp_key = stamp_key or dest   # its line in the build stamp (Zoom's: ZOOM_STAMP_PREFIX + dest)
        self.src = src            # file to read, or None when data is given
        self.data = data
        self.mode = mode
        self.origin = origin      # "apple" (from the user's firmware) or "vot2g" (our build)
        self.component = component
        self.lang = lang
        self.tts = tts

    def size(self):
        return len(self.data) if self.data is not None else os.path.getsize(self.src)


def is_armv6_macho(path):
    """True when path is a thin 32-bit ARM (armv6) Mach-O with an LC_CODE_SIGNATURE."""
    try:
        with open(path, "rb") as f:
            hdr = f.read(28)
            if len(hdr) < 28:
                return False, "too short"
            magic, cputype, cpusub, _ftype, ncmds, sizeofcmds, _flags = struct.unpack("<7I", hdr)
            if magic != 0xFEEDFACE:
                return False, "not a thin 32-bit Mach-O (magic 0x%08x)" % magic
            if cputype != 12 or (cpusub & 0x00FFFFFF) != 6:
                return False, "not armv6 (cputype %d, subtype %d)" % (cputype, cpusub & 0x00FFFFFF)
            cmds = f.read(sizeofcmds)
        off = 0
        for _ in range(ncmds):
            cmd, size = struct.unpack_from("<2I", cmds, off)
            if cmd == 0x1D:  # LC_CODE_SIGNATURE
                return True, "armv6, signed"
            off += size
        return False, "armv6 but not signed (run ldid -S)"
    except OSError as e:
        return False, str(e)


def patched_plist(src, keys):
    """The SpringBoard plist with these capabilities set to true (Voice Control's)."""
    with open(src, "rb") as f:
        pl = plistlib.load(f)
    caps = pl.setdefault("capabilities", {})
    for k in keys:
        caps[k] = True
    return plistlib.dumps(pl, fmt=plistlib.FMT_BINARY)


def patched_m68ap(src):
    with open(src, "rb") as f:
        pl = plistlib.load(f)
    caps = pl.setdefault("capabilities", {})
    caps["accessibility"] = True
    return plistlib.dumps(pl, fmt=plistlib.FMT_BINARY)


def typing_modes_built(stage_root):
    """The typing modes of the staged vot ({"standard", "touch", "direct"} or a part), None without."""
    path = os.path.join(stage_root, VOT_APP, "vot")
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError:
        return None
    m = TT_MODES_MARKER.search(data)
    if m:
        return set(m.group(1).decode().split())
    return {"standard", "touch"} if TT_MARKER in data else None   # a vot from before the marker


def vot_has_touch_typing(stage_root):
    return typing_modes_built(stage_root) is not None


def has_marker(path, marker):
    try:
        with open(path, "rb") as f:
            return marker in f.read()
    except OSError:
        return False


def secure_character_built(stage_root):
    """(vot has SecureCharacter, UIKit.axbundle has SecureCharacter) for the staged binaries."""
    return (has_marker(os.path.join(stage_root, VOT_APP, "vot"), SC_VOT_MARKER),
            has_marker(os.path.join(stage_root, UIKIT_AX), SC_UIKIT_MARKER))


def tt_strings(ipad_app):
    """{lproj name: {key: text}} for the three typing-mode keys, from the iPad's VoiceOverTouch.app."""
    out = {}
    if not os.path.isdir(ipad_app):
        return out
    for d in sorted(os.listdir(ipad_app)):
        f = os.path.join(ipad_app, d, "VOTLocalizedStrings.strings")
        if d.endswith(".lproj") and os.path.isfile(f):
            with open(f, "rb") as fh:
                table = plistlib.load(fh)
            got = {k: table[k] for k in TT_KEYS if isinstance(table.get(k), str)}
            if got:
                out[d[: -len(".lproj")]] = got
    return out


def with_tt_strings(src, lang, tt):
    """The 3GS VOTLocalizedStrings.strings at src plus the typing-mode strings: lang's own where
    the iPad translates them, else the English in tt (the iPad's, or VOT2G's for Direct Touch Typing
    alone), plus tt["_vot2g"] (VOT2G's own strings, the same in every language). An existing entry is
    never changed. Binary plist, like the original."""
    with open(src, "rb") as f:
        table = plistlib.load(f)
    english = tt["English"]
    own = tt.get(lang, {})
    for k in english:
        table.setdefault(k, own.get(k, english[k]))
    for k, text in tt.get("_vot2g", {}).items():
        table.setdefault(k, text)
    return plistlib.dumps(table, fmt=plistlib.FMT_BINARY)


def plan(rootfs, stage_root, lproj_keep, tts_keep, need_rootfs=True, tt=None, sc_sound=None, pz_dict=None,
         firstboot=None, zoom=None, vc=None):
    """Every file of the payload, in no particular order. Raises SystemExit with a clear message
    when a required source is missing. sc_sound: SecureCharacter's sound, from the iPad firmware.
    pz_dict: the piezo earcons' dictionary (VOT2G's own), for the iPod touch 1G add-on.
    firstboot: None, or (the built job, triple_click, voiceover_on). zoom: None, or zoom_files().
    vc: None, or vc_option()'s dict (Voice Control)."""
    entries, missing = [], []
    if pz_dict is not None:
        entries.append(Entry(PZ_DICT, pz_dict, origin="vot2g", component=VOT_APP))
    if sc_sound is not None:
        entries.append(Entry(SC_SOUND, sc_sound, component=VOT_APP))
    if firstboot is not None:
        exe, triple_click, voiceover_on = firstboot
        if os.path.isfile(exe):
            entries.append(Entry(FB_EXE, exe, mode=0o755, origin="vot2g", component=FB_COMPONENT))
        else:
            missing.append("VOT2G build: %s (scripts/vot2g/build_firstboot.sh)" % exe)
        entries.append(Entry(FB_PLIST, data=firstboot_plist(triple_click, voiceover_on), mode=0o644,
                             origin="vot2g-data", component=FB_COMPONENT))
    comps = components(stage_root)
    if zoom is not None:
        comps.append(Component(ZT_BUNDLE, ["ZoomTouch"], note="Zoom: translated from the 3GS"))
    over = dict(zoom or {})   # phone path -> VOT2G file from build/ instead of stage/rootfs
    stamp_prefix = {d: ZOOM_STAMP_PREFIX for d in (zoom or {})}
    if vc is not None:
        for comp in comps:
            if comp.path == VS_FW:
                comp.skip_dirs = []   # RecognitionResources/ too (its locales filtered below)
        exes = [d[len(VC_PLUGINS) + 1:] for d in sorted(vc["files"]) if d.startswith(VC_PLUGINS + "/")]
        skip = [] if "VoiceDial.vsplugin/VoiceDial" in exes else ["VoiceDial.vsplugin"]
        comps.append(Component(VC_PLUGINS, exes, skip_dirs=skip, note="Voice Control: plug-ins translated from the 3GS"))
        over.update(vc["files"])
        stamp_prefix.update({d: VC_STAMP_PREFIX for d in vc["files"]})
        jroot = os.path.join(vc["fw"], "3gs", VC_JIBBLER)
        for d in sorted(os.listdir(jroot)) if os.path.isdir(jroot) else []:
            f = os.path.join(jroot, d, "Jibbler.strings")
            lang = d[: -len(".lproj")] if d.endswith(".lproj") else None
            if lang and os.path.isfile(f) and (lproj_keep is None or lang in lproj_keep):
                entries.append(Entry(VC_JIBBLER + "/" + d + "/Jibbler.strings", f, component=VC_JIBBLER, lang=lang))
        if not any(e.dest.startswith(VC_JIBBLER + "/") for e in entries):
            missing.append("firmware: %s/<lang>.lproj/Jibbler.strings (scripts/vot2g/firmware.sh --voice-control)" % jroot)
    for comp in comps:
        if comp.kind == "exe":
            src = os.path.join(stage_root, comp.path)
            if os.path.isfile(src):
                entries.append(Entry(comp.path, src, mode=0o755, origin="vot2g", component=comp.path))
            else:
                missing.append("VOT2G build: stage/rootfs/" + comp.path)
            continue
        if comp.kind == "file":
            src = os.path.join(rootfs, comp.path) if rootfs else None
            if comp.path == TARGET["plist"] and TARGET_ROOTFS:
                src = os.path.join(TARGET_ROOTFS, comp.path)
            if not src or not os.path.isfile(src):
                missing.append("firmware: " + comp.path)
                continue
            if comp.path == TARGET["plist"] and vc is not None and vc["plist"] == comp.path:
                entries.append(Entry(comp.path, data=patched_plist(src, ["accessibility", VC_CAPABILITY]), component=comp.path))
            elif comp.path == TARGET["plist"]:
                entries.append(Entry(comp.path, data=patched_m68ap(src), component=comp.path))
            else:
                entries.append(Entry(comp.path, src, component=comp.path))
            continue
        # bundle
        for exe in comp.exes:
            dest = comp.path + "/" + exe
            if dest in over:
                src = over[dest]
                if os.path.isfile(src):
                    entries.append(Entry(dest, src, mode=0o755, origin="vot2g", component=comp.path,
                                         stamp_key=stamp_prefix[dest] + dest))
                else:
                    missing.append("VOT2G build: %s (scripts/vot2g/%s)" % (
                        src, "build_zoom.sh" if stamp_prefix[dest] == ZOOM_STAMP_PREFIX else "build_voicecontrol.sh"))
                continue
            src = os.path.join(stage_root, comp.path, exe)
            if os.path.isfile(src):
                entries.append(Entry(dest, src, mode=0o755, origin="vot2g", component=comp.path))
            else:
                missing.append("VOT2G build: stage/rootfs/" + comp.path + "/" + exe)
        fw_dir = os.path.join(rootfs, comp.path) if rootfs else None
        if not fw_dir or not os.path.isdir(fw_dir):
            missing.append("firmware: " + comp.path + "/")
            continue
        for dirpath, dirnames, filenames in os.walk(fw_dir):
            rel_dir = os.path.relpath(dirpath, fw_dir)
            rel_dir = "" if rel_dir == "." else rel_dir.replace(os.sep, "/")
            if rel_dir == "":
                dirnames[:] = [d for d in dirnames if d not in comp.skip_dirs]
            dirnames.sort()
            for fn in sorted(filenames):
                rel = (rel_dir + "/" + fn) if rel_dir else fn
                if rel in comp.exes or fn == ".DS_Store" or fn.startswith("._"):
                    continue
                src = os.path.join(dirpath, fn)
                if os.path.islink(src) or not os.path.isfile(src):
                    continue
                lang, tts = lproj_of(rel), tts_of(comp.path, rel)
                if lang is not None and lproj_keep is not None and lang not in lproj_keep:
                    continue
                if tts is not None and tts_keep is not None and tts not in tts_keep:
                    continue
                if vc is not None and comp.path == VS_FW and rel.startswith(VC_REC) and rel.endswith(".bin") \
                        and tts_keep is not None and rel[len(VC_REC):-len(".bin")] not in tts_keep:
                    continue   # recognition data of a language whose voice is left out
                if tt is not None and comp.path == VOT_APP and lang is not None and fn == "VOTLocalizedStrings.strings":
                    entries.append(Entry(comp.path + "/" + rel, data=with_tt_strings(src, lang, tt),
                                         component=comp.path, lang=lang))
                    continue
                if sc_sound is not None and comp.path + "/" + rel == SC_SOUND:
                    continue   # (no 3.1.3 firmware has it; the iPad's is already in the list)
                entries.append(Entry(comp.path + "/" + rel, src, component=comp.path, lang=lang, tts=tts))
    if vc is not None and vc["plist"] != TARGET["plist"]:
        # the iPod touch 2G: "voice-control" in its own N72AP (which includes N45AP), from its own firmware
        src = os.path.join(TARGET_ROOTFS, vc["plist"]) if TARGET_ROOTFS else None
        if src and os.path.isfile(src):
            entries.append(Entry(vc["plist"], data=patched_plist(src, [VC_CAPABILITY]), component=vc["plist"]))
        else:
            missing.append("firmware: %s from the device's own root filesystem (--target-rootfs)" % vc["plist"])
    if missing and need_rootfs:
        msg = ["the payload is incomplete; missing:"] + ["  " + m for m in missing]
        msg.append("Firmware paths come from scripts/vot2g/firmware.sh (extract); VOT2G builds from "
                   "source by scripts/vot2g/build_all.sh.")
        raise SystemExit("\n".join(msg))
    return entries, missing


def language_of(dest):
    """The language or voice a payload file belongs to, or None for every file of English or of no language.
    The rule plan()'s filters apply (--lproj, --tts, and for Voice Control the recognition data of the voices
    kept), so the payload without these files is exactly the one --english-only builds."""
    for part in dest.split("/"):
        if part.endswith(".lproj"):
            lang = part[: -len(".lproj")]
            return None if lang == "English" else lang
    if dest.startswith(VS_FW + "/"):
        rel = dest[len(VS_FW) + 1:]
        parts = rel.split("/")
        if len(parts) >= 3 and parts[0] == "TTSResources" and parts[1] not in ("common", "en-US"):
            return parts[1]
        if rel.startswith(VC_REC) and rel.endswith(".bin") and rel[len(VC_REC):-len(".bin")] not in ("common", "en-US"):
            return rel[len(VC_REC):-len(".bin")]
    return None


def tar_bytes(n):
    return 512 + (n + 511) // 512 * 512


def blocks4k(n):
    return max(1, (n + 4095) // 4096) * 4096 if n else 0


def mib(n):
    return "%.2f MiB" % (n / 1048576.0)


def cmd_report(args, entries):
    by_comp, by_lang, by_tts = {}, {}, {}
    tot = {"apple": 0, "vot2g": 0, "vot2g-data": 0}
    tot_tar = 1024
    tot_4k = 0
    dirs = set()
    for e in entries:
        n = e.size()
        tot[e.origin] += n
        tot_tar += tar_bytes(n)
        tot_4k += blocks4k(n)
        by_comp.setdefault(e.component, [0, 0])
        by_comp[e.component][0] += n
        by_comp[e.component][1] += 1
        if e.lang:
            by_lang[e.lang] = by_lang.get(e.lang, 0) + n
        if e.tts:
            by_tts[e.tts] = by_tts.get(e.tts, 0) + n
        d = os.path.dirname(e.dest)
        while d and d not in dirs:
            dirs.add(d)
            d = os.path.dirname(d)
    tot_tar += 512 * len(dirs)
    print("VOT2G payload: %d files in %d directories" % (len(entries), len(dirs)))
    print("  VOT2G armv6 builds:          %12d bytes (%s)" % (tot["vot2g"], mib(tot["vot2g"])))
    if tot["vot2g-data"]:
        print("  VOT2G-written files:         %12d bytes (%s)" % (tot["vot2g-data"], mib(tot["vot2g-data"])))
    print("  Apple resources (firmware):  %12d bytes (%s)" % (tot["apple"], mib(tot["apple"])))
    total = sum(tot.values())
    print("  file bytes total:            %12d bytes (%s)" % (total, mib(total)))
    print("  tar size:                    %12d bytes (%s)" % (tot_tar, mib(tot_tar)))
    print("  on HFS+ at 4 KiB blocks:     %12d bytes (%s, files only; directories add a little)" % (tot_4k, mib(tot_4k)))
    lsum = sum(by_lang.values())
    print("  .lproj folders (%d languages): %d bytes (%s); English.lproj alone %d bytes"
          % (len(by_lang), lsum, mib(lsum), by_lang.get("English", 0)))
    tsum = sum(by_tts.values())
    print("  TTSResources voices (%d folders incl. common): %d bytes (%s); common + en-US %d bytes"
          % (len(by_tts), tsum, mib(tsum), by_tts.get("common", 0) + by_tts.get("en-US", 0)))
    if args.verbose:
        print("\nPer component (bytes, files):")
        for c in sorted(by_comp):
            print("  %10d %5d  %s" % (by_comp[c][0], by_comp[c][1], c))
        print("\nPer TTS voice folder:")
        for t in sorted(by_tts):
            print("  %10d  %s" % (by_tts[t], t))
        print("\nPer .lproj language:")
        for l in sorted(by_lang):
            print("  %10d  %s.lproj" % (by_lang[l], l))


def cmd_stage(args, entries):
    n = 0
    for e in entries:
        if e.origin != "apple":
            continue
        dest = os.path.join(args.stage, e.dest)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        data = e.data if e.data is not None else open(e.src, "rb").read()
        if os.path.isfile(dest):
            with open(dest, "rb") as f:
                if f.read() == data:
                    continue
        with open(dest, "wb") as f:
            f.write(data)
        os.chmod(dest, e.mode)
        n += 1
    print("staged %d Apple resource files into %s (%d already up to date)"
          % (n, args.stage, sum(1 for e in entries if e.origin == "apple") - n))


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def vot2g_executables(stage_root):
    """(phone path, file in stage/rootfs) of every VOT2G executable in the payload."""
    out = []
    for comp in components(stage_root):
        if comp.kind == "exe":
            out.append((comp.path, os.path.join(stage_root, comp.path)))
        elif comp.kind == "bundle":
            for exe in comp.exes:
                out.append((comp.path + "/" + exe, os.path.join(stage_root, comp.path, exe)))
    return out


def cmd_stamp(args):
    """VOT2G's binaries are never shipped prebuilt: after scripts/vot2g/build_all.sh, every
    executable must have been written by that run; their hashes go into the stamp tar requires."""
    if not args.newer_than or not args.out:
        raise SystemExit("stamp needs --newer-than FILE and --out FILE")
    since = os.path.getmtime(args.newer_than)
    lines, bad = [], []
    # The first-boot job is built every time (scripts/vot2g/build_all.sh), so a payload with
    # --triple-click or --voiceover-on needs no other build; without them it is not packed.
    for dest, src in vot2g_executables(args.stage) + [(FB_EXE, firstboot_exe(args.root))]:
        if not os.path.isfile(src):
            bad.append("%s: missing" % dest)
            continue
        ok, why = is_armv6_macho(src)
        if not ok:
            bad.append("%s: %s" % (dest, why))
        elif os.path.getmtime(src) < since:
            bad.append("%s: not rebuilt by this build (older than %s)" % (dest, args.newer_than))
        else:
            lines.append("%s  %s" % (sha256_of(src), dest))
    # Zoom's two executables (scripts/vot2g/build_zoom.sh) only when this build made them: a payload with
    # --zoom yes needs them stamped; without it they are not packed, and an older pair is simply left out.
    for dest, src in sorted(zoom_files(args.root).items()):
        if os.path.isfile(src) and os.path.getmtime(src) >= since:
            ok, why = is_armv6_macho(src)
            if not ok:
                bad.append("%s (Zoom): %s" % (dest, why))
            else:
                lines.append("%s  %s%s" % (sha256_of(src), ZOOM_STAMP_PREFIX, dest))
    # Voice Control's executables (scripts/vot2g/build_voicecontrol.sh) likewise, only when this build made them.
    for dest, src in sorted(vc_all_files(args.root).items()):
        if os.path.isfile(src) and os.path.getmtime(src) >= since:
            ok, why = is_armv6_macho(src)
            if not ok:
                bad.append("%s (Voice Control): %s" % (dest, why))
            else:
                lines.append("%s  %s%s" % (sha256_of(src), VC_STAMP_PREFIX, dest))
    if bad:
        raise SystemExit("not stamped:\n  " + "\n  ".join(bad))
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w") as f:
        f.write("# VOT2G executables built from source by scripts/vot2g/build_all.sh; payload.py tar packs only these.\n")
        f.write("\n".join(sorted(lines, key=lambda l: l.split("  ", 1)[1])) + "\n")
    print("stamped %d VOT2G executables, all built by this run: %s" % (len(lines), args.out))


# The public repository packs only binaries built from source on the user's machine (the build
# stamp). The private repository may also pack the committed prebuilt ones when no stamp exists.
REQUIRE_STAMP = True


class _HfsUntarTarInfo(tarfile.TarInfo):
    """GNU-format TarInfo that emits GNU LongLink ('L'/'K') at >= 100 bytes.

    xpwn's hfs_untar uses header.name directly as a NUL-terminated C string,
    so an exactly 100-byte name (no NUL in header[0:100]) runs into the mode
    field ('0000644'/'0000755'). TarInfo.tobuf() calls get_info() first
    (appending '/' to DIRTYPE), so checking >= LENGTH_NAME here covers both
    100-byte file paths and 99-byte directory paths.
    """

    def create_gnu_header(self, info, encoding, errors):
        info["magic"] = tarfile.GNU_MAGIC
        buf = b""
        if len(info["linkname"].encode(encoding, errors)) >= tarfile.LENGTH_LINK:
            buf += self._create_gnu_long_header(
                info["linkname"], tarfile.GNUTYPE_LONGLINK, encoding, errors
            )
        if len(info["name"].encode(encoding, errors)) >= tarfile.LENGTH_NAME:
            buf += self._create_gnu_long_header(
                info["name"], tarfile.GNUTYPE_LONGNAME, encoding, errors
            )
        return buf + self._create_header(info, tarfile.GNU_FORMAT, encoding, errors)


def _verify_hfs_untar_headers(tar_path):
    """Verify every header without a GNU 'L'/'K' record has a NUL-terminated name/linkname."""
    has_long_name = False
    has_long_link = False
    with open(tar_path, "rb") as f:
        while True:
            hdr = f.read(512)
            if not hdr:
                break
            if len(hdr) != 512:
                raise SystemExit("internal error: truncated tar header in %s" % tar_path)
            if hdr == b"\0" * 512:
                break
            if hdr[124] & 0x80:
                entry_size = int.from_bytes(bytes([hdr[124] & 0x7F]) + hdr[125:136], "big")
            else:
                raw_size = hdr[124:136].rstrip(b"\0 ")
                entry_size = int(raw_size, 8) if raw_size else 0
            typ = hdr[156:157]
            padded = ((entry_size + 511) // 512) * 512
            if typ in (b"L", b"K"):
                payload = f.read(padded)
                if len(payload) != padded:
                    raise SystemExit("internal error: truncated GNU long header payload in %s" % tar_path)
                if entry_size == 0 or payload[entry_size - 1:entry_size] != b"\0":
                    raise SystemExit("internal error: GNU %r payload lacks trailing NUL in %s" % (typ, tar_path))
                if typ == b"L":
                    has_long_name = True
                else:
                    has_long_link = True
            else:
                if not has_long_name and b"\0" not in hdr[0:100]:
                    raise SystemExit("internal error: unterminated 100-byte name in %s: %r" % (tar_path, hdr[0:100]))
                if not has_long_link and b"\0" not in hdr[157:257]:
                    raise SystemExit("internal error: unterminated 100-byte linkname in %s" % tar_path)
                has_long_name = False
                has_long_link = False
                if padded:
                    f.seek(padded, os.SEEK_CUR)


def cmd_tar(args, entries):
    bad = []
    stamp = None
    if os.path.isfile(args.stamp):
        stamp = {}
        for line in open(args.stamp):
            if line.strip() and not line.startswith("#"):
                h, dest = line.rstrip("\n").split("  ", 1)
                stamp[dest] = h
    elif REQUIRE_STAMP or args.require_stamp:
        raise SystemExit("refusing to pack: no build stamp at %s. VOT2G's binaries are only packed after "
                         "they are built from source here (scripts/vot2g/build_all.sh, or bootstrap.sh)." % args.stamp)
    else:
        print("note: no build stamp; packing the binaries in %s as they are (prebuilt)" % args.stage)
    for e in entries:
        if e.origin == "vot2g" and e.mode & 0o111:   # VOT2G's executables (its data files, the piezo dictionary, are not)
            ok, why = is_armv6_macho(e.src)
            if not ok:
                bad.append("%s: %s" % (e.dest, why))
            elif stamp is not None and stamp.get(e.stamp_key) != sha256_of(e.src):
                bad.append("%s: not the binary scripts/vot2g/build_all.sh built (rebuild)" % e.dest)
    if bad:
        raise SystemExit("refusing to pack:\n  " + "\n  ".join(bad))
    write_tar(args.out, entries, int(args.mtime))


def write_tar(out, entries, mtime):
    """The payload tar for these entries, with every parent folder, as described at the top; returns its
    folders (tar and split write through here, so the same files make the same bytes)."""
    dirs = set()
    for e in entries:
        d = os.path.dirname(e.dest)
        while d:
            dirs.add(d)
            d = os.path.dirname(d)
    out = os.path.abspath(out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    tmp = out + ".part"

    def info(name, typ, mode, size=0):
        ti = _HfsUntarTarInfo(name)
        ti.type = typ
        ti.mode = mode
        ti.uid = ti.gid = 0
        ti.uname, ti.gname = "root", "wheel"
        ti.mtime = mtime
        ti.size = size
        return ti

    with tarfile.open(tmp, "w", format=tarfile.GNU_FORMAT) as tf:
        # Parents before children: sort by path depth, then name.
        for d in sorted(dirs, key=lambda p: (p.count("/"), p)):
            tf.addfile(info(d, tarfile.DIRTYPE, 0o755))
        for e in sorted(entries, key=lambda x: x.dest):
            data = e.data if e.data is not None else open(e.src, "rb").read()
            tf.addfile(info(e.dest, tarfile.REGTYPE, e.mode, len(data)), io.BytesIO(data))
    os.replace(tmp, out)
    # Self-check: every member is a plain ustar/GNU record (no pax), owned by root:wheel,
    # matches the expected directory/file set, and has NUL-terminated short names/linknames.
    expected_names = dirs | {e.dest for e in entries}
    with tarfile.open(out, "r") as tf:
        members = tf.getmembers()
        if any(m.pax_headers for m in members):
            raise SystemExit("internal error: pax headers in %s" % out)
        if any(m.uid or m.gid for m in members):
            raise SystemExit("internal error: non-root owner in %s" % out)
        if len(members) != len(dirs) + len(entries) or {m.name for m in members} != expected_names:
            raise SystemExit("internal error: tar member mismatch in %s" % out)
    _verify_hfs_untar_headers(out)
    size = os.path.getsize(out)
    print("wrote %s: %d entries (%d directories, %d files), %d bytes (%s)"
          % (out, len(members), len(dirs), len(entries), size, mib(size)))
    return dirs


def read_payload(path):
    """(files {name: (mode, data)}, folders, mtime) of a payload tar: regular files and folders only, one mtime."""
    files, dirs, mtimes = {}, set(), set()
    with tarfile.open(path, "r") as tf:
        for m in tf.getmembers():
            mtimes.add(m.mtime)
            if m.isdir():
                dirs.add(m.name)
            elif m.isreg():
                if m.name in files:
                    raise SystemExit("%s: %s is in it twice; not a VOT2G payload tar" % (path, m.name))
                files[m.name] = (m.mode, tf.extractfile(m).read())
            else:
                raise SystemExit("%s: %s is neither a file nor a folder; not a VOT2G payload tar" % (path, m.name))
    if len(mtimes) > 1:
        raise SystemExit("%s: its entries do not share one time; not a VOT2G payload tar" % path)
    return files, dirs, (mtimes.pop() if mtimes else 0)


def cmd_split(args):
    """The payload in two for setup.sh's two-stage restore (see "Two stages" at the top), then checks that
    the two parts together are the payload, with nothing left out or in both."""
    if not args.tar or not args.english_out or not args.languages_out:
        raise SystemExit("split needs --tar FILE, --english-out FILE and --languages-out FILE")
    files, dirs, mtime = read_payload(args.tar)
    english = sorted(n for n in files if language_of(n) is None)
    other = sorted(n for n in files if language_of(n) is not None)
    if os.path.lexists(args.languages_out):
        os.remove(args.languages_out)
    if not other:
        print("%s has English only (%d files), so there is nothing to split; it goes into an IPSW whole." % (args.tar, len(files)))
        return
    def entries(names):
        return [Entry(n, data=files[n][1], mode=files[n][0], origin="split") for n in names]
    write_tar(args.english_out, entries(english), mtime)
    write_tar(args.languages_out, entries(other), mtime)
    # The check: the parts together are the payload, file for file and byte for byte, and no file is in both.
    e_files, e_dirs, _ = read_payload(args.english_out)
    l_files, l_dirs, _ = read_payload(args.languages_out)
    problems = []
    both = set(e_files) & set(l_files)
    if both:
        problems.append("%d files are in both parts, for example %s" % (len(both), sorted(both)[0]))
    if set(e_files) | set(l_files) != set(files):
        problems.append("the parts together do not have the payload's files")
    for n, v in list(e_files.items()) + list(l_files.items()):
        if files.get(n) != v:
            problems.append("%s differs from the payload's" % n)
            break
    if e_dirs | l_dirs != dirs:
        problems.append("the parts together do not have the payload's folders")
    if any(language_of(n) is not None for n in e_files) or any(language_of(n) is None for n in l_files):
        problems.append("a file is in the wrong part")
    if problems:
        os.remove(args.english_out)
        os.remove(args.languages_out)
        raise SystemExit("split went wrong, so both parts were removed: " + "; ".join(problems))
    langs = sorted({language_of(n) for n in other})
    e_bytes = sum(len(files[n][1]) for n in english)
    l_bytes = sum(len(files[n][1]) for n in other)
    print("split %s: %d files of English and every binary, job and option (%s) and %d files of %d other languages "
          "and voices (%s); together they are the payload, file for file" % (
              args.tar, len(english), mib(e_bytes), len(other), len(langs), mib(l_bytes)))


def cmd_list(args):
    print("Firmware paths (inside the iPhone2,1 3.1.3 7E18 root filesystem) read by the VOT2G payload.")
    print("Executables listed in brackets are VOT2G's own armv6 builds and are NOT taken from the firmware.")
    for comp in components(args.stage):
        if comp.kind == "exe":
            print("  [%s]  (VOT2G build)  %s" % (comp.path, comp.note))
        elif comp.kind == "file":
            print("  %s  %s" % (comp.path, comp.note))
        else:
            extra = ("; skips " + ", ".join(d + "/" for d in comp.skip_dirs)) if comp.skip_dirs else ""
            print("  %s/  [%s]  %s%s" % (comp.path, ", ".join(comp.exes), comp.note, extra))
    print("Multilingual parts: every <Language>.lproj/ inside the folders above, and")
    print("  System/Library/PrivateFrameworks/VoiceServices.framework/TTSResources/<locale>/ (33 voices),")
    print("  TTSResources/common/ and TTSResources/language_fallbacks.plist.")
    print("With Touch Typing (a vot built with VOT2G_TOUCH_TYPING=1), also, from the iPad1,1 3.2 (7B367) or 3.2.2")
    print("  (7B500) root filesystem: %s/<Language>.lproj/VOTLocalizedStrings.strings, for the keys %s"
          % (VOT_APP, ", ".join(TT_KEYS)))
    print("  plus VOT2G's own %s (English in every language)" % ", ".join(TT_VOT2G_STRINGS))
    print("With SecureCharacter (vot and UIKit.axbundle built with VOT2G_SECURE_CHARACTER=1), also, from the")
    print("  iPad1,1 3.2 or 3.2.2 root filesystem: %s" % SC_SOUND)
    print("With the piezo earcons (iPod1,1 only; vot built with VOT2G_PIEZO_EARCONS=1), also VOT2G's own")
    print("  %s, from %s (no firmware file)" % (PZ_DICT, PZ_SOURCE))
    print("With --triple-click yes or --voiceover-on yes, also VOT2G's own %s (not from firmware) and" % FB_EXE)
    print("  %s, written by this script" % FB_PLIST)
    print("With --zoom yes, also %s/ (its executable translated from the 3GS's, from build/zoom), and" % ZT_BUNDLE)
    print("  [%s] built with the Zoom row (build/zoom) instead of stage/rootfs's" % AS_EXE)
    print("With --voice-control yes, also %s/ (Base, iPod and, on the iPhones, VoiceDial; their executables" % VC_PLUGINS)
    print("  translated from the 3GS's, from build/voicecontrol), %s/RecognitionResources/, [%s] translated" % (VS_FW, VS_EXE))
    print("  from the 3GS's (build/voicecontrol) instead of stage/rootfs's, and, from vot/voicecontrol/3gs,")
    print("  %s/<Language>.lproj/Jibbler.strings" % VC_JIBBLER)


def touch_typing(args):
    """None when the staged vot has no typing modes, else the strings for with_tt_strings(): the
    iPad's (Touch Typing needs them; Direct Touch Typing alone uses them when the iPad firmware is
    here, else VOT2G's English), plus "_vot2g" with Direct Touch Typing's name when it is built."""
    args.ipad_app = os.path.join(args.ipad or os.path.join(args.root, "vot", "ipad_3.2"), VOT_APP)
    modes = typing_modes_built(args.stage) or set()
    for mode, flag, var, want in (("touch", "--touch-typing", "VOT2G_TOUCH_TYPING", args.touch_typing),
                                  ("direct", "--direct-touch-typing", "VOT2G_DIRECT_TOUCH_TYPING",
                                   args.direct_touch_typing)):
        if want == "no" and mode in modes:
            raise SystemExit("the staged vot was built with %s=1; rebuild without it or use %s yes" % (var, flag))
        if want == "yes" and mode not in modes:
            raise SystemExit("%s yes, but the staged vot was built without it: rebuild with %s=1 "
                             "(scripts/vot2g/components/touchtyping.sh run)" % (flag, var))
    if not modes:
        return None
    ipad = tt_strings(args.ipad_app)
    if "touch" in modes:
        if "English" not in ipad or any(k not in ipad["English"] for k in TT_KEYS):
            raise SystemExit("the staged vot has Touch Typing, but its strings are missing: no English typing-mode strings "
                             "in %s. Extract the iPad's VoiceOver from your own iPad 3.2 or 3.2.2 IPSW first: "
                             "scripts/vot2g/firmware.sh --ipad (or --ipsw-ipad FILE)" % args.ipad_app)
        tt = ipad
    elif "English" in ipad and all(k in ipad["English"] for k in TT_DIRECT_KEYS):
        tt = {lang: {k: v for k, v in got.items() if k in TT_DIRECT_KEYS} for lang, got in ipad.items()}
    else:
        tt = {"English": dict(TT_VOT2G_FALLBACK)}
    if "direct" in modes:
        tt["_vot2g"] = dict(TT_VOT2G_STRINGS)
    args.tt_modes = modes
    return tt


def secure_character(args):
    """None when the staged vot and UIKit.axbundle have no SecureCharacter, else the path of the iPad's
    Sounds/SecureCharacter.aiff for the payload. Refuses when only one of the two has it (a bundle that
    sends the announcement to a vot that does not know it would have its name read aloud; a vot that
    is silent in a secure field without the bundle's sound would type silently), and without the
    iPad's sound."""
    ipad = args.ipad or os.path.join(args.root, "vot", "ipad_3.2")
    in_vot, in_uikit = secure_character_built(args.stage)
    if in_vot != in_uikit:
        raise SystemExit("SecureCharacter: the staged %s was built with VOT2G_SECURE_CHARACTER=1 but %s was not; build "
                         "both with it, or neither (scripts/vot2g/components/securecharacter.sh run)"
                         % (("vot", "UIKit.axbundle") if in_vot else ("UIKit.axbundle", "vot")))
    built = in_vot and in_uikit
    if args.secure_character == "no" and built:
        raise SystemExit("--secure-character no, but the staged vot and UIKit.axbundle were built with "
                         "VOT2G_SECURE_CHARACTER=1; rebuild them without it or use --secure-character yes")
    if args.secure_character == "yes" and not built:
        raise SystemExit("--secure-character yes, but the staged vot and UIKit.axbundle were built without it: rebuild "
                         "both with VOT2G_SECURE_CHARACTER=1 (scripts/vot2g/components/securecharacter.sh run)")
    if not built:
        return None
    sound = os.path.join(ipad, SC_SOUND)
    if not os.path.isfile(sound):
        raise SystemExit("the staged vot and UIKit.axbundle have SecureCharacter, but its sound is missing: no %s. "
                         "Extract the iPad's VoiceOver from your own iPad 3.2 or 3.2.2 IPSW first: "
                         "scripts/vot2g/firmware.sh --ipad (or --ipsw-ipad FILE)" % sound)
    return sound


def piezo_earcons(args):
    """None without the piezo earcons, else the path of VOT2G's buzzer dictionary for the payload. They
    are an add-on for the iPod touch 1G only (Stephen, 2026-12-01): refused for any other device, and
    when the staged vot was not built to match."""
    built = has_marker(os.path.join(args.stage, VOT_APP, "vot"), PZ_VOT_MARKER)
    want = built if args.piezo_earcons == "auto" else args.piezo_earcons == "yes"
    if want and args.device not in PZ_DEVICES:
        raise SystemExit("The piezo earcons are an add-on for the iPod touch 1st generation only (--device iPod1,1); "
                         "this payload is for the %s, so they were not added%s." % (
                             DEVICES[args.device]["name"],
                             (". The staged vot was built with VOT2G_PIEZO_EARCONS=1: rebuild it without it "
                              "(scripts/m5/build_vot.sh)") if built else ""))
    if args.piezo_earcons == "no" and built:
        raise SystemExit("--piezo-earcons no, but the staged vot was built with VOT2G_PIEZO_EARCONS=1; rebuild it "
                         "without it (scripts/m5/build_vot.sh) or use --piezo-earcons yes")
    if want and not built:
        raise SystemExit("--piezo-earcons yes, but the staged vot was built without them: rebuild it with "
                         "VOT2G_PIEZO_EARCONS=1 (scripts/m5/build_vot.sh)")
    if not want:
        return None
    src = os.path.join(args.root, PZ_SOURCE)
    if not os.path.isfile(src):
        raise SystemExit("the piezo earcons' dictionary is missing: no %s" % src)
    return src


def zoom_option(args):
    """None without --zoom yes, else zoom_files(): both must exist, be armv6 and signed, and the
    AccessibilitySettings must be the one built with the Zoom row (it carries ZOOM_MARKER)."""
    if args.zoom != "yes":
        return None
    files = zoom_files(args.root)
    bad = []
    for dest, src in sorted(files.items()):
        if not os.path.isfile(src):
            bad.append("%s is missing" % src)
            continue
        ok, why = is_armv6_macho(src)
        if not ok:
            bad.append("%s: %s" % (src, why))
    if not bad and not has_marker(files[AS_EXE], ZOOM_MARKER):
        bad.append("%s was not built with the Zoom row (-DVO2G_HIDE_ZOOM=0)" % files[AS_EXE])
    if bad:
        raise SystemExit("--zoom yes, but the Zoom build is not usable: " + "; ".join(bad) +
                         ". Build it with scripts/vot2g/build_zoom.sh (bootstrap.sh --zoom yes does).")
    return files


def vc_option(args):
    """None without --voice-control yes, else {"files": vc_files(), "plist": where "voice-control" goes,
    "fw": vot/voicecontrol}. Refuses the iPod touch 1G (no microphone) and a missing or unusable build."""
    model = args.model or args.device
    if model not in MODELS:
        raise SystemExit("--model takes %s" % ", ".join(sorted(MODELS)))
    if MODELS[model] != args.device:
        raise SystemExit("--model %s takes the %s payload, not --device %s" % (model, MODELS[model], args.device))
    if args.voice_control != "yes":
        return None
    if model == "iPod1,1":
        raise SystemExit("--voice-control yes is refused for the iPod touch 1G (iPod1,1): it has no microphone (no "
                         "\"microphone\" capability in N45AP.plist, no headset microphone input). For an iPod touch 2G "
                         "(iPod2,1), which takes the same payload, give --model iPod2,1.")
    files = vc_files(args.root, model)
    bad = []
    for dest, src in sorted(files.items()):
        if not os.path.isfile(src):
            bad.append("%s is missing" % src)
            continue
        ok, why = is_armv6_macho(src)
        if not ok:
            bad.append("%s: %s" % (src, why))
    if bad:
        raise SystemExit("--voice-control yes, but the Voice Control build is not usable: " + "; ".join(bad) +
                         ". Build it with scripts/vot2g/build_voicecontrol.sh (bootstrap.sh --voice-control yes does;"
                         " VoiceDial, for the iPhones, needs scripts/vot2g/firmware.sh --voicedial first).")
    plist = N72AP if model == "iPod2,1" else TARGET["plist"]
    return {"files": files, "plist": plist, "fw": args.vc_firmware or os.path.join(args.root, "vot", "voicecontrol"),
            "model": model}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["list", "report", "stage", "tar", "stamp", "split"])
    ap.add_argument("--root", default=os.environ.get("VO2G_ROOT", DEFAULT_ROOT), help="VOT2G repo (default: this checkout)")
    ap.add_argument("--rootfs", help="extracted 3GS 3.1.3 root filesystem (default: <root>/vot/3gs_3.1.3)")
    ap.add_argument("--stage", help="VOT2G stage tree (default: <root>/stage/rootfs)")
    ap.add_argument("--device", choices=sorted(DEVICES), default="iPhone1,1",
                    help="iPhone1,1 (iPhone 2G, default; also the iPhone 3G on 3.1.3) or iPod1,1 (iPod touch 1G;"
                         " also the iPod touch 2G on 3.1.3)")
    ap.add_argument("--target-rootfs", help="the device's own extracted 3.1.3 root filesystem; its SpringBoard"
                    " plist is taken from there (needed for iPod1,1: the 3GS firmware has no N45AP.plist)")
    ap.add_argument("--out", help="tar to write (tar), stamp to write (stamp)")
    ap.add_argument("--stamp", help="build stamp tar requires (default <root>/build/vot2g-build-stamp.txt)")
    ap.add_argument("--newer-than", help="stamp: a file touched just before the build started")
    ap.add_argument("--require-stamp", action="store_true", help="tar: refuse to pack without a build stamp")
    ap.add_argument("--tar", help="split: the payload tar to split")
    ap.add_argument("--english-out", help="split: where the English part goes")
    ap.add_argument("--languages-out", help="split: where the other languages go (removed when there are none)")
    ap.add_argument("--lproj", default="all")
    ap.add_argument("--tts", default="all")
    ap.add_argument("--english-only", action="store_true")
    ap.add_argument("--touch-typing", choices=["auto", "yes", "no"], default="auto")
    ap.add_argument("--direct-touch-typing", choices=["auto", "yes", "no"], default="auto")
    ap.add_argument("--secure-character", choices=["auto", "yes", "no"], default="auto")
    ap.add_argument("--piezo-earcons", choices=["auto", "yes", "no"], default="auto",
                    help="the iPod touch 1G's piezo earcons (iPod1,1 only; default auto: as the staged vot was built)")
    ap.add_argument("--ipad", help="the iPad's extracted VoiceOver (default: <root>/vot/ipad_3.2)")
    ap.add_argument("--triple-click", choices=["yes", "no"], default="no",
                    help="first boot: Triple-click Home toggles VoiceOver (adds the first-boot job)")
    ap.add_argument("--voiceover-on", choices=["yes", "no"], default="no",
                    help="first boot: VoiceOver already on (adds the first-boot job)")
    ap.add_argument("--zoom", choices=["yes", "no"], default="no",
                    help="EXPERIMENTAL: add Zoom (ZoomTouch.bundle and the Zoom row in Settings; build/zoom)")
    ap.add_argument("--voice-control", choices=["yes", "no"], default="no",
                    help="EXPERIMENTAL: add Voice Control (the 3GS VoiceServices and plug-ins; build/voicecontrol)")
    ap.add_argument("--model", help="the device itself (Voice Control): iPhone1,1, iPhone1,2, iPod1,1 or iPod2,1")
    ap.add_argument("--vc-firmware", help="Voice Control's firmware parts (default <root>/vot/voicecontrol)")
    ap.add_argument("--mtime", default=os.environ.get("SOURCE_DATE_EPOCH", "1261180800"),
                    help="mtime for every tar entry (default 2009-12-19, so the tar is reproducible)")
    ap.add_argument("--allow-missing", action="store_true", help="report: show sizes even if sources are missing")
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()
    global TARGET, TARGET_ROOTFS
    TARGET = DEVICES[args.device]
    TARGET_ROOTFS = args.target_rootfs
    args.stage = args.stage or os.path.join(args.root, "stage", "rootfs")
    args.rootfs = args.rootfs or os.path.join(args.root, "vot", "3gs_3.1.3")
    if args.english_only:
        args.lproj, args.tts = "English", "en-US"
    args.stamp = args.stamp or os.path.join(args.root, "build", "vot2g-build-stamp.txt")
    if args.command == "list":
        cmd_list(args)
        return
    if args.command == "stamp":
        cmd_stamp(args)
        return
    if args.command == "split":
        cmd_split(args)
        return
    if not os.path.isdir(args.rootfs):
        raise SystemExit("no extracted 3GS root filesystem at %s (run scripts/vot2g/firmware.sh first)" % args.rootfs)
    lproj_keep = parse_filter(args.lproj, ["English"])
    tts_keep = parse_filter(args.tts, ["common", "en-US"])
    need = not (args.command == "report" and args.allow_missing)
    tt = touch_typing(args)
    sc_sound = secure_character(args)
    pz_dict = piezo_earcons(args)
    firstboot = None
    if args.triple_click == "yes" or args.voiceover_on == "yes":
        firstboot = (firstboot_exe(args.root), args.triple_click == "yes", args.voiceover_on == "yes")
    zoom = zoom_option(args)
    vc = vc_option(args)
    entries, missing = plan(args.rootfs, args.stage, lproj_keep, tts_keep, need_rootfs=need, tt=tt, sc_sound=sc_sound,
                            pz_dict=pz_dict, firstboot=firstboot, zoom=zoom, vc=vc)
    if missing:
        print("WARNING: %d sources missing (sizes below leave them out):" % len(missing))
        for m in missing:
            print("  " + m)
    if args.command == "report":
        if tt is not None:
            langs = [k for k in tt if k != "_vot2g"]
            source = (os.path.relpath(args.ipad_app, args.root) if langs != ["English"] or "touch" in args.tt_modes
                      or tt["English"] != TT_VOT2G_FALLBACK else "VOT2G's English (no iPad firmware)")
            print("Typing modes: %s; strings from %s (%d languages translated there; the others get its "
                  "English)%s" % (" ".join(sorted(args.tt_modes)), source, len(langs),
                                  "; Direct Touch Typing's name in English" if "_vot2g" in tt else ""))
        else:
            print("Touch Typing: off")
        print("SecureCharacter: %s" % (("on; its sound from " + os.path.relpath(sc_sound, args.root)) if sc_sound else "off"))
        print("Piezo earcons: %s" % (("on; " + PZ_DICT.split("/")[-1] + " from " + PZ_SOURCE) if pz_dict else "off"))
        if firstboot is not None:   # (nothing printed without it, so that report reads as before)
            print("First-boot job: on (%s)" % ", ".join(n for n, on in (("Triple-click Home toggles VoiceOver", firstboot[1]),
                                                                       ("VoiceOver on", firstboot[2])) if on))
        if zoom is not None:   # (likewise: nothing printed without it)
            print("Zoom: on (EXPERIMENTAL; ZoomTouch translated from the 3GS's, the Zoom row shown; from build/zoom)")
        if vc is not None:     # (likewise)
            rec = [e for e in entries if e.dest.startswith(VS_FW + "/RecognitionResources/")]
            print("Voice Control: on for %s (EXPERIMENTAL; the 3GS VoiceServices and plug-ins %s translated, from "
                  "build/voicecontrol; \"voice-control\" in %s); recognition data %d files, %d bytes"
                  % (vc["model"], ", ".join(os.path.basename(d) for d in sorted(vc["files"]) if d != VS_EXE),
                     os.path.basename(vc["plist"]), len(rec), sum(e.size() for e in rec)))
        cmd_report(args, entries)
    elif args.command == "stage":
        cmd_stage(args, entries)
    elif args.command == "tar":
        if not args.out:
            raise SystemExit("tar needs --out FILE")
        cmd_tar(args, entries)


if __name__ == "__main__":
    main()
