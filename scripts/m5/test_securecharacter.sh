#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of SecureCharacter (VOT2G_SECURE_CHARACTER=1; src/include/VOT2GSecureCharacter.h). Needs no
# phone. Ends with "test_securecharacter.sh: fails=N" and exits N (127 when no host compiler is found).
#   1. src/tests/test_securecharacter.c, built with this machine's own compiler: vot's decisions (a
#      change to a secure field is not spoken; in a secure field a pressed key is spoken only when it is
#      a button or a control key).
#   2. The announcement's value and the sound path in the header are the ones the iPad's 3.2 binaries
#      use (scripts/m5/securecharacter_allow_*_resolved.txt, checked against vot/ipad_3.2 by
#      check_vot.sh / check_uikit_ax.sh), and vot and UIKit.axbundle take them from the header only.
#   3. With a flagged vot (VOT2G_SECURE_CHARACTER_VOT, else the staged vot when it has SecureCharacter),
#      the decision in the binary: -[VOTElementManager _handleAnnouncement:] references what the 3GS's
#      does plus the secure announcement and Sounds/SecureCharacter.aiff, and (when vot/ipad_3.2 is here)
#      exactly what the iPad's 3.2 one does, its imported constant being VOT2G's own CFString of the same
#      value; -_handleValueChangedNotification: and -_handleSimulatedPress: test the secure text field
#      trait. With an unflagged vot, none of that is in it.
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
[[ -n $CC_HOST ]] || { echo "test_securecharacter: no host C compiler (set CC_HOST)"; exit 127; }
LIBS=()
[[ "$(uname -s)" == Darwin ]] && LIBS+=(-framework CoreGraphics)
"$CC_HOST" -std=c99 -Wall -Wextra -Werror -O1 -I"$ROOT/src/include" -o "$OUT/test_securecharacter_host" \
  "$ROOT/src/tests/test_securecharacter.c" ${LIBS[@]+"${LIBS[@]}"} \
  || { echo "test_securecharacter: compiling the host test failed"; exit 1; }
"$OUT/test_securecharacter_host"
FAILS=$?

# 2. The header's values against the resolved allow-lists (the iPad's), and nobody else spelling them.
python3 - "$ROOT" <<'PY' || FAILS=$((FAILS+1))
import os, re, sys
root = sys.argv[1]
hdr = open(os.path.join(root, "src/include/VOT2GSecureCharacter.h")).read()
announcement = re.search(r'#define VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND "([^"]+)"', hdr).group(1)
sound = re.search(r'#define VOT2G_SECURE_CHARACTER_SOUND "([^"]+)"', hdr).group(1)
def snapshot(name):
    rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(root, "scripts/m5", name)) if not l.startswith("#")]
    return rows
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what)
    fails += 0 if ok else 1
for name in ("securecharacter_allow_vot_resolved.txt", "securecharacter_allow_uikit_resolved.txt"):
    consts = [r for r in snapshot(name) if r[0] == "constant"]
    check(consts == [["constant", "_kAXAnnouncementTypeSecureTextEntrySound", announcement, str(len(announcement))]],
          f"the announcement {announcement!r} is the value {name} records for the iPad's 3.2 constant")
check(["cfstring", sound, str(len(sound))] in snapshot("securecharacter_allow_vot_resolved.txt"),
      f"the sound {sound!r} is a CFString of the iPad's 3.2 vot")
spelled = []
for d in ("src/VoiceOverTouch", "src/UIKitAX"):
    for f in sorted(os.listdir(os.path.join(root, d))):
        text = open(os.path.join(root, d, f), errors="replace").read()
        if f'"{announcement}"' in text or f'"{sound}"' in text:   # a string literal of either value
            spelled.append(f"{d}/{f}")
check(not spelled, "vot and UIKit.axbundle take both values from VOT2GSecureCharacter.h only" + (f" (also in {spelled})" if spelled else ""))
uses = {d: open(os.path.join(root, d)).read() for d in ("src/VoiceOverTouch/VOTElementManager.m", "src/UIKitAX/UIKAXKeyboard.m")}
check("VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND" in uses["src/VoiceOverTouch/VOTElementManager.m"]
      and "VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND" in uses["src/UIKitAX/UIKAXKeyboard.m"],
      "vot and UIKit.axbundle both use the header's announcement")
