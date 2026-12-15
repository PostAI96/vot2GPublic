# VOT2G

VOT2G brings Apple's VoiceOver screen reader to the four ARMv6 devices that never had it: the iPhone 2G,
the iPhone 3G, and the iPod touch 1st and 2nd generation. It builds VoiceOver from source and from
Apple's own firmware on your computer; nothing of Apple's is in this repository.

## Getting started

On a Mac or on Linux (Windows through WSL), in a terminal:

```
git clone https://github.com/PostAI96/vot2GPublic.git vot2g
cd vot2g
./setup.sh
```

Setup asks plain numbered or yes or no questions, one sentence each, and reads every answer back, so
it works well with VoiceOver or another screen reader. If your device is connected over USB, it reads
the model and iOS version and asks whether to build for it; otherwise it asks which device, and for the
iPhone 3G and iPod touch 2nd generation whether you want iOS 3.1.3 or 4.2.1. Then it offers the
optional additions, each of which defaults to no, so pressing Return throughout builds VoiceOver as it
was: for iPhone OS 3.1.3, the iPhone OS 3.2 enhancements (Touch Typing and the secure character sound,
which downloads the iPad's iPhone OS 3.2 firmware to build them), Direct Touch Typing, Piezo Earcons (for
the first generation iPod touch), Braille Screen Input, and Zoom; and, for 3.1.3 and 4.2.1 alike, Voice
Control (not for the first generation iPod touch, which has no microphone; the second generation needs a
headset with a microphone; Zoom and Voice Control are experimental and not yet tried on a device),
Triple-click Home set to turn VoiceOver on and off, and VoiceOver already on at the first boot, so the
device talks without anyone finding the Accessibility settings first. It reads everything back once, downloads
Apple's firmware, builds, and offers to
install: on top of a jailbroken device (keeping your apps and data), after jailbreaking it with Legacy
iOS Kit, or by a clean restore, which erases the device and is never done without you typing yes.
Setup checks whether the device answers over SSH on every model and iOS version, so a device jailbroken
long ago, the iPhone 3G on 4.2.1 included, gets the install on top. Setup also offers the experimental
stash install (`--stash`) whenever it fits, which keeps most of VOT2G on the data partition, linked from
the system partition, and leaves an undo script on the device: if the ordinary install fits, the stash
question's default is no; if the system partition is too full for the ordinary install, the stash install
is offered in its place, with yes as its default. It worked on a second generation iPod touch on 4.2.1
and has not been tried on other devices yet.
After a restore, if you chose Triple-click Home or VoiceOver on at the first boot, setup waits for the
device to start and makes sure of them over SSH. With `--install ipsw` (also offered in the install
question) setup only builds the custom IPSW with VOT2G in it, with no device connected, so you can
restore several devices of the same model and iOS version from it later.
On iOS 3.1.3, a restore with more languages than English has two stages, because the custom IPSW's root
filesystem can only grow so far in one step (an iPhone 3G restore with every language and every option
stopped there on 14 December 2026): the IPSW gets the English payload, with every program, job and option
you chose, and once the restored device has started, setup adds the other languages over SSH. If that
does not work, the device works in English, and setup prints the one command that adds the languages
later (`./setup.sh --device <model> --os <version> --add-languages <file>`). Before Legacy iOS Kit puts
the device into recovery or DFU mode, setup also works out whether what goes into the IPSW fits, and
stops if it does not. The device's root password for SSH is asked once and kept in memory for the rest
of the run, never on disk; if the device refuses it, setup asks again, three tries in all.

iTunes and Finder don't offer Configure Universal Access, the button for the accessibility options, on
these four devices, so turn VoiceOver and Triple-click Home on with setup's questions, or on the device in
Settings, General, Accessibility. On iOS 4.2.1, the custom IPSW used for a clean restore also changes
lockdownd so the iPhone 3G and iPod touch 2nd generation report their accessibility support and languages
again, which may bring the button back; that has not been tested yet.

Every question also has an option, so setup can run unattended, such as `--zoom yes|no` and
`--voice-control yes|no` (both default no); `./setup.sh --help` lists them, and `--dry-run` shows every
step without doing it. docs/setup.md describes the whole flow.

Building for iOS 4.2.1 needs a Mac for now: one firmware step copies the device's system volume with
macOS's own disk tools.

## Tested devices

- **Original iPhone (`iPhone1,1`) on iPhone OS 3.1.3:** tested and working on hardware, including VoiceOver speech, earcons, Touch Typing, and Direct Touch Typing.
- **First generation iPod touch (`iPod1,1`) on iPhone OS 3.1.3:** tested and working on hardware, including the optional **Piezo Earcons** add-on on the `vot2g-piezo` branch (`./bootstrap.sh --device iPod1,1 --piezo-earcons yes`), which plays VoiceOver earcons through the internal piezo buzzer.
- **Second generation iPod touch (`iPod2,1`) on iOS 4.2.1:** installed on top with the experimental stash install (`live_install.sh --stash`, run by hand on 12 December 2026): VoiceOver works, also after a reboot.
- **iPhone 3G (`iPhone1,2`) on iOS 4.2.1:** a clean restore from setup's custom IPSW, on 12 December 2026: VoiceOver works and the Accessibility settings are there. The Language Rotor lists the languages and switches between them as on Apple's own builds, once the first-boot job's language step had run (by hand on that phone). The lockdownd change added later that day has not been tried on hardware yet.
- **Built, not yet tested on hardware:** iPhone 3G (`iPhone1,2`) on 3.1.3, and the second generation iPod touch (`iPod2,1`) on 3.1.3.

