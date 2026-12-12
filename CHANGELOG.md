# VOT2G Changelog

This changelog summarizes what happened and what changed across the public VOT2G branches.

## 2026-12-12

`./setup.sh` on `main` now checks whether the device answers over SSH on every model and iOS version, also when Legacy iOS Kit's tools cannot read it, and offers the install on top whenever a jailbroken target answers, the iPhone 3G on 4.2.1 included. Before offering it, setup runs the branch's `live_install.sh --check-space`; if the system partition is too full for an ordinary install on top, it offers the experimental stash install instead, and `--stash` (or `--install stash`) asks for it outright. The stash install says first that it is experimental and how to undo it, and `setup/test_setup.sh` covers all of this (131 cases).

Brought the experimental `--stash` option of `scripts/vot2g/live_install.sh` to `313`, `BSI-Legacy` and `vot2g-piezo`, so every build branch has it. It is for a jailbroken phone whose system partition is too full for a live install and that should not be restored: it puts VOT2G's new folders and large new files in `/var/stash/vot2g` on the data partition, linked from their places on `/`, keeps the launchd plists, the device plist, every file it replaces and any library straight in `/usr/lib` as real files on `/`, needs only what stays on `/` plus 256 KB there, and keeps `/var/root/vot2g-undo.sh` on the phone, which takes it all off again over SSH (`sh /var/root/vot2g-undo.sh`, then `killall SpringBoard`). On 12 December Stephen installed VOT2G this way on his second generation iPod touch on 4.2.1: it installed, VoiceOver works, and it survived a reboot. It has not been tried on 3.1.3 yet. There the firmware has no VoiceOver at all, so `VoiceOverTouch.app`, `AccessibilityBundles` and `VoiceServices.framework` are each one folder link, and `/` needs about 340 KB for the multilingual payload instead of about 69,700 KB. `docs/live-install-stash.md` on the 3.1.3 branches and `docs/armv6-421.md` on `421` explain it.

`live_install.sh` on all four branches no longer runs `wc` on the phone (on a phone without it, the backup step printed a harmless "sh: wc: command not found"), checks before changing anything that the phone has every command the install runs there and names any that is missing, and has `--check-space`, which only checks the device and the room and exits 0 when there is room, 3 when there is not, and 1 for anything else. The stash's own scripts on the phone check for their commands too. `scripts/vot2g/test_live_install_stash.sh` (143 checks, without a device) is the same on all four branches.

## 2026-12-11

`./setup.sh` on `main` gained `--install ipsw`, also offered as the last choice of its install question: it builds the custom IPSW with VOT2G in it and restores nothing, so several devices of one model and iOS version can be restored from the same firmware. No device needs to be connected: setup starts Legacy iOS Kit with `--no-device --jailbreak --vot2g` and says which menu items to choose (Misc Utilities, Create Custom IPSW, the version, Create IPSW), then prints the IPSW's full path, that it is for that model and version only, and whether it carries one device's activation records or baseband (without a device it does not). A later `--install restore` with the same payload reuses it, which Legacy iOS Kit reports as "Found existing Custom IPSW. Skipping IPSW creation." Also, after a restore with `--triple-click` or `--voiceover-on` set to yes, setup now waits up to five minutes for the device to answer over SSH and runs `/System/Library/VOT2G/vot2g-firstboot --now` on it as a check on the device's own first-boot job; if the device does not answer, or the job is missing or fails, setup carries on and prints the command to run by hand. Neither has been run on a device yet.

