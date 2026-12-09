# Braille Screen Input for VOT2G: design

Status: design agreed with Stephen on 29 November 2026 (his "Yes" at 18:39 to committing this design
on its own branch, `vot2g-bsi`, and starting milestone 1). Milestone 1, the core library and its host
tests, is in `bsi/` (section 12.1). Milestone 2, the core inside `vot` behind
`VOT2G_BRAILLE_SCREEN_INPUT` (Stephen, 30 November 2026 03:30: "Yes, start the second milestone. You got
everything correct."), is built and checked on macOS (section 12.2). Its swipes follow Apple's Braille
Screen Input guide since 30 November 2026, at Stephen's word (sections 7 and 12.3), and in a password
field it says nothing of what is typed, as iPhone OS 3.2 (section 12.4). Milestone 2 is on Stephen's phone
(30 November 2026). The same day he made the keyboard method permanent, so milestone 3 (direct insertion)
is dropped (section 11), and a pinch now leaves Braille Screen Input, beside the rotor (section 12.5).
Contracted braille (milestone 4) is planned in `docs/bsi-m4-plan.md`.

## 1. Summary

- Braille Screen Input (BSI) lets you type braille on the touch screen: six fingers rest on the glass,
  each finger is one dot of a braille cell, and tapping a chord of fingers types that cell. Apple added
  it to VoiceOver in iOS 8. None of the devices VOT2G is aimed at ever had it: the original iPhone and
  the 3GS on 3.1.3, the original iPad, the 3GS up to 6.1.6, and the iPhone 4 up to 7.1.2.
- VOT2G's BSI is written from scratch from the behaviour described here. No Apple code, binaries or
  text are used or needed: iOS 8's implementation does not run on any of these devices, and nothing
  of it is in this repository.
- The core is a standalone C library in its own top-level directory, `bsi/`, with no Apple frameworks,
  no Objective-C and no C library: it takes touch frames (touch ids, positions, timestamps) and gives
  back events (cell entered, character, space, delete, return, calibration done). Thin adapters sit on
  top: first one inside VOT2G's `vot`, later possibly tweaks that add BSI to Apple's own VoiceOver on
  iOS 4 to 7. That keeps the core portable from day one and lets it become its own repository later.
- Milestone 1 is uncontracted English (UEB grade 1), one cell in, one character out, with no liblouis.
  Contracted braille comes later through liblouis.

## 2. Why the core is portable from the start

Stephen, 29 November 2026, in his words: "this could reach far further than just this iPhone, as this
branch could be its own project to reach the original iPad, iPhone 3GS on all builds from 3.1.3 to
6.1.6, and iPhone 4 running all builds to 7.1.2 (I have all of these devices on hand".

So everything that depends on a device, an iOS version or a screen reader is kept out of the core:

- **Input is plain numbers.** A touch is an id and an x and y in whatever units the adapter uses
  (points on the iPhone 2G). Time is milliseconds from any clock that only moves forward; the core
  works on differences, so the clock may wrap.
- **No allocation, no libc, no floating point.** The caller owns one `bsi_engine` struct (5,024 bytes on the Mac),
  so it can live in a tweak, a daemon or a test. The code uses only `<stdint.h>` and `<stddef.h>`, which
  is how the repository already builds for armv6 (`-nostdlibinc`). All geometry is integer arithmetic
  with no division or square root, so it costs the same on an ARM1176 without and with VFP.
- **The touch limit is a setting.** The iPhone 2G reports at most five touches (section 3); other
  devices may report more, and the core takes the limit from the adapter.
- **Timing is a setting.** The adapter passes the screen reader's own double-tap time.
- **Speech, sounds and text insertion are the adapter's.** The core never speaks or inserts text; it
  says what happened and the adapter decides how to voice it and where the text goes.

## 3. Stephen's decisions (29 November 2026, binding)

Quoted where his exact words were relayed; otherwise his decision as relayed to the assistant.

1. **Five touches.** Measured that evening: the iPhone 2G reports at most five simultaneous touches.
   Every cell except the full cell needs five fingers or fewer.
2. **Calibration.** Dots 4-5-6 then 1-2-3: two quick three-finger taps within the double-tap time. It
   learns where the fingers land, and from then on each finger is read as the nearest calibrated dot.
3. **Full cell (all six dots).** Tap dots 1-2-3 then 4-5-6 within the double-tap time, the reverse of
   calibration. The guard: only when both are clean three-finger chords inside that tight window;
   otherwise they are two separate cells (1-2-3 is "l", 4-5-6 is a prefix). There is no long hold for
   the full cell; his reason: correcting a chord would type "for" (the full cell is the contraction
   "for" in contracted braille).
4. **Screen-away mode first.** The phone is held facing away, fingers wrapped round to the glass, so
   the layout is mirrored compared with the phone lying on a table. Tabletop mode is second.
5. **Chords.** A chord is every finger that lands within about 150 ms of the first; it is typed when
   all of them have lifted, and it is the union of their dots.
6. **Gestures, roughly as in iOS (to be confirmed against a modern iPhone).** Swipe right: space.
   Swipe left: delete. Two-finger swipe left: delete word. Two-finger swipe right: return.
   (Changed on 30 November 2026 at Stephen's word, section 7: a two-finger swipe right is now a new line,
   and a three-finger swipe up return, as in Apple's guide.)
7. **Uncontracted by default.** His words: "Start with uncontracted, since it's a 1-to-1 input method,
   and it doesn't involve translation, or waiting until the space key is pressed". Milestone 1 needs no
   liblouis: a built-in uncontracted English table (UEB grade 1: letters, the capital indicator, the
   numeric indicator and digits, common punctuation). Contracted braille later through liblouis, whose
   LGPL licence is compatible with VOT2G's GPL-3.0-or-later.
8. **Text insertion (a later milestone).** Try inserting the text directly first, and drive the
   keyboard's keys as the fallback. Do not mute the keyboard clicks; his words: "that's useful
   information". (Changed on 30 November 2026 at Stephen's word: the keyboard is the method, for good,
   and there is no direct insertion; section 11.)
9. **Its own build option.** A build flag, `VOT2G_BRAILLE_SCREEN_INPUT`, and its own yes/no question in
   the bootstrap when it is integrated, like Touch Typing's. Not in milestone 1.

## 4. Layers of the core

Touches flow through five steps, each in `bsi/src/bsi_engine.c` except the last:

1. **Touch tracking.** Down, move and up for each touch id, either one at a time
   (`bsi_touch_down/move/up`) or as whole frames (`bsi_feed_frame`, which works out the downs and ups
   by comparing ids with the previous frame). At most `max_touches` touches are followed at once; a
   touch beyond that is ignored for its whole life and the gesture it fell into is marked as capped.
2. **Grouping into chords.** A touch that lands within `chord_window_ms` (150) of the first touch of
   the newest open group joins that group; otherwise it starts a new group. A group is finished when
   all of its touches have lifted. Groups finish in the order they started, so a fast typist can land
   the next chord before the last finger of the previous one is up (rolling), and both are typed in
   order. A group that overlapped another in time is marked as such.
3. **Classifying a finished group.** If every touch moved at least `swipe_min_distance` from where it
   landed, it is a swipe; if none did, a tap chord; if some did and some did not, it is ignored and
   reported. A tap chord is read from where each finger landed: each touch goes to its nearest
   calibrated dot, and if two touches would share a dot, the assignment with the smallest total
   squared distance over distinct dots is used (when nearest dots are already distinct, this is the
   same thing).
4. **Pairs of three-finger taps (calibration and the full cell).** Section 6.
5. **Translation** (`bsi/src/bsi_ueb1.c`). Section 8.

Events go into a queue in the engine (64 entries) and the adapter takes them with `bsi_next_event`.

## 5. Geometry: calibration, the two modes, and mirroring

Calibration gives the core six dot positions and one direction: the user's right, from the centre of
the 1-2-3 hand to the centre of the 4-5-6 hand. Everything else follows from those, whatever way the
phone is turned:

- **Mirroring needs no special case for dots or swipes.** In screen-away mode the user's right hand
  (dots 4-5-6) is on the screen's left. Calibration simply learns that, and "swipe right" means a
  movement towards the user's right, which on a phone held facing away is towards the screen's left.
  The same holds for any rotation of the phone.
- **Which finger is which dot inside a hand.** The index finger is dot 1 (left hand) or dot 4 (right
  hand), then the middle finger (2 or 5) and the ring finger (3 or 6). The core looks at how each
  three-finger tap is spread:
  - spread along the left-right direction (a row, as on a Perkins brailler lying on a table: 3 2 1, 4 5 6):
    the finger nearest the middle of the screen is the index finger;
  - spread across it (two columns, as when the hands wrap round a phone held facing away): the top
    finger is the index finger.
- **The one thing the mode changes** is which way "top" is. Looking at the screen (tabletop), top is
  the user's right turned a quarter turn one way; through the back of the phone (screen away) the
  picture is mirrored, so it is a quarter turn the other way. That is the only use of the mode setting.
- **Before calibration** chords are not typed (an event says calibration is needed), and swipes use a
  default right of +x on a table and -x facing away.
- **Recalibration at any time.** The same two taps recalibrate. Once calibrated, a pair counts as
  calibration when the first tap lands on the user's right of the second by more than half the
  calibrated distance between the hands, so it still works after the hands have drifted. The adapter
  can also call `bsi_begin_calibration` (for example from a rotor item) to make the next two
  three-finger taps a calibration whatever their position.
- **Learning while typing** (`adapt_shift`, off by default): after each chord, each dot moves a
  fraction of the way to where its finger landed. Off until Stephen has tried it (section 13).
- Coordinates are taken with y growing downwards, as UIKit reports them; `y_up` turns that round.

## 6. Timing: chords, the full cell and calibration

- **Chord window, 150 ms** (`chord_window_ms`): the decision above.
- **Pair window, 350 ms by default** (`pair_window_ms`): the time from the moment the first
  three-finger tap is fully lifted to the moment the first finger of the second lands. 350 ms is the
  default tap threshold of VOT2G's own gesture code (`_tapVelocityThreshold = 0.35` in
  `src/ScreenReaderCore/SCRCGestureFactory.m`); the `vot` adapter will pass VoiceOver's current value.
- **A clean three-finger tap** is exactly three touches, none of them moved, none ignored by the touch
  limit, and not overlapping another chord in time.
- When a clean three-finger tap is dots 1-2-3 or 4-5-6 (or any clean three-finger tap before
  calibration, or after `bsi_begin_calibration`), it is held back for the pair window:
  - the next chord is also a clean three-finger tap and starts inside the window:
    - the first is on the user's right of the second (or there is no calibration yet): **calibration**,
      the first tap being 4-5-6;
    - otherwise, if the first is 1-2-3 and the second 4-5-6: **the full cell**;
    - otherwise both are typed as their own cells, in order;
  - anything else, or nothing within the window: the held tap is typed as its own cell (1-2-3 is "l",
    4-5-6 is the prefix), then the next gesture is handled as usual.
- Consequences to know: typing "l" is held back by up to the pair window before it is spoken (only "l":
  every other cell is typed the moment the fingers lift; 4-5-6 is a prefix and waits anyway). And "l"
  followed within the window by any clean 4-5-6 tap is the full cell, not "l" and the prefix. That is
  the guard as decided; it is why the window should stay tight.
- `bsi_next_deadline` tells the adapter when to call `bsi_tick` so a held tap is typed on time even if
  no further touch arrives.

## 7. Gestures

Stephen, 30 November 2026 05:39, in his words: "I do think that Apple's "new line" vs "return" makes
sense, so at the next build, let's follow their guide". That replaces the two-finger swipe right as
return (section 3, decision 6).

Apple's iPhone User Guide lists the swipes for typing braille on the screen. It was read on 30 November
2026 in three versions, for iOS 12, for iOS 14 and the current one; what follows is a paraphrase, and
no Apple text is copied. From the user's point of view (in screen-away mode "right" is the user's right,
as on iOS), here is each swipe and what VOT2G does with it:

