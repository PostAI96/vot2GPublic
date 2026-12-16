#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of live_install.sh's EXPERIMENTAL --stash (and that without --stash nothing changed). No
# device: ssh and scp are replaced by stubs that act on a folder standing in for the phone's / (its
# paths are rewritten into that folder), and launchctl and killall by stubs that only record.
#
#   scripts/vot2g/test_live_install_stash.sh [-v]
#
# Checks: without --stash, the output and every command sent are the same as the committed
# live_install.sh's (git HEAD), in a dry run and in a stubbed real run, and its / margin stays 20 MiB;
# --force-system-partition drops only that 20 MiB (with room between the payload and the payload plus
# 20 MiB, refused without it and installed with it, --check-space alike), still refuses less room than
# the payload itself, and changes nothing with --stash;
# the commands the phone runs are asked for up front (a missing one stops the install before anything
# changes), none of them is wc, and the phone-side scripts check for theirs;
# stash_plan.py picks the right folders (absent with a present parent, coarsest, not below 16 KB, not
# holding a launchd or device plist, an earlier stash link again, unknown paths left alone) and the
# right files (absent, straight in a folder the phone has, 16 KB or more, not a launchd or device
# plist nor a library straight in /usr/lib; never a file that replaces the phone's; an earlier file
# link again) and its space
# arithmetic; root.tar and stash.tar keep every member's owner, group and mode; the stubbed --stash
# install unpacks, makes folder and file links, backs up and replaces as planned, keeps modes, refuses
# too little room on / (what stays there plus 256 KB) or /var with the exact numbers, runs again over
# itself (merging the undo, file links included); its undo script leaves the stand-in / as it was
# (only the empty /var/stash, the backups and the uploaded lists remain), touching nothing under
# /var/mobile; and a phone shaped like Stephen's iPod touch 2G (a payload laid out like the 4.2.1 one,
# 1,788 KB free on /) passes the / check with --stash and is refused without it; --check-space
# (steps 1 and 2 only) exits 0 with room, 3 without, 1 for a wrong device or a missing command, and
# changes nothing; and an original iPhone on 3.1.3 (no VoiceOver in its firmware: VoiceOverTouch.app,
# AccessibilityBundles and VoiceServices.framework each one folder link) installs and undoes cleanly.
# Optional: VOT2G_STASH_REAL_TAR=<payload tar> VOT2G_STASH_REAL_LISTING=<rootfs_listing.txt> prints the
# plan for a real payload against a real firmware listing. VOT2G_TEST_KEEP=1 keeps the temporary folder.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-stash-test.XXXXXX")" && pwd -P)"
[[ ${VOT2G_TEST_KEEP:-0} == 1 ]] && echo "keeping $T" || trap 'rm -rf "${T:?}"' EXIT
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
check() { local d="$1"; shift; if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
same() { # <description> <file a> <file b>
    if cmp -s "$2" "$3"; then pass "$1"; else fail "$1"; diff "$2" "$3" | head -20; fi
}
PY="python3 -I -B"
mode() { stat -f %Lp "$1" 2>/dev/null || stat -c %a "$1"; }

# Two copies of the scripts, the committed live_install.sh and this one, each in its own repository
# folder (VOT2G_REPO follows lib.sh's location, so build/ and backups/ land in the copy).
for v in old new; do mkdir -p "$T/$v/scripts/vot2g"; cp "$HERE/lib.sh" "$HERE/stash_plan.py" "$T/$v/scripts/vot2g/"; done
cp "$HERE/live_install.sh" "$T/new/scripts/vot2g/"
git -C "$REPO" show HEAD:scripts/vot2g/live_install.sh > "$T/old/scripts/vot2g/live_install.sh" \
    || { echo "FAIL: no committed live_install.sh to compare with"; exit 1; }
[[ -n ${VOT2G_TEST_OLD_LIVE:-} ]] && cp "$VOT2G_TEST_OLD_LIVE" "$T/old/scripts/vot2g/live_install.sh"

# ---- stubs -----------------------------------------------------------------------------------------
mkdir -p "$T/bin"
cat > "$T/bin/ssh" <<'EOF'
#!/usr/bin/env bash
# stub ssh: the last argument is the command; paths on the phone are rewritten into $FAKE.
cmd="${!#}"; echo "ssh $cmd" >> "$STUB_LOG"
case "$cmd" in
    'uname -a') echo "Darwin iPod 10.4.0 Darwin Kernel Version 10.4.0: root:xnu-1504.58.28~3/RELEASE_ARM_S5L8720X ${STUB_MODEL:-N72AP}"; exit 0 ;;
    *ProductBuildVersion*) printf '\t<key>ProductBuildVersion</key>\n\t<string>%s</string>\n' "${STUB_BUILD:-8C148}"; exit 0 ;;
    *'command -v $c '*) if [ -n "${STUB_MISSING:-}" ]; then printf '%s ' $STUB_MISSING; exit 0; fi ;;   # a phone that lacks these commands
    'df -k /') printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk0s1 600000 1 %s 99%% /\n' "$FREE_ROOT"; exit 0 ;;
    'df -k /private/var') printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk0s2 8000000 1 %s 50%% /private/var\n' "$FREE_VAR"; exit 0 ;;
    'df -k / /private/var') printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk0s1 600000 1 %s 99%% /\n/dev/disk0s2 8000000 1 %s 50%% /private/var\n' "$FREE_ROOT" "$FREE_VAR"; exit 0 ;;
esac
cmd="${cmd//\/var\//$FAKE/var/}"; cmd="${cmd//\/System\//$FAKE/System/}"; cmd="${cmd//cd \/ /cd $FAKE/ }"
cmd="${cmd//chown root:wheel/: }"
exec sh -c "$cmd"
EOF
cat > "$T/bin/scp" <<'EOF'
#!/usr/bin/env bash
# stub scp: uploads go to $FAKE/<path>; the stash scripts get their R/S/B lines pointed into $FAKE.
src="${@: -2:1}"; dst="${!#}"; echo "scp ${src/#*:/phone:} ${dst/#*:/phone:}" >> "$STUB_LOG"
if [[ $dst == *:* ]]; then
    d="$FAKE${dst#*:}"; cp "$src" "$d" || exit 1
    case "$d" in *.sh) sed -i.bak -e "s|^R=''\$|R='$FAKE'|" -e "s|^S='/var|S='$FAKE/var|" -e "s|^B='/var|B='$FAKE/var|" "$d" && rm -f "$d.bak" ;; esac
else
    cp "$FAKE${src#*:}" "$dst"
fi
EOF
printf '#!/bin/sh\necho "launchctl $*" >> "$STUB_LOG"\n[ "$1" = list ] && echo "-\t0\tcom.apple.voiced" && echo "-\t0\tcom.apple.VoiceOverTouch"\nexit 0\n' > "$T/bin/launchctl"
printf '#!/bin/sh\necho "killall $*" >> "$STUB_LOG"\nexit 0\n' > "$T/bin/killall"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/chown"   # (the stub ssh drops "chown root:wheel"; this one only answers command -v)
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" STUB_LOG FAKE FREE_ROOT FREE_VAR NO_COLOR=1
# never look for or start iproxy here (scripts/vot2g/test_live_install_ssh.sh tests that)
export VOT2G_NO_IPROXY=1 VOT2G_TEST_NO_HARDWARE=1

