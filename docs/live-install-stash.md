# Live install with --stash (EXPERIMENTAL)

`scripts/vot2g/live_install.sh --stash` installs VOT2G on top of a jailbroken phone whose system
partition is too full for the payload, without restoring it. It is off by default; without `--stash`
the live install is exactly as before.

**Tried on one device so far:** on 12 December 2026 Stephen installed VOT2G with `--stash` on his
second generation iPod touch on iOS 4.2.1 (the `421` branch, whose `live_install.sh` and
`stash_plan.py` this branch shares): it installed, VoiceOver works, and it survived a reboot (his
words: "The reboot survived and everything is working beautifully"). That iPod had 1,788 KB free on
/, where the ordinary live install needs the payload plus 20 MiB. Nobody has tried `--stash` on 3.1.3
yet. `docs/armv6-421.md` on the `421` branch has the 4.2.1 details and numbers.

## When to use it

For an iPhone 2G, iPhone 3G or iPod touch on 3.1.3 that is already jailbroken with OpenSSH, whose
system partition has too little room, and that you do not want to restore (a restore with Legacy iOS
Kit's `--vot2g` grows the partition and needs no stash, but erases the phone). A phone restored and
jailbroken with Legacy iOS Kit has plenty of room (its usual 500 MiB expansion); a phone jailbroken
some other way, years ago, often has only a few MB free. `setup.sh` on `main` checks the room for
you and offers `--stash` only when the ordinary install on top does not fit.

## What it does

Like Cydia's old stash, for VOT2G's own new folders and files only:

- **Where:** `/var/stash/vot2g` on the data partition. Each stashed folder or file is unpacked there
  under its own path (for example
  `/var/stash/vot2g/System/Library/PrivateFrameworks/VoiceServices.framework`), and a symlink at its
  place on / points there: a folder link, or a file link for a single file.
- **What is stashed, as folder links:** each folder of the payload that the phone does not have and
  whose parent folder it does have. The stock 3.1.3 firmware of these devices has no VoiceOver at all,
  so on 3.1.3 these are whole folders: `VoiceServices.framework`, `AccessibilityBundles`,
  `VoiceOverTouch.app` (with `vot` inside it), `AccessibilitySettings.bundle`,
  `UIAccessibility.framework`, `ScreenReaderCore.framework` and `AXRuntime.framework`. A folder that
  holds a launchd plist or SpringBoard's device plist is never stashed itself, only its new subfolders.
- **What is stashed, as file links:** each new file of 16 KB or more that goes straight into a folder
  the phone already has, other than a launchd plist, SpringBoard's device plist or a library straight
  in `/usr/lib`. On 3.1.3 there is none: `libAccessibility.dylib` stays a real file in `/usr/lib`, as
  Cydia's stash never linked libraries there.
- **What stays real on /:** the launchd plists (`com.apple.voiced.plist`,
  `com.apple.VoiceOverTouch.plist`, and the first-boot job's if built in), `M68AP.plist` or
  `N45AP.plist`, every file that replaces one the phone has (backed up and replaced in place, never
  moved or linked), new folders and files under 16 KB, and `libAccessibility.dylib`. Nothing the
  phone already has is moved or linked, and `--stash` touches nothing under `/var/mobile`.
- **How it decides:** step 2 uploads the payload's path list and a read-only script, the phone answers
  what it has of each path, and `scripts/vot2g/stash_plan.py` on the computer makes the plan and splits
  the tar into `root.tar` (unpacked over / as before) and `stash.tar` (unpacked in `/var/stash/vot2g`),
  every member keeping its owner (root:wheel), group, mode and time. The plan and both tars are kept in
  `build/ipsw/stash_<time>/`. A path the phone did not answer about counts as existing; with any such
  path the install stops.
- **Space:** / needs what stays there (each file rounded up to 4 KiB blocks, plus 4 KB per symlink)
  plus 256 KB, instead of the usual 20 MiB margin, because the install writes nothing else there.
  /var needs the stash, the larger of the two uploads, the backup, and 100 MiB that is always left
  free. If either falls short, it stops before changing anything. For the multilingual 3.1.3 payload
  (about 50 MB) against the stock iPhone 3G and iPod touch 2G 3.1.3 file listings: 7 folders, about
  52,400 KB, are stashed; 4 files stay, 84 KB with the links; so / needs 340 KB.
- **Order:** the backup (as before); the undo script; `stash.tar` into the stash; `root.tar` over /;
  then the links; then the launchd jobs and the respring as before. A step that fails stops with the
  undo command.
- **Commands on the phone:** step 1 asks the phone for every command the install runs there (with
  `--stash` also `sh`, `readlink`, `ln`, `mkdir`, `chown`, `chmod`, `rmdir`) and stops, naming any that
  is missing, before anything changes. A Legacy iOS Kit jailbreak has them all. Nothing uses `wc`,
  which some jailbroken phones lack.

## The undo

Over SSH alone, with no SpringBoard needed:

```
sh /var/root/vot2g-undo.sh
killall SpringBoard
```

A copy of each version is kept in `backups/phone/vot2g-undo-<time>.sh` on the computer. It unloads the
launchd jobs VOT2G added, removes only symlinks that point into the stash, removes the files VOT2G
added on / and the folders it added there (only when empty), puts back the files it replaced (such as
`M68AP.plist`) from the backup tar, then deletes `/var/stash/vot2g` and itself. The backups stay. It
checks first that every backup and command it needs is there, and changes nothing otherwise. A later
`--stash` install merges into the same script, so it always goes back to the phone as it was before the
first `--stash` install.

A payload built with `--triple-click yes` or `--voiceover-on yes` runs its first-boot job, which writes
settings under `/var/mobile/Library/Preferences` by design; the undo leaves those alone.

## Only checking the room

`scripts/vot2g/live_install.sh --check-space [--stash]` runs only steps 1 and 2: it exits 0 when there
is room, 3 when there is not (a line starting `NO ROOM:` with the numbers), and 1 for anything else
(another device or version, a missing command, SSH). Nothing is installed or backed up. `setup.sh` on
`main` uses it to decide whether to offer the ordinary install on top or `--stash`.

## What is still unknown on 3.1.3

On 4.2.1, Stephen's iPod showed that launchd, dyld, SpringBoard and VoiceOver work through these
links. On 3.1.3 nobody has tried yet whether launchd starts `voiced` and `vot` through the folder links,
whether dyld and SpringBoard load the stashed frameworks and accessibility bundles, and whether
VoiceOver speaks and Settings > General > Accessibility appears. Nor, on any device yet, whether App
Store apps and MobileSafari, which are sandboxed, can read accessibility bundles that resolve into
`/var/stash`. If SpringBoard crashes after the respring, SSH still works, so the undo above is the
way back.

## Trying it

With the payload built and the phone connected by USB (the script starts `iproxy 2222 22` itself when
nothing answers on port 2222; `setup.sh` on `main` does all of this for you):

```
VOT2G_SSH_WRAP="<Legacy iOS Kit>/bin/macos/sshpass -e" SSHPASS=alpine \
    scripts/vot2g/live_install.sh --stash --tar build/ipsw/vot2g.tar --device iPhone1,1 --os 3.1.3 --port 2222 --respring
```

Use `--dry-run` first to see every command it would send. `scripts/vot2g/test_live_install_stash.sh`
tests all of this without a device (ssh and scp stubbed onto a folder standing in for the phone),
including an original iPhone on 3.1.3, and that without `--stash` the output and every command sent
are unchanged.
