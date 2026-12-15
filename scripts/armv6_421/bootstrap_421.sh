#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G 4.2.1 bootstrap: from a blank macOS or Linux machine to a VoiceOver payload for iOS 4.2.1 on
# the iPhone 3G or the iPod touch 2nd generation (docs/armv6-421.md). setup.sh runs it; it can also
# be run by itself. Each step is skipped when its result is already there.
#
#   scripts/armv6_421/bootstrap_421.sh --device iPhone1,2|iPod2,1 [options]
#
#   1. dependencies    scripts/vot2g/deps.sh (git, Python, LLVM, JDK 21, Ghidra; what it installs is
#                      recorded for the main branch's cleanup.sh), then .venv-armv6 with
#                      the translator's pinned Python packages (capstone 5.0.7, lief, unicorn 2.1.4,
#                      cryptography)
#   2. Legacy iOS Kit  clone it if needed and add the VOT2G restore hooks (as bootstrap.sh does)
#   3. firmware        scripts/armv6_421/firmware_421.sh: the iPod touch 3G and iPhone 3GS 4.2.1 IPSWs
#                      (the ARMv7 VoiceOver that is translated) and the device's own 4.2.1 IPSW, from
#                      Apple, SHA-1 checked; decrypted and laid out under vot/421 (never committed)
#   4. decompilation   Ghidra over the iPod touch 3G's VoiceOver (scripts/armv6_421/decompile_421.py),
#                      for the translator's function starts; about 17 minutes
#   5. build           scripts/armv6_421/build_421.py for this device (about 5 minutes)
#   6. verify          scripts/armv6_421/verify_421.py: the static checks and, unless --quick, the
#                      differential emulation test; any failure stops here
#   7. payload         build/ipsw/vot2g.tar from build/armv6_421/rootfs/<device> (owner root, group wheel),
#                      plus the first-boot job, always (it fills VoiceOver's empty Language Rotor list;
#                      --triple-click and --voiceover-on add their choices to it)
#   8. hand-off        the tar and vot2g.target to <Legacy iOS Kit>/build/ipsw/, the device's IPSW next
#                      to Legacy iOS Kit's restore.sh
#
# Options:
#   --device MODEL     iPhone1,2 (iPhone 3G) or iPod2,1 (iPod touch 2nd generation)
#   --ipsw FILE        your own copy of any of the three IPSWs (repeatable; recognised by SHA-1)
#   --ipsw-dir DIR     where downloaded IPSWs go (default: vot/ipsw)
#   --lik-dir DIR      Legacy iOS Kit checkout (default: ./Legacy-iOS-Kit here)
#   --no-update-lik    do not git pull an existing Legacy iOS Kit checkout
#   --decompile-jobs N parallel Ghidra workers (default 2)
#   --quick            skip the differential emulation test in step 6 (the static checks still run)
#   --testing-off      skip step 6 entirely: none of verify_421.py's checks run (static, link, Voice Control and
#                      the differential emulation test). Every step that makes the payload still runs, the
#                      decompilation in step 4 included (the translator needs its function starts), so the
#                      payload is the same as a full build's. The checks are what stop a broken build from going
#                      onto a device; setup.sh never records such a build as verified
#   --reuse-build      step 5 keeps every binary an earlier run already translated (build_421.py
#                      --skip-existing) and only translates what is missing; the install tree is still
#                      staged again (with the device plist that shows Settings > General >
#                      Accessibility); leave it off after the translator or its inputs change
#   --force-firmware   decrypt and extract again
#   --triple-click yes|no  Triple-click Home set to toggle VoiceOver from the first boot (default no)
#   --voiceover-on yes|no  VoiceOver already running at the first boot after the restore or install (default no)
#   --voice-control yes|no  OPT-IN (default no): also build Voice Control (hold the Home button, then say
#                      "play songs", "what's playing", or on the iPhone 3G "call <name>"): the Base and iPod
#                      plug-ins (and VoiceDial on the iPhone 3G), the English (US) recognition models (2.8 MB)
#                      and the voice-control capability in the device plist (docs/voice-control-421.md).
#                      On the iPhone 3G step 3 also gets the iPhone 4's 4.2.1 IPSW (624 MiB) for its shared
#                      cache. With "no" the payload is byte-identical to a build without this option.
#                      Either one is a choice of the first-boot job (scripts/vot2g/build_firstboot.sh), which
#                      runs once and only sets what is not set yet. The payload always has the job, for the
#                      language rotor: on the iPhone 3G and iPod touch 2G, 4.2.1 leaves VoiceOver's Language
#                      Rotor list empty, and the job fills it (every language off) at every boot it is empty.
#   --skip-deps        do not install anything
#   --yes              take the default answer to every question
#   --dry-run          print what would run; change nothing
#   -h, --help
#
# NOT YET RUN END TO END: the steps it drives (build_421.py, verify_421.py, the decompile pipeline)
# were run on this project's votdiff extractions; this script and firmware_421.sh, which make those
# extractions inside the repository, were checked with --dry-run only (docs/setup.md on the main branch).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export VOT2G_REPO="$HERE"
# shellcheck source=scripts/vot2g/lib.sh
source "$HERE/scripts/vot2g/lib.sh"
# shellcheck source=scripts/vot2g/firmware.conf
source "$HERE/scripts/vot2g/firmware.conf"

