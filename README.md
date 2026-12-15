# VOT2G: VoiceOver for ARMv6 iOS devices

VOT2G brings VoiceOver, Apple's screen reader, to the iOS devices Apple never gave it to: the ones with an ARMv6 processor. Those are the original iPhone, the iPhone 3G, and the first and second generation iPod touch.

**Today VOT2G is tested and working on two of them: the original iPhone (the iPhone 2G, model iPhone1,1) and the first generation iPod touch (model iPod1,1) running iPhone OS 3.1.3.** The others have builds ready for testing on hardware.

Apple introduced VoiceOver on the iPhone 3GS in 2009 and never shipped it for the earlier devices. Their ARMv6 processors cannot run the 3GS's ARMv7 code. VOT2G rewrites VoiceOver's programs as ARMv6 code. It then adds Apple's own VoiceOver resources, in every language and with every voice, which it takes from your own copy of the 3GS firmware. The goal is simple: a blind person can pick up one of these devices and use it.

Installation goes through [Legacy iOS Kit](https://github.com/LukeZGD/Legacy-iOS-Kit), which restores and jailbreaks the phone. VOT2G adds its VoiceOver payload either to Legacy iOS Kit's custom IPSW or to a phone Legacy iOS Kit has already jailbroken.

## Please read this first: the disclaimer

VOT2G restores, jailbreaks and modifies devices that are more than fifteen years old. That can go wrong. If it does, you may end up holding one of a fine range of 115 to 135 gram paperweights, from the second generation iPod touch up to the original iPhone. If your phone's battery has swollen into a spicy pillow, please retire it rather than charging it all night next to the curtains.

VOT2G comes with no warranty of any kind (see the license). Its authors are not responsible for bricked devices, lost data, puffy batteries, small fires, or anything else that happens to your phone, your computer or your furniture. You use it at your own risk. Back up anything you care about before you start.

VOT2G is an independent project. It is not affiliated with, authorized by or endorsed by Apple Inc. Apple, iPhone, iPod, iPad, VoiceOver and iPhone OS are trademarks of Apple Inc. It is not affiliated with Legacy iOS Kit either; it builds on Legacy iOS Kit with thanks (see Credits).

## What you need

- **An original iPhone (iPhone1,1) or a first generation iPod touch (iPod1,1)** on iPhone OS 3.1.3, or one you are willing to restore to 3.1.3 (the other ARMv6 models are also built with `--device`, untested on hardware so far).
- **A Mac or a Linux computer** (x86_64 or arm64). On Windows, use a WSL Ubuntu and run everything inside it.
- **Building works on both.** On a Mac it uses Apple's command line tools. On Linux and WSL, the bootstrap first builds cctools-port, the open-source port of Apple's linker and tools, which takes a few minutes the first time (see "Build from source only" below).
- **About 6 GB of free disk space.**
- **An internet connection.** The bootstrap downloads Apple's firmware from Apple's own servers, plus Legacy iOS Kit, Ghidra and the other tools.

## Supported devices

**Supported and tested on hardware today:**

- **The original iPhone (iPhone1,1) on iPhone OS 3.1.3, build 7E18.**
- **The first generation iPod touch (iPod1,1) on iPhone OS 3.1.3, build 7E18** (`docs/ipod1g-313.md`), including the optional **Piezo Earcons** add-on (`--piezo-earcons yes`, `docs/piezo-earcons.md`), tested and working on hardware.

**Built, never installed on a device yet** (`--device`, see "Options"; the payload builds, and the restore and live install accept these devices, but nobody has tried one on hardware):

- **The iPhone 3G** (iPhone1,2) on 3.1.3. It takes the original iPhone's build.
- **The second generation iPod touch** (iPod2,1) on 3.1.3. It takes the first generation's build.

iOS 4.2.1 for the iPhone 3G and the second generation iPod touch is on the `421` branch.

**Planned, not working yet:** custom iPhone 3GS builds of 3.1.3.

Why 3.1.3? 3.1.3 is the last firmware the original iPhone can run, and Legacy iOS Kit's jailbreak for it covers 3.1 to 3.1.3. VOT2G's code and resources are matched to the 3GS's 3.1.3 VoiceOver, build 7E18. The `--vot2g` option deliberately does nothing on any other device or version, or on a device other than the one the payload was built for, and says so.

The easiest way in is the `main` branch's `setup.sh`: it asks which device you have, checks out the right branch (`vot2g-piezo` for the first generation iPod touch, `313` or `BSI-Legacy` for the other 3.1.3 devices) and runs this bootstrap for you with the right options, and offers to install the result.

This is the `vot2g-piezo` branch: it includes both Piezo Earcons for the first generation iPod touch (`--device iPod1,1 --piezo-earcons yes`) and optional Braille Screen Input (`--braille-screen-input yes`, see "Braille Screen Input" below) for iPhone OS 3.1.3. `setup.sh` builds from it automatically when targeting the first generation iPod touch (`iPod1,1`).

## Quick start

```sh
git clone https://github.com/PostAI96/vot2GPublic.git
cd vot2GPublic
./bootstrap.sh
```

That one command does everything up to the point where you connect the phone. It is safe to run again: each step is skipped when its result is already there. To see every step without changing anything, run `./bootstrap.sh --dry-run`. For all options, run `./bootstrap.sh --help`.

When it finishes, connect the iPhone and choose one of the two install routes below. Then turn VoiceOver on in Settings, General, Accessibility, VoiceOver, or set Triple-click Home to VoiceOver.

## What bootstrap.sh does

1. **Dependencies** (`scripts/vot2g/deps.sh`). It looks for your package manager: Homebrew on macOS, or apt, dnf, pacman or zypper on Linux. If it finds none, it installs Homebrew first. Then it installs git, curl, Python 3 with a private environment (`.venv-vot2g`, with capstone, lief and unicorn, which the emulation checks need; `--no-emu` leaves unicorn out), LLVM, a JDK 21 and Ghidra 12.1.4. A package you already have is left as it is unless it is too old for VOT2G, and what it installs is written down so that `./cleanup.sh` on the main branch can take it away again. On a Mac it needs Apple's command line tools, and starts their installer if they are missing. On Linux it also installs the compilers and libraries cctools-port needs, and builds cctools-port into `build/tools/` (`scripts/vot2g/build_cctools.sh`). Ghidra's release has its native decompiler only for x86_64 Linux and Windows, so on arm64 Linux, and on a Mac without Homebrew's ghidra, it builds that decompiler with Ghidra's own Gradle script (about a minute or three). `--skip-deps` leaves your system alone.
2. **Legacy iOS Kit.** It clones the latest Legacy iOS Kit into `Legacy-iOS-Kit/`, or updates an existing clone. Then it adds the VOT2G hooks to Legacy iOS Kit's `restore.sh` (`scripts/vot2g/patch_restore.py`). The hooks are a handful of tagged lines that load `scripts/vot2g/restore_hooks.sh`. The patch checks every place it touches, and stops with a clear message if Legacy iOS Kit has changed, rather than guessing.
3. **Firmware** (`scripts/vot2g/firmware.sh`). It downloads Apple's iPhone 3GS and original iPhone 3.1.3 IPSWs from Apple's servers and checks their SHA-1. Or you can give it your own copies with `--ipsw-3gs` and `--ipsw-2g`. It fetches the published root filesystem keys from Legacy iOS Kit's keys repository, decrypts the root filesystems with Legacy iOS Kit's `dmg` tool, and extracts the VoiceOver parts with its `hfsplus` tool. It needs no mounting and no administrator rights, and works the same on macOS and Linux.
4. **Binaries** (`scripts/vot2g/build_all.sh`). It builds every VOT2G binary from `src/`. First it makes the build inputs that come from your firmware: the original iPhone's link stubs, the 3GS class headers the parity checks compare against, and Ghidra's decompilation of the 3GS binaries. Then it builds everything, translates the 3GS speech daemon `voiced` to ARMv6, and runs the parity checks. Finally it records a build stamp. The payload step refuses any binary the stamp does not list.
5. **Decompilation.** This runs Ghidra over the 49 3GS binaries into `build/ghidra`. The build step already does this, so here it is usually reported as done.
6. **Optional parts.** It asks three questions: Touch Typing, Direct Touch Typing (see "Touch Typing and Direct Touch Typing" below) and Braille Screen Input (see "Braille Screen Input" below). It asks before step 3, because Touch Typing adds the iPad firmware to step 3 and all three change the build in step 4. SecureCharacter (see "SecureCharacter" below) is not asked about: only `--secure-character yes` adds it.
7. **Payload** (`scripts/vot2g/payload.py`). It writes `build/ipsw/vot2g.tar`.
8. **Hand-off.** It copies the tar into `Legacy-iOS-Kit/build/ipsw/vot2g.tar`, where `restore.sh --vot2g` looks for it, and tells you what to run next.

Every step writes a log to `build/bootstrap/`.

### Options

- `--device MODEL`: the device the payload is for: `iPhone1,1` (the original iPhone, the default), `iPhone1,2` (iPhone 3G), `iPod1,1` or `iPod2,1` (iPod touch 1st or 2nd generation). For a device other than the original iPhone it also downloads that device's own 3.1.3 IPSW (the iPod touch ones from the mirror Legacy iOS Kit uses, checked against Apple's SHA-1).
- `--ipsw-target FILE`: your own copy of that device's 3.1.3 IPSW (SHA-1 checked).
- `--lik-dir DIR`: use a Legacy iOS Kit checkout somewhere else (default `./Legacy-iOS-Kit`).
- `--no-update-lik`: do not update an existing Legacy iOS Kit checkout.
- `--ipsw-3gs FILE`, `--ipsw-2g FILE`: use your own IPSWs (`iPhone2,1_3.1.3_7E18_Restore.ipsw` and `iPhone1,1_3.1.3_7E18_Restore.ipsw`). Their SHA-1 is checked against Apple's.
- `--ipsw-dir DIR`: where downloaded IPSWs go (default `vot/ipsw`).
- `--force-firmware`: decrypt and extract again.
- `--english-only`: build a payload with English only.
- `--lproj LIST`, `--tts LIST`: choose exactly which localizations (for example `English,French`) and which voices (for example `en-US,fr-FR`) go in. English and the en-US voice are always included, because everything falls back to them.
- `--touch-typing yes|no`: answer the Touch Typing question in advance.
- `--direct-touch-typing yes|no`: answer the Direct Touch Typing question in advance (it needs no iPad firmware).
- `--secure-character yes|no`: add SecureCharacter, the iPad's sound for typing into password fields (default no; it needs the iPad firmware, like Touch Typing).
- `--piezo-earcons yes|no`: play every VoiceOver earcon on the first generation iPod touch's internal piezo buzzer as well as normal audio (default no; only with `--device iPod1,1`).
- `--braille-screen-input yes|no`: answer the Braille Screen Input question in advance (it needs no extra firmware).
- `--triple-click yes|no`: set Triple-click Home to toggle VoiceOver from the first boot (default no; see "Triple-click Home and VoiceOver at the first boot" below).
- `--voiceover-on yes|no`: have VoiceOver already running at the first boot after the restore or install (default no; same section).
- `--zoom yes|no`: add Zoom, which magnifies the screen: the 3GS's own ZoomTouch translated to ARMv6, and the Zoom row in Settings, General, Accessibility (default no; experimental, not yet tried on a phone; docs/zoom-313.md).
- `--voice-control yes|no`: add Voice Control: hold the Home button, then say "play songs", or on an iPhone "call" and a name (default no; experimental, not yet tried on a phone; docs/voicecontrol-313.md). Not for the first generation iPod touch, which has no microphone; the second generation needs a headset with a microphone. It also downloads Apple's iPod touch 3G 3.1.3 IPSW, and for an iPhone the iPhone 3GS 3.1.2 one.
- `--ipsw-ipad FILE`: for Touch Typing or SecureCharacter, use your own iPad IPSW (`iPad1,1_3.2_7B367_Restore.ipsw`, or `iPad1,1_3.2.2_7B500_Restore.ipsw`) instead of downloading it. Its SHA-1 is checked against Apple's.
- `--measure`: also measure the free space on the system partition with a real merge (`scripts/vot2g/measure_partition.sh`).
- `--decompile-jobs N`: how many Ghidra workers run at once (default 4).
- `--skip-decompile`: skip the separate decompilation step. The build still decompiles what it needs.
- `--testing-off`: build without any of the checks, which is much faster on a first build: no decompilation of the 49 3GS binaries, no parity or static checks, no Zoom or Voice Control checks and no emulation tests. Everything the build itself needs still runs, so the payload is the same as a full build's. The checks are what stop a broken build from going onto a device, so use it only when you accept that risk; `./setup.sh` never records such a build as verified.
- `--skip-deps`: install nothing, because you manage the tools yourself.
- `--yes`: take the default answer to every question.
- `--dry-run`: print what would run, and change nothing.

