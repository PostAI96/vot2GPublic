# Voice Control on iPhone OS 3.1.3 (EXPERIMENTAL, opt-in, off by default)

This branch, `vot2g-voicecontrol-313` (from `vot2g-zoom-313` with `publish/313` merged in), adds Voice
Control to the 3.1.3 build as a build option, `--voice-control yes|no`, default `no`. Stephen approved doing
it by binary translation. **Built and checked offline on 14 December 2026. Working on Stephen's iPhone 3G (3.1.3) since 15 December 2026, with "The OpenGLES bundle fix" below; not yet tried on other phones.** On
3.1.3 only the iPhone 3GS and the iPod touch 3G had Voice Control (Stephen); everything here is theirs.

## What `--voice-control yes` adds

- `VoiceServices.framework/VoiceServices`: the 3GS's own full VoiceServices, **translated to ARMv6**, in place
  of VOT2G's speech-only rewrite (`src/VoiceServices`). The rewrite has speech only; Voice Control needs
  the recognition half (`VSRecognitionSession`, `VSCacheUpdateListener`, `VSRecognitionModelCopyResourceURL`
  and the rest, 241 exports against the rewrite's 146).
- `System/Library/VoiceServices/PlugIns/`: `Base.vsplugin` ("help", "cancel", yes and no),
  `iPod.vsplugin` (music: "play songs", "play artist ..."), and on the iPhones `VoiceDial.vsplugin`
  (calling by name or number), each translated. Their `Info.plist`s and resources are the 3GS's.
- `VoiceServices.framework/RecognitionResources/Express/<locale>.bin`: the recognition models, through the
  existing language option: the voices kept by `--tts` / `--english-only` keep their recognition data, and
  `en-US` is always kept. With every language that is 21 models, 5.4 MB; English only is `en-US.bin`, 445 KB.
- `SpringBoard.app/<Language>.lproj/Jibbler.strings` (Voice Control's prompts and on-screen words; the 2G's
  SpringBoard.app lacks only these), from the 3GS SpringBoard.app.
- The capability: `"voice-control" = true` in the SpringBoard plist the phone reads, as VOT2G already does
  for `"accessibility"`: `M68AP.plist` on the iPhones (the iPhone 3G's `N82AP.plist` includes it), and the iPod
  touch 2G's own `N72AP.plist` (from its own firmware, `--target-rootfs`). Both already say
  `"microphone" = true`.

Payload size (tar): iPhone1,1 with every language 57.0 MB against 50.4 MB without the option, English only
10.7 MB against 9.6 MB; iPod touch 2G 56.3 MB against 50.0 MB, English only 10.3 MB against 9.4 MB.

**Refused for the iPod touch 1G (iPod1,1, N45AP):** it has no microphone and no headset microphone input
(no `microphone` key in N45AP.plist). `bootstrap.sh` and `payload.py` both refuse it. The iPod touch 2G
takes the iPod1,1 payload, so `payload.py` takes `--model iPod2,1` to tell them apart; `bootstrap.sh` passes
`--model "$DEVICE"`.

`voiced` needs nothing new: VOT2G already ships the 3GS's own `voiced`, translated
(`scripts/translate_voiced.py`), recognition engine included, and `com.apple.voiced` serves speech and
recognition alike. It finds the recognition data inside the VoiceServices framework and the plug-ins in
`/System/Library/VoiceServices/PlugIns`, where the payload puts them (the 3GS paths).

The executables are made by `scripts/vot2g/build_voicecontrol.sh` into `build/voicecontrol/` (never into
`stage/rootfs`), and `payload.py --voice-control yes` takes them from there. `bootstrap.sh --voice-control yes`
runs `firmware.sh --voice-control` (plus `--voicedial` for iPhone1,1 and iPhone1,2), exports
`VOT2G_VOICE_CONTROL=1` (so `build_all.sh` runs `build_voicecontrol.sh`, and the build stamp lists the four
binaries under `voicecontrol:<path>`), runs `build_voicecontrol.sh` itself when the rest comes prebuilt (Voice Control is never committed prebuilt), and
passes `--voice-control yes --model <device>` to the payload.

### Firmware it downloads (only with `--voice-control yes`)

- Apple's **iPod touch 3G 3.1.3** IPSW (iPod3,1, 7E18, SHA-1 `375fd469...`, 296 MB): its dyld cache is the
  second copy `standalone_dylib.py` needs for VoiceServices and the iPod plug-in. Only the cache is kept
  (`vot/voicecontrol/ipod3_dyld_shared_cache_armv7`).
- Only for the iPhones, Apple's **iPhone 3GS 3.1.2** IPSW (iPhone2,1, 7D11, SHA-1
  `6998bb7d9e869b2d89a08853312f9457d070fb1f`, 321 MB): VoiceDial is in no iPod touch cache, so its second copy
  comes from the 3GS's previous release. Its VoiceDial (extracted, SHA-1
  `ea797162c4ef28ef314dd07a4a72e83daa2758f4`) is the same build as 3.1.3's (SHA-1 `6f914573...`): same size and
  sections; the header differs only in addresses, the UUID and CoreTelephony's current version (277.37 against
  277.40); every differing word of code and data is explained by the two cache addresses, which is what
  `standalone_dylib.py` asserts (801 rebases, 173 binds, 63 exports found).
