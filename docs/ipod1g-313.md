# VOT2G on the iPod touch 1st generation (iPod1,1), iPhone OS 3.1.3 (build and verify only)

Stephen (iMessage, 2026-12-01): "Since the executables for the 3.1.3 targets are the same, we need only
diff and recompile the missing bundles", and "where we want to restore a 3G or 2G iPod touch to 3.1.3,
just reuse the work from the first generation device's". This branch, `vot2g-ipod1g-313`, does that for
the iPod touch 1G and checks the two fallbacks. Nothing here has run on a device.

## Result in short

The iPod touch 1G needs no new binaries. It takes the iPhone 2G's 3.1.3 build as it is, minus the three
accessibility bundles whose apps it does not have (Phone, Messages, Voice Memos), and with its own
SpringBoard plist (N45AP) patched instead of the 2G's (M68AP). Nothing had to be translated. The full
3.1.3 build was rebuilt from source here and checked against the iPod1,1's own firmware: 0 hard failures.

## The firmware

`../votdiff/ipod1_3.1.3` (never in git; `PROVENANCE.txt` there). ipsw.me does not list the iPod touch
3.x firmwares (they were paid upgrades), and Apple's own URLs for them (AppleDB,
`.../ProtectedAsset/iPodTouch/061-7479.20100202.Secrc/iPod1,1_3.1.3_7E18_Restore.ipsw`) answer 403. The
file came from the mirror Legacy iOS Kit's `restore.sh` itself uses for these builds
(`invoxiplaygames.uk/ipsw/`), and its SHA1 matches AppleDB's hash of Apple's file
(5f897990f19d2f093b35e0813d7d77806404fb1f). The root filesystem (018-6539-012.dmg) was decrypted with the
key from Legacy-iOS-Kit-Keys @033cbc09. The same was done for the fallbacks: `../votdiff/ipod2_3.1.3`
(mirror, SHA1 5f4f5c01...) and `../votdiff/iphone1-2_3.1.3` (Apple, SHA1 f5950afc... from ipsw.me).

## The diff