## Triple-click Home and VoiceOver at the first boot

Two build options let a phone talk from its first boot, so nobody has to find the Accessibility settings without speech. Both default to no, and with both no the payload is exactly what it was before.

- `--triple-click yes` sets Triple-click Home to toggle VoiceOver.
- `--voiceover-on yes` has VoiceOver already running at the first boot after the restore or the live install. It also marks VoiceOver's use as confirmed, because otherwise VoiceOver turns itself off again after 30 seconds.

Either one adds a small first-boot job to the payload: `System/Library/VOT2G/vot2g-firstboot` (built from `src/firstboot/vot2g_firstboot.c` by `scripts/vot2g/build_firstboot.sh`) and its launch daemon `System/Library/LaunchDaemons/com.vot2g.firstboot.plist`. A restore puts the payload on the system partition, while the settings live on the data partition, which is why a job is needed. At boot the job becomes the mobile user and switches on only what is not set yet, through the same libAccessibility calls Settings uses, in the order that turned VoiceOver on and kept it working on an iPhone 3G on iOS 4.2.1: accessibility on, VoiceOver on, its use confirmed, then Triple-click Home. A setting already on the phone is never changed. If VoiceOver's own launch daemon is not loaded yet, the job loads it. If VoiceOver was ever switched on or off on that phone, the job leaves VoiceOver alone. When it changed anything and SpringBoard is already running, it restarts SpringBoard once, so SpringBoard reads the new settings. It then writes a short record of what it did to `/var/mobile/Library/Preferences/com.vot2g.firstboot.done`, and from then on it exits at once. The live install runs the job straight away.