# ---- a synthetic payload and phone -----------------------------------------------------------------
# Payload folders (all root:wheel, folders 0755, files 0644, executables 0755):
#   PrivateFrameworks/Big.framework       absent, 104 KB              -> stashed
#   AccessibilityBundles/Mid.axbundle     absent, 24 KB               -> stashed
#   AccessibilityBundles/QuickTime Plugin.axbundle  absent, 32 KB, a space in the name -> stashed
#   AccessibilityBundles/Small.axbundle   absent, 4 KB (< 16)         -> stays on /
#   CoreServices/VoiceOverTouch.app       PRESENT: its absent Sounds (20 KB) -> stashed (a folder link);
#                                         its absent vot (30 KB) and edge.dat (exactly 16 KB) -> file links;
#                                         its absent small.dat (8 KB) stays; its Info.plist (20 KB) is the
#                                         phone's: replaced, stays, backed up, never stashed
#   CoreServices/SpringBoard.app/N72AP.plist  present: replaced, stays, backed up
#   CoreServices/SpringBoard.app/K48AP.plist  absent, 20 KB, a device plist -> stays
#   LaunchDaemons/com.apple.voiced.plist  absent, 1 KB, in a present folder -> stays
#   LaunchDaemons/com.apple.bigjob.plist  absent, 20 KB, a launchd plist -> stays
#   Odd (absent) holds LaunchDaemons/x.plist: Odd and Odd/LaunchDaemons stay, Odd/Data (40 KB) -> stashed,
#                                         Odd/big.bin (20 KB; its folder is new) stays
#   Foreign.bundle                        a symlink elsewhere (L)     -> left alone, stays in root.tar
#   Unasked.bundle                        PRESENT folder; in section 2 the phone does not answer about it
#                                         or its U (40 KB): treated as present, U stays; in section 4
#                                         it answers, and U is a file link
mk_payload() { # <out tar>
    $PY - "$1" <<'PYEOF'
import io, sys, tarfile
L = "System/Library/"
items = [("System", None), ("System/Library", None)]
for d in ["PrivateFrameworks", "AccessibilityBundles", "CoreServices", "LaunchDaemons"]:
    items.append((L + d, None))
def f(p, kb, mode=0o644): items.append((L + p, (kb, mode)))
def d(p): items.append((L + p, None))
d("PrivateFrameworks/Big.framework"); f("PrivateFrameworks/Big.framework/Big", 64, 0o755)
d("PrivateFrameworks/Big.framework/Resources"); f("PrivateFrameworks/Big.framework/Resources/a", 40)
d("AccessibilityBundles/Mid.axbundle"); f("AccessibilityBundles/Mid.axbundle/Mid", 20, 0o755)
d("AccessibilityBundles/Mid.axbundle/en.lproj"); f("AccessibilityBundles/Mid.axbundle/en.lproj/A.strings", 1)
d("AccessibilityBundles/QuickTime Plugin.axbundle"); f("AccessibilityBundles/QuickTime Plugin.axbundle/QT", 32, 0o755)
d("AccessibilityBundles/Small.axbundle"); f("AccessibilityBundles/Small.axbundle/Small", 4, 0o755)
d("CoreServices/VoiceOverTouch.app"); f("CoreServices/VoiceOverTouch.app/vot", 30, 0o755)
f("CoreServices/VoiceOverTouch.app/edge.dat", 16); f("CoreServices/VoiceOverTouch.app/small.dat", 8)
f("CoreServices/VoiceOverTouch.app/Info.plist", 20)
d("CoreServices/VoiceOverTouch.app/Sounds"); f("CoreServices/VoiceOverTouch.app/Sounds/a.aiff", 10); f("CoreServices/VoiceOverTouch.app/Sounds/b.aiff", 10)
d("CoreServices/SpringBoard.app"); f("CoreServices/SpringBoard.app/N72AP.plist", 2); f("CoreServices/SpringBoard.app/K48AP.plist", 20)
f("LaunchDaemons/com.apple.voiced.plist", 1); f("LaunchDaemons/com.apple.bigjob.plist", 20)
d("Odd"); d("Odd/LaunchDaemons"); f("Odd/LaunchDaemons/x.plist", 1); d("Odd/Data"); f("Odd/Data/blob", 40); f("Odd/big.bin", 20)
d("Foreign.bundle"); f("Foreign.bundle/F", 40)
d("Unasked.bundle"); f("Unasked.bundle/U", 40)
with tarfile.open(sys.argv[1], "w", format=tarfile.GNU_FORMAT) as t:
    for i, (p, spec) in enumerate(items):
        ti = tarfile.TarInfo(p); ti.uid = ti.gid = 0; ti.uname, ti.gname = "root", "wheel"; ti.mtime = 1700000000
        if spec is None:
            ti.type = tarfile.DIRTYPE; ti.mode = 0o755; t.addfile(ti)
        else:
            kb, ti.mode = spec; data = bytes([65 + i % 26]) * (kb * 1024 - 7)
            ti.size = len(data); t.addfile(ti, io.BytesIO(data))
PYEOF
}
mk_phone() { # <folder> [foreign]: the stand-in phone, before any install (foreign: with a symlink elsewhere,
             # for the plan only: this computer's bsdtar will not unpack through it, the phone's GNU tar would)
    local R="$1" L="$1/System/Library"
    mkdir -p "$L/PrivateFrameworks/Apple.framework" "$L/AccessibilityBundles/Game Center.axbundle" \
        "$L/CoreServices/VoiceOverTouch.app/VOTPhonetics" "$L/CoreServices/SpringBoard.app" "$L/LaunchDaemons" \
        "$R/var/tmp" "$R/var/root" "$R/var/mobile/Library/Preferences" "$R/elsewhere/F" "$L/Unasked.bundle"
    echo apple > "$L/PrivateFrameworks/Apple.framework/Apple"
    echo stock-plist > "$L/CoreServices/SpringBoard.app/N72AP.plist"
    echo stock-info > "$L/CoreServices/VoiceOverTouch.app/Info.plist"
    echo keep-me > "$R/var/mobile/Library/Preferences/com.apple.Accessibility.plist"
    [[ ${2:-} == foreign ]] && ln -s "$R/elsewhere/F" "$L/Foreign.bundle"
    return 0
}
snapshot() { # <root> -> sorted listing with types, modes and content hashes, excluding the install's own bookkeeping
    (cd "$1" && find . \( -path ./var/tmp -o -path ./var/root -o -path ./var/stash \) -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
        if [[ -L $p ]]; then echo "L $p -> $(readlink "$p")"
        elif [[ -d $p ]]; then echo "d $p"
        else echo "f $p $(stat -f %Lp "$p" 2>/dev/null || stat -c %a "$p") $(cksum < "$p")"; fi
    done)
}
PAYLOAD="$T/payload.tar"; mk_payload "$PAYLOAD"
norm() { sed -E -e 's/[0-9]{8}-[0-9]{6}/STAMP/g' -e "s|$T/[a-z]*|T|g" -e 's|vot2g-stash\.[A-Za-z0-9]{6}|vot2g-stash.X|g'; }

# ---- 1. without --stash: the same as the committed script ---------------------------------------------
for args in "--dry-run" "--dry-run --tar $PAYLOAD --device iPod2,1 --os 4.2.1 --respring" \
            "--dry-run --tar $PAYLOAD --device iPhone1,2 --os 4.2.1 --port 2223" "--device iPod2,1 --os 3.1.3" "--bogus"; do
    for v in old new; do
        # shellcheck disable=SC2086
        VOT2G_SSH_WRAP="sshpass -e" bash "$T/$v/scripts/vot2g/live_install.sh" $args > "$T/dry_$v.out" 2>&1; echo "rc=$?" >> "$T/dry_$v.out"
        norm < "$T/dry_$v.out" > "$T/dry_$v.norm"
    done
    same "no --stash, $args: output identical to the committed script" "$T/dry_old.norm" "$T/dry_new.norm"
done
for v in old new; do
    FAKE="$T/phone_$v"; STUB_LOG="$T/log_$v"; FREE_ROOT=900000; FREE_VAR=900000; : > "$STUB_LOG"; mk_phone "$FAKE"
    bash "$T/$v/scripts/vot2g/live_install.sh" --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/real_$v.out" 2>&1
    echo "rc=$?" >> "$T/real_$v.out"; norm < "$T/real_$v.out" > "$T/real_$v.norm"; norm < "$STUB_LOG" > "$T/log_$v.norm"
    snapshot "$FAKE" | norm > "$T/snap_$v"
done
same "no --stash, stubbed real run: output identical" "$T/real_old.norm" "$T/real_new.norm"
same "no --stash, stubbed real run: every ssh/scp/launchctl command identical" "$T/log_old.norm" "$T/log_new.norm"
same "no --stash, stubbed real run: the phone ends up identical" "$T/snap_old" "$T/snap_new"
check "no --stash: no stash folder" test ! -e "$T/phone_new/var/stash"
FAKE="$T/phone_margin"; STUB_LOG="$T/log_margin"; : > "$STUB_LOG"; mk_phone "$FAKE"; FREE_ROOT=1788; FREE_VAR=999999
bash "$T/new/scripts/vot2g/live_install.sh" --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 > "$T/margin.out" 2>&1
check "no --stash: the margin on / is still 20 MiB (need the tar's size plus 20480 KB)" \
    grep -q "only 1788 KB free on /, need $(( $(wc -c < "$PAYLOAD") / 1024 + 20480 )) KB\. Restore with" "$T/margin.out"

# ---- 1b. the commands the phone runs: checked up front, and no wc ----------------------------------------
FAKE="$T/phone_cmds"; STUB_LOG="$T/log_cmds"; : > "$STUB_LOG"; mk_phone "$FAKE"; FREE_ROOT=900000; FREE_VAR=900000
STUB_MISSING="readlink chown" bash "$T/new/scripts/vot2g/live_install.sh" --stash --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 > "$T/cmds.out" 2>&1
check "a phone without readlink and chown: --stash stops, naming them" grep -q 'STOPPED: the device lacks commands this install runs: readlink chown\. A jailbreak with Legacy iOS Kit has them all' "$T/cmds.out"
check "a phone without readlink and chown: nothing changed (no stash, no backup, no upload)" \
    bash -c "test ! -e '$FAKE/var/stash' && ! ls '$FAKE'/var/root/vot2g-backup-*.tar && test ! -e '$FAKE/var/tmp/vot2g_paths.txt'"
