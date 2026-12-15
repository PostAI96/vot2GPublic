#!/usr/bin/env bash
# Builds VOT2G Milestone 4 for armv6:
#   stage/rootfs/System/Library/CoreServices/VoiceOverTouch.app/vot (+ Info.plist) and build/m4/test_m4,
# then runs scripts/m4_static_checks.sh.
# Same environment overrides as build_local.sh (VO2G_ROOT, CLANG, LD_CLASSIC, LDID, VO2G_SKIP_SIGN).
# Info.plist: Stephen's 3GS copy under vot/3gs_3.1.3 when present (Apple's file), else the
# VOT2G-authored src/VoiceOverTouch/Info.plist (same keys, CFBundleExecutable spelled out).
# The rest of VoiceOverTouch.app (sounds, plists, .lproj) is Apple's: scripts/stage_m4_resources.sh.
# VOT2G_TESTING_OFF=1 (bootstrap.sh --testing-off) builds the same and skips the static checks.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"

BUILD="$ROOT/scripts/build_local.sh"
STAGE="$ROOT/stage/rootfs"
OUT="$ROOT/build/m4"
REF="$ROOT/vot/3gs_3.1.3"
APP_REL="System/Library/CoreServices/VoiceOverTouch.app"
mkdir -p "$OUT" "$STAGE/$APP_REL"

S=src/VoiceOverTouch
VOT_SRCS=($S/VOTUtilities.m $S/VOTConfiguration.m $S/VOTOutputRequest.m $S/VOTOutputAction.m
          $S/VOTOutputComponent.m $S/VOTOutputSpeechComponent.m $S/VOTOutputSoundComponent.m
          $S/VOTOutputManager.m $S/VOTOutputRequestRunner.m $S/VOTSound.m $S/VOTEvent.m
          $S/VOTSpringBoardConnection.m $S/VOTDisplayManager.m $S/VOTElement.m $S/VOTGestureFactory.m
          $S/VOTWorkspace.m)
# The 3GS vot's 16 libraries, in its load-command order (otool -L).
LINK=(--pframework VoiceServices --framework AudioToolbox --framework Foundation --framework CoreFoundation
      --pframework GraphicsServices --pframework AppSupport --framework CoreGraphics --lib icucore.A
      --pframework Celestial --pframework ScreenReaderCore --pframework AXRuntime --lib Accessibility
      --pframework SpringBoardServices)
COMMON=(--objc --cflag -Wall --cflag -Wextra --cflag "-I$ROOT/$S" --ldflag -no_objc_category_merging)

echo "== vot"
"$BUILD" --type exec --out "$STAGE/$APP_REL/vot" "${COMMON[@]}" "${LINK[@]}" \
  "${VOT_SRCS[@]}" $S/VOTMain.m

echo "== test_m4"
"$BUILD" --type exec --out "$OUT/test_m4" "${COMMON[@]}" "${LINK[@]}" \
  "${VOT_SRCS[@]}" src/tests/test_m4.m

echo "== votctl"
"$BUILD" --type exec --out "$OUT/votctl" --cflag -Wall --cflag -Wextra --lib Accessibility --framework CoreFoundation \
  src/tests/votctl.c

echo "== Info.plist"
if [[ -f "$REF/$APP_REL/Info.plist" ]]; then
  cp -f "$REF/$APP_REL/Info.plist" "$STAGE/$APP_REL/Info.plist"
  echo "  $APP_REL/Info.plist <- 3GS copy"
else
  cp -f "$ROOT/$S/Info.plist" "$STAGE/$APP_REL/Info.plist"
  echo "  $APP_REL/Info.plist <- $S/Info.plist (VOT2G-authored)"
fi
chmod 644 "$STAGE/$APP_REL/Info.plist"

if [[ ${VOT2G_TESTING_OFF:-0} == 1 ]]; then
  echo "== m4 static checks: skipped (VOT2G_TESTING_OFF=1, bootstrap.sh --testing-off)"
else
  "$ROOT/scripts/m4_static_checks.sh"
fi
