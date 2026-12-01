#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds vot and UIKit.axbundle with and without SecureCharacter (VOT2G_SECURE_CHARACTER=1) and checks
# them; needs the 3GS firmware (vot/3gs_3.1.3) and the build tools. Ends with
# "test_securecharacter_builds: fails=N" and exits N.
#   - Off: scripts/m5/build_vot.sh (with check_vot.sh) and build_uikit_ax.sh + check_uikit_ax.sh at 0
#     hard failures, neither binary with any SecureCharacter string, and both byte-identical to the
#     references: VOT2G_FLAG_OFF_REF_VOT / VOT2G_FLAG_OFF_REF_UIKIT, else the binaries committed at HEAD
#     (those are reproduced by Homebrew's llvm@21: CLANG=/opt/homebrew/opt/llvm@21/bin/clang).
#   - On: the same at 0 hard failures, alone and with Touch Typing, Direct Touch Typing and both; and
#     checked without the iPad firmware (the committed allow-list snapshots).
#   - On with Braille Screen Input (VOT2G_BRAILLE_SCREEN_INPUT=1), alone and with both typing modes: 0
#     hard failures, both features in vot, and a different vot from the one without Braille Screen
#     Input; the builds without it have none of it. VOT2G_BRAILLE_SCREEN_INPUT from the environment is
#     ignored, so every other build is without it.
#   - A flagged bundle or vot checked without the flag fails (the checks notice the mismatch).
#   - scripts/vot2g/payload.py: with both binaries flagged it takes Sounds/SecureCharacter.aiff from the
#     iPad firmware (and the tar has it, byte for byte), it refuses without the iPad firmware, and it
#     refuses when only one of vot and UIKit.axbundle is flagged; unflagged, the payload has no such sound.
# Each build is kept under build/m5/securecharacter/<combination>/; the staged binaries are left as
# the "off" builds.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
unset VOT2G_BRAILLE_SCREEN_INPUT   # only the combinations below that name it build with it
cd "$ROOT"
V="$ROOT/stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot"
U="$ROOT/stage/rootfs/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit"
OUT="$ROOT/build/m5/securecharacter"
NOIPAD="$OUT/no-ipad-firmware"
SOUND="$ROOT/vot/ipad_3.2/System/Library/CoreServices/VoiceOverTouch.app/Sounds/SecureCharacter.aiff"
FAILS=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; FAILS=$((FAILS+1)); }
mkdir -p "$OUT" "$NOIPAD"
size() { wc -c < "$1" | tr -d ' '; }
last() { grep -h "static checks: hard failures" "$1" | tail -1 | sed 's/^=== //'; }

REF_VOT="${VOT2G_FLAG_OFF_REF_VOT:-}"; REF_UIKIT="${VOT2G_FLAG_OFF_REF_UIKIT:-}"
if [[ -z $REF_VOT ]]; then REF_VOT="$OUT/vot.HEAD"; git show "HEAD:stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot" > "$REF_VOT"; fi
if [[ -z $REF_UIKIT ]]; then REF_UIKIT="$OUT/UIKit.HEAD"; git show "HEAD:stage/rootfs/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit" > "$REF_UIKIT"; fi
echo "INFO compiler: ${CLANG:-the one scripts/tool_paths.sh finds}; flag-off references: $REF_VOT, $REF_UIKIT"