STUB_LOG="$T/log_cmds2"; : > "$STUB_LOG"; STUB_MISSING="killall" bash "$T/new/scripts/vot2g/live_install.sh" --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/cmds2.out" 2>&1
check "a phone without killall: --respring stops before the space check" bash -c "grep -q 'lacks commands this install runs: killall' '$T/cmds2.out' && ! grep -q 'df -k' '$STUB_LOG'"
check "the command check asks for tar grep df rm launchctl scp killall, and the stash ones only with --stash" \
    bash -c "grep -q 'for c in tar grep df rm launchctl scp killall; do command -v' '$STUB_LOG' && ! grep -q 'readlink' '$STUB_LOG'"
check "the command check asks for the stash ones with --stash" grep -q 'for c in tar grep df rm launchctl scp sh readlink ln mkdir chown chmod rmdir; do' "$T/log_cmds"
FAKE="$T/phone_cmds"; STUB_LOG="$T/log_cmds3"; : > "$STUB_LOG"
bash "$T/new/scripts/vot2g/live_install.sh" --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 > "$T/cmds3.out" 2>&1
check "no wc in any command sent to the phone" bash -c "! grep -qw wc '$STUB_LOG'"
check "the backup still says how many files it backed up (counted in the shell)" grep -q '^backed up 2 files$' "$T/cmds3.out"

# ---- 1c. --force-system-partition: room for the payload alone, without the 20 MiB cushion ----------------
# Free space between the payload and the payload plus 20 MiB (as on Stephen's iPhone 2G with VOT2G already
# on it: 29,400 KB free, 31,180 KB needed): refused without the flag, installs with it; with less room than
# the payload itself it is still refused.
PKB=$(( $(wc -c < "$PAYLOAD") / 1024 )); MID=$(( PKB + 10000 ))
force_run() { # <phone folder> <free on /> <args...>: a stubbed run on that phone; output in <folder>.out, FORCE_RC
    FAKE="$1"; FREE_ROOT="$2"; FREE_VAR=900000; shift 2; STUB_LOG="$FAKE.log"; : > "$STUB_LOG"; [[ -d $FAKE ]] || mk_phone "$FAKE"
    bash "$T/new/scripts/vot2g/live_install.sh" --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 "$@" > "$FAKE.out" 2>&1; FORCE_RC=$?
}
force_run "$T/phone_f_a" "$MID"
check "(a) no flag, $MID KB free (the payload's $PKB KB + 10000): refused, need the payload plus 20480 KB" \
    grep -q "only $MID KB free on /, need $(( PKB + 20480 )) KB\. Restore with" "$T/phone_f_a.out"
check "(a) no flag: nothing installed" test ! -e "$T/phone_f_a/System/Library/CoreServices/VoiceOverTouch.app/vot"
force_run "$T/phone_f_a" "$MID" --check-space
check "(a) no flag, --check-space: exit 3, NO ROOM with the 20 MiB" \
    bash -c "test '$FORCE_RC' = 3 && grep -q '^NO ROOM: only $MID KB free on /, need $(( PKB + 20480 )) KB\. Restore with' '$T/phone_f_a.out'"
force_run "$T/phone_f_b" "$MID" --force-system-partition --respring
check "(b) the flag, the same free space: step 2 needs the payload alone" \
    grep -qF "2. Space on the system partition (need $PKB KB: the payload alone, --force-system-partition)" "$T/phone_f_b.out"
check "(b) the flag: passes the space step" grep -q "OK: $MID KB free\$" "$T/phone_f_b.out"
check "(b) the flag: warns that the 20 MiB is skipped, and what would be left if every file were new" \
    grep -qF "WARNING: --force-system-partition: the 20 MiB cushion on / is skipped. $MID KB free, the payload is $PKB KB: if every file in it were new, 10000 KB would be left on /" "$T/phone_f_b.out"
check "(b) the flag: the install finishes" \
    bash -c "test '$FORCE_RC' = 0 && grep -q 'LIVE INSTALL DONE' '$T/phone_f_b.out' && test -f '$T/phone_f_b/System/Library/CoreServices/VoiceOverTouch.app/vot'"
force_run "$T/phone_f_bc" "$MID" --force-system-partition --check-space
check "(b) the flag, --check-space: exit 0, room for an install on top with it" \
    bash -c "test '$FORCE_RC' = 0 && grep -q '^SPACE CHECK DONE: there is room for an install on top with --force-system-partition (no 20 MiB cushion)\. Nothing was installed\.\$' '$T/phone_f_bc.out'"
check "(b) the flag, --check-space: nothing installed or backed up" \
    bash -c "test ! -e '$T/phone_f_bc/System/Library/CoreServices/VoiceOverTouch.app/vot' && ! ls '$T'/phone_f_bc/var/root/vot2g-backup-*.tar"
force_run "$T/phone_f_c" "$PKB" --force-system-partition
check "(c) the flag, only the payload's size free ($PKB KB): still refused" \
    grep -q "only $PKB KB free on /, need $PKB KB even with --force-system-partition (the payload alone" "$T/phone_f_c.out"
check "(c) the flag: nothing installed, no backup" \
    bash -c "test ! -e '$T/phone_f_c/System/Library/CoreServices/VoiceOverTouch.app/vot' && ! ls '$T'/phone_f_c/var/root/vot2g-backup-*.tar"
force_run "$T/phone_f_c" $(( PKB - 100 )) --force-system-partition --check-space
check "(c) the flag, --check-space with less than the payload: exit 3" \
    bash -c "test '$FORCE_RC' = 3 && grep -q '^NO ROOM: only $(( PKB - 100 )) KB free on /, need $PKB KB even with --force-system-partition' '$T/phone_f_c.out'"
bash "$T/new/scripts/vot2g/live_install.sh" --dry-run --force-system-partition --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 > "$T/f_dry.out" 2>&1
check "dry run with the flag: needs the payload alone, and warns" \
    bash -c "grep -q 'need $PKB KB: the payload alone' '$T/f_dry.out' && grep -q 'WARNING: --force-system-partition: the 20 MiB cushion on / is skipped (need only the payload' '$T/f_dry.out'"

# ---- 2. stash_plan.py ---------------------------------------------------------------------------------
FAKE="$T/phone_plan"; mk_phone "$FAKE" foreign
$PY "$HERE/stash_plan.py" list "$PAYLOAD" > "$T/paths.txt"
$PY "$HERE/stash_plan.py" status-script --root "$FAKE" > "$T/status.sh"
sh "$T/status.sh" "$T/paths.txt" | grep -v ' System/Library/Unasked.bundle' > "$T/status.txt"
check "status: a present folder is d" grep -qx 'd System/Library/CoreServices/VoiceOverTouch.app' "$T/status.txt"
check "status: a present file is f" grep -qx 'f System/Library/CoreServices/SpringBoard.app/N72AP.plist' "$T/status.txt"
check "status: an absent folder is -" grep -qx -- '- System/Library/PrivateFrameworks/Big.framework' "$T/status.txt"
check "status: a foreign symlink is L" grep -qx 'L System/Library/Foreign.bundle' "$T/status.txt"
$PY "$HERE/stash_plan.py" plan --tar "$PAYLOAD" --status "$T/status.txt" --out "$T/plan" --backup /var/root/b.tar > "$T/plan.env"
grep '^stash .* KB  ' "$T/plan/plan.txt" | grep -v '  (a file)$' | sed 's/^stash *[0-9]* KB  //' > "$T/roots.got"
printf '%s\n' /System/Library/AccessibilityBundles/Mid.axbundle "/System/Library/AccessibilityBundles/QuickTime Plugin.axbundle" \
    /System/Library/CoreServices/VoiceOverTouch.app/Sounds /System/Library/Odd/Data /System/Library/PrivateFrameworks/Big.framework > "$T/roots.want"
LC_ALL=C sort -o "$T/roots.got" "$T/roots.got"
same "plan: stashes exactly the five absent folders of 16 KB or more, not Odd (it holds a launchd plist)" "$T/roots.want" "$T/roots.got"
grep '^stash .* KB  .*  (a file)$' "$T/plan/plan.txt" | sed -e 's/^stash *[0-9]* KB  //' -e 's/  (a file)$//' > "$T/froots.got"
printf '%s\n' /System/Library/CoreServices/VoiceOverTouch.app/edge.dat /System/Library/CoreServices/VoiceOverTouch.app/vot > "$T/froots.want"
LC_ALL=C sort -o "$T/froots.got" "$T/froots.got"
same "plan: file links for exactly the new files of 16 KB or more in a folder the phone has (vot, edge.dat at 16 KB)" "$T/froots.want" "$T/froots.got"
check "plan: a new file under 16 KB in a folder the phone has stays on /" grep -qx 'keep  System/Library/CoreServices/VoiceOverTouch.app/small.dat' "$T/plan/plan.txt"
check "plan: a replaced file is never stashed, whatever its size (Info.plist, 20 KB)" \
    grep -qx "keep  System/Library/CoreServices/VoiceOverTouch.app/Info.plist  (replaces the phone's)" "$T/plan/plan.txt"
