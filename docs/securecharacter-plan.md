# SecureCharacter for VOT2G: porting plan

Status: planned on 30 November 2026 from a read-only look at the iPad's iPhone OS 3.2 VoiceOver
(iPad1,1, 7B367) next to the iPhone 3GS's iPhone OS 3.1.3 VoiceOver (iPhone2,1, 7E18) and the
iPhone 2G's iPhone OS 3.1.3 UIKit (iPhone1,1, 7E18). Sections 1 to 6 are the plan; section 7 records
what was built and tested. Nothing has been tried on a phone.

Stephen's words (30 November 2026): "I want the user to have the ability to use VOT as it was back
in 3.1.3 or have the improvements brought in 3.2." SecureCharacter is one of those improvements. It
is built only with `VOT2G_SECURE_CHARACTER=1`, so without it VOT2G stays the 3.1.3 port.

## 1. Summary

- Today, typing into a secure (password) field on the 2G, VoiceOver speaks every character, in
  every typing mode. On the iPad's 3.2, VoiceOver plays `Sounds/SecureCharacter.aiff` instead.
- The feature has two halves, both missing from 3.1.3:
  - **UIKit.axbundle** sends an announcement, `kAXAnnouncementTypeSecureTextEntrySound`, when the
    keyboard inserts or deletes text in a secure field;
  - **vot** plays `Sounds/SecureCharacter.aiff` when that announcement arrives, and says nothing
    else for the change.
- No 3.1.3 library has the constant, and no 3.1.3 firmware has the sound. VOT2G defines the constant
  itself, with the value the iPad's 3.2 AXRuntime gives it. The sound comes from the user's own iPad
  firmware at build time, like the Touch Typing strings. It is never committed.
- One part has to be adapted. 3.1.3 and 3.2 echo typed characters in different places, so suppressing
  the echo cannot be a straight copy (sections 2.3 and 3).

## 2. What the decompile settled

The iPad's `UIKit.axbundle` (401,440 bytes, SHA-1 `a065a6acd9eb730e872afa08a78a2eb002ca3ccc`) was
decompiled with the repository's pipeline (`scripts/gen_ghidra_annotations.py` with the iPad's dyld
cache, then `scripts/decompile.sh`), into the ignored `build/ghidra_ipad32/`. The iPad's `vot` had
already been decompiled for Touch Typing (docs/touchtyping-plan.md, section 12.1). Addresses below are
the iPad's.

### 2.1 Who sends the announcement, and when

- Only three files of the iPad's root filesystem mention `SecureTextEntrySound` (`grep -a` over
  `System/Library`, `Applications` and `usr/lib`): `UIKit.axbundle/UIKit`, `vot` and the dyld shared
  cache. The cache holds the constant, which `AXRuntime` defines. Neither the 3GS nor the 2G 3.1.3
  shared cache, nor any 3GS VoiceOver file, has the string or `SecureCharacter`.
- `AXRuntime` (iPad, decached): `_kAXAnnouncementTypeSecureTextEntrySound` points at the CFString
  `AXAnnouncementTypeSecureTextEntrySound` (38 characters), next to the three constants 3.1.3 already
  has (`...ReorderSound`, `...ScrollSound`, `...StopSpeech`). Each one's value is its own name without
  the leading `k`.
- The iPad's `UIKit.axbundle` imports the constant and uses it in exactly two methods, which 3.2 adds
  to the `UIKeyboardImpl` safe category:
  - `-[UIKeyboardImplAccessibility(SafeCategory) callShouldInsertText:]` (`0x19e38`, `c12@0:4@8`);
  - `-[UIKeyboardImplAccessibility(SafeCategory) callShouldDelete]` (`0x19da8`, `c8@0:4`).

  Both do the same thing. They call UIKit's own method first. Only when it returns YES (the text
  view accepted the insertion or deletion), they test `[[self textInputTraits] isSecureTextEntry]`,
  the keyboard's own traits. If it is set, they post `UIAccessibilityAnnouncementNotification` with
  `kAXAnnouncementTypeSecureTextEntrySound`. Then, secure or not, they post
  `UIAccessibilityValueChangedNotification` with no argument, and they return UIKit's answer.
