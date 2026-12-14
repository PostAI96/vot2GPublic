# Zoom on iPhone OS 3.1.3 (EXPERIMENTAL, opt-in, off by default)

Stephen asked (2026-12-14): "Start on Zoom. Let's just translate it." This branch, `vot2g-zoom-313`, adds
Zoom to the 3.1.3 build as a build option, `--zoom yes|no`, default `no`. **Built and checked offline
on 14 December 2026; not yet tried on any phone.** ZoomTouch is a SpringBoard plug-in, so a bad one could
crash SpringBoard; that is why it is off unless asked for, until it has been tried on hardware.

## What `--zoom yes` adds

- `System/Library/SpringBoardPlugins/ZoomTouch.bundle`: its `Info.plist` from the user's own 3GS 3.1.3
  firmware, and `ZoomTouch`, the 3GS's own executable (ARMv7 Thumb-2, 30.2 KB of code) **translated to
  ARMv6**, not rewritten as source. The translator is the 4.2.1 one, `scripts/armv6_421/thumb2_armv6.py`
  (docs on `publish/421`: `docs/armv6-421.md`), copied here with `difftest.py`, `lockstep.py`,
  `link_check.py` and `coverage.py`.
- `AccessibilitySettings` built with `-DVO2G_HIDE_ZOOM=0`, so Settings > General > Accessibility shows the
  Zoom row (Stephen wants it shown whenever Zoom is built in; without ZoomTouch the switch would do
  nothing, which is why the ordinary build hides it). The Zoom pane's own resources (`ZoomSettings.plist`
  and every language's `ZoomSettings.strings`) are already in every payload: the whole 3GS
  `AccessibilitySettings.bundle` folder is copied.

Both executables are made by `scripts/vot2g/build_zoom.sh` into `build/zoom/`, never into `stage/rootfs`,
and `scripts/vot2g/payload.py --zoom yes` takes them from there. `bootstrap.sh --zoom yes` exports
`VOT2G_ZOOM=1` (so `scripts/vot2g/build_all.sh` runs `build_zoom.sh`, and its build stamp lists both
under `zoom:<path>`), runs `build_zoom.sh` itself with `--binaries prebuilt` (Zoom is never committed
prebuilt), and passes `--zoom yes` to the payload. The supported devices are the four 3.1.3 ARMv6 ones:
iPhone1,1 and iPhone1,2 (which take the iPhone1,1 payload), iPod1,1 and iPod2,1 (the iPod1,1 payload).
The same ZoomTouch serves all four.

Note: the Zoom AccessibilitySettings is built from source on the build machine, while the ordinary
payload ships the committed, device-tested prebuilt one. A fresh build with today's toolchain differs from
the committed binary in code layout (it was built by an older toolchain), so the Zoom payload's settings
binary is also untried on a phone. It passes `scripts/m3_static_checks.sh` (0 hard failures).

### With `--zoom no` (the default) nothing changes

Checked on 2026-12-14 against `origin/publish/313` (2352ff1):

- `payload.py tar` from the base commit and from this branch (no option, and `--zoom no`), from the same
  committed `stage/rootfs` and 3GS firmware, with `build/zoom` present: byte-identical tars for iPhone1,1
  and iPod1,1, all languages and English only (SHA-256 `ee2ccac9...`, `cae86702...`, `ed929a75...`,
  `5c189a8a...`).
- `bootstrap.sh --dry-run` prints the same commands with no option, `--zoom no`, and on the base commit.
- `AccessibilitySettings` built by `scripts/build_m3.sh` (now through `scripts/build_accessibility_settings.sh`,
  the same `build_local.sh` call) is byte-identical to the base commit's build on the same machine (SHA-1
  `20f0749d...`). The source change only adds a marker string under `#if !VO2G_HIDE_ZOOM`.

## How SpringBoard loads ZoomTouch (and what can go wrong)

