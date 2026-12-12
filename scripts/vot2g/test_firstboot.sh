#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of the first-boot job (src/firstboot/vot2g_firstboot.c) and of the launchd plist
# payload.py writes for it. macOS only: the job is built for this Mac with VOT2G_FIRSTBOOT_TEST, so
# its preference logic runs through this Mac's CoreFoundation against a preferences file in a
# temporary folder (an absolute path as the CFPreferences domain), and the mount wait, the change to
# mobile, the SpringBoard signal and the notifications are recorded instead of done.
#
#   scripts/vot2g/test_firstboot.sh [-v]
#
# Checks: keys are set only when missing, through libAccessibility's setters in votctl's order;
# existing values (false, 0, anything) and unrelated keys are left alone; VoiceOver is switched on
# (with its trigger file) only when it was never set; the marker stops every later run; without the
# marker a second run changes nothing; SpringBoard is restarted only when something was set; the plist
# passes plutil -lint and carries exactly the choices.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
if [[ "$(uname -s)" != Darwin ]]; then
    echo "Skipped: the host test needs macOS (CoreFoundation)."
    exit 0
fi
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-firstboot-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "${T:?}"' EXIT
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
check() { # <description> <command...>
    local d="$1"; shift
    if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi
}

JOB="$T/vot2g-firstboot-host"
cc -DVOT2G_FIRSTBOOT_TEST -Wall -Werror -Wno-incompatible-library-redeclaration -Wno-builtin-requires-header \
    -o "$JOB" "$REPO/src/firstboot/vot2g_firstboot.c" -framework CoreFoundation 2> "$T/cc.log" \
    || { cat "$T/cc.log"; echo "FAIL: the job does not build for this Mac"; exit 1; }

N=0
newcase() { # a fresh preferences path, trigger, marker and log for each case
    N=$((N + 1)); C="$T/case$N"; mkdir -p "$C"
    export VOT2G_FB_DOMAIN="$C/com.apple.Accessibility" VOT2G_FB_TRIGGER="$C/trigger" VOT2G_FB_MARKER="$C/done" \
           VOT2G_FB_LOG="$C/log" VOT2G_FB_SPRINGBOARD_PID=""
    P="$C/com.apple.Accessibility.plist"
}
pl() { # <python expression over d, the preferences>: prints it; nothing when the file is missing
    python3 -I -c 'import plistlib, sys
try: d = plistlib.load(open(sys.argv[1], "rb"))
except OSError: sys.exit(0)
r = eval(sys.argv[2]); print("" if r is None else str(r).lower() if isinstance(r, bool) else r)' "$P" "$1"
}
val() { pl "d.get('$1')"; }   # <key>: its value (true/false for booleans), nothing when absent
typ() { pl "type(d['$1']).__name__ if '$1' in d else None"; }
keys() { pl '" ".join(sorted(d))'; }
logged() { grep -qx "$1" "$C/log" 2>/dev/null; }

# 1. A fresh device, Triple-click Home only.
newcase
"$JOB" --triple-click; rc=$?
check "triple-click on fresh preferences exits 0" test "$rc" = 0
check "TripleClickChoice is 1" test "$(val TripleClickChoice)" = 1
check "TripleClickChoice is an integer" test "$(typ TripleClickChoice)" = int
check "AccessibilityEnabled is true" test "$(val AccessibilityEnabled)" = true
check "no other key is written" test "$(keys)" = "AccessibilityEnabled TripleClickChoice"
check "TripleClickChoice is set through _AXSSetTripleClickOption(1)" logged "setter _AXSSetTripleClickOption 1"
check "AccessibilityEnabled is set and announced as votctl axenabled on does" logged "notify com.apple.accessibility.status"
check "no VoiceOver setter is called" sh -c "! grep -q 'VoiceOverTouch\|ApplicationAccessibility' '$C/log'"
check "no trigger file without VoiceOver" test ! -e "$C/trigger"
check "the marker is written" test -s "$C/done"
check "the marker lists what was set" grep -qx "Set: AccessibilityEnabled TripleClickChoice" "$C/done"
check "SpringBoard is not signalled when it is not running" sh -c "! grep -q sigterm '$C/log'"

# 2. A fresh device, VoiceOver on, SpringBoard already running.
newcase; export VOT2G_FB_SPRINGBOARD_PID=123
"$JOB" --voiceover-on; rc=$?
check "voiceover-on on fresh preferences exits 0" test "$rc" = 0
for k in AccessibilityEnabled ApplicationAccessibilityEnabled VoiceOverTouchEnabled VoiceOverTouchUsageConfirmed; do
    check "$k is true" test "$(val $k)" = true
done
check "TripleClickChoice is not written without --triple-click" test -z "$(val TripleClickChoice)"
check "the setters run in the order proven on hardware: votctl on (application accessibility, VoiceOver), then confirm" test \
    "$(grep '^setter' "$C/log" | tr '\n' '|')" = \
    "setter _AXSApplicationAccessibilitySetEnabled 1|setter _AXSVoiceOverTouchSetEnabled 1|setter _AXSVoiceOverTouchSetUsageConfirmed 1|"