DEVICE=""; FW_ARGS=(); IPSW_DIR="$HERE/vot/ipsw"; LIK_DIR="$HERE/Legacy-iOS-Kit"; UPDATE_LIK=1; JOBS=2; QUICK=0; REUSE=0; TESTING_OFF=0
FORCE_FW=0; SKIP_DEPS=0; USER_IPSWS=(); TRIPLE_CLICK=no; VOICEOVER_ON=no; VOICE_CONTROL=no
while [[ $# -gt 0 ]]; do
    case "$1" in
        --device) DEVICE="$2"; shift 2 ;;
        --ipsw) USER_IPSWS+=("$2"); shift 2 ;;
        --ipsw-dir) IPSW_DIR="$2"; shift 2 ;;
        --lik-dir) LIK_DIR="$2"; shift 2 ;;
        --no-update-lik) UPDATE_LIK=0; shift ;;
        --decompile-jobs) JOBS="$2"; shift 2 ;;
        --quick) QUICK=1; shift ;;
        --testing-off) TESTING_OFF=1; shift ;;
        --reuse-build) REUSE=1; shift ;;
        --force-firmware) FORCE_FW=1; shift ;;
        --triple-click) TRIPLE_CLICK="$2"; shift 2 ;;
        --voiceover-on) VOICEOVER_ON="$2"; shift 2 ;;
        --voice-control) VOICE_CONTROL="$2"; shift 2 ;;
        --skip-deps) SKIP_DEPS=1; shift ;;
        --yes|-y) VOT2G_ASSUME_YES=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1 (scripts/armv6_421/bootstrap_421.sh --help)" ;;
    esac
done
case "$DEVICE" in
    iPhone1,2|iPod2,1) ;;
    *) die "--device takes iPhone1,2 (iPhone 3G) or iPod2,1 (iPod touch 2nd generation)" ;;
