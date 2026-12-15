#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests of VOT2G's opt-in Zoom for iPhone OS 3.1.3 (bootstrap.sh --zoom yes; docs/zoom-313.md), on the
# build machine, without a phone.
#
#   scripts/vot2g/test_zoom.sh [-v]
#
# Needs the 3GS firmware (vot/3gs_3.1.3), the armv6 toolchain, ldid and llvm-objdump, and VOT2G_PYTHON
# with capstone, lief and unicorn. It runs scripts/vot2g/build_zoom.sh (build/zoom) first.
# Checks:
#   * the translation is reproducible (a second run gives the same bytes), and scripts/vot2g/zoom_verify.py
#     passes (static checks, every adr site, the emulation difftest, and with tmp_rootfs/2g_dyld_shared_cache_armv6
#     the link and Objective-C checks against the 2G cache and VOT2G's own libraries);
#   * without unicorn (a sitecustomize blocks the import): zoom_verify.py's adr check fails with a sentence and
#     the summary line is still printed; --skip-adr --skip-difftest pass; build_zoom.sh passes with a warning
#     and runs the static checks; a checker that dies before its summary stops build_zoom.sh, which shows the
#     end of verify.log; VOT2G_TESTING_OFF=1 skips the checks and builds the same ZoomTouch;
#   * the checks have teeth: a translation with three immediates changed fails the difftest, one with a
#     broken trampoline fails the static check, and a method taken away from CAWindowServer, from VOT2G's
#     SCRCGestureEvent or from SpringBoard fails the Objective-C checks;
#   * AccessibilitySettings: scripts/build_accessibility_settings.sh without flags is byte-identical to
#     build_m3.sh's former build_local.sh call; with -DVO2G_HIDE_ZOOM=0 it differs and has the Zoom-row
#     marker, without it has none;
#   * payload.py: --zoom no gives the same tar as no option (with build/zoom present); --zoom yes adds
#     exactly ZoomTouch.bundle (its folders, Info.plist from the firmware, ZoomTouch from build/zoom) and
#     swaps in the Zoom AccessibilitySettings; it refuses a missing Zoom build, an AccessibilitySettings
#     without the Zoom row, and (with a build stamp) Zoom binaries the stamp does not list; stamp lists
#     them when they are newer than the build start;
#   * bootstrap.sh: --zoom takes only yes or no, and its dry run with --zoom no is the same as without;
#   * zoom_device_check.sh against a stand-in phone (ssh and scp stubbed onto a folder): status changes
#     nothing; on passes when SpringBoard stays up and ZoomTouch logs its start, keeping every other
#     setting; on with VoiceOver on stops and changes nothing; on with SpringBoard crashing fails and
#     switches Zoom off again; off passes.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-zoom-test.XXXXXX")" && pwd -P)"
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
Z="$REPO/build/zoom"; ZT="$Z/ZoomTouch.bundle/ZoomTouch"; ASZ="$Z/AccessibilitySettings.bundle/AccessibilitySettings"
ORIG="$REPO/vot/3gs_3.1.3/System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch"
CACHE_2G="$REPO/tmp_rootfs/2g_dyld_shared_cache_armv6"
AS_REL="System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"

# ------------------------------------------------------------------ build and verify
check "build_zoom.sh builds and its checks pass" bash "$HERE/build_zoom.sh"
mkdir -p "$T/again"   # (same file name: ldid takes the signature's identifier from it)
"$PY" -B "$REPO/scripts/armv6_421/thumb2_armv6.py" --input "$ORIG" --output "$T/again/ZoomTouch" --report "$T/again.json" \
    --ldid "$LDID" --llvm-objdump "$LLVM_OBJDUMP" > /dev/null 2>&1
check "the translation is reproducible (a second run, byte-identical)" cmp -s "$ZT" "$T/again/ZoomTouch"
check "the translated ZoomTouch is a signed armv6 bundle (payload.py's own test)" \
    python3 -I -B -c "import sys; sys.path.insert(0, '$HERE'); import payload; sys.exit(0 if payload.is_armv6_macho('$ZT')[0] else 1)"