- Considered and **not** used for VoiceDial: the **iPad 3.2** (7B367) cache. It has a VoiceDial, but a
  different build: `__text` is 0x5a64 bytes against 0x5900, one more Objective-C class (10 against 9),
  `__cstring`, `__objc_const` and `__data` of other sizes, and newer libraries (CoreTelephony 300.31.1, libSystem
  125.1.0). `standalone_dylib.py` refuses the pair (its image-shape assertion fails), as it should.

## SpringBoard: nothing starts without the capability

Checked first, because SpringBoard links VoiceServices weakly and the full VoiceServices has the
`VSCacheUpdateListener` class the rewrite lacks. In the ARMv6 3.1.3 SpringBoard (one binary for all four
devices, SHA-1 `229c3885...`), `+[SBVoiceControlAlert registerForAlerts]` does, in order:
`NSClassFromString(@"VSCacheUpdateListener")`, returning if nil; then
`[[SBPlatformController sharedInstance] hasCapability:kGSVoiceControlCapability]`, returning if NO; only
then `[[VSCacheUpdateListener sharedListener] startListening]` and the observer for Bluetooth hands-free
voice commands. `+shouldEnterVoiceControl` (holding Home) checks the same capability and
`AVSystemController`'s "has audio input device". So keyword-cache work never starts without the
`voice-control` key, even with the full VoiceServices installed; with the key (which `--voice-control yes`
always adds) it starts at SpringBoard launch, as on a 3GS. The 3GS VoiceServices has no `__mod_init_func`.

SpringBoard weakly imports 7 VoiceServices symbols (3 of which the rewrite lacks), Settings 3 (both builds
have them). Settings' Voice Control language row (`International.plist`, `requiredCapabilities`
`voice-control`) is the same on the 2G and the 3GS, so it appears once the capability is there.

## Speech must not change

VoiceOver speaks through VoiceServices, so swapping it must not change speech. VoiceServices itself makes no
sound: every speech call becomes a Mach message to `voiced` (MIG message IDs 1004741 to 1004751: begin, stop, pause,
continue, rate, pitch, volume, is-active, keep-alive), and `voiced` is the same binary either way.

- **Offline, the whole wire:** `scripts/vot2g/vs_speech_wire.py` runs both VoiceServices' client routines in
  Unicorn (ARM1176), with `mach_msg` captured, over 9 phrases (plain, punctuation, numbers and money,
  accented, Japanese, empty, 900 characters) x 5 rates x 4 pitches x 3 volumes x 7 languages (a seventh of those
  combinations, spread evenly, with voices and output paths up to the caller's limits), plus every other routine. **1,710 cases,
  1,710 identical request messages**, rewrite against the translated 3GS build. The only bytes that differ are
  string padding Apple's MIG code leaves unwritten (64,062 bytes over all cases; the kernel copies the
  `msgh_size` the sender gives, and voiced reads the string up to its NUL), which the harness proves by
  running every case twice with the stack filled 0x00 and 0xA5. ARMv7 original (Cortex-A8) against its
  translation: 1,710 identical, no padding differences.
- **Interface:** `VSSpeechSynthesizer` has the same 35 method names, the same superclass and the same 8
  instance variables (names, types, offsets); type encodings have the same argument frames (5 spell struct
  names differently). Every symbol vot, voiced, AccessibilitySettings, SpringBoard and Settings take from
  VoiceServices is exported by the translated build; the 30 only the rewrite exports (ivar symbols, `remote_*`,
  keep-alive helpers) are used by none of them. The 20 `kVS*` CFString constants have the same text.