Added two build options, `--triple-click yes|no` and `--voiceover-on yes|no`, to `313`, `421`, `BSI-Legacy` and `vot2g-piezo`, so a phone can talk from its first boot. Both default to no, and with both no the payload is byte-identical to before. Either one adds a small armv6 first-boot job (`src/firstboot/vot2g_firstboot.c`, built by `scripts/vot2g/build_firstboot.sh`) and its launch daemon to the payload. At boot it becomes the mobile user and, only for settings not set yet, turns accessibility on, VoiceOver on and its use confirmed (so it does not switch itself off after 30 seconds), and Triple-click Home to VoiceOver, through the same libAccessibility calls and in the order that turned VoiceOver on over SSH on an iPhone 3G on 4.2.1. It then records what it did in `/var/mobile/Library/Preferences/com.vot2g.firstboot.done` and does not run again. As root over SSH, `/System/Library/VOT2G/vot2g-firstboot --now` applies the same at once. `./setup.sh` on `main` asks both questions when the build branch has the options, and takes `--triple-click` and `--voiceover-on`. Not yet tested on a device.

## 2026-12-09

Fixed a 100-byte path corruption bug that affected 34 files in the multilingual payload tar during IPSW restores, including Samantha's English phoneme map (`phonmap_enu_samantha.dat`), which landed on the device with `0000644` appended and caused Vocalizer to fail on every sentence. Disassembly of xpwn's `hfs_untar` in Legacy iOS Kit's `ipsw` tool showed it reads the 100-byte tar header name field directly as an unbounded C string and ignores ustar prefixes, while Python's `tarfile` only emitted GNU LongLink records when a path exceeded 100 bytes. Updated `scripts/vot2g/payload.py` across `313`, `421`, `BSI-Legacy`, and `vot2g-piezo` with `_HfsUntarTarInfo` to emit GNU LongLink records at 100 bytes or longer (covering 100-byte files and 99-byte directories with their trailing slash) and added `_verify_hfs_untar_headers` to check every raw 512-byte header block on output. Also updated `scripts/armv6_421/bootstrap_421.sh` on `421` to pack 4.2.1 payload tars with the same GNU LongLink helper instead of raw `tar -cf`, and added this changelog to `main`.

## 2026-12-01

Added optional piezo buzzer earcons for the 1st-generation iPod touch (`vot2g-piezo` branch), off by default and restricted to `iPod1,1`. When enabled with `VOT2G_PIEZO_EARCONS=1`, `vot` sends earcons through a worker thread to the `buzzer` IOService using `VoiceOverBuzzToneSequences.plist`, and `scripts/vot2g/payload.py --piezo-earcons` includes the buzzer dictionary in `VoiceOverTouch.app`.

## Late November and early December 2026

Expanded 3.1.3 setup and payload support across the iPhone 2G, iPhone 3G, iPod touch 1st generation, and iPod touch 2nd generation (`313` branch), leaving out Phone, Messages, and Voice Memos accessibility bundles on the iPod touch 1st generation and patching `N45AP.plist`.

Backported iPhone OS 3.2 features and reliability fixes for 3.1.3 builds: optional Touch Typing and SecureCharacter sound support built from the user's iPad 3.2 firmware, Direct Touch Typing, Braille Screen Input on the `BSI-Legacy` branch, and a `UIKit.axbundle` fix preventing a SpringBoard crash on stale Spotlight section headers.

Added iOS 4.2.1 ARMv6 support for the iPhone 3G and iPod touch 2nd generation (`421` branch) with `scripts/armv6_421/bootstrap_421.sh`, framework extraction, Thumb-2 translation, and differential verification.

## 2026-11-29

Published the initial source-only VOT2G repositories with `./setup.sh` on `main`, ground-zero source bootstrap (`bootstrap.sh`), Legacy iOS Kit `--vot2g` restore integration, Linux cross-building via `cctools-port`, and the multilingual payload (30 `.lproj` languages and 33 Vocalizer voices) built cleanly from the user's own extracted firmware.

## 2026-11-21 to 2026-11-28

Completed reconnaissance, dependency mapping, and Ghidra decompilation across the iPhone 3GS 3.1.3 VoiceOver stack, rewrote the ARMv6 core frameworks, daemon, settings loader, preferences bundle, and accessibility bundles in `src/`, and added static Thumb-2 to ARMv6 translation for `voiced` with bit-exact ARM1176 emulation checks and live speech verification on the iPhone 2G.