sys.exit(fails)
PY

# 3. A built vot's _handleAnnouncement: (and the two secure-field tests), from its literal pools.
V="${VOT2G_SECURE_CHARACTER_VOT:-}"
STAGED="$ROOT/stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot"
if [[ -z $V ]] && [[ -f $STAGED ]] && grep -q -a 'Sounds/SecureCharacter.aiff' "$STAGED"; then V="$STAGED"; fi
if [[ -n $V ]]; then
  source "$ROOT/scripts/tool_paths.sh"
  export LLVM_OBJDUMP="${LLVM_OBJDUMP:-$(dirname "$CLANG")/llvm-objdump}"
  python3 - "$ROOT" "$V" <<'PY' || FAILS=$((FAILS+1))
import os, sys
root, vot = sys.argv[1:3]
sys.path.insert(0, root + "/scripts")
from func_refs import signatures
ANN, SOUND = ("str", "AXAnnouncementTypeSecureTextEntrySound"), ("str", "Sounds/SecureCharacter.aiff")
TRAIT = ("sym", "_kAXSecureTextFieldTrait")
MSG = {"_objc_msgSend", "_objc_msgSendSuper2", "_objc_msgSend_stret", "_objc_msgSendSuper2_stret"}
H = "-[VOTElementManager _handleAnnouncement:]"
def refs(sig, f):
    # vot's own classes are referenced through unbound class refs in the stripped Apple binaries
    return {x for x in sig.get(f, ()) if not (x[0] == "call" and x[1] in MSG) and x[0] != "cls"}
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what)
    fails += 0 if ok else 1
ours = signatures(vot)
flagged = ANN in refs(ours, H)
print(f"INFO {os.path.relpath(vot, root) if vot.startswith(root) else vot}: built {'with' if flagged else 'without'} SecureCharacter")
three = os.path.join(root, "vot/3gs_3.1.3/System/Library/CoreServices/VoiceOverTouch.app/vot")
if os.path.isfile(three):
    base = refs(signatures(three, objc_starts=True), H)
    want = base | ({ANN, SOUND} if flagged else set())
    check(refs(ours, H) == want, f"{H}: the 3GS's references{' plus the secure announcement and the sound' if flagged else ''} "
          f"(only ours={sorted(refs(ours, H) - want)} missing={sorted(want - refs(ours, H))})")
ipad = os.path.join(root, "vot/ipad_3.2/System/Library/CoreServices/VoiceOverTouch.app/vot")
if flagged and os.path.isfile(ipad):
    theirs = {ANN if x == ("sym", "_kAXAnnouncementTypeSecureTextEntrySound") else x
              for x in refs(signatures(ipad, objc_starts=True), H)}
    check(refs(ours, H) == theirs, f"{H}: exactly the iPad's 3.2 references ({len(theirs)}), its imported constant as VOT2G's "
          f"own CFString (only ours={sorted(refs(ours, H) - theirs)} only iPad={sorted(theirs - refs(ours, H))})")
for f in ("-[VOTElementManager _handleValueChangedNotification:]", "-[VOTElementManager _handleSimulatedPress:]"):
    has = TRAIT in refs(ours, f)
    check(has == flagged, f"{f}: {'tests' if flagged else 'does not test'} the secure text field trait")
check((("sel", "firstResponderElement") in refs(ours, "-[VOTElementManager _handleSimulatedPress:]")) == flagged,
      f"-[VOTElementManager _handleSimulatedPress:]: {'asks' if flagged else 'does not ask'} for the first responder")
sys.exit(fails)
PY
else
  echo "SKIP built-vot check: no vot with SecureCharacter given (VOT2G_SECURE_CHARACTER_VOT) or staged"
fi
echo "test_securecharacter.sh: fails=$FAILS"
exit $FAILS
