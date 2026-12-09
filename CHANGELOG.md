# VOT2G Changelog

This changelog summarizes what happened and what changed across the public VOT2G branches.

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