- **One finger right: a space.** The same as before.
- **One finger left: delete the previous character.** The same as before.
- **Two fingers right: a new line** (a line break). Changed: this was return.
- **Three fingers up: a carriage return** (in Messages, send). Added: return, the return key's action
  (section 12.3).
- **One finger up or down: the next or previous spelling suggestion.** Nothing yet: there are no
  suggestions.
- **Two fingers down: translate now** (contracted braille only). Nothing until contracted braille
  (milestone 4), where Stephen wants it (30 November 2026 06:50: "We also need two finger swipe down to
  immediately translate the input dots"; planned in `docs/bsi-m4-plan.md` section 5.6).
- **Two fingers up: the next braille table** (the iOS 12 guide: the next keyboard). Nothing yet: there
  is one table. Planned for milestone 4 at Stephen's word (06:50: "two-finger swipe up switches between
  selected Braille tables"). On his phone both swipes do nothing today (06:53: "swiping up or down with two
  fingers while BSI is active does nothing, so they're free").
- **Three fingers left or right:** the current guide cycles through modes (braille entry, command
  mode); the iOS 12 guide turned contractions on and off. Nothing.
- **The way out:** a two-finger scrub or the rotor; the current guide also has two fingers sliding in
  opposite directions. VOT2G: a pinch (two fingers moving towards or away from each other) or the rotor,
  since 30 November 2026 (Stephen at 06:44: "VOT recognizes "pinch" gestures natively, so that could stop
  BSI"; section 12.5). 3.1.3's VoiceOver has no two-finger scrub; one is written and tested but off.
- **Two fingers left: delete word.** None of the three versions of Apple's guide lists a delete-word
  swipe. It stays as Stephen decided (section 3, decision 6), since it clashes with nothing Apple
  lists.

Every swipe with no meaning (one finger up or down, two fingers up or down, three fingers left, right
or down, four or more fingers) is reported as a plain swipe event with its direction and finger count,
so an adapter can use it later without changing the core; `vot` says nothing for it. A multi-finger
swipe whose fingers go different ways is ignored and reported.

## 8. The uncontracted English table (UEB grade 1)

One cell in, at most one character out, except for indicators and the two- and three-cell symbols,
which wait for their next cell. Cells are written with their dot numbers, cells separated by "-".
Every entry was checked against liblouis' own tables on its master branch on 29 November 2026, read
for reference and not in this repository: all 38 characters against `en-ueb-chardefs.uti`, and the
indicators against `en-ueb-g1.ctb` (`capsletter 6`, `begcapsword 6-6`, `endcapsword 6-3`,
`begcapsphrase 6-6-6`, `numsign 3456`, `numericmodechars .,`, `nonumsign 56`). Not in milestone 1:
the typeform indicators (italic, bold, underline, script), accented letters and other alphabets.

- **Letters** a to z (a 1, b 12, c 14 and so on).
- **Capitals:** 6 capital letter, 6-6 capitalised word, 6-6-6 capitals passage, 6-3 capitals terminator.
  A capitalised word ends at a space, the terminator, or any symbol other than a letter or the
  apostrophe; a passage ends only at the terminator.
- **Numbers:** 3456 numeric indicator, then a to j are 1 to 9 and 0; 256 (full stop) and 2 (comma)
  stay inside the number. Anything else ends the number. 56 (grade 1 indicator, also 56-56, 56-56-56
  and the terminator 56-3) ends the number too, so 3456-1-56-1 is "1a".
- **Single-cell punctuation:** 2 comma, 23 semicolon, 25 colon, 256 full stop, 235 exclamation mark,
  236 question mark (an opening double quote at the start of a word), 356 closing double quote,
  3 apostrophe, 36 hyphen.
- **Two-cell symbols:** 5-126 (, 5-345 ), 46-126 [, 46-345 ], 456-126 {, 456-345 }, 456-34 /, 456-16
  backslash, 4-1 @, 4-12346 &, 456-1456 #, 5-35 *, 4-234 $, 46-356 %, 5-235 +, 5-36 minus,
  5-2356 =, 4-126 <, 4-345 >, 46-36 underscore, 456-1256 |, 4-26 ^, 4-35 ~, 5-236 multiplication sign,
  5-34 division sign, 6-36 dash, 6-2356 double quote, 6-236 and 6-356 single quotes.
- **Characters typed:** plain ASCII wherever ASCII has the character, because that is what the
  phone's keyboard types (straight quotes, apostrophe, hyphen for minus); otherwise Unicode (em dash
  for the dash, as liblouis back-translates it, and the multiplication and division signs).
- A cell or sequence with no meaning in this table (for example the full cell, which only means
  something in contracted braille, or a prefix followed by a space) is reported as unknown and types
  nothing.
- **Space, new line and return** end a number and a capitalised word. Space types a space; new line
  and return each type a line break. Where a return is a field's action instead (Go, Search ...), the
  adapter tells the core what happened (section 12.3).
- **Delete** takes back the last thing typed, including the state it changed: deleting the digit after
  a numeric indicator and then the indicator turns number mode off again, and deleting a waiting
  prefix just drops it (no character is removed from the text). The core remembers the last 64 things
  typed; beyond that, delete removes one character and assumes plain text.
- **Delete word** takes back everything to the previous space or line break and says how many
  characters that is;
  if it runs out of remembered history first, it says so and the adapter finishes the job from the
  text field.

## 9. The core's interface (`bsi/include/bsi.h`)

- `bsi_config_default`, `bsi_init`: settings (mode, `max_touches`, `chord_window_ms`,
  `pair_window_ms`, `swipe_min_distance`, `min_hand_separation`, `adapt_shift`, `y_up`) and a fresh
  engine.
- Input: `bsi_touch_down`, `bsi_touch_move`, `bsi_touch_up`, `bsi_touch_cancel_all`, or
  `bsi_feed_frame` with all current touches; `bsi_tick` and `bsi_next_deadline` for time passing.
- Typing without touches, for tests and for other front ends (a hardware braille keyboard, say):
  `bsi_type_cell`, `bsi_type_space`, `bsi_type_new_line`, `bsi_type_return`, `bsi_type_delete`,
  `bsi_type_delete_word`.
- `bsi_untype_last`: the adapter could not put the last thing typed into the text (a new line where the
  return key is Go, say), so the core forgets it and the state it changed, with no event.
- Calibration: `bsi_begin_calibration`, `bsi_get_calibration`, `bsi_set_calibration` (the adapter saves
  it and puts it back on the next start).
- Output: `bsi_next_event` returns events one at a time. The types: calibrated, calibration failed,
  not calibrated, cell (dots, finger count, capped, full-cell gesture), character (Unicode code point),
  indicator (which one), pending (a prefix waiting for its next cell), unknown (cells with no meaning),
  space, new line, return, delete (how many characters to remove, and what was removed), delete word,
  swipe (other swipes), and ignored (why). New line (`BSI_EV_NEW_LINE`, `BSI_DEL_NEW_LINE`) came in
  version 0.2, at the end of its lists, so the numbers of the others did not change.
- Helpers: `bsi_dots_string` ("1-2-3" as "123") and `bsi_cell_unicode` (the Unicode braille pattern).
- `bsi_reset_text` when the cursor moves to another field or place, `bsi_reset_input` to drop all touches.

## 10. Tests (host, no phone)

`bsi/scripts/test_host.sh` builds `bsi/tests/test_bsi.c` with the machine's own compiler (warnings as
errors, and with the address and undefined-behaviour sanitizers where the compiler has them) and
replays synthetic touch sequences: calibration in both modes and rotated, every letter, sloppy finger
positions, near-simultaneous landings at the edge of the 150 ms window, rolling chords, "l" plus the
prefix against the full cell at the edge of the pair window, recalibration after the hands drift,
the mirrored and turned swipe directions (new line and return among them), the five-touch limit, clock
wrap-round and the whole translation table.
`bsi/scripts/check_armv6.sh` compiles the core with the repository's armv6 compiler and flags
(`scripts/tool_paths.sh`, the same flags as `scripts/build_local.sh`), compile only, and checks the
objects are armv6 Mach-O objects that need nothing from outside the core but `memcpy` and `memset`
(no division helpers: the ARM1176 has no divide instruction).