build_uikit() { # <combination> <0|1> [extra env for the check]
  local c="$1" sc="$2"; shift 2
  mkdir -p "$OUT/$c"
  if VOT2G_SECURE_CHARACTER=$sc bash scripts/m5/build_uikit_ax.sh > "$OUT/$c/build_uikit.log" 2>&1 \
     && env VOT2G_SECURE_CHARACTER=$sc "$@" bash scripts/m5/check_uikit_ax.sh > "$OUT/$c/check_uikit.log" 2>&1; then
    pass "$c: UIKit.axbundle $(last "$OUT/$c/check_uikit.log"), $(size "$U") bytes"
  else
    fail "$c: UIKit.axbundle build or check ($OUT/$c/check_uikit.log: $(grep '^FAIL' "$OUT/$c/check_uikit.log" | head -3 | cut -c1-200))"
  fi
  cp -f "$U" "$OUT/$c/UIKit"
}
build_vot() { # <combination> <sc> <touch> <direct> [extra env]
  local c="$1" sc="$2" tt="$3" dt="$4"; shift 4
  mkdir -p "$OUT/$c"
  if env VOT2G_SECURE_CHARACTER=$sc VOT2G_TOUCH_TYPING=$tt VOT2G_DIRECT_TOUCH_TYPING=$dt "$@" bash scripts/m5/build_vot.sh > "$OUT/$c/build_vot.log" 2>&1; then
    pass "$c: vot $(last "$OUT/$c/build_vot.log"), $(size "$V") bytes"
  else
    fail "$c: vot build or check ($OUT/$c/build_vot.log: $(grep '^FAIL' "$OUT/$c/build_vot.log" | head -3 | cut -c1-200))"
  fi
  cp -f "$V" "$OUT/$c/vot"
}
markers() { # <combination> <want 0|1>
  local n
  n="$(cat "$OUT/$1/vot" "$OUT/$1/UIKit" | grep -a -c -E 'SecureCharacter\.aiff|AXAnnouncementTypeSecureTextEntrySound')"
  if [[ $2 == 0 ]]; then
    [[ $n == 0 ]] && pass "$1: no SecureCharacter string in vot or UIKit.axbundle" || fail "$1: $n SecureCharacter strings"
  else
    grep -q -a 'Sounds/SecureCharacter.aiff' "$OUT/$1/vot" && grep -q -a 'AXAnnouncementTypeSecureTextEntrySound' "$OUT/$1/UIKit" \
      && pass "$1: vot has the sound, UIKit.axbundle the announcement" || fail "$1: SecureCharacter strings missing"
  fi
}
payload() { # <stage root> <ipad dir>: what payload.py's SecureCharacter step decides
  python3 - "$ROOT" "$1" "$2" <<'PY'
import argparse, importlib.util, os, sys
root, stage, ipad = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("payload", os.path.join(root, "scripts/vot2g/payload.py"))
p = importlib.util.module_from_spec(spec); spec.loader.exec_module(p)
args = argparse.Namespace(root=root, stage=stage, ipad=ipad, secure_character="auto")
try:
    sound = p.secure_character(args)
except SystemExit as e:
    print("refused: " + str(e)[:90]); sys.exit(0)
print("sound " + os.path.relpath(sound, root) if sound else "no sound")
PY
}
stage_of() { # <combination> <vot> <UIKit>: a stage tree with just these two binaries
  local st="$OUT/$1/stage"
  mkdir -p "$st/System/Library/CoreServices/VoiceOverTouch.app" "$st/System/Library/AccessibilityBundles/UIKit.axbundle"
  cp -f "$2" "$st/System/Library/CoreServices/VoiceOverTouch.app/vot"
  cp -f "$3" "$st/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit"
  echo "$st"
}

echo "=== off (VOT2G_SECURE_CHARACTER=0)"
build_uikit off 0
build_vot off 0 0 0
markers off 0
cmp -s "$OUT/off/vot" "$REF_VOT" && pass "off: vot byte-identical to $REF_VOT" || fail "off: vot differs from $REF_VOT"
cmp -s "$OUT/off/UIKit" "$REF_UIKIT" && pass "off: UIKit.axbundle byte-identical to $REF_UIKIT" || fail "off: UIKit.axbundle differs from $REF_UIKIT"

echo "=== on (VOT2G_SECURE_CHARACTER=1), with and without the typing modes"
build_uikit on 1
build_vot on 1 0 0
markers on 1
for c in "touch 1 0" "direct 0 1" "both 1 1"; do
  set -- $c
  build_vot "on+$1" 1 "$2" "$3"
  cp -f "$OUT/on/UIKit" "$OUT/on+$1/UIKit"
  markers "on+$1" 1
  want="standard"; [[ $2 == 1 ]] && want+=" touch"; [[ $3 == 1 ]] && want+=" direct"
  got="$(strings -a "$OUT/on+$1/vot" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
  [[ $got == "$want" ]] && pass "on+$1: vot's typing modes '$got'" || fail "on+$1: typing modes '$got', want '$want'"