- **What remains for a phone:** the audio and the delegate callbacks (start, each spoken range, finish) come
  back from `voiced` and are delivered by each build's own reply handling, which the wire harness does not
  run. `scripts/vot2g/voicecontrol_device_check.sh speech` does that on the phone: it copies
  `build/speechcmp/vot2g-speechcmp` (`src/tests/vot2g_speechcmp.c`, built by `scripts/vot2g/build_speechcmp.sh`)
  and both VoiceServices to `/var/root`, renders 6 phrases x 4 (rate, pitch, volume) settings per language
  to AIFF files with `startSpeakingString:toURL:withLanguageCode:` through each build in turn (dlopen'ed by
  path, so nothing installed changes), logs every callback with its range, and compares files and logs byte
  for byte. Whether voiced's output is deterministic from run to run is not known yet (inferred: it should be,
  for the same text and settings); if two runs of the same build already differ, the comparison would have
  to become "same callbacks, same length".

## The translation

The same translator as Zoom (`scripts/armv6_421/thumb2_armv6.py`). VoiceServices, iPod and VoiceDial live
only in dyld caches, so each is extracted (`scripts/extract_dsc_dylib.py`) from two caches and made
standalone by `scripts/armv6_421/standalone_dylib.py`, which finds every pointer by comparing the copies.
New here: iPhone OS 3.1.x's cache builder had rewritten the `__picsymbolstub4` stubs to absolute form
(`ldr ip,[pc]; ldr pc,[ip]; .long lazy; nop`); `standalone_dylib.py` now puts back the PIC form
(`ldr ip,[pc,#4]; add ip,pc,ip; ldr pc,[ip]; .long lazy-(stub+12)`), checking the pattern of each stub
(VoiceServices 161, iPod 11, VoiceDial 70). Base.vsplugin is a plain file in the firmware (10,256 bytes) and
is translated directly. Sizes: VoiceServices 288,096 bytes (rewrite 95,888), iPod 65,904, VoiceDial 131,808,
Base 14,800. Imports were checked to be the same image as the audit's scratch extracts (iPod `2929cf3e...`,
VoiceDial `6f914573...`).

## Verification and tests