The ARMv6 3.1.3 SpringBoard (one binary for all four devices, SHA-1 `229c3885...`) already has the hooks:
it weakly imports `_AXSZoomTouchEnabled` from libAccessibility (VOT2G's rewrite supplies it), and
`-[SpringBoard applicationDidFinishLaunching:]` calls `setZoomTouchEnabled:` with its value, which loads
`/System/Library/SpringBoardPlugins/ZoomTouch.bundle` (or logs "**** Accessibility: Could not load ZoomTouch
bundle"). Turning Zoom on in Settings goes through VOT2G's `_AXSZoomTouchSetEnabled`, which writes
`ZoomTouchEnabled` in `com.apple.Accessibility` and calls `SBSetZoomTouchEnabled` into SpringBoard.

So nothing loads ZoomTouch until Zoom is turned on. Once on, SpringBoard loads it at every launch: **if
ZoomTouch crashed SpringBoard, it would crash again at every start** until `ZoomTouchEnabled` is false
again. SSH keeps working without SpringBoard, so `scripts/vot2g/zoom_device_check.sh off` (or editing
`/var/mobile/Library/Preferences/com.apple.Accessibility.plist` by hand) is the way back, and
`zoom_device_check.sh on` does it automatically when it sees a crash.

## The translation

`build_zoom.sh` checks the input is the 3GS 7E18 ZoomTouch (SHA-1 `556da046...`). The translator needed one
change: Capstone prints ADR's 32-bit encodings as `addw/subw rd, pc, #imm`, which no 4.2.1 binary had and
ZoomTouch has (`adr.w r3, #1100` at 0x4d5c, loading an 8-byte constant); they now take the existing
position-independent `adr` path. 121 function entries (from the symbol and rebase tables; no decompile is
needed), all trampolined; discovery covers 98.96% of the Thumb code, and the 172 bytes it does not reach
are 8-byte floating-point constants in literal pools plus the unreachable fifth slot of a 4-entry jump
table (0x89de). The output is reproducible (same bytes on a second run).

## Imports, against each target

`scripts/vot2g/zoom_verify.py` with `--target` for each device's own 3.1.3 root filesystem and dyld cache,
`stage/rootfs` as the installed tree, and the 3GS's dyld cache, SpringBoard and AccessibilitySettingsLoader
as the reference. Result for iPhone1,1, iPhone1,2, iPod1,1 and iPod2,1 alike (2026-12-14):

- libraries: 7, all found. QuartzCore, UIKit, SpringBoardServices, libgcc_s and libSystem in the device's
  dyld cache; **ScreenReaderCore and libAccessibility in VOT2G's own rewritten builds** (Apple's are not in
  these firmwares);
- bound symbols: 78, 0 missing. Nine come from VOT2G's ScreenReaderCore (the classes SCRCGestureEvent, its
  metaclass, SCRCThread and SCRCTargetSelectorTimer, and five `SCRCMath*` functions); none from
  libAccessibility, which ZoomTouch links but takes no symbol from. QuartzCore's `kCAContextDefinesDisplayBounds`,
  `kCAContextIgnoresHitTest` and the two timing-function names resolve in every cache;
- Objective-C, class by class: for the 21 classes ZoomTouch names (its imported classes, its superclasses
  and the five it looks up with `NSClassFromString`: SpringBoard, SBAwayController, SBPowerDownController,
  SBTelephonyManager, TripleHomeController), every selector it sends that the class implements on the 3GS
  is implemented on the device: 0 missing. Selectors include the KVC keys and names it uses as strings
  (`isMakingEmergencyCall`, `incomingCallExists`, `alertOrientation`);
- by family, for objects whose class ZoomTouch never names: QuartzCore, 69 (class, selector) pairs in 20
  classes, all present (among them CAWindowServer `serverIfRunning`, `displays`, `contextWithOptions:` and
  CAWindowServerDisplay `bounds`, `clientPortAtPosition:`, `invalidate`); VOT2G's ScreenReaderCore, 36 pairs
  in 9 classes, all present; SpringBoard, 266 pairs, all present;
- the four SpringBoard methods ZoomTouch replaces (`_accessibility{Activation,Deactivation}Animation{StartDelay,WillBegin}`)
  and the ones it calls exist in the ARMv6 SpringBoard; no selector it sends is missing from every class.

No target failed. ZoomTouch uses no OpenGL ES.

## Verification and tests

```
VOT2G_PYTHON=.venv-vot2g/bin/python scripts/vot2g/build_zoom.sh      # build + static, adr and emulation checks
scripts/vot2g/zoom_verify.py --ref-springboard <3GS SpringBoard> \
    --target iPhone1,1=<2G rootfs> --target iPod1,1=<iPod1,1 rootfs> ...  # + the per-target checks
scripts/vot2g/test_zoom.sh                                             # the tests below
```

