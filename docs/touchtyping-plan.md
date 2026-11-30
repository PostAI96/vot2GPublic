# Touch Typing for VOT2G: porting plan

Status: implemented on 2026-11-29 (section 12), built and checked on macOS, not yet tried on a phone.
Sections 1 to 11 are the plan as written that day at Stephen's request, from a read-only comparison
of the iPad's iPhone OS 3.2 VoiceOver (iPad1,1, 7B367) with the iPhone 3GS's iPhone OS 3.1.3
VoiceOver (iPhone2,1, 7E18), using otool, nm, strings and plutil. Addresses and sizes come from the
stock Apple binaries. Function sizes are the distance from one Objective-C method implementation to
the next, so they are approximate and can include a following C helper or literal pool. Section 12
records what the decompilation then settled, and what was built.

## 1. Summary

- Touch Typing lives entirely in `vot`, the VoiceOverTouch executable. No framework, accessibility
  bundle, settings pane or system library has any Touch Typing code. In 3.2 it is a rotor item, the
  typing mode, with two values: standard typing and touch typing. There is no switch for it in
  Settings.
- Touch Typing needs nothing from iPhone OS 3.2 itself. The trait it tests (`kAXKeyboardKeyTrait`),
  the tap it posts (`-[VOTSpringBoardConnection performSimpleTapAtPoint:]`) and the key "penumbra"
  geometry are all in 3.1.3 already. VOT2G's own `vot` source has every one of them.
- Porting the whole 3.2 `vot` is not an option. It imports 42 symbols that the 3GS 3.1.3 shared cache
  does not export (section 3.4). The plan is to port the Touch Typing logic into VOT2G's existing 3.1.3
  `vot` source (`src/VoiceOverTouch`).
- The work is small. About 1 to 1.2 KB of Apple's Thumb-2 code is specific to Touch Typing, plus a few
  changes to the rotor and the idle event. That should come to roughly 150 to 250 lines of Objective-C,
  three localized strings, and an extension to the parity checks.
- The payload grows by about 10 to 25 KiB. That is far inside the headroom under the 512 MiB first-grow
  limit (section 6).

## 2. What differs between the 3.2 and 3.1.3 VoiceOver

The comparison covered the folders in `scripts/vot2g/firmware.conf` (`FW_3GS_DIRS` and the two
LaunchDaemons plists) in both root filesystems.

| | 3GS 3.1.3 | iPad 3.2 |
|---|---|---|
| Files in those folders | 2,288 | 1,270 |
| Identical / changed / only in this one | 543 / 540 / 1,205 | 543 / 540 / 187 |
| `VoiceOverTouch.app/vot` | 198,912 bytes, `__text` 104,304 | 272,848 bytes, `__text` 152,844 |
| `vot` Objective-C classes (incl. categories) | 83 | 99 |
| `VoiceOverTouch.app` localizations | 30 `.lproj` | 9 `.lproj` (Dutch, English, French, German, Italian, Japanese, Spanish, ru, zh_CN) |
| English `VOTLocalizedStrings.strings` keys | 119 | 184 |
| `UIKit.axbundle/UIKit` | 327,808 bytes | 401,440 bytes |
| `SpringBoard.axbundle/SpringBoard` | 164,112 bytes | 197,312 bytes |
| `AccessibilitySettings.bundle/AccessibilitySettings` | 37,856 bytes | 55,792 bytes |

Notes:
- `vot` links the same 16 libraries in both versions; only the version numbers differ.
- Files only in 3.2:
  - in `VoiceOverTouch.app`: `VOTKeyboardCommands.plist` (Bluetooth keyboard commands);
    `VOTPhonetics/{de,en,es,fr,it,ja,nl,ru,zh}.plist` (phonetics); and three sounds,
    `Sounds/ContainerTouch.aiff`, `PopupAppeared.aiff` and `SecureCharacter.aiff`;
  - accessibility bundles for iPad-only apps: BluetoothSettings, Contacts, LittleBrownBook,
    PictureFramePlugin, SearchSettings, Wallpaper and iTunesStoreFramework;
  - `CodeResources` and `_CodeSignature` in every bundle.
- Only in 3.1.3: MobileAddressBook.axbundle; the Voice Control plugins' content (`VoiceDial`, `iPod`
  and `Base.vsplugin`, 114 files); and 21 of the 30 languages.
- The 3.2 `vot` adds several features besides Touch Typing:
  - Bluetooth keyboards (`VOTKeyboardManager`, `VOTKeyInfo`) and Quick Nav;
  - the language rotor, phonetics and typing pitch change;
  - text attributes: bold, italic, font size, alignment, misspelled;
  - rotor items for lines, lists and tables;
  - container navigation and four-finger flicks;
  - book content, "VoiceOver Lite", a visual rotor, rotation lock and system mute.

  Touch input processing also moved out of `VOTWorkspace` into a new `VOTEventFactory` class. None of
  these features is needed for Touch Typing. Several depend on 3.2-only APIs (section 3.4).
- In `AccessibilitySettings`, 3.2 adds switches for phonetics and pitch change and a language rotor
  page (string keys `PHONETICS_TITLE`, `PITCH_CHANGES_TITLE` and `LANGUAGE_ROTOR`). It has no Touch
  Typing setting. The only typing strings in it are the existing Typing Feedback ones
  (`_AXSVoiceOverTouchTypingFeedback`).

## 3. Where Touch Typing lives (evidence)

### 3.1 Strings

- Only the 3.2 English `VOTLocalizedStrings.strings` has these keys (their text is Apple's and is
  not quoted here):
  - `TypingModeStandard`, the spoken name of standard typing;
  - `TypingModeTouchTyping`, the spoken name of touch typing;
  - `search.rotor.typing.mode`, the spoken name of the rotor item.

  All 9 of the iPad's `.lproj` folders translate all three keys. None of the 3GS's 30 languages has
  them.
- In the 3.2 `vot`, those keys are CFStrings at `0x3381c` and `0x3382c`. Two `__data` globals,
  `0x3a41c` and `0x3a420`, hold them; they work like `kVOTTypingModeStandard` and
  `kVOTTypingModeTouchTyping`. The CFString `TypingMode` (`0x3370c`) is the preference key in VOT's
  own configuration.
