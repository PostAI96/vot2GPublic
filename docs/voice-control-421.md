# Voice Control on iOS 4.2.1 for the iPhone 3G and iPod touch 2G (opt-in, build and verify only)

Stephen approved (2026-12-14) adding Apple's 4.2.1 Voice Control to the 4.2.1 build for the two ARMv6
devices, by the same binary translation as the rest of the 4.2.1 build (docs/armv6-421.md), as an opt-in
build option. This branch, `vot2g-voicecontrol-421` (from `publish/421` at 1aa29b3), builds and statically
verifies it. **Nothing here has run on a phone yet.** The device test plan is at the end.

## The option

```
scripts/armv6_421/bootstrap_421.sh --device iPhone1,2 --voice-control yes     # or iPod2,1; default: no
```

By hand: `build_421.py --voice-control yes`, then `verify_421.py` (it reads the choice from
`build/armv6_421/build_options.json`, which every build writes). On the iPhone 3G the build also needs
the iPhone 4's 4.2.1 shared cache (below): `firmware_421.sh --voice-control` gets it, and the bootstrap
passes that on. `setup.sh` (main branch) is not changed and does not offer the option yet.

**With `--voice-control no` (the default) the payload is byte-identical to `publish/421`'s.** Checked on
2026-12-14: a build of `publish/421` (1aa29b3) and a build of this branch without the option, each
translating everything from scratch, gave the same install trees for both targets (every file's path,
mode and SHA-1: 2,277 files for the iPhone 3G, 2,279 for the iPod touch 2G), the same manifests, the same
`optional/` folder, the same build output, and the same payload tars packed with the bootstrap's own
packing code (iPhone 3G SHA-1 3b983db1..., iPod touch 2G 4b1f935b...). The bootstrap's `--dry-run`
prints the same commands as `publish/421`'s. `verify_421.py` now also checks, on every build without the
option, that the device plist has no `voice-control` key and the tree has no VoiceServices plug-in and no
recognition data.

## What the option adds

Per target, on top of the VoiceOver payload (one file replaced: the device plist, as before):

- both: `System/Library/VoiceServices/PlugIns/Base.vsplugin` (help, cancel, yes/no, "what time is it";
  already translated and verified on `publish/421`, until now kept out of the install trees) and
  `iPod.vsplugin` (music: "play", "pause", "next song", "shuffle", "play artist ...", "play album ...",
  "play playlist ...", "genius", "what's playing");
- iPhone 3G only: `VoiceDial.vsplugin` ("call <name>", "call <name> mobile", "dial <digits>",
  "FaceTime" is in its grammar but the 3G has no FaceTime, so that model is unused);
- both: `VoiceServices.framework/RecognitionResources/Express/` with English (US) only: `en-US.16.bin`
  (16 kHz, built-in or headset microphone), `en-US.8.bin` (8 kHz, Bluetooth headset), `en-US.v.bin`
  (vocabulary) and `language_fallbacks.plist`, 2,794,523 bytes of the 21 MB Apple ships;
- both: `capabilities["voice-control"] = true` in the target's own SpringBoard device plist
  (`N82AP.plist`, `N72AP.plist`), next to `accessibility` (`device_plist.py`).

Size: 461 new files, 3.39 MB, for the iPhone 3G (about 4.8 MB on HFS+ with 4 KiB blocks); 250 files,
3.09 MB, for the iPod touch 2G (about 3.8 MB). Payload tar: 57.5 MB without, 61.3 MB with (iPhone 3G);
57.4 MB and 60.7 MB (iPod touch 2G). With `live_install.sh --stash` the new folders go to `/var/stash`
like the rest (`System/Library/VoiceServices` is a new folder on both targets).

Everything else Voice Control needs is already there: the recognizer is linked inside `voiced`
(`VSRecognitionServer.c`, `VSElvis.c`, the VoCon engine), which the 4.2.1 build already translates and
stages; `VoiceServices.framework`, with its `VSRecognition*` client classes, is already translated; and
both targets' own 4.2.1 SpringBoard (one binary, SHA-1 0dca5a15..., the same on both) already has the
Voice Control interface (`SBVoiceControlAlert`, `SBVoiceControlAlertDisplay`,
`SBVoiceControlMenuedAlertDisplay`), weak-links VoiceServices and keeps every image and sound it uses:
the full 3GS 4.2.1 root filesystem has no SpringBoard.app or UISounds file the iPhone 3G lacks. Settings
already has the rows, hidden by `requiredCapabilities`: General > International > Voice Control
(language) and, on the iPhone, General > Passcode Lock > Voice Dial (`voice-control` and `telephony`).