The same program applies the settings by hand, as root over SSH, for example after a restore:

```
/System/Library/VOT2G/vot2g-firstboot --now --triple-click --voiceover-on
```

Leave out the choice you do not want. `--now` ignores the record of an earlier run and prints what it did. It still never changes a setting that is already on the phone, unless you add `--force`. The program is on the phone only when the payload was built with one of the two options.

## Languages and voices

By default the payload carries every language VoiceOver had on the 3GS. All of it comes from your own firmware.

- **All languages:** a 48 MiB tar (1,874 files). The voices are 36.5 MiB of that, the localizations 1.4 MiB, and VOT2G's own binaries about 7 MiB.
- **English only (`--english-only`):** a 9 MiB tar.

**Interface localizations (30):** Arabic, Chinese (Simplified), Chinese (Traditional), Croatian, Czech, Danish, Dutch, English, Finnish, French, German, Greek, Hebrew, Indonesian, Italian, Japanese, Korean, Malay, Norwegian, Polish, Portuguese (Brazil), Portuguese (Portugal), Romanian, Russian, Slovak, Spanish, Swedish, Thai, Turkish and Ukrainian. Together they come to about 1.4 MiB.

**Voices (33), with their names and sizes:**

- Chinese (China, zh-CN): Ting-Ting, 1.3 MiB
- Chinese (Hong Kong, zh-HK): 1.2 MiB
- Chinese (Taiwan, zh-TW): 1.2 MiB
- Czech (cs-CZ): Zuzana, 0.6 MiB
- Danish (da-DK): Ida, 1.0 MiB
- Dutch (Belgium, nl-BE): Ellen, 1.0 MiB
- Dutch (Netherlands, nl-NL): Claire, 1.0 MiB
- English (Australia, en-AU): Karen, 1.2 MiB
- English (UK, en-GB): Serena, 1.1 MiB
- English (US, en-US): Samantha, 1.1 MiB
- Finnish (fi-FI): Mikko, 1.1 MiB
- French (Canada, fr-CA): Julie, 1.1 MiB
- French (France, fr-FR): Virginie, 0.9 MiB
- German (de-DE): Yannick, 1.3 MiB
- Greek (el-GR): Alexandros, 0.9 MiB
- Hindi (hi-IN): Lekha, 1.1 MiB
- Hungarian (hu-HU): Eszter, 0.8 MiB
- Indonesian (id-ID): Damayanti, 0.9 MiB
- Italian (it-IT): Silvia, 0.8 MiB
- Japanese (ja-JP): Kyoko, 2.8 MiB
- Korean (ko-KR): Narae, 1.0 MiB
- Norwegian (no-NO): Stine, 1.1 MiB
- Polish (pl-PL): Agata, 0.8 MiB
- Portuguese (Brazil, pt-BR): Raquel, 0.7 MiB
- Portuguese (Portugal, pt-PT): Joana, 0.7 MiB
- Romanian (ro-RO): Simona, 1.1 MiB
- Russian (ru-RU): Katerina, 2.3 MiB
- Slovak (sk-SK): Laura, 0.7 MiB
- Spanish (Mexico, es-MX): Paulina, 1.0 MiB
- Spanish (Spain, es-ES): Diego, 1.1 MiB
- Swedish (sv-SE): Oskar, 1.1 MiB
- Thai (th-TH): Narisa, 1.6 MiB
- Turkish (tr-TR): Aylin, 0.9 MiB

So far only the English (US) voice has been heard on a real original iPhone. Reports about the others are very welcome.

`scripts/vot2g/payload.py list` prints every firmware path the payload reads. `scripts/vot2g/payload.py report -v` prints the size of each part.

## Touch Typing and Direct Touch Typing (optional)