check "AccessibilityEnabled is set before the setters, as votctl axenabled on is run first" test \
    "$(grep -v '^become' "$C/log" | head -1)" = "notify com.apple.accessibility.status"
check "the trigger file is created (by the VoiceOver setter)" test -f "$C/trigger"
check "SpringBoard is signalled when it was running" logged "sigterm SpringBoard"
check "the marker says SpringBoard was restarted" grep -q "SpringBoard was running (pid 123)" "$C/done"
check "VoiceOver's launchd job already loaded: launchctl is not run" sh -c "! grep -q '^launchctl' '$C/log'"
check "the marker says VoiceOver's job was loaded" grep -qx "VoiceOver's launchd job was loaded." "$C/done"

# 2b. VoiceOver's launchd job not loaded (as after a live install without a reboot): launchctl loads it.
newcase; export VOT2G_FB_VOT_JOB=missing
"$JOB" --voiceover-on; rc=$?
check "voiceover-on with VoiceOver's job missing exits 0" test "$rc" = 0
check "VoiceOver's job missing: launchctl loads its plist" logged "launchctl load /System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist"
check "VoiceOver's job missing: the marker says so" grep -q "not loaded; loaded it with launchctl" "$C/done"
newcase; export VOT2G_FB_VOT_JOB=missing
"$JOB" --triple-click > /dev/null
check "triple-click alone never loads VoiceOver's job" sh -c "! grep -q '^launchctl' '$C/log'"
unset VOT2G_FB_VOT_JOB

# 3. VoiceOver already decided (off), Triple-click Home already off: nothing at all changes.
newcase; export VOT2G_FB_SPRINGBOARD_PID=123
python3 -I -c 'import plistlib, sys; plistlib.dump({"AccessibilityEnabled": False, "TripleClickChoice": 0,
    "VoiceOverTouchEnabled": False, "VoiceOverTouchSpeakingRate": 0.5}, open(sys.argv[1], "wb"), fmt=plistlib.FMT_BINARY)' "$P"
"$JOB" --triple-click --voiceover-on; rc=$?
check "both choices over existing settings exit 0" test "$rc" = 0
check "an existing AccessibilityEnabled false stays false" test "$(val AccessibilityEnabled)" = false
check "an existing TripleClickChoice 0 stays 0" test "$(val TripleClickChoice)" = 0
check "an existing VoiceOverTouchEnabled false stays false" test "$(val VoiceOverTouchEnabled)" = false
check "an unrelated key is untouched" test "$(val VoiceOverTouchSpeakingRate)" = 0.5
check "with VoiceOver already decided, application accessibility is not added" test -z "$(val ApplicationAccessibilityEnabled)"
check "with VoiceOver already decided, usage is not confirmed behind the owner's back" test -z "$(val VoiceOverTouchUsageConfirmed)"
check "no setter is called" sh -c "! grep -q '^setter' '$C/log'"
check "no trigger file when VoiceOver was already set off" test ! -e "$C/trigger"
check "nothing set, so SpringBoard is not restarted" sh -c "! grep -q sigterm '$C/log'"
check "the marker says nothing was set" grep -qx "Set: none" "$C/done"

# 4. VoiceOver never set, but Triple-click Home and AccessibilityEnabled were: VoiceOver is switched on,
#    TripleClickChoice stays, and libAccessibility's own recompute leaves AccessibilityEnabled true.
newcase
python3 -I -c 'import plistlib, sys; plistlib.dump({"AccessibilityEnabled": False, "TripleClickChoice": 3,
    "VoiceOverTouchUsageConfirmed": True}, open(sys.argv[1], "wb"), fmt=plistlib.FMT_BINARY)' "$P"
"$JOB" --triple-click --voiceover-on; rc=$?
check "VoiceOver never set: exits 0" test "$rc" = 0
check "VoiceOver never set: it is switched on" test "$(val VoiceOverTouchEnabled)" = true
check "VoiceOver never set: an existing TripleClickChoice 3 stays 3" test "$(val TripleClickChoice)" = 3
check "VoiceOver never set: an existing confirmation is not set again" sh -c "! grep -q UsageConfirmed '$C/log'"
check "VoiceOver never set: switching it on leaves AccessibilityEnabled true, as Settings does" test "$(val AccessibilityEnabled)" = true
check "VoiceOver never set: AccessibilityEnabled itself was not written by the job" sh -c "! grep -q 'notify com.apple.accessibility.status' '$C/log'"
check "VoiceOver never set: the trigger file is created" test -f "$C/trigger"

# 5. The marker stops every later run, even when a key has gone missing since.
newcase
"$JOB" --triple-click > /dev/null
defaults delete "$VOT2G_FB_DOMAIN" TripleClickChoice > /dev/null 2>&1
before="$(cat "$C/done")"; : > "$C/log"
"$JOB" --triple-click --voiceover-on; rc=$?
check "a run with the marker present exits 0" test "$rc" = 0
check "a run with the marker present adds nothing" test -z "$(val TripleClickChoice)"
check "a run with the marker present does nothing at all" test ! -s "$C/log"
check "a run with the marker present leaves the marker as it was" test "$(cat "$C/done")" = "$before"

