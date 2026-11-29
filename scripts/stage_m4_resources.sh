#!/usr/bin/env bash
# Stages the 3GS (Apple) resources for VOT2G Milestone 4 from vot/3gs_3.1.3 into stage/rootfs:
#   VoiceOverTouch.app: everything but the vot executable (Info.plist, the 23 Sounds/*.aiff,
#     VOTEmojiCharacters / VOTLanguageExceptions / VOTLanguageToLocale / VOTOutputTextProcessing
#     plists, and the .lproj string tables);
#   ScreenReaderCore.framework and AXRuntime.framework: their Info.plist.
# Apple's files, so the staged copies are gitignored. Without vot/ this prints what is missing and
# exits 0 (vot then has no greeting text and no sounds).
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_ROOT="$ROOT/vot/3gs_3.1.3"
DST_ROOT="$ROOT/stage/rootfs"
APP=System/Library/CoreServices/VoiceOverTouch.app

if [[ ! -d "$SRC_ROOT/$APP" ]]; then
  echo "stage_m4_resources.sh: $SRC_ROOT/$APP not found; 3GS resources not staged."
  echo "  needed: $APP/ (all but vot), System/Library/PrivateFrameworks/{ScreenReaderCore,AXRuntime}.framework/Info.plist"
  exit 0
fi

n=0
while IFS= read -r f; do
  mkdir -p "$DST_ROOT/$APP/$(dirname "$f")"
  cp -f "$SRC_ROOT/$APP/$f" "$DST_ROOT/$APP/$f"
  chmod 644 "$DST_ROOT/$APP/$f"
  n=$((n+1))
done < <(cd "$SRC_ROOT/$APP" && find . -type f ! -name vot ! -name .DS_Store | sed 's|^\./||')
find "$DST_ROOT/$APP" -type d -exec chmod 755 {} +
echo "  staged $n files of $APP"

for fw in ScreenReaderCore AXRuntime; do
  rel=System/Library/PrivateFrameworks/$fw.framework/Info.plist
  if [[ -f "$SRC_ROOT/$rel" ]]; then
    cp -f "$SRC_ROOT/$rel" "$DST_ROOT/$rel"
    chmod 644 "$DST_ROOT/$rel"
    echo "  staged $rel"
  fi
done
