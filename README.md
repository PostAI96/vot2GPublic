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
which downloads the iPad's iPhone OS 3.2 firmware to build them), Direct Touch Typing, and Braille
Screen Input. It reads everything back once, downloads Apple's firmware, builds, and offers to
install: on top of a jailbroken device (keeping your apps and data), after jailbreaking it with Legacy
iOS Kit, or by a clean restore, which erases the device and is never done without you typing yes.

Every question also has an option, so setup can run unattended; `./setup.sh --help` lists them, and
`--dry-run` shows every step without doing it. docs/setup.md describes the whole flow.

Building for iOS 4.2.1 needs a Mac for now: one firmware step copies the device's system volume with
macOS's own disk tools.

## The branches

- `main`: these setup scripts, and nothing else.
- `313`: VOT2G for iPhone OS 3.1.3, with the optional iPhone OS 3.2 enhancements and Direct Touch Typing.
- `421`: VOT2G for iOS 4.2.1 on the iPhone 3G and iPod touch 2nd generation.
- `BSI-Legacy`: the `313` branch plus Braille Screen Input. Setup uses it when you answer yes to
  Braille Screen Input.

Setup checks the branch it needs out into its own folder inside this clone (`worktrees/313`,
`worktrees/421` or `worktrees/BSI-Legacy`), so you never switch branches yourself, and keeps the
downloaded firmware once for all of them in `firmware/`. To set up a second device, run `./setup.sh`
again from the same folder: each branch keeps its own build, and the firmware is not downloaded twice.
To install a device later, run `./setup.sh` again for that device: it runs its branch's build again
for that device, reusing what is already there, before installing.

## License

GPL-3.0-or-later; see LICENSE.
