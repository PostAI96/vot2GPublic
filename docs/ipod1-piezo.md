# The iPod touch 1G piezo buzzer on iPhone OS 3.1.3 (research only)

Stephen asked (iMessage, 2026-12-01): "When checking the 3.1.3 firmware, note how the piezo buzzer works,
because I want to implement earcons via the buzzer". This is what the iPod touch 1st generation's
(iPod1,1, board N45) 3.1.3 (7E18) firmware shows. Nothing was built on it and nothing ran on a device.

## In short

The buzzer is not part of the audio system. It is a PWM output of the SoC's timer block, owned by the
kernel driver `AppleARMPWMDevice` (in `AppleARMPlatform.kext`), which user space drives by setting
properties on the IOKit service named `buzzer`. It plays square-wave tones of any whole-number frequency
for durations given in milliseconds, as a list of (hertz, milliseconds) pairs, optionally repeated; 0 Hz
is silence. There is no volume, waveform or duty control from user space, and only one sequence plays at
a time: a new one stops the old. Apple's keyboard clicks, lock sounds and alerts are 14 fixed sequences
in a plist, played by CoreMedia inside `mediaserverd` when a system sound plays.

For VoiceOver earcons this means: short tone patterns (clicks, chirps, two-note figures) are possible
and cheap, and VoiceOver could most likely drive the buzzer directly through IOKit with its own
sequences, without going through the audio system at all. Speech still needs headphones.

## Evidence

### The hardware: a PWM channel on the timer, not the codec

From the device tree in the IPSW (`Firmware/all_flash/all_flash.n45ap.production/DeviceTree.n45ap.img3`,
decrypted with the iv and key from Legacy-iOS-Kit-Keys @033cbc09 `iPod1,1/7E18`):

```
/device-tree/arm-io/timer             device_type = timer   compatible = timer,s5l8900x
/device-tree/arm-io/timer/buzzer      device_type = pwm     reg = 20000000 00000000 ffff0000
/device-tree/arm-io/i2c1/audio0       device_type = audio-control  compatible = audio-control,wm8758
/device-tree/arm-io/i2s1/audio0       device_type = audio-data     compatible = audio-data,wm8758
```

So the buzzer hangs off the S5L8900 timer block as a PWM channel; the audio codec (Wolfson WM8758) is a
separate device. Celestial's N45 route table agrees that the iPod has no speaker in the audio system:
`System/Library/PrivateFrameworks/Celestial.framework/N45/RouteNameToAudioDeviceUID.plist` lists only
`Default => "WM8758 Output Device audio0"` and `USB => "USB Audio Output"`, where the general table maps
Speaker, Receiver and the headset routes to the iPhone's baseband audio.

SpringBoard's `N45AP.plist` declares `"piezo-clicker" => true`; Settings' `Sounds.plist` shows a
"Sound Effects" item (Speaker, Headphones, Both; values 1, 2, 3) only on devices with `piezo-clicker`.
The iPod touch 2G's `N72AP.plist` includes N45AP but overrides `"piezo-clicker" => false` (it has a real
speaker), so all of this is specific to the first-generation iPod touch.

### The kernel driver: `AppleARMPWMDevice`

The kernelcache (`kernelcache.release.s5l8900x`, img3 decrypted with the keys page's iv/key, then LZSS)
is an ARMv6 Mach-O. The string `hertz_millisecs` is in `AppleARMPlatform.kext`'s `__cstring` next to
`AppleARMPWMDevice`, `AppleARMPWM`, `repeat` and `%s: malformed actions list`. Its one code reference is
in the kext's Thumb code at 0xc031e562, inside the function at 0xc031e4dc, a virtual method of the
class (a vtable slot at 0xc0326df8 points to it) that behaves as its `setProperties`. The kernelcache has
no symbols, so the names here come from behaviour. Disassembled (capstone), it does this:

1. Stops whatever is playing: stops the PWM channel, cancels the timer, releases the previous sequence.
2. If the argument is a number: 0 means stop; any other value starts a continuous tone at that
   frequency (it calls the tone routine with the number as the frequency and 0x80000000 as the duty).
3. If it is a dictionary: takes `hertz_millisecs` as an array. An odd number of entries returns
   `0xe00002c2` (kIOReturnBadArgument). It keeps an iterator over the array and the `repeat` boolean,
   then starts the sequence.

The step routine (0xc031e390) takes the next two numbers, a frequency and a duration. Frequency 0 means
silence for that long; otherwise it programs the tone. Either way it arms an `IOTimerEventSource` with
`setTimeoutMS(duration)`, and steps again when that fires. At the end it stops the PWM, unless `repeat`
is true, in which case it rewinds. When a step's duration times its frequency is at most 1000 (one
cycle or less) it passes a flag for a single pulse; a boolean `true` in place of a frequency plays a
single pulse of the given length (from the code; not confirmed on hardware). A non-number entry logs
"malformed actions list" and stops.