Touch Typing is the typing mode the iPad's iPhone OS 3.2 VoiceOver added: you slide a finger over the keyboard, VoiceOver says each key, and the key is typed when you lift the finger, with no double tap. VOT2G reimplements the iPad's behaviour in its own `vot` source. Direct Touch Typing is a second, separate option. Each is built only when you ask for it, and either, both or neither can be chosen. Both have been tried on an original iPhone (see "Tested on a phone" below).

- On a keyboard key, or in a text field with a cursor, the rotor gets a Typing mode item that lists Standard typing plus the modes that were built in. Flicking down on it goes Standard typing, Touch typing, Direct Touch Typing and back to Standard (flicking up goes the other way), skipping a mode that was not built in; it says the new mode and remembers it. Standard typing is the default. With neither mode built in there is no Typing mode item at all.
- **Touch typing** (the iPad's 3.2 mode, `VOT2G_TOUCH_TYPING=1`): lifting the finger types the key VoiceOver last said, when the finger lifts on it or within its margin: five sixths of the key's width, at most 33 points, the same margin VoiceOver already uses while you slide. This works on the phone and passcode keypads too. A key that is also a button, such as the Calculator's, is not typed on lift. Double tap and split tap still work as before.
- In Touch typing, keys that type no character stay double-tap keys: shift, delete (also the passcode keypad's), return and its variants (Go, Search, Join, Done, Next, Send and the rest), the more keys (123, ABC, #+=) and the international key. The space bar types a space on lift. The iPad does this in its 3.2 UIKit accessibility bundle, which marks those keys as buttons; VOT2G keeps the 3GS's bundle, so its `vot` recognises them by their spoken names (`VOTTouchTyping.h`).
- **Direct Touch Typing** (`VOT2G_DIRECT_TOUCH_TYPING=1`): as Touch typing, but every keyboard key is typed on lift, shift, delete, return and the more keys included. iPhone OS 3.2 did not have it: this is how later iOS versions type, and the name is theirs. It is a VOT2G addition that goes beyond what Apple shipped for these devices, not a port. Its name is spoken in English in every language, since no translation is known.

The bootstrap asks two questions, Touch Typing and Direct Touch Typing (`--touch-typing yes|no`, `--direct-touch-typing yes|no`).

For Touch Typing, the bootstrap also:

1. downloads Apple's iPad IPSW for iPhone OS 3.2 (iPad1,1, build 7B367, about 457 MiB) and checks its SHA-1, or uses yours (`--ipsw-ipad`; 3.2.2, build 7B500, works too, since its VoiceOver is the same);
2. extracts only its VoiceOver app, the same way as the other firmware;
3. builds `vot` with Touch Typing (`VOT2G_TOUCH_TYPING=1`) and checks it against the 3GS's `vot`, allowing only the additions listed in `scripts/m5/touchtyping_allow.txt`, each of which must exist in the iPad's own `vot`;
4. adds the three spoken strings (the rotor item and the names of the iPad's two modes) from your iPad firmware to the payload. The iPad has them in 9 languages: Dutch, English, French, German, Italian, Japanese, Spanish, Russian and Simplified Chinese. The other languages get the iPad's English.

Direct Touch Typing alone needs no iPad firmware: the build gets `VOT2G_DIRECT_TOUCH_TYPING=1`, the check uses the committed snapshot `scripts/m5/touchtyping_allow_resolved.txt` of the allowed additions, and the payload adds "Direct Touch Typing" in English, with VOT2G's own English words for the rotor item and Standard typing (the iPad's translations when its firmware is there).

No Apple code or text is in this repository: the iPad's strings come from your firmware when you build. Without either option, `vot` is built exactly as before. Both together add about 17 KiB to `vot` and 4 KiB of strings to the payload, so the system partition limit is not affected. Outside the bootstrap, `scripts/vot2g/components/touchtyping.sh run` adds them to an existing build.

### Tested on a phone

Tried by hand on an original iPhone running iPhone OS 3.1.3, with both options built in, on 29 and 30 November 2026:

- the Typing mode rotor item, moving between Standard typing, Touch typing and Direct Touch Typing;
- typing on lift on the portrait keyboard, the landscape keyboards and the keyboard of a password field.

Not tried on a phone yet: the keyboard's edges and corners, whether the chosen mode survives a respring, builds with only one of the two options, and an iPhone 3GS. See also "Known issues" below: password fields speak what you type, in every typing mode, unless SecureCharacter is built in (not yet tried on a phone).

## SecureCharacter (optional)

On the iPad's iPhone OS 3.2, VoiceOver plays a short sound instead of speaking each character you type into a secure (password) field. The 3GS's iPhone OS 3.1.3 VoiceOver, which VOT2G ports, speaks the characters. SecureCharacter (`VOT2G_SECURE_CHARACTER=1`) reimplements the iPad's behaviour in VOT2G's own source; without it, `vot` and the UIKit accessibility bundle are built exactly as before.

- When the keyboard types or deletes a character in a secure field, the UIKit accessibility bundle sends the iPad's secure text entry announcement, from the same two keyboard methods as the iPad's bundle, and `vot` plays `SecureCharacter.aiff` for it.
- `vot` does not speak the typed character in a secure field, in every typing mode. Shift, delete, return, the more keys and the international key are still spoken, as on the iPad, where they are buttons. VOT2G recognises them by their spoken names, as Touch Typing does. Exploring the keyboard with your finger still speaks each key.
- The sound plays whatever the typing feedback setting, as on the iPad.

The bootstrap adds it only with `--secure-character yes`. It then also:

1. downloads the iPad's iPhone OS 3.2 IPSW, or uses yours (`--ipsw-ipad`), as for Touch Typing, and extracts its VoiceOver app, plus two binaries that only the checks read: its UIKit accessibility bundle and its AXRuntime;
2. builds `vot` and the UIKit accessibility bundle with `VOT2G_SECURE_CHARACTER=1`. The checks allow only the additions listed in `scripts/m5/securecharacter_allow_vot.txt` and `scripts/m5/securecharacter_allow_uikit.txt`, each of which must exist in the iPad's own binaries. Without the iPad firmware they use the committed snapshots `*_resolved.txt`;
3. adds `SecureCharacter.aiff` from your iPad firmware to the payload. The payload refuses to build without it, or when only one of `vot` and the bundle has SecureCharacter.

No Apple code, text or sound is in this repository. `scripts/vot2g/components/securecharacter.sh run` adds it to an existing build, keeping the typing modes `vot` has. On its own it adds 16,816 bytes to `vot`, most of that because the code crosses a 16 KiB boundary; with Touch Typing it adds 32 bytes. It adds 176 bytes to the bundle and the 24 KiB sound to the payload, which still fits the system partition limit. `docs/securecharacter-plan.md` has the evidence from the iPad's binaries, and what is still inferred. **Not yet tried on a phone.**

## Piezo Earcons (iPod touch 1st generation, optional)

On the first generation iPod touch (`iPod1,1`), VoiceOver sounds can also be played through the device's internal piezo buzzer so earcons are audible even without headphones or an external speaker. Normal audio earcons still play as before, and without the add-on `vot` is built unchanged.

When built with `./bootstrap.sh --device iPod1,1 --piezo-earcons yes` (refused for any other device), `vot` is compiled with `VOT2G_PIEZO_EARCONS=1` and `scripts/vot2g/payload.py` packs `VoiceOverBuzzToneSequences.plist` into `VoiceOverTouch.app`. **Tested and working on a first generation iPod touch on iPhone OS 3.1.3.** See `docs/piezo-earcons.md` for details.

## Braille Screen Input (optional)

Braille Screen Input lets you type braille on the touch screen, one finger per dot, as iOS 8's VoiceOver added. None of the devices VOT2G is for ever had it. VOT2G's is written from scratch: the braille part is its own small library in `bsi/`, and `vot` uses it when it is built with `VOT2G_BRAILLE_SCREEN_INPUT=1` (the bootstrap's third question, `--braille-screen-input yes|no`). It needs no extra firmware. Without it, `vot` is built exactly as before.

**It runs on one phone so far, the original iPhone, where calibration and typing through the keyboard work well.** The pinch below has not been tried on a phone yet; it is checked only on a computer.

- In a text field, or on a keyboard key, the rotor gets a Braille Screen Input item. Turning the rotor onto it turns Braille Screen Input on. While it is on, your touches type braille instead of moving VoiceOver.
- To get out, pinch: two fingers moving towards each other or apart. You hear "Braille Screen Input off", and the rotor stays on the Braille Screen Input item, so flicking up or down turns it on again. Or turn the rotor: it moves to the next item and Braille Screen Input goes off, as on iOS. The Home and lock buttons also turn it off. Braille chords never count as a pinch: both fingers must travel further than any chord's fingers, and VoiceOver's own pinch must agree.
- Hold the phone with the screen facing away from you. To calibrate, tap your right three fingers (dots 4, 5 and 6), then your left three (dots 1, 2 and 3), quickly one after the other. The calibration is kept for next time. The original iPhone reports at most five fingers at once, so the full cell is typed as dots 1-2-3 then 4-5-6 within the same short time.
- A chord is the fingers that land within about 150 milliseconds; it is typed when they lift. The swipes follow Apple's guide: swipe right for a space, left to delete; with two fingers, right for a new line and left to delete a word; with three fingers, up for return (on a field's Go, Search or Done key, that key's action).
- Text goes in through the keyboard, so a new line can only press the keyboard's return key. Where that key is Go, Search, Send or the like, a new line types nothing (you hear the boundary sound), and in a one-line field whose key just says return, a new line does what return does there.
- Uncontracted English braille (UEB grade 1): letters, capitals, numbers and common punctuation. Each thing you type is spoken: the character, "space", what was deleted, "capital", "number", or the dots of a cell with no meaning.
- In a password field nothing you type or delete is spoken, as on the iPad's iPhone OS 3.2: no characters, spaces, "capital", "number" or dots. "New line", "return" and calibration are still spoken. With SecureCharacter built in (the iPad's password-field sound, a separate option), its sound plays once for each character typed or deleted.
- The text goes in by tapping the on-screen keyboard's keys, as VoiceOver's own double tap does, so the keyboard clicks stay on. That is the method for good: it needs no change to UIKit. Contracted braille is planned next.

## Install route 1: a custom IPSW (erases the phone)

This is the cleanest way. Legacy iOS Kit builds its usual jailbroken custom IPSW with VOT2G inside, and restores it.

1. Put the iPhone in DFU or recovery mode as Legacy iOS Kit asks, and connect it.
2. Run `scripts/vot2g/run_restore.sh`. It checks that the VOT2G hooks are still in place, and puts them back if Legacy iOS Kit has updated itself. Then it starts Legacy iOS Kit's `restore.sh --vot2g`.
3. In Legacy iOS Kit, choose Restore/Downgrade, then iOS 3.1.3, and answer Y to the jailbreak option. The target IPSW is always Apple's stock IPSW (for example `iPhone1,1_3.1.3_7E18_Restore.ipsw`), never a `..._Custom...` one: Legacy iOS Kit finds the VOT2G custom IPSW by its name. VOT2G stops a restore that is given a custom IPSW as the target, or that was started without `--vot2g` while a VOT2G payload for the device is waiting, before anything is built or erased.
4. Legacy iOS Kit builds a custom IPSW named `...CustomJ...-VOT2G-<hash>.ipsw` and restores it. The hash comes from the payload, so a rebuilt payload always gets a fresh IPSW.

**The system partition keeps Legacy iOS Kit's normal size.** Legacy iOS Kit sizes it the way it always does: 420 MiB, plus each jailbreak tar rounded up to whole MiB, plus its usual expansion (500 MiB today). The VOT2G tar simply counts as one more tar. That leaves the room Legacy iOS Kit keeps for Cydia, Melder, OpenSSH and hacktivation. With every language the partition comes to about 1,000 MiB, and about 507 MiB of it stays free, measured with `scripts/vot2g/measure_partition.sh`.

**There is one hard limit.** The stock original iPhone root filesystem is completely full, and its free-space map covers only 512 MiB. Legacy iOS Kit's IPSW tool first grows it, in one step, to 420 MiB plus all the tars, and that step fails above 512 MiB. The iPhone 3G's 3.1.3 image has the same limit: on 14 December 2026 a restore with every language and every option stopped there, at 420 MiB plus 98 MiB of tars, 518 MiB. The full multilingual payload reaches between 501 and 512 MiB on the original iPhone, depending on which tars your Legacy iOS Kit version adds, and more with the options. `restore.sh --vot2g` checks this before it builds, and tells you what to do if it would not fit: use fewer voices with `--tts`, or `--english-only`. `./setup.sh` on the `main` branch avoids the limit: whenever more than English is chosen, the custom IPSW gets the English payload, with every binary, job and option, and setup adds the other languages over SSH once the phone has started (`scripts/vot2g/payload.py split`). Setup also works out the first grow with `scripts/vot2g/first_grow.sh` before Legacy iOS Kit puts the phone into recovery or DFU mode, and stops there if even the English payload would not fit.

## Install route 2: a live install on a jailbroken phone

Use this if the phone is already restored to 3.1.3 and jailbroken with Legacy iOS Kit, with OpenSSH installed.

1. Connect the phone by USB and unlock it. You do not need to start `iproxy` yourself: when nothing answers on port 2222, the script starts `iproxy 2222 22` (Legacy iOS Kit's, from its `bin` folder, or libimobiledevice's) and stops it when it is done. An `iproxy` you started yourself in another terminal is used as it is.
2. Run `scripts/vot2g/live_install.sh --respring`.

The script first logs in over SSH (a failed login is reported as an SSH problem, with what to check), then checks that the phone is an original iPhone on 3.1.3 and that the system partition has room. It backs up everything it would replace, to the phone and to `backups/phone/` on your computer. Then it unpacks the payload over SSH, loads the speech and VoiceOver services, and restarts SpringBoard so the Accessibility settings appear. Run `scripts/vot2g/live_install.sh --dry-run` first to see every command it will send. `--stash` (experimental) is for a phone whose system partition is too full and that should not be restored: it puts the payload's new folders (on 3.1.3 VoiceServices.framework, AccessibilityBundles, VoiceOverTouch.app and the like) on the data partition, linked from /, keeps the margin on / at 256 KB instead of 20 MiB, and keeps an undo script on the phone that works over SSH alone (`sh /var/root/vot2g-undo.sh`, then `killall SpringBoard`). It installed VOT2G on a second generation iPod touch on 4.2.1 on 12 December 2026 (VoiceOver working, also after a reboot) but has not been tried on 3.1.3 yet. `--check-space` only checks the room and changes nothing; the `main` branch's `setup.sh` uses it to offer `--stash` when / is too full. Before installing, the script checks that the phone has every command it runs there, and none of them is `wc`. docs/live-install-stash.md explains it.

The live installer is newer than the IPSW route and has not yet been run on a phone on 3.1.3, so prefer the IPSW route for now.

## Your own firmware: this repository contains no Apple files

Nothing from Apple is in this repository: no firmware, no voices, no Apple binaries, and nothing derived from them. Everything that comes from Apple is made on your computer from the IPSWs you download from Apple's servers (or supply yourself). That covers the extracted VoiceOver resources and voices, the link stubs, the class headers, the decompiled code that the build and its checks use, and the translated `voiced`. All of it goes into `vot/`, `tmp_rootfs/`, `analysis/`, `sdk/tbd/`, `stage/rootfs/` and `build/`, which are all ignored by git. Please keep it that way: do not commit or redistribute those folders.

The firmware decryption keys are the ones published on The iPhone Wiki. VOT2G does not ship them; it fetches them from Legacy iOS Kit's keys repository, the same way Legacy iOS Kit does.

## Build from source only

VOT2G hands out no prebuilt binaries. Everything that runs on the phone is built on your own computer from the source in this repository and from your own firmware. The payload step enforces this: it packs only binaries listed in the stamp of a build that just ran here.

Building needs:

- clang that can target ARMv6 iPhone OS;
- a linker that still links ARMv6;
- otool, lipo and nm that read Mach-O files, and plutil, for the parity checks.

On a Mac, Apple's command line tools provide all of these (`xcode-select --install`). Xcode 27's own linker no longer links ARMv6, but the `ld-classic` in the command line tools still does, and the build finds it.

On Linux and WSL, x86_64 or arm64, your distribution's clang compiles. `scripts/vot2g/build_cctools.sh` builds the rest from pinned sources, with no administrator rights, into `build/tools/cctools`: cctools-port (Apple's cctools and ld64 957.1, which still links ARMv6), with Apple's libtapi and libdispatch. `scripts/vot2g/plutil.py` stands in for plutil. `scripts/vot2g/deps.sh` installs what that build needs and runs it, with apt, dnf, pacman or zypper. Tested so far: Ubuntu 24.04 on arm64, and on x86_64 under emulation.

## Checks you can run without a phone

- `scripts/vot2g/test_restore_hooks.sh [path to restore.sh]` runs Legacy iOS Kit's real `restore.sh` functions with a stand-in for the IPSW tool. It checks that Legacy iOS Kit's own sizing is kept, that the payload is included and counted, the 512 MiB limit, the two-stage restore's larger `-S`, and that nothing changes without `--vot2g`. Without an argument, it tests the Legacy iOS Kit checkout the bootstrap made.
- `scripts/vot2g/test_two_stage.sh` tests the two-stage restore's build side: that `payload.py split` puts exactly the other languages' strings, voices and recognition data in the languages part, that the English part is byte for byte the `--english-only` payload, and that the two together are the payload; and `first_grow.sh`'s count of Legacy iOS Kit's tars and the limit. With the 3GS firmware extracted it also splits the real payload.
- `scripts/vot2g/measure_partition.sh --lik Legacy-iOS-Kit` repeats the IPSW build's grow-and-merge on the real root filesystem, and reports the free space.
- `scripts/m5/test_touchtyping.sh` tests Touch Typing's decisions on your computer: the key margin, typing on lift, the control keys that stay double-tap keys, Direct Touch Typing, and the rotor. `scripts/m5/test_typing_mode_builds.sh` builds and checks `vot` with each combination of the two options, each with and without Braille Screen Input.
- `scripts/m5/test_securecharacter.sh` tests SecureCharacter's decisions on your computer, and checks a built `vot`'s handling of the announcement against the iPad's. `scripts/m5/test_securecharacter_builds.sh` builds and checks `vot` and the UIKit accessibility bundle with and without it, also together with the typing modes, and checks what the payload does with and without the iPad firmware.
- `bsi/scripts/test_host.sh` tests the Braille Screen Input library with made-up touches: calibration, chords, swipes, the five-finger limit and the braille table. `scripts/m5/test_bsi_adapter.sh` tests what `vot` does with it: the rotor item, what is spoken, the saved calibration, the swipes, and how a character, a new line and a return are typed with the keyboard's keys.
- `scripts/vot2g/test_live_install_stash.sh` tests the live install without a phone (ssh and scp stubbed onto a folder standing in for it): that without `--stash` the output and every command sent are unchanged, the commands it checks for on the phone, `--check-space`, and `--stash` with its plan, install, second install and undo, on phones shaped like a second generation iPod touch on 4.2.1 and an original iPhone on 3.1.3.
- `scripts/vot2g/test_live_install_ssh.sh` tests how the live install reaches the phone, without a phone or a real `iproxy`: that it starts `iproxy` when nothing answers SSH on the port and stops it afterwards, uses one already running and leaves it running, finds Legacy iOS Kit's, reports a failed SSH login as such and never as the wrong model, quotes `uname -a` for the wrong model, and gives ssh the host-key options.
- `./bootstrap.sh --dry-run` and `scripts/vot2g/live_install.sh --dry-run` print what they would do.

## Troubleshooting

- **"cannot build VOT2G here".** No linker that still links ARMv6 was found. On a Mac, run `xcode-select --install` and try again. On Linux or WSL, run `scripts/vot2g/build_cctools.sh` (deps.sh normally runs it), and if it fails, read `build/bootstrap/cctools-*.log`.
- **The patch says Legacy iOS Kit's restore.sh has changed.** Legacy iOS Kit moved on and the hooks no longer fit. Run the bootstrap with `--no-update-lik` to keep the checkout you have, and report the message.
- **Legacy iOS Kit updated itself and `--vot2g` seems to do nothing.** Legacy iOS Kit updates itself with `git reset --hard`, which removes the hooks. Always start restores with `scripts/vot2g/run_restore.sh`, which puts them back first.
- **The size check refuses the payload.** The payload plus Legacy iOS Kit's tars would pass the 512 MiB first-grow limit. Restore with `./setup.sh`, which puts the English payload into the IPSW and adds the other languages afterwards, or rebuild with fewer voices (`--tts en-US,fr-FR`, for example) or `--english-only`.
- **A download stopped part-way.** Run the bootstrap again; downloads resume. If an IPSW's SHA-1 does not match, delete it and run again.
- **"could not get the root filesystem key".** Legacy iOS Kit's keys repository could not be reached. Check your connection and run again.
- **Ghidra or Java errors in the build.** The build needs Ghidra 12.1.4 and a JDK 21, which `scripts/vot2g/deps.sh` installs. If you manage them yourself, set `GHIDRA_HEADLESS` to Ghidra's `support/analyzeHeadless` and `JAVA_HOME` to the JDK. If it says Ghidra has no native decompiler for your computer, run `scripts/vot2g/deps.sh` again, or run `./gradlew buildNatives` in Ghidra's `support/gradle` folder. If it says the decompilation is incomplete, the full Ghidra output of each failed binary is in `tmp_rootfs/ghidra_failed/`.
- **"no Python with capstone and lief".** Translating `voiced` needs them. Run `scripts/vot2g/deps.sh`, or set `VOT2G_PYTHON` to a Python that has both.
- **The phone is stuck or will not boot.** Put it in DFU mode and restore it with Legacy iOS Kit; it handles the original iPhone well. See Legacy iOS Kit's [Troubleshooting](https://github.com/LukeZGD/Legacy-iOS-Kit/wiki/Troubleshooting) page.
- **The full logs.** Every step writes to `build/bootstrap/`.

## Known issues

- **Password fields speak what you type: fixed when built with `VOT2G_SECURE_CHARACTER=1`, not yet tried on a phone.** Without SecureCharacter, VoiceOver speaks every character you type into a secure (password) field, in every typing mode, where later versions of VoiceOver play a short secure-character sound instead. VoiceOver itself correctly says that the field is secure. The 3GS's iPhone OS 3.1.3 VoiceOver, which VOT2G ports, has no such sound: it first appears in the iPad's iPhone OS 3.2. With SecureCharacter (see above), the field plays the iPad's sound instead. That build has passed every check on a computer but has not been tried on a phone yet.

## Deliberate differences from the 3GS port

The accessibility bundles are exact ports of the 3GS's, and the checks in `scripts/m5/` hold them to that. Where VOT2G changes the 3GS's behaviour on purpose, the check lists the change with its reason instead of failing:

- **SecureCharacter (optional; UIKit.axbundle and `vot`).** Only in a build with `VOT2G_SECURE_CHARACTER=1`. The checks then allow exactly the iPad's 3.2 additions (see "SecureCharacter" above). The bundle's two new keyboard methods are compared with the iPad's. One difference is listed: they leave the iPad's extra value-changed notification to the 3GS's text views, which already send it.
- **Spotlight respring (UIKit.axbundle).** On an original iPhone, SpringBoard crashed when VoiceOver read the Spotlight results: the 3GS bundle asks the table for a section header as it is, and SpringBoard's search table raises when that section is out of date. `-[UITableViewSectionElement accessibilityChildren]` now checks the section against the table's `numberOfSections` and catches an exception from the table, which then gives that header no children. `scripts/m5/check_uikit_ax.sh` reports it as a known difference.
- **Rotor Characters and Words reach a row's value (`vot`).** In Settings, VoiceOver speaks a row's title and its value (General > About's "Model", Wi-Fi's network, and so on), but on the 3GS reading by character or by word walks only the title: `vot` gives the rotor an element's label alone unless it is a text field. VOT2G gives it the label, a space, then the value, the same texts VoiceOver speaks; headers, text fields and value-only elements are unchanged. `scripts/m5/test_scrubbertext.sh` checks the decision.

## Roadmap

Everything in this section is planned. None of it works yet.

### More ARMv6 devices

The original iPhone and the first generation iPod touch are tested on hardware on iPhone OS 3.1.3. Next on the list for hardware testing are the remaining ARMv6 devices: the iPhone 3G and the second generation iPod touch. They share the original iPhone's processor family, so VOT2G's ARMv6 code is the starting point. Each still needs hardware testing and version-specific work:

- its own firmware and accessibility bundles;
- hardware differences, such as the iPod touch having no phone;
- the iPhone 3G and the second generation iPod touch can also run newer firmware than 3.1.3, up to 4.2.1. There, the iPhone 3GS's own 4.2.1 VoiceOver, which added Braille display support, would be the source instead.

When each one works, it will be listed under Supported devices.

### Custom iPhone 3GS builds

Custom iPhone 3GS builds of 3.1.3 are planned.

### SecureCharacter on a phone, and one question for the 3.2 improvements

SecureCharacter is built and checked (see "SecureCharacter" above), but it has not been tried on a phone. Still to try:

- typing and deleting in password fields in each typing mode;
- shift, delete and return in those fields;
- the lock screen and Settings passcode keypads;
- a web page's password field.

Later, the bootstrap is planned to ask one question for the iPhone OS 3.2 improvements, which turns on Touch Typing and SecureCharacter together. Direct Touch Typing stays a question of its own.

### Touch Typing on more hardware

Touch Typing works on an original iPhone (see "Tested on a phone"). Still to try: the keyboard's edges and corners, the chosen mode surviving a respring, and builds with only one of the two options. The same build is meant to work on an iPhone 3GS too, once there is a 3GS install route.

### Also planned

- testing the Linux build on WSL and on more distributions (so far Ubuntu 24.04 on arm64, and on x86_64 under emulation);
- testing every voice on real hardware;
- a live installer that has been tried on a phone on 3.1.3, with and without `--stash`.

## History: from Slide Rule to ARMv6

Apple first introduced VoiceOver in Mac OS X 10.4 Tiger in April 2005, making a full screen reader a built-in part of a mainstream operating system rather than an expensive add-on. When the original iPhone and first generation iPod touch arrived in 2007, however, their flat, buttonless multi-touch glass screens looked like a step backward for blind users who relied on physical keys and tactile landmarks.

Before Apple released an iPhone SDK, researchers Shaun K. Kane, Jeffrey P. Bigham and Jacob O. Wobbrock at the University of Washington built **Slide Rule**, a prototype screen reader running on the original iPhone and published at ACM ASSETS in October 2008. Slide Rule proved that a smooth touchscreen could be used eyes-free through touch exploration (sliding a finger across the glass to hear what is under it), flicking through lists, and separate activation gestures such as split-tapping with a second finger. Those multi-touch ideas laid the foundation for modern mobile screen readers, including Apple's VoiceOver on iOS and Android's TalkBack.

Apple brought VoiceOver to mobile devices in June 2009 with iPhone OS 3.0 on the iPhone 3GS, followed by the third generation iPod touch (32 GB and 64 GB) in September 2009 and the iPad in April 2010 (which added Touch Typing and the secure character sound in iPhone OS 3.2). All of those devices used Apple's newer ARMv7 processors. Apple never shipped VoiceOver for the earlier ARMv6 lineup: the original iPhone (2G), the iPhone 3G, and the first and second generation iPod touch. That left the very original iPhone hardware on which Slide Rule first proved touchscreen accessibility unable to run Apple's own mobile screen reader.

More than fifteen years later, VOT2G closes that circle. By rebuilding VoiceOver's ARMv7 daemons, frameworks and accessibility bundles for ARMv6, translating Apple's speech daemon `voiced`, adding hardware adaptations such as Piezo Earcons for the speakerless first generation iPod touch, and backporting later features like Touch Typing, Direct Touch Typing and Braille Screen Input, VOT2G brings VoiceOver to the generation of iPhones and iPod touches Apple never built it for.

## Authors

VOT2G is by **Stephen**.

It was built with two AI coding tools, **Google Antigravity** and **Anthropic's Claude Code**. In Stephen's words, without them he would never have been able to do this.

## Credits

- **[Legacy iOS Kit](https://github.com/LukeZGD/Legacy-iOS-Kit) by LukeZGD and its contributors.** VOT2G relies on it to restore and jailbreak the phone, to build the custom IPSW, and for its firmware tools (`dmg`, `hfsplus`, `ipsw`, `ldid`) and keys repository. Legacy iOS Kit itself credits a long list of tools and people in its README; VOT2G owes all of them too. VOT2G does not include Legacy iOS Kit: the bootstrap downloads it from LukeZGD's repository, and patches its `restore.sh` on your computer.
- **[Ghidra](https://github.com/NationalSecurityAgency/ghidra)** (NSA, Apache 2.0) for decompilation; **[Capstone](https://www.capstone-engine.org/)** (BSD) and **[LIEF](https://lief.re/)** (Apache 2.0) for the `voiced` translation; and **LLVM**. The bootstrap downloads all of these; none of them is included.
- **The iPhone Wiki community**, for the firmware keys.

## License

VOT2G is free software: you can redistribute it and/or modify it under the terms of the **GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version** (GPL-3.0-or-later; see `LICENSE`). That fits with Legacy iOS Kit's GPL-3.0, whose `restore.sh` VOT2G's hooks become part of when they are patched in. The license covers VOT2G's own source, scripts and documentation in this repository. It does not cover Apple's firmware or anything made from it on your computer, which remain Apple's and are for your own use only. The tools the bootstrap downloads (Legacy iOS Kit, Ghidra, LLVM, Capstone, LIEF and others) keep their own licenses.

As the license says, VOT2G comes with ABSOLUTELY NO WARRANTY.