## 11. Milestones

1. **Core and host tests (this milestone).** No `vot` change, nothing on a phone.
2. **Inside `vot`, behind `VOT2G_BRAILLE_SCREEN_INPUT`.** A rotor item "Braille Screen Input" in text
   fields, as on iOS 8; while it is on, `vot` passes the raw touches to the core instead of its own
   gesture factory (except the way out: the rotor gesture, section 12.2, and since 30 November 2026 also
   a pinch, section 12.5), speaks
   each event (the character, "space", the deleted character, "capital", "number", the dots of an
   unknown cell), saves the calibration in its preferences, and uses VoiceOver's own double-tap time.
   Text goes in through the existing keyboard path at first, so it can be tried on Stephen's phone.
   With the flag off, `vot` stays byte-identical to the current build, as with Touch Typing; its own
   y/n question in the bootstrap and a `--braille-screen-input yes|no` option.
3. **Text insertion: dropped.** Stephen, 30 November 2026 06:44, in his words: "Keep the keyboard method.
   It works very well, even on this limited hardware, and no UIKit framework modifications had to be
   made." So text goes in through the keyboard's keys for good (section 12.2), and the limit that comes
   with it, a new line in a single-line field whose return key is the plain "return", is permanent
   (section 12.3).
4. **Contracted braille through liblouis** (UEB grade 2 and others), built for armv6, with
   back-translation at each space, behind its own choice. Stephen, the same morning: "it's now time to
   start integrating contracted tables. These can be set by your iPhone's language, and a dedicated
   preference pain [pane] can hold the Braille Screen Input settings to add more tables", and at 06:47:
   "Just ship contracted and uncontracted tables. No need for the EBAE tables, unless the language's code
   dictates that". The plan, not yet built, is `docs/bsi-m4-plan.md`.