check "zoom_verify.py: static, adr and difftest pass" "$PY" -B "$HERE/zoom_verify.py" --only static,adr,difftest --out "$T/v1.txt"

# ------------------------------------------------------------------ without unicorn
# A sitecustomize on PYTHONPATH makes "import unicorn" fail, as in a .venv-vot2g made without it; another one
# makes importing difftest raise a RuntimeError, so the checker dies before its summary line.
mkdir -p "$T/nounicorn" "$T/crash"
cat > "$T/nounicorn/sitecustomize.py" <<'PYEOF'
import sys
class _NoUnicorn:
    def find_spec(self, name, path=None, target=None):
        if name == "unicorn" or name.startswith("unicorn."):
            raise ImportError("No module named 'unicorn' (blocked by test_zoom.sh)")
        return None
sys.meta_path.insert(0, _NoUnicorn())
PYEOF
cat > "$T/crash/sitecustomize.py" <<'PYEOF'
import sys
class _Crash:
    def find_spec(self, name, path=None, target=None):
        if name == "difftest":
            raise RuntimeError("test_zoom.sh: a checker crash")
        return None
sys.meta_path.insert(0, _Crash())
PYEOF
PYTHONPATH="$T/nounicorn" "$PY" -c 'import unicorn' > /dev/null 2>&1 && fail "the sitecustomize does not block unicorn" || pass "the sitecustomize blocks unicorn"
PYTHONPATH="$T/nounicorn" "$PY" -B "$HERE/zoom_verify.py" --only static,adr --out "$T/nu1.txt" > "$T/nu1.out" 2>&1; rc=$?
check "without unicorn, the adr check fails with a sentence, not a traceback, and the summary line is printed" \
    bash -c "[[ $rc == 1 ]] && grep -q 'FAIL adr: cannot run without unicorn' '$T/nu1.out' && grep -q '^zoom_verify: 1 checks failed' '$T/nu1.out' && ! grep -q Traceback '$T/nu1.out'"
PYTHONPATH="$T/nounicorn" "$PY" -B "$HERE/zoom_verify.py" --skip-adr --skip-difftest --out "$T/nu2.txt" > "$T/nu2.out" 2>&1; rc=$?
check "without unicorn, --skip-adr --skip-difftest pass and say what was left out" \
    bash -c "[[ $rc == 0 ]] && grep -q 'INFO left out on purpose: adr, difftest' '$T/nu2.out' && grep -q '^OK   input ' '$T/nu2.out' && ! grep -q -E 'PC-relative address computations|difftest \\(seed' '$T/nu2.out'"
PYTHONPATH="$T/nounicorn" bash "$HERE/build_zoom.sh" > "$T/nu3.out" 2>&1; rc=$?
check "build_zoom.sh without unicorn: passes, warns that the adr check and the emulation test are skipped, runs the static checks" \
    bash -c "[[ $rc == 0 ]] && grep -q 'no unicorn in .*adr check and the emulation test are skipped' '$T/nu3.out' && grep -q 'OK   input ' '$T/nu3.out' && grep -q 'zoom_verify: all checks passed' '$T/nu3.out'"
PYTHONPATH="$T/crash" bash "$HERE/build_zoom.sh" > "$T/cr.out" 2>&1; rc=$?
check "build_zoom.sh: a checker that dies without its summary stops the build and shows the end of verify.log" \
    bash -c "[[ $rc != 0 ]] && grep -q 'the checker stopped without its summary' '$T/cr.out' && grep -q 'RuntimeError: test_zoom.sh: a checker crash' '$T/cr.out' && grep -q 'the Zoom checks failed' '$T/cr.out'"
