# VOT2G setup: the main branch

The public repository has five branches. `main` holds only the setup scripts. `313` builds VOT2G for
iPhone OS 3.1.3, `421` for iOS 4.2.1, `BSI-Legacy` is `313` plus Braille Screen Input, and `vot2g-piezo`
is `313` plus Piezo Earcons and Braille Screen Input for the first generation iPod touch. A user clones the repository, which lands on `main`, and runs
`./setup.sh`. Setup asks which device and iOS version to build for, checks the right branch out into its
own git worktree, runs that branch's own bootstrap, and then offers to install the result. Setup itself
has been tested with `--dry-run`, a fake device layer and stub branches (see "What is tested" below);
its experimental stash install on top (`live_install.sh --stash`) has worked on one second generation
iPod touch on 4.2.1 when run by hand.

## How it works, step by step

1. Device. If no `--device` is given, setup looks for a device on USB with Legacy iOS Kit's own tools
   and parsing (`ideviceinfo -s`, then `ideviceinfo`, then `irecovery -q`, as Legacy iOS Kit's
   `device_get_info` does). Legacy iOS Kit is cloned into `Legacy-iOS-Kit/` first if it is not there.
   It says what it found in one sentence and asks yes or no. Yes makes that device and its iOS version
   the target, with no numbered questions. No, a device that is not one of the four, or a version other
   than 3.1.3 or 4.2.1, falls back to the menu. In recovery or DFU mode the iOS version cannot be read,
   so after yes the version question is asked (iPhone 3G and iPod touch 2nd generation only). Like Legacy
   iOS Kit, an iPhone 2G, iPhone 3G or iPod touch 1st generation in recovery mode (model m68ap) cannot be
   told apart, so setup says so and shows the menu.
2. Menu, when needed: the device, then for the iPhone 3G and iPod touch 2nd generation the iOS version
   (default 4.2.1). The iPhone 2G and iPod touch 1st generation are 3.1.3 only. 3.1.3 means branch
   `vot2g-piezo` for the iPod touch 1st generation and `313` for the other devices, 4.2.1 branch `421`. On
   3.1.3 the iPhone 3G takes the iPhone 2G build and the iPod touch 2G the iPod touch 1G build
   (docs/ipod1g-313.md), which setup says.