5. **Other devices and adapters.** The 3GS on 4.x to 6.1.6, the iPhone 4 up to 7.1.2 and the original
   iPad, possibly as a tweak on Apple's own VoiceOver; each device's touch limit measured first.
6. **Orientation from the motion sensor (later; not built).** Stephen, 30 November 2026 03:39, in his
   words: "Don't add the iPhone or iPod's details, as the rotation could be different for different
   people. Just let the user decide which orientation fits them best, and get that data from the motion
   API. This is going to be especially crucial for the iPad." So there are no per-device default
   angles: the orientation, and whether the device lies flat (tabletop) or stands on an edge (screen
   away), come from the motion sensor when Braille Screen Input is used, with the same logic on every
   device, and calibration still decides where the dots are. The flat-against-edge part was his idea at
   03:37: use the G-sensor to tell flat (tabletop) from standing on an edge (screen away). Until then
   milestone 2 uses screen-away mode only (section 3, decision 4).

## 12. As built

### 12.1 Milestone 1

- `bsi/include/bsi.h`: the interface. `bsi/src/bsi_engine.c`: touches, chords, gestures, calibration,
  the event queue. `bsi/src/bsi_ueb1.c`: the UEB grade 1 table and translator.
  `bsi/src/bsi_internal.h`: shared between the two.
- `bsi/tests/test_bsi.c`, `bsi/scripts/test_host.sh`, `bsi/scripts/check_armv6.sh`.
- Host test, macOS on Apple silicon, Apple clang with the address and undefined-behaviour sanitizers,
  29 November 2026: `test_bsi: passes=114 fails=0`. To check that the tests can fail, six deliberate
  mistakes were each put into a scratch copy of the core (the mirrored "up" turned the wrong way, the
  150 ms boundary made exclusive, the full cell disabled, the distinct-dot assignment disabled, the
  apostrophe ending a capitalised word, the 350 ms boundary made exclusive): every one made tests fail
  (27, 2, 6, 3, 1 and 3 failures).
- armv6 compile check (Homebrew clang, `--target=armv6-apple-ios3.1.3 -marm -Os -nostdlibinc`):
  `bsi_engine.o` and `bsi_ueb1.o` are `MH_MAGIC ARM V6 OBJECT`, 7,772 and 3,688 bytes of code
  (`__TEXT`), and need only `memcpy` and `memset` from outside; `check_armv6: fails=0`. Not linked or
  run on a phone (no `vot` integration in this milestone).

### 12.2 Milestone 2: inside `vot` (30 November 2026)

Built only with `VOT2G_BRAILLE_SCREEN_INPUT=1` (`scripts/m5/build_vot.sh`), alone or with either typing
mode. Nothing of it is in `vot` otherwise: every flag-off build is byte-identical to the one before
milestone 2 (the tests below).

**How it fits into `vot`.**

- The adapter is `src/VoiceOverTouch/VOTBrailleScreenInput.m`, and its decisions are in
  `VOTBrailleScreenInput.h`, where the host test checks them. It is plain C functions and file-scope
  state: no class, method, ivar, export or CFString is added, so `scripts/m5/check_vot.sh` holds the
  flagged `vot` to the same 3GS reference as before (its words are C strings, made into strings at run
  time). The core is compiled into `vot` unchanged through `VOTBSICoreEngine.c` and `VOTBSICoreUEB1.c`,
  with hidden visibility, so it exports nothing.
- Touches: SpringBoard.axbundle already hands every touch record to `vot`
  (`-[VOTWorkspace _handleGSEventWithData:]`). While Braille Screen Input is on, each record's touching
  paths (id, position in points, the record's own timestamp) go to `bsi_feed_frame`, and the record
  still goes to VoiceOver's gesture factory, but `-_processGestureEvent:` then reads only the rotor (the
  way out) and the factory's tap, split-tap and tracking callbacks do nothing. So taking the touches from
  VoiceOver's gesture path needed no new design. The presses `vot` itself makes (the keys it types) come
  back flagged "simulates press" and are dropped. A run loop timer types a held three-finger tap when
  the pair window ends (`bsi_next_deadline`).