`scripts/vot2g/voicecontrol_verify.py` (run by `build_voicecontrol.sh`; results in `build/voicecontrol/verify.txt`):
input and paired-copy SHA-1s; standalone header and fixup counts; signed armv6, install names; `arm_insn_check`
over every code section; every entry's trampoline; every data section byte-identical to the input; adr sites;
the interface and speech checks above; with target root filesystems, `link_check` and an Objective-C
class-by-class check of each binary against the 2G cache and the iPhone 3G's and iPod touch 2G's firmware
(VoiceDial not on the iPod); and the differential emulation test (Cortex-A8 original against ARM1176
translation). Results on 14 December 2026, all passing:
entries verified VoiceServices 450 (427 trampolines, 23 native Thumb-1), iPod 53, Base 3, VoiceDial 92; 0 adr
sites; `link_check` against the 2G cache, the iPhone 3G and the iPod touch 2G firmware: 0 missing libraries
and symbols (VoiceServices 204 bound symbols, iPod 46, Base 15, VoiceDial 112), and every method the 3GS
classes have that the binaries send is on each target; difftest (seed 313, 8 trials): 598 functions, 4,784
runs, **0 mismatches** (VoiceServices 3,107 identical, 375 faulted identically, 80 timed out in both, 38
inconclusive). `difftest.py` was changed for this: a word read that starts up to 3 bytes before a changed
byte (here a read at the Mach-O header's offset 6, which takes in the CPU subtype at 8) now counts as
reading changed bytes, so is inconclusive rather than a false mismatch.

`scripts/vot2g/test_voicecontrol.sh` repeats that and adds: reproducibility, planted faults caught, payload
membership with and without the option, refusals, the build stamp, bootstrap's option, and the device check
against a stand-in phone.

### With `--voice-control no` (the default) nothing changes

Checked on 2026-12-14: `payload.py tar` from the base commit (e87d427, `vot2g-zoom-313` with `publish/313`
merged) and from this branch, with no option, with `--voice-control no`, and with `--voice-control no --model`,
from the same `stage/rootfs` and firmware, with `build/voicecontrol` present, gave byte-identical tars for
iPhone1,1 and iPod1,1 (with the iPod touch 1G's and with the 2G's root filesystem), all languages and English
only (SHA-256 `ee2ccac9...`, `cae86702...`, `ed929a75...`, `5c189a8a...`, the same as Zoom's base). `bootstrap.sh
--dry-run` prints the same with no option and with `--voice-control no`.

## Memory (inferred, not measured)

Measured on a 2G at idle with VoiceOver on (m6 findings): voiced 3,332 KB, vot 1,916 KB, SpringBoard
10,424 KB, lowest free 22,508 KB. Estimates for Voice Control, all **(inferred)**:

- VoiceServices is mapped into vot, voiced, SpringBoard, Settings and AccessibilitySettings either way. The
  translated one maps 156 KB of code (shared, paged in as used) against the rewrite's 48 KB, and 12 KB of
  data per process (rewrite 16 KB): perhaps 50 to 150 KB more resident per process that uses it, a few hundred KB in all.
- With the capability, SpringBoard starts `VSCacheUpdateListener` at launch and the plug-ins build their
  keyword caches (song and artist names, contact names): small for a small library, larger for thousands of
  songs or contacts; perhaps 0.2 to 1 MB while it runs, mostly given back.
- While listening: the plug-ins (Base 12 KB, iPod 36 KB, VoiceDial 84 KB of code and data mapped), the recognition
  model (en-US 445 KB, read or mapped by voiced), audio buffers and the recognizer's working memory, and the
  Voice Control screen in SpringBoard: perhaps 1.5 to 3 MB at the peak, out of about 22 MB free.

So it should fit at idle and while listening, with VoiceOver on; a big music library makes the keyword-cache
step the one to watch. `voicecontrol_device_check.sh watch` reports crash reports; jetsam kills show in the
syslog.

## Testing Voice Control without seeing the screen

`scripts/vot2g/voicecontrol_device_check.sh`, over USB SSH like `zoom_device_check.sh`; every line is a sentence and
the last starts with PASS, FAIL or NOTE.

1. `voicecontrol_device_check.sh status`: reads only. Says which VoiceServices is installed (the Voice Control
   one has the recognition classes), which plug-ins and recognition languages are there, whether the
   SpringBoard plist has `voice-control`, whether voiced and SpringBoard run, their crash reports and the
   recent syslog lines.
2. `voicecontrol_device_check.sh speech`: the speech comparison above. Run it before anything else: PASS means
   VoiceOver sounds exactly as before. It takes a few minutes per language; VoiceOver keeps talking meanwhile.
3. `voicecontrol_device_check.sh watch --wait 60`: then, on the phone, **hold the Home button** for about two
   seconds until Voice Control's sound, and say **"play songs"**. On an iPod touch 2G use Apple's earphones with
   the microphone. Listen: the prompt sound, then the music. Also try "help" (it lists the commands) and
   "cancel"; on an iPhone, "call" and a contact's name (stop before it dials, or call yourself). The script
   says whether SpringBoard and voiced stayed up and what they logged; what was heard only the tester can say.
4. If SpringBoard or voiced crashes, the newest report is in `/var/mobile/Library/Logs/CrashReporter`.
   Voice Control starts only on holding Home, so the phone stays usable; reinstalling a payload built without
   the option puts the speech-only VoiceServices back.

## The OpenGLES bundle fix

On Stephen's iPhone 3G (3.1.3, December 2026) SpringBoard crashed when Voice Control finished a recognition, also
with VoiceOver off. The crash reports put it in UIAccessibility's NSBundle hook: VoiceServices calls `-[NSBundle load]`
on the result plug-in (VoiceDial or iPod), `-[NSBundleAccessibility(SafeCategory) loadAndReturnError:]` finds no
.axbundle for it and walks every bundle and framework in the process, calling `-bundlePath` on each, and one of them
had an info dictionary pointer into freed or reused memory. The same walk ended four ways (unrecognized selector,
SIGBUS, SIGSEGV at 0x5c004d00, a runaway recursion).

Which bundle, and what freed it, was found on 2026-12-15 with a temporary bundle diagnostic: a logging build of
UIAccessibility, swapped onto the phone over SSH, that recorded each bundle the walk touched and what changed between
walks. From c501769 on it was compiled out of normal builds, and it was removed once the fix below was confirmed on
the phone. In its logs (10:36 and 10:39) the bundle that went bad was OpenGLES.framework's: its CFBundle was fine after
the iPod plug-in loaded and freed by the next hook call, and the walk crashed on it a quarter of a second later, both
times.

Why (read in the shared caches, not on a phone): on the MBX-graphics devices, which are all four VOT2G devices (iPhone
2G and 3G, iPod touch 1st and 2nd generation), Apple's OpenGLES runs `_eagl_init_once` once per process, when the
first GL context is made. When IOKit finds an `AppleMBXDevice` it does
`b = CFBundleGetBundleWithIdentifier("com.apple.opengles")`, `CFBundleCopyResourceURL(b, "MBXGLEngine", "bundle", NULL)`
and `CFRelease(b)`: a release of a bundle Get did not retain (iPhone 3G 3.1.3 cache 0x32354314; the same code in the
iPod touch 1st and 2nd generation 3.1.3 caches and in both 4.2.1 caches). On a stock phone nobody else holds that
CFBundle, so the release only frees a bundle Get made for itself, and Get makes a new one next time. Under VOT2G the
loader's walk calls `-bundlePath` on every framework, and `-[NSBundle _cfBundle]` makes OpenGLES.framework's CFBundle
with `CFBundleCreate` and keeps its only reference. When SpringBoard makes its first GL context later (on the 3G,
Voice Control's waveform), Apple's release frees the CFBundle NSBundle still holds, and the next walk touches it.

The fix (`UIATakeOpenGLESBundleReference` in `src/UIAccessibility/UIAccessibilityLoader.m`): at the start of
`+_accessibilityStartServer`, before its walk and before it installs the NSBundle hook (the only two places the walk
runs, in SpringBoard and in every app), once per process, it calls
`CFBundleCreate(NULL, <the folder /System/Library/Frameworks/OpenGLES.framework>)` and never releases what it gets.
CoreFoundation keeps one CFBundle per bundle folder: `CFBundleCreate` turns the URL into its file-system path, looks
that up in its table of bundles by URL, and returns the one there, retained; a new one is entered in that table and
in the table by identifier (`com.apple.opengles`, from the framework's Info.plist on all five firmwares), and that
identifier table is the first place `CFBundleGetBundleWithIdentifier` looks. So whichever comes first, the fix, NSBundle
or Apple's Get, all three get the same object, and the fix's reference is one more on exactly the object NSBundle holds
and Apple releases. Apple's one release (it runs once per process) then takes the fix's reference instead of NSBundle's.
The graphics stack is not touched. It has no device check: on the four VOT2G devices a check would always match, a
check that failed to match would leave the crash, and anywhere else the fix only keeps one framework bundle (never
unloaded anyway) alive. A second server start in the same process (VoiceOver off and on again) does nothing.

Only 3.1.3 (this branch, BSI-Legacy, vot2g-piezo). The 4.2.1 branch's UIAccessibility is Apple's own 4.2.1 framework
translated to ARMv6, not this source, so the fix does not reach it; it has the same over-release in its caches and the
same walk, so it needs a fix of its own.

Tests: `scripts/vot2g/test_ogl_fix.py` builds a normal and a `--no-ogl-fix` UIAccessibility (or takes them with
`--binary` and `--nofix-binary`). Statically it checks the fix function is there, calls exactly
`OSAtomicCompareAndSwap32Barrier`, `CFURLCreateFromFileSystemRepresentation` (45 bytes, a folder), `CFBundleCreate` and
one `CFRelease`, and that `+_accessibilityStartServer` calls it once, before its first `_loadAXBundleForBundle:didLoad:`,
the walk and the hook; `scripts/m3_static_checks.sh` runs those checks (`--static-only`, standard library only) on every
build. In the Unicorn emulator, with retain-counting stand-ins for CoreFoundation, it checks the counts (a bundle
NSBundle holds goes from 1 to 2 and survives Apple's release; a new one starts at 1), that only the URL is released,
and that a second call does nothing. `scripts/build_m3.sh --uia-only <file> --no-ogl-fix` builds without the fix: byte
for byte the UIAccessibility from before it (SHA-1 4a245c64, Homebrew clang 23).

## What only a phone can tell

Whether the 2G's microphone path and audio session work for recognition under VOT2G (the 3GS's
`AVSystemController` checks are the same code, but the hardware differs); recognition accuracy; whether the
VoiceOver speech of the Voice Control screen and prompts interleaves well with Voice Control's own sounds;
memory under a large music library; and VoiceDial on an iPhone 3G and 2G (CoreTelephony 277.40 on both).