done

echo "=== on, with Braille Screen Input (VOT2G_BRAILLE_SCREEN_INPUT=1), alone and with both typing modes"
BSI_MARKER='VOT2G braille screen input: '
for c in on on+touch on+direct on+both; do
  n="$(strings -a "$OUT/$c/vot" | grep -c "$BSI_MARKER")"
  [[ $n == 0 ]] && pass "$c: no Braille Screen Input in vot" || fail "$c: Braille Screen Input in vot without the flag"
done
for c in "bsi 0 0 on" "both+bsi 1 1 on+both"; do
  set -- $c
  build_vot "on+$1" 1 "$2" "$3" VOT2G_BRAILLE_SCREEN_INPUT=1
  cp -f "$OUT/on/UIKit" "$OUT/on+$1/UIKit"
  markers "on+$1" 1
  n="$(strings -a "$OUT/on+$1/vot" | grep -c "$BSI_MARKER")"
  [[ $n != 0 ]] && pass "on+$1: vot has Braille Screen Input" || fail "on+$1: vot does not say it has Braille Screen Input"
  want=""; [[ $2 == 1 || $3 == 1 ]] && want="standard"; [[ $2 == 1 ]] && want+=" touch"; [[ $3 == 1 ]] && want+=" direct"
  got="$(strings -a "$OUT/on+$1/vot" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
  [[ $got == "$want" ]] && pass "on+$1: vot's typing modes '${got:-none}'" || fail "on+$1: typing modes '$got', want '$want'"
  cmp -s "$OUT/on+$1/vot" "$OUT/$4/vot" && fail "on+$1: the same vot as $4" || pass "on+$1: a different vot from $4 ($(size "$OUT/$4/vot") bytes)"
done

echo "=== on, checked without the iPad firmware (the committed allow-list snapshots)"
cp -f "$OUT/on/vot" "$V"
if VOT2G_SECURE_CHARACTER=1 VOT2G_SECURE_CHARACTER_REF="$NOIPAD" bash scripts/m5/check_vot.sh > "$OUT/on/check_vot_no_ipad.log" 2>&1 \
   && grep -q 'taken from the committed snapshot' "$OUT/on/check_vot_no_ipad.log"; then
  pass "on without the iPad firmware: vot $(last "$OUT/on/check_vot_no_ipad.log")"
else
  fail "on without the iPad firmware: vot ($OUT/on/check_vot_no_ipad.log)"
fi
cp -f "$OUT/on/UIKit" "$U"
if VOT2G_SECURE_CHARACTER=1 VOT2G_SECURE_CHARACTER_REF="$NOIPAD" bash scripts/m5/check_uikit_ax.sh > "$OUT/on/check_uikit_no_ipad.log" 2>&1 \
   && grep -q 'taken from the committed snapshot' "$OUT/on/check_uikit_no_ipad.log"; then
  pass "on without the iPad firmware: UIKit.axbundle $(last "$OUT/on/check_uikit_no_ipad.log")"
else
  fail "on without the iPad firmware: UIKit.axbundle ($OUT/on/check_uikit_no_ipad.log)"
fi

echo "=== mismatches are caught"
bash scripts/m5/check_uikit_ax.sh > "$OUT/on/check_uikit_unflagged.log" 2>&1 \
  && fail "a flagged UIKit.axbundle passes check_uikit_ax.sh without the flag" \
  || pass "a flagged UIKit.axbundle fails check_uikit_ax.sh without the flag ($(grep -c '^FAIL' "$OUT/on/check_uikit_unflagged.log") FAIL lines)"
bash scripts/m5/check_vot.sh > "$OUT/on/check_vot_unflagged.log" 2>&1 \
  && fail "a flagged vot passes check_vot.sh without the flag" \
  || pass "a flagged vot fails check_vot.sh without the flag ($(grep -c '^FAIL' "$OUT/on/check_vot_unflagged.log") FAIL lines)"
