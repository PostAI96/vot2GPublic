#!/usr/bin/env bash
# Stages the 3GS (Apple) resource files for VOT2G Milestone 3 from vot/3gs_3.1.3 into stage/rootfs.
# These are Apple's files, so the staged copies are gitignored, as with stage_voiceservices_resources.sh.
# Every non-executable file of each bundle is copied: Info.plist, plists, images, .lproj string tables.
# Without vot/ (before scripts/vot2g/firmware.sh has run) this prints what is missing and exits 0; the
# components still load (build_m3.sh stages the VOT2G-authored Info.plists), but
# AccessibilitySettings.bundle has no specifier plists, so its Settings pane would be empty.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_ROOT="$ROOT/vot/3gs_3.1.3"
DST_ROOT="$ROOT/stage/rootfs"

if [[ ! -d "$SRC_ROOT" ]]; then
  echo "stage_m3_resources.sh: $SRC_ROOT not found; 3GS resources not staged."
  echo "  needed: System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/ (all but the executable)"
  echo "          System/Library/PreferenceBundles/AccessibilitySettings.bundle/ (all but the executable)"
  echo "          System/Library/PrivateFrameworks/UIAccessibility.framework/ (Info.plist, BlacklistedBundles.plist)"
  echo "          System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist"
  exit 0
fi

copy_bundle_resources() { # <rel bundle dir> <executable name>
  local rel="$1" exe="$2"
  if [[ ! -d "$SRC_ROOT/$rel" ]]; then
    echo "  missing in vot/: $rel"
    return
  fi
  mkdir -p "$DST_ROOT/$rel"
  (cd "$SRC_ROOT/$rel" && find . -type f ! -name "$exe" ! -name '.DS_Store' -print) | while read -r f; do
    mkdir -p "$DST_ROOT/$rel/$(dirname "$f")"
    cp -f "$SRC_ROOT/$rel/$f" "$DST_ROOT/$rel/$f"
    chmod 644 "$DST_ROOT/$rel/$f"
    echo "  staged $rel/${f#./}"
  done
  find "$DST_ROOT/$rel" -type d -exec chmod 755 {} +
}

copy_bundle_resources System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle AccessibilitySettingsLoader
copy_bundle_resources System/Library/PreferenceBundles/AccessibilitySettings.bundle AccessibilitySettings
copy_bundle_resources System/Library/PrivateFrameworks/UIAccessibility.framework UIAccessibility

LD=System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
if [[ -f "$SRC_ROOT/$LD" ]]; then
  mkdir -p "$DST_ROOT/$(dirname "$LD")"
  cp -f "$SRC_ROOT/$LD" "$DST_ROOT/$LD"
  chmod 644 "$DST_ROOT/$LD"
  echo "  staged $LD"
fi