## The branches

- `main`: these setup scripts, and nothing else.
- `313`: VOT2G for iPhone OS 3.1.3, with the optional iPhone OS 3.2 enhancements and Direct Touch Typing.
- `421`: VOT2G for iOS 4.2.1 on the iPhone 3G and iPod touch 2nd generation.
- `BSI-Legacy`: the `313` branch plus Braille Screen Input. Setup uses it when you answer yes to
  Braille Screen Input.
- `vot2g-piezo`: the `313` branch plus optional Piezo Earcons (`--piezo-earcons yes`, tested and
  working on hardware) and Braille Screen Input (`--braille-screen-input yes`) for the first generation
  iPod touch. Setup uses it automatically when building for the first generation iPod touch (`iPod1,1`).

Setup checks the branch it needs out into its own folder inside this clone (`worktrees/313`,
`worktrees/421`, `worktrees/BSI-Legacy` or `worktrees/vot2g-piezo`), so you never switch branches yourself, and keeps the
downloaded firmware once for all of them in `firmware/`. To set up a second device, run `./setup.sh`
again from the same folder: each branch keeps its own build, and the firmware is not downloaded twice.
To install a device later, run `./setup.sh` again for that device. When that branch's build already
passed every check for the same device and answers, at the same commit and with the payload unchanged,
setup reuses it and goes straight to the install (each branch keeps its verified builds in its own
worktree, on this computer only; `--rebuild` runs everything again). After a `git pull` on `421` it
builds again with the static checks only, and runs the emulator test as well only if a translated
binary changed; otherwise it runs the branch's build again. Sharing a verified build's hashes with the
project, to compare builds, is optional: setup offers it (default no), and `python3
setup/upload_records.py` shows exactly what it would send, without your paths or names, and asks
before opening a pull request; `--compare` checks your builds against the shared ones.

`./setup.sh --testing-off` builds without any of the checks, which is much faster on a first build and
makes the same payload, but the checks are what stop a broken build from going onto a device; setup says
so, and never records such a build as verified (docs/setup.md, "Building without the checks").

To take it all away again, run `./cleanup.sh`. It removes the worktrees, the Legacy iOS Kit clone, the
downloaded firmware and the tools the builds installed in the clone, then asks about each system package
setup installed, one at a time. It knows which those are because the first run saved the list of packages
that were already there, and it never removes a package that was there before. `--dry-run` shows what it
would do, `--yes` takes the defaults, and `--all` also deletes the clone (docs/setup.md, "What setup
installs, and taking it all away again").

## History: from Slide Rule to ARMv6

Apple first introduced VoiceOver in Mac OS X 10.4 Tiger in April 2005, making a full screen reader a built-in part of a mainstream operating system rather than an expensive add-on. When the original iPhone and first generation iPod touch arrived in 2007, however, their flat, buttonless multi-touch glass screens looked like a step backward for blind users who relied on physical keys and tactile landmarks.

Before Apple released an iPhone SDK, researchers Shaun K. Kane, Jeffrey P. Bigham and Jacob O. Wobbrock at the University of Washington built **Slide Rule**, a prototype screen reader running on the original iPhone and published at ACM ASSETS in October 2008. Slide Rule proved that a smooth touchscreen could be used eyes-free through touch exploration (sliding a finger across the glass to hear what is under it), flicking through lists, and separate activation gestures such as split-tapping with a second finger. Those multi-touch ideas laid the foundation for modern mobile screen readers, including Apple's VoiceOver on iOS and Android's TalkBack.

Apple brought VoiceOver to mobile devices in June 2009 with iPhone OS 3.0 on the iPhone 3GS, followed by the third generation iPod touch (32 GB and 64 GB) in September 2009 and the iPad in April 2010 (which added Touch Typing and the secure character sound in iPhone OS 3.2). All of those devices used Apple's newer ARMv7 processors. Apple never shipped VoiceOver for the earlier ARMv6 lineup: the original iPhone (2G), the iPhone 3G, and the first and second generation iPod touch. That left the very original iPhone hardware on which Slide Rule first proved touchscreen accessibility unable to run Apple's own mobile screen reader.

More than fifteen years later, VOT2G closes that circle. By rebuilding VoiceOver's ARMv7 daemons, frameworks and accessibility bundles for ARMv6, translating Apple's speech daemon `voiced`, adding hardware adaptations such as Piezo Earcons for the speakerless first generation iPod touch, and backporting later features like Touch Typing, Direct Touch Typing and Braille Screen Input, VOT2G brings VoiceOver to the generation of iPhones and iPod touches Apple never built it for.

## License

GPL-3.0-or-later; see LICENSE.