cp -f "$OUT/off/UIKit" "$U"
VOT2G_SECURE_CHARACTER=1 bash scripts/m5/check_uikit_ax.sh > "$OUT/off/check_uikit_flagged.log" 2>&1 \
  && fail "an unflagged UIKit.axbundle passes check_uikit_ax.sh with the flag" \
  || pass "an unflagged UIKit.axbundle fails check_uikit_ax.sh with the flag"

echo "=== payload"
both="$(stage_of on "$OUT/on/vot" "$OUT/on/UIKit")"
r="$(payload "$both" "$ROOT/vot/ipad_3.2")"; echo "  both flagged, iPad firmware: $r"
[[ $r == "sound vot/ipad_3.2/System/Library/CoreServices/VoiceOverTouch.app/Sounds/SecureCharacter.aiff" ]] \
  && pass "payload: both flagged, the sound comes from the iPad firmware" || fail "payload: both flagged ($r)"
r="$(payload "$both" "$NOIPAD")"; echo "  both flagged, no iPad firmware: $r"
[[ $r == refused* ]] && pass "payload: both flagged, refused without the iPad firmware" || fail "payload: without the iPad firmware ($r)"
r="$(payload "$(stage_of vot-only "$OUT/on/vot" "$OUT/off/UIKit")" "$ROOT/vot/ipad_3.2")"; echo "  vot only: $r"
[[ $r == refused* ]] && pass "payload: refused when only vot is flagged" || fail "payload: vot only ($r)"
r="$(payload "$(stage_of uikit-only "$OUT/off/vot" "$OUT/on/UIKit")" "$ROOT/vot/ipad_3.2")"; echo "  UIKit.axbundle only: $r"
[[ $r == refused* ]] && pass "payload: refused when only UIKit.axbundle is flagged" || fail "payload: UIKit.axbundle only ($r)"
r="$(payload "$(stage_of off "$OUT/off/vot" "$OUT/off/UIKit")" "$ROOT/vot/ipad_3.2")"; echo "  neither: $r"
[[ $r == "no sound" ]] && pass "payload: unflagged, no sound" || fail "payload: unflagged ($r)"

# The real tar (English only, to keep it small), from the staged binaries: with SecureCharacter it has
# the iPad's sound byte for byte, without it no such member.
for c in on off; do
  cp -f "$OUT/$c/vot" "$V"; cp -f "$OUT/$c/UIKit" "$U"
  if python3 scripts/vot2g/payload.py tar --english-only --stamp "$OUT/no-stamp" --out "$OUT/$c/vot2g_en.tar" > "$OUT/$c/tar.log" 2>&1; then
    python3 - "$OUT/$c/vot2g_en.tar" "$SOUND" "$c" <<'PY' && pass "payload tar ($c): $(tail -1 "$OUT/$c/tar.log" | sed 's/.*: //')" || fail "payload tar ($c)"
import sys, tarfile
tar, sound, c = sys.argv[1:4]
name = "System/Library/CoreServices/VoiceOverTouch.app/Sounds/SecureCharacter.aiff"
with tarfile.open(tar) as tf:
    names = tf.getnames()
    if c == "on":
        m = tf.getmember(name)
        ok = tf.extractfile(m).read() == open(sound, "rb").read() and m.mode == 0o644 and m.uid == 0
        print(f"  tar ({c}): {name} {'is' if ok else 'is NOT'} the iPad's sound ({m.size} bytes, mode {oct(m.mode)})")
    else:
        ok = name not in names
        print(f"  tar ({c}): {'no' if ok else 'an unexpected'} {name}")
sys.exit(0 if ok else 1)
PY
  else
    fail "payload tar ($c): $(tail -2 "$OUT/$c/tar.log")"
  fi
done

echo "=== leaving the staged vot and UIKit.axbundle as the off builds"
cp -f "$OUT/off/vot" "$V"; cp -f "$OUT/off/UIKit" "$U"; chmod 755 "$V" "$U"
echo "test_securecharacter_builds: fails=$FAILS"
exit $FAILS
