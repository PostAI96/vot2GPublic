#!/usr/bin/env bash
# Makes the 2G reference material for the Milestone 6 Tier B app bundle and Tier A framework bundle
# checks in build/m6/tierb_ref2g/ (scratch, untracked):
#  - apps/<App>.app/<App> + Info.plist: the 2G executables, copied read-only out of
#    vot/incoming/2g_3.1.3_root.dmg with Legacy iOS Kit's hfsplus (any platform; HFSPLUS, found by
#    scripts/tool_paths.sh), or on macOS without it by mounting the image -readonly -nobrowse
#    (detached afterwards; refused while the image is mounted elsewhere); skipped when already copied;
#  - <App>.h: macho_objc_dump.py --headers of each 2G app;
#  - fw_<Framework>.h: macho_objc_dump.py --headers --cache-image of the 2G dyld cache frameworks the
#    bundles' categories target.
set -uo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export PYTHONDONTWRITEBYTECODE=1
# shellcheck source=scripts/tool_paths.sh
source "$(dirname "${BASH_SOURCE[0]}")/../tool_paths.sh"   # HFSPLUS
S="$ROOT/build/m6/tierb_ref2g"
DMG="$ROOT/vot/incoming/2g_3.1.3_root.dmg"
DSC="$ROOT/vot/incoming/2g_dyld_shared_cache_armv6"
APPS="AppStore Calculator Maps MobileCal MobileNotes MobileSlideShow MobileStore MobileTimer Stocks VoiceMemos Weather WebSheet YouTube"
# Plug-in and Settings bundles whose executables are files on the 2G (the others are in the dyld cache):
# <path in the image>|<copy under bundles/>|<header dump name>
PLUGINS="System/Library/Internet Plug-Ins/QuickTime Plugin.webplugin/QuickTime Plugin|QuickTime Plugin.webplugin/QuickTime Plugin|QuickTime_Plugin
System/Library/Internet Plug-Ins/YouTubePlugIn.webplugin/YouTubePlugIn|YouTubePlugIn.webplugin/YouTubePlugIn|YouTubePlugIn
Library/Application Support/Mail/Plugins/MailAttachmentPlugin.webplugin/MailAttachmentPlugin|MailAttachmentPlugin.webplugin/MailAttachmentPlugin|MailAttachmentPlugin
System/Library/PreferenceBundles/WirelessModemSettings.bundle/WirelessModemSettings|WirelessModemSettings.bundle/WirelessModemSettings|WirelessModemSettings"
mkdir -p "$S/apps" "$S/bundles"
need=0
for a in $APPS; do [[ -f "$S/apps/$a.app/$a" ]] || need=1; done
while IFS='|' read -r src dst hdr; do [[ -f "$S/bundles/$dst" ]] || need=1; done <<< "$PLUGINS"
plist_exe() { python3 -I -c 'import plistlib, sys; print(plistlib.load(open(sys.argv[1], "rb"))["CFBundleExecutable"])' "$1"; }
if [[ $need -eq 1 && -n "${HFSPLUS:-}" && -x "${HFSPLUS:-}" ]]; then
  # Legacy iOS Kit's hfsplus reads the image directly: no mounting, works on Linux too.
  for a in $APPS; do
    mkdir -p "$S/apps/$a.app"
    "$HFSPLUS" "$DMG" extract "/Applications/$a.app/Info.plist" "$S/apps/$a.app/Info.plist" >/dev/null 2>&1 \
      || { echo "make_ref2g_tierb.sh: could not read /Applications/$a.app from $DMG" >&2; exit 1; }
    ex="$(plist_exe "$S/apps/$a.app/Info.plist")"
    "$HFSPLUS" "$DMG" extract "/Applications/$a.app/$ex" "$S/apps/$a.app/$ex" >/dev/null 2>&1
  done
  while IFS='|' read -r src dst hdr; do
    mkdir -p "$S/bundles/$(dirname "$dst")"
    "$HFSPLUS" "$DMG" extract "/$src" "$S/bundles/$dst" >/dev/null 2>&1
  done <<< "$PLUGINS"