check "plan: a big new launchd plist stays a real file on /" grep -qx 'keep  System/Library/LaunchDaemons/com.apple.bigjob.plist' "$T/plan/plan.txt"
check "plan: a big new device plist stays a real file on /" grep -qx 'keep  System/Library/CoreServices/SpringBoard.app/K48AP.plist' "$T/plan/plan.txt"
check "plan: a big file in a NEW folder (Odd/big.bin) is not a file link" grep -qx 'keep  System/Library/Odd/big.bin' "$T/plan/plan.txt"
check "plan: a file the phone did not answer about stays (Unasked.bundle/U)" grep -qx 'keep  System/Library/Unasked.bundle/U' "$T/plan/plan.txt"
# sizes: every file is kb*1024-7 bytes, so kb blocks of 1 KB round up to ceil(kb/4)*4 KB
# root: N72AP 2->4, voiced.plist 1->4, Odd/LaunchDaemons/x.plist 1->4, Small 4->4, Foreign/F 40, Unasked/U 40, small.dat 8,
#       Info.plist 20, bigjob.plist 20, K48AP.plist 20, Odd/big.bin 20 = 184; + 7 links * 4 = 212
# stash: Big 64+40, Mid 20+4, QT 32, Sounds 12+12, Odd/Data 40 = 224 in folders; vot 30->32, edge.dat 16 = 48 in files; 272
check "plan: ROOT_KB=212 (what stays on /, block-rounded, plus 4 KB per folder or file link)" grep -qx ROOT_KB=212 "$T/plan.env"
check "plan: STASH_KB=272" grep -qx STASH_KB=272 "$T/plan.env"
check "plan: ROOTS=7, DIR_ROOTS=5, FILE_ROOTS=2" bash -c "grep -qx ROOTS=7 '$T/plan.env' && grep -qx DIR_ROOTS=5 '$T/plan.env' && grep -qx FILE_ROOTS=2 '$T/plan.env'"
check "plan: the unanswered path is counted" grep -qx UNKNOWN=2 "$T/plan.env"
check "plan: N72AP.plist and Info.plist are the replaced files" grep -qx REPLACED_FILES=2 "$T/plan.env"
check "plan: Unasked.bundle (no answer) is not stashed" bash -c "! grep -q Unasked '$T/roots.got' '$T/froots.got'"
check "plan: the stashed files are in stash.tar, not in root.tar" bash -c "tar -tf '$T/plan/stash.tar' | grep -qx System/Library/CoreServices/VoiceOverTouch.app/vot && ! tar -tf '$T/plan/root.tar' | grep -q 'VoiceOverTouch.app/vot\$'"
check "plan: Info.plist and small.dat are in root.tar, not in stash.tar" bash -c "tar -tf '$T/plan/root.tar' | grep -qx System/Library/CoreServices/VoiceOverTouch.app/Info.plist && tar -tf '$T/plan/root.tar' | grep -qx System/Library/CoreServices/VoiceOverTouch.app/small.dat && ! tar -tf '$T/plan/stash.tar' | grep -qE 'Info.plist|small.dat'"
$PY "$HERE/stash_plan.py" plan --tar "$PAYLOAD" --status "$T/status.txt" --out "$T/plan_k" --backup /var/root/b.tar --min-kb 33 > "$T/plan_k.env"
check "plan: --min-kb applies to files too (with 33, vot at 32 KB stays)" bash -c "grep -qx FILE_ROOTS=0 '$T/plan_k.env' && grep -qx 'keep  System/Library/CoreServices/VoiceOverTouch.app/vot' '$T/plan_k/plan.txt'"
$PY - "$PAYLOAD" "$T/plan/root.tar" "$T/plan/stash.tar" > "$T/tarcheck" <<'PYEOF'
import sys, tarfile, hashlib
def load(p):
    t = tarfile.open(p); out = {}
    for m in t.getmembers():
        h = hashlib.sha1(t.extractfile(m).read()).hexdigest() if m.isreg() else ""
        out[m.name.rstrip("/")] = (m.type, m.mode, m.uid, m.gid, m.uname, m.gname, m.size, m.mtime, h)
    return out
o, r, s = (load(p) for p in sys.argv[1:4])
bad = [n for n in o if (r.get(n) or s.get(n)) != o[n]]
both = [n for n in r if n in s and o[n][0] != tarfile.DIRTYPE]
extra = [n for n in list(r) + list(s) if n not in o]
owners = {v[2:6] for v in list(r.values()) + list(s.values())}
print("bad", len(bad), "both", len(both), "extra", len(extra), "owners", sorted(owners))
PYEOF
check "split tars: every member kept with its type, mode, owner, group, size, time and content; no file in both; nothing new" \
    grep -qx "bad 0 both 0 extra 0 owners \[(0, 0, 'root', 'wheel')\]" "$T/tarcheck"
check "links.sh: quotes a name with a space" grep -qF "link 'System/Library/AccessibilityBundles/QuickTime Plugin.axbundle' || exit 1" "$T/plan/links.sh"
check "links.sh: a file link for vot" grep -qxF "flink 'System/Library/CoreServices/VoiceOverTouch.app/vot' || exit 1" "$T/plan/links.sh"
undo_links() { sed -n "/VOT2G_LINKS'\$/,/^VOT2G_LINKS\$/p" "$1" | sed '1d;$d'; }
undo_links "$T/plan/undo.sh" > "$T/plan_links"
check "undo.sh: lists the file link with the links" grep -qx System/Library/CoreServices/VoiceOverTouch.app/vot "$T/plan_links"
check "status, links and undo scripts: no wc, and each checks first for the commands it needs" \
    bash -c "! grep -qw wc '$T/status.sh' '$T/plan/links.sh' '$T/plan/undo.sh' && grep -q 'command -v readlink' '$T/status.sh' && grep -q 'for c in readlink ln; do command -v' '$T/plan/links.sh' && grep -q 'for c in readlink rm rmdir tar; do command -v' '$T/plan/undo.sh'"
check "undo.sh: no command mentions /var/mobile" bash -c "! grep -v '^#' '$T/plan/undo.sh' | grep -q /var/mobile"
$PY "$HERE/stash_plan.py" plan --tar "$PAYLOAD" --status "$T/status.txt" --out "$T/plan_m" --backup /var/root/b.tar --stash-dir /var/mobile/x > /dev/null 2>&1
check "plan: refuses a stash folder under /var/mobile" test $? -ne 0
# an earlier stash link (l) is stashed again even when small
sed 's|^- System/Library/AccessibilityBundles/Small.axbundle$|l System/Library/AccessibilityBundles/Small.axbundle|' "$T/status.txt" > "$T/status_l.txt"
$PY "$HERE/stash_plan.py" plan --tar "$PAYLOAD" --status "$T/status_l.txt" --out "$T/plan_l" --backup /var/root/b.tar > "$T/plan_l.env"
check "plan: an earlier stash link is stashed again whatever its size" grep -q 'KB  /System/Library/AccessibilityBundles/Small.axbundle$' "$T/plan_l/plan.txt"
# an earlier file link (l) is stashed again even when small; one at a file that must stay real is refused
sed 's|^- System/Library/CoreServices/VoiceOverTouch.app/small.dat$|l System/Library/CoreServices/VoiceOverTouch.app/small.dat|' "$T/status.txt" > "$T/status_fl.txt"
$PY "$HERE/stash_plan.py" plan --tar "$PAYLOAD" --status "$T/status_fl.txt" --out "$T/plan_fl" --backup /var/root/b.tar > "$T/plan_fl.env"
check "plan: an earlier file link is stashed again whatever its size" grep -qx 'stash *8 KB  /System/Library/CoreServices/VoiceOverTouch.app/small.dat  (a file)' "$T/plan_fl/plan.txt"
sed 's|^- System/Library/LaunchDaemons/com.apple.bigjob.plist$|l System/Library/LaunchDaemons/com.apple.bigjob.plist|' "$T/status.txt" > "$T/status_kl.txt"
$PY "$HERE/stash_plan.py" plan --tar "$PAYLOAD" --status "$T/status_kl.txt" --out "$T/plan_kl" --backup /var/root/b.tar > /dev/null 2>&1
check "plan: refuses an earlier file link at a launchd plist" test $? -ne 0

# a new library straight in /usr/lib (libAccessibility.dylib in the 3.1.3 payload) stays a real file on /
$PY - "$T/lib.tar" <<'PYEOF'
import io, sys, tarfile
with tarfile.open(sys.argv[1], "w", format=tarfile.GNU_FORMAT) as t:
    for p in ("usr", "usr/lib"):
        ti = tarfile.TarInfo(p); ti.type = tarfile.DIRTYPE; ti.mode = 0o755; t.addfile(ti)
    data = b"L" * 40000; ti = tarfile.TarInfo("usr/lib/libAccessibility.dylib"); ti.size = len(data); ti.mode = 0o755
    t.addfile(ti, io.BytesIO(data))