- Searching the whole 3.2 root filesystem (`grep -a -i` for touch typing, TypingMode and standard
  typing) found them only in two places:
  - `vot` and its 9 `VOTLocalizedStrings.strings` files;
  - `AccessibilitySettings` and `dyld_shared_cache_armv7`, where they are only
    `_AXSVoiceOverTouchTypingFeedback` and `_AXSVoiceOverTouchTypingPitchChangeEnabled`, that is,
    "VoiceOverTouch" followed by "Typing...".

  No accessibility bundle matched. That includes UIKit.axbundle.

### 3.2 Code

This is new in the 3.2 `vot` and absent from the 3.1.3 one. Code references were found by resolving
the literal-pool loads (`ldr rX, [pc, #n]` followed by `add rX, pc`) in `otool -tV`, and by mapping
each instruction to the enclosing Objective-C method through its IMP address.

| 3.2 method | Size (bytes) | What the references show |
|---|---|---|
| `-[VOTElementManager _handleIdle:]` (IMP `0x1a011`) | 596 (3.1.3: 60) | **The core of Touch Typing.** Reads `kVOTTypingModeTouchTyping` (`0x3a420`), `isEqualToString:`, `scrubberElement`, `doesHaveTraits:` with `_kAXKeyboardKeyTrait` and `_kAXButtonTrait`, `frame`, `keyboardKeyPenumbra:`, `CGRectInset`, `touchPoint` and `performSimpleTap`. So when the finger lifts in Touch Typing mode over a keyboard key (allowing the penumbra), that key is typed. It also hides the 3.2 visual rotor (`updateVisualRotor:`, `show`) and stops phonetics (`setPhoneticLetter:`); both are 3.2-only and not needed. In 3.1.3 this method only calls `reloadScrubberAfterDelay:`. |
| `-[VOTElementManager keyboardKeyPenumbra:]` | 72 | Returns `min(width + width / -6, 33.0)` from the key's frame. This is the same formula 3.1.3 uses inline in `_handleTracking:`, which VOT2G has already ported (`src/VoiceOverTouch/VOTElementManager.m`, `usePenumbraForKeyboardKeys`). The 3.2 version only refactors it, so it suits iPhone-sized keys. |
| `-[VOTElementManager _handleRotorTypingModeMovement:withEvent:]` | 328 | Calls `TypingMode`, `indexOfObject:`, `objectAtIndex:`, `count`, `-[VOTConfiguration setPreference:forKey:]` and `speakSimpleString:`, so it cycles the mode, saves it and speaks its name. |
| `-[VOTElementManager init]` | 772 | Reads `kVOTTypingModeStandard`, `kVOTTypingModeTouchTyping`, `initWithObjects:` and `preferenceForKey:` with `TypingMode`. The new ivars are `_availableTypingModes` (`NSArray`) and `_typingMode` (`NSString`). |
| `-[VOTElementManager _handleSearchRotorMovement:event:]` | 836 | Dispatches the rotor item to `_handleRotorTypingModeMovement:withEvent:`. |
| `-[VOTRotor currentRotorString]` | 384 | Maps the rotor type to `search.rotor.typing.mode`, among others. |
| `-[VOTRotor updateRotorForElement:application:]` | 2,184 | Decides which rotor items are offered. It tests `_kAXKeyboardKeyTrait` and `typingCandidateElements`, and reads the `RotorItem` preference. |
| `-[VOTEventFactory _processIdle:]` | 168 | The idle event now carries the lift position (`setTouchPoint:`). The 3.1.3 `-[VOTWorkspace _processIdle]` (80 bytes) sends it with no point; so does VOT2G's port (`VOTWorkspace.m`, `_processIdle`). |

The 3.1.3 `vot` already has `typingCandidateElements`, `postFingerLiftAtPoint:`, `_elementTypingBuffer`
and the Typing Feedback preference. Touch Typing builds on them.

### 3.3 What Touch Typing does not depend on

