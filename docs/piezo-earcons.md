# Piezo earcons in vot (iPod touch 1st generation, iPhone OS 3.1.3)

Stephen asked (iMessage, 2026-12-01 10:45): "Let's build the dictionary and wire it into vot", and
(10:50): "Offer it as an addon for the touch1G target only, off by default. I'll want to include it all
the time, because I want to experiment with this". This is that add-on. It was built and checked on the
Mac only. Nothing ran on a device.

In short: with the add-on, every VoiceOver sound that vot plays is also sent to the iPod touch 1G's piezo
buzzer, as the sequence of the same name in VOT2G's buzzer dictionary. The normal audio earcons still
play exactly as before. Without the add-on, which is the default, vot is byte for byte the same as before.

Background: [ipod1-piezo.md](ipod1-piezo.md) (the buzzer and its driver) and
[earcons.md](earcons.md) (how the dictionary was made).

## What was wired, and where

- `src/VoiceOverTouch/VOT2GPiezo.h`, VOT2G's own code. It holds everything that decides what is sent:
  - reading the dictionary (`vot2g_piezo_table_from_plist`);
  - finding a sound by its name (`vot2g_piezo_lookup`, `vot2g_piezo_name_from_path`, which turns
    `Sounds/ScreenChange.aiff` into `ScreenChange`);
  - the route rule (`vot2g_piezo_route_has_output`);
  - the player (`vot2g_piezo_player_play`, `vot2g_piezo_player_step`).
  It has no IOKit calls and no threads, so the host test compiles exactly this code. Every function is
  `static inline`, so nothing new is exported from vot.
- `src/VoiceOverTouch/VOT2GPiezo.m`, the vot side. It makes the IOKit calls and runs a worker thread
  that makes them, so vot's main and output threads never wait on the buzzer. It also holds the two
  entry points, both hidden from vot's exports:
  - `VOT2GPiezoPlaySoundPath(CFStringRef)` is called by `-[VOTOutputSoundComponent playSoundFast:]` and
    `-[VOTOutputSoundComponent _handlePerformAction:]`, right after `[sound play]`, unless sounds are
    muted (the same test `-[VOTSound play]` makes). Every VOT earcon goes through one of these two
    methods: they are the only callers of `-[VOTSound play]`.
  - `VOT2GPiezoSetAudioRoute(CFTypeRef)` is called by `-[VOTWorkspace _activeAudioRouteChanged:]`, with
    the value of `AVController_ActiveAudioRouteAttribute` that vot already reads. vot calls that method
    once at start and again on every `AVSystemController_ActiveAudioRouteDidChangeNotification`.
- `src/VoiceOverTouch/VOTInternal.h` declares the two entry points. All three hooks are inside
  `#if VOT2G_PIEZO_EARCONS`, which is 0 by default.

## How it sends

1. The dictionary is `VoiceOverTouch.app/VoiceOverBuzzToneSequences.plist`, the same file as
   `scripts/earcons/VoiceOverBuzzToneSequences.plist`, made by `make_earcons.py`. It has 34 entries:
   26 sounds and 8 combined entries.
   - A sound's entry is `{hertz_millisecs: [hz, ms, ...]}`.
   - A combined entry `<A>+<B>` is `{requests: [{hertz_millisecs}, ...], reset_gap_ms: 0}`.
   Every entry starts with the 0 Hz, 40 ms lead-in. The later parts of a combined entry have none.
2. A sound is looked up by its file name. A sound the dictionary lacks sends nothing. The rotor sounds
   are sent as the dictionary has them; there is no special case for them.
3. A new earcon stops the old one first. The worker sends the CFNumber 0, then the new request.
4. Sounds that vot plays together use the combined entries. If an earcon is still playing (or has not
   been sent yet), and the dictionary has `<playing>+<new>` starting with the same requests, the earcon
   is extended instead of being replaced. What is playing finishes. Then the worker sends stop (0),
   waits the reset gap (0 ms), and sends the next part as a new request. This chains: ElementBorder,
   then WrapForward, then ContainerTouch becomes `ElementBorder+WrapForward+ContainerTouch`, three
   requests. Pairs with no combined entry, such as Select then ScreenChange, are not combined: the
   second sound replaces the first, as point 3 says.
