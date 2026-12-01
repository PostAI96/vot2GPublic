#!/usr/bin/env python3
"""Render iPod touch 1G piezo-buzzer sequences ({hertz_millisecs: [hz, ms, ...]}) as WAV files.

The iPod touch 1G (iPod1,1) buzzer is a PWM output driven by AppleARMPWMDevice (see
docs/ipod1-piezo.md): a 50 percent duty square wave at a whole-number frequency per step, 0 Hz = rest,
one sequence at a time, a new request (or the number 0) stops the old one. This script renders such
sequences to 16-bit mono WAV so they can be auditioned on speakers. Every generation setting is a
named, documented parameter (see Settings and docs/earcons.md).

Phase 1: render the 14 stock sequences of SystemSoundBuzzToneSequences.plist, exactly as the plist gives
them (frequencies and durations are never changed), plus a helper that renders two sound events with a
driver reset between them.
Phase 2: the VoiceOver earcons (VOICEOVER table below, hand-made from the STFT analysis of each sound),
the combined entries for sounds vot plays back to back (OVERLAPS), the dictionary (plist + JSON), WAVs with
and without the 40 ms lead-in, and spectrograms of the source sounds with the entry overlaid.

Usage:
  make_earcons.py stock --plist .../SystemSoundBuzzToneSequences.plist --out DIR [settings options]
  make_earcons.py pair  --plist PLIST --first A --second B --out DIR [--reset-gap-ms N] [options]
  make_earcons.py voiceover --out DIR [--sounds 3.1.3/Sounds --sounds 3.2/Sounds] [--reset-gap-ms N] [options]
      DIR/VoiceOverBuzzToneSequences.{plist,json}, DIR/voiceover/<entry>.wav (with the lead-in),
      DIR/voiceover-no-output/<entry>.wav (lead-in dropped), DIR/sequences-voiceover.txt,
      DIR/spectrograms/<sound>.png (only with --sounds; decodes Apple's AIFFs with afconvert into a temp dir)
  make_earcons.py settings --out DIR [options]      # only write settings.json / settings.txt

Options override the defaults; --settings FILE.json loads a saved settings file first.
"""
import argparse
import dataclasses
import json
import math
import os
import plistlib
import subprocess
import sys
import tempfile

import numpy as np
from scipy.io import wavfile
from scipy.signal import firwin, resample_poly


@dataclasses.dataclass
class Settings:
    # Output format.
    sample_rate: int = 44100          # Hz, output WAV sample rate
    # Square-wave level: the flat top of the wave, as a fraction of full scale (0.125 = -18.1 dBFS,
    # the level of Stephen's own square-wave renders). With band limiting the peak is a little higher
    # (about 1.1 to 1.2 times, the Gibbs overshoot at each edge).
    amplitude: float = 0.125
    # "bandlimited": draw the ideal square wave at sample_rate * oversample, low-pass it at cutoff_hz
    #   and decimate. Edges land at their exact times and there is no aliasing, so the pitch and
    #   timbre are those of the real PWM output, limited to the audible band.
    # "naive": draw the square wave directly at sample_rate (each sample is +A, -A or 0), as Apple's
    #   stock .caf files and Stephen's renders are drawn. Sharper-looking edges, but frequencies that
    #   do not divide the sample rate get jittered edges and audible aliasing at high pitches.
    render: str = "bandlimited"
    oversample: int = 32              # bandlimited only: internal rate multiplier
    cutoff_hz: float = 20000.0        # bandlimited only: low-pass cutoff before decimation
    # Duty cycle of the tone, fraction of each period spent high. The driver always uses 0x80000000
    # (half), so 0.5 is the hardware value; other values exist only for experiments.
    duty: float = 0.5
    # "reset": every tone step starts at the beginning of a high half-cycle (the driver reprograms the
    #   timer for each step). "continuous": phase carries on from step to step.
    phase: str = "reset"
    # Rests (hz 0) and the time after the sequence: output is held at 0, the middle level between the
    # square wave's high (+A) and low (-A). Not a parameter, stated here for completeness.
    #
    # Steps where hz * ms <= 1000 (one cycle or less; the driver passes a single-pulse flag, e.g. the
    # 840 Hz, 1 ms step of KeyPressed):
    #   "as-tone": render like any other step: high for half a period, then low until the step ends.
    #   "pulse": one high pulse lasting half a period (or the whole step if shorter), then rest level.
    single_cycle: str = "as-tone"
    # A boolean true in place of a frequency (no stock sequence uses it): the driver plays a single
    # pulse. Rendered as high for the whole step. Provisional; not confirmed on hardware.
    # Raised-cosine fade in and out at every tone step's start and end, in milliseconds. 0 = hard
    # edges, as the hardware switches.
    edge_ms: float = 0.0
    # Drop a leading 0 Hz step (most stock sequences start with 40 ms of silence; ScreenUnlocked 90).
    # False keeps the device's timing; Stephen's renders drop it.
    trim_leading_rest: bool = False
    # Extra silence appended after the sequence, in milliseconds.
    tail_ms: float = 0.0
    # Two events with a driver reset (pair command): silence, in milliseconds, between the end of the
    # first sequence (driver stopped with 0) and the start of the second request.
    reset_gap_ms: float = 0.0
    # Calibration only. "none": exact plist frequency. "floor": period rounded down to a whole number
    # of output samples, which is how Stephen's renders were made (it raises the pitch). Never used
    # for the delivered files.
    period_quantize: str = "none"

    def validate(self):
        assert self.render in ("bandlimited", "naive"), self.render
        assert self.phase in ("reset", "continuous"), self.phase
        assert self.single_cycle in ("as-tone", "pulse"), self.single_cycle
        assert self.period_quantize in ("none", "floor"), self.period_quantize
        assert 0 < self.amplitude <= 0.8 and 0 < self.duty < 1 and self.oversample >= 1