PYEOF
printf 'd usr\nd usr/lib\n- usr/lib/libAccessibility.dylib\n' > "$T/lib_status.txt"
$PY "$HERE/stash_plan.py" plan --tar "$T/lib.tar" --status "$T/lib_status.txt" --out "$T/plan_lib" --backup /var/root/b.tar > "$T/plan_lib.env"
check "plan: a new 40 KB library straight in /usr/lib is never a file link" \
    bash -c "grep -qx ROOTS=0 '$T/plan_lib.env' && grep -qx 'keep  usr/lib/libAccessibility.dylib' '$T/plan_lib/plan.txt'"

# ---- 3. dry run with --stash ----------------------------------------------------------------------------
VOT2G_STASH_STATUS="$T/status.txt" bash "$T/new/scripts/vot2g/live_install.sh" --dry-run --stash --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/dry_stash.out" 2>&1
check "dry run --stash: exits 0" test $? = 0
check "dry run --stash: EXPERIMENTAL line" grep -q '^    EXPERIMENTAL --stash: 5 new folders and 2 new files, 272 KB, go to /var/stash/vot2g' "$T/dry_stash.out"
check "dry run --stash: lists the stashed files" grep -qx '      32 KB  /System/Library/CoreServices/VoiceOverTouch.app/vot  (a file)' "$T/dry_stash.out"
check "dry run --stash: the needs (212+256 on /; 272+larger upload+102400 on /var)" grep -q 'would need 468 KB free on / and' "$T/dry_stash.out"
check "dry run --stash: shows the file link commands" grep -qF "| flink 'System/Library/CoreServices/VoiceOverTouch.app/vot' || exit 1" "$T/dry_stash.out"
check "dry run --stash: shows the link commands" grep -qF "| link 'System/Library/PrivateFrameworks/Big.framework' || exit 1" "$T/dry_stash.out"
check "dry run --stash: unpacks the stash under /var/stash/vot2g" grep -qF 'cd\ /var/stash/vot2g\ \&\&\ tar\ -xpf\ /var/tmp/vot2g_stash.tar' "$T/dry_stash.out"
check "dry run --stash: final EXPERIMENTAL line with the undo" grep -q '^EXPERIMENTAL --stash: 5 new folders and 2 new files are in /var/stash/vot2g.*: sh /var/root/vot2g-undo.sh$' "$T/dry_stash.out"
bash "$T/new/scripts/vot2g/live_install.sh" --dry-run --stash > "$T/dry_stash_notar.out" 2>&1
check "dry run --stash without a tar: exits 0 and says the plan needs the phone" grep -q 'plan needs the phone' "$T/dry_stash_notar.out"

# ---- 4. stubbed real --stash install, its space checks, a second run, and the undo ------------------
# This phone has no Foreign.bundle, so that folder is absent and stashed too, and it answers about
# Unasked.bundle, so its U (40 KB, new, in a folder the phone has) is a file link: 6 folders (264 KB)
# and 3 files (vot 32, edge.dat 16, U 40: 88 KB) stashed, 352 KB; on /: N72AP 4, voiced.plist 4,
# x.plist 4, Small 4, small.dat 8, Info.plist 20, bigjob.plist 20, K48AP.plist 20, Odd/big.bin 20 =
# 104, + 9 links * 4 = 140 KB; so / needs 140 + 256 = 396 KB.
FAKE="$T/phone_stash"; STUB_LOG="$T/log_stash"; : > "$STUB_LOG"; mk_phone "$FAKE"; snapshot "$FAKE" > "$T/before"
run_stash() { bash "$T/new/scripts/vot2g/live_install.sh" --stash --tar "$PAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/stash.out" 2>&1; }
FREE_ROOT=396; FREE_VAR=999999; run_stash
check "--stash: / with exactly the need (140 + 256 = 396 KB) is refused" grep -q 'only 396 KB free on /, need 396 KB even with --stash (140 KB stays on /, plus 256 KB)' "$T/stash.out"
check "--stash: nothing changed after the refusal" test ! -e "$FAKE/var/stash"
# /var: the stash 352 + the larger upload + the backup (N72AP.plist 4, Info.plist 20) + 102400
FREE_ROOT=397; FREE_VAR=102776; run_stash
check "--stash: /var with the stash, the backup and 100 MiB but not the upload is refused" \
    grep -q 'only 102776 KB free on /var, --stash needs [0-9]* KB there (the stash 352 KB, the upload [1-9][0-9]* KB, the backup 24 KB, and 100 MiB kept free)' "$T/stash.out"
NEED_VAR=$(sed -n 's/.*--stash needs \([0-9]*\) KB there.*/\1/p' "$T/stash.out")
UPLOAD=$(sed -n 's/.*the upload \([0-9]*\) KB.*/\1/p' "$T/stash.out")
check "--stash: the /var need is 352 + $UPLOAD + 24 + 102400 (the 100 MiB margin on /var unchanged)" test "${NEED_VAR:-0}" = $((352 + ${UPLOAD:-0} + 24 + 102400))
check "--stash: nothing changed after the /var refusal" test ! -e "$FAKE/var/stash"
FREE_ROOT=397; FREE_VAR=$NEED_VAR; run_stash
check "--stash: /var with exactly the need is refused" grep -q "only $NEED_VAR KB free on /var" "$T/stash.out"
FREE_ROOT=397; FREE_VAR=$((NEED_VAR + 1)); run_stash
check "--stash: install exits 0 with one KB more than needed on each" grep -q 'LIVE INSTALL DONE' "$T/stash.out"
[[ $VERBOSE == 1 ]] && cat "$T/stash.out"
L="$FAKE/System/Library"; S="$FAKE/var/stash/vot2g/System/Library"
check "--stash: Big.framework is a symlink into the stash" test "$(readlink "$L/PrivateFrameworks/Big.framework")" = "$S/PrivateFrameworks/Big.framework"
check "--stash: the stashed executable is there, mode 755" test "$(mode "$S/PrivateFrameworks/Big.framework/Big")" = 755
check "--stash: a stashed plain file keeps mode 644" test "$(mode "$S/PrivateFrameworks/Big.framework/Resources/a")" = 644
check "--stash: the stash's folders are 755" test "$(mode "$S/PrivateFrameworks")" = 755
check "--stash: VoiceOverTouch.app (the phone's) is still a real folder" test -d "$L/CoreServices/VoiceOverTouch.app" -a ! -L "$L/CoreServices/VoiceOverTouch.app"
check "--stash: its new Sounds folder is linked" test -L "$L/CoreServices/VoiceOverTouch.app/Sounds"
check "--stash: vot is a file link into the stash" test "$(readlink "$L/CoreServices/VoiceOverTouch.app/vot")" = "$S/CoreServices/VoiceOverTouch.app/vot"
check "--stash: the stashed vot is a regular file, mode 755" test -f "$S/CoreServices/VoiceOverTouch.app/vot" -a ! -L "$S/CoreServices/VoiceOverTouch.app/vot" -a "$(mode "$S/CoreServices/VoiceOverTouch.app/vot")" = 755
check "--stash: vot read through its file link has the payload's content" bash -c "tar -xOf '$PAYLOAD' System/Library/CoreServices/VoiceOverTouch.app/vot | cmp -s - '$L/CoreServices/VoiceOverTouch.app/vot'"
check "--stash: Unasked.bundle (the phone's folder) is real, its new U is a file link" test ! -L "$L/Unasked.bundle" -a "$(readlink "$L/Unasked.bundle/U")" = "$FAKE/var/stash/vot2g/System/Library/Unasked.bundle/U"
check "--stash: small.dat (8 KB) is a real file on /" test -f "$L/CoreServices/VoiceOverTouch.app/small.dat" -a ! -L "$L/CoreServices/VoiceOverTouch.app/small.dat"
check "--stash: Info.plist (the phone's) is replaced in place, not linked" test ! -L "$L/CoreServices/VoiceOverTouch.app/Info.plist" -a "$(head -c 5 "$L/CoreServices/VoiceOverTouch.app/Info.plist")" != stock
check "--stash: the big launchd plist and the new device plist are real files on /" test -f "$L/LaunchDaemons/com.apple.bigjob.plist" -a ! -L "$L/LaunchDaemons/com.apple.bigjob.plist" -a -f "$L/CoreServices/SpringBoard.app/K48AP.plist" -a ! -L "$L/CoreServices/SpringBoard.app/K48AP.plist"
check "--stash: the only symlinks on / are the 9 folder and file links the plan made" test "$(find "$FAKE/System" -type l | wc -l | tr -d ' ')" = 9
check "--stash: the launchd plist is a real file on /" test -f "$L/LaunchDaemons/com.apple.voiced.plist" -a ! -L "$L/LaunchDaemons/com.apple.voiced.plist"
check "--stash: the device plist is replaced in place" test ! -L "$L/CoreServices/SpringBoard.app/N72AP.plist" -a "$(head -c 3 "$L/CoreServices/SpringBoard.app/N72AP.plist")" != sto
check "--stash: Small.axbundle (under 16 KB) is a real folder" test -d "$L/AccessibilityBundles/Small.axbundle" -a ! -L "$L/AccessibilityBundles/Small.axbundle"
check "--stash: Odd stays real, Odd/Data is linked" test ! -L "$L/Odd" -a -L "$L/Odd/Data" -a -f "$L/Odd/LaunchDaemons/x.plist"
check "--stash: the backup holds the device plist and Info.plist" bash -c "tar -tf '$FAKE'/var/root/vot2g-backup-*.tar | grep -qx System/Library/CoreServices/SpringBoard.app/N72AP.plist && tar -tf '$FAKE'/var/root/vot2g-backup-*.tar | grep -qx System/Library/CoreServices/VoiceOverTouch.app/Info.plist"
check "--stash: the undo script is on the phone and a copy on the computer" bash -c "test -f '$FAKE/var/root/vot2g-undo.sh' && ls '$T'/new/backups/phone/vot2g-backup-*.tar '$T'/new/backups/phone/vot2g-undo-*.sh"
check "--stash: the uploads are removed from /var/tmp" test ! -e "$FAKE/var/tmp/vot2g.tar" -a ! -e "$FAKE/var/tmp/vot2g_stash.tar"
check "--stash: the EXPERIMENTAL lines are printed" grep -q '^EXPERIMENTAL --stash: 6 new folders and 3 new files are in /var/stash/vot2g.*: sh /var/root/vot2g-undo.sh$' "$T/stash.out"
check "--stash: respring and the launchd loads were sent" bash -c "grep -q 'killall SpringBoard' '$STUB_LOG' && grep -q 'launchctl load' '$STUB_LOG'"
check "--stash: nothing under /var/mobile changed" test "$(cat "$FAKE/var/mobile/Library/Preferences/com.apple.Accessibility.plist")" = keep-me
# a second install over the first: the links are found again (l), the stash is refreshed, the undo merged
sleep 1; FREE_VAR=999999; run_stash
check "--stash again over --stash: exits 0" grep -q 'LIVE INSTALL DONE' "$T/stash.out"
check "--stash again: still linked" test "$(readlink "$L/PrivateFrameworks/Big.framework")" = "$S/PrivateFrameworks/Big.framework"
check "--stash again: vot is still a file link" test "$(readlink "$L/CoreServices/VoiceOverTouch.app/vot")" = "$S/CoreServices/VoiceOverTouch.app/vot"
LAST_PLAN="$(ls -d "$T"/new/build/ipsw/stash_* | tail -1)"
check "--stash again: the phone answered l for the file links" grep -qx 'l System/Library/CoreServices/VoiceOverTouch.app/vot' "$LAST_PLAN/status.txt"
check "--stash again: the plan stashed the three files again and merged the earlier undo" \
    bash -c "grep -qx MERGED_EARLIER_UNDO=1 '$LAST_PLAN/plan.env' && grep -qx FILE_ROOTS=3 '$LAST_PLAN/plan.env'"
