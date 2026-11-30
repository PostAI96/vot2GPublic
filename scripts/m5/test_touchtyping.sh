#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of VOT2G's Touch Typing decisions (src/VoiceOverTouch/VOTTouchTyping.h): builds
# src/tests/test_touchtyping.c with this machine's own compiler (not the armv6 one) and runs it.
# Needs no phone and no firmware. Ends with "test_touchtyping: fails=N"; exits N (127 when no
# host compiler is found). When the 3GS firmware's accessibility bundles are on this machine
# (vot/3gs_3.1.3, Apple's files, never in the repository), it also checks the control keys' spoken
# labels in every language: each key of VOTTouchTyping.h's table has a label, and no control label is
# also the label of a key that types a character (the space bar, a passcode digit, one character).
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
OUT="$ROOT/build/m5"
export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$OUT"
CC_HOST="${CC_HOST:-}"
if [[ -z $CC_HOST ]]; then
  for c in /usr/bin/clang /usr/bin/cc "$(command -v cc 2>/dev/null)" "$(command -v gcc 2>/dev/null)"; do
    [[ -n $c && -x $c ]] && { CC_HOST="$c"; break; }
  done
fi
[[ -n $CC_HOST ]] || { echo "test_touchtyping: no host C compiler (set CC_HOST)"; exit 127; }
LIBS=(-lm)
[[ "$(uname -s)" == Darwin ]] && LIBS+=(-framework CoreGraphics)
"$CC_HOST" -std=c99 -Wall -Wextra -Werror -O1 -o "$OUT/test_touchtyping_host" "$ROOT/src/tests/test_touchtyping.c" "${LIBS[@]}" \
  || { echo "test_touchtyping: compiling the host test failed"; exit 1; }
"$OUT/test_touchtyping_host"
FAILS=$?

AXB="$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles"
if [[ -d $AXB/UIKit.axbundle && -d $AXB/Preferences.axbundle ]]; then
  python3 - "$ROOT/src/VoiceOverTouch/VOTTouchTyping.h" "$AXB" <<'PY' || FAILS=$((FAILS+1))
import glob, os, plistlib, re, sys
header, axb = sys.argv[1:3]
src = open(header).read()
def table(name):
    body = re.search(name + r"\[\] = \{(.*?)\};", src, re.S).group(1)
    return re.findall(r'"([^"]+)"', body)
bundles, keys = table("kVOTTouchTypingControlKeyBundles"), table("kVOTTouchTypingControlKeyStringKeys")
control, typing, missing = {}, set(), []
for b in bundles:
    for f in sorted(glob.glob(os.path.join(axb, b, "*.lproj", "Accessibility.strings"))):
        lang = os.path.basename(os.path.dirname(f))[:-6]
        d = plistlib.load(open(f, "rb"))
        for k in keys:
            if isinstance(d.get(k), str) and d[k]:
                control.setdefault(d[k], set()).add(f"{b}/{lang}/{k}")
        for k, v in d.items():
            if isinstance(v, str) and (k == "spacebar.key" or re.fullmatch(r"pin\.key\.[0-9*]", k)):
                typing.add(v)
english = {}
for b in bundles:
    f = os.path.join(axb, b, "English.lproj", "Accessibility.strings")
    english.update({k: v for k, v in plistlib.load(open(f, "rb")).items() if k in keys})
missing = [k for k in keys if k not in english]
clash = sorted(l for l in control if l in typing or len(l) == 1)
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what)
    fails += 0 if ok else 1
check(not missing, f"firmware: every control key has an English label ({len(keys) - len(missing)}/{len(keys)}; missing {missing})")
check(not clash, f"firmware: {len(control)} control key labels in all languages, none also a typing key's label or one character {clash}")
print("  English: " + ", ".join(f"{k}={english[k]!r}" for k in keys if k in english))
sys.exit(fails)
PY
else
  echo "SKIP firmware label check: no 3GS accessibility bundles under vot/3gs_3.1.3"
fi

# Direct Touch Typing's name: the payload (scripts/vot2g/payload.py) must add the same key and English
# text that vot uses (VOTTouchTyping.h), to every VOTLocalizedStrings table, without changing others.
python3 - "$ROOT" <<'PY' || FAILS=$((FAILS+1))
import importlib.util, os, plistlib, re, sys, tempfile
root = sys.argv[1]
spec = importlib.util.spec_from_file_location("payload", os.path.join(root, "scripts/vot2g/payload.py"))
p = importlib.util.module_from_spec(spec); spec.loader.exec_module(p)
src = open(os.path.join(root, "src/VoiceOverTouch/VOTTouchTyping.h")).read()
key = re.search(r'kVOTTouchTypingModeNames\[kVOTTouchTypingModeCount\] = \{[^}]*"(TypingModeDirect\w*)"', src).group(1)
name = re.search(r'#define kVOTTouchTypingDirectModeEnglishName "([^"]+)"', src).group(1)
ok = p.TT_VOT2G_STRINGS == {key: name} and name == "Direct Touch Typing"
tt = {"English": {k: "x" for k in p.TT_KEYS}, "_vot2g": dict(p.TT_VOT2G_STRINGS)}
with tempfile.NamedTemporaryFile(suffix=".strings", delete=False) as f:
    f.write(plistlib.dumps({"other": "kept", key: "already there"}, fmt=plistlib.FMT_BINARY))
    t1 = f.name
with tempfile.NamedTemporaryFile(suffix=".strings", delete=False) as f:
    f.write(plistlib.dumps({"other": "kept"}, fmt=plistlib.FMT_BINARY))
    t2 = f.name
kept = plistlib.loads(p.with_tt_strings(t1, "French", tt))
added = plistlib.loads(p.with_tt_strings(t2, "French", tt))
os.unlink(t1); os.unlink(t2)
ok = ok and added.get(key) == name and added["other"] == "kept" and kept[key] == "already there"
print(("PASS" if ok else "FAIL") + f" payload: {key} = {name!r} added to every table (an existing entry is kept), as vot names it")
sys.exit(0 if ok else 1)
PY
echo "test_touchtyping.sh: fails=$FAILS"
exit $FAILS