VOT2G_TESTING_OFF=1 PYTHONPATH="$T/crash" bash "$HERE/build_zoom.sh" > "$T/to.out" 2>&1; rc=$?
check "build_zoom.sh with VOT2G_TESTING_OFF=1: builds, skips the checks (even a crashing checker) and says so" \
    bash -c "[[ $rc == 0 ]] && grep -q 'the Zoom checks are skipped (--testing-off)' '$T/to.out' && ! grep -q -E '^zoom_verify: |^(OK|FAIL) |the checker stopped' '$T/to.out'"
check "after the --testing-off build, the binaries are the same as the checked build's" cmp -s "$ZT" "$T/again/ZoomTouch"
bash "$HERE/build_zoom.sh" > /dev/null 2>&1 || fail "build_zoom.sh did not pass again after the no-unicorn cases"
if [[ -f $CACHE_2G ]]; then
    TG=(--target "iPhone1,1 cache=-,$CACHE_2G")
    check "zoom_verify.py: link and Objective-C checks pass against the 2G cache and VOT2G's own libraries" \
        "$PY" -B "$HERE/zoom_verify.py" --only target "${TG[@]}" --out "$T/v2.txt"
    # each of these is a selector ZoomTouch sends and the class implements on the 3GS
    for drop in CAWindowServer:contextWithOptions: CAWindowServerDisplay:clientPortAtPosition: SCRCGestureEvent:fingerWithIdentifier: \
                SCRCThread:performSelector:onTarget:count:objects: SCRCTargetSelectorTimer:dispatchAfterDelay:; do
        ! "$PY" -B "$HERE/zoom_verify.py" --only target "${TG[@]}" --test-drop "$drop" --out "$T/v3.txt" > /dev/null 2>&1 \
            && grep -q "MISSING.*${drop#*:}" "$T/v3.txt" && pass "a missing $drop fails the Objective-C checks" \
            || fail "a missing $drop is not caught"
    done
else
    echo "note: no $CACHE_2G; the link and Objective-C checks are skipped"
fi
SB_ROOTFS="${VOT2G_ZOOM_TEST_ROOTFS:-}"   # a target 3.1.3 root filesystem with SpringBoard (optional)
if [[ -n $SB_ROOTFS && -n ${VOT2G_ZOOM_TEST_REF_SB:-} ]]; then
    check "with SpringBoard: the Objective-C checks pass" "$PY" -B "$HERE/zoom_verify.py" --only target --target "t=$SB_ROOTFS" \
        --ref-springboard "$VOT2G_ZOOM_TEST_REF_SB" --out "$T/v4.txt"
    ! "$PY" -B "$HERE/zoom_verify.py" --only target --target "t=$SB_ROOTFS" --ref-springboard "$VOT2G_ZOOM_TEST_REF_SB" \
        --test-drop SBAwayController:isMakingEmergencyCall --out "$T/v5.txt" > /dev/null 2>&1 \
        && pass "a missing SBAwayController isMakingEmergencyCall is caught" || fail "a missing SBAwayController isMakingEmergencyCall is not caught"
fi

# teeth: corrupt three immediates in reached translated code, and one trampoline
mkdir -p "$T/bad/ZoomTouch.bundle" "$T/bad2/ZoomTouch.bundle"
"$PY" -B - "$ZT" "$Z/ZoomTouch.report.json" "$T/bad/ZoomTouch.bundle/ZoomTouch" "$T/bad2/ZoomTouch.bundle/ZoomTouch" <<'EOF'
import json, struct, sys
src, rep, out, out2 = sys.argv[1:5]
raw = bytearray(open(src, "rb").read())
r = json.load(open(rep))
m = {int(k, 16): int(v, 16) for k, v in r["map"].items()}
entries = sorted(int(x, 16) for x in r["entries"])
done = 0
for e in entries[1::7]:           # spread over the image
    a = m[e]
    for k in range(12):           # the first ARM data-processing immediate near the entry: add/sub/mov rd, #imm
        w = struct.unpack_from("<I", raw, a + 4 * k)[0]
        if (w >> 28) == 0xE and ((w >> 25) & 7) == 1 and ((w >> 21) & 0xF) in (2, 4, 13) and (w & 0xFF):
            struct.pack_into("<I", raw, a + 4 * k, w ^ 0x1)
            done += 1
            break
    if done == 3:
        break