# 6. Without the marker, a second run finds everything set and changes nothing.
newcase; export VOT2G_FB_SPRINGBOARD_PID=123
"$JOB" --triple-click --voiceover-on > /dev/null
cp "$P" "$C/first.plist"; rm -f "${C:?}/done" "${C:?}/trigger"; : > "$C/log"
"$JOB" --triple-click --voiceover-on; rc=$?
check "a repeated run exits 0" test "$rc" = 0
check "a repeated run leaves the preferences identical" test "$(pl 'sorted(d.items())')" = "$(P="$C/first.plist" pl 'sorted(d.items())')"
check "a repeated run sets nothing" grep -qx "Set: none" "$C/done"
check "a repeated run calls no setter" sh -c "! grep -q '^setter' '$C/log'"
check "a repeated run does not restart SpringBoard" sh -c "! grep -q sigterm '$C/log'"

# 6b. By hand (--now): the marker is ignored, existing values are still kept, the record is printed.
newcase
"$JOB" --triple-click > /dev/null
python3 -I -c 'import plistlib, sys; plistlib.dump({"AccessibilityEnabled": True, "TripleClickChoice": 0},
    open(sys.argv[1], "wb"), fmt=plistlib.FMT_BINARY)' "$P"
defaults read "$VOT2G_FB_DOMAIN" > /dev/null 2>&1
: > "$C/log"
out="$("$JOB" --now --triple-click --voiceover-on)"; rc=$?
check "--now with the marker present exits 0" test "$rc" = 0
check "--now runs even though the marker exists" test "$(val VoiceOverTouchEnabled)" = true
check "--now still keeps an existing TripleClickChoice 0" test "$(val TripleClickChoice)" = 0
check "--now prints what it did" sh -c "printf '%s\n' \"\$1\" | grep -qx 'VOT2G first-boot job, run by hand: done.'" _ "$out"
check "--now prints the keys it left alone" sh -c "printf '%s\n' \"\$1\" | grep -qx 'Left as they were: AccessibilityEnabled TripleClickChoice'" _ "$out"
check "--now writes the marker, so the boot job does not repeat it" grep -q "run by hand" "$C/done"

# 6c. By hand with --force: values the owner set are overridden too.
newcase
python3 -I -c 'import plistlib, sys; plistlib.dump({"AccessibilityEnabled": False, "TripleClickChoice": 0,
    "VoiceOverTouchEnabled": False, "VoiceOverTouchUsageConfirmed": False}, open(sys.argv[1], "wb"), fmt=plistlib.FMT_BINARY)' "$P"
"$JOB" --now --force --triple-click --voiceover-on > /dev/null; rc=$?
check "--force exits 0" test "$rc" = 0
check "--force sets TripleClickChoice 1 over 0" test "$(val TripleClickChoice)" = 1
check "--force switches VoiceOver on over false" test "$(val VoiceOverTouchEnabled)" = true
check "--force confirms usage over false" test "$(val VoiceOverTouchUsageConfirmed)" = true
check "--force sets AccessibilityEnabled over false" test "$(val AccessibilityEnabled)" = true
check "--force calls the setters in the proven order" test "$(grep -v '^become' "$C/log" | grep -v '^sigterm' | tr '\n' '|')" = \
    "notify com.apple.accessibility.status|setter _AXSApplicationAccessibilitySetEnabled 1|setter _AXSVoiceOverTouchSetEnabled 1|setter _AXSVoiceOverTouchSetUsageConfirmed 1|setter _AXSSetTripleClickOption 1|"

# 7. Arguments.
newcase
"$JOB"; rc=$?
check "no choice exits 0 and writes nothing" sh -c "test $rc = 0 && test ! -e '$P' && test ! -e '$C/done'"
"$JOB" --bogus 2> /dev/null; rc=$?
check "an unknown argument exits 2" test "$rc" = 2

# 8. The launchd plist payload.py writes.
for choice in "yes no" "no yes" "yes yes"; do
    set -- $choice
    python3 -I -B - "$REPO/scripts/vot2g/payload.py" "$1" "$2" "$T/plist" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("payload", sys.argv[1]); m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
open(sys.argv[4], "wb").write(m.firstboot_plist(sys.argv[2] == "yes", sys.argv[3] == "yes"))
PY
    check "the plist for triple-click $1, voiceover-on $2 passes plutil -lint" plutil -lint "$T/plist"
    want="/System/Library/VOT2G/vot2g-firstboot"; [[ $1 == yes ]] && want="$want --triple-click"; [[ $2 == yes ]] && want="$want --voiceover-on"
    got="$(plutil -convert json -o - "$T/plist" | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(" ".join(d["ProgramArguments"]), d["Label"], d["RunAtLoad"], "KeepAlive" in d, "UserName" in d)')"
    check "the plist for triple-click $1, voiceover-on $2 runs the job with exactly those choices, once per boot, as root" \
        test "$got" = "$want com.vot2g.firstboot True False False"
done

echo "$PASS passed, $FAIL failed"
[[ $FAIL == 0 ]]
