#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds vot in each typing-mode combination and checks it: none, Touch Typing only
# (VOT2G_TOUCH_TYPING=1), Direct Touch Typing only (VOT2G_DIRECT_TOUCH_TYPING=1) and both.
# For each: scripts/m5/build_vot.sh (with check_vot.sh) at 0 hard failures; the modes vot says it has;
# what scripts/vot2g/payload.py makes of it, with the iPad firmware and without (Direct Touch Typing
# alone must not need it, Touch Typing must); Direct only is also built and checked without the iPad's
# vot (the committed allow-list snapshot). The "none" build has no typing-mode strings at all; with
# VOT2G_FLAG_OFF_REF=<vot> it must also be byte-identical to that file (for example a vot built from
# 2155511, before Touch Typing). Needs the 3GS firmware (vot/3gs_3.1.3) and the build tools.
# Each build is kept as build/m5/typing_modes/<combination>/vot; the staged vot is left as the "none"
# build. Ends with "test_typing_mode_builds: fails=N" and exits N.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
V="$ROOT/stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot"
OUT="$ROOT/build/m5/typing_modes"
FAILS=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; FAILS=$((FAILS+1)); }

payload_check() { # <combination> <stage root> <ipad dir>: prints the modes and where the strings come from
  python3 - "$ROOT" "$1" "$2" "$3" <<'PY'
import argparse, importlib.util, os, sys
root, combo, stage, ipad = sys.argv[1:5]
spec = importlib.util.spec_from_file_location("payload", os.path.join(root, "scripts/vot2g/payload.py"))
p = importlib.util.module_from_spec(spec); spec.loader.exec_module(p)
args = argparse.Namespace(root=root, stage=stage, ipad=ipad, touch_typing="auto", direct_touch_typing="auto")
try:
    tt = p.touch_typing(args)
except SystemExit as e:
    print("refused: " + str(e).split(":")[0])
    sys.exit(0)
if tt is None:
    print("no typing modes")
    sys.exit(0)
langs = sorted(k for k in tt if k != "_vot2g")
print("modes=%s langs=%d keys=%s vot2g=%s" % (",".join(sorted(args.tt_modes)), len(langs),
      ",".join(sorted(tt["English"])), ",".join(sorted(tt.get("_vot2g", {})))))
PY
}

for combo in none touch direct both; do
  case $combo in
    none) T=0 D=0; WANT="" ;;
    touch) T=1 D=0; WANT="standard touch" ;;
    direct) T=0 D=1; WANT="standard direct" ;;
    both) T=1 D=1; WANT="standard touch direct" ;;
  esac
  echo "=== $combo (VOT2G_TOUCH_TYPING=$T VOT2G_DIRECT_TOUCH_TYPING=$D)"
  mkdir -p "$OUT/$combo"
  if VOT2G_TOUCH_TYPING=$T VOT2G_DIRECT_TOUCH_TYPING=$D bash "$ROOT/scripts/m5/build_vot.sh" > "$OUT/$combo/build.log" 2>&1; then
    pass "$combo: build_vot.sh, $(grep -h '=== vot static checks' "$OUT/$combo/build.log" | tail -1 | sed 's/^=== //')"
  else
    fail "$combo: build_vot.sh failed ($OUT/$combo/build.log)"; continue
  fi
  cp -f "$V" "$OUT/$combo/vot"
  got="$(strings -a "$V" | sed -n 's/^VOT2G typing modes: //p' | head -1)"
  [[ $got == "$WANT" ]] && pass "$combo: vot's typing modes '${got:-none}'" || fail "$combo: vot's typing modes '$got', want '$WANT'"
  if [[ $combo == none ]]; then
    n="$(strings -a "$V" | grep -c -E 'TypingMode|search\.rotor\.typing\.mode')"
    [[ $n == 0 ]] && pass "none: no typing-mode strings in vot (no Typing mode item)" || fail "none: $n typing-mode strings in vot"
    if [[ -n ${VOT2G_FLAG_OFF_REF:-} ]]; then
      cmp -s "$V" "$VOT2G_FLAG_OFF_REF" && pass "none: byte-identical to $VOT2G_FLAG_OFF_REF" \
        || fail "none: differs from $VOT2G_FLAG_OFF_REF"
    fi
  fi
  st="$OUT/$combo/stage"; mkdir -p "$st/System/Library/CoreServices/VoiceOverTouch.app"
  cp -f "$V" "$st/System/Library/CoreServices/VoiceOverTouch.app/vot"
  with="$(payload_check $combo "$st" "$ROOT/vot/ipad_3.2")"
  without="$(payload_check $combo "$st" "$OUT/no-ipad-firmware")"
  echo "  payload with the iPad firmware:    $with"
  echo "  payload without the iPad firmware: $without"
  case $combo in
    none) [[ $with == "no typing modes" && $without == "no typing modes" ]] && pass "none: payload adds no strings" || fail "none: payload" ;;
    touch) [[ $with == "modes=standard,touch langs=9 keys=TypingModeStandard,TypingModeTouchTyping,search.rotor.typing.mode vot2g=" && $without == refused* ]] \
             && pass "touch: payload uses the iPad's strings, and refuses without the iPad firmware" || fail "touch: payload" ;;
    direct) [[ $with == "modes=direct,standard langs=9 keys=TypingModeStandard,search.rotor.typing.mode vot2g=TypingModeDirectTouchTyping" &&
               $without == "modes=direct,standard langs=1 keys=TypingModeStandard,search.rotor.typing.mode vot2g=TypingModeDirectTouchTyping" ]] \
             && pass "direct: payload works with the iPad firmware (its translations) and without it (VOT2G's English)" || fail "direct: payload" ;;
    both) [[ $with == "modes=direct,standard,touch langs=9 keys=TypingModeStandard,TypingModeTouchTyping,search.rotor.typing.mode vot2g=TypingModeDirectTouchTyping" && $without == refused* ]] \
             && pass "both: payload uses the iPad's strings plus Direct Touch Typing's name, and refuses without the iPad firmware" || fail "both: payload" ;;
  esac
done

echo "=== direct, checked without the iPad's vot (the committed allow-list snapshot)"
if VOT2G_TOUCH_TYPING_REF="$OUT/no-ipad-firmware/vot" VOT2G_DIRECT_TOUCH_TYPING=1 bash "$ROOT/scripts/m5/build_vot.sh" > "$OUT/direct/build_no_ipad.log" 2>&1 \
   && grep -q 'taken from the committed snapshot' "$OUT/direct/build_no_ipad.log"; then
  pass "direct without the iPad firmware: $(grep -h '=== vot static checks' "$OUT/direct/build_no_ipad.log" | tail -1 | sed 's/^=== //')"
  cmp -s "$V" "$OUT/direct/vot" && pass "direct without the iPad firmware: the same vot" || fail "direct without the iPad firmware: a different vot"
else
  fail "direct without the iPad firmware ($OUT/direct/build_no_ipad.log)"
fi

echo "=== leaving the staged vot as the none build"
VOT2G_TOUCH_TYPING=0 VOT2G_DIRECT_TOUCH_TYPING=0 bash "$ROOT/scripts/m5/build_vot.sh" > "$OUT/none/build_final.log" 2>&1 || fail "final none build"
echo "test_typing_mode_builds: fails=$FAILS"
exit $FAILS
