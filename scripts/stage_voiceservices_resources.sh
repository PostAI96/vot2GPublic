#!/usr/bin/env bash
# Stages VoiceServices.framework's 3GS (Apple) resources into stage/rootfs: Info.plist, every
# Vocalizer voice in TTSResources/ (33 locales, about 36.5 MiB; common/ and language_fallbacks.plist
# too) and com.apple.voiced.plist. Apple's files, so the staged copies are gitignored. The voiced and
# VoiceServices executables are ours (scripts/build_core.sh).
#   VOT2G_TTS_LOCALES="en-US fr-FR ..."  stage only these voices (en-US is always staged: VoiceServices
#                                        falls back to it). Default: all of them.
# Source: vot/3gs_3.1.3 (scripts/vot2g/firmware.sh). The payload tar is built straight from the
# firmware by scripts/vot2g/payload.py with the same rules, so this is for live testing.
set -euo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_ROOT="$ROOT/vot/3gs_3.1.3"
DST_ROOT="$ROOT/stage/rootfs"
VS_REL="System/Library/PrivateFrameworks/VoiceServices.framework"
TTS="$SRC_ROOT/$VS_REL/TTSResources"
if [[ ! -d "$TTS" ]]; then
  echo "stage_voiceservices_resources.sh: $TTS not found; run scripts/vot2g/firmware.sh first."
  exit 0
fi
mkdir -p "$DST_ROOT/$VS_REL/TTSResources" "$DST_ROOT/System/Library/LaunchDaemons"
install_file() { mkdir -p "$(dirname "$2")"; cp -f "$1" "$2"; chmod 644 "$2"; }
install_file "$SRC_ROOT/$VS_REL/Info.plist" "$DST_ROOT/$VS_REL/Info.plist"
install_file "$TTS/language_fallbacks.plist" "$DST_ROOT/$VS_REL/TTSResources/language_fallbacks.plist"
install_file "$SRC_ROOT/System/Library/LaunchDaemons/com.apple.voiced.plist" "$DST_ROOT/System/Library/LaunchDaemons/com.apple.voiced.plist"
n=0
for d in "$TTS"/*/; do
  loc="$(basename "$d")"
  if [[ -n "${VOT2G_TTS_LOCALES:-}" && "$loc" != common && "$loc" != en-US && " $VOT2G_TTS_LOCALES " != *" $loc "* ]]; then
    continue
  fi
  for f in "$d"*; do
    [[ -f "$f" ]] && install_file "$f" "$DST_ROOT/$VS_REL/TTSResources/$loc/$(basename "$f")"
  done
  n=$((n + 1))
done
find "$DST_ROOT/$VS_REL" -type d -exec chmod 755 {} +
echo "Staged VoiceServices resources: Info.plist, language_fallbacks.plist, $n TTSResources folders ($(du -sk "$DST_ROOT/$VS_REL/TTSResources" | cut -f1) KB), com.apple.voiced.plist"