- static: signed armv6 MH_BUNDLE; `arm_insn_check.py` on `__text2`, the stubs and stub helper: 0 ARMv7-only,
  0 unknown outside pools; 121/121 trampolines; every non-code section byte-identical to Apple's;
- adr: all 39 PC-relative address computations emulated in the translation give the original's address;
- difftest (Unicorn: original on Cortex-A8, translation on ARM1176; 8 random inputs per function, seed 313):
  121 functions, 968 runs, 874 identical, 83 faulted identically, 11 inconclusive (a random pointer read
  rewritten code bytes), **0 mismatches**. External calls are stubbed, so this covers code as far as random
  inputs reach, not real framework behaviour;
- `scripts/vot2g/test_zoom.sh`: 41 tests, 41 passed (with a target root filesystem and the 3GS SpringBoard
  given in `VOT2G_ZOOM_TEST_ROOTFS` / `VOT2G_ZOOM_TEST_REF_SB`; 39 without). Besides the above: the checks
  have teeth (three changed immediates fail the difftest; a broken trampoline fails the static check; a
  method removed from CAWindowServer, CAWindowServerDisplay, three of VOT2G's SCRC classes or
  SBAwayController fails the Objective-C checks); the AccessibilitySettings builds; `payload.py --zoom`
  (same tar with `no`, exactly the expected members with `yes`, refusals, the build stamp); bootstrap's
  option; and `zoom_device_check.sh` against a stand-in phone.

## Testing Zoom without seeing the screen

`scripts/vot2g/zoom_device_check.sh` works over USB SSH like `live_install.sh` (it starts iproxy when
needed; `VOT2G_SSH_WRAP="sshpass -p alpine"` for a password) and prints plain sentences, the last one
starting with PASS, FAIL or NOTE, so a screen reader reads the verdict last.

1. Install a payload built with `--zoom yes` (restore, or `live_install.sh --respring`).
2. `scripts/vot2g/zoom_device_check.sh status`: reads only. It says whether ZoomTouch is installed (and
   its size: 121,696 bytes for this build), whether Zoom and VoiceOver are on, SpringBoard's process number,
   how many SpringBoard crash reports there are, and ZoomTouch's lines in `/var/log/syslog`.
3. Zoom and VoiceOver never run together. Turn VoiceOver off (Triple-click Home, if set to VoiceOver;
   `--triple-click yes` sets that up), then run `zoom_device_check.sh on`. It sets only
   `ZoomTouchEnabled` (a copy of the preferences is kept on the phone in
   `/var/root/vot2g-zoomcheck-accessibility.plist` and here in `backups/phone/`), restarts SpringBoard,
   and watches it for 40 seconds (`--wait`). PASS needs: the same SpringBoard process throughout, no new
   crash report, and, when the phone keeps `/var/log/syslog` (Cydia's "syslogd to /var/log/syslog"),
   "ZoomTouch Starting" in it and no "No AX tap present". If SpringBoard crashed, the script switches Zoom
   off again and restarts SpringBoard, then says FAIL and where the crash report is.
4. Optionally feel for it, with Apple's 3.1.3 gestures (its ZoomSettings.strings): "Double-tap with three
   fingers" to zoom, "Drag three fingers while zoomed" to move around, "Double-tap and drag three fingers
   up or down" to change the zoom. A sighted helper can confirm the magnification.
5. `zoom_device_check.sh off`, then Triple-click Home to turn VoiceOver back on.

## What only a phone can tell

That dyld loads the translated bundle in SpringBoard and the Objective-C runtime accepts it; that it
links against VOT2G's rewritten ScreenReaderCore at run time as the static checks say (the subclass
ZOTEvent of VOT2G's SCRCGestureEvent relies on the non-fragile ivar layout); that SpringBoard's
accessibility event tap reaches it (ZoomTouch logs "No AX tap present" otherwise) and the gestures zoom;
the speed of the CAWindowServer zoom layer on an ARM1176 at 412 MHz; and that the Zoom-row
AccessibilitySettings, built here, behaves like the committed one.