- **UIKit.axbundle.** The keyboard strings found only in 3.2 (`Dismiss-Key`, `UIInputSwitcherView`,
  `UIKeyboardMinimizedView`, `UIKeyboardCandidateBar`, and
  `keyHitTest:touchStage:atTime:withTouch:forceShift:` instead of 3.1.3's `...withPathInfo:...`) follow
  the iPad's 3.2 UIKit. None of them is about Touch Typing. Touch Typing only needs keys exposed with
  `kAXKeyboardKeyTrait`, and VOT2G's 3.1.3 UIKit.axbundle (`src/UIKitAX`) already does that. This
  refines `analysis/m5_findings.md`: Touch Typing has no UIKit.axbundle side of its own.
- **libAccessibility, AXRuntime, ScreenReaderCore, UIAccessibility and VoiceServices.** The 3.2 shared
  cache has no Touch Typing strings or symbols.
- **Device type.** In the 3.2 `vot`, the only caller of `AXDeviceType` is `-[VOTCommandHelper init]`,
  which picks the help text (`command.help.startStopToggle.ipad`, `.iphone` and `.ipod`). The Touch
  Typing methods never check the device.
- **The 3.2 tap path.** The 3.2 `performSimpleTap` uses
  `performSimpleTapAtPoint:withContextId:` and `windowContextId`, which are 3.2-only. The 3.1.3 path,
  `performSimpleTapAtPoint:`, is what VOT2G already uses for double-tap, and Touch Typing can use it
  unchanged.

### 3.4 Why not port the whole 3.2 `vot`

The 3.2 `vot` imports 64 symbols that the 3.1.3 one does not. 42 of them are absent from the 3GS 3.1.3
shared cache's symbol strings, so neither the 3GS nor VOT2G's 3GS-equivalent libraries provide them:

- `_AXSVoiceOverTouchCopyRotorItems`, `...CopyLanguageRotorItems`, `...PhoneticsEnabled`,
  `...LiteEnabled` and `...TypingPitchChangeEnabled`;
- every `kAXSVoiceOverTouchRotorItem*` constant;
- the traits `kAXBackButtonTrait`, `kAXBookContentTrait`, `kAXEscapableTrait`, `kAXListStartTrait`,
  `kAXLiteContentTrait`, `kAXSupportsZoomTrait`, `kAXTableStartTrait`, `kAXTextAreaTrait` and
  `kAXTouchContainerTrait`;
- the seven `UIAccessibilityToken*` constants;
- `GSEventCreateKeyEvent`, `AVSystemController_FullMuteAttribute` and `AXDeviceType`.

Touch Typing uses none of them.

## 4. What to port

These items go into `src/VoiceOverTouch`, built for armv6 as today.

1. Typing mode state in `VOTElementManager`: the `_typingMode` and `_availableTypingModes` ivars,
   named as in 3.2 and appended so that the existing 3.1.3 ivar offsets stay put. The two mode
   constants are `TypingModeStandard` and `TypingModeTouchTyping`. The `TypingMode` preference goes
   through `VOTConfiguration`, and the default is Standard. The default still has to be confirmed in
   3.2's `init`.
2. A rotor item. Add `kVOTRotorTypeTypingMode = 0x2000` to the 3.1.3 bit mask in `VOTInternal.h`, and
   raise the bit loop in `-[VOTRotor updateRotorForElement:application:]` from 13 to 14. Offer the
   item under the same conditions as 3.2; the guess is a keyboard key or an active software keyboard,
   to be confirmed. `speakRotorType` maps it to `search.rotor.typing.mode`, and
   `_handleSearchRotorMovement:event:` dispatches it to `_handleRotorTypingModeMovement:withEvent:`.
   VOT2G keeps the 3.1.3 bit-mask rotor. It does not adopt 3.2's CFArray rotor or its
   `_AXSVoiceOverTouchCopyRotorItems`, which 3.1.3 lacks.
3. `-[VOTElementManager keyboardKeyPenumbra:]`. This moves the existing inline penumbra code out of
   `_handleTracking:` without changing its behaviour; the result must match byte for byte.
4. Lift to type in `-[VOTElementManager _handleIdle:]`. Only in Touch Typing mode: if the scrubber
   element is a keyboard key and the lift point is inside its frame, inset by the negative penumbra,
   then call `performSimpleTap`. The role of `kAXButtonTrait` must be confirmed first. Leave out the
   3.2 visual rotor and phonetics parts.
5. The lift point on the idle event. `-[VOTWorkspace _processIdle]` passes the last finger position,
   as 3.2's `_processIdle:` does with `setTouchPoint:`. The fallback is `_fingerLocation`, which the
   element manager already records in `_handleTracking:`.
6. Strings. Three keys in 9 languages come from the iPad IPSW. The other 21 3GS languages must fall
   back to English explicitly, because `VOTLocalizedStringForOptionalKey` does not fall back key by
   key. Stephen should pick one of these two options:
   - **A:** at build time, extract the three keys from the user's own iPad IPSW (457 MiB download),
     in line with the "Apple's resources come from your own firmware" rule;
   - **B:** VOT2G writes its own GPL strings (English, and translations where we have them). Then no
     iPad IPSW is needed at all, and the Touch Typing component costs no download.

**Decision (Stephen, 2026-11-29):** no Apple code or text is ever committed, which is a hard limit.
Touch Typing is a faithful clean reimplementation of what the iPad's `vot` does, exactly as `vot` does
it. The three strings are pulled from the user's own iPad IPSW at build time and never come from the
repo. That settles item 6 as option A; option B is dropped.

Not ported: Bluetooth keyboard support, phonetics, the language rotor, pitch change, text attributes,
the visual rotor, VoiceOver Lite, and the new sounds (Touch Typing does not reference them). Each of
these is a separate feature.

## 5. What to decompile

There is only one binary: the iPad 3.2 `vot` (`System/Library/CoreServices/VoiceOverTouch.app/vot`).
It is 272,848 bytes, its `__text` is 152,844 bytes, and its SHA-1 is
`27b8944c9de834a1291e27584ada5e0d89d3f474`. Ghidra (`scripts/decompile.sh`) analyses it whole, but
only these functions need reading. They total about 10 KB, of which about 1 to 1.2 KB is specific to
Touch Typing.

| Function | Approx. bytes | Why |
|---|---|---|
| `-[VOTElementManager _handleIdle:]` | 596 | Exact lift-to-type conditions; whether `kAXButtonTrait` excludes or includes. |
| `-[VOTElementManager _handleRotorTypingModeMovement:withEvent:]` | 328 | Direction, wrap, what is spoken. |
| `-[VOTElementManager keyboardKeyPenumbra:]` | 72 | Already read: same constants as 3.1.3 (33.0 cap, width/6). |
| `-[VOTElementManager init]` | 772 | Only the typing-mode part: the default and an unknown saved value. |
| `-[VOTElementManager _handleSearchRotorMovement:event:]` | 836 | Only the typing-mode case. |
| `-[VOTRotor updateRotorForElement:application:]` | 2,184 | When the typing-mode item is offered, and whether it is preselected. |
| `-[VOTRotor currentRotorString]` | 384 | Rotor type numbering (3.2's own). |
| `-[VOTRotor _moveRotor:didWrap:]` | 260 | Only if the item's ordering matters. |
| `-[VOTEventFactory _processIdle:]` | 168 | What the idle event carries. |
| `-[VOTEventFactory _processGestureEvent:]` | 3,224 | Only the path that calls `_processIdle:` on lift (3.1.3 `-[VOTWorkspace _processGestureEvent:]` is 2,324). |
| `-[VOTElementManager _handleTracking:]` | 1,216 | Diff against 3.1.3 (1,160) to confirm no Touch Typing change in tracking. |

These do not need decompiling:
- the 3.2 UIKit.axbundle (401,440 bytes), SpringBoard.axbundle (197,312) and AccessibilitySettings
  (55,792), which have no Touch Typing code;
- the 3.2 shared cache libraries.

The 3.1.3 counterparts are already decompiled under `analysis/ghidra`, which makes the diff direct.

## 6. Risks

- **ARMv6.** There are no new instructions or ABI concerns: the code is ordinary Objective-C and
  `CGRect` arithmetic, built with the existing `-arch armv6 -marm -Os` and checked by
  `scripts/arm_insn_check.py`. `CGRectInset` exists in both the 2G and 3GS 3.1.3 caches. It returns a
  struct (`stret`), which is already handled elsewhere. Alternatively, inline the arithmetic.
- **3.1.3 API gaps.** No gaps affect Touch Typing (section 3.3). Avoid importing
  `performSimpleTapAtPoint:withContextId:`, `windowContextId`, `updateVisualRotor:` and any
  `kAXSVoiceOverTouchRotorItem*`. The trait and tap path are 3.1.3's own.
- **Parity checks.** `scripts/m5/check_vot.sh` requires `VOTElementManager` and `VOTRotor` to match the
  3GS exactly: metadata, instance size, ivars, and every `__cfstring` a 3GS string. Touch Typing
  breaks those checks by design. Two things are planned:
  - build it behind a flag (for example `VOT2G_TOUCH_TYPING`), so the default `vot` stays an exact
    3.1.3 port;
  - give `check_vot.sh` an explicit allow-list for the flagged build. Every added method name, type
    encoding, ivar and CFString must also appear in the 3.2 `vot`, so the check still proves that
    nothing was invented.
- **The 2G's hardware.**
  - Touch Typing uses only the touch screen and the existing keyboard AX. It needs no compass,
    camera, Voice Control or baseband, and the 2G lacks only those; the payload already skips the
    Compass, Nike, VictoriaSettings and SportsTrainerFramework bundles.
  - The real hardware risk is the Zephyr 1 touch controller, already flagged in M5 (`projectRules.md`:
    path flag bit 1, finger dropouts). Lift-to-type depends on a clean lift. If Z1 reports a wrong
    final position or a spurious lift, a key gets typed by mistake. The mitigation is to test the lift
    against the element that was last spoken and its penumbra, as 3.2 does, not just the raw lift
    point. The rule to adopt: no key without a spoken focus.
  - Screen and keyboard geometry are identical on the 2G and 3GS: 320 x 480 with the 3.1.3 UIKit
    keyboard. The penumbra's 33-point cap was written for iPhone keys.
  - CPU and RAM: there is no new ongoing work, only one comparison per lift.
- **The 3.2 design was for the iPad.** Apple first shipped Touch Typing on the iPhone in iOS 4, not in
  3.1.x. iPhone keys are about 32 points wide in portrait, against about 70 on the iPad. Expect more
  edge errors than on an iPad. Stephen's phone tests decide whether the 3.1.3 penumbra is enough.
- **Payload size against the 512 MiB first grow.**
  - With the latest Legacy iOS Kit, the multilingual first grow is exactly 512 MiB:
    420 + 43 MiB of Legacy iOS Kit tars + 49 MiB for VOT2G (`projectRules.md`, 48.06 MiB tar).
    So the VOT2G tar must stay at or under 49 MiB, which is 51,380,224 bytes.
  - `payload.py report` on this checkout's `stage/rootfs` gives 50,122,240 bytes (47.80 MiB). That
    leaves 1.20 MiB of headroom; the recorded 48.06 MiB figure leaves 0.94 MiB.
  - Touch Typing adds about 10 to 25 KiB (section 8). It fits with a wide margin, and English-only
    (9.09 MiB) is unaffected.
  - The check in `restore_hooks.sh` (`vot2g_hook_check`) still guards it. Re-run
    `scripts/vot2g/test_restore_hooks.sh` and `measure_partition.sh` after the change.
- **Download and disk.** Only with option A: the iPad IPSW is 478,959,325 bytes, and its decrypted
  root filesystem is a 1,000 MiB image (UDZO, 2,048,000 sectors). Extract only
  `VoiceOverTouch.app/*.lproj/VOTLocalizedStrings.strings` and `vot`, then remove the image.
- **Unknowns until the decompile.**
  - When the rotor offers the typing-mode item, and whether it is preselected.
  - What `kAXButtonTrait` does in `_handleIdle:`.
  - What happens with split-tap and double-tap in Touch Typing mode.
  - Whether 3.2's added `Sounds/Select.aiff` in `performSimpleTap` plays on a typed key. That sound
    exists in 3.1.3, so this is behaviour only, not a new resource.

## 7. Order of work

1. **Firmware.**
   - Add the iPad RootFS key lookup to the firmware step. It is in Legacy iOS Kit's keys repository
     at `FW_KEYS_URL`, under `iPad1,1/7B367`, image `RootFS`, file `018-7223-007.dmg`. Keep it out of
     the public tree, like the other keys.
   - Add an `--ipad` path to `firmware.sh`, or let `components/touchtyping.sh` reuse its
     `get_ipsw`/`decrypt_rootfs`/`hfs_extract_*` machinery. Lay the extraction out as
     `vot/ipad_3.2/System/Library/CoreServices/VoiceOverTouch.app/`.
   - Skip this step entirely with strings option B.
2. **Decompile** the 3.2 `vot` with `scripts/decompile.sh` into `build/ghidra` (or `analysis/` in the
   private repo only). Read the section 5 functions and settle the unknowns in section 6.
3. **Implement** section 4, items 1 to 5, behind `VOT2G_TOUCH_TYPING`. First the
   `keyboardKeyPenumbra:` refactor: the default build must stay byte-identical in behaviour, and its
   checks must still pass. Then the mode state, the rotor item, the idle point, and lift to type.
4. **Strings** (item 6): either the payload step extracts and merges the three keys, or VOT2G's own
   table goes in. Either way, add an explicit English fallback.
5. **Checks:**
   - the `check_vot.sh` allow-list, verified against the 3.2 `vot`'s metadata;
   - a host-side unit test of the lift decision (inside or outside the penumbra, not a key, Standard
     mode), next to `src/tests`;
   - `arm_insn_check.py`.
6. **Bootstrap and payload:**
   - `components/touchtyping.sh run` builds the flagged `vot` and returns 0;
   - `payload.py` takes the strings as a component;
   - the build stamp covers the flagged `vot`;
   - update `README.md`'s Touch Typing section;
   - re-run `payload.py report`, `test_restore_hooks.sh` and `measure_partition.sh`.
7. **Phone tests on the 2G** (Stephen's hand tests):
   - with the keyboard up, the rotor offers the typing-mode item, and a flick toggles it and speaks the mode;
   - Touch typing: slide, hear the key, lift to type;
   - Standard typing: unchanged, with double-tap and split-tap working in both modes;
   - keys at the edges and corners (the penumbra); shift, delete, space, return, the international
     key and secure fields;
   - landscape keyboards (Safari, Mail);
   - the mode persists across a respring;
   - no stray keys from Z1 lift glitches.
8. **The 3GS build** (section 9).

## 8. Size estimate

- **Code.** About 150 to 250 lines of Objective-C in `VOTElementManager.m`, `VOTRotor.m`,
  `VOTWorkspace.m` and `VOTInternal.h`, plus about 40 lines in `check_vot.sh` and 60 to 100 lines in
  `components/touchtyping.sh` and `payload.py`. Apple's version of the Touch Typing part is about
  1 to 1.2 KB of Thumb-2. VOT2G builds ARM mode, so expect about 2 to 4 KB of `__text`.
- **Payload.**
  - `vot` grows by 4 to 8 KiB in file size, since segments grow in 4 KiB pages. Today's VOT2G armv6
    `vot` is 301,104 bytes, with `__text` of 129,652 bytes.
  - Strings: three keys. Merged into 30 `VOTLocalizedStrings.strings` files, that adds at most one
    512-byte tar block per file, about 15 KiB. As a separate VOT2G table in 10 `.lproj` folders, it is
    about 10 KiB.
  - Total: about 10 to 25 KiB, against 1.20 MiB of headroom (section 6).
- **Effort.** Section 7 steps 1 to 6 are about two working days once the decompile is in. Most of that
  is settling the unknowns and the parity allow-list. Phone testing comes on top.

## 9. What is the same for the 3GS build

- The same source change, the same three strings, the same rotor item and the same penumbra. The 3GS
  and the 2G both run 3.1.3 UIKit with identical 320 x 480 keyboards, and Touch Typing adds no new
  imports. So the flagged VOT2G `vot` serves both. An armv6 executable runs on the 3GS's Cortex-A8
  against its armv7 system libraries; an armv7 slice is optional, for speed only.
- The 3GS already has Apple's VoiceOver and every resource, so a 3GS install needs only the new `vot`
  and the three strings. That is about 0.3 MB, with no root filesystem grow and no 512 MiB limit.
- What is different on the 3GS:
  - Apple's own armv7 `vot` is replaced by VOT2G's port. Any parity gap in the port reaches 3GS users,
    so keep the stock `vot` as a backup.
  - There is no install route yet. The README only describes 2G routes, through a custom IPSW or a
    live install, so a 3GS live-install mode is new work.
  - The Zephyr 1 lift risk does not apply.

## 10. iPhone OS 3.2 vs 3.2.2

Stephen asked whether 3.2.2 added languages. It did not. The firmware compared:
- iPad1,1 3.2.2 (7B500), from
  `https://secure-appldnld.apple.com/iPad/061-8801.20100811.CvfR5/iPad1,1_3.2.2_7B500_Restore.ipsw`.
  It is 479,001,595 bytes with SHA-1 `68b613f78581d36eab96aa5a007001dff142baa3`. ipsw.me and AppleDB
  agree, and the download matched.
- Its RootFS key (`018-8370-001.dmg`) is in Legacy iOS Kit's keys repository at the commit
  `FW_KEYS_URL` pins, under `iPad1,1/7B500`. The repo's `dmg extract` decrypts it to a readable
  HFS+ image.

The same folders were compared as in section 2: the VoiceOver parts listed in `firmware.conf`.

- **Files.** Both versions have the same 1,270 files, with none added or removed. 1,152 are
  byte-identical, including:
  - all 9 `VOTLocalizedStrings.strings` and every other `.lproj` table;
  - every sound and plist;
  - all 292 files under `TTSResources`: 33 Vocalizer voices, `common` and `language_fallbacks.plist`.
- **The 118 changed files** are only executables and their `_CodeSignature/CodeResources`.
- **`vot`.** Both copies are 272,848 bytes, with the same 152,844-byte `__text`, the same 99 classes,
  the same Objective-C metadata, imports, linked libraries and strings. The 3.2.2 SHA-1 is
  `39aab7eac8d4601672863cfedad5542fdc1ae4d8`. Of the file, 36 bytes differ: 16 in the `LC_UUID` load
  command and 20 in the code signature. Every section is byte-identical, so `_handleIdle:`, the
  typing-mode rotor, the `TypingMode` keys and every other Touch Typing piece are unchanged.
- **Other binaries.** `voiced`, UIKit.axbundle, SpringBoard.axbundle, AccessibilitySettings and
  ZoomTouch are the same: same size and identical sections; only the UUID and signature differ.
- **The system as a whole.** Both versions have 1,443 `.lproj` folders, the same 9 UI languages
  (SpringBoard, Preferences and UIKit) and the same 36 `TextInput` keyboard bundles.

**Recommendation:** base the work on 3.2 (7B367).
- It is already in `firmware.conf`, it is the version analysed above, and it is 42 KB smaller.
- 3.2.2 gives nothing more for Touch Typing or for languages.
- The build-time string extraction can also accept a user's 3.2.2 IPSW, since its strings are
  byte-identical. Add its URL and SHA-1 as a second accepted source, not a replacement.
- More iPad languages would have to come from a later iPad firmware (4.x). That has not been checked
  here, and it would no longer be the 3.2 `vot`.

## 11. What was not determined (before the decompile)

Section 12 settles these. They needed the decompile in step 2:
- the exact rotor conditions, the default mode, the role of `kAXButtonTrait`, and how split-tap and
  double-tap behave in Touch Typing mode;
- whether 3.2 also changes behaviour inside `_handleTracking:` in Touch Typing mode. The string and
  reference evidence shows no Touch Typing reference there, only `keyboardKeyPenumbra:`.

The 3.1.3 shared cache was checked for each 3.2 import through its symbol strings, not through a
dyld export-trie walk. Re-check with `scripts/inspect_dsc.py` before relying on any single symbol.

## 12. Implementation (2026-11-29)

### 12.1 What the decompile settled

The iPad 3.2 `vot` was decompiled with the repository's own pipeline (`scripts/decompile.sh`, Ghidra
12.1.4, `scripts/gen_ghidra_annotations.py`): 812 functions in 76 seconds. The output went to the
ignored `build/ghidra_ipad32/` and is not committed. These functions were read: `_handleIdle:`,
`keyboardKeyPenumbra:`, `_handleRotorTypingModeMovement:withEvent:`, `init`,
`_handleSearchRotorMovement:event:` and `_handleTracking:` of `VOTElementManager`; `init`,
`updateRotorForElement:application:`, `currentRotorString` and `_moveRotor:didWrap:` of `VOTRotor`;
`_processIdle:`, the gesture-event path that calls it, and `gestureSplitTappingCallbackWithFactory:` of
`VOTEventFactory`; `-[VOTElementManager _handleSimpleTap:]`; and `-[VOTElement performSimpleTap]`.

- **When the rotor offers Typing mode.** On a keyboard key (`kAXKeyboardKeyTrait`); otherwise on an
  element with a text cursor (`kAXHasTextCursorTrait`). The item is never preselected; the rotor's
  remembered type is kept as for every other item. In 3.2 it is rotor type 0x11, placed after
  text operations and zoom. The 3.1.3 bit-mask rotor gets it as `kVOTRotorTypeTypingMode` (0x2000),
  after zoom, which keeps the same order for the items 3.1.3 has.
- **The default mode.** `init` reads vot's own `TypingMode` preference (`VOTConfiguration`); without
  one the mode is Standard. The modes are an array (Standard, Touch typing).
- **The typing-mode rotor.** A flick down moves to the next mode and a flick up to the previous one
  (direction 1 or 2, as for the other rotor items); both ends wrap, and an unknown saved value moves
  to the first mode. The new mode's name is spoken from `VOTLocalizedStrings` (the mode string is the
  key) and saved under `TypingMode`.
- **Lift to type** (`_handleIdle:`). Only in Touch typing mode, and only when the idle event's info
  100 (SpringBoard says the touch simulates a press) is false. Then, for the element VoiceOver last
  spoke (the scrubber element): if it has the keyboard-key trait and not the button trait, and the lift
  point is inside its frame grown by `keyboardKeyPenumbra:` on every side (`CGRectInset` with the
  negative penumbra, then `CGRectContainsPoint`), `performSimpleTap`. The rest of `_handleIdle:` is
  unchanged.
- **The lift point.** 3.2's `_processIdle:` makes the idle event a simple event (not a touch event),
  sets its touch point to the gesture factory's last position, and sets info 100 from the
  simulates-press flag. It is called from the same two places as 3.1.3's `_processIdle`.
- **Why the button trait.** An element with the keyboard-key trait that is also a button is never
  typed on lift; it still needs a double tap. Several elements other than keyboard keys carry the
  keyboard-key trait. In VOT2G's 3.1.3 accessibility bundles, which follow the 3GS's:
  - the Calculator's keys are keyboard key plus button (`src/CalculatorAX/CalculatorAXKeypad.m`), so
    Touch typing leaves them alone;
  - the keyboard's own keys (`src/UIKitAX/UIKAXKeyboard.m`: keyboard key plus plays sound, plus
    selected for the chosen emoji category), the phone keypad (`src/TelephonyUIAX/TelephonyUIAX.m`)
    and the passcode keypad (`src/PreferencesAX/PreferencesAXCategories.m`) have no button trait, so
    Touch typing types them on lift.

  That this is the reason for the check (a calculator should not fire on lift) is an inference; which
  iPad elements carry both traits was not determined, because the 3.2 bundles were not decompiled.