- Neither method reads the typing feedback setting, so the sound does not depend on it.
- The 2G's 3.1.3 UIKit has both methods, with the same type encodings, and `-[UIKeyboardImpl
  textInputTraits]` and `-[UITextInputTraits isSecureTextEntry]`. Resolving its PC-relative selector
  references (decached from the 2G cache) shows the same call path as 3.2:
  - `-[UIKeyboardImpl addInputString:fromVariantKey:]` calls `callShouldInsertText:`, which asks the
    text view `keyboardInput:shouldInsertText:isMarkedText:`;
  - `-[UIKeyboardImpl deleteFromInput]` calls `callShouldDelete`, which asks `keyboardInputShouldDelete:`.

  The text views that answer are `UITextField`, `UITextView`, `UIFieldEditor` and `UIWebDocumentView`.
  So the iPad's hook points exist on the 2G and are reached for every key.

### 2.2 What it replaces in the bundle

In 3.1.3 (the 3GS bundle, which VOT2G ports in `src/UIKitAX/UIKAXText.m`), the ValueChanged post for
typing lives in the text views: `keyboardInputShouldDelete:` and
`keyboardInput:shouldInsertText:isMarkedText:` of `UITextField`, `UITextView` and `UIWebDocumentView`.
The iPad's 3.2 bundle has none of those six methods. It moved the ValueChanged post into the two
`UIKeyboardImpl` methods above and added the announcement there. The bundle suppresses nothing
itself: it has no other secure-field change.

### 2.3 Who speaks a typed character, and where the echo is suppressed

- **3.1.3: vot, in `-[VOTElementManager _handleSimulatedPress:]`.** A typed key comes back to vot as a
  simulated press (double tap, split tap, and Touch typing's tap on lift all go through SpringBoard's
  simulated press). For a keyboard key, with typing feedback 0 or 2, vot speaks the key's own text.
  `_handleValueChangedNotification:` speaks only deletions, finished words and pastes, never one
  inserted character (analysis/m5_notes_vot.md). The bundle only gives the key its label.
- **3.2: vot, in `_handleValueChangedNotification:`** (`0x1f0b0`). 3.2 moved the character echo there:
  one inserted character is read from the field's new value and spoken with typing feedback 0 or 2.
  The method's first test, straight after `_updateFirstResponder`, is whether the first responder has
  `kAXSecureTextFieldTrait`; if it has, the method returns and speaks nothing. That covers
  insertions and deletions, and the typing buffer is left alone. In 3.2, `_handleSimulatedPress:`
  (`0x1b760`) returns without speaking for a keyboard key that is not a button. Only button keys are
  spoken, whatever the typing feedback, and 3.2's bundle makes shift, delete, return, more,
  international, dismiss, tab and handwriting keys buttons (`-[UIAccessibilityElementKBKey
  accessibilityTraits]`, `0x18294`).
- **3.2's answer to the announcement:** `-[VOTElementManager _handleAnnouncement:]` (`0x15d00`) tests,
  in this order: reorder sound, scroll sound, secure text entry sound, stop speech. Then it treats
  the announcement as an attributed string, or else as plain text to speak. For the secure one it
  calls `playSoundFast:` with `Sounds/SecureCharacter.aiff`. That sound is a CFString of the iPad's
  `vot`.

So on the iPad, a character typed into a secure field makes no speech (the simulated press is silent
for character keys, and the value change is skipped for a secure field). The bundle's announcement
plays the sound. Control keys are still spoken, because they are buttons.

### 2.4 How a secure field is recognised

- **For the sound: by the keyboard.** The bundle tests `isSecureTextEntry` on the keyboard's
  `textInputTraits`, at the moment of typing.
- **For silence: by the trait.** vot tests `kAXSecureTextFieldTrait` on the first responder element.
  Both bundles set that trait from the same source, `isSecureTextEntry` of the field's input traits
  (`-[UIView(UIAXTextField) _accessibilityTextAreaTraits]` in 3.2; the same method in VOT2G's 3.1.3
  port, `src/UIKitAX/UIViewAccessibility.m`). In VOT2G, `kAXSecureTextFieldTrait` and
  `UIAccessibilityTraitSecureTextField` are both `0x1000000`.

### 2.5 The sound file

`VoiceOverTouch.app/Sounds/SecureCharacter.aiff` in the iPad's firmware: 24,030 bytes, AIFF, mono,
44.1 kHz, 16-bit PCM, 0.23 s, SHA-1 `20c7885c743621317e31af25ce6b8ca9531f2160`. It is the same format
as the 3GS's own `Drill.aiff`, which 3.1.3's AudioServices already plays.

## 3. What is inferred, not settled

- **Where the 2G echoes in a secure field.** VOT2G keeps 3.1.3's echo point,
  `_handleSimulatedPress:`. Copying only 3.2's early return in `_handleValueChangedNotification:`
  would leave the key still spoken on the press. The adaptation is VOT2G's own, though it follows
  3.2's rule: in a secure field, a keyboard key that types a character is not spoken on the press. A
  key that is a button, or a control key, still is.
  - The 3.1.3 bundle gives no keyboard key the button trait. So control keys are recognised by
    their spoken label, with the table Touch Typing already uses (`VOTTouchTyping.h`, docs/
    touchtyping-plan.md section 12.5).
  - The first responder is asked afresh at the press: the cached one can be out of date when focus
    has just moved into a new field.
- **Order of the two notifications.** On the iPad the announcement comes before ValueChanged; on
  VOT2G, ValueChanged is posted inside UIKit's own `callShouldInsertText:` (by the 3.1.3 text views),
  so it comes first. vot handles both on its own thread, both with cancel mask 0, and with
  SecureCharacter the ValueChanged handler ignores a secure field. So the order should not matter.
- **Keypads that bypass the keyboard.** The lock screen's passcode keypad (`SBDeviceLockKeypad`, a
  `TPPhonePad`) types with `-[UIPasscodeField appendString:]`, not through `UIKeyboardImpl`, so no
  sound is sent for it, on the iPad either. Its digits stay silent only if the first responder at
  that moment is a secure text field; the keypad needs no first responder, so we expect them to be
  spoken as before. Not checked on a phone.
- **Web password fields.** `UIWebDocumentView` input goes through the same `UIKeyboardImpl` methods,
  so the sound should play when WebKit's password input sets `isSecureTextEntry` in its traits.
  vot's silence then depends on whether the web element carries `kAXSecureTextFieldTrait`. Neither is
  checked.
- **Paste.** `-[UITextField paste:]` asks the text view directly, not through `callShouldInsertText:`,
  so pasting into a secure field plays no sound. That is the 2G's UIKit; the iPad's was not checked.

## 4. What to build

Everything is behind `VOT2G_SECURE_CHARACTER=1`, off by default. With it off, `vot` and
`UIKit.axbundle` must be byte-identical to de4e063's builds.

1. **The constant, VOT2G side.** A shared header, `src/include/VOT2GSecureCharacter.h`, holds the
   value `AXAnnouncementTypeSecureTextEntrySound`, the sound path, and vot's two pure decisions (for the
   host test). The bundle and vot each make their own CFString from it. Nothing is exported, and
   AXRuntime is unchanged.
2. **UIKit.axbundle** (`src/UIKitAX/UIKAXKeyboard.m`): the two 3.2 methods in
   `UIKeyboardImplAccessibility (SafeCategory)`, with the iPad's names and encodings. Each calls
   UIKit's method and, when that returns YES and the keyboard's traits are secure, posts the
   announcement.
   - Unlike the iPad, they do not post ValueChanged, because VOT2G keeps 3.1.3's posts in the text
     views (a second post would read the value twice).
   - The six 3.1.3 text-view methods stay as they are.
3. **vot** (`src/VoiceOverTouch/VOTElementManager.m`):
   - `_handleAnnouncement:` gets the secure branch, in 3.2's place (after the scroll sound), and
     plays `Sounds/SecureCharacter.aiff`;
   - `_handleValueChangedNotification:` returns when the first responder is a secure text field, as
     in 3.2;
   - `_handleSimulatedPress:` does not speak a keyboard key in a secure field unless it is a button
     or a control key (section 3).

   Touch Typing's control-key table is compiled in for SecureCharacter too. No method, ivar or export
   is added, so vot's Objective-C metadata stays the 3GS's.
4. **Builds:** `scripts/m5/build_vot.sh` and `scripts/m5/build_uikit_ax.sh` pass the flag. Build the bundle
   with Homebrew's llvm@21: with it, de4e063's sources reproduce the committed `UIKit.axbundle` and
   `vot` byte for byte.
5. **Checks** (section 5).
6. **Firmware, payload and component:**
   - `firmware.sh --ipad` also checks that it has the iPad's `Sounds/SecureCharacter.aiff`
     (`VoiceOverTouch.app` is extracted whole), its `UIKit.axbundle/UIKit` and its `AXRuntime`,
     decached from the iPad's shared cache (the last two are for the checks only);
   - `payload.py --secure-character auto|yes|no` adds the sound from the user's iPad firmware. It
     refuses without the sound, and when `vot` and `UIKit.axbundle` disagree: a bundle that sends
     the announcement to a vot that does not know it would have the name read aloud, and a vot
     that is silent in secure fields without the bundle's sound would type silently;
   - `scripts/vot2g/components/securecharacter.sh` checks or rebuilds both binaries and keeps the
     typing modes the staged `vot` has.
   - `bootstrap.sh` takes `--secure-character yes|no` (default no) and asks no new question. The
     later "3.2 enhancements" question can set it together with Touch Typing.

## 5. Checks

- `check_vot.sh` with the flag: the CFString check allows `Sounds/SecureCharacter.aiff` (a CFString of
  the iPad's `vot`) and `AXAnnouncementTypeSecureTextEntrySound`. That second value comes from a
  constant the iPad's `vot` imports, read from the iPad's `AXRuntime`. The allow-list is
  `scripts/m5/securecharacter_allow_vot.txt`. Without the iPad firmware, a committed snapshot of it
  is used.
- `check_uikit_ax.sh` with the flag:
  - the two methods are added to the 3GS reference with the iPad's encodings (845 methods instead of
    843);
  - the CFString, and the selectors `callShouldDelete`, `callShouldInsertText:` and
    `isSecureTextEntry`, are allowed, each checked against the iPad's bundle
    (`scripts/m5/securecharacter_allow_uikit.txt`);
  - the new methods' reference sets are compared with the iPad's. The one known difference is the
    ValueChanged post the iPad makes and VOT2G leaves to the text views.
  - Without the flag, every check stays exact, and the vot and bundle stay byte-identical.
- A host test (`scripts/m5/test_securecharacter.sh`):
  - vot's decisions (silent key, skipped value change);
  - the constant and sound path against the snapshot;
  - with a flagged `vot` built, its `_handleAnnouncement:` reference set against the iPad's.
- A build matrix (`scripts/m5/test_securecharacter_builds.sh`):
  - flag off, byte-identical;
  - flag on, with and without Touch Typing;
  - the payload with and without the iPad firmware.

## 6. Phone tests still to do (Stephen)

- A password field (Safari's or Mail's settings, the Wi-Fi password) in Standard typing, Touch typing
  and Direct Touch Typing: the sound and no character spoken, for letters, digits and space; shift,
  delete, return and the more key still spoken.
- Deleting in a password field: the sound; nothing spoken.
- An ordinary text field: unchanged.
- The lock screen passcode keypad and the Settings passcode screen: are the digits still spoken
  (section 3)?
- A web page's password field.
- Typing feedback set to words or nothing: the sound still plays in a password field, as on the
  iPad.

## 7. Implementation (30 November 2026)

### 7.1 What was built

Everything is behind `VOT2G_SECURE_CHARACTER=1`, off by default.

- `src/include/VOT2GSecureCharacter.h`: the announcement's value (`AXAnnouncementTypeSecureTextEntrySound`), the
  sound path, and vot's two pure decisions (`VOT2GSecureCharacterIgnoresValueChange`,
  `VOT2GSecureCharacterKeyIsSilent`). vot and the bundle each make their CFString from it.
- `src/UIKitAX/UIKAXKeyboard.m`: `callShouldDelete` and `callShouldInsertText:` in `UIKeyboardImplAccessibility
  (SafeCategory)`, as in section 4. `UIKAXInternal.h` defaults the flag to 0.
- `src/VoiceOverTouch/VOTElementManager.m`:
  - `_handleAnnouncement:` gets the branch in 3.2's place;
  - `_handleValueChangedNotification:` returns for a secure first responder;
  - `_handleSimulatedPress:` asks for the first responder and skips speech for a key that is neither a
    button nor a control key.

  Touch Typing's control-key labels (`VOTTouchTypingControlKeyLabels`) are now compiled under
  `VOT2G_CONTROL_KEYS` (`VOTInternal.h`: Touch typing or SecureCharacter), so the Touch Typing builds are
  unchanged.
- `scripts/m5/build_vot.sh`, `scripts/m5/build_uikit_ax.sh`: pass the flag.
- `scripts/m5/touchtyping_allow.py` takes three new kinds of entry: category methods (`Class(Category)`),
  `selector` and `constant`. A constant is a CFString constant the iPad's binary imports; its value comes from
  the library given with `--constants`, the iPad's AXRuntime. The Touch Typing snapshot is unchanged byte for
  byte. `scripts/m3_parity.py` adds category methods to the reference.
- `scripts/m5/securecharacter_allow_vot.txt` (1 CFString, 1 constant) and `securecharacter_allow_uikit.txt` (2
  category methods, 3 selectors, 1 constant), with their resolved snapshots.
- `scripts/m5/check_vot.sh`, `scripts/m5/check_uikit_ax.sh`:
  - the allowances, live from `vot/ipad_3.2` (then compared with the snapshot) or from the snapshot;
  - a check that the binary has SecureCharacter's string exactly when the flag is set;
  - in the bundle, the per-function comparison of the two methods with the iPad's.

  The per-function reference reader moved, unchanged, from `check_uikit_ax.sh` into `scripts/func_refs.py`. It
  can now also name the methods of a stripped binary from its Objective-C metadata, which the iPad's `vot`
  needs. `check_uikit_ax.sh` prints the same 44 lines as before on the flag-off bundle.
- `scripts/m5/test_securecharacter.sh` with `src/tests/test_securecharacter.c` (the host test), and
  `scripts/m5/test_securecharacter_builds.sh` (the build matrix).
- `scripts/vot2g/firmware.conf`, `firmware.sh --ipad`: also the iPad's `UIKit.axbundle/UIKit` and its
  AXRuntime. The AXRuntime is decached from the iPad's shared cache, which is removed again. An extraction
  without these files or the sound is redone.
- `scripts/vot2g/payload.py --secure-character auto|yes|no`, `scripts/vot2g/components/securecharacter.sh`.
  `scripts/vot2g/components/touchtyping.sh` keeps SecureCharacter when it rebuilds vot.
- `bootstrap.sh --secure-character yes|no`: default no, no question.

### 7.2 Tests (macOS, Apple silicon)

- **Flag off, byte-identical.** Built with Homebrew's llvm@21, de4e063's sources reproduce the committed
  `vot` (301,104 bytes) and `UIKit.axbundle` (458,096) byte for byte.
  - After the change, the flag-off `vot` is byte-identical to de4e063's in all four typing-mode
    combinations (none 301,104; Touch 318,480; Direct 318,368; both 318,592), and so is the bundle.
  - `scripts/build_m6.sh` (every bundle and vot, all their checks) leaves every staged binary
    identical to the committed ones, at 0 hard failures.
  - `check_vot.sh` and `check_uikit_ax.sh` print the same output as at de4e063.
- **Flag on.** `check_vot.sh` and `check_uikit_ax.sh` give 0 hard failures:
  - `vot`: 295 of 295 CFStrings allowed, 2 of them SecureCharacter's; metadata still 26/26 classes;
  - bundle: 845 of 845 methods, 1 extra CFString, 3 extra selectors; both new methods match the iPad's
    references apart from the listed ValueChanged post.
  - The same without the iPad firmware, from the snapshots.
  - `VOT2G_TOUCH_TYPING=1 VOT2G_SECURE_CHARACTER=1 scripts/build_m6.sh`: 0 hard failures in every M5 and
    M6 check, and no staged binary but `vot` and `UIKit.axbundle` changed.
- **Host test** (`test_securecharacter.sh`): 36 of 36 pass with a flagged `vot`. Of these, 26 test
  the C decisions and values, 5 the header against the snapshots and sources, and 5 the binary:
  - `_handleAnnouncement:` references exactly what the iPad's does (20 references), its import being
    VOT2G's CFString, and the 3GS's plus the two strings;
  - the secure-trait tests in the other two methods.

  With an unflagged `vot`, the binary checks find none of it.
- **Build matrix** (`test_securecharacter_builds.sh`), 29 of 29:
  - off, on, and on with Touch, Direct and both;
  - the checks without the iPad firmware;
  - three mismatches caught;
  - the payload: the sound taken from the iPad firmware; refused without it, and with only one of
    the two binaries flagged; no sound when unflagged. The English-only tar holds the iPad's sound byte
    for byte (9,594,880 bytes against 9,553,920).
- **Touch Typing, re-run:** `test_typing_mode_builds.sh` 16 of 16 (with the de4e063 `vot` as the
  flag-off reference), `test_touchtyping.sh` 0 failures.
- **Negative allow-list checks:**
  - an invented category method, selector or constant is refused;
  - a constant without `--constants` is refused;
  - a flagged binary checked without the flag fails;
  - an unflagged one checked with it fails.
- **Firmware step:** `firmware.sh --ipad-only --ipsw-ipad <the 3.2 IPSW>` was run with stand-ins for
  Legacy iOS Kit's `dmg` and `hfsplus`. They read the decrypted image, attached read-only, and a curl
  stand-in kept the network out.
  - it extracts the app, the bundle and the decached AXRuntime, and removes the image and the cache;
  - a second run reuses the extraction;
  - after the AXRuntime was removed, the extraction was redone, identical.
  - The real `dmg` and `hfsplus` were not run, as no Legacy iOS Kit checkout is on this machine.
- **Bootstrap:** `--dry-run --secure-character yes` adds the iPad step, the component and
  `--secure-character yes` for the payload. Without the option it asks the same two questions as before
  and leaves SecureCharacter out.
- **Sizes (llvm@21):**
  - `vot` 317,920 bytes with SecureCharacter alone (+16,816, mostly because `__TEXT` crosses a 16 KiB
    boundary), and 318,512 / 318,592 / 318,640 with Touch / Direct / both;
  - `UIKit.axbundle` 458,272 (+176);
  - the multilingual tar estimate 50,164,224 bytes (+41,472; 47.84 MiB, under the 49 MiB budget).

### 7.3 Not verified

- **Nothing was tried on a phone.** Section 6 lists what to try.
- The order of the two notifications on the 2G, the passcode keypads, web password fields and paste
  (section 3) are inferred from the code, not observed.
- The real Legacy iOS Kit `dmg`/`hfsplus` path of the firmware step, `scripts/vot2g/build_all.sh` end to end
  (this machine has no Python with capstone and lief for the voiced translation; `build_m6.sh` covers every
  binary SecureCharacter touches), Linux, and `measure_partition.sh` / `test_restore_hooks.sh` were not run.