undo_links "$FAKE/var/root/vot2g-undo.sh" > "$T/links_merged"
check "--stash again: the merged undo lists each of the 9 links once, the file links included" \
    test "$(wc -l < "$T/links_merged" | tr -d ' ')" = 9 -a "$(LC_ALL=C sort -u "$T/links_merged" | wc -l | tr -d ' ')" = 9 -a "$(grep -c -e 'VoiceOverTouch.app/vot$' -e 'Unasked.bundle/U$' -e 'edge.dat$' "$T/links_merged")" = 3
check "--stash again: vot is neither an added nor a replaced file in the merged undo" \
    bash -c "! sed -n '/VOT2G_ADDED_FILES.\$/,/^VOT2G_REPLACED\$/p' '$FAKE/var/root/vot2g-undo.sh' | grep -q 'VoiceOverTouch.app/vot\$'"
check "--stash again: two backups, the second holding the first install's vot" bash -c "test \$(ls '$FAKE'/var/root/vot2g-backup-*.tar | wc -l) = 2 && tar -tf \"\$(ls '$FAKE'/var/root/vot2g-backup-*.tar | tail -1)\" | grep -q VoiceOverTouch.app/vot"
check "--stash again: the undo still restores N72AP.plist from the FIRST backup" bash -c "grep -A3 VOT2G_REPLACED\\' '$FAKE/var/root/vot2g-undo.sh' | grep -q \"\$(ls '$FAKE'/var/root/vot2g-backup-*.tar | head -1 | sed 's|.*/var/root/|/var/root/|')\""
# the undo, over the two installs
: > "$STUB_LOG"; sh "$FAKE/var/root/vot2g-undo.sh" > "$T/undo.out" 2>&1
check "undo: says what it did" grep -q '^VOT2G removed: 9 links, 7 added files, the stash folder; 2 replaced files put back' "$T/undo.out"
check "undo: the file links are gone, and their stashed copies" test ! -e "$L/CoreServices/VoiceOverTouch.app/vot" -a ! -L "$L/CoreServices/VoiceOverTouch.app/vot" -a ! -L "$L/Unasked.bundle/U" -a ! -e "$S/CoreServices/VoiceOverTouch.app/vot"
check "undo: Info.plist is the phone's again" test "$(cat "$L/CoreServices/VoiceOverTouch.app/Info.plist")" = stock-info
check "undo: unloads the launchd job VOT2G added" grep -q 'launchctl unload .*com.apple.voiced.plist' "$STUB_LOG"
snapshot "$FAKE" > "$T/after"
same "undo: the stand-in phone is as before the first install (outside /var/tmp, /var/root, /var/stash)" "$T/before" "$T/after"
check "undo: the stash folder is gone" test ! -e "$FAKE/var/stash/vot2g"
check "undo: only the empty /var/stash is left there" test -d "$FAKE/var/stash" -a -z "$(ls -A "$FAKE/var/stash")"
check "undo: the undo script removed itself, the backups stay" bash -c "test ! -e '$FAKE/var/root/vot2g-undo.sh' && ls '$FAKE'/var/root/vot2g-backup-*.tar"
check "undo: the device plist is the stock one again" test "$(cat "$L/CoreServices/SpringBoard.app/N72AP.plist")" = stock-plist
check "undo: the phone's own Apple.framework is untouched" test "$(cat "$L/PrivateFrameworks/Apple.framework/Apple")" = apple
check "undo: nothing under /var/mobile changed" test "$(cat "$FAKE/var/mobile/Library/Preferences/com.apple.Accessibility.plist")" = keep-me
# an undo whose backup is missing changes nothing
FAKE="$T/phone_nobak"; STUB_LOG="$T/log_nobak"; : > "$STUB_LOG"; mk_phone "$FAKE"; FREE_ROOT=397; FREE_VAR=999999; run_stash
mv "$FAKE"/var/root/vot2g-backup-*.tar "$T/moved-backup.tar"; snapshot "$FAKE" > "$T/nobak_before"
sh "$FAKE/var/root/vot2g-undo.sh" > "$T/undo_nobak.out" 2>&1
check "undo without its backup: stops" grep -q 'STOPPED: the backup .* is missing; nothing was changed' "$T/undo_nobak.out"
snapshot "$FAKE" > "$T/nobak_after"
same "undo without its backup: nothing changed" "$T/nobak_before" "$T/nobak_after"

# ---- 4b. a phone shaped like Stephen's iPod touch 2G: 1,788 KB free on / ----------------------------
# A payload laid out like the 4.2.1 one (sizes scaled down where they do not matter): VoiceServices.framework
# and 95 other new folders of 20 KB each (folder links), vot (about 1 MB) and VOTEmojiCharacters.plist
# (20 KB) put straight into the stock VoiceOverTouch.app (file links), eight small plists there and two
# launchd plists (stay), and N72AP.plist (replaces the phone's). On /: 8 * 4 + 2 * 4 + 4 = 44 KB of
# files, plus 98 links * 4 = 436 KB; / needs 436 + 256 = 692 KB, which 1,788 KB free covers. Without
# --stash it needs the tar's size plus 20 MiB.
SPAYLOAD="$T/stephen.tar"
$PY - "$SPAYLOAD" <<'PYEOF'
import io, sys, tarfile
L = "System/Library/"
items = [("System", None), ("System/Library", None)]
for d in ["PrivateFrameworks", "AccessibilityBundles", "CoreServices", "CoreServices/VoiceOverTouch.app",
          "CoreServices/SpringBoard.app", "LaunchDaemons"]:
    items.append((L + d, None))
def f(p, kb, mode=0o644): items.append((L + p, (kb, mode)))
def d(p): items.append((L + p, None))
d("PrivateFrameworks/VoiceServices.framework"); f("PrivateFrameworks/VoiceServices.framework/VoiceServices", 400, 0o755)
for i in range(95):
    d("AccessibilityBundles/B%02d.axbundle" % i); f("AccessibilityBundles/B%02d.axbundle/B%02d" % (i, i), 20, 0o755)