- **Double tap and split tap in Touch typing.** Neither `_handleSimpleTap:` nor the split-tap callback
  checks the typing mode. Both activate the focused element exactly as in Standard typing, so a double
  tap still types the key.
- **The penumbra.** `keyboardKeyPenumbra:` is `min(width - width / 6, 33)`, the same rule 3.1.3 uses
  inline while tracking. 3.2's `_handleTracking:` calls it in the same place and compares it with the
  distance from the key's centre, as 3.1.3 does. Nothing else in tracking depends on the typing mode.
- **Tapping a key.** 3.2's `performSimpleTap` plays `Sounds/Select.aiff` only for elements that
  support activate and for iPad touch containers, not for keyboard keys. For a key it taps the centre,
  as 3.1.3 does, so VOT2G's existing `performSimpleTap` is used unchanged.
- **Left out, because they belong to other 3.2 features.** `_handleIdle:`'s hiding of the visual rotor
  and its phonetics reset, the window context id on taps, the 3.2 CFArray rotor and its
  `_AXSVoiceOverTouchCopyRotorItems`, and 3.2's dropping of the web rotor items on keyboard keys.
  Everything outside Touch Typing stays 3.1.3's.

### 12.2 What was built

Everything is behind `VOT2G_TOUCH_TYPING=1`, which is off by default:

- `src/VoiceOverTouch/VOTTouchTyping.h`: the three pure decisions (penumbra, lift to type, next mode),
  shared with the host test.
- `VOTInternal.h`:
  - the ivars `_availableTypingModes` and `_typingMode`, appended after the 3GS layout, so the
    instance size goes from 109 to 120 and no 3GS offset moves;
  - the globals `kVOTTypingModeStandard` and `kVOTTypingModeTouchTyping`;
  - `kVOTRotorTypeTypingMode`.
- `VOTElementManager.m`:
  - in `init` and `dealloc`, the mode state;
  - in `_handleIdle:`, lift to type;
  - in `_handleTracking:`, the penumbra now comes from `keyboardKeyPenumbra:`;
  - in `_handleSearchRotorMovement:event:`, the new rotor case;
  - the two 3.2 methods, after the 3GS methods.
- `VOTRotor.m`: the item, its spoken name, and the bit walk over 14 bits instead of 13.
- `VOTWorkspace.m`: `_processIdle` puts the lift point and info 100 on the idle event.
- `scripts/m5/build_vot.sh`: passes the flag.
- `scripts/m5/check_vot.sh` with `scripts/m3_parity.py --allow/--allow-source`:
  - the 3GS reference plus `scripts/m5/touchtyping_allow.txt` (`scripts/m5/touchtyping_allow.py`):
    2 ivars, 2 methods, 4 CFStrings and 4 exports;
  - each entry is taken from the iPad's 3.2 `vot`, method type encodings included, and fails the
    check when the iPad's `vot` lacks it;
  - plus the host test.