## Found first: does SpringBoard start keyword-cache work without the capability?

No, neither on `publish/421` today nor with this option off. From the targets' 4.2.1 SpringBoard
(Thumb, disassembled; symbols resolved through the bind table and selector references):

- `VSCacheUpdateListener` is used in one place, `+[SBVoiceControlAlert registerForAlerts]` at 0xbf048.
  It reads, in order: `NSClassFromString(@"VSCacheUpdateListener")`, return if nil; then
  `[[SBPlatformController sharedInstance] hasCapability:kGSVoiceControlCapability]`, return if NO; only
  then `[[VSCacheUpdateListener sharedListener] startListening]` and the Bluetooth
  `BluetoothHandsfreeInitiatedVoiceCommand` observer. A PIC reference scan of the whole `__text` finds
  the `VSCacheUpdateListener` class reference (0x188e64) loaded only there (0xbf084, after the check).
- `-[SBVoiceControlAlert shouldEnterVoiceControl]` (0xbf894) checks the same capability first, then the
  class, apps that disabled Voice Control, telephony (`inCall`, `incomingCallExists`, `inConference`), and
  `AVSystemController`'s `SystemHasAudioInputDeviceAttribute`.
- Preferences.app links VoiceServices only for the Voice Control language row, which needs the capability.

So on `publish/421`, where VoiceServices.framework is present (the class exists) but the device plist has no
`voice-control`, the listener never starts. It starts only with `--voice-control yes`, as on the 3GS.

## The capability

The 3GS's `N88AP.plist` and the iPod touch 3G's `N18AP.plist` have `voice-control` true; the ARMv6 targets'
plists do not. Nothing else is missing: `microphone` is already true in both `N82AP.plist` and `N72AP.plist`
(the 3GS and iPod 3G plists inherit theirs by `include`), and VoiceDial's models ask for `telephony` and
`any-telephony`, which the iPhone 3G has. `voiced` checks plug-in models' `VSRecognitionModelRequiredCapabilities`
with `GSSystemHasCapability`, SpringBoard with `SBPlatformController`, both from the same device plist.

On the iPod touch 2G there is no built-in microphone: SpringBoard enters Voice Control only when
`SystemHasAudioInputDeviceAttribute` is true, so a headset with a microphone (Apple's earphones with
remote and mic) must be plugged in, as on the iPod touch 3G.

## The plug-ins from the shared caches

`iPod.vsplugin/iPod` and `VoiceDial.vsplugin/VoiceDial` exist only inside ARMv7 shared caches. The build
extracts them (`scripts/extract_dsc_dylib.py`) and makes them standalone with `standalone_dylib.py`, which
finds every pointer by diffing two extractions of the same image from two caches, then translates them
like UIAccessibility (`build_421.py` job kind `cachedylib`, `targets.json` `voice_control`):

- iPod: the iPod touch 3G and 3GS 4.2.1 caches. Cross-check: diffing the iPod touch 3G extraction against
  the iPhone 4's instead of the 3GS's gives a byte-identical standalone file (SHA-1 b46b3546...).
