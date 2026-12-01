#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of vot's Braille Screen Input adapter (src/VoiceOverTouch/VOTBrailleScreenInput.h) on top
# of the real core (bsi/src): builds src/tests/test_bsi_adapter.c with the core, using this machine's
# own compiler (not the armv6 one), warnings as errors, with the address and undefined-behaviour
# sanitizers when the compiler has them (BSI_NO_SANITIZE=1 leaves them out), and runs it. Needs no
# phone and no firmware. When the 3GS firmware's UIKit accessibility bundle is on this machine
# (vot/3gs_3.1.3, Apple's files, never in the repository), it also checks the control keys' spoken
# labels in every language: each string the adapter reads a key's role from has an English label,
# no label is one character (a character key), English gives no label two roles (a label with two
# roles in one language is listed; the adapter never taps such a key), and no language gives the plain
# return key the label of a Go, Search, Send ... key (a new line taps only the plain one). It also checks
# the adapter's source plays no sound but the boundary sound and never SecureCharacter's, whose sound
# comes only from UIKit.axbundle, once for each key that types (so in a password field it never plays
# twice).
# Ends with "test_bsi_adapter: passes=N fails=M"; exits M (127 when no host compiler is found).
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
[[ -n $CC_HOST ]] || { echo "test_bsi_adapter: no host C compiler (set CC_HOST)"; exit 127; }
FLAGS=(-std=c99 -Wall -Wextra -Werror -pedantic -Wshadow -Wconversion -Wno-sign-conversion -O1 -g -I"$ROOT/bsi/include")
SAN=()
if [[ ${BSI_NO_SANITIZE:-0} != 1 ]] && echo 'int main(void){return 0;}' |
  "$CC_HOST" -x c -fsanitize=address,undefined -o "$OUT/bsi_adapter_san_probe" - 2>/dev/null; then
  SAN=(-fsanitize=address,undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer)
fi
"$CC_HOST" "${FLAGS[@]}" ${SAN[@]+"${SAN[@]}"} -o "$OUT/test_bsi_adapter_host" "$ROOT/src/tests/test_bsi_adapter.c" \
  "$ROOT/bsi/src/bsi_engine.c" "$ROOT/bsi/src/bsi_ueb1.c" \
  || { echo "test_bsi_adapter: compiling the host test failed"; exit 1; }
OUTPUT="$("$OUT/test_bsi_adapter_host")"; rc=$?
echo "$OUTPUT" | grep -v '^test_bsi_adapter:'
PASSES="$(echo "$OUTPUT" | sed -n 's/^test_bsi_adapter: passes=\([0-9]*\).*/\1/p')"; PASSES="${PASSES:-0}"
FAILS=$rc

# Sounds: the adapter plays only the boundary sound (nothing could be typed), never SecureCharacter's.
M="$ROOT/src/VoiceOverTouch/VOTBrailleScreenInput.m"
SOUNDS="$(grep -o 'playSound[A-Za-z]*:[^]]*' "$M" | sort -u | tr '\n' ' ')"
if [[ $SOUNDS == 'playSoundFast:@"Sounds/WrapBoundary.aiff" ' ]] && ! grep -q 'SecureCharacter\.aiff\|SecureTextEntrySound\|VOT2G_SECURE_CHARACTER_SOUND' "$M"; then
  echo "PASS sounds: the adapter plays only the boundary sound, and never SecureCharacter's (UIKit.axbundle's announcement plays it, once per key that types)"
  PASSES=$((PASSES + 1))
else
  echo "FAIL sounds: the adapter plays $SOUNDS"; FAILS=$((FAILS + 1))
fi

AXB="$ROOT/vot/3gs_3.1.3/System/Library/AccessibilityBundles/UIKit.axbundle"
if [[ -d $AXB ]]; then
  FW="$(python3 - "$ROOT/src/VoiceOverTouch/VOTBrailleScreenInput.h" "$AXB" <<'PY'
import glob, os, plistlib, re, sys
header, axb = sys.argv[1:3]
src = open(header).read()
body = re.search(r"kVOTBSIKeyRoleStrings\[\] = \{(.*?)\n\};", src, re.S).group(1)
table = re.findall(r'\{ "([^"]+)", (kVOTBSIKey\w+) \}', body)
english, single, ambiguous, labels = {}, [], {}, 0
for f in sorted(glob.glob(os.path.join(axb, "*.lproj", "Accessibility.strings"))):
    lang = os.path.basename(os.path.dirname(f))[:-6]
    d = plistlib.load(open(f, "rb"))
    roles = {}
    for key, role in table:
        v = d.get(key)
        if not isinstance(v, str) or not v:
            continue
        labels += 1
        if lang == "English":
            english[key] = v
        if len(v) == 1:
            single.append(f"{lang}/{key}")
        roles.setdefault(v, set()).add(role)
    for v, r in roles.items():
        if len(r) > 1:
            ambiguous.setdefault(lang, []).append(f"{v!r} ({', '.join(sorted(x[len('kVOTBSIKey'):] for x in r))})")
needed = [k for k, r in table if not r.endswith("Other")]
missing = [k for k in needed if k not in english]
n = 0
def check(ok, what):
    global n
    print(("PASS " if ok else "FAIL ") + what); n += 0 if ok else 1
check(not missing, f"firmware: every control key the adapter needs has an English label ({len(needed) - len(missing)}/{len(needed)}; missing {missing})")
check(not single, f"firmware: no control key label in any language is one character ({labels} labels; {single[:5]})")
check("English" not in ambiguous, "firmware: in English no label means two roles")
mixed = [lang for lang, which in ambiguous.items() if any("ReturnAction" in w and "Return," in w for w in which)]
check(not mixed, f"firmware: in no language is the plain return key's label also an action return key's {mixed}")
for lang, which in sorted(ambiguous.items()):
    print(f"INFO firmware: in {lang} one label means two roles, so the adapter never taps that key: {'; '.join(which)}")
sys.exit(n)
PY
)"; frc=$?
  echo "$FW"
  PASSES=$((PASSES + $(echo "$FW" | grep -c '^PASS')))
  FAILS=$((FAILS + frc))
else
  echo "INFO no 3GS firmware here (vot/3gs_3.1.3): the control key labels were not checked"
fi
echo "test_bsi_adapter: passes=$PASSES fails=$FAILS"
exit $FAILS
