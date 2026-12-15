#!/usr/bin/env bash
# Builds the VOT2G Milestone 5 vot for armv6:
#   stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot (+ Info.plist) and build/m5/test_m4
#   (the Milestone 4 regression test rebuilt with the M5 sources), then runs scripts/m5/check_vot.sh
#   unless VOT2G_NO_CHECK=1.
# votctl is not rebuilt here (scripts/build_m4.sh owns it and it did not change).
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Info.plist: Stephen's 3GS copy under vot/3gs_3.1.3 when present (Apple's file), else the
# VOT2G-authored src/VoiceOverTouch/Info.plist. The rest of VoiceOverTouch.app is Apple's
# (scripts/stage_m4_resources.sh).
# VOT2G_TOUCH_TYPING=1 builds the optional Touch Typing (src/VoiceOverTouch/VOTTouchTyping.h, the
# iPad's 3.2 behaviour) and VOT2G_DIRECT_TOUCH_TYPING=1 the optional Direct Touch Typing (a VOT2G
# addition: later iOS versions have it, 3.2 does not); either or both. check_vot.sh then holds vot to
# scripts/m5/touchtyping_allow.txt. VOT2G_SECURE_CHARACTER=1 builds SecureCharacter, the iPad's 3.2
# secure-field sound (src/include/VOT2GSecureCharacter.h; build UIKit.axbundle with it too), held to
# scripts/m5/securecharacter_allow_vot.txt. VOT2G_PIEZO_EARCONS=1 builds the iPod touch 1G's piezo
# earcons (src/VoiceOverTouch/VOT2GPiezo.{h,m}; docs/piezo-earcons.md): vot also links IOKit, held to
# scripts/m5/piezo_allow_vot.txt. VOT2G_BRAILLE_SCREEN_INPUT=1 builds the optional Braille Screen Input
# (docs/bsi-design.md milestone 2: src/VoiceOverTouch/VOTBrailleScreenInput.m with the core in bsi/),
# alone or with the typing modes, SecureCharacter, and piezo earcons; it adds no class, method, ivar,
# export or CFString. Without any (the default) vot is the exact 3GS 3.1.3 port.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
STAGE="$ROOT/stage/rootfs"
OUT="$ROOT/build/m5"
REF="$ROOT/vot/3gs_3.1.3"
APP_REL="System/Library/CoreServices/VoiceOverTouch.app"
mkdir -p "$OUT" "$STAGE/$APP_REL"

S=src/VoiceOverTouch
# Roughly the 3GS __objc_classlist order (informational only).
VOT_SRCS=($S/VOTUtilities.m $S/VOTConfiguration.m $S/VOTOutputRequest.m $S/VOTOutputAction.m
          $S/VOTOutputComponent.m $S/VOTOutputSpeechComponent.m $S/VOTOutputSoundComponent.m
          $S/VOTOutputManager.m $S/VOTOutputRequestRunner.m $S/VOTSound.m $S/VOTEvent.m
          $S/VOTElement.m $S/VOTStringExtras.m
          $S/VOTSpringBoardConnection.m $S/VOTDisplayManager.m $S/VOTGestureFactory.m
          $S/VOTScrubberMarker.m $S/VOTScrubber.m $S/VOTScrubberManager.m
          $S/VOTWorkspace.m $S/VOTGestureEvent.m $S/VOTElementManager.m $S/VOTRotor.m $S/VOTCommandHelper.m)
# The 3GS vot's 16 libraries, in its load-command order (otool -L).
LINK=(--pframework VoiceServices --framework AudioToolbox --framework Foundation --framework CoreFoundation
      --pframework GraphicsServices --pframework AppSupport --framework CoreGraphics --lib icucore.A
      --pframework Celestial --pframework ScreenReaderCore --pframework AXRuntime --lib Accessibility
      --pframework SpringBoardServices)
COMMON=(--objc --cflag -Wall --cflag -Wextra --cflag "-I$ROOT/$S" --ldflag -no_objc_category_merging)
if [[ ${VOT2G_TOUCH_TYPING:-0} == 1 ]]; then
  COMMON+=(--cflag -DVOT2G_TOUCH_TYPING=1)
  echo "== Touch Typing: on (VOT2G_TOUCH_TYPING=1)"
fi
if [[ ${VOT2G_DIRECT_TOUCH_TYPING:-0} == 1 ]]; then
  COMMON+=(--cflag -DVOT2G_DIRECT_TOUCH_TYPING=1)
  echo "== Direct Touch Typing: on (VOT2G_DIRECT_TOUCH_TYPING=1)"
fi
if [[ ${VOT2G_SECURE_CHARACTER:-0} == 1 ]]; then
  COMMON+=(--cflag -DVOT2G_SECURE_CHARACTER=1)
  echo "== SecureCharacter: on (VOT2G_SECURE_CHARACTER=1)"
fi
if [[ ${VOT2G_PIEZO_EARCONS:-0} == 1 ]]; then
  COMMON+=(--cflag -DVOT2G_PIEZO_EARCONS=1)
  LINK+=(--framework IOKit)
  VOT_SRCS+=($S/VOT2GPiezo.m)
  echo "== piezo earcons (iPod touch 1G): on (VOT2G_PIEZO_EARCONS=1)"
fi

if [[ ${VOT2G_BRAILLE_SCREEN_INPUT:-0} == 1 ]]; then
  COMMON+=(--cflag -DVOT2G_BRAILLE_SCREEN_INPUT=1 --cflag "-I$ROOT/bsi/include" --cflag "-I$ROOT/bsi/src")
  VOT_SRCS+=($S/VOTBrailleScreenInput.m $S/VOTBSICoreEngine.c $S/VOTBSICoreUEB1.c)
  echo "== Braille Screen Input: on (VOT2G_BRAILLE_SCREEN_INPUT=1)"
fi

echo "== vot"
"$BUILD" --type exec --out "$STAGE/$APP_REL/vot" "${COMMON[@]}" "${LINK[@]}" \
  "${VOT_SRCS[@]}" $S/VOTMain.m

echo "== test_m4 (M5 sources)"
"$BUILD" --type exec --out "$OUT/test_m4" "${COMMON[@]}" "${LINK[@]}" \
  "${VOT_SRCS[@]}" src/tests/test_m4.m

echo "== Info.plist"
if [[ -f "$REF/$APP_REL/Info.plist" ]]; then
  cp -f "$REF/$APP_REL/Info.plist" "$STAGE/$APP_REL/Info.plist"
  echo "  $APP_REL/Info.plist <- 3GS copy"
else
  cp -f "$ROOT/$S/Info.plist" "$STAGE/$APP_REL/Info.plist"
  echo "  $APP_REL/Info.plist <- $S/Info.plist (VOT2G-authored)"
fi
chmod 644 "$STAGE/$APP_REL/Info.plist"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m5/check_vot.sh"
fi