elif [[ $need -eq 1 ]]; then
  command -v hdiutil >/dev/null 2>&1 || { echo "make_ref2g_tierb.sh: no hfsplus (Legacy iOS Kit's) and no hdiutil" >&2; exit 1; }
  if hdiutil info | grep -q "2g_3.1.3_root.dmg"; then
    echo "make_ref2g_tierb.sh: $DMG is mounted elsewhere; retry later" >&2
    exit 1
  fi
  mkdir -p "$S/mnt"
  hdiutil attach -readonly -nobrowse -mountpoint "$S/mnt" "$DMG" >/dev/null
  for a in $APPS; do
    d="$S/mnt/Applications/$a.app"
    ex="$(plist_exe "$d/Info.plist")"
    mkdir -p "$S/apps/$a.app"
    cp "$d/$ex" "$d/Info.plist" "$S/apps/$a.app/"
  done
  while IFS='|' read -r src dst hdr; do
    mkdir -p "$S/bundles/$(dirname "$dst")"
    cp "$S/mnt/$src" "$S/bundles/$dst"
  done <<< "$PLUGINS"
  hdiutil detach "$S/mnt" >/dev/null
fi
for a in $APPS; do
  [[ -f "$S/$a.h" ]] || python3 "$ROOT/scripts/macho_objc_dump.py" --headers "$S/apps/$a.app/$a" --output "$S/$a.h"
done
while IFS='|' read -r src dst hdr; do
  [[ -f "$S/$hdr.h" ]] || python3 "$ROOT/scripts/macho_objc_dump.py" --headers "$S/bundles/$dst" --output "$S/$hdr.h"
done <<< "$PLUGINS"
for p in /System/Library/PreferenceBundles/AirPortSettings.bundle/AirPortSettings \
         /System/Library/PreferenceBundles/ManagedConfigurationUI.bundle/ManagedConfigurationUI \
         /System/Library/PreferenceBundles/AccountSettings/MobileMailSettings.bundle/MobileMailSettings \
         /System/Library/PublishingBundles/PublishToMobileMe.bundle/PublishToMobileMe \
         /System/Library/PublishingBundles/PublishToYouTube.bundle/PublishToYouTube \
         /System/Library/Frameworks/UIKit.framework/UIKit /System/Library/Frameworks/Foundation.framework/Foundation \
         /System/Library/PrivateFrameworks/Preferences.framework/Preferences /System/Library/PrivateFrameworks/ChatKit.framework/ChatKit \
         /System/Library/Frameworks/MessageUI.framework/MessageUI /System/Library/Frameworks/AddressBookUI.framework/AddressBookUI \
         /System/Library/Frameworks/MapKit.framework/MapKit /System/Library/PrivateFrameworks/GMM.framework/GMM \
         /System/Library/PrivateFrameworks/Calendar.framework/Calendar /System/Library/PrivateFrameworks/CalendarUI.framework/CalendarUI \
         /System/Library/Frameworks/MediaPlayer.framework/MediaPlayer /System/Library/PrivateFrameworks/PhotoLibrary.framework/PhotoLibrary \
         /System/Library/PrivateFrameworks/iTunesStoreUI.framework/iTunesStoreUI /System/Library/PrivateFrameworks/WebCore.framework/WebCore /System/Library/PrivateFrameworks/YouTube.framework/YouTube /System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration /System/Library/PrivateFrameworks/iTunesStore.framework/iTunesStore; do
  n=$(basename "$p")
  [[ -f "$S/fw_$n.h" ]] || python3 "$ROOT/scripts/macho_objc_dump.py" --headers --cache-image "$p" "$DSC" --output "$S/fw_$n.h"
done
ls "$S"