open(out, "wb").write(raw)
raw2 = bytearray(open(src, "rb").read())
e = entries[len(entries) // 2]
arm_at = e + 4 if (e & 3) == 0 else e + 2
w = struct.unpack_from("<I", raw2, arm_at)[0]
struct.pack_into("<I", raw2, arm_at, (w & 0xFF000000) | ((w + 1) & 0xFFFFFF))   # b to the wrong place
open(out2, "wb").write(raw2)
sys.exit(0 if done == 3 else 1)
EOF
for d in bad bad2; do cp "$Z/ZoomTouch.report.json" "$T/$d/"; mkdir -p "$T/$d/AccessibilitySettings.bundle"; cp "$ASZ" "$T/$d/AccessibilitySettings.bundle/"; done
! "$PY" -B "$HERE/zoom_verify.py" --zoom-dir "$T/bad" --only difftest --out "$T/bad.txt" > /dev/null 2>&1 \
    && grep -q '[1-9][0-9]* MISMATCHES' "$T/bad.txt" && pass "three changed immediates are caught by the difftest" \
    || fail "three changed immediates are not caught by the difftest"
! "$PY" -B "$HERE/zoom_verify.py" --zoom-dir "$T/bad2" --only static --out "$T/bad2.txt" > /dev/null 2>&1 \
    && grep -q 'no trampoline to its translation' "$T/bad2.txt" && pass "a broken trampoline is caught by the static check" \
    || fail "a broken trampoline is not caught by the static check"

# ------------------------------------------------------------------ AccessibilitySettings
S=src/AccessibilitySettings
mkdir -p "$T/as_old" "$T/as_new" "$T/as_zoom"
bash scripts/build_local.sh --type bundle --out "$T/as_old/AccessibilitySettings" --objc --cflag -Wall --cflag -Wextra \
  --ldflag -no_objc_category_merging \
  --framework Foundation --framework UIKit --framework CoreFoundation --framework CoreGraphics \
  --pframework Preferences --pframework SpringBoardServices --pframework GraphicsServices \
  --pframework AXRuntime --pframework UIAccessibility --lib Accessibility \
  --ldflag -exported_symbols_list --ldflag "$REPO/$S/exports.txt" \
  $S/AccessibilitySettingsController.m $S/VoiceOverController.m $S/ZoomController.m $S/AXHeaderValueCell.m \
  $S/AccessibilityListController.m $S/TripleClickController.m $S/VoiceOverGestureHelpView.m > /dev/null 2>&1
bash scripts/build_accessibility_settings.sh "$T/as_new/AccessibilitySettings" > /dev/null 2>&1
bash scripts/build_accessibility_settings.sh "$T/as_zoom/AccessibilitySettings" --cflag -DVO2G_HIDE_ZOOM=0 > /dev/null 2>&1
check "build_accessibility_settings.sh without flags = build_m3.sh's former call, byte for byte" cmp -s "$T/as_old/AccessibilitySettings" "$T/as_new/AccessibilitySettings"
check "the default AccessibilitySettings has no Zoom-row marker" bash -c "! grep -q -a 'VOT2G Zoom row: shown' '$T/as_new/AccessibilitySettings'"
check "the Zoom AccessibilitySettings differs and has the marker" bash -c "! cmp -s '$T/as_new/AccessibilitySettings' '$T/as_zoom/AccessibilitySettings' && grep -q -a 'VOT2G Zoom row: shown' '$T/as_zoom/AccessibilitySettings'"
check "build_m3.sh builds AccessibilitySettings through build_accessibility_settings.sh" grep -q 'scripts/build_accessibility_settings.sh" "$STAGE/$SETTINGS_REL/AccessibilitySettings"$' scripts/build_m3.sh

# ------------------------------------------------------------------ payload.py
P=(python3 -I -B "$HERE/payload.py")
"${P[@]}" tar --english-only --out "$T/none.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
"${P[@]}" tar --english-only --zoom no --out "$T/no.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
"${P[@]}" tar --english-only --zoom yes --out "$T/yes.tar" --stamp "$T/no-stamp" > /dev/null 2>&1
check "--zoom no makes the same tar as no option (build/zoom present)" cmp -s "$T/none.tar" "$T/no.tar"
check "--zoom yes adds ZoomTouch.bundle and swaps AccessibilitySettings, nothing else" python3 -I -B - "$T/no.tar" "$T/yes.tar" "$ZT" "$ASZ" <<'EOF'
import hashlib, sys, tarfile
def mem(p):
    t = tarfile.open(p)
    return {m.name: (m.mode, hashlib.sha1(t.extractfile(m).read()).hexdigest() if m.isfile() else "dir") for m in t.getmembers()}
a, b = mem(sys.argv[1]), mem(sys.argv[2])
zt = hashlib.sha1(open(sys.argv[3], "rb").read()).hexdigest()
asz = hashlib.sha1(open(sys.argv[4], "rb").read()).hexdigest()
B = "System/Library/SpringBoardPlugins/ZoomTouch.bundle"
diff = {k for k in set(a) | set(b) if a.get(k) != b.get(k)}
want = {"System/Library/SpringBoardPlugins", B, B + "/Info.plist", B + "/ZoomTouch",
        "System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"}
ok = diff == want and b[B + "/ZoomTouch"] == (0o755, zt) and b[B + "/Info.plist"][0] == 0o644 \
    and b["System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"] == (0o755, asz)
sys.exit(0 if ok else 1)
EOF
check "payload.py report says Zoom is on only with --zoom yes" bash -c "${P[*]} report --english-only --zoom yes | grep -q '^Zoom: on' && ! ${P[*]} report --english-only | grep -q -i zoom"
# a root without build/zoom, and one whose AccessibilitySettings has no Zoom row
mkdir -p "$T/root1/stage" "$T/root2/build/zoom/ZoomTouch.bundle" "$T/root2/build/zoom/AccessibilitySettings.bundle" "$T/root2/stage"
for r in root1 root2; do ln -s "$REPO/stage/rootfs" "$T/$r/stage/rootfs"; ln -s "$REPO/vot" "$T/$r/vot"; done
cp "$ZT" "$T/root2/build/zoom/ZoomTouch.bundle/"; cp "$REPO/stage/rootfs/$AS_REL" "$T/root2/build/zoom/AccessibilitySettings.bundle/"
"${P[@]}" tar --root "$T/root1" --english-only --zoom yes --out "$T/r1.tar" --stamp "$T/no-stamp" > "$T/r1.out" 2>&1
check "--zoom yes without a Zoom build refuses, naming build_zoom.sh" bash -c "[[ ! -e '$T/r1.tar' ]] && grep -q 'build_zoom.sh' '$T/r1.out'"
"${P[@]}" tar --root "$T/root2" --english-only --zoom yes --out "$T/r2.tar" --stamp "$T/no-stamp" > "$T/r2.out" 2>&1
check "--zoom yes with an AccessibilitySettings without the Zoom row refuses" bash -c "[[ ! -e '$T/r2.tar' ]] && grep -q 'VO2G_HIDE_ZOOM=0' '$T/r2.out'"
# the build stamp
python3 -I -B - "$REPO" "$T/stamp_old" <<'EOF'
import hashlib, os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts", "vot2g"))
import payload
lines = []
for dest, src in payload.vot2g_executables(os.path.join(sys.argv[1], "stage", "rootfs")):
    lines.append("%s  %s" % (hashlib.sha256(open(src, "rb").read()).hexdigest(), dest))
open(sys.argv[2], "w").write("# test stamp without Zoom\n" + "\n".join(lines) + "\n")
EOF
"${P[@]}" tar --english-only --zoom yes --out "$T/s1.tar" --stamp "$T/stamp_old" > "$T/s1.out" 2>&1
check "with a build stamp that does not list them, --zoom yes refuses the Zoom binaries" bash -c "[[ ! -e '$T/s1.tar' ]] && grep -q 'ZoomTouch: not the binary' '$T/s1.out'"
"${P[@]}" tar --english-only --zoom no --out "$T/s2.tar" --stamp "$T/stamp_old" > /dev/null 2>&1
check "the same stamp still packs --zoom no" test -s "$T/s2.tar"
# payload.py stamp in a stand-in root: this checkout's stage, build/zoom, and a first-boot job stand-in
mkdir -p "$T/root3/stage" "$T/root3/build/firstboot"
ln -s "$REPO/stage/rootfs" "$T/root3/stage/rootfs"; ln -s "$REPO/vot" "$T/root3/vot"; ln -s "$Z" "$T/root3/build/zoom"
cp "$REPO/stage/rootfs/usr/lib/libAccessibility.dylib" "$T/root3/build/firstboot/vot2g-firstboot"
touch -t 200001010000 "$T/mark_old"
"${P[@]}" stamp --root "$T/root3" --newer-than "$T/mark_old" --out "$T/stamped" > "$T/stamp.out" 2>&1
check "payload.py stamp lists the Zoom binaries when they are newer than the build start" \
    bash -c "grep -q '  zoom:System/Library/SpringBoardPlugins/ZoomTouch.bundle/ZoomTouch$' '$T/stamped' && grep -q '  zoom:$AS_REL$' '$T/stamped'"
"${P[@]}" tar --root "$T/root3" --english-only --zoom yes --out "$T/s3.tar" --stamp "$T/stamped" > "$T/s3.out" 2>&1
check "with that stamp, --zoom yes packs (checked against the stamp)" bash -c "test -s '$T/s3.tar' && ! grep -q 'no build stamp' '$T/s3.out'"
mkdir -p "$T/root4/stage" "$T/root4/build/zoom/ZoomTouch.bundle" "$T/root4/build/zoom/AccessibilitySettings.bundle"
ln -s "$REPO/stage/rootfs" "$T/root4/stage/rootfs"; cp -R "$T/root3/build/firstboot" "$T/root4/build/"
cp "$ZT" "$T/root4/build/zoom/ZoomTouch.bundle/"; cp "$ASZ" "$T/root4/build/zoom/AccessibilitySettings.bundle/"
touch -t 199901010000 "$T/root4/build/zoom/ZoomTouch.bundle/ZoomTouch" "$T/root4/build/zoom/AccessibilitySettings.bundle/AccessibilitySettings"
"${P[@]}" stamp --root "$T/root4" --newer-than "$T/mark_old" --out "$T/stamped2" > /dev/null 2>&1
check "payload.py stamp leaves out Zoom binaries older than the build start (and still stamps the rest)" \
    bash -c "grep -q 'AccessibilitySettings.bundle/AccessibilitySettings$' '$T/stamped2' && ! grep -q 'zoom:' '$T/stamped2'"

# ------------------------------------------------------------------ bootstrap.sh
A=(--dry-run --yes --skip-deps --touch-typing no --direct-touch-typing no --skip-decompile --no-update-lik --lik-dir "$T/lik")
bash ./bootstrap.sh "${A[@]}" --zoom maybe > "$T/b0.out" 2>&1
check "bootstrap.sh --zoom takes only yes or no" bash -c "grep -q -- '--zoom takes yes or no' '$T/b0.out'"
bash ./bootstrap.sh "${A[@]}" > "$T/b1.out" 2>&1
bash ./bootstrap.sh "${A[@]}" --zoom no > "$T/b2.out" 2>&1
bash ./bootstrap.sh "${A[@]}" --zoom yes > "$T/b3.out" 2>&1
norm() { sed -e 's/^VOT2G bootstrap on .*/X/' -e 's/BOOTSTRAP DONE in [0-9]* s/BOOTSTRAP DONE/' "$1"; }
check "bootstrap.sh dry run: --zoom no is the same as without" diff <(norm "$T/b1.out") <(norm "$T/b2.out")
check "bootstrap.sh dry run: --zoom yes builds Zoom and passes --zoom yes to the payload" \
    bash -c "grep -q 'build_zoom.sh' '$T/b3.out' && grep -q 'payload.py tar .*--zoom yes' '$T/b3.out' && ! grep -q 'build_zoom' '$T/b1.out'"

# ------------------------------------------------------------------ zoom_device_check.sh, stand-in phone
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
# SpringBoard's process number: a crashing SpringBoard gets a new one at every look, and a crash report.
p=$(cat "$FAKE/sbpid")
if [[ -f $FAKE/crashing && $(cat "$FAKE/var/mobile/Library/Preferences/zoom" 2>/dev/null) == on ]]; then
    p=$((p + 1)); echo $p > "$FAKE/sbpid"; touch "$FAKE/var/mobile/Library/Logs/CrashReporter/SpringBoard_$p.plist"
fi
printf 'PID\tStatus\tLabel\n%s\t-\tcom.apple.SpringBoard\n-\t0\tcom.apple.voiced\n' "$p"
EOF
cat > "$T/pbin/killall" <<'EOF'
#!/bin/bash
# a new SpringBoard reads the setting; ZoomTouch logs its start when Zoom is on
echo $(( $(cat "$FAKE/sbpid") + 100 )) > "$FAKE/sbpid"
z=$(python3 -I -c "import plistlib,sys; print('on' if plistlib.load(open(sys.argv[1],'rb')).get('ZoomTouchEnabled') else 'off')" "$FAKE/var/mobile/Library/Preferences/com.apple.Accessibility.plist")
echo $z > "$FAKE/var/mobile/Library/Preferences/zoom"
[[ $z == on ]] && echo "Dec 14 SpringBoard[1]: ********* ZoomTouch Starting *************" >> "$FAKE/var/log/syslog"
exit 0
EOF
printf '#!/bin/sh\necho "Darwin iPhone 9.4.0 Darwin Kernel Version 9.4.0: root:xnu-1228.12.14~1/RELEASE_ARM_S5L8900X iPhone1,1 arm M68AP Darwin"\n' > "$T/pbin/uname"
printf '#!/bin/sh\nexit 0\n' > "$T/pbin/chown"
chmod +x "$T"/bin/* "$T"/pbin/*
mk_phone() { # <dir> <voiceover on: yes|no>
    mkdir -p "$1/var/mobile/Library/Preferences" "$1/var/mobile/Library/Logs/CrashReporter" "$1/var/log" "$1/var/root" "$1/var/tmp" \
             "$1/System/Library/SpringBoardPlugins/ZoomTouch.bundle"
    cp "$ZT" "$1/System/Library/SpringBoardPlugins/ZoomTouch.bundle/"
    echo 41 > "$1/sbpid"; echo "Dec 14 boot" > "$1/var/log/syslog"
    python3 -I -c "import plistlib,sys; plistlib.dump({'VoiceOverTouchEnabled': sys.argv[2] == 'yes', 'TripleClickPreference': 1}, open(sys.argv[1],'wb'), fmt=plistlib.FMT_BINARY)" \
        "$1/var/mobile/Library/Preferences/com.apple.Accessibility.plist" "$2"
}
pref() { python3 -I -c "import plistlib,sys; d=plistlib.load(open(sys.argv[1],'rb')); print(d.get('ZoomTouchEnabled'), d.get('VoiceOverTouchEnabled'), d.get('TripleClickPreference'))" "$1/var/mobile/Library/Preferences/com.apple.Accessibility.plist"; }
DC=(bash "$HERE/zoom_device_check.sh")
export STUB_LOG FAKE PBIN="$T/pbin" VOT2G_REPO="$T/repo"
mkdir -p "$T/repo"
run_dc() { PATH="$T/bin:$PATH" VOT2G_NO_IPROXY=1 "${DC[@]}" "$@" --host root@phone; }

FAKE="$T/ph1"; STUB_LOG="$T/log1"; : > "$STUB_LOG"; mk_phone "$FAKE" no
before="$(pref "$FAKE")"
run_dc status > "$T/dc_status.out" 2>&1; rc=$?
check "device check status: exit 0, ends with NOTE, says ZoomTouch is installed and SpringBoard runs" \
    bash -c "[[ $rc == 0 ]] && tail -1 '$T/dc_status.out' | grep -q '^NOTE' && grep -q 'ZoomTouch is installed' '$T/dc_status.out' && grep -q 'SpringBoard is running, process 41' '$T/dc_status.out'"
check "device check status: names the model from uname's board (M68AP: original iPhone), not its last word" \
    bash -c "grep -q 'The phone is an original iPhone\.' '$T/dc_status.out' && ! grep -q 'Darwin' '$T/dc_status.out'"
check "device check status changes nothing" bash -c "[[ '$(pref "$FAKE")' == '$before' ]] && ! grep -q -E 'killall|scp .* root@phone:' '$STUB_LOG'"
run_dc on > "$T/dc_on.out" 2>&1; rc=$?
check "device check on: PASS when SpringBoard stays up and ZoomTouch logs its start" bash -c "[[ $rc == 0 ]] && tail -1 '$T/dc_on.out' | grep -q '^PASS: Zoom is on, ZoomTouch started'"
check "device check on: only ZoomTouchEnabled changed (VoiceOver and Triple-click kept)" bash -c "[[ '$(pref "$FAKE")' == 'True False 1' ]]"
check "device check on: a copy of the preferences is kept on the phone and here" \
    bash -c "[[ -f '$FAKE/var/root/vot2g-zoomcheck-accessibility.plist' ]] && ls '$T/repo/backups/phone/' | grep -q 'com.apple.Accessibility-'"
check "device check on: SpringBoard restarted with SIGKILL (nothing written back)" grep -q 'ssh killall -9 SpringBoard' "$STUB_LOG"
run_dc off > "$T/dc_off.out" 2>&1; rc=$?
check "device check off: PASS, Zoom off" bash -c "[[ $rc == 0 ]] && tail -1 '$T/dc_off.out' | grep -q '^PASS: Zoom is off' && [[ '$(pref "$FAKE")' == 'False False 1' ]]"

FAKE="$T/ph2"; STUB_LOG="$T/log2"; : > "$STUB_LOG"; mk_phone "$FAKE" yes
before="$(pref "$FAKE")"
run_dc on > "$T/dc_vo.out" 2>&1; rc=$?
check "device check on with VoiceOver on: stops (exit 2), NOTE, nothing changed" \
    bash -c "[[ $rc == 2 ]] && tail -1 '$T/dc_vo.out' | grep -q '^NOTE' && [[ '$(pref "$FAKE")' == '$before' ]] && ! grep -q killall '$STUB_LOG'"

FAKE="$T/ph3"; STUB_LOG="$T/log3"; : > "$STUB_LOG"; mk_phone "$FAKE" no; touch "$FAKE/crashing"
run_dc on > "$T/dc_crash.out" 2>&1; rc=$?
check "device check on with SpringBoard crashing: FAIL, and Zoom switched off again" \
    bash -c "[[ $rc == 1 ]] && tail -1 '$T/dc_crash.out' | grep -q '^FAIL: SpringBoard crashed with Zoom on' && grep -q 'Zoom is off again and SpringBoard is running' '$T/dc_crash.out' && [[ '$(pref "$FAKE")' == 'False False 1' ]]"
check "zoom_device_check.sh --dry-run sends nothing" bash -c "PATH='$T/bin:$PATH' bash '$HERE/zoom_device_check.sh' on --dry-run --host root@phone | tail -1 | grep -q '^NOTE: dry run'"

echo "test_zoom: $PASS passed, $FAIL failed"
[[ $FAIL == 0 ]]