- The core's settings: screen-away mode, five touches (Stephen's measurement), and the pair window from
  VoiceOver's own double-tap time: `0.35 s - 0.15 s x` the gesture factory's tap speed, which `vot` sets
  to 0.66, so **251 ms** in `vot`, not the core's default 350 ms (section 6).
- The calibration is kept in `vot`'s preferences (`BrailleScreenInputCalibration` in
  com.apple.Accessibility, 16 numbers: format version, mode, the six dots, the user's right), loaded each
  time Braille Screen Input comes on, and saved when the core reports a calibration. One made in the
  other mode or another format is not used.
- Speech (VOT2G's own English words, not yet translated): the character (a letter or digit as itself,
  anything else by VoiceOver's own name for it from the phone's `VOTOutputPunctuation` table), "space",
  "new line" (since 12.3), "return", the deleted character (or "space", "new line", "return", the dots of a
  deleted prefix or unknown cell, the
  indicator's name), "capital", "capital word", "capital passage", "capital terminator", "number",
  "grade 1" and the other grade 1 indicators, "dots 4 5 6" for a waiting prefix and "dots ..." for each
  unknown cell, "calibrated", "calibration failed", "not calibrated"; delete word says the text it takes
  back. Other swipes and ignored gestures say nothing.
- Text goes in through the keyboard, as `vot`'s own double tap types a key (SpringBoard presses at the
  key's centre; the keyboard clicks stay on). `vot` finds a key by hit tests near the screen's edges,
  then reads the keys before and after it in VoiceOver's order (and, should that give fewer than 20 keys,
  a grid of hit tests over the keyboard's band along that edge), each key's role from its spoken label: one
  character, or the label UIKit.axbundle gives space, delete, shift, return and its variants, 123, #+=
  and ABC (in the phone's language, then English). Capitals and lower case follow the shift key; digits
  and punctuation switch to the 123 or #+= plane, letters back with ABC. Before each tap the key's label
  is read again, so a plane or shift that changed by itself is noticed. A character on no plane (the em
  dash, the multiplication and division signs) plays VoiceOver's boundary sound and is not typed. Delete
  word deletes what the core remembers and, when that ran out, the rest of the word from the text
  field's own text. VoiceOver's echo of a deletion stays quiet when Braille Screen Input already said it;
  a delete beyond the core's memory is left to that echo, which names the character the field lost.

**Decided provisionally in milestone 2, for Stephen to confirm.**

1. **The way out is the rotor gesture** (settled; since 30 November 2026 a pinch as well, section 12.5).
   Apple's iPhone User Guide (the iOS 12 version, read on 30
   November 2026) says Braille Screen Input is left with a two-finger scrub or by turning the rotor to
   another setting (paraphrased here; no Apple text is copied). 3.1.3's VoiceOver has the rotor gesture
   but no two-finger scrub, so the rotor needs nothing new: its first step while Braille Screen Input
   is on turns it off and moves the rotor to the next item, which is spoken, as on iOS. It is one
   constant, `kVOTBSIExitGesture` in `VOTBrailleScreenInput.h`. A two-finger scrub detector (two fingers
   back and forth three times, each stroke at least 24 points, within 1.5 s) is written and host-tested
   but off; adding `kVOTBSIExitTwoFingerScrub` to the constant turns it on, alone or with the rotor.
2. **Also off:** the Home and lock buttons, the screen locking (AX notification 1004) and the home screen
   coming back (1015), so there is always a way out by a button. The screen changing (1000, which also
   follows a rotation) and another keyboard (1014) only make `vot` find the keys again.
3. **On again from the rotor item:** when the rotor still shows Braille Screen Input (after Home, say), a
   flick up or down on it turns it on again.
4. **The rotor item** is offered on a keyboard key or an element with a text cursor (as the Typing mode
   item is), never preselected, and listed after zoom and Typing mode. Its name comes from
   `VOTLocalizedStrings` under `search.rotor.braille.screen.input` when a table has it, else VOT2G's
   English "Braille Screen Input".
5. **No keyboard:** when Braille Screen Input would come on and no keyboard key is found, it says "no
   keyboard" and stays off; when the keyboard is gone while typing, it goes off and says so.
6. **The rotor's own fingers:** touches already down when Braille Screen Input comes on type nothing; the
   core sees the touches from the first moment the screen is clear (or from that touch when it came on
   at the start of a new gesture, after a flick).
7. **A label with two meanings:** in Thai, UIKit.axbundle gives shift and the Next return key the same
   label, so `vot` taps neither for Braille Screen Input in Thai (found by `scripts/m5/test_bsi_adapter.sh`
   in the 3GS's bundle).

**Tests (macOS, Apple silicon, 30 November 2026).**

- `scripts/m5/test_typing_mode_builds.sh` with `VOT2G_FLAG_OFF_REF_DIR` holding the four `vot`s built
  from 0bc9fb4 (before milestone 2): eight builds, each typing-mode combination without and with Braille
  Screen Input, `fails=0`. Each build without it is byte-identical to its 0bc9fb4 build (none 301,088,
  Touch Typing 318,464, Direct Touch Typing 301,760, both 318,592 bytes). Each build with it is at 0
  hard failures in `check_vot.sh` (the same exact 26/26 class match, 3GS exports and 293/293 3GS
  CFStrings as without; no core symbol exported; ARM1176 instructions only), has the same typing modes
  and payload, and differs from its build without.
- `vot` with Braille Screen Input alone: 337,936 bytes, against 301,088 without (`__text` 154,120
  bytes against 127,416); with Touch Typing 338,720, with Direct Touch Typing 338,608, with both 338,848.
  The payload was not measured again; the multilingual tar had about 0.94 MiB to spare under its 49 MiB
  (docs/touchtyping-plan.md section 6), against about 36 KiB more `vot`.
- `bsi/scripts/test_host.sh`: `test_bsi: passes=114 fails=0` (the core is unchanged).
- `scripts/m5/test_bsi_adapter.sh` (the adapter on the real core, with the address and undefined-behaviour
  sanitizers): `test_bsi_adapter: passes=119 fails=0`, including the 3GS UIKit.axbundle check of the
  control key labels in every language.
- `./bootstrap.sh --dry-run --skip-deps --skip-decompile --braille-screen-input yes` (exit 0) shows the
  component's check in step 6; `scripts/vot2g/components/braillescreeninput.sh run` passes on a flagged
  staged `vot`, and on an unflagged one asks for a build from source first, as the Touch Typing
  component does.
- `bsi/scripts/check_armv6.sh`: `check_armv6: fails=0`.

**On Stephen's phone (30 November 2026, his reports).** Milestone 2 runs on his original iPhone. His words
at 06:44: "Keep the keyboard method. It works very well, even on this limited hardware, and no UIKit
framework modifications had to be made. Calibration feels nice and fluid". At 06:53: "In my current build,
swiping up or down with two fingers while BSI is active does nothing". Nothing else below has been
reported on one way or the other.

**Not verified (as written before the phone).** Nothing of milestone 2 had run on a phone. Still to try there: that the touch
records' paths are what the core expects (the original iPhone's Zephyr 1 touch controller) and that
their timestamps are `mach_absolute_time` ticks (if they are not, `vot` uses its own clock when it reads
the record); the rotor item, the way in and out, and that VoiceOver's rotation still turns the rotor
while the fingers type braille; calibration in screen-away mode and the saved calibration after a
respring; the speech; and the keyboard path: finding the keys through hit tests and previous/next
elements, the shift and plane keys, the label checks between taps (timing), landscape keyboards, other
keyboard types (email, URL, number pad) and secure fields. How long reading the keys takes on the 2G,
which blocks `vot`'s main thread meanwhile, is not known.

### 12.3 Gestures as in Apple's guide (30 November 2026)

At Stephen's word (section 7): a two-finger swipe right is a new line and a three-finger swipe up is
return; the other swipes are unchanged. Still behind `VOT2G_BRAILLE_SCREEN_INPUT`; every build without
it is byte-identical to the one before (below).

- **The core (version 0.2).** `BSI_EV_NEW_LINE` for two fingers to the user's right, `BSI_EV_RETURN` for
  three fingers up; both end a word, and both are remembered as a line break, which a delete takes back
  as "new line" or "return" (`BSI_DEL_NEW_LINE`, `BSI_DEL_RETURN`) and a delete word treats as a word
  boundary, as a space. `bsi_type_new_line` types one without touches. `bsi_untype_last` lets the adapter
  say that the last thing typed never reached the text.
- **Speech.** "new line" and "return", and the same when a delete takes one back.

**How new line can differ from return through the keyboard (a known limit, permanent).** Text goes in
through the keyboard's keys for good (milestone 3, direct insertion, was dropped on 30 November 2026,
section 11), so the only way `vot` can type a line break is the keyboard's return key, and the two can
differ only in which return key each may tap:

- On 3.1.3 the return key's spoken label follows the field's return key type (UIKit.axbundle,
  `src/UIKitAX/UIKAXKeyboard.m`): the plain "return", or Go, Google, Join, Next, Route, Search, Send,
  Yahoo, Done or Emergency Call. The adapter now tells the plain key (`kVOTBSIKeyReturn`) from the
  others (`kVOTBSIKeyReturnAction`) by that label; in none of the 30 languages of the 3GS's bundle does
  the plain key share a label with another (checked by `scripts/m5/test_bsi_adapter.sh`).
- **Return** (three fingers up) taps the return key, whichever it is, as on iOS: in a text area that
  types a line break; in a text field it is the field's action (Go, Search, Next ...).
- **New line** (two fingers right) taps the return key only when it is the plain one. When it is Go,
  Search, Send, Done, Next and the like, "new line" is said, VoiceOver's boundary sound plays and
  nothing is typed, so a new line never submits a search or a form.
- **The limit.** A single-line text field whose return key is the plain "return" (the default return key
  type, for a text field as for a text area) gets that key's action from a new line as well; on 3.1.3
  that is whatever the app does with return there (often closing the keyboard or going to the next
  field). `vot` cannot tell such a field from a text area: UIKit.axbundle gives a text field and a text
  view the same traits, and the plain return key looks the same over both. In a text area new line and
  return do the same thing, a line break, which is also what iOS does there, except in Messages, where
  iOS's return sends. Whether 3.1.3's Messages sends from its return key has not been checked. What a
  new line does in a single-line field on a modern iPhone has not been checked either.
- **This limit stays.** Direct insertion (milestone 3) would have let a new line insert a line break
  itself; Stephen kept the keyboard method instead (section 11), which needs no UIKit change, so a new line
  in such a field keeps doing what that return key does.
- **What the core remembers follows what the key did** (`VOTBSILineOutcome`): after the plain return key,
  the line break is kept; after Go, Search and the like, the text and the cursor are no longer known, so
  the core forgets its text (`bsi_reset_text`) and a later delete is left to VoiceOver's echo of the
  field; when no key could be tapped (a new line on Go or Search, or a keyboard with no return key such
  as the number pad), the core takes it back (`bsi_untype_last`), so the next delete removes the
  character before it, as it should.

**Tests (macOS, Apple silicon, 30 November 2026).**

- `bsi/scripts/test_host.sh`: `test_bsi: passes=129 fails=0` (114 before): new line and return from their
  swipes, mirrored (screen away) and with the phone turned; the swipes that keep no meaning; a new line in
  the table, ending a number and a capitalised word; deleting each; delete word over a new line; and
  `bsi_untype_last`, including the number mode it gives back. Four deliberate mistakes in a scratch copy
  of the core each made tests fail (three fingers down instead of up: 3; two fingers right typing return:
  2; a new line not a word boundary: 3; untyping without restoring the state: 1).
- `scripts/m5/test_bsi_adapter.sh`: `test_bsi_adapter: passes=142 fails=0` (119 before): the speech; which
  return key a new line and a return plan to tap, on each plane, with the plain key and with Go;
  `VOTBSILineOutcome`; the swipes fed as `vot` feeds them (touch records into frames, after a screen-away
  calibration); and in the 3GS's UIKit.axbundle, that the plain return key's label is never another
  return key's.
- `bsi/scripts/check_armv6.sh`: `check_armv6: fails=0` (with Homebrew's llvm, 7,844 and 3,800 bytes of
  `__TEXT`).