5. The lead-in depends on the audio route at the moment an earcon starts:
   - An audio output is present for LineOut, Headphone, Headset, HeadsetBT, HeadphonesBT, USB, TTY, or
     a route name not seen in the firmware. The sequence is sent as it is, with its 0 Hz / 40 ms lead-in,
     so the buzzer stays in step with the audio on the line out or dock.
   - There is no audio output for no route, an empty route, Speaker or Receiver. The leading 0 Hz step is
     dropped, so the buzzer plays at 0 ms. Only that first pair is dropped. A sound's own rest stays, for
     example ScreenChange's 58 ms.
   The route is cached and refreshed on the route-change notification (see above).
6. Each request is sent the way CoreMedia's `cmsmBuzz` sends one:
   `IORegistryEntrySetCFProperties(buzzer, {hertz_millisecs: [...], repeat: false})`, and the stop as
   `IORegistryEntrySetCFProperties(buzzer, CFNumber 0)`. The service comes from
   `IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceNameMatching("buzzer"))`, looked up once.
7. It never blocks speech or audio. vot's threads only take a lock for a few instructions and signal the
   worker. The worker makes the IOKit calls without holding the lock, and waits for each request's
   length with a timed condition wait that a new earcon interrupts. The host test shows vot's call
   returning in 0.01 ms while each mocked IOKit call took 80 ms.
8. It fails quietly. With no "buzzer" service, or no dictionary, the worker switches the add-on off and
   exits; every later call returns at once. If a call is refused (kIOReturnNotPrivileged or
   kIOReturnNotPermitted), the add-on switches off until vot restarts. When the debug flag
   `/var/tmp/vot2g-m4-debug` exists, both cases leave one line in `/var/tmp/vot2g-m4-debug.log`.

### Which devices: the buzzer service, not the capability

The add-on works only where `IOServiceNameMatching("buzzer")` finds a service. That is the same lookup
CoreMedia's `cmsmBuzz` makes before it buzzes (it returns early without the service;
[ipod1-piezo.md](ipod1-piezo.md)). I chose it over SpringBoard's `piezo-clicker` capability (N45AP) for
three reasons:
- it is the precondition of the very call vot makes;
- it needs no private framework and no plist;
- a wrong or missing capability plist cannot turn it on where there is no buzzer.
The iPod touch 2nd generation takes the iPod touch 1G build, but its `N72AP.plist` sets
`piezo-clicker => false` and it has a real speaker. The option is refused for it at build time anyway
(below). Whether its device tree has a "buzzer" node was not checked. Only the N45's tree was read.

## The build option (off by default, iPod touch 1G only)

- `bootstrap.sh --piezo-earcons yes|no`, default `no`. With `yes`:
  - vot is built with `VOT2G_PIEZO_EARCONS=1`;
  - the payload gets the dictionary (`payload.py --piezo-earcons yes`).
  Any `--device` other than `iPod1,1` is refused with one sentence, and nothing is built: "The piezo
  earcons are only for the iPod touch 1st generation (--device iPod1,1), not the iPod touch 2nd
  generation, so nothing was built. Run again without --piezo-earcons." The private repository's
  prebuilt mode is refused too, because the committed vot has no add-on.
- `scripts/m5/build_vot.sh` with `VOT2G_PIEZO_EARCONS=1` does three things: it adds `VOT2GPiezo.m`,
  defines the flag, and links `/System/Library/Frameworks/IOKit.framework` as vot's 17th library.
- `scripts/vot2g/payload.py --piezo-earcons auto|yes|no`, default `auto`, follows the staged vot. It
  refuses in three cases, each with a sentence:
  - the add-on for any device other than `--device iPod1,1`;
  - `yes` with a vot built without the add-on;
  - `no` with a vot built with it.
  The iPhone 2G and fallback payloads are unchanged.

### How setup.sh should offer it (not changed here)

The public `setup.sh` was not changed. When it is, it should offer the add-on the way it offers Direct
Touch Typing:
1. A capability flag. Set `CAP_PZ=1` when the branch's bootstrap.sh has the flag
   (`has_flag "$BOOT_TEXT" --piezo-earcons`), and 0 for the other known branches.