3. Features (the optional additions; every one defaults to no, so taking every default builds
   VoiceOver as it was). Setup reads the target branch's bootstrap (from its worktree, else with `git
   show` from the branch) and asks only about the options it has. 3.1.3: which VoiceOver (as in 3.1.3,
   the default, or with the 3.2 enhancements Touch Typing and the secure character sound, which the
   question says downloads the iPad's iPhone OS 3.2 IPSW, about 457 MiB, to build them), then Direct
   Touch Typing yes or no, for the iPod touch 1st generation Piezo Earcons yes or no (to play
   VoiceOver sounds on its internal piezo buzzer), then Braille Screen Input yes or no. On `vot2g-piezo`
   (used for the iPod touch 1st generation), both Piezo Earcons and Braille Screen Input are offered
   directly on the same branch so they can be built together. On `313`, Braille Screen Input is on the
   `BSI-Legacy` branch (`313` plus Braille Screen Input): it is offered when that branch's bootstrap has
   `--braille-screen-input`, and a yes makes setup build from `BSI-Legacy` in `worktrees/BSI-Legacy`
   instead of `313`, after checking that it has every option already chosen. (A `313` branch whose own
   bootstrap has `--braille-screen-input` is asked directly, with no change of branch.) If the branch has
   no secure character sound (the public `313` before this change), the second choice says Touch Typing
   only. 4.2.1: none, and setup says so, unless the branch has Voice Control or the first-boot settings
   below. Then, when the final branch's bootstrap has them, Zoom yes or no (3.1.3) and Voice Control yes or
   no (3.1.3 and 4.2.1; never for the iPod touch 1st generation, which has no microphone, and the question
   says the iPod touch 2nd generation needs a headset with a microphone); both default no, both are
   experimental, and only a yes is passed to the bootstrap (`--zoom yes`, `--voice-control yes`), so with
   both no the bootstrap command is exactly what it was before they existed. Last, on
   both versions, when the final branch's bootstrap has `--triple-click` and `--voiceover-on`: Triple-click
   Home set to turn VoiceOver on and off from the first boot, yes or no, then VoiceOver already on at the
   first boot, yes or no (both default no; asked after Braille Screen Input, so they are checked against
   the branch that will build). A yes on a branch without them stops setup with a plain sentence.
4. Firmware given with `--firmwarePath` is recognised by its SHA-1 (by name in a dry run) and passed to
   the bootstrap option for its role; a file of the wrong device, or not an Apple IPSW VOT2G uses, stops
   setup. Everything else is downloaded by the branch's bootstrap, SHA-1 checked. The iPod touch 3.1.3
   IPSWs are no longer on Apple's servers; they come from the mirror Legacy iOS Kit itself uses, checked
   against Apple's SHA-1 (as docs/ipod1g-313.md records), and setup says so.
5. One read-back, for example "iPod touch 2nd generation, iOS 4.2.1, branch 421, firmware downloaded
   automatically. Continue?" No stops with nothing changed.
6. Worktree. The branch is checked out with `git worktree add` into `worktrees/<branch>` inside the
   clone (`worktrees/313`, `worktrees/421`, `worktrees/BSI-Legacy`, `worktrees/vot2g-piezo`), reused and fast-forwarded if it is
   already there. The main checkout stays on `main`; `worktrees/`, `firmware/` and `Legacy-iOS-Kit/` are
   added to `.git/info/exclude` so it stays clean. A local branch is used if it exists, else one
   tracking `origin/<branch>` is created. Because each branch has its own worktree and all of them share
   one Legacy iOS Kit and one firmware folder, several devices can be set up from the same clone one
   after the other (the tests do a 3.1.3, a 4.2.1 and a Braille Screen Input build in one clone). Each run
   runs the branch's bootstrap for the device it names before installing, so the payload always matches
   that device, and the restore hooks refuse a payload whose `vot2g.target` names another device.
7. Build. The branch's own bootstrap runs with every answer as an option, so it asks nothing again:
   `313`: `bootstrap.sh --lik-dir <shared Legacy-iOS-Kit> --device <model> --touch-typing yes|no
   --secure-character yes|no --direct-touch-typing yes|no [--ipsw-3gs --ipsw-2g --ipsw-ipad --ipsw-target
   FILE] --ipsw-dir <clone>/firmware [--yes]` (`BSI-Legacy` the same plus `--braille-screen-input yes`;
   `vot2g-piezo` the same plus `--piezo-earcons yes|no --braille-screen-input yes|no`), plus
   `--triple-click yes|no --voiceover-on yes|no` on a branch whose bootstrap has them (3.1.3 and 4.2.1),
   and `--zoom yes` or `--voice-control yes` only when that was the answer.
   `421`: `scripts/armv6_421/bootstrap_421.sh --lik-dir <dir> --device <model> [--voice-control yes] [--ipsw FILE ...]
   --ipsw-dir <clone>/firmware [--yes]`. The 4.2.1 build needs macOS for now (its firmware step copies
   the device's system volume from an `hdiutil` mount). Options a branch does not have are not
   passed. Anything after `--` on setup's command line goes to the bootstrap unchanged.

   Verified builds. A bootstrap that passes with every check (not `--quick`, `--skip-decompile` or a
   dry run: on 4.2.1 that includes `verify_421.py`'s differential emulation test in Unicorn; the 3.1.3
   bootstrap has no emulator test, so there it means the build with its decompilation) is recorded in
   the branch's worktree, `build/setup-verified/<answers>-<commit>-<payload>.json`. `build/` is ignored
   by git, so the records stay on this computer; one is kept for every verified state, for every device
   and set of answers built in that worktree, and none is ever overwritten by another. A record holds
   the branch and commit, the device, version, bootstrap and its arguments (`--yes` left out), the
   firmware by SHA-1, the payload and its SHA-1, the date, which checks passed with their result lines
   (the emulator test's counts too), the tool versions (OS, Python, clang, ld, ldid, Ghidra) and, on
   4.2.1, the SHA-1 of every translated binary (`build/armv6_421/bin`) with the date and commit of the
   emulator test that passed with them. Before the bootstrap, setup looks at the records made with the
   same answers and says in one sentence which of three ways it goes, and why:
   - reuse: one has the worktree's commit and the payload's SHA-1, the worktree has no local changes
     and Legacy iOS Kit still has the VOT2G restore hooks. The bootstrap does not run at all, and setup
     goes straight to the install: "Reusing the verified build from <date> at commit <short>" (an
     install that failed can be tried again without hours of building and checking).
   - soft, 4.2.1 only, with a bootstrap that has `--quick` and `--reuse-build`: there are records for
     these answers, but git pull moved the branch, or another build replaced the payload, or the hooks
     are gone. The bootstrap runs with `--quick`: it translates again and runs the static checks, not
     the emulator test. If the translated binaries then match, byte for byte, any set that passed the
     emulator test with these answers, that is all, and the new record keeps that set's emulator test
     date and commit. If not (a binary new, gone or different), the bootstrap runs once more with
     `--reuse-build` and without `--quick`, so the emulator test runs on exactly those binaries. When
     your own options include `--reuse-build` and the translator or its build scripts
     (`scripts/armv6_421`, `scripts/tool_paths.sh`) changed since the newest record, `--reuse-build` is
     left out of the first run, so nothing stale is kept. On 3.1.3, whose bootstrap has no such split,
     these cases run it in full.
   - full: no record yet for these answers (the first build of a branch for a device and its answers
     always checks everything), other answers, options or firmware, local changes in the worktree, or
     `--rebuild`.
   A run with `--quick`, `--skip-decompile` or `--testing-off` writes no record. A bootstrap that fails removes the
   records of that commit with those answers; the others still vouch for their own binaries and
   payloads, which every later run checks by SHA-1 before trusting them.
8. Install, offered after the build according to the device's state now. Whether the device answers
   over SSH (setup starts Legacy iOS Kit's `iproxy` on port 2222 and reads the SSH greeting; it does
   not log in) is checked for every device and iOS version alike, so a phone found jailbroken with
   OpenSSH, however it was jailbroken, gets the install on top, the iPhone 3G on 4.2.1 included:
   - normal mode, the target device on the target version, SSH answering: setup first logs in (the root
     password below) and runs the branch's `scripts/vot2g/live_install.sh --check-space`, which does
     the install's own steps 1 and 2 and stops: the device's model, version and commands, and the room on
     the system partition, with the same numbers as the install itself (exit 0 room, 3 no room, 1 any
     other problem; nothing is changed). When the branch's `live_install.sh` has `--stash`, setup then
     asks again with `--check-space --stash`, for the experimental stash install, which keeps most of
     VOT2G on the data partition (`live_install.sh --stash`: new folders and files go to
     `/var/stash/vot2g`, linked from /, with an undo script on the device; the branch's docs explain
     it). The stash install is always offered when it fits, with no as its default unless the ordinary
     install does not fit:
     - with room for the ordinary install: 1, install on top (keeps apps and data, backs up every file it
       replaces); 2, clean restore; 3, not now. Choosing 1 then asks "Use the experimental stash install
       instead of the ordinary install on top?", where Return (and `--yes`) is no. If the stash install
       does not fit, or its check failed, setup says so and does not ask;
     - without room for the ordinary install, but room for the stash install: setup says so and offers
       in its place 1, install on top with the experimental stash install; 2, clean restore; 3, not now;
       the stash install's own question that follows has yes as its default;
     - if even the stash install does not fit, or the check failed (a wrong password, another model, a
       missing command): only 1, clean restore; 2, not now.

     A branch whose `live_install.sh` has no `--check-space` is not asked, and the install on top is
     offered as before (the script still checks the room itself);
   - normal mode without SSH: 1, jailbreak with Legacy iOS Kit (its own menus, `--old-menu`, choose
     Jailbreak Device), then install on top (with the same room checks first; if only the stash install
     fits, setup asks yes or no before using it, default yes; if both fit, it asks about the stash
     install with no as the default); 2, clean restore; 3, not now. Not for the
     iPhone 3G on 4.2.1: Legacy iOS Kit's ramdisk jailbreak refuses S5L8900 devices on 4.2.1
     (`device_jailbreak_confirm`: "You will need to go to Restore/Downgrade instead"), so there only the
     clean restore is offered, and setup adds that a 3G jailbroken another way gets the install on top
     once OpenSSH is installed on it from Cydia;
   - normal mode on another iOS version: 1, clean restore; 2, not now (setup also says whether it
     answers over SSH, and, if VOT2G builds for that version, that building for it allows an install on
     top);
   - recovery or DFU mode: 1, clean restore; 2, not now;
   - no device Legacy iOS Kit's tools can read, but one answers over SSH (`iproxy` needs no pairing):
     the room check above, which also checks that it is the target model on the target version, then
     the install on top (or the stash install) or not now; no restore, which needs the device read. If
     the check fails, nothing is installed. After such an install setup waits for SSH alone;
   - another device, or no device: nothing is installed, and setup says how to install later.

   `--stash` (or `--install stash`) asks for the stash install outright: only `--check-space --stash`
   is run, and the install on top passes `--stash` to `live_install.sh`. `--install on-top` asks for
   the ordinary install outright: the stash room is checked only if the ordinary install does not fit
   (to list `stash` in the refusal), and the stash install is not asked about. The stash install says first
   that it is experimental, has worked on one iPod touch 2nd generation on 4.2.1 and not yet on other
   devices, and how to undo it over SSH (`sh /var/root/vot2g-undo.sh`, then `killall SpringBoard`).

   Every list that is asked also ends with "only build that custom IPSW" (`--install ipsw`, below),
   placed after "not now" so the earlier numbers and the default stay as they were. `--install ipsw` also
   works with no device or another device connected, and with `--no-detect`: setup does not look for a
   device for it at all.

   Install on top runs the branch's `scripts/vot2g/live_install.sh --tar <payload> --device <model> --os
   <version> --port 2222 --respring [--stash]`, with Legacy iOS Kit's `sshpass -e` and the root password
   (asked hidden, Return for alpine, or `VOT2G_SSH_PASSWORD`). Then setup waits up to two minutes for the device
   to answer over SSH again; if it does not, it stops and points to the restore option and to the backup,
   and never tries anything more. A clean restore always asks "A clean restore erases everything on the
   <device> and puts iOS <version> with VOT2G on it. Continue?" and only the word yes, typed at the
   keyboard, continues: `--yes` never answers it, and outside a dry run it is refused when the input is
   not a terminal. It then copies the payload and `vot2g.target` (device and version) to Legacy iOS Kit's
   `build/ipsw/` and runs `scripts/vot2g/run_restore.sh --lik <dir> --old-menu --jailbreak`; the user
   chooses Restore/Downgrade and the version in Legacy iOS Kit's menus.
   If Legacy iOS Kit asks for the target IPSW, that is always Apple's stock IPSW (for example
   `iPhone1,2_4.2.1_8C148_Restore.ipsw`), never a `..._Custom...` one: Legacy iOS Kit finds the VOT2G custom
   IPSW by its name. The VOT2G hooks stop a restore given a custom IPSW as the target, and one started
   without `--vot2g` while a VOT2G payload for the device waits, before anything is built or erased.

   After a restore, when Triple-click Home or VoiceOver on at the first boot was answered yes (and the
   branch has them), setup checks them once more. The device's own first-boot job already applies them
   at its first start; setup then waits up to five minutes (30 checks, 10 seconds apart, a line each
   minute) for the target device in normal mode with SSH answering, using the same detection and SSH
   check as before the install, and runs, as root over SSH with Legacy iOS Kit's `sshpass` and the
   password above, `/System/Library/VOT2G/vot2g-firstboot --now [--triple-click] [--voiceover-on]` with
   `-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa -o
   KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1 -o StrictHostKeyChecking=no -o
   UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=15` (the host key changes with every
   restore, so it is not checked or kept). Without `--force` the job never changes a setting that is
   already set, so running it after the boot job is safe; its report is printed. The remote command is
   followed by `; echo VOT2G_FB_RC=$?`, so the job's own exit status comes back as a line of its own and
   is never confused with `sshpass`'s (1 to 6 for its own reasons, 5 when the password is refused) or
   ssh's (255); without that line, setup reports the login failure as such (the refused password plainly,
   with `VOT2G_SSH_PASSWORD`). Exit 0 is done; 1 (a failure), 2 (a bad option), a missing program, a
   failed login, or a device that never answers never stops setup: it says what happened and prints the
   exact iproxy and ssh commands to run by hand later. The iproxy setup starts for its SSH checks is
   stopped and waited for, so it never stays behind and bash prints no "Terminated" notice for it.
   An install on top (and so the jailbreak route, which ends with one) does not get this step, because
   `live_install.sh` runs the job itself.

   Two stages, for a restore or `--install ipsw` whose payload has languages besides English (every
   language is the default; since 2026-12-14, after an iPhone 3G restore to 3.1.3 with
   every language and every option stopped at the 512 MiB first grow, below). Before anything else in
   the restore, setup runs the branch's `scripts/vot2g/payload.py split --tar build/ipsw/vot2g.tar
   --english-out build/ipsw/vot2g-english.tar --languages-out build/ipsw/vot2g-languages.tar`. The English
   part has every binary, launchd job, preference and option the payload has; only the other languages'
   `.lproj` folders, voices and Voice Control recognition data are left out, and `split` checks that the
   two parts together are the payload, file for file and byte for byte, with nothing in both. The custom
   IPSW gets the English part (its SHA-1 is in the IPSW's name), and setup keeps the other languages as
   `build/ipsw/vot2g-languages-<the same 8 hex digits>.tar` and hands them to Legacy iOS Kit as
   `build/ipsw/vot2g-languages.tar`, where the restore hook adds their MiB to the system partition (`-S`),
   so the partition ends up the size a one-stage restore would give it. After the restore, setup waits up
   to five minutes for the device to answer over SSH, as above, runs the first-boot job if there is one,
   then installs the languages on top with the branch's `live_install.sh --tar <languages> --device
   <model> --os <version> --port 2222 --respring` (its checks, its backup, which finds nothing to replace,
   and a respring). The device then has the same files a one-stage restore would have put there. If the
   device never answers, the password is refused, or the install fails, setup says that the device works
   in English and prints the one command that adds the languages later:
   `<clone>/setup.sh --device <model> --os <version> --add-languages <worktree>/build/ipsw/vot2g-languages-<hash>.tar`.
   `--install ipsw` makes the IPSW with the English payload and prints that command too, for devices
   restored from it. A payload with English only (`-- --english-only`) is restored in one stage as
   before, and so is every 4.2.1 payload, which has no languages to choose (one English voice). A dry run
   says what it would do; when the payload is already built, it splits it in a scratch folder, never in
   the worktree.

   The first grow, before recovery or DFU mode. Legacy iOS Kit's ipsw tool first grows the stock root
   filesystem to its size plus every tar it adds, each rounded up to MiB, in one step; the iPhone 2G and
   iPhone 3G 3.1.3 images cannot grow past 512 MiB that way. Legacy iOS Kit asks the device into DFU mode
   before it builds the IPSW, so setup now works this out first, before the erase question: the branch's
   `scripts/vot2g/first_grow.sh --lik <dir> --device <model> --os <version> --tar <what goes into the
   IPSW>` reads Legacy iOS Kit's own `restore.sh` and `resources/jailbreak` folder for the stock size
   (420 MiB for the iPhone 2G, iPhone 3G and iPod touch 1st generation on iOS 3, 450 MiB for the iPod touch
   2nd generation) and the tars it adds for that device and version (fstab_old, freeze, melder, nostash,
   cydiasubstrate5, sshdeb, openssh and openssl, 43 MiB with Legacy iOS Kit v26.12.27, plus greenpois0n's
   for the iPod touch 2nd generation, and the largest saved activation or baseband tar of that model,
   which it may add for one device), and prints the sum. Where it cannot be sure of a tar it counts it
   and says so, so it errs on the high side. When the sum is over the limit setup stops with "<the
   payload> is too big for the custom IPSW: N MiB over the 512 MiB ..." before anything is erased and
   before the device is put into recovery or DFU mode; when it cannot tell, it says so and goes on, and
   the restore hook checks again when it builds the IPSW. Only the 512 MiB of the iPhone 2G and iPhone 3G
   on 3.1.3 are enforced; for the other devices and versions the sum is printed and nothing is refused.

   Logging in over SSH: setup asks for the root password once (hidden; Return is alpine), before the
   first step that logs in, and keeps the one the device took in memory for the rest of the run, so a
   two-stage restore does not ask again; it is handed to `sshpass` in its environment and never written
   to a file, a log or the screen. Keys typed while setup waited (for the device to start, say) are thrown
   away before the question, so they cannot run into the password, and a carriage return at its end is
   not part of it. Each step first logs in once without running anything; when the device refuses the
   password (`sshpass` exit status 5) setup says so and asks again, three tries in all, at the keyboard;
   with `--yes`, `VOT2G_SSH_PASSWORD` or no keyboard it does not ask again, and the step reports the
   refused password as before. A refused password is no longer kept for the later steps.

   Build a custom IPSW only (`--install ipsw`): for restoring several devices of one model from the
   same firmware, with VOT2G in it from the restore. Setup copies the payload and `vot2g.target` to Legacy
   iOS Kit as for a restore, then runs `scripts/vot2g/run_restore.sh --lik <dir> --old-menu --jailbreak
   --no-device --device=<model>` and says which menu items to choose: Misc Utilities, Create Custom IPSW,
   the version ("Latest iOS (3.1.3)" for the iPhone 2G and iPod touch 1st generation, "Latest iOS
   (4.2.1)" or "3.1.3" for the iPhone 3G and iPod touch 2nd generation), then Create IPSW. Legacy iOS Kit
   has no option that reaches this without its menus (its `custom-ipsw` mode is set only by the "Create
   IPSW" menu item), so it needs someone at the keyboard, like the jailbreak; setup stops with a plain
   sentence when its input is not a terminal. With `--no-device` no device needs to be connected; for the
   iPod touch 2nd generation Legacy iOS Kit still asks for an ECID, which this path does not use (any
   number works). Then setup finds the IPSW in the Legacy iOS Kit folder by its name and prints its full
   path and size, that it is for that model and iOS version only, and whether it carries activation
   records or a baseband of one device (from the letters in its name; see below). Nothing is installed or
   erased.

   Restoring from it: run setup for the next device of the same model with `--install restore` (or
   `scripts/vot2g/run_restore.sh --lik <dir> --old-menu --jailbreak` from the branch's worktree) on the
   same computer and Legacy iOS Kit folder. Legacy iOS Kit computes the same name and, finding the file,
   says "Found existing Custom IPSW. Skipping IPSW creation." and restores from it, as long as the payload
   is byte-identical (its SHA-1 is in the name) and the answers that change the name are the same (for
   example Hacktivate). To use it on another computer, copy the IPSW into that computer's Legacy iOS Kit
   folder (next to `restore.sh`) together with `build/ipsw/vot2g.tar` and `vot2g.target`, then restore the
   same way. Do not use Legacy iOS Kit's "Other (Custom IPSW)" restore for it: Legacy iOS Kit itself warns
   not to use that option for jailbreak IPSWs it made.

   What the name says, from Legacy iOS Kit's `restore.sh` (`ipsw_custom_set`) and the VOT2G hook
   (`vot2g_hook_custom_name`): `<model>_<version>_<build>_Custom<letters>-VOT2G-<first 8 hex of the payload
   tar's SHA-1>[-<ECID>]`. J is the jailbreak, H hacktivation, A activation records of one device, B a
   dumped baseband of one device (both add that device's ECID), and so on. Without a device Legacy iOS
   Kit stitches no activation records (it looks for `saved/<model>/activation-<ECID>.tar` of the connected
   device, or needs `--activation-records`), and `--disable-bbupdate` baseband stitching does not apply
   to these four devices (Legacy iOS Kit says the flag is not supported for them), so the IPSW setup
   makes is not tied to one device.
9. A one-sentence summary: device, version, branch and worktree.
10. Sharing, opt-in. After a run that recorded a new verified build, setup asks whether to share its
   hashes with the VOT2G project (default no; never asked with `--yes` or `--dry-run`, after a reuse
   or a failure, or for a record that was shared before). Yes, or `--upload-records`, runs
   `setup/upload_records.py --only <the record>`, which shows exactly what it would send and asks again
   before sending (with `--upload-records --yes`, it does not ask). Setup never uploads on its own, and
   a failed upload never fails setup.

## Sharing and comparing verified builds (setup/upload_records.py)

`python3 setup/upload_records.py` shares the hashes of the verified builds on this computer, so that
builds can be compared and a database of known-good builds grows; `--compare` checks yours against it.
Both are optional, and need only Python 3 (sharing also needs the GitHub command `gh`, logged in).

- What is sent: for each record, a new file holding only the branch (`publish/421` as `421`), commit,
  device, iOS version, the bootstrap's options without any path (`--lik-dir`, `--ipsw-dir`, `--ipsw...`
  and their values are left out), the firmware IPSWs' SHA-1s, the payload tar's SHA-1, every translated
  binary's SHA-1, which checks passed (the static checks' result lines; the emulator test, its counts
  and commit), the dates, and the tool versions. The free-text fields are scrubbed of paths, e-mail and
  IP addresses, ECIDs, UDIDs, serial numbers and long hexadecimal or decimal numbers, and of this
  computer's user, computer and home folder names and git name and address; a file in which any of
  that is still found afterwards is left out, not sent. No git author: the commit is made as
  `<your GitHub login>@users.noreply.github.com`.