f("CoreServices/VoiceOverTouch.app/vot", 1020, 0o755); f("CoreServices/VoiceOverTouch.app/VOTEmojiCharacters.plist", 20)
for i in range(8):
    f("CoreServices/VoiceOverTouch.app/VOT%d.plist" % i, 3)
f("LaunchDaemons/com.apple.voiced.plist", 1); f("LaunchDaemons/com.apple.VoiceOverTouch.plist", 1)
f("CoreServices/SpringBoard.app/N72AP.plist", 2)
with tarfile.open(sys.argv[1], "w", format=tarfile.GNU_FORMAT) as t:
    for i, (p, spec) in enumerate(items):
        ti = tarfile.TarInfo(p); ti.uid = ti.gid = 0; ti.uname, ti.gname = "root", "wheel"; ti.mtime = 1700000000
        if spec is None:
            ti.type = tarfile.DIRTYPE; ti.mode = 0o755; t.addfile(ti)
        else:
            kb, ti.mode = spec; data = bytes([65 + i % 26]) * (kb * 1024 - 7)
            ti.size = len(data); t.addfile(ti, io.BytesIO(data))
PYEOF
FAKE="$T/phone_stephen"; STUB_LOG="$T/log_stephen"; : > "$STUB_LOG"; mk_phone "$FAKE"; FREE_ROOT=1788; FREE_VAR=999999
$PY "$HERE/stash_plan.py" list "$SPAYLOAD" > "$T/s_paths.txt"
$PY "$HERE/stash_plan.py" status-script --root "$FAKE" > "$T/s_status.sh"; sh "$T/s_status.sh" "$T/s_paths.txt" > "$T/s_status.txt"
VOT2G_STASH_STATUS="$T/s_status.txt" bash "$T/new/scripts/vot2g/live_install.sh" --dry-run --stash --tar "$SPAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/s_dry.out" 2>&1
check "Stephen-like dry run --stash: 96 folder links and 2 file links (vot, VOTEmojiCharacters.plist), 436 KB stays on /" \
    grep -q '^    EXPERIMENTAL --stash: 96 new folders and 2 new files, .*; 11 files, 436 KB with the links, stay on /:' "$T/s_dry.out"
SNEED=$(sed -n 's/.*would need \([0-9]*\) KB free on \/ and.*/\1/p' "$T/s_dry.out")
check "Stephen-like dry run --stash: / needs 436 + 256 = 692 KB, under the 1,788 KB free" test "${SNEED:-0}" = 692 -a "${SNEED:-99999}" -lt 1788
bash "$T/new/scripts/vot2g/live_install.sh" --stash --tar "$SPAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/s_real.out" 2>&1
check "Stephen-like stubbed run --stash with 1,788 KB free on /: passes the / check" grep -q '1788 KB free on /, need 692 KB; ' "$T/s_real.out"
check "Stephen-like stubbed run --stash: the install finishes" grep -q 'LIVE INSTALL DONE' "$T/s_real.out"
check "Stephen-like: vot is a file link, the phone's VoiceOverTouch.app a real folder" \
    test -L "$FAKE/System/Library/CoreServices/VoiceOverTouch.app/vot" -a ! -L "$FAKE/System/Library/CoreServices/VoiceOverTouch.app"
FAKE="$T/phone_stephen_nostash"; STUB_LOG="$T/log_stephen_nostash"; : > "$STUB_LOG"; mk_phone "$FAKE"
bash "$T/new/scripts/vot2g/live_install.sh" --tar "$SPAYLOAD" --device iPod2,1 --os 4.2.1 --respring > "$T/s_nostash.out" 2>&1
check "Stephen-like without --stash: refused, needing the tar's size plus 20 MiB" \
    grep -q "only 1788 KB free on /, need $(( $(wc -c < "$SPAYLOAD") / 1024 + 20480 )) KB\. Restore with" "$T/s_nostash.out"
check "Stephen-like without --stash: nothing installed" test ! -e "$FAKE/System/Library/CoreServices/VoiceOverTouch.app/vot"
# ---- 4c. --check-space (what setup.sh asks before offering an install on top or --stash) -----------------
chk() { # <phone folder> <free on /> <args...>: runs live_install.sh --check-space, sets CHK_RC
    FAKE="$1"; FREE_ROOT="$2"; FREE_VAR=999999; shift 2; STUB_LOG="$FAKE.log"; : > "$STUB_LOG"
    bash "$T/new/scripts/vot2g/live_install.sh" --check-space --device iPod2,1 --os 4.2.1 "$@" > "$FAKE.out" 2>&1; CHK_RC=$?
}
mk_phone "$T/phone_chk"; snapshot "$T/phone_chk" > "$T/chk_before"
chk "$T/phone_chk" 900000 --tar "$SPAYLOAD"
check "--check-space with room: exit 0" test "$CHK_RC" = 0
check "--check-space with room: says so" grep -q '^SPACE CHECK DONE: there is room for an install on top\. Nothing was installed\.$' "$T/phone_chk.out"
check "--check-space: no backup, no upload, no payload sent" bash -c "! grep -qE 'tar -cf|vot2g\.tar|vot2g_files' '$T/phone_chk.log' && ! ls '$T'/phone_chk/var/root/vot2g-backup-*.tar"
snapshot "$T/phone_chk" > "$T/chk_after"
same "--check-space: the stand-in phone is unchanged" "$T/chk_before" "$T/chk_after"
chk "$T/phone_chk" 1788 --tar "$SPAYLOAD"
check "--check-space without room: exit 3" test "$CHK_RC" = 3
check "--check-space without room: the NO ROOM line with the numbers" grep -q "^NO ROOM: only 1788 KB free on /, need $(( $(wc -c < "$SPAYLOAD") / 1024 + 20480 )) KB\. Restore with" "$T/phone_chk.out"
check "--check-space without room: no STOPPED line" bash -c "! grep -q STOPPED '$T/phone_chk.out'"
before_splits="$(ls -d "$T"/new/build/ipsw/stash_* 2>/dev/null | wc -l | tr -d ' ')"
chk "$T/phone_chk" 1788 --tar "$SPAYLOAD" --stash
check "--check-space --stash on a phone like Stephen's: exit 0, room with --stash" \
    bash -c "test '$CHK_RC' = 0 && grep -q '^SPACE CHECK DONE: there is room for an install with --stash\.' '$T/phone_chk.out' && grep -q '1788 KB free on /, need 692 KB' '$T/phone_chk.out'"
check "--check-space --stash: nothing stashed, no undo script, no backup" \
    bash -c "test ! -e '$T/phone_chk/var/stash' -a ! -e '$T/phone_chk/var/root/vot2g-undo.sh' && ! ls '$T'/phone_chk/var/root/vot2g-backup-*.tar"
check "--check-space --stash: its plan goes to a temporary folder, not build/ipsw" test "$(ls -d "$T"/new/build/ipsw/stash_* 2>/dev/null | wc -l | tr -d ' ')" = "$before_splits"
chk "$T/phone_chk" 1788 --tar "$SPAYLOAD" --stash --force-system-partition
check "--check-space --stash --force-system-partition: the flag changes nothing there (an info line; / still needs 692 KB)" \
    bash -c "test '$CHK_RC' = 0 && grep -q 'force-system-partition has no effect with --stash' '$T/phone_chk.out' && grep -q '1788 KB free on /, need 692 KB' '$T/phone_chk.out'"
chk "$T/phone_chk" 692 --tar "$SPAYLOAD" --stash
check "--check-space --stash without room: exit 3 with the numbers" \
    bash -c "test '$CHK_RC' = 3 && grep -q '^NO ROOM: only 692 KB free on /, need 692 KB even with --stash (436 KB stays on /, plus 256 KB)' '$T/phone_chk.out'"
STUB_MODEL=N82AP chk "$T/phone_chk" 900000 --tar "$SPAYLOAD"
check "--check-space on another model: exit 1 (not 3)" bash -c "test '$CHK_RC' = 1 && grep -q 'this is not an iPod touch 2nd generation' '$T/phone_chk.out'"
STUB_MISSING=scp chk "$T/phone_chk" 900000 --tar "$SPAYLOAD"
check "--check-space on a phone lacking a command: exit 1" bash -c "test '$CHK_RC' = 1 && grep -q 'lacks commands this install runs: scp' '$T/phone_chk.out'"
snapshot "$T/phone_chk" > "$T/chk_after"
same "--check-space, all runs: the stand-in phone is unchanged outside /var/tmp" "$T/chk_before" "$T/chk_after"