2. A setup option, `--piezo-earcons yes|no`, checked like `--direct-touch-typing`.
3. Ask only when `$DEVICE` is `iPod1,1` (the device itself, not `BUILD_DEV`: the iPod touch 2G builds as
   iPod1,1 but has no piezo), the OS is 3.1.3, and `CAP_PZ` is 1. The question is a yes or no, and the
   default is no:
   `ask_yn "Add piezo earcons, so every VoiceOver sound also plays on the iPod touch's built-in buzzer?" no`
   With `--yes`, the default is taken, so the answer is no.
4. For any other device, do not ask. If `--piezo-earcons yes` was given anyway, stop with: "The piezo
   earcons are only for the iPod touch 1st generation."
5. Pass `--piezo-earcons "$PZ"` to bootstrap.sh only when `CAP_PZ` is 1.

## Permission: can vot, running as mobile, set the buzzer's properties?

As far as the firmware shows statically, yes, with no change needed. There are three pieces of evidence:

1. The stock buzz already runs as mobile. CoreMedia's `cmsmBuzz` runs inside mediaserverd. The iPod1,1
   3.1.3 rootfs's `System/Library/LaunchDaemons/com.apple.mediaserverd.plist` gives
   `{'UserName': 'mobile', 'GroupName': None, 'Program': None, 'ProgramArguments': ['/usr/sbin/mediaserverd']}`
   (plistlib). `lipo -info usr/sbin/mediaserverd` reports "Non-fat file ... is architecture: armv6", and
   `nm -u` on it shows nothing matching sandbox, setuid or seteuid. So the generic kernel path
   (`io_registry_entry_set_properties`) accepts this call from a mobile process. Otherwise the iPod's own
   clicks and alert buzzes would fail.
2. The driver does not check privilege. `AppleARMPWMDevice`'s setProperties (kernelcache 0xc031e4dc
   onwards) makes two direct calls:
   - 0xc015984d, with the class pointers of OSNumber, OSDictionary, OSArray and OSBoolean: the metacasts;
   - 0xc015bc75, which builds an iterator over the array, right after the even-count check:
     ```
     c031e57a  ldr r3, [r3, #0x58]   ; c031e57c  blx r3        (count of hertz_millisecs)
     c031e57e  lsls r3, r0, #0x1f    ; c031e580  bmi #0xc031e5c0   (odd: bad argument)
     c031e582  ldr r3, [pc, #0x5c]  ; =c015bc75   ; c031e586 blx r3   (iterator, stored at +0x60)
     c031e58a  ldr r1, [pc, #0x58]  ; =c0320994 "repeat"
     ```
   Every other call is a vtable call on the device, its provider or its timer. The kext's only "root"
   C string (file 0x2e23cc, va 0xc03203cc, read as `bug-enabled\0\0\0root\0`) has a single literal
   reference, at va 0xc0317d40 (the IIC user client). There is none in the PWM code. This was re-checked
   in this run by a byte search of the decrypted kernelcache.
3. vot is not sandboxed on iPhone OS 3.1.3 (docs/ipod1-piezo.md).

If hardware shows a refusal anyway, vot already handles it: it switches the add-on off quietly. The
smallest fix would then be a tiny root helper. It would be a launchd daemon with
`UserName root` and a MachServices name. It would take only `{hertz_millisecs, repeat}` or 0, from vot,
pass them to the "buzzer" service, and check the shape (an even array of non-negative numbers, at most
4096 entries) before sending. That helper is a proposal only. It was not written, and it is untested.

## Tests and results (2026-12-01, on the Mac)

- Host test, `scripts/m5/test_piezo.sh` (runs `src/tests/test_piezo.m`): 34 passed, 0 failed, on three
  runs in a row.
  - Part 1 tests `VOT2GPiezo.h` with recorded stand-ins:
    - the real plist gives 34 entries, and 8 combined entries split into separate requests;
    - each entry starts with 0,40, and later parts have no lead-in;
    - lookup by name, including unknown names;
    - the route table;
    - the lead-in is kept with an output and dropped without one;
    - stop comes before every request;
    - ElementBorder then WrapForward becomes the combined entry (stop, 51 ms, stop, WrapForward);
    - the three-sound chain;
    - Select then ScreenChange is a replacement (the wait is cut short, then stop, then the new request);
    - a finished earcon is not combined with the next one.
  - Part 2 includes vot's own `VOT2GPiezo.m`, with the IOKit functions recorded, and runs its real
    worker thread:
    - the service is looked up by the name "buzzer";
    - the exact property dictionary is sent, with `repeat` false;
    - the stop is sent as the CFNumber 0;
    - the route rule holds for Headphone, Speaker and no route;
    - the order and timing for both the chained case and the replacement;
    - unknown sounds send nothing;
    - the non-blocking check;
    - with no service, nothing is sent;
    - with refused calls, one call is tried and then the add-on switches off.
  This Mac was loaded during the run: a plain 51 ms timed wait took 170 to 250 ms. So the timing checks
  are lower bounds, and the replacement is timed from the second call (0.01 to 0.03 ms).