The tone routine (0xc031e158) asks the timer for its clock, computes the period as clock divided by
frequency, rounded, splits it into high and low times from the duty value (0x80000000 is half), and
programs the timer through an `IOCommandGate`. So the output is a 50% square wave at any whole-number
frequency the timer clock can divide to. The clock rate itself was not determined statically.

### User space: CoreMedia's `cmsmBuzz`

`CoreMedia.framework` (extracted from the iPod1,1 `dyld_shared_cache_armv6`, decompiled with Ghidra
12.1.4) holds the only user-space code that talks to the buzzer:

```
cmsmBuzz(CFDictionaryRef d):   gBuzzService = IOServiceGetMatchingService(kIOMasterPortDefault,
                                                  IOServiceNameMatching("buzzer"))   (looked up once)
                               IORegistryEntrySetCFProperties(gBuzzService, d)
cmsmBuzzStop():                cmsmBuzz(CFNumber 0)
```

That matches the kernel side exactly: a dictionary plays, the number 0 stops. Nothing else names the
service: `grep -rla buzzer` over the whole iPod1,1 root filesystem finds only the shared cache, and the
shared cache has exactly one `\0buzzer\0` string, among CoreMedia's strings.

### The call path for keyboard clicks, lock sounds and alerts

1. A process plays a system sound by ID with AudioToolbox (`AudioServicesPlaySystemSound`); the
   keyboard click is ID 1104 and the lock sound 1100 in the table below.