- `scripts/m5/test_typing_mode_builds.sh` with `VOT2G_FLAG_OFF_REF_DIR` holding the four `vot`s built from
  a3b9a50 (themselves byte-identical to 0bc9fb4's), Homebrew's llvm: `fails=0`. Each build without Braille
  Screen Input is byte-identical to its a3b9a50 build; each build with it is at 0 hard failures in
  `check_vot.sh`: 338,096 bytes alone (337,936 at a3b9a50), 338,880 with Touch Typing, 338,768 with
  Direct Touch Typing, 339,008 with both.
- Not verified: nothing of this has run on a phone.

### 12.4 Password fields: as iPhone OS 3.2 (30 November 2026)

Stephen, 30 November 2026 06:10, in his words: "Braille should follow the 3.2 behavior". That is, in a
secure (password) field Braille Screen Input keeps quiet about what is typed, whether or not
SecureCharacter (`VOT2G_SECURE_CHARACTER`, the iPad's 3.2 secure-field sound, on its own branch) is built
in. Until then it spoke every character there, because the presses it makes never reach VoiceOver's own
key echo, where 3.2 (and SecureCharacter) keep a password field quiet.

- **How a field is known to be secure.** `vot` asks the application for its first responder afresh and
  tests the secure text field trait (`kAXSecureTextFieldTrait`). That is the test SecureCharacter's `vot`
  side makes. The keyboard's own `isSecureTextEntry`, which SecureCharacter's UIKit.axbundle tests for its
  sound, lives in the application's process, out of `vot`'s reach; UIKit.axbundle sets the trait from that
  same `isSecureTextEntry`, in both the 3.1.3 port and 3.2. The field is asked only for the events below
  (one accessibility request each), so it is right even when focus has just moved.
- **Said nothing in a secure field** (`VOTBSISecureFieldSilences`): a character, a space, an indicator
  ("capital", "number" and the rest), a waiting prefix's dots, an unknown cell's dots, any delete (of a
  character, space, line break, prefix, indicator or unknown cell, or beyond the core's memory), and delete
  word's text. A space is content in a password; 3.2 keeps the space key quiet too.
- **Still said** (they tell nothing of what was typed): "new line" and "return" (3.2 still speaks the
  return key, a button), "calibrated", "calibration failed", "not calibrated", and Braille Screen Input on,
  off and "no keyboard". The boundary sound still plays when nothing could be typed (a character on no key
  plane, a new line on a Go key).
- **VoiceOver's own echo of a deletion.** With SecureCharacter, `vot` says nothing for any change to a
  secure field, so none comes, and the adapter waits for none (it would otherwise quiet the next field's
  echo). Without SecureCharacter, 3.1.3's echo would speak a piece of the field's value ("n secure
  characters"), so the adapter keeps it quiet for every character it deletes there
  (`VOTBSIDeleteEchoesToQuiet`, `VOTBSIWordEchoesToQuiet`).
- **Delete word** finishes a word from the field's text when the core's memory ran out; a secure field
  gives no text (its value is "n secure characters"), so there it deletes only what the core remembers
  (`VOTBSIDeleteWordReadsField`).
- **SecureCharacter's sound, once per key.** It comes only from UIKit.axbundle's announcement, sent once
  for each key that inserts or deletes text. The adapter plays no sound of its own but the boundary sound,
  and types each character, space or delete with exactly one such key (shift and the plane keys type
  nothing), so it plays once per character and never twice. Without SecureCharacter there is no sound: a
  password typed in braille is silent, as typing on 3.1.3's keyboard is not.
- **The debug trace** (`/var/tmp/vot2g-m4-debug.log`, only while its flag file exists) leaves out the
  characters and keys of a secure field too.
- **Without SecureCharacter, the rest of VoiceOver is unchanged:** its 3.1.3 handling of a secure field's
  value changes still runs (it never sees the real text, only "n secure characters").

**Tests (macOS, Apple silicon, 30 November 2026).**

- `scripts/m5/test_bsi_adapter.sh`: `test_bsi_adapter: passes=167 fails=0` (142 before). On real events from
  the core, 14 of them: nothing said in a secure field for each kind above, and the same as before outside
  one; new line, return and the calibration events still said; the echo rules with and without
  SecureCharacter; delete word not reading a secure field; each character, space and delete one key that
  types; and that the adapter's source plays only the boundary sound and never SecureCharacter's. Five
  deliberate mistakes in a scratch copy of the header each made tests fail (a space said: 1; indicators
  said: 2; an echo waited for with SecureCharacter: 1; delete word reading a password field: 1; the
  secure field ignored: 7).
- `bsi/scripts/test_host.sh`: `test_bsi: passes=129 fails=0` (the core is unchanged).
- `scripts/m5/test_typing_mode_builds.sh` with the four `vot`s built from 0bc9fb4 (byte-identical to
  a3b9a50's), Homebrew's llvm: `fails=0`. Each build without Braille Screen Input is byte-identical to its
  reference; each build with it is at 0 hard failures in `check_vot.sh`: 338,192 bytes alone, 338,976 with
  Touch Typing, 338,880 with Direct Touch Typing, 339,104 with both.
- Not verified on a phone: that the first responder of a password field carries the trait in every app,
  web password fields (as for SecureCharacter, they depend on the web element having the trait), and
  that 3.1.3's echo is the only thing VoiceOver says for a braille deletion there.

### 12.5 The pinch, a second way out (30 November 2026)

Stephen, 30 November 2026 06:44, in his words: "VOT recognizes "pinch" gestures natively, so that could stop
BSI." So a pinch now turns Braille Screen Input off when the fingers lift; "Braille Screen Input off" is
said, and the rotor stays where it is (on the Braille Screen Input item, so a flick up or down turns it on
again, section 12.2, item 3). The rotor gesture stays as the second way out. Still only with
`VOT2G_BRAILLE_SCREEN_INPUT`; every build without it is byte-identical to the one before (below).

**How VoiceOver recognises a pinch on 3.1.3.** VoiceOver's gesture factory (`SCRCGestureFactory`, in
`src/ScreenReaderCore/SCRCGestureFactory.m`) follows exactly two fingers; with any other count it never
pinches. While the two move it compares the distance between them now with the distance when the second
finger landed, and the angle of the line between them. Before anything else it checks whether both fingers
went the same way (a two-finger drag). If not: a change of distance larger than 1 / 2.75 of the current
distance, with the line turning less than about 750 / (distance + 25) + 4 degrees, is a pinch (state 5,
11 when the fingers lift); a large turn is a rotation (state 4, the rotor). Normally `vot` makes the
pinch's steps into text selection (`-[VOTWorkspace _processGestureEvent:]`). The factory goes on watching
the touches while Braille Screen Input is on, as it does for the rotor.

**Why the factory's word alone is not enough.** Braille chords are taps of up to five fingers; a pinch is
two fingers moving together. Three things could make an ordinary chord, or fingers that land a little
apart, look like a pinch to the factory alone:

- when one finger lifts and another lands in the same touch record (fast, rolling typing), the factory
  does not find the lifted finger's id and measures whichever finger is now second, which can be anywhere:
  a jump in distance that it reads as a pinch;
- two fingers that land close together (a two-dot chord in one hand, or two fingers the touch controller
  first reports as one) have a small distance, and a wobble of a few points is a large part of it;
- the core lets a finger move up to 39 points and still reads a tap (`swipe_min_distance`, 40), so two
  fingers of a sloppy chord can come 78 points closer and still be a chord.

**The checks.** A pinch leaves Braille Screen Input only when all four agree at the moment the screen is
clear again (`VOTBSIPinchFrame` and `VOTBSIPinchDiscarded` in `VOTBrailleScreenInput.h`):

1. **Two touches, the same two.** Exactly two touches since the screen was last clear: never a third, even
   briefly, and neither lifted and came back under its id or was replaced by another finger. That is the
   factory's lost-id case.
2. **The core threw the gesture away.** The core read the same gesture as two fingers that went different
   ways and ignored it (`BSI_EV_IGNORED`, `BSI_REASON_DIRECTIONS_DIFFER`, two fingers). So both fingers moved
   at least the core's swipe distance, 40 points: no chord, however sloppy, can be a pinch. They also
   landed within the core's chord window (150 ms) of each other, as one gesture, so the core typed nothing
   for either finger. And no swipe that types (space, delete, new line, delete word, return) can be a pinch,
   because those go one way. A pinch only ever takes a gesture the core would have dropped.
3. **The shape.** Each finger moved within 45 degrees of the line between where the two landed, both
   towards each other (in) or both away (out), and the distance between them changed by at least 40 points
   and by at least a quarter of the larger distance. So a turn (fingers moving across the line, the rotor's
   gesture) is not a pinch, nor one finger chasing the other, and two fingers that land close together
   cannot pass with a wobble.
4. **VoiceOver's own pinch.** The factory was in its pinching state during the gesture: the native pinch
   Stephen named, with VoiceOver's thresholds (`kVOTBSIPinchFactoryNeeded`; 0 would leave it to the first
   three checks, if the phone shows the factory missing real pinches).

The decision is made when the screen is clear, and Braille Screen Input goes off only after
`-_processGestureEvent:` has also seen that last record (`VOTBSIGestureFrameDone`), so the whole pinch, its
lift included, is kept from VoiceOver's own gestures (a quick last finger could otherwise read as a flick).
Fingers landing more than 150 ms apart are two one-finger gestures for the core (two swipes, typed as
before), not a pinch. A cell held for the pair window just before a pinch (an "l") is typed first. A pinch
that turns enough for the factory to take it for a rotation first is the rotor's gesture: Braille Screen
Input goes off there too, and the rotor moves.

**Tests (macOS, Apple silicon, 30 November 2026).**

- `scripts/m5/test_bsi_adapter.sh`: `test_bsi_adapter: passes=202 fails=0` (167 before). The shape at each
  boundary (39 against 40 points, 151 against 150 of 200, exactly 45 degrees against just under, close
  fingers, a turn, a chase, one still finger); the detector (a third finger, a finger replaced before and
  after moving, an id coming back, the factory's word not carrying over between gestures); and on the real
  core after a screen-away calibration: pinches in and out leave and type nothing; all 15 two-dot chords
  with each finger drifting 39 points towards the other and the factory saying "pinching" are each typed
  and none is a pinch; a still chord the same; two-finger swipes whose fingers splay 50 points apart or
  close 50 points are a new line and a delete word; a second finger at 150 ms still pinches, at 151 ms not;
  one finger moving 39 points (a tap for the core) and the other 45 is not a pinch; a held "l" is typed,
  then the pinch leaves. Seven deliberate mistakes in a scratch copy of the header each made tests fail (a
  replaced finger accepted: 1; the 45-degree rule dropped: 1; the 40-point minimum dropped: 2; the factory
  not needed: 3; any ignored gesture taken as the core's verdict: 1; a third finger allowed: 1; one finger
  chasing the other accepted: 1).
- `bsi/scripts/test_host.sh`: `test_bsi: passes=129 fails=0` (the core is unchanged).
- `bsi/scripts/check_armv6.sh`: `check_armv6: fails=0`.
- `scripts/m5/test_typing_mode_builds.sh` with the four `vot`s built from 8aed54f, Homebrew's llvm:
  `fails=0`. Each build without Braille Screen Input is byte-identical to its 8aed54f build; each build
  with it is at 0 hard failures in `check_vot.sh` (nothing exported, no class, method or CFString added).
  Every flagged build has 2,216 more bytes of code (`__text`). `vot` alone: 338,368 bytes (338,192 before);
  with Direct Touch Typing 339,040 (338,880). With Touch Typing the code crossed a 16 KiB boundary of the
  `__TEXT` segment, so the file grew by a page: 355,728 (338,976), and with both modes 355,856 (339,104).
- Not verified on a phone: that the 2G's touch controller gives the factory a clean pinch (its state 5)
  while Braille Screen Input has the touches; the four checks' thresholds against real fingers in
  screen-away mode (a pinch with the phone held facing away, one finger of each hand or two of one hand);
  and that a pinch never triggers during real typing.

## 13. Open questions for Stephen

Stephen took the answers below as they stand (30 November 2026 03:30: "You got everything correct");
milestone 2 relies on them as noted.

- The gestures: settled on 30 November 2026, follow Apple's guide (section 7, Stephen at 05:39), and the
  way out is a pinch or the rotor (section 12.5, Stephen at 06:44). A new line in a single-line field whose
  return key is the plain "return" runs that key's action, for good now that the keyboard method is
  permanent (section 12.3). Delete word on two fingers left is not in Apple's guide at all (kept, since
  nothing there clashes with it). Still open: the pinch's thresholds against real fingers (section 12.5).
- The pair window: 350 ms (VoiceOver's default tap time) or tighter? It sets how long "l" waits.
  Milestone 2 uses VoiceOver's own double-tap time, as decided, and that is 251 ms in `vot` (section
  12.2), so tighter than 350.
- Should the core learn while typing (section 5), or only at calibration? Milestone 2: only at
  calibration (`adapt_shift` stays 0).
- The full cell types nothing in uncontracted English (UEB grade 1 gives it no meaning); is that right
  for milestone 1, or should it be reported in some other way? Milestone 2 types nothing for it and
  says "dots 1 2 3 4 5 6".
- How should a capitalised word end: this follows UEB's letters-sequence idea with the apostrophe kept
  inside a word, which should be checked against the UEB rules (section 8 of the Rules of UEB).
  Milestone 2 uses the core's rule unchanged.
- Each device's touch limit (3GS, iPhone 4, original iPad) still needs measuring, as on the 2G.
  Milestone 2 is for the 2G only (five touches).