- armv6 vot with `VOT2G_PIEZO_EARCONS=1`: `scripts/m5/check_vot.sh` and the full
  `scripts/build_m5.sh` gave "m5 static checks: hard failures = 0". The vot check showed:
  - the 26 classes and 3 categories match the 3GS exactly;
  - "EXACT 17/17 LINKED DYLIB MATCH ... allowed in addition: IOKit";
  - "244/249 3GS EXPORTS PRESENT, 0 extra";
  - "+5 piezo earcons strings (VoiceOverBuzzToneSequences hertz_millisecs repeat requests reset_gap_ms)";
  - only ARMv6 instructions.
- The link check against the iPod1,1 3.1.3 firmware (its own rootfs and dyld_shared_cache_armv6):
  - for the add-on vot: "libs=17 missing_libs=0 symbols=310 missing=0 missing_weak=0 selectors=642
    selectors_not_in_target=0". The IOKit, CoreFoundation, pthread and libc calls added for the add-on
    all resolve, and so do the AVSystemController symbols vot uses (`_OBJC_CLASS_$_AVSystemController`,
    `_AVController_ActiveAudioRouteAttribute`, `_AVSystemController_ActiveAudioRouteDidChangeNotification`);
  - `verify_target.py --payload iPod1,1` with the add-on payload: "hard failures = 0", 47 binaries,
    0 link failures.
- Off (the default): the vot built from the changed source has the same SHA-256 as the vot built from
  the unchanged 85f9faf source (0c98359a...5646, `cmp` identical). The iPhone 2G payload tar from the new
  payload.py and the old one is identical (bec10b1a...c475), and so is the iPod1,1 payload without the
  add-on. The add-on iPod1,1 payload adds exactly one file,
  `VoiceOverTouch.app/VoiceOverBuzzToneSequences.plist`, the same bytes as the committed plist.

## What only hardware can show

- Whether vot, running as mobile, really may set the buzzer's properties. The static evidence above
  says yes.
- Whether the earcons sound right on the piezo, and whether the 0 ms start (no output) clips the first
  tone. If it does, try a 1 or 2 ms rest (docs/earcons.md).
- The timing of the worker's waits on the 412 MHz ARM1176. A late wake only delays the second part of a
  combined entry. It never cuts anything short, because a timed wait does not return early. If the
  kernel's timer runs late, the stop between parts could clip the last millisecond or so of the first part.
- What `AVController_ActiveAudioRouteAttribute` returns on the N45 with nothing plugged in, and for
  each accessory (code reading suggests nil).
- Whether the buzzer and the audio earcon line up through the dock or headphones with the 40 ms lead-in.
- Whether earcons arriving very fast (flicking quickly through a list) cause any trouble. Each one makes
  two IOKit calls on the worker thread.

## Decisions made where things were open

- A stop (0) is sent before every new earcon, even when nothing is playing. This follows "a new earcon
  stops the previous one first" literally. It costs one extra call on the worker thread.
- No stop is sent when an earcon ends by itself. The driver stops at the end of a sequence that does not
  repeat, as the stock path relies on.
- An unknown route name counts as an output present, so the lead-in is kept, which is the stock
  behaviour.
- The Settings "Sound Effects" choice (Speaker, Headphones, Both), which turns the stock buzz off, is not
  read. The add-on is on whenever it is built in, as Stephen wants for experimenting.
- `scripts/arm_insn_check.py` (its `--objdump-arg` option) and `scripts/armv6_421/link_check.py` were
  brought in from vot2g-ipod1g-313. `verify_target.py` on publish/313 needs them, and they were missing
  there. The default behaviour of `arm_insn_check.py` is unchanged.