def load_sequences(plist_path):
    with open(plist_path, "rb") as f:
        d = plistlib.load(f)
    out = {}
    for name, entry in d.items():
        hm = entry["hertz_millisecs"]
        if len(hm) % 2:
            raise ValueError(f"{name}: odd number of entries (driver returns kIOReturnBadArgument)")
        out[name] = [(hm[i], hm[i + 1]) for i in range(0, len(hm), 2)]
    return out


def effective_hz(hz, s):
    if s.period_quantize == "floor":
        return s.sample_rate / math.floor(s.sample_rate / hz)
    return float(hz)


def render_steps(steps, s):
    """steps: list of (hz, ms); hz 0 = rest, hz True = single pulse. Returns float array at sample_rate."""
    s.validate()
    if s.trim_leading_rest and steps and steps[0][0] is not True and steps[0][0] == 0:
        steps = steps[1:]
    os_ = s.oversample if s.render == "bandlimited" else 1
    fs = s.sample_rate * os_
    total_ms = sum(ms for _, ms in steps) + s.tail_ms
    n = int(round(total_ms * fs / 1000.0))
    x = np.zeros(n)
    t_ms = 0.0
    phase_carry = 0.0
    for hz, ms in steps:
        a = int(round(t_ms * fs / 1000.0))
        t_ms += ms
        b = int(round(t_ms * fs / 1000.0))
        if b <= a:
            continue
        if hz is True:                       # single pulse of the step's length (provisional)
            x[a:b] = s.amplitude
            continue
        if hz == 0:
            continue                         # rest: middle level
        f = effective_hz(hz, s)
        t = np.arange(b - a) / fs
        ph = (t * f + (phase_carry if s.phase == "continuous" else 0.0)) % 1.0
        seg = np.where(ph < s.duty, s.amplitude, -s.amplitude)
        if hz * ms <= 1000 and s.single_cycle == "pulse":
            seg = np.where(t < s.duty / f, s.amplitude, 0.0)
        if s.edge_ms > 0:
            k = min(int(round(s.edge_ms * fs / 1000.0)), (b - a) // 2)
            if k > 0:
                ramp = 0.5 - 0.5 * np.cos(np.pi * np.arange(k) / k)
                seg[:k] *= ramp
                seg[-k:] *= ramp[::-1]
        x[a:b] = seg
        phase_carry = (phase_carry + (b - a) / fs * f) % 1.0
    if os_ > 1:
        taps = firwin(64 * os_ + 1, s.cutoff_hz, fs=fs, window=("kaiser", 9.0))
        x = resample_poly(x, 1, os_, window=taps)
        x = x[: int(round(total_ms * s.sample_rate / 1000.0))]
    return x


def render_reset_pair(steps_a, steps_b, s):
    """Event A plays to its end, the driver is stopped (number 0, output at rest level), reset_gap_ms
    of silence, then B is sent as a new request and plays from its first step (its own leading rest
    included unless trim_leading_rest)."""
    a = render_steps(steps_a, dataclasses.replace(s, tail_ms=0.0))
    b = render_steps(steps_b, s)
    gap = np.zeros(int(round(s.reset_gap_ms * s.sample_rate / 1000.0)))
    return np.concatenate([a, gap, b])


# ---------------------------------------------------------------------------------------------------------
# Phase 2: VoiceOver sounds (VoiceOverTouch.app/Sounds, 3.1.3, plus the three iPad 3.2-only sounds).
#
# Each entry was made by hand from the STFT analysis of the source sound (the `analyze` command draws the
# spectrogram with the entry overlaid). Rules, applied the same way to every sound:
#   * A tone lasts while the sound's envelope (3 ms RMS) is within 20 dB of the sound's own peak. The
#     buzzer has no volume control, so a decay can only be shown as a length.
#   * Its frequency is the dominant partial (the fundamental, or the strongest component for noisy sounds).
#   * Pitch sweeps become 4 ms steps holding each 4 ms window's mean frequency.
#   * A bright attack transient becomes a 2 ms tick at its frequency, as the stock KeyPressed click does.
#   * Frequencies are kept within the stock plist's range, 175 to 7,902 Hz (lower or higher ones clamped).
#   * Every tone step has hz * ms > 1000 (more than one cycle), so the driver's single-pulse rule never fires.
#   * A source onset later than 5 ms is kept as a rest so the buzzer stays in step with the audio; an onset
#     under 5 ms is dropped ("offset" below records the dropped ms, used only for the spectrogram overlay).
# LEAD_IN (the stock sequences' 0 Hz, 40 ms opening rest) is added in front of every entry when the
# dictionary is written; it is not part of the tables below.
LEAD_IN = (0, 40)
STOCK_MIN_HZ, STOCK_MAX_HZ = 175, 7902

# name: (source, offset_ms, flat [hz, ms, ...] without the lead-in, plain-words note)
VOICEOVER = {
    "Alert": ("3.1.3", 0, [0, 10, 434, 5, 368, 5, 434, 5, 368, 5, 434, 5, 368, 5, 434, 5, 368, 5, 416, 56, 0, 42, 589, 217],
              "Two sustained notes. The first, about 420 Hz, wavers between two close pitches for its first 40 ms "
              "(shown as 5 ms steps of 434 and 368 Hz), then holds 416 Hz. After a short silence, a long 589 Hz note."),
    "BubbleAppear": ("3.1.3", 2, [401, 4, 407, 4, 438, 4, 471, 4, 505, 4, 557, 4, 620, 4, 713, 4, 0, 113, 653, 4, 726, 4, 820, 4, 963, 4, 1170, 4],
                     "Two quick upward sweeps, like bubbles: 401 to 713 Hz in 32 ms, then, 113 ms later, 653 to 1170 Hz in 20 ms."),
    "BubbleDisappear": ("3.1.3", 0, [646, 4, 674, 4, 760, 4, 870, 4, 1039, 4, 1203, 2, 0, 40, 402, 4, 415, 4, 449, 4, 482, 4, 523, 4, 580, 4, 649, 4, 758, 4],
                        "Two quick upward sweeps, the high one first: 646 to 1203 Hz in 22 ms, then 402 to 758 Hz in 32 ms."),
    "ContainerTouch": ("3.2", 2, [700, 20, 780, 5, 1050, 5, 780, 5, 1050, 5, 780, 6],
                       "A short 700 Hz tone that turns into a two-note chord of about 780 and 1050 Hz, "
                       "shown as 5 ms steps alternating between the two notes; 46 ms in all."),
    "Drill": ("3.1.3", 0, [1446, 2, 557, 30, 0, 81, 743, 25, 0, 73, 832, 24],
              "Three rising plucked notes 100 ms apart: 557, 743 and 832 Hz, the first with a 1446 Hz attack tick."),
    "ElementBorder": ("3.1.3", 0, [5400, 2, 2970, 4, 1270, 5],
                      "A noisy click, 11 ms: a bright 5400 Hz tick falling through 2970 to 1270 Hz."),
    "ElementCenter": ("3.1.3", 0, [0, 22, 319, 10, 312, 10, 304, 10, 300, 114],
                      "A low swelling tone of 300 Hz that starts slightly sharp (319 Hz) and settles; 144 ms."),
    "EmptySpace": ("3.1.3", 0, [293, 65],
                   "A dull low buzz, one 293 Hz tone of 65 ms (the source is rich in harmonics)."),
    "InsertionPoint": ("3.1.3", 0, [0, 9, 3760, 2, 4500, 4, 4160, 4, 440, 6],
                       "A tiny noisy tick around 4000 Hz, with a faint low thump (440 Hz) at the end; 16 ms."),
    "PopupAppeared": ("3.2", 4, [603, 23, 0, 24, 310, 44, 0, 11, 900, 20, 0, 12, 463, 25],
                      "Four separate notes: 603, 310, 900 and 463 Hz, 20 to 44 ms each; 159 ms in all."),
    "Reorder": ("3.1.3", 0, [2719, 34],
                "A single 2719 Hz ping, 34 ms. A softer echo 70 ms later, 21 dB down, is left out."),
    "RotorLeft": ("3.1.3", 0, [0, 19, 7045, 15, 0, 1, 7111, 15, 0, 2, 7021, 12, 0, 8, 7150, 4],
                  "A high ratchet of four noise grains around 7000 Hz. The source leans left in stereo; the mono "
                  "buzzer cannot show that, so RotorLeft and RotorRight sound almost the same."),
    "RotorRight": ("3.1.3", 0, [0, 19, 7071, 14, 0, 2, 7056, 15, 0, 2, 6988, 12, 0, 9, 7023, 3],
                   "Same ratchet as RotorLeft, around 7000 Hz; the source leans right in stereo."),
    "ScreenChange": ("3.1.3", 0, [0, 58, 832, 25, 0, 31, 1109, 33],
                     "Two rising notes, 832 then 1109 Hz, after 58 ms of near silence. "
                     "The source file is identical to WebPageLoaded."),
    "ScrollPage": ("3.1.3", 0, [0, 22, 2330, 51],
                   "A soft, slightly noisy 2330 Hz tone, 51 ms. The source is very quiet (peak -31 dBFS); "
                   "the buzzer plays it at full strength."),
    "SecureCharacter": ("3.2", 1, [7902, 2, 0, 29, 2545, 7, 2000, 6],
                        "A very high tick (the source's 8.6 kHz is clamped to 7902 Hz), then 31 ms later a short "
                        "2545 Hz blip dropping to 2000 Hz."),
    "Select": ("3.1.3", 0, [1410, 2, 1575, 2, 1785, 3, 0, 88, 2330, 2, 2520, 2, 2660, 2],
               "Two tiny rising chirps 95 ms apart: 1410 to 1785 Hz, then 2330 to 2660 Hz."),
    "Volume": ("3.1.3", 1, [770, 5, 1330, 3, 1760, 3, 2450, 4, 1720, 4],
               "A fast upward chirp, 770 to 2450 Hz, falling back to 1720 Hz; 19 ms."),
    "WebPageLoaded": ("3.1.3", 0, [0, 58, 832, 25, 0, 31, 1109, 33],
                      "Same file as ScreenChange: 832 then 1109 Hz."),
    "WebPageLoaded-Alternate": ("3.1.3", 0, [0, 17, 2310, 43, 1415, 12],
                                "A slightly noisy 2310 Hz tone of 43 ms that drops to 1415 Hz for the last 12 ms."),
    "WrapBack": ("3.1.3", 0, [1890, 2, 557, 21, 0, 73, 1515, 2, 417, 26],
                 "Two plucked notes falling, 557 then 417 Hz, each with a short bright attack tick."),
    "WrapBack-Louder": ("3.1.3", 1, [1890, 2, 557, 21, 0, 73, 1515, 2, 417, 26],
                        "Louder version of WrapBack. The buzzer has no volume control, so it is the same sequence."),
    "WrapBoundary": ("3.1.3", 0, [372, 32, 0, 10, 378, 22, 0, 12, 371, 13, 0, 32, 374, 15],
                     "A rough low thud at about 375 Hz that bumps four times as it dies away; 136 ms."),
    "WrapBoundary-Alternate": ("3.1.3", 3, [175, 46, 0, 8, 175, 6, 0, 4, 175, 11, 0, 6, 175, 18],
                               "A low rumble of 100 to 160 Hz, below the stock range, so it is played at the stock "
                               "minimum of 175 Hz, in four pieces that die away; 99 ms."),
    "WrapForward": ("3.1.3", 0, [1515, 2, 417, 25, 0, 54, 1905, 2, 557, 22],
                    "Two plucked notes rising, 417 then 557 Hz, each with a short bright attack tick (WrapBack reversed)."),
    "WrapForward-Louder": ("3.1.3", 1, [1515, 2, 417, 27, 0, 52, 1905, 2, 557, 22],
                           "Louder version of WrapForward; same notes, as the buzzer has no volume control."),
}

# Sounds VoiceOver plays together: two or three -[VOTOutputManager playSoundFast:] calls back to back with no
# wait (each one is AudioServicesPlaySystemSound, so on the line-out they mix). From the 3.1.3 and 3.2 vot
# decompiles; see docs/earcons.md. (sounds in the order they start, where.)
OVERLAPS = [
    (("ElementBorder", "WrapForward"),
     "3.1.3 and 3.2: a flick onto an element on the next line; -[VOTScrubberManager willScrubContentWithContext:] "
     "(3.1.3 0x11174, 3.2 0x123c0) plays ElementBorder, then WrapForward."),
    (("ElementBorder", "WrapBack"),
     "3.1.3 and 3.2: the same method, flicking onto an element on the previous line."),
    (("ElementBorder", "ContainerTouch"),
     "3.2: _echoDifferentElement:forEvent: (0x209cc) plays ElementBorder, then "
     "_updateTouchContainerForElement:playSound: (0x1c858) plays ContainerTouch when the touch container changes."),
    (("ElementBorder", "WrapForward", "ContainerTouch"),
     "3.2: a flick to the next line that also enters a new container (willScrubContentWithContext:, then "
     "scrubberManager:willMoveToContext:)."),
    (("ElementBorder", "WrapBack", "ContainerTouch"),
     "3.2: the same, flicking to the previous line."),
    (("PopupAppeared", "ScreenChange"),
     "3.2: -[VOTElementManager handleNotification:withData:] (0x17aec), screen-changed notification with "
     "kAXScreenChangePopup: PopupAppeared, then _handleScreenChange:sound: on another thread, no wait, plays ScreenChange."),
    (("Select", "Select"),
     "3.2: _handleSimpleTap: (0x20828): performSimpleTap plays Select, then _handleSimulatedPress: plays it again "
     "(a double tap calls performSimpleTap twice)."),
    (("BubbleDisappear", "Select"),
     "3.2: _handlePerformTapAutofill: (0x19424) plays BubbleDisappear, then performSimpleTap plays Select when "
     "the candidate supports activation."),
]


def pairs_of(flat):
    return [(flat[i], flat[i + 1]) for i in range(0, len(flat), 2)]


def check_sequence(name, steps):
    """The rules every VoiceOver entry must follow (driver limits and the stock plist's range)."""
    for hz, ms in steps:
        assert isinstance(ms, int) and 1 <= ms <= 469, (name, hz, ms)
        assert isinstance(hz, int) and (hz == 0 or STOCK_MIN_HZ <= hz <= STOCK_MAX_HZ), (name, hz, ms)
        assert hz == 0 or hz * ms > 1000, (name, hz, ms, "single-cycle step")


def strip_lead_in(steps):
    """Runtime rule for vot when no headphone, line-out or dock route is active: drop the leading 0 Hz,
    40 ms step (and only that step) before sending the sequence to the buzzer."""
    return steps[1:] if steps and tuple(steps[0]) == LEAD_IN else steps


def strip_leading_rests(steps):
    while steps and steps[0][0] == 0:
        steps = steps[1:]
    return steps


def voiceover_dictionary(reset_gap_ms):
    """Returns {name: entry} in the stock plist's form. Single sounds: {"hertz_millisecs": [0, 40, ...]}.
    Combined "<A>+<B>": two driver requests with a reset between them:
    {"requests": [{"hertz_millisecs": lead-in + A}, {"hertz_millisecs": B minus its leading rest}],
     "reset_gap_ms": N}: send request 1, wait its length, send the number 0 (stop), wait N ms, send request 2."""
    d = {}
    for name, (_src, _off, flat, _note) in VOICEOVER.items():
        steps = pairs_of(flat)
        check_sequence(name, steps)
        d[name] = {"hertz_millisecs": list(LEAD_IN) + flat}
    for names, _where in OVERLAPS:
        reqs = [{"hertz_millisecs": list(LEAD_IN) + VOICEOVER[names[0]][2]}]
        for b in names[1:]:
            sb = strip_leading_rests(pairs_of(VOICEOVER[b][2]))
            reqs.append({"hertz_millisecs": [v for st in sb for v in st]})
        d["+".join(names)] = {"requests": reqs, "reset_gap_ms": int(reset_gap_ms)}
    return d


def entry_requests(entry):
    reqs = entry["requests"] if "requests" in entry else [entry]
    return [pairs_of(r["hertz_millisecs"]) for r in reqs]


def render_entry(entry, s, lead_in=True):
    reqs = entry_requests(entry)
    if not lead_in:
        reqs[0] = strip_lead_in(reqs[0])
    no_tail = dataclasses.replace(s, tail_ms=0.0)   # tail_ms only after the last request
    x = render_steps(reqs[0], s if len(reqs) == 1 else no_tail)
    for i, r in enumerate(reqs[1:], 2):      # the reset pair rule, applied request by request
        xr = render_steps(r, s if i == len(reqs) else no_tail)
        x = render_reset_pair_rendered(x, xr, entry["reset_gap_ms"], s)
    return x


def render_reset_pair_rendered(xa, xb, gap_ms, s):
    """As render_reset_pair, for already rendered events: A to its end, driver stopped, gap, B."""
    return np.concatenate([xa, np.zeros(int(round(gap_ms * s.sample_rate / 1000.0))), xb])


def entry_ms(entry, lead_in=True):
    reqs = entry_requests(entry)
    if not lead_in:
        reqs[0] = strip_lead_in(reqs[0])
    return sum(ms for r in reqs for _, ms in r) + entry.get("reset_gap_ms", 0) * (len(reqs) - 1)


def describe_steps(steps):
    parts = []
    for hz, ms in steps:
        parts.append(f"silence {ms} ms" if hz == 0 else f"{hz} hertz for {ms} ms")
    return "; ".join(parts)


def describe_voiceover(d):
    out = []
    for name in sorted(d, key=lambda n: ("+" in n, n.lower())):
        e = d[name]
        if "requests" in e:
            names = name.split("+")
            where = next(w for n, w in OVERLAPS if "+".join(n) == name)
            reqs = entry_requests(e)
            txt = (f"{name}: {entry_ms(e)} milliseconds with the lead-in, {entry_ms(e, False)} without. {where} "
                   f"Request 1, {names[0]} with the lead-in: {describe_steps(reqs[0])}.")
            for i, (n, r) in enumerate(zip(names[1:], reqs[1:]), 2):
                txt += (f" Then the driver is stopped, a {e['reset_gap_ms']} ms gap, and request {i}, {n}: "
                        f"{describe_steps(r)}.")
            out.append(txt)
        else:
            src, _off, _flat, note = VOICEOVER[name]
            out.append(f"{name}: {entry_ms(e)} milliseconds with the lead-in, {entry_ms(e, False)} without. "
                       f"{note} Steps: {describe_steps(pairs_of(e['hertz_millisecs']))}.")
    return "\n\n".join(out) + "\n"


def decode_sounds(dirs, tmp):
    """AIFF -> WAV with macOS afconvert into tmp (analysis only; nothing of Apple's is written elsewhere).
    Later directories fill in only the names the earlier ones lack (3.1.3 first, then 3.2)."""
    found = {}
    for d in dirs:
        for fn in sorted(os.listdir(d)):
            if fn.endswith(".aiff") and fn[:-5] not in found:
                dst = os.path.join(tmp, fn[:-5] + ".wav")
                subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16", os.path.join(d, fn), dst], check=True)
                found[fn[:-5]] = dst
    return found


def spectrogram_png(wav, name, out_png):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from scipy.signal import spectrogram
    sr, x = wavfile.read(wav)
    x = x.astype(float) / 32768
    if x.ndim > 1:
        x = x.mean(axis=1)
    src, off, flat, note = VOICEOVER[name]
    n = 441 if len(x) > 0.06 * sr else 220          # 10 ms window, or 5 ms for the shortest sounds
    x = np.concatenate([x, np.zeros(n)])
    f, t, S = spectrogram(x, sr, window="hann", nperseg=n, noverlap=n - n // 10, nfft=8192)
    D = 10 * np.log10(S + 1e-14)
    D -= D.max()
    tones = [hz for hz, _ in pairs_of(flat) if hz]
    fmax = min(sr / 2, max(2500.0, 1.6 * max(tones)))
    fig, ax = plt.subplots(figsize=(9, 4.5))
    ax.pcolormesh(t * 1000, f, D, vmin=-70, vmax=0, shading="auto", cmap="magma")
    tm = off
    for hz, ms in pairs_of(flat):
        if hz:
            ax.plot([tm, tm + ms], [hz, hz], color="cyan", lw=2.2)
        tm += ms
    ax.set_ylim(0, fmax)
    ax.set_xlim(0, len(x) / sr * 1000)
    ax.set_xlabel("time, ms (source sound; the 40 ms lead-in is not shown)")
    ax.set_ylabel("Hz")
    ax.set_title(f"{name} ({src} source). Cyan: the buzzer entry's tones. Colour: STFT level, 0 to -70 dB",
                 fontsize=9)
    fig.tight_layout()
    fig.savefig(out_png, dpi=90)
    plt.close(fig)


def write_wav(path, x, s):
    peak = float(np.max(np.abs(x))) if len(x) else 0.0
    if peak >= 1.0:
        raise ValueError(f"{path}: would clip (peak {peak:.3f}); lower amplitude")
    wavfile.write(path, s.sample_rate, np.round(x * 32767).astype(np.int16))
    return peak


def dbfs(v):
    return 20 * math.log10(v) if v > 0 else float("-inf")


def write_settings(outdir, s):
    with open(os.path.join(outdir, "settings.json"), "w") as f:
        json.dump(dataclasses.asdict(s), f, indent=2)
    lines = [
        "Generation settings used for these files.",
        f"Sample rate: {s.sample_rate} hertz, 16-bit, mono WAV.",
        f"Square wave level: {s.amplitude} of full scale, {dbfs(s.amplitude):.1f} dBFS at the flat top.",
        f"Duty cycle: {s.duty * 100:g} percent high.",
        f"Rendering: {s.render}" + (f", oversampled {s.oversample} times, low-passed at {s.cutoff_hz:g} hertz."
                                   if s.render == "bandlimited" else ", drawn directly at the output rate."),
        f"Phase at each tone step: {s.phase}.",
        "Rests (0 hertz): silence at the middle level.",
        f"One-cycle-or-shorter steps: {s.single_cycle}.",
        f"Edge fade: {s.edge_ms:g} milliseconds" + (" (hard edges)." if s.edge_ms == 0 else "."),
        f"Leading rest trimmed: {'yes' if s.trim_leading_rest else 'no'}.",
        f"Tail silence added: {s.tail_ms:g} milliseconds.",
        f"Reset gap between two events: {s.reset_gap_ms:g} milliseconds.",
        f"Frequency handling: {'exact plist frequency' if s.period_quantize == 'none' else 'period floored to whole samples (calibration only)'}.",
    ]
    with open(os.path.join(outdir, "settings.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")


def describe(seqs):
    """Plain-text description of each sequence, for reading aloud."""
    groups = {}
    for name in sorted(seqs):
        groups.setdefault(tuple(seqs[name]), []).append(name)
    out = []
    for name in sorted(seqs):
        steps = seqs[name]
        total = sum(ms for _, ms in steps)
        tones = [(hz, ms) for hz, ms in steps if hz]
        parts = []
        for hz, ms in steps:
            if hz is True:
                parts.append(f"single pulse {ms} ms")
            elif hz == 0:
                parts.append(f"silence {ms} ms")
            else:
                note = " (one cycle or less)" if hz * ms <= 1000 else ""
                parts.append(f"{hz} hertz for {ms} ms{note}")
        same = [n for n in groups[tuple(steps)] if n != name]
        line = (f"{name}: {total} milliseconds in all, {len(tones)} tone steps, "
                f"{min(h for h, _ in tones)} to {max(h for h, _ in tones)} hertz. ")
        if same:
            line += "Identical to " + " and ".join(same) + ". "
        line += "Steps: " + "; ".join(parts) + "."
        out.append(line)
    return "\n\n".join(out) + "\n"


def settings_from_args(args):
    s = Settings()
    if args.settings:
        with open(args.settings) as f:
            s = dataclasses.replace(s, **json.load(f))
    over = {}
    for field in dataclasses.fields(Settings):
        v = getattr(args, field.name, None)
        if v is not None:
            over[field.name] = v
    s = dataclasses.replace(s, **over)
    s.validate()
    return s


def run_voiceover(args, s):
    d = voiceover_dictionary(s.reset_gap_ms)
    with open(os.path.join(args.out, "VoiceOverBuzzToneSequences.plist"), "wb") as f:
        plistlib.dump(d, f, fmt=plistlib.FMT_XML, sort_keys=True)
    with open(os.path.join(args.out, "VoiceOverBuzzToneSequences.json"), "w") as f:
        json.dump(d, f, indent=1, sort_keys=True)
        f.write("\n")
    with open(os.path.join(args.out, "sequences-voiceover.txt"), "w") as f:
        f.write(describe_voiceover(d))
    for folder, lead in (("voiceover", True), ("voiceover-no-output", False)):
        os.makedirs(os.path.join(args.out, folder), exist_ok=True)
        for name in sorted(d):
            x = render_entry(d[name], s, lead_in=lead)
            peak = write_wav(os.path.join(args.out, folder, name + ".wav"), x, s)
            if lead:
                print(f"{name}.wav  {len(x) / s.sample_rate * 1000:.0f} ms  peak {dbfs(peak):.1f} dBFS")
    if args.sounds:
        os.makedirs(os.path.join(args.out, "spectrograms"), exist_ok=True)
        with tempfile.TemporaryDirectory() as tmp:
            wavs = decode_sounds(args.sounds, tmp)
            missing = sorted(set(VOICEOVER) - set(wavs))
            assert not missing, missing
            for name in sorted(VOICEOVER):
                spectrogram_png(wavs[name], name, os.path.join(args.out, "spectrograms", name + ".png"))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["stock", "pair", "settings", "voiceover"])
    ap.add_argument("--sounds", action="append", default=[],
                    help="voiceover: VoiceOverTouch.app/Sounds folder(s) to draw spectrograms from (3.1.3 first, then 3.2)")
    ap.add_argument("--plist")
    ap.add_argument("--out", required=True)
    ap.add_argument("--first")
    ap.add_argument("--second")
    ap.add_argument("--settings", help="JSON settings file to start from")
    for field in dataclasses.fields(Settings):
        opt = "--" + field.name.replace("_", "-")
        if field.type is bool or field.type == "bool":
            ap.add_argument(opt, dest=field.name, default=None, type=lambda v: v.lower() in ("1", "true", "yes"))
        else:
            typ = {"int": int, "float": float, "str": str}.get(field.type if isinstance(field.type, str)
                                                                else field.type.__name__, str)
            ap.add_argument(opt, dest=field.name, default=None, type=typ)
    args = ap.parse_args()
    s = settings_from_args(args)
    os.makedirs(args.out, exist_ok=True)
    write_settings(args.out, s)
    if args.command == "settings":
        return
    if args.command == "voiceover":
        return run_voiceover(args, s)
    seqs = load_sequences(args.plist)
    if args.command == "stock":
        d = os.path.join(args.out, "stock-ipod")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(args.out, "sequences.txt"), "w") as f:
            f.write(describe(seqs))
        for name in sorted(seqs):
            x = render_steps(seqs[name], s)
            peak = write_wav(os.path.join(d, name + ".wav"), x, s)
            print(f"{name}.wav  {len(x) / s.sample_rate * 1000:.0f} ms  peak {dbfs(peak):.1f} dBFS")
    else:
        x = render_reset_pair(seqs[args.first], seqs[args.second], s)
        name = f"{args.first}+{args.second}.wav"
        peak = write_wav(os.path.join(args.out, name), x, s)
        print(f"{name}  {len(x) / s.sample_rate * 1000:.0f} ms  peak {dbfs(peak):.1f} dBFS")


if __name__ == "__main__":
    sys.exit(main())