2. The system sound server in `mediaserverd` handles it. `mediaserverd` names
   `FigMediaServerBuzzForSystemSoundID`, exported by MediaToolbox, next to the matching
   `FigMediaServerVibrateForSystemSoundID` (the iPhone's vibrator path).
3. That calls CoreMedia's `CMSessionMgrBuzzForSystemSound(ssid)`. It maps the sound ID to a pattern
   name through a built-in 80-entry table, for example: 1104 and 1103, 1105, 1306 (keyboard) to
   KeyPressed; 1100 and 1305 to ScreenLocked; 1101 to ScreenUnlocked; 1000 to MailReceived; 1001 to
   MailSent; 1005 to CalendarAlert; 1106 to ConnectedToPower; 1015 and 4096 to UserAlert. IDs above
   4096 count as ThirdPartySystemSound.
4. It does nothing if some audio session is already buzzing (an alarm, for instance).
5. It looks the name up in the patterns read from
   `System/Library/PrivateFrameworks/Celestial.framework/SystemSoundBuzzToneSequences.plist` and calls
   `cmsmBuzz` with that pattern's dictionary.

Whether a system sound buzzes at all is decided by the behaviour tables: N45's
`SystemSoundBehaviour.plist` gives every sound the behaviours `Beep` and `Buzz` regardless of the ringer
and vibrate settings, and CoreMedia reads the Sound Effects choice from `com.apple.springboard`
(`sound-effects-speaker`, `sound-effects-headphones`, with change notifications
`com.apple.springboard.sound-effects-*.changed`), only when the model is N45. Alarms and alerts played
as media (Clock, Calendar) carry a buzzer pattern too: `AVController` has `setBuzzerPattern:` and
MediaToolbox a `kFigPlayerProperty_Buzzer` property, which reach the same `cmsmBuzz` through
`CMSessionBuzz`.

### Apple's 14 sequences

`SystemSoundBuzzToneSequences.plist` has Alarm, Alarm2 to Alarm5, Alert, CalendarAlert, UserAlert,
MailReceived, MailSent, KeyPressed, ScreenLocked, ScreenUnlocked and ConnectedToPower, each a
`hertz_millisecs` array. Across them frequencies run from 175 to 7902 Hz and tone steps from 1 to 469 ms.
Some examples:

- KeyPressed: `0,40, 1880,1, 840,1, 1800,2`: 40 ms of silence, then three tones lasting 4 ms in all.
- ScreenLocked: `0,40, 6000,1, 0,20, 1200,1, 2800,1, 1200,1`.
- MailSent: `554,12, 0,2, 494,11, 0,25, 440,12, 0,32, 370,11`: a falling four-note figure.
- ConnectedToPower: `0,40, 223,50, 0,10, 250,50, 0,10, 265,50`.

So the "click" is a tone sequence too, and every system sequence begins with 40 or 90 ms of silence.

## What it can and cannot do

- Tones: any whole-number frequency, 50% square wave, durations in whole milliseconds, any number of
  steps, optional looping. Not limited to fixed clicks.
- No volume, timbre or envelope control: the only parameters are frequency and duration. Loudness
  will vary with frequency through the piezo's own response (how much is a hardware question).
- One sequence at a time, no mixing or queue: each new request stops the current one at once.
- Timing: steps are driven by a kernel timer in milliseconds; the request itself is one IOKit
  property call (one Mach message into the kernel). Through system sounds there are two more hops
  (the app to mediaserverd, then CoreMedia's checks) plus Apple's built-in 40 ms leading silence.
- No rate limit was found in the driver or in `cmsmBuzz`. The only throttle is CoreMedia skipping
  system-sound buzzes while a session is buzzing.

## What this means for VoiceOver earcons

- Two ways in. (a) Play system sound IDs that already have patterns (1104 KeyPressed and so on): this
  needs no new code paths and respects the user's Sound Effects setting, but offers only Apple's 14
  patterns and their leading silence. (b) Call the buzzer directly from `vot`, as `cmsmBuzz` does:
  `IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceNameMatching("buzzer"))`, then
  `IORegistryEntrySetCFProperties(service, @{ @"hertz_millisecs": @[...], @"repeat": @NO })`, and the
  number 0 to stop. That allows a distinct pattern per VoiceOver sound, with no added delay.
- VoiceOver 3.1.3 has 23 earcons (`VoiceOverTouch.app/Sounds`: Select, ScreenChange, ScrollPage,
  RotorLeft and RotorRight, WrapBoundary and the other Wrap sounds, ElementBorder, EmptySpace,
  BubbleAppear and BubbleDisappear, and so on). Each would need a short tone pattern; since a new
  pattern cuts off the old, they should be short (tens of milliseconds) so quick swipes stay clear.
- The buzzer is separate from the audio path, so earcons on it would not duck or interrupt speech in
  the headphones, and would still sound when the headphones are out, when speech is silent.
- Direct use bypasses the Sound Effects setting, so an implementation should honour
  `com.apple.springboard` `sound-effects-speaker` itself (or add its own VoiceOver setting).

## What only hardware can show

Whether a process running as `mobile` (as `vot` does) may set the buzzer's properties: the driver's
`setProperties` showed no privilege check, and iPhone OS 3.1.3 does not sandbox `vot`, but this has to
be tried. Also: how loud each frequency is and which range is pleasant; the real latency from the call
to sound; how short a step still sounds like a tone rather than a click; and what the single-pulse
`true` entry sounds like.

## How to reproduce

Tools and intermediate files were kept outside the repo (job folder `work/`), because the inputs are
Apple's: `img3.py` (img3 AES-CBC with the published iv/key, then LZSS), `dt.py` (device-tree dump),
`kxref.py`, `kthumb.py` and `kfn.py` (literal-pool cross-references and capstone Thumb disassembly of the
kext), `scripts/extract_dsc_dylib.py` for CoreMedia, MediaToolbox, Celestial and AudioToolbox from the
iPod1,1 cache, and `scripts/decompile.sh` (Ghidra headless) on CoreMedia.