esac
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || die "--decompile-jobs takes a number"
case "$TRIPLE_CLICK" in yes|no) ;; *) die "--triple-click takes yes or no" ;; esac
case "$VOICEOVER_ON" in yes|no) ;; *) die "--voiceover-on takes yes or no" ;; esac
case "$VOICE_CONTROL" in yes|no) ;; *) die "--voice-control takes yes or no" ;; esac
export VOT2G_DRY_RUN VOT2G_ASSUME_YES
[[ $LIK_DIR == /* ]] || LIK_DIR="$PWD/$LIK_DIR"
for f in ${USER_IPSWS[@]+"${USER_IPSWS[@]}"}; do
    [[ $f == /* ]] || f="$PWD/$f"
    FW_ARGS+=(--ipsw "$f")
done
OUT421="$HERE/vot/421"; B421="$HERE/build/armv6_421"; LOGS="$HERE/build/bootstrap"
[[ $VOT2G_DRY_RUN == 1 ]] || mkdir -p "$LOGS"
detect_platform
START=$(date +%s)
echo "VOT2G 4.2.1 bootstrap for $DEVICE on $VOT2G_OS $VOT2G_ARCH, $(date)$([[ $VOT2G_DRY_RUN == 1 ]] && echo ', DRY RUN: nothing will change')"
echo "  VOT2G repo:     $HERE ($(git -C "$HERE" log --oneline -1 2>/dev/null || echo 'not a git checkout'))"
echo "  Legacy iOS Kit: $LIK_DIR"
(( TESTING_OFF )) && warn "--testing-off: the build runs without any of its checks, and the checks are what stop a broken build from going onto a device"

logged() { # <name> <cmd...>: output to build/bootstrap/<name>.log; on failure its end is shown
    local name="$1"; shift
    if [[ $VOT2G_DRY_RUN == 1 ]]; then run "$@"; return 0; fi
    if "$@" > "$LOGS/$name.log" 2>&1; then return 0; fi
    echo "---- last lines of build/bootstrap/$name.log:"; tail -25 "$LOGS/$name.log"; return 1
}

# ---------------------------------------------------------------- 1. dependencies
step "1/8 Dependencies"
VENV="$HERE/.venv-armv6"
if (( SKIP_DEPS )); then
    info "skipped (--skip-deps)"
else
    deps_args=(); [[ $VOT2G_ASSUME_YES == 1 ]] && deps_args+=(--yes)
    bash "$HERE/scripts/vot2g/deps.sh" ${deps_args[@]+"${deps_args[@]}"} || die "installing the dependencies failed (see above)"
    if [[ ! -x $VENV/bin/python ]] || ! "$VENV/bin/python" -I -c 'import capstone, lief, unicorn, cryptography' 2>/dev/null; then
        info "Python packages for the 4.2.1 translator in .venv-armv6"
        run python3 -m venv "$VENV" || die "could not make $VENV"
        run "$VENV/bin/pip" install --quiet capstone==5.0.7 lief unicorn==2.1.4 cryptography \
            || die "pip could not install capstone 5.0.7, lief, unicorn 2.1.4 and cryptography into $VENV"
    fi
    ok "dependencies ready"
fi
# shellcheck disable=SC1091
[[ -f $HERE/build/vot2g-env.sh ]] && source "$HERE/build/vot2g-env.sh"

# ---------------------------------------------------------------- 2. Legacy iOS Kit
step "2/8 Legacy iOS Kit (with the VOT2G hooks)"
if [[ -d $LIK_DIR/.git ]]; then
    if (( UPDATE_LIK )) && [[ -z "$(git -C "$LIK_DIR" status --porcelain --untracked-files=no 2>/dev/null)" ]]; then
        py "$HERE/scripts/vot2g/patch_restore.py" --check "$LIK_DIR/restore.sh" > /dev/null 2>&1 \
            && run py "$HERE/scripts/vot2g/patch_restore.py" --unpatch "$LIK_DIR/restore.sh" > /dev/null
        run git -C "$LIK_DIR" pull --ff-only || warn "git pull failed; continuing with the current Legacy iOS Kit"
    fi
elif [[ ! -f $LIK_DIR/restore.sh ]]; then
    run git clone --filter=blob:none https://github.com/LukeZGD/Legacy-iOS-Kit "$LIK_DIR" || die "git clone of Legacy iOS Kit failed"
fi
run mkdir -p "$LIK_DIR/scripts/vot2g" "$LIK_DIR/build/ipsw"
run cp -f "$HERE/scripts/vot2g/restore_hooks.sh" "$LIK_DIR/scripts/vot2g/restore_hooks.sh"
# The lockdownd patches the hooks use for 4.2.1 (scripts/vot2g/lockdownd/), next to them.
run mkdir -p "$LIK_DIR/scripts/vot2g/lockdownd"
run cp -f "$HERE/scripts/vot2g/lockdownd/vot2g_lockdownd.patch" "$HERE/scripts/vot2g/lockdownd/vot2g_hact_lockdownd.patch" \
    "$HERE/scripts/vot2g/lockdownd/SHA1SUMS" "$LIK_DIR/scripts/vot2g/lockdownd/"
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    run py "$HERE/scripts/vot2g/patch_restore.py" "$LIK_DIR/restore.sh"
else
    py "$HERE/scripts/vot2g/patch_restore.py" --check "$LIK_DIR/restore.sh" > /dev/null 2>&1 \
        || py "$HERE/scripts/vot2g/patch_restore.py" "$LIK_DIR/restore.sh" \
        || die "the VOT2G hooks do not fit this Legacy iOS Kit's restore.sh (it changed upstream); --no-update-lik keeps an older checkout"
    bash -n "$LIK_DIR/restore.sh" || die "$LIK_DIR/restore.sh is not usable after patching"
    [[ -x "$(lik_bin_dir "$LIK_DIR")/hfsplus" ]] || die "Legacy iOS Kit's tools are missing in $(lik_bin_dir "$LIK_DIR")"
    ok "restore.sh patched"
fi
export LDID="${LDID:-$(lik_bin_dir "$LIK_DIR")/ldid}"

# ---------------------------------------------------------------- 3. firmware
step "3/8 Apple firmware, iOS 4.2.1 (decrypted and extracted under vot/421; never committed)"
fw=(--lik "$LIK_DIR" --out "$OUT421" --device "$DEVICE" --ipsw-dir "$IPSW_DIR" ${FW_ARGS[@]+"${FW_ARGS[@]}"})
(( FORCE_FW )) && fw+=(--force)
[[ $VOICE_CONTROL == yes ]] && fw+=(--voice-control)
[[ $VOT2G_DRY_RUN == 1 ]] && fw+=(--dry-run)
bash "$HERE/scripts/armv6_421/firmware_421.sh" "${fw[@]}" || die "the 4.2.1 firmware step failed (see above)"

# ---------------------------------------------------------------- 4. decompilation
step "4/8 Decompilation of the iPod touch 3G's 4.2.1 VoiceOver (Ghidra headless)"
GH="$OUT421/ipod3_4.2.1/ghidra"
if [[ $VOT2G_DRY_RUN != 1 && -s $GH/INDEX.txt && $FORCE_FW == 0 ]]; then
    ok "already done: $GH/INDEX.txt"
else
    info "$JOBS parallel workers (log: build/bootstrap/decompile_421.log); this takes a while"
    logged decompile_421 py "$HERE/scripts/armv6_421/decompile_421.py" "$OUT421/ipod3_4.2.1" "$JOBS" \
        || die "the decompilation failed (Ghidra and JDK 21 from step 1)"
fi

# ---------------------------------------------------------------- 5. build, 6. verify
export VOT421_VOTDIFF="$OUT421" VOT421_TARGETS="$DEVICE" VOT421_PYTHON="$VENV/bin/python"
step "5/8 Translating 4.2.1 VoiceOver to ARMv6 for $DEVICE (build_421.py$( (( REUSE )) && echo ', reusing binaries already translated' || echo ', about 5 minutes'))"
b=(); (( REUSE )) && b+=(--skip-existing)
[[ $VOICE_CONTROL == yes ]] && b+=(--voice-control yes)
logged build_421 "$VENV/bin/python" -B "$HERE/scripts/armv6_421/build_421.py" ${b[@]+"${b[@]}"} || die "the 4.2.1 build failed"
if (( TESTING_OFF )); then
    step "6/8 Checking the build: skipped (--testing-off)"
    warn "none of verify_421.py's checks ran, so nothing has checked these translated binaries"
    # A verify_421.log from an earlier run would describe other binaries.
    run rm -f "$LOGS/verify_421.log"
else
    step "6/8 Checking the build (verify_421.py$( (( QUICK )) && echo ', static checks only'))"
    v=(); (( QUICK )) && v+=(--skip-difftest)
    logged verify_421 "$VENV/bin/python" -B "$HERE/scripts/armv6_421/verify_421.py" ${v[@]+"${v[@]}"} \
        || die "the checks failed; nothing is packed. See build/bootstrap/verify_421.log and build/armv6_421/verify_$DEVICE.txt"
    [[ $VOT2G_DRY_RUN == 1 ]] || grep -h '^RESULT' "$LOGS/verify_421.log" | sed 's/^/    /'
fi

# ---------------------------------------------------------------- 7. payload
step "7/8 Payload tar"
TAR="$HERE/build/ipsw/vot2g.tar"; TREE="$B421/rootfs/$DEVICE"
[[ $VOT2G_DRY_RUN == 1 || -d $TREE/System ]] || die "no install tree at $TREE"
run mkdir -p "$HERE/build/ipsw"
# The first-boot job, always on 4.2.1: its language-rotor step (on by default) fills VoiceOver's
# Language Rotor list, which 4.2.1 leaves empty on these devices; --triple-click and --voiceover-on
# stay choices.
logged build_firstboot bash "$HERE/scripts/vot2g/build_firstboot.sh" \
    || die "the first-boot job (language rotor, --triple-click, --voiceover-on) did not build (see above)"
FB=("$HERE/build/firstboot/vot2g-firstboot" "$TRIPLE_CLICK" "$VOICEOVER_ON")
# Pack in GNU format with GNU LongLink at >= 100 bytes (xpwn's hfs_untar ignores ustar/pax
# headers and reads an unterminated 100-byte name field straight into the mode digits).
if [[ $VOT2G_DRY_RUN == 1 ]]; then
    printf '    [dry-run] pack %s/System -> %s (GNU tar, root:wheel, LongLink at >= 100 bytes)%s\n' "$TREE" "$TAR" \
        ", plus the first-boot job (language rotor, triple-click $TRIPLE_CLICK, voiceover-on $VOICEOVER_ON)"
else
    py - "$HERE/scripts/vot2g/payload.py" "$TREE" "$TAR" ${FB[@]+"${FB[@]}"} <<'PY' || die "packing $TAR failed"
import importlib.util, io, os, stat, sys, tarfile

spec = importlib.util.spec_from_file_location("payload", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
tree, out = sys.argv[2], os.path.abspath(sys.argv[3])
tmp = out + ".part"
dirs, files = set(), []
for dp, dn, fns in os.walk(os.path.join(tree, "System")):
    dn.sort()
    rel_d = os.path.relpath(dp, tree).replace(os.sep, "/")
    dirs.add(rel_d)
    for fn in sorted(fns):
        if fn == ".DS_Store" or fn.startswith("._"):
            continue
        p = os.path.join(dp, fn)
        if os.path.islink(p) or not os.path.isfile(p):
            continue
        files.append((rel_d + "/" + fn, p, stat.S_IMODE(os.stat(p).st_mode)))
        d = rel_d
        while d:
            dirs.add(d)
            d = os.path.dirname(d)
if len(sys.argv) > 4:   # the first-boot job: VOT2G's own program (built) and its launchd plist (written here)
    if not os.path.isfile(sys.argv[4]):
        raise SystemExit("no first-boot job at %s" % sys.argv[4])
    for rel, src, mode in ((mod.FB_EXE, sys.argv[4], 0o755),
                           (mod.FB_PLIST, mod.firstboot_plist(sys.argv[5] == "yes", sys.argv[6] == "yes",
                                                              language_rotor=True), 0o644)):
        files.append((rel, src, mode))
        d = os.path.dirname(rel)
        while d:
            dirs.add(d)
            d = os.path.dirname(d)
mtime = int(os.environ.get("SOURCE_DATE_EPOCH", "1261180800"))
def info(name, typ, mode, size=0):
    ti = mod._HfsUntarTarInfo(name)
    ti.type, ti.mode, ti.uid, ti.gid = typ, mode, 0, 0
    ti.uname, ti.gname, ti.mtime, ti.size = "root", "wheel", mtime, size
    return ti
with tarfile.open(tmp, "w", format=tarfile.GNU_FORMAT) as tf:
    for d in sorted(dirs, key=lambda p: (p.count("/"), p)):
        tf.addfile(info(d, tarfile.DIRTYPE, 0o755))
    for rel, src, mode in sorted(files):
        if isinstance(src, bytes):
            data = src
        else:
            with open(src, "rb") as fh:
                data = fh.read()
        tf.addfile(info(rel, tarfile.REGTYPE, mode, len(data)), io.BytesIO(data))
os.replace(tmp, out)
mod._verify_hfs_untar_headers(out)
PY
fi
[[ $VOT2G_DRY_RUN == 1 ]] || ok "$TAR ($(( $(size_of "$TAR") / 1048576 )) MiB, $(tar -tf "$TAR" | grep -vc '/$') files)"

# ---------------------------------------------------------------- 8. hand-off
step "8/8 Hand-off to Legacy iOS Kit"
run cp -f "$TAR" "$LIK_DIR/build/ipsw/vot2g.tar"
# The languages of an earlier two-stage 3.1.3 restore (setup.sh puts them there) do not belong to this payload.
run rm -f "${LIK_DIR:?}/build/ipsw/vot2g-languages.tar"
run_sh "echo '$DEVICE 4.2.1' > '$LIK_DIR/build/ipsw/vot2g.target'"
fw_target "$DEVICE" 4.2.1
T_IPSW="$IPSW_DIR/$FW_T_FILE"
for f in ${USER_IPSWS[@]+"${USER_IPSWS[@]}"}; do [[ "$(basename "$f")" == "$FW_T_FILE" ]] && T_IPSW="$f"; done
if [[ $VOT2G_DRY_RUN == 1 || -s $T_IPSW ]] && [[ ! -s $LIK_DIR/$FW_T_FILE ]]; then
    run ln -f "$T_IPSW" "$LIK_DIR/$FW_T_FILE" 2>/dev/null || run cp -f "$T_IPSW" "$LIK_DIR/$FW_T_FILE"
fi
ok "payload at $LIK_DIR/build/ipsw/vot2g.tar, for $DEVICE on 4.2.1"
echo
echo "4.2.1 BOOTSTRAP DONE in $(( $(date +%s) - START )) s. Install with setup.sh, or by hand:"
(( TESTING_OFF )) && echo "  Built with --testing-off: none of the checks ran, so nothing has checked this payload before it goes onto a device."
echo "  restore (erases the device): scripts/vot2g/run_restore.sh, then Restore/Downgrade, the latest iOS (4.2.1), jailbreak on"
echo "  on top (jailbroken, OpenSSH): iproxy 2222 22 &   then   scripts/vot2g/live_install.sh --device $DEVICE --os 4.2.1 --respring"
