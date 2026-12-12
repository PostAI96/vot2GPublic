# VOT2G Changelog

This changelog summarizes what happened and what changed across the public VOT2G branches.

## 2026-12-12

Changed the experimental `--stash` option of `scripts/vot2g/live_install.sh` on `421` so that it fits a nearly full system partition. With `--stash`, the room needed on `/` is what stays there plus 256 KB instead of plus 20 MiB (the 100 MiB kept free on `/var` is unchanged, and without `--stash` the margin on `/` is still 20 MiB). It now also stashes the payload's new files that go straight into a folder the phone already has, in practice `vot` and `VOTEmojiCharacters.plist` in VoiceOverTouch.app, as file links into `/var/stash/vot2g`, if they are 16 KB or more and are not a launchd plist or the device plist; a file that replaces one the phone has is never stashed. The undo script removes the file links and their stashed copies too, and a later `--stash` install merges them into the same undo. For the second generation iPod touch on 4.2.1 about 436 KB now stays on `/` (most of it the 98 symlinks), so `/` needs about 692 KB instead of about 21,600 KB. `scripts/vot2g/test_live_install_stash.sh` tests it without a device (109 checks). Not yet tested on a device.

## 2026-12-11

Added an experimental, off-by-default `--stash` option to `scripts/vot2g/live_install.sh` on `421`, for a jailbroken phone whose system partition is too full for a live install and that should not be restored: it puts the payload's new folders (VoiceServices.framework, the accessibility bundles and the like) in `/var/stash/vot2g` on the data partition with a symlink at each one's place on `/`, keeps the launchd plists, the device plist and every replaced file as real files on `/`, checks the room on `/` for what stays there plus 20 MiB and on `/var` for the stash plus 100 MiB, and keeps `/var/root/vot2g-undo.sh` on the phone, which undoes the install over SSH alone; `scripts/vot2g/stash_plan.py` plans it, `scripts/vot2g/test_live_install_stash.sh` tests it without a device, and `docs/armv6-421.md` explains it and what only a device can confirm. Without `--stash` nothing changes. Not yet tested on a device.

Fixed the missing Accessibility row in Settings > General on iOS 4.2.1 (`421`). Settings shows that row only when the device has the `accessibility` capability, which SpringBoard reads from the device's own plist in `SpringBoard.app`; the iPhone 3G's `N82AP.plist` and the second generation iPod touch's `N72AP.plist` do not have it, so on an iPhone 3G VoiceOver ran but the row was missing. `scripts/armv6_421/build_421.py` now stages the device's own plist from your 4.2.1 firmware with `accessibility` turned on and nothing else changed (same binary format and permissions), the one file the 4.2.1 payload replaces, as the 3.1.3 payload already does for `M68AP.plist` and `N45AP.plist`. It is staged on every build, including `bootstrap_421.sh --reuse-build`. `verify_421.py` checks it and that no other file of the device is replaced, and `scripts/armv6_421/test_device_plist.py` tests both. A restore replaces the stock plist (Legacy iOS Kit's `hfs_untar` overwrites existing files), and `live_install.sh` backs it up before installing and with `--respring` restarts SpringBoard so the row appears. Not yet tested on a device.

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