1. iPod touch 3G (iPod3,1) against the iPhone 3GS (the 2G work's source), 3.1.3, SHA-256 of every file
   extracted from each (VoiceOverTouch.app, AccessibilityBundles, AccessibilitySettings, the AX and speech
   frameworks' folders, VoiceServices, ZoomTouch, the launch daemons, Settings' plists): 2,162 files in
   common and all 2,162 byte-identical, vot, voiced and all 46 bundles included. Only on the 3GS: the
   iPhone-only Voice Control plug-in `VoiceDial.vsplugin` (128 files) and the 3GS/2G SpringBoard plists;
   only on the iPod3,1: SpringBoard plists N18AP, N45AP, N72AP. The five libraries that exist only inside
   the shared cache (libAccessibility, AXRuntime, ScreenReaderCore, UIAccessibility, VoiceServices) are
   the same size in both and every differing 32-bit word differs by a multiple of 0x1000 (14 to 32
   distinct offsets per library): the load addresses, nothing else. VOT2G rebuilt those five from source
   anyway.
2. iPod touch 1G against the iPhone 2G, the whole 3.1.3 root filesystems (SHA-1): 10,277 files in common,
   10,275 identical; the other two are the dyld shared cache and an `.fseventsd` id. The two caches share
   267 images (the 2G has 271, the iPod 267: the iPod lacks H1ISP.mediacapture, CarrierSettings,
   MobilePhoneSettings and VoiceMemos.framework) and all 267 have identical LC_UUIDs, so UIKit,
   SpringBoard, Preferences, AudioToolbox, Celestial and the rest are the same builds. The same holds
   for the fallbacks: the iPhone 3G's cache shares all 271 images with the 2G's, the iPod touch 2G's 267,
   all with identical UUIDs.

## The iPod1,1 list

Rule (as for 4.2.1): a bundle is installed when its host app, framework, preference bundle or plug-in
exists in the iPod1,1's own 3.1.3 root filesystem. All 41 axbundles the 2G build makes qualify except:

- MobilePhone, MobileSMS, VoiceMemos: no Phone, Messages or Voice Memos app on the iPod touch 1G.
- Compass, Nike, SportsTrainerFramework, VictoriaSettings: no host on the iPod1,1 (the 2G build skips them
  too).

TelephonyUI.framework, ChatKit.framework and WirelessModemSettings.bundle do exist on the iPod1,1, so
their bundles stay. So the iPod1,1 payload has 38 axbundles plus AccessibilitySettingsLoader, vot,
voiced, the five rebuilt libraries and AccessibilitySettings.bundle: 47 executables.

Method per component: every one is the 2G build's, built from `src/` with the existing 3.1.3 pipeline
(`scripts/vot2g/build_all.sh`), and `voiced` by the existing 3.1.3 translator (`scripts/translate_voiced.py`).
No bundle needed the 4.2.1 translator (`scripts/armv6_421/thumb2_armv6.py`).

## The plist

The iPod1,1's `N45AP.plist`, like the 2G's `M68AP.plist`, lacks `"accessibility" => true`, which
Settings needs to show the Accessibility pane (`General.plist` is identical to the 3GS's). The payload
patches N45AP. The 3GS firmware has no N45AP, so it is read from the device's own firmware
(`--target-rootfs`; the iPod3,1 firmware's copy is byte-identical).

## Speech and audio

The iPod touch 1G has no speaker in its audio system, only the piezo buzzer (`docs/ipod1-piezo.md`).
Celestial's `N45/RouteNameToAudioDeviceUID.plist` has just `Default -> WM8758 Output Device audio0`
(the Wolfson codec: headphone jack and dock line out) and `USB -> USB Audio Output`. The libraries
the 2G build's speech path uses (AudioToolbox, CoreAudio, Celestial, CoreMedia, MediaToolbox) are in the
iPod1,1 cache, identical to the 2G's, and `voiced` links cleanly against it. So VoiceOver should speak
through headphones or the dock, and be silent otherwise.

## Changes

- `scripts/vot2g/payload.py`: `--device iPhone1,1|iPod1,1` (default iPhone1,1, unchanged behaviour) and
  `--target-rootfs DIR`. iPod1,1 patches N45AP and leaves out MobilePhone, MobileSMS, VoiceMemos.
- `scripts/vot2g/verify_target.py`: checks a payload against a target firmware (below).

Build and check:

```
bash scripts/vot2g/build_all.sh                       # needs vot/, tmp_rootfs/, vot/incoming/ as for the 2G
python3 scripts/vot2g/payload.py tar --device iPod1,1 --target-rootfs ../votdiff/ipod1_3.1.3/rootfs \
    --require-stamp --out build/ipod1g/vot2g_ipod1g.tar
.venv-armv6/bin/python scripts/vot2g/verify_target.py --payload iPod1,1 \
    --rootfs ../votdiff/ipod1_3.1.3/rootfs --device-plist N45AP --out build/ipod1g/verify_iPod1,1.txt
```

## What was verified (2026-12-01)

- `build_all.sh`: `core build checks: hard failures = 0`, `m3 static checks: hard failures = 0`,
  `m6 static checks: hard failures = 0` (which includes `m5 static checks: hard failures = 0`, the full
  vot, UIKit, SpringBoard and TelephonyUI bundle checks against the 3GS originals and the 2G hosts);
  "stamped 50 VOT2G executables, all built by this run". The first run's one m6 failure (Maps.axbundle's
  flat import `_ABCreateStringWithAddressDictionary`) came from the missing 2G host reference
  (`build/m6/tierb_ref2g`, made by `scripts/m6/make_ref2g_tierb.sh` from `vot/incoming/2g_3.1.3_root.dmg`);
  with it the check passes. The 2G host files it uses are byte-identical to the iPod1,1's.
- `scripts/m4_static_checks.sh`: 2 failures, both "extra" classes and categories in vot (VOTRotor,
  VOTScrubber, VOTElementManager and 5 more, plus 2 categories). m4 checks the Milestone 4 subset of vot;
  all 10 are 3GS vot classes (`analysis/headers_3gs/vot.h`) added in Milestone 5, and m5's complete vot
  check passes. Not a defect.
- `verify_ipod1g.py` against the iPod1,1 firmware (`build/ipod1g/verify_iPod1,1.txt`), 0 hard failures:
  all 47 executables `lipo -info` armv6, `otool -hv` `ARM V6`, signed; `arm_insn_check.py` 0 non-ARMv6
  words in all 47 (voiced's `__text2`: 482,310 words, non-pool unknown 0); `link_check.py`: 47 binaries,
  0 failing, 2,943 bound symbols, 3,478 selectors, 9 not found (all in voiced: 8 Voice Control
  recognition data-source selectors and `conformsToProtocol:`, the same 9 against the 2G's own cache);
  every bundle's host present; N45AP is the patched plist.
- The same check on the prebuilt binaries committed in `stage/rootfs` (the rebuild above was not
  committed; its binaries differ from them only as rebuilds do): 0 hard failures, 47 binaries, 0 link
  failures, 0 non-ARMv6 words (`build/ipod1g/verify_iPod1,1_committed.txt`).
- The differential emulation test does not apply: nothing was translated for this target. `voiced` is
  the 2G build's, verified earlier bit-exact on an ARM1176 (projectRules.md Findings).

## The 3.1.3 fallbacks

- iPhone 3G (iPhone1,2) on 3.1.3 takes the iPhone 2G payload: its `N82AP.plist` has
  `"include" => ["M68AP"]`, so the patched M68AP turns Accessibility on. Checked
  (`build/ipod1g/verify_iPhone1,2.txt`): 50 binaries, 0 link failures, 3,063 symbols; all hosts present.
  Its N82 audio table maps `Default` to `WM1817 Output Device audio0`.
- iPod touch 2G (iPod2,1) on 3.1.3 takes the iPod touch 1G payload: `N72AP.plist` has
  `"include" => ["N45AP"]` and sets `"piezo-clicker" => false`. Checked
  (`build/ipod1g/verify_iPod2,1.txt`): 47 binaries, 0 link failures. It has four hosts that payload
  leaves out: Voice Memos (the 2G build's VoiceMemos.axbundle would fit), and Nike, SportsTrainer and
  VictoriaSettings (Nike+, never built for 3.1.3). Those apps would work but speak less until added.

## What only hardware can show

Everything that runs: that VoiceOver starts and speaks through the headphones on the iPod's 412 MHz
ARM1176 with 128 MB, that the patched N45AP brings up the Accessibility pane, the bundles in each app,
and memory and timing. Deployment is not done: `scripts/vot2g/restore_hooks.sh` and `live_install.sh`
still accept only the iPhone1,1 (M68AP), and the payload (about 48 MiB) needs room on the iPod's system
partition.