- How: every file is printed in full first, and nothing leaves the computer until you answer yes
  (`--yes` answers it). It goes to GitHub only, as a pull request to `PostAI96/vot2GPublic` (`--repo`)
  adding `known-good/<branch>/<device>_<os>/<first 12 hex of the payload's SHA-1>.json`: with `gh` it
  forks the repository if needed, clones your fork into a temporary folder, commits to a new branch
  there, pushes that branch to your fork and opens the pull request. It never pushes to the public
  repository. A file already in the database with the same hashes is not sent again. A shared record
  is marked as shared in its local file (with the pull request's address) and not offered again;
  `--again` offers it anyway.
- `--dry-run [--out DIR]`: writes the scrubbed files under `DIR` (default `./known-good-upload`) and
  sends nothing. `--only RECORD ...`: only these records (default: every record under `worktrees/`).
- `--compare [--db DIR]`: downloads `known-good/` from the public repository's `main` without a login
  (or reads `DIR/known-good`), and says for each local record whether shared builds of the same
  branch, commit, device, version, options and firmware have the same hashes, different ones (which
  binaries, and the other build's tools, to spot a difference that comes from a tool), or whether there
  is no data yet.

## Every prompt, in order (only the ones that apply are asked)

- "Found an iPhone 3G (iPhone1,2) on iOS 4.2.1, connected over USB." then "Build VOT2G for this iPhone 3G
  on iOS 4.2.1?" (yes or no; Return is yes)
- "Which device? 1, iPhone 2G. 2, iPhone 3G. 3, iPod touch 1st generation. 4, iPod touch 2nd generation."
- "Which iOS version for the iPhone 3G? 1, 3.1.3. 2, 4.2.1, its last version." (Return is 2)
- "Which VoiceOver? 1, VoiceOver as it was in iPhone OS 3.1.3. 2, VoiceOver with the iPhone OS 3.2
  enhancements, Touch Typing and the secure character sound, which downloads the iPad's iPhone OS 3.2
  IPSW (about 457 MiB) to build them." (Return is 1)
- "Add Direct Touch Typing, where a key types as soon as you lift your finger from it?" (Return is no)
- "Add Piezo Earcons, to play VoiceOver sounds on the iPod touch 1st generation's internal piezo buzzer?"
  (iPod touch 1st generation only; Return is no)
- "Add Braille Screen Input, for typing braille on the screen?" (3.1.3, when the branch or `BSI-Legacy`
  has it; Return is no. When `BSI-Legacy` is used after yes: "Braille Screen Input is built from branch
  BSI-Legacy, which is branch 313 plus Braille Screen Input, so setup builds from that branch, in
  <clone>/worktrees/BSI-Legacy."; on `vot2g-piezo` it builds directly in `<clone>/worktrees/vot2g-piezo`.)
- "Add Zoom, to magnify the screen, which is experimental and not yet tried on a device?" (3.1.3, when
  the branch has `--zoom`; Return is no)
- "Add Voice Control, to play music or call someone by speaking while you hold the Home button, which is
  experimental, not yet tried on a device, and downloads two more Apple IPSWs, about 588 MiB, to build it?"
  (when the branch has `--voice-control`; Return is no. That is the iPhones on 3.1.3; on 4.2.1 it downloads
  nothing more. For the iPod touch 2nd generation it says "to play music by speaking" and that it needs a
  headset with a microphone, and on 3.1.3 one more IPSW, about 282 MiB. Never asked for the iPod touch
  1st generation.)
- "Set Triple-click Home to turn VoiceOver on and off, from the first boot?" (when the branch has
  `--triple-click`; Return is no)
- "Have VoiceOver already on at the first boot, so the device talks straight away?" (when the branch has
  `--voiceover-on`; Return is no)
- The read-back: "<device>, iOS <version>, branch <branch>, <features>, <firmware>. Continue?" (Return is yes)
- "Type the root password of the device for SSH, or press Return for alpine, the default:" (hidden;
  asked before the room check when the device answers over SSH)
- "How should VOT2G be installed?" with the choices above (Return is "not now")
- "Install VOT2G on top on the <device>, keeping apps and data, after backing up every file it replaces?"
  (Return is yes), or for the stash install "Install VOT2G on top on the <device> with the stash install,
  keeping apps and data and most of VOT2G on the data partition, after backing up every file it
  replaces?" (Return is yes)
- When the ordinary install on top was chosen and the stash install fits too (not with `--install
  on-top` or `--stash`): "Use the experimental stash install instead of the ordinary install on top?"
  (Return is no)
- After a jailbreak, when only the stash install fits: "Install with the experimental stash install
  instead, keeping most of VOT2G on the data partition?" (Return is yes)
- "Type the root password of the device for SSH, or press Return for alpine, the default:" (hidden)
- The erase question above (only the word yes continues)
- After a restore with a first-boot setting answered yes, or with languages to add, once the device
  answers over SSH: the root password question above (hidden; Return is alpine; not asked with `--yes` or
  `VOT2G_SSH_PASSWORD`, or when the device already took a password in this run)
- After a refused password: "The <device> refused that password. Please type it again; this is try 2 of
  3." (then 3 of 3), and the password question again (not with `--yes` or `VOT2G_SSH_PASSWORD`)

Every answer is read back ("You chose 2, iPhone 3G.", "You answered no."). A wrong answer is asked again
up to five times. When input ends, a question with a default takes it and one without stops setup.

## Every option

- `--device iPhone1,1|iPhone1,2|iPod1,1|iPod2,1`, `--os 3.1.3|4.2.1`
- `--voiceover 3.1.3|3.2`, `--direct-touch-typing yes|no`, `--piezo-earcons yes|no` (iPod touch 1st
  generation on 3.1.3 only), `--braille-screen-input yes|no` (3.1.3 only;
  all default to no; an option no branch has stops setup rather than being ignored; `--braille-screen-input
  yes` builds from `vot2g-piezo` for `iPod1,1` or `BSI-Legacy` otherwise)
- `--triple-click yes|no`, `--voiceover-on yes|no` (3.1.3 and 4.2.1, when the branch's bootstrap has
  them; default no; a yes on a branch without them stops setup, a no is accepted and not passed)
- `--firmwarePath FILE` (repeatable; `--firmware-path` also works)
- `--install on-top|stash|jailbreak|restore|ipsw|none` (refused if the device's state does not allow it,
  for example `on-top` when the system partition is too full, where the message lists `stash`; `ipsw`
  is always allowed and needs no device; `stash` is `on-top` with `--stash`)
- `--add-languages FILE`, with `--device` and `--os`: only add the other languages of a two-stage
  restore, over SSH, to the device, which must be started, connected and answering; FILE is the
  `vot2g-languages-<hash>.tar` setup named, in a build branch's `build/ipsw/` folder, whose
  `live_install.sh` installs it. Nothing is built and no feature question is asked. It refuses another
  connected model or version, a device that does not answer over SSH, and any other file
- `--stash`: the experimental stash install for an install on top (with `--install on-top`, `stash` or
  `jailbreak`, or chosen in the install question); refused with `--install restore`, `ipsw` or `none`
- `--rebuild`: run the bootstrap in full even when a verified build could be reused (step 7)
- `--upload-records`: after a run that recorded a new verified build, run the upload script without
  asking first (step 10)
- `--testing-off`: build without any of the checks (see "Building without the checks" below). Setup
  warns once at the start, passes `--testing-off` to the branch's bootstrap, never records the build as
  verified and never offers to share it. It is a flag only; there is no question for it
- `--yes` (defaults for every question except the erase question), `--dry-run` (prints every action:
  git, the bootstrap command, the install commands; it does read the device and the branch)
- `--no-detect`, `--worktrees DIR`, `--lik-dir DIR`, `--port N`, `-h`/`--help`
- Environment: `VOT2G_BRANCH_313`, `VOT2G_BRANCH_421`, `VOT2G_BRANCH_BSI` and `VOT2G_BRANCH_PIEZO` (other branch names; the private repository and
  the tests use them), `VOT2G_SSH_PASSWORD`, `VOT2G_PHONE_PORT`; for tests `VOT2G_FAKE_DEVICE`,
  `VOT2G_FAKE_SSH`, `VOT2G_TEST_NO_HARDWARE`, `VOT2G_RECHECK_SLEEP`, `VOT2G_TEST_TTY` (the input counts as a keyboard for the password question).

Setup is written for bash 3.2 (macOS's own) and uses no colours or full-screen menus.

## What the build branches gained for setup

These changes are on the `313`, `421`, `BSI-Legacy` and `vot2g-piezo` branches; setup needs them to build and install
anything but the iPhone 2G. Without them setup still works, within limits: with the public `313` as it
was before (commit 8fce6c4) it builds
for the iPhone 2G and the iPhone 3G on 3.1.3, asks only Touch Typing and Direct Touch Typing, and stops
with a plain sentence for the iPod touch; with the public `421` as it was before it stops, because that branch has no
way to make the 4.2.1 build's inputs.

- `bootstrap.sh`: `--device` (iPhone1,1 by default, unchanged behaviour) and `--ipsw-target`. The device's
  own 3.1.3 IPSW is fetched for the iPhone 3G and both iPod touch models; the iPod touch builds patch
  N45AP from it (`payload.py --device iPod1,1 --target-rootfs`). The hand-off writes `vot2g.target` and
  links the device's IPSW next to Legacy iOS Kit's `restore.sh`, where it looks first.
- `scripts/vot2g/firmware.conf`: `fw_target` with URL, SHA-1 and size of every IPSW the targets need
  (3.1.3 iPhone 3G and iPod touch 1G and 2G; 4.2.1 iPhone 3G, iPod touch 2G, iPod touch 3G, iPhone 3GS).
- `scripts/vot2g/firmware.sh`: `--target` and `--ipsw-target` (extracts the device's SpringBoard plists to
  `vot/target/<device>_3.1.3`). Its download, decrypt and extract helpers moved unchanged into
  `scripts/vot2g/fw_functions.sh` (the dry-run output before and after is identical, 133 lines).
- `scripts/vot2g/live_install.sh`: `--device` and `--os`; checks the device's model (M68AP, N82AP, N45AP,
  N72AP) and build (7E18 or 8C148). Since 2026-12-12 on all four branches: `--check-space` (steps 1 and
  2 only; setup's room check), the EXPERIMENTAL `--stash` (with `scripts/vot2g/stash_plan.py` and its
  undo script; first on `421`, now on `313`, `BSI-Legacy` and `vot2g-piezo` too), and a check that the
  device has every command the install runs there; nothing it runs on the device uses `wc`, which some
  jailbroken devices lack (before, the backup step printed a harmless "sh: wc: command not found" on
  them).
- `scripts/vot2g/restore_hooks.sh` (hooks version 6 on the 3.1.3 branches, 7 on `421`): `--vot2g` applies to a jailbroken restore of exactly
  the device and version in `vot2g.target` (any of the four on 3.1.3, iPhone 3G and iPod touch 2G on
  4.2.1), and to the iPhone 2G on 3.1.3 when there is no `vot2g.target`, as before. The 512 MiB first-grow
  limit was measured on the iPhone 2G 3.1.3 image and then hit on an iPhone 3G restore to 3.1.3 on
  2026-12-14 (Legacy iOS Kit v26.12.27: stock root filesystem 420 MiB + tars 98 MiB = 518 MiB, "Growing
  root to minimum: 518", then "rawfile.c:233: allocate"), so it is enforced for both iPhones on 3.1.3; the
  iPod touch images are not measured. With `vot2g-languages.tar` next to `vot2g.tar` (a two-stage restore)
  the hook adds its MiB to `-S`. `scripts/vot2g/first_grow.sh` (new) works out the first grow before a
  restore, and `scripts/vot2g/payload.py split` (new) splits a payload into English and the other
  languages; both are described in step 8. The bootstraps remove a stale `vot2g-languages.tar` when they
  hand a payload to Legacy iOS Kit. Legacy iOS Kit
  builds all these restores through `ipsw_prepare_jailbreak` (the S5L8900 devices via
  `ipsw_prepare_s5l8900`, the iPod touch 2G via `ipsw_prepare_custom`), where the hooks sit.
- `scripts/armv6_421/bootstrap_421.sh` (new): dependencies plus `.venv-armv6`, Legacy iOS Kit with the
  hooks, `firmware_421.sh`, the Ghidra decompile, `build_421.py`, `verify_421.py` (any failure stops),
  the payload tar (owner root, group wheel) and the hand-off.
- `scripts/armv6_421/firmware_421.sh` (new): the extraction the 4.2.1 build was developed on (votdiff's
  `extract.sh`): images decrypted with Legacy iOS Kit's `dmg`, the ARMv7 sources' VoiceOver parts read
  with its `hfsplus`. The targets' whole volumes are copied from a read-only `hdiutil` mount with
  `ditto` on macOS, as votdiff did, because `hfsplus extractall` crashes (segfault, exit 139) part-way
  through the iPod2,1 8C148 volume's Applications, Library and System folders (at "iOS
  Diagnostics.app"). On Linux it tries `hfsplus` and stops with a plain sentence if it crashes, so the
  4.2.1 build needs macOS for that step for now.
- `scripts/armv6_421/decompile_421.py` (new): votdiff's `run_decompile.py` moved into the repository; the
  pipeline scripts it drives are byte-identical to the copies it used.
- `scripts/armv6_421/build_421.py`, `verify_421.py`: `VOT421_TARGETS` limits staging and checks to one
  device (default both, unchanged).
- Since 2026-12-14 on all four branches: `scripts/vot2g/deps.sh` installs unicorn into `.venv-vot2g` by
  default, so every check runs, the emulation tests included (`--with-emu` is still accepted and does
  nothing more; `--no-emu` leaves unicorn out); pip runs on every run, so an existing venv gets it too.
  It installs only what is missing, upgrades a package only when it is below VOT2G's minimum, and keeps
  the baseline and install record described below (`scripts/vot2g/install_record.sh`, and
  `--baseline-only` for setup). `bootstrap.sh` and `scripts/armv6_421/bootstrap_421.sh` have
  `--testing-off`. On the 3.1.3 branches `scripts/vot2g/build_zoom.sh` skips the adr check as well as the
  emulation test when unicorn is missing (both run in Unicorn; before, the adr check crashed with an
  ImportError that the build's output hid), and it and `build_voicecontrol.sh` show the end of the
  checker's log when the checker stops without its summary line.

## Building without the checks (--testing-off)

`./setup.sh --testing-off` passes `--testing-off` to the branch's bootstrap, which then leaves out every
check and keeps every step that makes the payload:

- On 3.1.3 (`313`, `BSI-Legacy`, `vot2g-piezo`) it leaves out the Ghidra decompilation of the 49 3GS
  binaries (the bootstrap's step 5 and the build's own copy; only the checks read it, and it is the slow
  part of a first build), the 3GS class-dump headers the parity checks read, the export, parity and
  static checks after each build script, the Zoom and Voice Control checks and their emulation tests.
  It keeps the 2G link stubs, the decompilation of the 3GS voiced (its function addresses seed voiced's
  translation, so it is a build input), every compile, link and translation, and the build stamp.
- On 4.2.1 (`421`) it leaves out step 6, `verify_421.py` (the static and link checks, the Voice Control
  checks and the differential emulation test). It keeps the Ghidra decompile of step 4, because the
  translator takes its function starts from it.

The payload is byte for byte the one a full build makes; only the checks are missing, and the checks are
what stop a broken build from going onto a device. So setup says that once, at the start, and a
`--testing-off` build is never recorded as verified (step 7) and never offered for sharing; a later run
without `--testing-off` builds and checks it again. A build that already passed every check with the
same answers, at the same commit and with the payload unchanged, is still reused. A branch whose
bootstrap has no `--testing-off` stops setup with a sentence saying so.

## What setup installs, and taking it all away again (cleanup.sh)

The build branches' `scripts/vot2g/deps.sh` installs only what is missing. A package that is already
installed is left as it is, unless its version is below what VOT2G needs (Python older than 3.8), and
then only that package is upgraded; nothing is upgraded wholesale. At the end it says which packages
were already there, which it upgraded and which it installed.

It also writes down what it did, in `.git/vot2g/` in this clone (the clone and every worktree share it;
git never commits it):

- `baseline.txt`, written once, the first time deps.sh runs on this clone, before it installs
  anything, and never rewritten: the package manager, whether Homebrew was there, and every installed
  package with its version (`brew list --versions` for formulae and casks, `dpkg-query`, `rpm -qa` or
  `pacman -Q` on Linux), plus, on Linux, whether Legacy iOS Kit's udev rule was there. If VOT2G had
  already installed things on this clone before the baseline existed, it says `late yes`. Setup saves it
  quietly before running the bootstrap (`deps.sh --baseline-only`, one line of output).
- `installed.txt`, appended to, never rewritten, one tab-separated line per event, the date first:
  `homebrew <prefix>` (deps.sh installed Homebrew), `pkg <manager> <name> <version>` (newly installed
  because deps.sh asked for it), `dep <manager> <name> <version>` (came along as a dependency),
  `upgraded <manager> <name> <old> <new>`, `present <manager> <name> <version>` (already there, left as
  it was), `path <folder>` (a venv, Ghidra or Gradle under build/tools, cctools-port, a worktree, the
  Legacy iOS Kit clone, firmware/), and `removed <manager> <name>` (cleanup removed it).

`./cleanup.sh` (next to setup.sh) takes it all away again:

- Always, after saying what it will remove and asking once: the worktrees (with `git worktree remove`,
  so git stays consistent), with their venvs, build/ and build/tools (Ghidra, Gradle's home,
  cctools-port), extracted firmware and Ghidra's per-run settings (the decompile scripts point Ghidra's
  home, settings and caches at a folder inside the worktree, so nothing of Ghidra's is left in your home
  folder); the Legacy iOS Kit clone, with what it downloaded into its `saved/` folder (on a Mac Legacy
  iOS Kit keeps everything in its own folder); the IPSWs in `firmware/` (a file of your own there is
  kept); and any of these folders at the top of the clone. A worktree with changes of your own to its
  files (outside `stage/`, where builds write) is asked about separately, default no; a worktree outside
  the clone that setup did not make is left alone. Pip's cache in your home folder is shared with
  everything else on the computer, so it is left alone.
- System packages, one question each, read back after you answer. A package can be removed only if it is
  not in the baseline and is installed now, that is, setup installed it; the record is the second
  source. One deps.sh asked for defaults to yes; one that came along as a dependency, or one the record
  does not account for (on Linux, Legacy iOS Kit's own packages), defaults to no. A package that another
  installed package still needs (`brew uses --installed`, `apt-cache rdepends --installed`,
  `rpm -q --whatrequires`, `pacman -Qi`) is not offered, and cleanup says which package needs it; if you
  keep a package that one you chose needs, that one stays too. A package that was there before setup is
  never removed, even if it was upgraded since; cleanup names those with their old and new versions,
  because Homebrew cannot reliably go back to an older version. If every system package VOT2G uses was
  there before, cleanup says "Every system package VOT2G uses was already installed before setup ran, so
  cleanup leaves them all." and asks nothing about packages.
- Homebrew itself only if the baseline says it was not there before (or the record says deps.sh
  installed it): cleanup lists every formula and cask it would take with it, and removes it with
  Homebrew's own uninstall script only after an explicit yes (the default is no, also with `--yes`).
- On Linux, Legacy iOS Kit's udev rule (`/etc/udev/rules.d/99-libirecovery.rules`), when the baseline
  says it was not there, default no.
- Without a baseline (a computer set up before VOT2G kept one), cleanup cannot tell what was there
  before: it lists the packages deps.sh installs that are installed now and asks about each, default no.

Options: `--dry-run` shows everything it would do and does nothing; `--yes` takes every default, so a
package not known to be setup's, and Homebrew, are left alone; `--all` also deletes this clone itself,
last, after asking (default no). Without `--all` the clone, and its record, stay. Cleanup never removes
`/`, your home folder or anything that contains it or the clone, and outside the clone it touches only
packages, folders setup recorded, and what you say yes to.

## Which files go where

- `main`: only `setup.sh`, `cleanup.sh`, `setup/lib.sh`, `setup/test_setup.sh`, `setup/test_cleanup.sh`,
  `setup/upload_records.py` with its test, `setup/fixtures/` (canned device output, no personal data),
  `docs/setup.md`, `LICENSE` and `README.md`.
- `313`: the 3.1.3 build: Touch Typing, Direct Touch Typing, the Spotlight crash fix and the secure
  character sound (SecureCharacter, which also builds from the iPad's 3.2 IPSW), the device-aware
  `bootstrap.sh` and `scripts/vot2g/` changes above, and the iPod touch 1st generation support
  (`scripts/vot2g/payload.py --device --target-rootfs`, `scripts/vot2g/verify_target.py`,
  `docs/ipod1g-313.md`).
- `421`: everything in `313`, plus the 4.2.1 build (`scripts/armv6_421/`, `docs/armv6-421.md`) with
  `bootstrap_421.sh`, `firmware_421.sh` and `decompile_421.py`.
- `BSI-Legacy`: everything in `313`, plus Braille Screen Input (`bsi/`, `docs/bsi-design.md`, the `vot`
  sources and `bootstrap.sh --braille-screen-input`). 3.1.3 only.
- `vot2g-piezo`: everything in `313`, plus Piezo Earcons (`docs/piezo-earcons.md`, `--piezo-earcons`)
  and Braille Screen Input (`--braille-screen-input`) so the first generation iPod touch can build with
  both. 3.1.3 only.

Each is made from a branch of the private repository by `scripts/vot2g/make_public_export.sh`.

## What is tested

- Two stages, the first grow and logging in (2026-12-14; `setup/test_setup.sh` 210 cases, 184 before, all
  with macOS's bash 3.2). A stub branch `313ts` whose `payload.py` split and `first_grow.sh` are stubs:
  dry runs of a restore with every language (the split, the first-grow check before the erase question,
  the English payload and the languages handed to Legacy iOS Kit, the after-restore step), with `--
  --english-only` (one stage), `--install ipsw` (the later command printed), 4.2.1 (one stage, nothing
  said), and with a built payload (the split in a scratch folder, the worktree unchanged); real runs up to
  the erase question (the languages kept as `vot2g-languages-<hash>.tar`), the payload too big (setup
  stops before the erase question and Legacy iOS Kit), English only too big, first_grow.sh unable to
  tell, a failed split. `after_restore` run directly: the first-boot job then the languages, with the
  password asked once; only the languages; the install failing, the device never answering and the
  password refused (each says the device works in English and prints the later command); the command
  with a space in its path. `--add-languages`: the install, the wrong device, no SSH, a failed install,
  and the files it refuses. The password: refused twice then right (asked three times, the job runs,
  the password in no output and no file under the test folder), refused three times, Return and a
  carriage return, no keyboard (not asked again), an SSH failure that is not the password (not asked
  again), and, in a pseudo-terminal, keys typed before the question (thrown away; without the flush they
  became the start of the password); the install on top with a refused password. The build branches'
  `scripts/vot2g/test_two_stage.sh` (new) tests `payload.py split` (the parts disjoint, their union the
  payload byte for byte, English-only payloads, refusals) and `first_grow.sh` against a stand-in Legacy
  iOS Kit (the 518 MiB of that restore reproduced) and, with real firmware, that the English part of a real
  payload is byte-identical to the same payload built with `--english-only`; `test_restore_hooks.sh`
  covers the iPhone 3G limit and the two-stage `-S`.

- `--testing-off` and cleanup (2026-12-14; `setup/test_setup.sh` 184 cases, 177 before;
  `setup/test_cleanup.sh` 22 cases): a verified build with the same answers is still reused; otherwise
  the bootstrap gets `--testing-off`, the warning is printed exactly once, the read-back says so, nothing
  is recorded and sharing is not offered; a replaced payload builds again without checks rather than
  with the static checks only; `--upload-records` has nothing to share; `--testing-off` given to the
  bootstrap after `--` is not recorded either; a branch without it stops setup; setup saves the baseline
  before the bootstrap and records its own folders. Cleanup, in a sandbox (a throw-away clone, a fake
  home folder, stub brew, apt-get, dpkg-query, apt-cache, sudo, curl and uname that only log; the test
  stops if a real brew or apt-get could be reached): with a baseline, what setup installed goes,
  dependencies default to no, pre-installed packages are never offered and their upgrades are named,
  a package another one needs stays, and a no for one package keeps a dependency it needs; Homebrew that
  setup installed is listed with everything in it and removed only with an explicit yes; no baseline;
  every package already there (one sentence, only the read-back question); a late baseline; Linux with
  apt and the udev rule; a worktree with your own changes; build changes under `stage/`; recorded
  folders outside the clone (and a recorded home folder, refused); `--dry-run`; `--all`; a clone that is
  the home folder, or holds it; and cleanup's package lists against deps.sh on a build branch. The build
  branches' `scripts/vot2g/test_install_record.sh` tests deps.sh's side with stub package managers: the
  baseline written once and never again (also by `--baseline-only` and from a worktree), only missing
  packages installed, Python below 3.8 upgraded on its own with both versions recorded, dependencies,
  Homebrew installed when there is none, `late`, unicorn by default and `--no-emu`.

- The first-boot check's status, and iproxy (2026-12-12; 166 cases, 159 before): the job's own exit
  status from its `VOT2G_FB_RC=` line (0, 1, 2, 127 and another), never shown in the report; without that
  line, `sshpass` and ssh exit statuses 0, 1, 3, 4, 5 (the refused password, said plainly), 6 and 255 are
  reported as login problems, never as the job's; and `ssh_reachable` with a stand-in iproxy, started and
  stopped three times: it answers, is gone after each stop, and bash prints no "Terminated" notice. 13 of
  the cases fail with the previous `setup/lib.sh`.
- Verified builds (in `setup/test_setup.sh`, on a stub branch `421v` whose bootstrap has `--quick` and
  `--reuse-build` and writes translated binaries, and on `313`; changes reach the clone through the
  origin and setup's git pull): the first full pass writes a record (valid JSON, the commit, device,
  version, every binary's SHA-1 including a name with a space, the emulator test's counts, the static
  results and the tool versions); the same answers again reuse it without the bootstrap, also in a dry
  run; `--rebuild`; `--quick` for the bootstrap is a first for those answers and writes nothing; a
  replaced payload and a git pull with the same binaries run only the static checks and keep the
  emulator test's date and commit; a git pull that changes a binary runs the emulator test as well,
  with `--reuse-build`; binaries back to an earlier known-good set skip it again; Legacy iOS Kit without
  the hooks; `--reuse-build` left out after a translator change and kept after a documentation change;
  another device; local changes; a failed run removing only that commit's records; 3.1.3 reused, then
  run in full after a git pull. Sharing: asked after a new record (default no); yes runs the upload
  script, which shows the scrubbed record (no local path, user or computer name) and asks again; not
  asked after a reuse, a failure, with `--yes`, or for a record shared before; `--upload-records --yes`
  with `gh` not logged in sends nothing and setup still succeeds; `--upload-records` in a dry run.
  159 cases pass with macOS's bash 3.2 (2026-12-12).
- `setup/test_upload_records.sh` (52 checks, no GitHub): a record seeded with a home path, a user and
  computer name, an e-mail and IP address, an ECID in hexadecimal and in decimal, a UDID and a serial
  number comes out with none of them and with every kept field right; `--dry-run` writes the file where
  the pull request would put it; a record whose binary path holds the user's name is left out;
  `--compare` against a fixture database (the same, different, no data yet, an unreadable file); and,
  with a stub `gh` and local stand-ins for the public repository and the fork, the upload asks first,
  sends nothing on no or without a logged-in `gh`, commits only to a new branch of the fork as the
  login's noreply address, opens the pull request against the public repository, leaves that
  repository untouched, marks the record and does not offer it again, and does not send a record
  already in the database.

- `setup/test_setup.sh` builds a throw-away origin with `main`, `313`, `421`, `BSI-Legacy` and
  `vot2g-piezo` (stub
  bootstraps and install scripts that record how they are called) plus `313old` and `421old` as the
  public branches were before setup, `BSIold` (Braille Screen Input without `--device`), `313fb` and
  `421fb` (`313` and `421` with `--triple-click` and `--voiceover-on`), and a stub
  Legacy iOS Kit. It drives setup through every path with answers on
  standard input and with options: no device; each of the four devices detected in normal mode on each
  of its versions, with and without SSH; a device on another version (4.1); a device that is not one of
  the four (iPhone 3GS); recovery and DFU mode, including the S5L8900 case; answering no to the detected
  device; invalid and missing answers; the read-back answered no; every option given with nothing read;
  every bad option; every addition defaulting to no (Return, end of input and `--yes`); Braille Screen
  Input routed to `BSI-Legacy` by answer and by option, refused on 4.2.1, without that branch, and for an
  iPod touch on a branch without `--device`; `--firmwarePath` routing, wrong device and unknown files;
  the old branches; and real (not dry) runs that create and reuse worktrees, set up a second and third
  device from the same clone (`313`, `421` and `BSI-Legacy` side by side, each keeping its payload, the
  main checkout clean and on `main`), share one firmware folder, call the bootstraps, install on top, fail part-way,
  lose the device after an install, and refuse a restore or jailbreak without a keyboard; the first-boot
  settings asked, defaulted by `--yes`, taken from options, passed on 3.1.3 and 4.2.1, never asked or
  passed on a branch without them, refused there when yes, and refused after Braille Screen Input moves
  the build to a branch without them. With
  `--ipsw-dir` pointing at real IPSWs it also checks two by SHA-1. 69 cases pass with macOS's bash 3.2
  (2026-12-01; no other bash is installed on the test Mac). shellcheck was clean on the first version
  (vot2g-setup); it was not installed for the BSI-Legacy change.
- 2026-12-11, the first-boot settings: 90 cases pass with macOS's bash 3.2 (78 before; 11 of the 12 new
  cases fail with the previous setup.sh, the twelfth checks that a branch without the options is
  unaffected). No other bash and no shellcheck on the test Mac.
- 2026-12-12, the stash install always offered: 136 cases pass with macOS's bash 3.2 (131 before). The
  first case below now answers the new stash question; the new ones: with room for both, the stash
  install is asked about with Return as no (the ordinary install is used) and with yes (`--stash` is
  passed); `--install on-top` runs one check and asks nothing about the stash install; when the stash
  install does not fit, or its check fails, the ordinary install is still offered and the stash question
  is not asked. The jailbreak route's question (now Return is yes when only the stash install fits)
  needs Legacy iOS Kit's menus at a terminal, so it is not covered by these tests.
- 2026-12-12, SSH on every target, the room check and the stash install: 131 cases pass with macOS's
  bash 3.2 (116 before). The new ones: a jailbroken iPhone 3G on 4.2.1 whose `ideviceinfo` has no
  ProductType (only HardwareModel N82AP) gets the room check and the install on top, in a real and a dry
  run; too little room offers the stash install and installs with `--stash`; too little even for that
  offers only the restore; `--install on-top` is refused then, listing `stash`; `--stash` and `--install
  stash` pass `--stash` through, with one check; `--stash` is refused with `--install ipsw`, and stops on a
  branch whose `live_install.sh` lacks it; a branch without `--check-space` installs on top as before; a
  failed check offers no install on top; no device readable but SSH answering installs on top, and
  installs nothing when the check fails; another iOS version answering SSH is reported; and the iPhone 3G
  on 4.2.1 without SSH is told about OpenSSH. The stub `live_install.sh` answers `--check-space` with
  `TEST_ROOM_RC` and, with `--stash`, `TEST_STASH_ROOM_RC`; `421nostash` is a 421 whose
  `live_install.sh` has neither option. All 116 earlier cases pass unchanged.
- 2026-12-11, `--install ipsw` and the first-boot check after a restore: 116 cases pass with macOS's
  bash 3.2 (90 before). 22 of the 26 new cases fail with the previous setup.sh; the other four check that
  the after-restore step is not taken where it must not be (both settings no, restore declined, install
  on top, a branch without the settings). A restore and the IPSW both need a terminal for Legacy iOS
  Kit's menus, so their after-steps (`firstboot_after_restore`, `find_custom_ipsw`,
  `describe_custom_ipsw` in `setup/lib.sh`) are also run directly, with the fake device, the fake SSH
  check and an `sshpass` stub: the job's report, exit statuses 1, 2, 127, 255 and others, a device that
  never answers, another device or none, and IPSW names with and without activation records, baseband
  and hacktivation. The previous and the new setup.sh, in 29 situations without the new features
  (dry runs and real runs against the stubs, `--help` and a bad option included), print the same and
  call the same commands, except that the install question has one more choice at its end, the messages
  listing the possible `--install` values name `ipsw`, and `--help` describes the two additions.
- `scripts/vot2g/test_restore_hooks.sh`: all earlier cases plus the new target checks pass.
- Dry runs of `bootstrap.sh --device iPod2,1` and `bootstrap_421.sh --device iPhone1,2` and `iPod2,1`.
- With real firmware (the IPSWs already on the test Mac, Legacy iOS Kit's universal dmg and hfsplus,
  run natively): `firmware.sh --target-only --target iPod1,1` extracted M68AP, N45AP and N72AP plists
  byte-identical to the votdiff copies, and `payload.py --device iPod1,1 --target-rootfs` on them made a
  payload whose N45AP has `"accessibility" => true` and no Phone, Messages or Voice Memos bundles.
  `firmware_421.sh` reproduced the votdiff extractions: iPod touch 3G 3,318 files and iPhone 3GS 3,529
  files with no differences (`diff -rq`), their shared caches and all eight decached libraries
  byte-identical (`cmp`); and the iPod touch 2G's whole 4.2.1 volume (21,963 entries) matches votdiff's listing except `/.file` (unreadable there too), with no file differing or missing (`diff -rq`; only symlinks into the shared cache and directory loops, the same in both) and the armv6 shared cache byte-identical. (`hdiutil attach` prints a deprecation warning on this macOS but works.)
- The 4.2.1 payload tar command on the existing iPhone 3G build tree: 2,276 files, all root and wheel,
  the same count as the build's manifest lists as staged.

## What is not tested

- Anything on a device: detection with real `ideviceinfo`/`irecovery`, the SSH check through `iproxy`,
  the live install, Legacy iOS Kit's jailbreak and every restore, and the first-boot check over SSH after
  a restore. Legacy iOS Kit's Create Custom IPSW with `--no-device --vot2g` has not been run at all (its
  code was read: `main` mode `custom-ipsw`, `menu_restore ipsw`, `menu_ipsw`, `ipsw_preference_set`,
  `ipsw_custom_set`, `restore_deviceprepare`, which returns before touching a device in that mode), nor
  has a restore that reuses an IPSW made that way. For the iPod touch 2nd generation on 3.1.3, Legacy iOS
  Kit without a device makes the new-bootrom kind of IPSW (no O in the name); an old-bootrom iPod restored
  with a device connected gets an O IPSW of its own, so it would not reuse it. Only the iPhone 2G and first generation
  iPod touch (including Piezo Earcons) on 3.1.3 have been installed on hardware, and the iPod touch 2nd
  generation on 4.2.1 with the stash install on top (by hand, not through setup); VoiceOver has also run
  on an iPhone 3G on 4.2.1 (CHANGELOG, 2026-12-11). The other device and version combinations have never
  been installed.
- Linux (detection there may need Legacy iOS Kit's own usbmuxd), and bash 4 or 5.
- Full non-dry runs of the bootstraps with `--device` other than the iPhone 2G, and of `bootstrap_421.sh`
  (download, decompile about 17 minutes, build about 5, verify); the decompile, build and checks were
  not rerun from the new extraction.
- Whether the 512 MiB first-grow limit, or another, applies to the iPod touch images. Their 3.1.3 root
  filesystems are full, with a 512 MiB allocation bitmap like the iPhones' (read from the volume
  headers), so it probably does; setup prints their first grow but refuses nothing.
- A two-stage restore on a device: the second stage's `live_install.sh` run right after a restore, and
  `--add-languages`.
- Whether iOS 4.2.1's Settings on the iPhone 3G and iPod touch 2G shows VoiceOver once installed
  (docs/armv6-421.md, "What only hardware can tell").