- `scripts/vot2g/firmware.sh --ipad`, `--ipad-only` and `--ipsw-ipad FILE`:
  - checks the IPSW's SHA-1 against 3.2 or 3.2.2 (`firmware.conf`);
  - fetches the RootFS key from Legacy iOS Kit's keys repository;
  - decrypts the root filesystem and extracts `VoiceOverTouch.app` to `vot/ipad_3.2`;
  - deletes the 1,000 MiB image again.
- `scripts/vot2g/payload.py --touch-typing auto|yes|no`:
  - with the flag, each `VoiceOverTouch.app/<lang>.lproj/VOTLocalizedStrings.strings` gets the three
    keys from the user's iPad firmware, that language's where the iPad has it, else the iPad's
    English; 3GS keys are never changed;
  - refuses a flagged `vot` without the strings, and the other mismatches.
- `bootstrap.sh`:
  - asks the Touch Typing question before the firmware step;
  - adds `--ipad` to the firmware step and the flag to the build;
  - takes `--ipsw-ipad`.
- `scripts/vot2g/components/touchtyping.sh run`: checks, or makes up for a missing extraction or
  build, and renews the build stamp.

No decompiled code and no Apple text is in the source. The identifiers (selector, ivar and key names)
are the interface vot must keep to be compatible, as everywhere else in `src/VoiceOverTouch`.