# ---- 4d. 3.1.3: an original iPhone whose firmware has no VoiceOver at all ----------------------------------
# A payload laid out like the 3.1.3 one: VoiceOverTouch.app (vot about 600 KB), AccessibilityBundles and
# VoiceServices.framework are all new on these devices, so each is one folder link (vot goes with its
# app); M68AP.plist replaces the phone's (stays, backed up); the two launchd plists stay. On /: 4 + 4 +
# 4 KB of files plus 3 links * 4 = 24 KB; / needs 24 + 256 = 280 KB.
OPAYLOAD="$T/orig313.tar"
$PY - "$OPAYLOAD" <<'PYEOF'
import io, sys, tarfile
L = "System/Library/"
items = [("System", None), ("System/Library", None)]
for d in ["PrivateFrameworks", "CoreServices", "CoreServices/SpringBoard.app", "LaunchDaemons"]:
    items.append((L + d, None))
def f(p, kb, mode=0o644): items.append((L + p, (kb, mode)))
def d(p): items.append((L + p, None))
d("CoreServices/VoiceOverTouch.app"); f("CoreServices/VoiceOverTouch.app/vot", 600, 0o755); f("CoreServices/VoiceOverTouch.app/Info.plist", 3)
d("CoreServices/VoiceOverTouch.app/Sounds"); f("CoreServices/VoiceOverTouch.app/Sounds/a.aiff", 40)
d("AccessibilityBundles")
for i in range(5):
    d("AccessibilityBundles/B%d.axbundle" % i); f("AccessibilityBundles/B%d.axbundle/B%d" % (i, i), 20, 0o755)
d("PrivateFrameworks/VoiceServices.framework"); f("PrivateFrameworks/VoiceServices.framework/VoiceServices", 400, 0o755)
f("CoreServices/SpringBoard.app/M68AP.plist", 2)
f("LaunchDaemons/com.apple.voiced.plist", 1); f("LaunchDaemons/com.apple.VoiceOverTouch.plist", 1)
with tarfile.open(sys.argv[1], "w", format=tarfile.GNU_FORMAT) as t:
    for i, (p, spec) in enumerate(items):
        ti = tarfile.TarInfo(p); ti.uid = ti.gid = 0; ti.uname, ti.gname = "root", "wheel"; ti.mtime = 1700000000
        if spec is None:
            ti.type = tarfile.DIRTYPE; ti.mode = 0o755; t.addfile(ti)
        else:
            kb, ti.mode = spec; data = bytes([65 + i % 26]) * (kb * 1024 - 7)
            ti.size = len(data); t.addfile(ti, io.BytesIO(data))
PYEOF
mk_phone313() { # <folder>: an original iPhone on 3.1.3, no VoiceOver at all
    local R="$1" L="$1/System/Library"
    mkdir -p "$L/PrivateFrameworks/Apple.framework" "$L/CoreServices/SpringBoard.app" "$L/LaunchDaemons" \
        "$R/var/tmp" "$R/var/root" "$R/var/mobile/Library/Preferences"
    echo apple > "$L/PrivateFrameworks/Apple.framework/Apple"; echo stock-plist > "$L/CoreServices/SpringBoard.app/M68AP.plist"
    echo keep-me > "$R/var/mobile/Library/Preferences/com.apple.Accessibility.plist"
}
FAKE="$T/phone_313"; STUB_LOG="$T/log_313"; : > "$STUB_LOG"; mk_phone313 "$FAKE"; snapshot "$FAKE" > "$T/313_before"
FREE_ROOT=300; FREE_VAR=999999; export STUB_MODEL=M68AP STUB_BUILD=7E18
$PY "$HERE/stash_plan.py" list "$OPAYLOAD" > "$T/o_paths.txt"
$PY "$HERE/stash_plan.py" status-script --root "$FAKE" > "$T/o_status.sh"; sh "$T/o_status.sh" "$T/o_paths.txt" > "$T/o_status.txt"
VOT2G_STASH_STATUS="$T/o_status.txt" bash "$T/new/scripts/vot2g/live_install.sh" --dry-run --stash --tar "$OPAYLOAD" --device iPhone1,1 --os 3.1.3 --respring > "$T/o_dry.out" 2>&1
check "3.1.3 dry run --stash: 3 folder links, no file link, 24 KB stays on /" \
    grep -q '^    EXPERIMENTAL --stash: 3 new folders and 0 new files, .*; 3 files, 24 KB with the links, stay on /:' "$T/o_dry.out"
check "3.1.3 dry run --stash: VoiceOverTouch.app, AccessibilityBundles and VoiceServices.framework are the folder links" \
    bash -c "grep -qx '  *[0-9]* KB  /System/Library/CoreServices/VoiceOverTouch.app' '$T/o_dry.out' && grep -qx '  *[0-9]* KB  /System/Library/AccessibilityBundles' '$T/o_dry.out' && grep -qx '  *[0-9]* KB  /System/Library/PrivateFrameworks/VoiceServices.framework' '$T/o_dry.out'"
check "3.1.3 dry run --stash: / needs 24 + 256 = 280 KB" grep -q 'would need 280 KB free on / and' "$T/o_dry.out"
bash "$T/new/scripts/vot2g/live_install.sh" --check-space --tar "$OPAYLOAD" --device iPhone1,1 --os 3.1.3 > "$T/o_chk.out" 2>&1
check "3.1.3 --check-space with 300 KB free on /: no room without --stash (exit 3)" test $? = 3
bash "$T/new/scripts/vot2g/live_install.sh" --check-space --stash --tar "$OPAYLOAD" --device iPhone1,1 --os 3.1.3 > "$T/o_chk.out" 2>&1
check "3.1.3 --check-space --stash with 300 KB free on /: room (exit 0)" test $? = 0
bash "$T/new/scripts/vot2g/live_install.sh" --stash --tar "$OPAYLOAD" --device iPhone1,1 --os 3.1.3 --respring > "$T/o_real.out" 2>&1
check "3.1.3 stubbed run --stash: finishes" grep -q 'LIVE INSTALL DONE' "$T/o_real.out"
L="$FAKE/System/Library"; S="$FAKE/var/stash/vot2g/System/Library"
check "3.1.3 --stash: VoiceOverTouch.app is a folder link into the stash, vot readable through it" \
    bash -c "test \"\$(readlink '$L/CoreServices/VoiceOverTouch.app')\" = '$S/CoreServices/VoiceOverTouch.app' && tar -xOf '$OPAYLOAD' System/Library/CoreServices/VoiceOverTouch.app/vot | cmp -s - '$L/CoreServices/VoiceOverTouch.app/vot'"
check "3.1.3 --stash: M68AP.plist replaced in place (a real file), and in the backup" \
    bash -c "test -f '$L/CoreServices/SpringBoard.app/M68AP.plist' -a ! -L '$L/CoreServices/SpringBoard.app/M68AP.plist' && tar -tf '$FAKE'/var/root/vot2g-backup-*.tar | grep -qx System/Library/CoreServices/SpringBoard.app/M68AP.plist"
check "3.1.3 --stash: the launchd plists are real files on /" test -f "$L/LaunchDaemons/com.apple.VoiceOverTouch.plist" -a ! -L "$L/LaunchDaemons/com.apple.VoiceOverTouch.plist"
sh "$FAKE/var/root/vot2g-undo.sh" > "$T/o_undo.out" 2>&1
check "3.1.3 undo: says what it did" grep -q '^VOT2G removed: 3 links, 2 added files, the stash folder; 1 replaced files put back' "$T/o_undo.out"
snapshot "$FAKE" > "$T/313_after"
same "3.1.3 undo: the stand-in iPhone is as before" "$T/313_before" "$T/313_after"
unset STUB_MODEL STUB_BUILD

# ---- 5. optional: a real payload against a real firmware listing ------------------------------------
if [[ -n ${VOT2G_STASH_REAL_TAR:-} && -n ${VOT2G_STASH_REAL_LISTING:-} ]]; then
    $PY "$HERE/stash_plan.py" list "$VOT2G_STASH_REAL_TAR" > "$T/real_paths.txt"
    $PY - "$T/real_paths.txt" "$VOT2G_STASH_REAL_LISTING" > "$T/real_status.txt" <<'PYEOF'
import sys
dev = set(l.rstrip("\n")[2:] for l in open(sys.argv[2]) if l.startswith("./"))
dirs = set(p.rsplit("/", 1)[0] for p in dev if "/" in p)
for p in open(sys.argv[1]).read().split("\n"):
    if p: print(("d" if p in dirs else "f") if p in dev else "-", p)
PYEOF
    $PY "$HERE/stash_plan.py" plan --tar "$VOT2G_STASH_REAL_TAR" --status "$T/real_status.txt" --out "$T/real_plan" --backup /var/root/b.tar > "$T/real_plan.env"
    tr '\n' ' ' < "$T/real_plan.env"; echo
    grep -v '^stash' "$T/real_plan/plan.txt"; grep '  (a file)$' "$T/real_plan/plan.txt"
    echo "with --stash, / needs $(( $(sed -n 's/^ROOT_KB=//p' "$T/real_plan.env") + 256 )) KB (what stays there plus 256 KB)"
fi

echo; echo "$PASS passed, $FAIL failed"
(( FAIL == 0 ))