- VoiceDial is only in iPhone caches. Its second copy comes from the **iPhone 4's (iPhone3,1) 4.2.1 (8C148)**
  shared cache; the iPhone 4's IPSW is downloaded from Apple, only its cache is kept (143 MB), and the
  rest is deleted. Why this is sound: on that firmware `/System/Library/VoiceServices` (all three plug-in
  folders), `voiced` and `RecognitionResources` are byte-identical to the 3GS's; `standalone_dylib.py`
  asserts that every difference in `__TEXT` is exactly the code-to-data delta and that no in-image pointer
  stays put, which holds only for the same build at another address; and running it the other way round
  (the iPhone 4's copy as the base) gives the same rebase and bind tables and the same Objective-C metadata
  (`otool -ov`, sorted), the bytes differing only inside `__DATA`, where each cache sorted method lists
  its own way. Its SHA-1 is AppleDB's, 366b28e9...; api.ipsw.me lists a wrong one beside the right MD5.

Translation: iPod 53 function entries (45 trampolines, 8 left native), VoiceDial 98 (97 and 1); the
translator's discovery covers 99.36% and 99.68% of their Thumb code (the rest is two 2-byte scraps).

## Recognition data: English (US) only

`VoiceServices` lists the Voice Control languages from the `*.bin` files in `RecognitionResources/Express`
(`_VSCopyAvailableLanguageIdentifiers`, the prefix before the first dot), so with the en-US files alone
Settings > General > International > Voice Control offers English (United States) only. The default
language comes from the region (`en_US`, or `en` through `language_fallbacks.plist`). With another region,
the default may name a language that is not there; set Voice Control to English in that Settings row.
The 4.2.1 build has no language selection to reuse (the TTS voices are all staged); a later option could
take `--voice-control-languages`.

## What is verified (2026-12-14, both targets built together, `verify_421.py`)

With `--voice-control yes` (`build/armv6_421/verify_*.txt`; RESULT PASS for both targets and the difftest):

- 65 translated binaries per target (iPhone 3G: 62 + Base, iPod, VoiceDial; iPod touch 2G: 63 + Base,
  iPod); every one armv6, `arm_insn_check.py` clean (no ARMv7-only, NEON or unknown non-pool words), every
  trampoline and native function checked (iPod 45 + 8, VoiceDial 97 + 1, Base 5);
- the device plist: `accessibility` and `voice-control` true, everything else as in the target's own, the
  only file replaced; the plug-ins staged with their Info.plists and translated executables; the four
  recognition files byte-identical to the ARMv7 firmware's (2,794,523 bytes) and nothing else there;
- `link_check.py` against each target's own 4.2.1 root filesystem and shared cache plus the staged tree:
  65 binaries, 0 failing on both; all libraries found (VoiceDial's AddressBook, AddressBookUI,
  CoreTelephony, AppSupport, Conference, GraphicsServices; iPod's MediaPlayer); bound symbols 3,683
  (iPhone 3G; 3,492 without the option) and 3,565 (iPod touch 2G; 3,494); selectors referenced 5,537 and
  5,386, none missing from every target image; weak symbols missing 0;
- the differential emulation test, all 68 distinct translated binaries (original on Unicorn's Cortex-A8,
  translation on its ARM1176, two random inputs per function entry, capped at 600 entries for the three
  largest): 5,792 functions, 11,584 runs, **0 mismatches** (10,044 identical, 1,283 faulted identically,
  93 hit the step limit, 162 set aside because a random pointer read changed header or code bytes, 2 the
  known voiced function Unicorn cannot run as the original). The plug-ins: Base 5 functions, 10 runs, 10
  identical; iPod 53 functions, 106 runs, 104 identical, 2 step limit; VoiceDial 98 functions, 196 runs,
  143 identical, 24 faulted identically, 18 step limit, 11 set aside; no mismatch. External calls are
  stubbed, so this covers the translation, not Voice Control's behaviour.

Without the option: RESULT PASS for both targets, `link_check` 62 and 63 binaries, 0 failing, the new
"Voice Control off" check OK; built again after an option-on build (`--skip-existing`), the trees are still
identical to `publish/421`'s.

Tests: `test_device_plist.py` 45 passed, 0 failed (30 before; the new ones cover the option, including that
the default plist is byte-for-byte the old patch and that each check fails on the other mode's plist);
`test_firstboot.sh` 117/0, `test_live_install_ssh.sh` 59/0, `test_live_install_stash.sh` 143/0,
`test_restore_hooks.sh` 70 PASS/0 FAIL, `test_tool_paths.sh` 21/21. `firmware_421.sh --voice-control`'s new
step (`extract_cache_only`) was run for real with Legacy iOS Kit's dmg and hfsplus on the iPhone 4 IPSW: the
cache came out with the same SHA-1 as the hand extraction (576ac5e9...), and a second run skipped it by
its mark. The bootstrap itself was checked with `--dry-run` only, as before.

## Memory and speed (inferred: no 4.2.1 measurement exists)

- Idle, with the option: SpringBoard holds the `VSCacheUpdateListener` and the Voice Control classes it
  already contains; `voiced` is on demand (`OnDemand`, Jetsam priority -49) and starts to rebuild the
  keyword cache when the music library or contacts change, then may exit. (inferred)
- During a Voice Control session: `voiced` loads the acoustic model (`en-US.16.bin`, 1.26 MB, or
  `en-US.8.bin` for Bluetooth) and the vocabulary (0.29 MB), compiles grammars from the music library and,
  on the iPhone, the contacts, and pages in the recognizer's part of its translated code (`voiced`'s
  translated code segment is 2.2 MB in all); the plug-ins are 19 to 146 KB each. Estimate: 3 to 8 MB more
  in use during a session, more with a large library, nothing extra in apps. (inferred)
- The targets have 128 MB of RAM; Apple shipped Voice Control only on 256 MB devices. Expect apps in the
  background to be closed more often while Voice Control listens. (inferred)
- Speed: the targets' ARM1176 at 412 MHz runs translated Cortex-A8 code without NEON; recognition may be
  slow enough to matter. Only a device can tell. (inferred)

## What only hardware can tell

Whether holding Home brings up Voice Control, whether `voiced` recognizes speech in real time on these CPUs
and within their memory, whether CFBundle loads the two former cache images from disk (they are `MH_DYLIB`,
as in the cache, with their own path as install name), whether the keyword cache builds from the music
library and contacts, Bluetooth headsets (8 kHz model), and whether the iPod touch 2G's headset microphone
is detected as an audio input.

## Device test plan (for a blind tester; VoiceOver can stay on throughout)

You need the phone or iPod restored or live-installed with a payload built with `--voice-control yes`, and
some music on it. For the iPod touch 2G, plug in Apple earphones with the remote and microphone first; it
has no microphone of its own. For the iPhone 3G, have at least one contact with a phone number.

1. **Settings check.** Open Settings, then General, then International. Flick right through the rows. You
   should hear a row called "Voice Control" (with VoiceOver: "Voice Control, English, button" or similar).
   Double-tap it: there should be one language, English (United States). Select it if it is not selected.
   Press Home. On the iPhone 3G, also open General, then Passcode Lock (if you use a passcode): there should
   be a "Voice Dial" switch. If neither row is there, the capability did not take; stop and do step 7.
2. **Start Voice Control.** Hold the Home button down for about two seconds, then let go. Listen for a
   double beep (a short rising tone), the sound of Voice Control starting to listen. VoiceOver may also
   speak. If you hear nothing after five seconds, press Home once and try again; if it never beeps, go to
   step 7.
3. **Time, needs nothing else.** After the beep, say clearly: "what time is it". Listen: Voice Control
   should speak the time. A low single beep or silence means it did not understand; try once more.
4. **Music.** Start Voice Control again (step 2) and say "play music". Music should start. Then start it
   again and say "what's playing": it should speak the song and artist. Then "next song", then "pause".
   Try "play artist" followed by the name of an artist you have.
5. **Cancel.** Start Voice Control and say "cancel". It should stop listening, with a short tone.
6. **Phone (iPhone 3G only).** Start Voice Control and say "call" followed by a contact's full name. It
   should repeat the name and dial; press the Home button or say "cancel" if you do not want the call.
   Then try "dial" followed by single digits, for example "dial five five five, one two one two".
7. **Over SSH, from the computer** (OpenSSH on the device; `iproxy 2222 22` as for the live install, then
   `ssh -p 2222 root@localhost`). Each command answers in text a screen reader reads:
   - `plutil /System/Library/CoreServices/SpringBoard.app/N82AP.plist | grep -i voice` (use `N72AP.plist`
     on the iPod): should print `"voice-control" = 1;`. (If `plutil` is missing, `grep -c voice-control`
     on the file prints 1 for the binary plist.)
   - `ls /System/Library/VoiceServices/PlugIns`: `Base.vsplugin iPod.vsplugin`, plus `VoiceDial.vsplugin` on
     the iPhone.
   - `ls /System/Library/PrivateFrameworks/VoiceServices.framework/RecognitionResources/Express`: four
     files, `en-US.16.bin en-US.8.bin en-US.v.bin language_fallbacks.plist`.
   - Hold Home on the device (step 2), then within ten seconds: `ps ax | grep [v]oiced` should show the
     `voiced` line (it starts on demand and may quit after a while, so an empty answer later is normal).
   - Syslog (the `syslogd` package, or `tail -f /var/log/syslog` if syslog is on): start Voice Control and
     listen for lines from `SpringBoard` and `voiced`; read out anything with `VoiceServices`, `VSRecognition`,
     `vsplugin`, `dyld` or `crash`.
   - Which plug-ins `voiced` loaded, while it runs: `lsof -p $(ps ax | awk '/[v]oiced/{print $1}') | grep vsplugin`
     (needs the `lsof` package), or the syslog lines above.
   - Crash reports: `ls /var/mobile/Library/Logs/CrashReporter/ | grep -i -e voiced -e SpringBoard`; send
     any file it lists.
8. **Report back:** for each step, what you heard. Especially: did the double beep come, how long after
   letting go of Home, how long Voice Control took to answer "what time is it", and whether the phone felt
   slower or closed apps.

To turn it off again: build without `--voice-control` (the default) and install that payload, or remove
`"voice-control"` from the device plist and respring (the plug-ins and data then sit unused).
