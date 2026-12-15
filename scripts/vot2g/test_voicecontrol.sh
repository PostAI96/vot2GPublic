#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests of VOT2G's opt-in Voice Control for iPhone OS 3.1.3 (bootstrap.sh --voice-control yes;
# docs/voicecontrol-313.md), on the build machine, without a phone.
#
#   scripts/vot2g/test_voicecontrol.sh [-v] [--no-build]
#
# Needs what build_voicecontrol.sh needs (firmware.sh --voice-control --voicedial run, the armv6 toolchain, ldid,
# llvm-objdump, VOT2G_PYTHON with capstone, lief and unicorn) and a built stage/rootfs. Runs build_voicecontrol.sh
# first (unless --no-build: then build/voicecontrol must be there). Checks:
#   * the build passes voicecontrol_verify.py, and a second translation of VoiceServices is byte-identical;
#   * without unicorn (a sitecustomize blocks the import), --skip-emulation passes, and the adr check fails
#     with a sentence and the summary line is still printed;
#   * the checks have teeth: a method taken away from VSSpeechSynthesizer (in the reference) fails the
#     Objective-C check; three changed immediates in VoiceServices fail the difftest;
#   * payload.py: with no option and with --voice-control no, the tar is unchanged by build/voicecontrol being
#     there; --voice-control yes for the iPhone adds exactly VoiceServices (swapped), the plug-ins with VoiceDial,
#     recognition data, Jibbler.strings, and "voice-control" (and "accessibility") in M68AP.plist; for
#     --model iPod2,1 the same without VoiceDial and with "voice-control" in the iPod's own N72AP.plist; it
#     refuses the iPod touch 1G, a --model that does not fit --device, and a missing build; the stamp lists the
#     Voice Control binaries;
#   * bootstrap.sh: --voice-control takes only yes or no, refuses iPod1,1, and its dry run with no is the same as
#     without; with yes it builds Voice Control and passes the option to the payload;
#   * voicecontrol_device_check.sh against a stand-in phone (ssh and scp stubbed onto a folder): status reads
#     only; watch passes when SpringBoard and voiced stay up and fails on a new crash report; speech passes
#     when both builds render the same, fails when they differ; and the speech check builds for armv6.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
VERBOSE=0; BUILD=1
for x in "$@"; do case "$x" in -v) VERBOSE=1 ;; --no-build) BUILD=0 ;; *) echo "unknown option $x"; exit 2 ;; esac; done
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-vc-test.XXXXXX")" && pwd -P)"
[[ ${VOT2G_TEST_KEEP:-0} == 1 ]] && echo "keeping $T" || trap 'rm -rf "${T:?}"' EXIT
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
check() { local d="$1"; shift; if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
cd "$REPO" || exit 1
# shellcheck source=scripts/tool_paths.sh
source "$REPO/scripts/tool_paths.sh" > /dev/null 2>&1
export LDID LLVM_OBJDUMP NO_COLOR=1
PY="${VOT2G_PYTHON:-$REPO/.venv-vot2g/bin/python}"
export VOT2G_PYTHON="$PY"
"$PY" -c 'import capstone, lief, unicorn' 2>/dev/null || { echo "STOPPED: $PY needs capstone, lief and unicorn (set VOT2G_PYTHON)"; exit 1; }
V="$REPO/build/voicecontrol"
VS_REL="System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices"
VS="$V/rootfs/$VS_REL"
PL="System/Library/VoiceServices/PlugIns"
VER=("$PY" -B "$HERE/voicecontrol_verify.py")

# ------------------------------------------------------------------ build and verify
if [[ $BUILD == 1 ]]; then
    check "build_voicecontrol.sh builds and its checks pass" bash "$HERE/build_voicecontrol.sh"
fi
check "the build's verify.txt says every check passed" grep -q 'voicecontrol_verify: all checks passed' "$V/verify.txt"
# Without unicorn (a sitecustomize on PYTHONPATH blocks the import): --skip-emulation passes, and the adr check
# asked for anyway fails with a sentence while the summary line is still printed.
mkdir -p "$T/nounicorn"
cat > "$T/nounicorn/sitecustomize.py" <<'PYEOF'
import sys
class _NoUnicorn:
    def find_spec(self, name, path=None, target=None):
        if name == "unicorn" or name.startswith("unicorn."):
            raise ImportError("No module named 'unicorn' (blocked by test_voicecontrol.sh)")
        return None
sys.meta_path.insert(0, _NoUnicorn())
PYEOF
PYTHONPATH="$T/nounicorn" "${VER[@]}" --skip-emulation --only static,adr,interface,speech,difftest --out "$T/nu1.txt" > "$T/nu1.out" 2>&1; rc=$?
check "without unicorn, --skip-emulation passes" bash -c "[[ $rc == 0 ]] && grep -q 'voicecontrol_verify: all checks passed' '$T/nu1.out'"
PYTHONPATH="$T/nounicorn" "${VER[@]}" --only adr --out "$T/nu2.txt" > "$T/nu2.out" 2>&1; rc=$?
check "without unicorn, the adr check fails with a sentence, not a traceback, and the summary line is printed" \
    bash -c "[[ $rc == 1 ]] && grep -q 'adr: cannot run without unicorn' '$T/nu2.out' && grep -q '^voicecontrol_verify: [0-9]* checks failed' '$T/nu2.out' && ! grep -q Traceback '$T/nu2.out'"
mkdir -p "$T/again"
"$PY" -B "$REPO/scripts/armv6_421/thumb2_armv6.py" --input "$V/standalone/VoiceServices" --output "$T/again/VoiceServices" \
    --report "$T/again.json" --ldid "$LDID" --llvm-objdump "$LLVM_OBJDUMP" > /dev/null 2>&1
check "the VoiceServices translation is reproducible (a second run, byte-identical)" cmp -s "$VS" "$T/again/VoiceServices"
for f in "$VS" "$V/rootfs/$PL/Base.vsplugin/Base" "$V/rootfs/$PL/iPod.vsplugin/iPod" "$V/rootfs/$PL/VoiceDial.vsplugin/VoiceDial"; do
    check "$(basename "$f") is a signed armv6 Mach-O (payload.py's own test)" \
        python3 -I -B -c "import sys; sys.path.insert(0, '$HERE'); import payload; sys.exit(0 if payload.is_armv6_macho('$f')[0] else 1)"
done
# teeth: the Objective-C check (against the iPhone 3G's firmware, when firmware.sh --target got it)
TGT="$REPO/vot/target/iPhone1,2_3.1.3"
if [[ -f $TGT/System/Library/CoreServices/SpringBoard.app/SpringBoard ]]; then
    check "the import and Objective-C checks pass against the iPhone 3G's firmware" "${VER[@]}" --only target --target "iPhone1,2=$TGT" --out "$T/tgt.txt"
    # each is a selector a plug-in sends and the class implements on the 3GS (VoiceServices' own, and MediaPlayer's)
    for drop in VSRecognitionAction:setSpokenFeedbackString: MPMusicPlayerController:setQueueWithQuery:; do
        ! "${VER[@]}" --only target --target "iPhone1,2=$TGT" --test-drop "$drop" --out "$T/drop.txt" > /dev/null 2>&1 \
            && grep -q "MISSING.*${drop#*:}" "$T/drop.txt" && pass "a missing $drop fails the Objective-C checks" \
            || fail "a missing $drop is not caught"
    done
else
    echo "note: no $TGT (firmware.sh --target iPhone1,2); the Objective-C teeth are not tested"
fi
# teeth: the difftest, three immediates changed in reached code
mkdir -p "$T/bad"
cp -R "$V/standalone" "$V/rootfs" "$V/armv7" "$T/bad/"; cp "$V"/*.json "$T/bad/"
"$PY" -B - "$VS" "$V/VoiceServices.report.json" "$T/bad/rootfs/$VS_REL" <<'EOF'
import json, struct, sys
src, rep, out = sys.argv[1:4]
raw = bytearray(open(src, "rb").read())
r = json.load(open(rep))
m = {int(k, 16): int(v, 16) for k, v in r["map"].items()}
done = 0
for e in sorted(int(x, 16) for x in r["entries"])[1::7]:
    a = m.get(e)
    if a is None:
        continue
    for k in range(12):
        w = struct.unpack_from("<I", raw, a + 4 * k)[0]
        if (w >> 28) == 0xE and ((w >> 25) & 7) == 1 and ((w >> 21) & 0xF) in (2, 4, 13) and (w & 0xFF):
            struct.pack_into("<I", raw, a + 4 * k, w ^ 0x1)
            done += 1
            break
    if done == 3:
        break
open(out, "wb").write(raw)
sys.exit(0 if done == 3 else 1)
EOF
! "${VER[@]}" --vc-dir "$T/bad" --only difftest --out "$T/bad.txt" > /dev/null 2>&1 \
    && grep -q 'VoiceServices: difftest.* [1-9][0-9]* MISMATCHES' "$T/bad.txt" && pass "three changed immediates in VoiceServices are caught by the difftest" \
    || fail "three changed immediates in VoiceServices are not caught by the difftest"

# ------------------------------------------------------------------ payload.py
P=(python3 -I -B "$HERE/payload.py")
TI=(--target-rootfs "$REPO/vot/target/iPod2,1_3.1.3")
"${P[@]}" tar --english-only --out "$T/none.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
"${P[@]}" tar --english-only --voice-control no --out "$T/no.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
"${P[@]}" tar --english-only --voice-control no --model iPhone1,2 --out "$T/no2.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
check "--voice-control no makes the same tar as no option (build/voicecontrol present)" cmp -s "$T/none.tar" "$T/no.tar"
check "--voice-control no --model iPhone1,2 makes the same tar too" cmp -s "$T/none.tar" "$T/no2.tar"
"${P[@]}" tar --english-only --voice-control yes --model iPhone1,1 --out "$T/yes.tar" --stamp "$T/no-stamp" > "$T/yes.out" 2>&1
"${P[@]}" tar --english-only --voice-control yes --model iPhone1,2 --out "$T/yes2.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
check "--voice-control yes packs for the iPhone" test -s "$T/yes.tar"
check "--model iPhone1,2 makes the same Voice Control tar as iPhone1,1 (N82AP includes M68AP)" cmp -s "$T/yes.tar" "$T/yes2.tar"
"${P[@]}" tar --device iPod1,1 "${TI[@]}" --english-only --out "$T/inone.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
"${P[@]}" tar --device iPod1,1 "${TI[@]}" --english-only --voice-control yes --model iPod2,1 --out "$T/iyes.tar" --stamp "$T/no-stamp" > "$T/iyes.out" 2>&1
check "--voice-control yes --model iPod2,1 packs for the iPod touch 2G" test -s "$T/iyes.tar"
cat > "$T/members.py" <<'EOF'
import hashlib, plistlib, sys, tarfile
def mem(p):
    t = tarfile.open(p)
    out = {}
    for m in t.getmembers():
        data = t.extractfile(m).read() if m.isfile() else None
        out[m.name] = (m.mode, hashlib.sha1(data).hexdigest() if data is not None else "dir", data)
    return out
a, b = mem(sys.argv[1]), mem(sys.argv[2])
vc_root, plist, vd = sys.argv[3], sys.argv[4], sys.argv[5] == "yes"
VS = "System/Library/PrivateFrameworks/VoiceServices.framework"
PL = "System/Library/VoiceServices/PlugIns"
SB = "System/Library/CoreServices/SpringBoard.app"
diff = sorted(k for k in set(a) | set(b) if a.get(k, (0, 0))[:2] != b.get(k, (0, 0))[:2])
bad = []
for k in diff:
    if k == VS + "/VoiceServices":
        if b[k][:2] != (0o755, hashlib.sha1(open(vc_root + "/" + k, "rb").read()).hexdigest()):
            bad.append(k + ": not build/voicecontrol's")
    elif k.startswith(PL):
        if "VoiceDial" in k and not vd:
            bad.append(k + ": VoiceDial on an iPod")
        if k.endswith(("/Base", "/iPod", "/VoiceDial")) and b[k][1] != hashlib.sha1(open(vc_root + "/" + k, "rb").read()).hexdigest():
            bad.append(k + ": not build/voicecontrol's")
    elif k.startswith(VS + "/RecognitionResources"):
        pass
    elif k.startswith(SB + "/") and k.endswith("/Jibbler.strings"):
        pass
    elif k.startswith(SB + "/") and k.endswith(".lproj") and k not in a:
        pass
    elif k == SB + "/" + plist:
        d = plistlib.loads(b[k][2])
        caps = d.get("capabilities", {})
        if caps.get("voice-control") is not True:
            bad.append(k + ": no voice-control")
    elif k in (VS + "/RecognitionResources", PL, "System/Library/VoiceServices"):
        pass
    else:
        bad.append(k + ": unexpected")
need = [VS + "/VoiceServices", PL + "/Base.vsplugin/Base", PL + "/iPod.vsplugin/iPod", SB + "/" + plist,
        VS + "/RecognitionResources/Express/en-US.bin"] + ([PL + "/VoiceDial.vsplugin/VoiceDial"] if vd else [])
bad += [n + ": missing" for n in need if n not in diff]
if not any(k.endswith("/Jibbler.strings") for k in diff):
    bad.append("no Jibbler.strings")
if bad:
    print("\n".join(bad))
sys.exit(1 if bad else 0)
EOF
check "iPhone: --voice-control yes changes only VoiceServices, plug-ins with VoiceDial, recognition data, Jibbler.strings, M68AP.plist" \
    python3 -I -B "$T/members.py" "$T/none.tar" "$T/yes.tar" "$V/rootfs" M68AP.plist yes
check "iPod touch 2G: the same without VoiceDial, and voice-control in N72AP.plist" \
    python3 -I -B "$T/members.py" "$T/inone.tar" "$T/iyes.tar" "$V/rootfs" N72AP.plist no
check "iPhone: M68AP.plist gets voice-control and keeps accessibility" python3 -I -B - "$T/yes.tar" <<'EOF'
import plistlib, sys, tarfile
t = tarfile.open(sys.argv[1])
d = plistlib.loads(t.extractfile("System/Library/CoreServices/SpringBoard.app/M68AP.plist").read())
c = d["capabilities"]
sys.exit(0 if c.get("voice-control") is True and c.get("accessibility") is True and c.get("microphone") is True else 1)
EOF
"${P[@]}" tar --device iPod1,1 "${TI[@]}" --english-only --voice-control yes --out "$T/i1.tar" --stamp "$T/no-stamp" > "$T/i1.out" 2>&1
check "--voice-control yes refuses the iPod touch 1G (no microphone)" bash -c "[[ ! -e '$T/i1.tar' ]] && grep -q 'no microphone' '$T/i1.out'"
"${P[@]}" tar --english-only --voice-control yes --model iPod2,1 --out "$T/m.tar" --stamp "$T/no-stamp" > "$T/m.out" 2>&1
check "--model iPod2,1 with --device iPhone1,1 is refused" bash -c "[[ ! -e '$T/m.tar' ]] && grep -q 'takes the iPod1,1 payload' '$T/m.out'"
mkdir -p "$T/root1/stage"; ln -s "$REPO/stage/rootfs" "$T/root1/stage/rootfs"; ln -s "$REPO/vot" "$T/root1/vot"
"${P[@]}" tar --root "$T/root1" --english-only --voice-control yes --out "$T/r1.tar" --stamp "$T/no-stamp" > "$T/r1.out" 2>&1
check "--voice-control yes without a Voice Control build refuses, naming build_voicecontrol.sh" \
    bash -c "[[ ! -e '$T/r1.tar' ]] && grep -q 'build_voicecontrol.sh' '$T/r1.out'"
check "payload.py report says Voice Control is on only with --voice-control yes" \
    bash -c "${P[*]} report --english-only --voice-control yes | grep -q '^Voice Control: on' && ! ${P[*]} report --english-only | grep -q 'Voice Control'"
mkdir -p "$T/root3/stage" "$T/root3/build/firstboot"
ln -s "$REPO/stage/rootfs" "$T/root3/stage/rootfs"; ln -s "$REPO/vot" "$T/root3/vot"; ln -s "$V" "$T/root3/build/voicecontrol"
cp "$REPO/stage/rootfs/usr/lib/libAccessibility.dylib" "$T/root3/build/firstboot/vot2g-firstboot"
touch -t 200001010000 "$T/mark_old"
"${P[@]}" stamp --root "$T/root3" --newer-than "$T/mark_old" --out "$T/stamped" > /dev/null 2>&1
check "payload.py stamp lists the Voice Control binaries under voicecontrol:" \
    bash -c "grep -q '  voicecontrol:$VS_REL$' '$T/stamped' && grep -q '  voicecontrol:$PL/VoiceDial.vsplugin/VoiceDial$' '$T/stamped'"
"${P[@]}" tar --root "$T/root3" --english-only --voice-control yes --out "$T/s3.tar" --stamp "$T/stamped" > "$T/s3.out" 2>&1
check "with that stamp, --voice-control yes packs (checked against the stamp)" test -s "$T/s3.tar"
grep -v voicecontrol: "$T/stamped" > "$T/stamp_novc"
"${P[@]}" tar --root "$T/root3" --english-only --voice-control yes --out "$T/s4.tar" --stamp "$T/stamp_novc" > "$T/s4.out" 2>&1
check "with a stamp that does not list them, --voice-control yes refuses the binaries" test ! -e "$T/s4.tar"
"${P[@]}" tar --root "$T/root3" --english-only --out "$T/s5.tar" --stamp "$T/stamp_novc" > /dev/null 2>&1
check "the same stamp still packs without Voice Control" test -s "$T/s5.tar"

# ------------------------------------------------------------------ bootstrap.sh
A=(--dry-run --yes --skip-deps --touch-typing no --direct-touch-typing no --skip-decompile --no-update-lik --lik-dir "$T/lik")
bash ./bootstrap.sh "${A[@]}" --voice-control maybe > "$T/b0.out" 2>&1
check "bootstrap.sh --voice-control takes only yes or no" grep -q -- '--voice-control takes yes or no' "$T/b0.out"
bash ./bootstrap.sh "${A[@]}" --device iPod1,1 --voice-control yes > "$T/b4.out" 2>&1
check "bootstrap.sh refuses --voice-control yes for the iPod touch 1G" grep -q 'no microphone' "$T/b4.out"
bash ./bootstrap.sh "${A[@]}" > "$T/b1.out" 2>&1
bash ./bootstrap.sh "${A[@]}" --voice-control no > "$T/b2.out" 2>&1
bash ./bootstrap.sh "${A[@]}" --voice-control yes > "$T/b3.out" 2>&1
norm() { sed -e 's/^VOT2G bootstrap on .*/X/' -e 's/BOOTSTRAP DONE in [0-9]* s/BOOTSTRAP DONE/' "$1"; }
check "bootstrap.sh dry run: --voice-control no is the same as without" diff <(norm "$T/b1.out") <(norm "$T/b2.out")
check "bootstrap.sh dry run: --voice-control yes gets the firmware, builds, and passes the option to the payload" \
    bash -c "grep -q 'Firmware: Voice Control' '$T/b3.out' && grep -q 'Firmware: VoiceDial for Voice Control' '$T/b3.out' && grep -q 'build_voicecontrol.sh' '$T/b3.out' \
             && grep -q 'payload.py tar .*--voice-control yes --model iPhone1.,1' '$T/b3.out' && ! grep -v 'VOT2G repo:' '$T/b1.out' | grep -q -i -e 'voice-control' -e voicecontrol -e VoiceDial"

# ------------------------------------------------------------------ the speech check and the device check
check "build_speechcmp.sh builds the armv6 speech check" bash "$HERE/build_speechcmp.sh"
check "the speech check imports only CoreFoundation, libobjc and libSystem" \
    bash -c "[[ \$(otool -L '$REPO/build/speechcmp/vot2g-speechcmp' | tail -n +2 | wc -l) -eq 3 ]] && lipo -info '$REPO/build/speechcmp/vot2g-speechcmp' | grep -q armv6"
mkdir -p "$T/bin" "$T/pbin"
cat > "$T/bin/ssh" <<'EOF'
#!/bin/bash
cmd="${!#}"
echo "ssh $cmd" >> "$STUB_LOG"
cmd="${cmd//\/var\//$FAKE/var/}"; cmd="${cmd//\/System\//$FAKE/System/}"
PATH="$PBIN:$PATH" exec bash -c "$cmd"
EOF
cat > "$T/bin/scp" <<'EOF'
#!/bin/bash
src="${@: -2:1}"; dst="${!#}"
echo "scp $src $dst" >> "$STUB_LOG"
[[ $src == *:* ]] && src="$FAKE${src#*:}"
[[ $dst == *:* ]] && dst="$FAKE${dst#*:}"
cp "$src" "$dst"
EOF
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
cat > "$T/pbin/launchctl" <<'EOF'
#!/bin/bash
p=$(cat "$FAKE/sbpid")
if [[ -f $FAKE/crashing ]]; then p=$((p + 1)); echo $p > "$FAKE/sbpid"; touch "$FAKE/var/mobile/Library/Logs/CrashReporter/SpringBoard_$p.plist"; fi
printf 'PID\tStatus\tLabel\n%s\t-\tcom.apple.SpringBoard\n77\t-\tcom.apple.voiced\n' "$p"
EOF
printf '#!/bin/sh\necho "Darwin iPhone 9.4.0 Darwin Kernel Version 9.4.0: root:xnu-1228.12.14~1/RELEASE_ARM_S5L8900X iPhone1,1 arm M68AP Darwin"\n' > "$T/pbin/uname"
# the speech check on the stand-in phone: writes the same audio for either build, unless $FAKE/differ
cat > "$T/pbin/vot2g-speechcmp-stub" <<'EOF'
#!/bin/bash
out="$2"; shift 2
echo "vot2g-speechcmp $*" > "$out/log.txt"
for l in "${@:-en-US}"; do for c in 000-0 000-1; do
    echo "audio $l $c" > "$out/$l-$c.aiff"; printf 'case %s-%s\n  start\n  range 0 5\n  finish 1 error no 0\n' "$l" "$c" >> "$out/log.txt"
done; done
[[ -f $FAKE/differ && $out == *out-vc ]] && echo changed >> "$out/en-US-000-1.aiff"
exit 0
EOF
chmod +x "$T"/bin/* "$T"/pbin/*
mk_phone() {
    mkdir -p "$1/var/mobile/Library/Logs/CrashReporter" "$1/var/log" "$1/var/root" \
             "$1/System/Library/PrivateFrameworks/VoiceServices.framework/RecognitionResources/Express" \
             "$1/System/Library/CoreServices/SpringBoard.app"
    for p in Base iPod VoiceDial; do mkdir -p "$1/System/Library/VoiceServices/PlugIns/$p.vsplugin"; cp "$V/rootfs/$PL/$p.vsplugin/$p" "$1/System/Library/VoiceServices/PlugIns/$p.vsplugin/"; done
    cp "$VS" "$1/$VS_REL"
    : > "$1/System/Library/PrivateFrameworks/VoiceServices.framework/RecognitionResources/Express/en-US.bin"
    printf '<plist><dict><key>capabilities</key><dict><key>voice-control</key><true/></dict></dict></plist>\n' > "$1/System/Library/CoreServices/SpringBoard.app/M68AP.plist"
    echo 41 > "$1/sbpid"; echo "Dec 14 boot" > "$1/var/log/syslog"
}
export STUB_LOG FAKE PBIN="$T/pbin"
mkdir -p "$T/repo/build/speechcmp" "$T/repo/stage/rootfs/$(dirname "$VS_REL")" "$T/repo/build/voicecontrol/rootfs/$(dirname "$VS_REL")"
cp "$T/pbin/vot2g-speechcmp-stub" "$T/repo/build/speechcmp/vot2g-speechcmp"
cp "$REPO/stage/rootfs/$VS_REL" "$T/repo/stage/rootfs/$VS_REL"; cp "$VS" "$T/repo/build/voicecontrol/rootfs/$VS_REL"
run_dc() { PATH="$T/bin:$PATH" VOT2G_REPO="$T/repo" bash "$HERE/voicecontrol_device_check.sh" "$@" --host root@phone; }

FAKE="$T/ph1"; STUB_LOG="$T/log1"; : > "$STUB_LOG"; mk_phone "$FAKE"
run_dc status > "$T/dc_status.out" 2>&1; rc=$?
check "device check status: NOTE, Voice Control VoiceServices, the three plug-ins, en-US data, the capability, voiced running" \
    bash -c "[[ $rc == 0 ]] && tail -1 '$T/dc_status.out' | grep -q '^NOTE' && grep -q 'Voice Control VoiceServices is installed' '$T/dc_status.out' \
             && grep -q 'VoiceDial plug-in is installed' '$T/dc_status.out' && grep -q 'for: en-US' '$T/dc_status.out' \
             && grep -q 'M68AP.plist has the voice-control capability' '$T/dc_status.out' && grep -q 'voiced is running, process 77' '$T/dc_status.out'"
check "device check status copies nothing to the phone" bash -c "! grep -q 'scp .* root@phone:' '$STUB_LOG'"
run_dc watch --wait 20 > "$T/dc_watch.out" 2>&1; rc=$?
check "device check watch: PASS when SpringBoard and voiced stay up, and it says to hold Home and say play songs" \
    bash -c "[[ $rc == 0 ]] && tail -1 '$T/dc_watch.out' | grep -q '^PASS' && grep -q 'hold the Home button' '$T/dc_watch.out' && grep -q 'play songs' '$T/dc_watch.out'"
touch "$FAKE/crashing"
run_dc watch --wait 20 > "$T/dc_watch2.out" 2>&1; rc=$?
check "device check watch: FAIL when SpringBoard crashes" bash -c "[[ $rc == 1 ]] && tail -1 '$T/dc_watch2.out' | grep -q '^FAIL:.*SpringBoard'"
rm -f "$FAKE/crashing"
# the stand-in speech check runs as ./vot2g-speechcmp in the phone folder
run_dc speech --langs en-US,fr-FR > "$T/dc_speech.out" 2>&1; rc=$?
check "device check speech: PASS when both builds render the same (two languages)" \
    bash -c "[[ $rc == 0 ]] && tail -1 '$T/dc_speech.out' | grep -q '^PASS' && grep -q '4 of 4 audio files' '$T/dc_speech.out'"
check "device check speech: removes its folder from the phone" test ! -e "$FAKE/var/root/vot2g-speechcmp"
touch "$FAKE/differ"
run_dc speech > "$T/dc_speech2.out" 2>&1; rc=$?
check "device check speech: FAIL when one audio file differs" \
    bash -c "[[ $rc == 1 ]] && tail -1 '$T/dc_speech2.out' | grep -q '^FAIL' && grep -q 'differs: en-US-000-1.aiff' '$T/dc_speech2.out'"
check "voicecontrol_device_check.sh --dry-run sends nothing" \
    bash -c "PATH='$T/bin:$PATH' bash '$HERE/voicecontrol_device_check.sh' status --dry-run --host root@phone | tail -1 | grep -q '^NOTE: dry run'"

echo "test_voicecontrol: $PASS passed, $FAIL failed"
[[ $FAIL == 0 ]]