### 12.3 Tests (macOS, Apple silicon)

- **Unflagged build.**
  - `scripts/vot2g/build_all.sh` of unchanged `origin/main` (2155511): exit 0 in 194 s.
  - The same with the Touch Typing change: exit 0 in 157 s, every check at 0 hard failures.
  - `vot` and `test_m4` are byte-identical to the unchanged build.
  - `check_vot.sh` and `m3_parity.py` from `origin/main` print the same 73 lines on this `vot` as
    the new ones.
- **Flagged build.** `VOT2G_TOUCH_TYPING=1 scripts/vot2g/build_all.sh`: exit 0 in 153 s, every check
  at 0 hard failures. For `vot`: exact 26/26 class match against the 3GS plus the allow-list (598/598
  method encodings), 4 extra exports and 4 extra CFStrings (all the iPad's), and ARM1176 only.
- **Allow-list negative checks.**
  - An allow-list missing `keyboardKeyPenumbra:` fails ("extra" method).
  - An invented entry fails ("not a method of the 3.2 VOTElementManager").
  - No allow-list fails on the instance size (120 against 109).
- **Host test** (`scripts/m5/test_touchtyping.sh`): 20 of 20 pass, using CoreGraphics' own
  `CGRectInset` and `CGRectContainsPoint` (48 of 48 with the control keys, section 12.5).
- **Firmware step.** `firmware.sh --ipad-only --ipsw-ipad <3.2 IPSW>`: exit 0 in 9 s, and the
  extracted `vot` is identical to the one analysed. A second run reports it already extracted, and a
  wrong file is refused by SHA-1.
- **Component.** `components/touchtyping.sh run` on an unflagged build rebuilds and restamps (exit 0,
  12 s). Its tar is byte-identical to the full flagged build's. `bootstrap.sh --dry-run
  --touch-typing yes` shows the iPad step, the build and the check (exit 0).
- **Payload.** The tars were checked: all 30 `VOTLocalizedStrings` tables have the three keys, the
  119 3GS keys are unchanged, and 9 languages have their own text, the others English.
- **Size** (flagged against unflagged):
  - `vot` grows by 512 bytes (301,088 to 301,600; `__text` 127,416 to 128,752);
  - the strings grow by 4,001 bytes over 30 tables;
  - the tar's data grows by 4,096 bytes, while the tar file stays 50,391,040 bytes (48.06 MiB,
    counted as 49 MiB) in both;
  - English-only: 9,553,920 bytes in both;
  - so the first grow is unchanged. `test_restore_hooks.sh` with the real flagged tar gives
    452 + 49 = 501 MiB with this repository's `restore.sh`. The latest Legacy iOS Kit's 512 MiB
    is unchanged too, since the tar still counts 49 MiB; that was not re-run here.

### 12.4 Not verified

- **No phone was available** when this section was written (the first phone test is in 12.5). Still to try there:
  - typing on lift and the rotor item;
  - the spoken names;
  - the Zephyr 1 lift position and the stray-key risk (section 6);
  - landscape keyboards and secure fields;
  - reading the payload's `VOTLocalizedStrings.strings` on the phone. Python's `plistlib` writes
    them as binary plists, as it already does for the device-tested `M68AP.plist`.
- **3.2.2.** `--ipsw-ipad` with a 3.2.2 IPSW was not run end to end: the downloaded copy had been
  removed from the scratch folder. The code path is the same as for 3.2, with the other SHA-1 and
  build.
- **Linux.** The flagged build on Linux was not run, and neither were `measure_partition.sh` and a real
  Legacy iOS Kit IPSW build, since there was no Legacy iOS Kit checkout on this machine.

### 12.5 Control keys (after the first test on a phone, 29 November 2026)

Stephen tried the flagged `vot` on his iPhone 2G (iPhone OS 3.1.3) and asked that keys such as shift,
the number keys, delete and return / search / go stay double-tap keys (his words: "keys such as shift,
numbers, delete and return / search / go should be double-tap targets").

- **What the iPad does.** Its 3.2 `vot` only skips keys with the button trait (section 12.2). The
  keys get that trait from the iPad's 3.2 `UIKit.axbundle`:
  `-[UIAccessibilityElementKBKey accessibilityTraits]` (IMP `0x18295`) starts from keyboard key plus
  plays sound, compares `[_key name]` with `Return-Key`, `Shift-Key`, `More-Key`,
  `International-Key`, `Dismiss-Key`, `Tab-Key`, `Delete-Key` and `Handwriting-Input`, and checks
  `variantType` against `UIKBKeyVariantsTypeImmediateAccents`; any match adds
  `UIAccessibilityTraitButton`. Its `-[UIAccessibilityElementRomanKBKey accessibilityTraits]`
  (`0x3e25`) does not. The 3GS's 3.1.3 bundle, which VOT2G ports (`src/UIKitAX/UIKAXKeyboard.m`), adds
  the button trait to no keyboard key. So the iPad already behaves as Stephen asks; the first
  reimplementation missed it because it is in the bundle, not in `vot`. This was read from the
  disassembly with its string and symbol references resolved; it was not run.
- **What VOT2G does.** Adding the button trait in VOT2G's `UIKit.axbundle` would also make VoiceOver
  say "button" on those keys in both modes, change the bundle that is the exact 3GS port, and need
  every app to load the bundle again. So `vot` recognises them itself instead, by their spoken label
  (`VOTTouchTyping.h`, `kVOTTouchTypingControlKeyStringKeys`): shift, delete, the passcode keypad's
  delete (`pin.key.backspace`), the international key, the more keys (`more.key`, `.letters`,
  `.numbers`, `.symbols`, `.phone`, `.glyph`, `.handwriting`) and the eleven return-key variants. The
  labels are read once, on the first lift in Touch typing, from every language of `UIKit.axbundle`
  and `Preferences.axbundle` on the phone, so the check does not depend on the language. The space
  bar is not a control key. The iPad's Dismiss and Tab keys and handwriting input do not exist on the
  3.1.3 keyboards. This part is VOT2G's own addition: the paths and keys are C strings, so `vot`
  gains no CFStrings, methods or exports beyond the allow-list; it imports `NSFileManager`.
- **Tests.** The host test checks each of the 22 keys (not typed on lift), that the table has exactly
  those keys, that the space bar is still typed on lift, and that passcode digits are not control
  keys: 48 of 48 pass. With the 3GS firmware present, `test_touchtyping.sh` also checks that every
  control key has an English label and that none of the 506 labels in all languages is also the label
  of the space bar, a passcode digit or a single character.
- **Size.** The flagged `vot` is 318,432 bytes (the unflagged one stays 301,088 and byte-identical to
  2155511's): the code grows by about 2 KiB and the `__TEXT` segment crosses a 16 KiB boundary. The
  multilingual tar grows by about 17 KiB and still counts 49 MiB; that was not re-measured.

### 12.6 Direct Touch Typing (VOT2G's third mode, 29 November 2026)

Stephen's next request (his words): "Put that first version under a third rotor option in typing mode
called "Direct Touch Typing", as this is how modern versions of iOS use the keyboard. I actually liked
the semi-broken version, but it just needs to be its own mode under the "Typing Mode" rotor item".

- **Modes.** The rotor's Typing mode item now cycles Standard typing, Touch typing and Direct Touch
  Typing (down: forward; up: back; both ends wrap, as before). The mode is saved under `TypingMode` as
  `TypingModeDirectTouchTyping`, the third name in `kVOTTouchTypingModeNames` (`VOTTouchTyping.h`).
- **Behaviour.** Direct Touch Typing is the first VOT2G Touch typing: every keyboard key that is not
  also a button is typed on lift, control keys included. Touch typing keeps the iPad's control-key
  rule (12.5). Buttons, simulated presses and the reach count in both.
- **Not the iPad's.** The 3.2 `vot` has two modes. The third mode's key and English name are VOT2G's;
  the name is the one later iOS versions use for this mode, as Stephen wrote it. No translation from
  Apple's firmware is on this machine, so `payload.py` adds the English text to every
  `VOTLocalizedStrings` table (`TT_VOT2G_STRINGS`), and `vot` falls back to it when a table lacks it.
  The mode name is made from a C string, so `vot` still has only the allow-list's CFStrings.
- **Tests.** The host test adds Direct Touch Typing's lift decisions (control keys typed on lift in
  Direct only, buttons and simulated presses not), the three-mode rotor in both directions, and the
  saved names: 71 of 71 pass. `test_touchtyping.sh` also checks that `payload.py` adds the same key and
  name that `vot` uses. The unflagged `vot` is still byte-identical to 2155511's; the flagged one is
  318,464 bytes.

### 12.7 Two options: Touch Typing and Direct Touch Typing (29 November 2026)

Stephen (his words): "Now I know that the way that iOS 3.2 was didn't even have that feature yet, so
we're majorly growing iOS' accessibility stack for these devices beyond what Apple had even put in. Make
both Touch and Direct Touch Typing y/n questions in the build / deployment scripts".

- **Flags.** `VOT2G_TOUCH_TYPING=1` keeps its meaning (the iPad's Touch typing); the new
  `VOT2G_DIRECT_TOUCH_TYPING=1` builds Direct Touch Typing. `VOTInternal.h` defines both to 0 when unset
  and `VOT2G_TYPING_MODES` for the shared machinery (rotor item, saved mode, lift handling). With
  neither, none of it is compiled and `vot` is byte-identical to 2155511's.
- **Modes.** The rotor lists Standard typing plus the built-in modes, in the order Standard, Touch,
  Direct (`VOTTouchTypingAvailableModes`). A saved mode that is not built in counts as Standard (the
  preference is left alone). `vot` carries the C string `VOT2G typing modes: standard[ touch][ direct]`
  so `payload.py`, `check_vot.sh` and the component can tell which modes it has.
- **Direct Touch Typing alone needs no iPad firmware.** Every typing-mode build has the same 3.2
  interface additions (both mode name CFStrings and exports, as the allow-list says), so one allow-list
  holds for all three. Its resolved form (ivar types, method encodings, CFString lengths, export names)
  is committed as `scripts/m5/touchtyping_allow_resolved.txt`; `check_vot.sh` uses the iPad's `vot` when
  it is there and then checks that the snapshot still matches it, else uses the snapshot. `payload.py`
  needs the iPad's strings only for Touch typing; for Direct alone it uses them when present (9
  languages), else VOT2G's English words for the rotor item and Standard typing.
- **Scripts.** `bootstrap.sh` asks two questions (`--touch-typing`, `--direct-touch-typing`), fetches the
  iPad firmware only for Touch Typing, and exports both flags; `components/touchtyping.sh` builds and
  checks whichever were chosen (`describe-direct` gives the second question); `payload.py` takes
  `--direct-touch-typing auto|yes|no` too.
- **Tests.** `scripts/m5/test_typing_mode_builds.sh` builds the four combinations: each at 0 hard
  failures with the modes it should have; "none" with no typing-mode strings and byte-identical to the
  2155511 `vot`; the payload with and without the iPad firmware (Touch refuses without it, Direct alone
  does not); and Direct alone checked from the snapshot. The host test adds each combination's mode list:
  73 host checks, 76 with `test_touchtyping.sh`'s firmware and payload checks. Sizes: none 301,088; Direct only 301,760; Touch only 318,464; both 318,592 bytes.
