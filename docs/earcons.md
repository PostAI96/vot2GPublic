# Piezo earcons for the iPod touch 1G: phase 1 (stock sequences) and phase 2 (VoiceOver sounds)

Goal of the earcons work: VoiceOver earcons played through the iPod touch 1G's (iPod1,1) piezo buzzer
as `hertz_millisecs` sequences (driver: see [ipod1-piezo.md](ipod1-piezo.md)). Phase 1, done here,
renders the 14 stock sequences of `Celestial.framework/SystemSoundBuzzToneSequences.plist` (3.1.3) as
WAV files so that Stephen can tune the generation settings by ear; he approved them on 2026-12-01 ("They
sounded just fine to me."). Phase 2 converts VoiceOver's sounds with those settings unchanged; see
[Phase 2](#phase-2-voiceover-sounds) below.

Generator: `scripts/earcons/make_earcons.py` (numpy, scipy). The venv is `.venv-earcons/`, which is
gitignored.

```sh
PL=votdiff/ipod1_3.1.3/rootfs/System/Library/PrivateFrameworks/Celestial.framework/SystemSoundBuzzToneSequences.plist
.venv-earcons/bin/python scripts/earcons/make_earcons.py stock --plist $PL --out OUT        # OUT/stock-ipod/<Name>.wav
.venv-earcons/bin/python scripts/earcons/make_earcons.py pair  --plist $PL --first A --second B --reset-gap-ms 0 --out OUT
#   any setting: --render naive --edge-ms 0.5 --single-cycle pulse --amplitude 0.2 --trim-leading-rest true ...
#   or --settings OUT/settings.json (written on every run) to reproduce a run
```

Outputs (none committed): `stock-ipod/<plist name>.wav` (44.1 kHz, 16-bit, mono), `settings.json`,
`settings.txt`, and `sequences.txt`, a plain-words list of every step.

## Generation settings (defaults)

| setting | default | meaning |
|---|---|---|
| `sample_rate` | 44100 | output rate |
| `amplitude` | 0.125 (-18.1 dBFS) | square-wave plateau; matches Stephen's renders. The Gibbs overshoot puts the peak at -15.8 to -16.6 dBFS |
| `render` | `bandlimited` | ideal edges drawn at `oversample` (32) times the rate, FIR low-pass at `cutoff_hz` (20 kHz, Kaiser beta 9, 2049 taps), then decimated. `naive` draws +A/-A/0 per output sample, like the reference files |
| `duty` | 0.5 | the driver always passes 0x80000000 |
| `phase` | `reset` | each tone step starts at the start of a high half-cycle (the driver reprograms the timer per step) |
| rests | 0 | hz 0 means the middle level (silence) |
| `single_cycle` | `as-tone` | steps with hz*ms <= 1000, where the driver sets its single-pulse flag (stock: KeyPressed's 840 Hz, 1 ms), are rendered like any other tone. `pulse` gives one high half-period, then rest |
| `true` entry | high for the step | the driver's single pulse; provisional, and no stock sequence uses it |
| `edge_ms` | 0 | raised-cosine fade at every tone step's start and end |
| `trim_leading_rest` | false | drop a leading 0 Hz step (40 ms; 90 ms in ScreenUnlocked) |
| `tail_ms` | 0 | silence appended at the end |
| `reset_gap_ms` | 0 | `pair` only: silence between A's end (driver stopped with 0) and B's new request |
| `period_quantize` | `none` | calibration only. `floor` rounds the period down to whole output samples, as Stephen's renderer does |

Sample positions come from cumulative milliseconds, rounded once per step boundary, so there is no drift.
Frequencies and durations are taken unchanged from the plist.

Aliasing check, 500 ms steady tone, inharmonic energy below total: 7902 Hz: bandlimited 38.5 dB,
naive 10.1 dB; 4435 Hz: 42.2 against 12.2; 2349 Hz: 44.8 against 14.2.

## Driver reset between two events (`pair`)

A plays every step to its end. The driver is stopped with the number 0, so the output is at rest level.
After `reset_gap_ms` of silence, B is sent as a new request and plays from its first step, its own
leading rest included. Output name: `A+B.wav`. For example, KeyPressed+ScreenLocked with a 5 ms gap is
44 + 5 + 64 = 113 ms. The earlier idea of alternating slices of two sounds is dropped.

## Calibration against Stephen's square-wave renders (2026-12-01)

His files, which are references only and are kept neither in git nor in the zip: AAC m4a renders of
Alarm2, Alarm3 and Alarm5. Measurements, made with the leading 40 ms trimmed from ours (his files do
not have it):

- Length is equal to within 1 sample (26548/26548, 70030/70031, 31663/31664). Tone onsets and offsets
  are within 0.2 ms. Tone RMS: -18.30/-18.30, -18.23/-18.48, -18.57/-18.55 dBFS (his/ours).
- His waveform: hard-edged, plateau about 0.12. Even harmonics are at -72 dB (50 percent duty). Every
  tone starts high.
- His periods are whole samples, rounded down. Measured half-period runs, Alarm2: 1661 Hz gives 13/13
  samples (1696.2 Hz) and 2349 Hz gives 9/9 (2450.0 Hz). Alarm3: 2960 gives 7/7 (3150), 4435 gives 4/5
  (4900) and 4186 gives 5/5 (4410). Alarm5: 5274 gives 4/4 (5512.5) and 4699 gives 4/5 (4900). So his
  pitches are sharp by 36 to 173 cents. In Alarm3 the long 4186 Hz notes are 90 cents sharp; this is
  the pitch difference Stephen noticed. Per his instruction, our files keep the plist values.
- `--render naive --period-quantize floor --trim-leading-rest true` reproduces his tones, with per-tone
  waveform correlation (best lag within 12 samples) of 0.97 to 0.99, or 0.81 to 0.91 for the 4.4 to 5.5
  kHz tones, where AAC removes harmonics above about 13 kHz.

Stock .caf references (Stephen's alarm, connect_power, lock and Tock) are naive three-level square waves.
alarm.caf has only the sample values -2904, 0 and 2903. Its tones are 175.0, 261.8, 185.1 and 277.2 Hz,
about 98 ms each, matching the Alarm sequence. connect_power.caf has 223, 250 and 265 Hz tones of 50 ms
with 10 ms gaps, matching ConnectedToPower. In Tock.caf, the 840 Hz step of KeyPressed shows as one full
cycle of 26 low and 26 high samples.

## Phase 2: VoiceOver sounds

```sh
S1=vot/3gs_3.1.3/System/Library/CoreServices/VoiceOverTouch.app/Sounds          # 23 sounds
S2=<ipad_3.2 VoiceOverTouch.app>/Sounds                                          # adds ContainerTouch, PopupAppeared, SecureCharacter
.venv-earcons/bin/python scripts/earcons/make_earcons.py voiceover --out OUT --sounds $S1 --sounds $S2 [--reset-gap-ms N]
```

Committed results: `scripts/earcons/VoiceOverBuzzToneSequences.plist` and `.json` (the dictionary; the JSON is
force-added past the repo's `*.json` ignore rule). Not
committed: `OUT/voiceover/*.wav`, `OUT/voiceover-no-output/*.wav`, `OUT/spectrograms/*.png`.

Sources: the 23 files shared by 3.1.3 and iPad 3.2 are byte-identical (`cmp`), so 3.1.3's are used plus the
three 3.2-only files. `ScreenChange.aiff` and `WebPageLoaded.aiff` are the same file.

### Translation rules (the `VOICEOVER` table)

Each entry was written by hand from an STFT of the source (10 ms Hann window, 1 to 5 ms hop; 2 ms for the
shortest sounds), with the same rules for every sound:

- Length: a tone lasts while the 3 ms RMS envelope is within 20 dB of the sound's peak (the buzzer has no
  volume, so a decay can only be a length).
- Pitch: the dominant partial (the fundamental; the strongest band for noise-like sounds).
- Sweeps: 4 ms steps at each window's mean frequency. Attack transients: a 2 ms tick at their frequency,
  then the note (KeyPressed builds its click from 1 to 2 ms steps). Two simultaneous notes (Alert's
  opening, ContainerTouch's end): 5 ms steps alternating between them.
- Range: 175 to 7,902 Hz, the stock plist's range (WrapBoundary-Alternate's 100 to 160 Hz becomes 175;
  SecureCharacter's 8.6 kHz tick becomes 7,902). Every tone has hz * ms > 1000, so the driver's
  single-pulse flag never fires; `check_sequence` enforces this and 1 <= ms <= 469.
- Onsets later than 5 ms into the file are kept as a rest (ScreenChange: 58 ms) so the buzzer stays in
  step with the audio; shorter ones are dropped (the `offset` column, used only by the overlay).

Lost on the buzzer: level (the -Louder variants equal the plain ones; ScrollPage, -31 dBFS peak, plays at
full strength), stereo (RotorLeft is +3.7 dB left, RotorRight +2.5 dB right, otherwise nearly the same),
and timbre. Never referenced by either vot: ElementCenter, WebPageLoaded-Alternate, WrapBoundary-Alternate,
WrapBack-Louder, WrapForward-Louder (entries kept so that every sound has one).

### Lead-in

`LEAD_IN = (0, 40)`, the stock sequences' opening rest, is the first step of every entry (and of the first
request of every combined entry), so the buzzer stays in step with the same sound on the line-out or dock.

### Overlapping sounds (`OVERLAPS`)

Playback in vot: `-[VOTOutputManager playSoundFast:]` (3.1.3 0x4008, 3.2 0x3cf0) -> `VOTOutputSoundComponent`
-> `-[VOTSound play]` -> `AudioServicesPlaySystemSound`, one cached SystemSoundID per file; nothing stops a
playing sound, so back-to-back calls mix. `VOTOutputRequest addSound:` is never called. Back-to-back pairs
(3.1.3 decompile `vo2g/analysis/ghidra/core/vot.c`, 3.2 decompile `build/ghidra_ipad32/vot.c`):

| entry | version | where |
|---|---|---|
| ElementBorder+WrapForward, ElementBorder+WrapBack | 3.1.3, 3.2 | `-[VOTScrubberManager willScrubContentWithContext:]` 3.1.3 0x11174, 3.2 0x123c0 |
| ElementBorder+ContainerTouch | 3.2 | `_echoDifferentElement:forEvent:` 0x209cc, then `_updateTouchContainerForElement:playSound:` 0x1c858 |
| ElementBorder+WrapForward+ContainerTouch, ElementBorder+WrapBack+ContainerTouch | 3.2 | scrub, then `scrubberManager:willMoveToContext:` |
| PopupAppeared+ScreenChange | 3.2 | `-[VOTElementManager handleNotification:withData:]` 0x17aec, case 1000 with `kAXScreenChangePopup`; `_handleScreenChange:sound:` queued with `kSCRCThreadNoWait` |
| Select+Select | 3.2 | `_handleSimpleTap:` 0x20828: `performSimpleTap` then `_handleSimulatedPress:` |
| BubbleDisappear+Select | 3.2 | `_handlePerformTapAutofill:` 0x19424 then `performSimpleTap` |

Not combined: Select then ScreenChange and Alert then ScreenChange come from separate events (vot cannot
combine them in advance; the second request stops the first). Unconfirmed: ContainerTouch twice, and
InsertionPoint then WrapBoundary in 3.2 (`_handleUserSelection:` 0x1e8d0 / `_outputSelectionDifference:`
0x1eb98); the 3.1.3 equivalent is unreachable.

Rule (Stephen, 08:56): request 1 (lead-in + A) plays to its end, the driver is stopped with the number 0,
`reset_gap_ms` (default 0) passes, then B is sent as a new request starting with its first tone (B's own
leading rest removed); likewise for a third sound. Dictionary form, since a stop cannot be written inside
one `hertz_millisecs` list:

```
"ElementBorder+WrapForward" = { requests = ( { hertz_millisecs = (0, 40, 5400, 2, ...); },
                                             { hertz_millisecs = (1515, 2, 417, 25, ...); } );
                                reset_gap_ms = 0; };
```

### No audio output: the 0 ms rule, and what the firmware does (static analysis, 3.1.3 iPod1,1)

Rule for vot (implemented in the iPod touch 1G add-on, [piezo-earcons.md](piezo-earcons.md)): when no headphone, line-out or dock audio route is active, drop the first step,
the `0, 40` lead-in, and only that step, before sending an entry (for a combined entry: its first request).
`strip_lead_in()` in the script is this rule; `voiceover-no-output/` is rendered with it.

Route check vot should use: `[[AVSystemController sharedAVSystemController]
attributeForKey:AVController_ActiveAudioRouteAttribute]`, cached and refreshed on
`AVSystemController_ActiveAudioRouteDidChangeNotification` (vot already does this: `src/VoiceOverTouch/VOTWorkspace.m`
lines 159-160 and 883; 3.1.3 vot.c L12145, L12599). Celestial `-[AVSystemController attributeForKey:]` 0x341c4a40
maps it (0x341c4c0c) to `kFigPlayerProperty_ActiveAudioRoute`, normalised by `+[AVController
compatibleAudioRouteForRoute:]` 0x341d2380. CoreMedia `cmsmCopyCurrentActiveDeviceRouteGuts` 0x31f6b180 builds the
route from the VAD output ports (table 0x382dfb38: `plou` LineOut, `phpw` Headphone, `phpb` HeadsetBT, `phpB`
HeadphonesBT, `prec` Receiver, `pspk` Speaker, `ptto` TTY, `puso` USB). External output = LineOut, Headphone,
Headset, HeadphonesBT, HeadsetBT, USB, TTY; none = nil/empty, Speaker, Receiver. vot's current test
`isEqualToString:@"Speaker"` is never true on N45. `HeadphoneJackIsConnected` (0x31f34b44: `ptto`/`phpw` only)
misses dock line-out and USB. `kAudioSessionProperty_AudioRoute` needs an initialised session. Not settled: the
value N45 reports with nothing plugged in (the code suggests nil).

Does the stock path change the lead-in without a route? No. mediaserverd (0xad14
`CMSessionMgrSystemSoundShouldPlay`; 0xaf2c `tst flags,#1` starts the beep; 0xb064 -> 0xc240 `tst r4,#16` ->
`FigMediaServerBuzzForSystemSoundID`, after the beep) -> MediaToolbox 0x301e6e84 -> `CMSessionMgrBuzzForSystemSound`
0x31f6a9ac -> `cmsmBuzz` 0x31f33dfc passes the plist dictionary unchanged. In
`cmsmSystemSoundShouldPlayGutsGuts` 0x31f6b434 (CoreMedia.c L42166-42178) `sound-effects-speaker` false clears the
Buzz bit (`& 0xef`), `sound-effects-headphones` false clears Beep (`& 0xfe`), and a NULL
`cmsmCopyCurrentActiveRouteForSystemSound()` clears only Beep (`& 0xfe`). So with nothing plugged in the stock
iPod still waits 40 ms before buzzing.

Is the lead-in buzzer warm-up? No evidence of it. `AppleARMPWMDevice` 0xc031e4dc stops the channel, then runs the
first step (0xc031e390) inside the same call; a tone is programmed before `setTimeoutMS` (0xc031e498) is armed; a
0 Hz step only calls stopPWM (0xc031e48a). `AppleS5L8900XTimer` program 0xc05ab840 is identical for the first and
later tones; stop 0xc05aba04 and start 0xc05aba98 make no clock-gate or power calls; the buzzer DT node has only
`reg`. Recommendation: the 0 ms rule is safe as far as the code shows; if hardware shows the first tone clipped,
try a 1 to 2 ms rest, not 40. Hardware only: piezo ramp-up on a tone-first sequence, call-to-sound latency and
`setTimeoutMS` accuracy, clock gating after long sleep, the route values per accessory, whether "Both" aligns
click and beep, and whether `mobile` may set the buzzer's properties.

## Open points

- Single-pulse behaviour, the timer clock (the exact period rounding), and IOTimerEventSource latency
  have not been confirmed on hardware.
- Phase 2 entries await Stephen's listening check.
