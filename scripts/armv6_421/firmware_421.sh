#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The 4.2.1 build's firmware step: gets the four iOS 4.2.1 IPSWs it reads, decrypts their root
# filesystems with Legacy iOS Kit's dmg tool and the published keys, and lays them out the way
# build_421.py and verify_421.py read them (VOT421_VOTDIFF), as the votdiff extractions they were
# developed on (docs/armv6-421.md):
#
#   <out>/ipod3_4.2.1/vot/rootfs/...         iPod touch 3G (ARMv7): VoiceOver, the accessibility bundles
#   <out>/ipod3_4.2.1/vot/decached/          and frameworks' folders, resources; the accessibility
#   <out>/ipod3_4.2.1/tmp_rootfs/dyld_shared_cache_armv7   libraries decached from its shared cache
#   <out>/3gs_4.2.1/...                      the same for the iPhone 3GS (ARMv7)
#   <out>/iphone1-2_4.2.1/rootfs/            the target's whole root filesystem, and rootfs_listing.txt
#   <out>/ipod2_4.2.1/rootfs/                (find . | sort), for the link check and the staging
#   <out>/iphone3-1_4.2.1/tmp_rootfs/dyld_shared_cache_armv7   only with --voice-control and the iPhone 3G,
#                                            and only when the 3GS's VoiceDial.vsplugin does not match the stored
#                                            fixup table: the iPhone 4's (iPhone3,1) 4.2.1 shared cache, the second
#                                            copy of VoiceDial.vsplugin that build_421.py --voice-control yes diffs
#
# The same paths and lists as votdiff/_tools/extract.sh. The ARMv7 parts are read with Legacy iOS
# Kit's hfsplus tool instead of mounting (as scripts/vot2g/firmware.sh does for 3.1.3); the targets'
# whole volumes are copied from a read-only hdiutil mount on macOS, because hfsplus crashes on them.
# Run for real on 2026-12-01 against the votdiff extractions (docs/setup.md on the main branch, "What is tested").
#
#   scripts/armv6_421/firmware_421.sh --lik <Legacy iOS Kit dir> [--out DIR] [--device MODEL ...]
#                                     [--ipsw FILE ...] [--ipsw-dir DIR] [--force] [--dry-run]
#                                     [--voice-control]
#
# --device iPhone1,2 or iPod2,1 (repeatable; default both): which targets' firmware to get. Both
# ARMv7 sources are always needed (the framework extractor compares them). --ipsw FILE: your own copy
# of any of the IPSWs, recognised by its SHA-1. Default --out: vot/421 in this checkout.
# --voice-control (for bootstrap_421.sh --voice-control yes): with the iPhone 3G among the devices, checks
# the 3GS cache's VoiceDial.vsplugin against the stored fixup table (voicedial_fixups.json); only if it
# does not match, also gets the iPhone 4's 4.2.1 IPSW (iPhone3,1 8C148, 624 MiB) and keeps only its
# shared cache, for the two-copy method.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/vot2g/lib.sh
source "$HERE/../vot2g/lib.sh"
# shellcheck source=scripts/vot2g/firmware.conf
source "$VOT2G_LIB_DIR/firmware.conf"

LIK=""; OUT="$VOT2G_REPO/vot/421"; IPSW_DIR="$VOT2G_REPO/vot/ipsw"; FORCE=0; DEVICES=(); GIVEN=(); VOICE_CONTROL=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --lik) LIK="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --device) DEVICES+=("$2"); shift 2 ;;
        --ipsw) GIVEN+=("$2"); shift 2 ;;
        --ipsw-dir) IPSW_DIR="$2"; shift 2 ;;
        --force) FORCE=1; shift ;;
        --voice-control) VOICE_CONTROL=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1 (see --help)" ;;
    esac
done
detect_platform
[[ -n $LIK ]] || die "--lik <Legacy iOS Kit dir> is required (its dmg and hfsplus tools do the work)"
[[ ${#DEVICES[@]} -gt 0 ]] || DEVICES=("iPhone1,2" "iPod2,1")
for d in "${DEVICES[@]}"; do case "$d" in iPhone1,2|iPod2,1) ;; *) die "--device takes iPhone1,2 or iPod2,1 (the ARMv6 devices that run 4.2.1)" ;; esac; done
BIN="$(lik_bin_dir "$LIK")"; DMG="$BIN/dmg"; HFS="$BIN/hfsplus"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    [[ -x $DMG && -x $HFS ]] || die "Legacy iOS Kit's dmg/hfsplus not found in $BIN (is $LIK a Legacy iOS Kit checkout?)"
    python3_ok || die "Python 3.8 or newer is needed (python3)"
fi
INC="$OUT/incoming"
# get_ipsw, rootfs_key, decrypt_rootfs, sha1_tag, hfs_extract_dir, hfs_extract_file
# shellcheck source=scripts/vot2g/fw_functions.sh
source "$VOT2G_LIB_DIR/fw_functions.sh"

# A user's IPSW for <device>, if one of --ipsw is it (by SHA-1; by name under --dry-run).
given_for() { # <sha1> <file name>
    local f
    for f in ${GIVEN[@]+"${GIVEN[@]}"}; do
        if [[ $VOT2G_DRY_RUN == 1 ]]; then [[ "$(basename "$f")" == "$2" ]] && { echo "$f"; return; }
        elif [[ "$(sha1_of "$f")" == "$1" ]]; then echo "$f"; return; fi
    done
}

# What extract.sh copies out of the ARMv7 sources.
SRC_DIRS=(
    System/Library/CoreServices/VoiceOverTouch.app
    System/Library/AccessibilityBundles
    System/Library/PreferenceBundles/AccessibilitySettings.bundle
    System/Library/PrivateFrameworks/AXRuntime.framework
    System/Library/PrivateFrameworks/ScreenReaderCore.framework
    System/Library/PrivateFrameworks/UIAccessibility.framework
    System/Library/PrivateFrameworks/VoiceServices.framework
    System/Library/PrivateFrameworks/ScreenReaderOutput.framework
    System/Library/PrivateFrameworks/ScreenReaderOutputServer.framework
    System/Library/PrivateFrameworks/ScreenReaderBrailleDriver.framework
    System/Library/SpringBoardPlugins/ZoomTouch.bundle
    System/Library/VoiceServices
    System/Library/ScreenReader
)
SRC_FILES=(
    System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist
    System/Library/LaunchDaemons/com.apple.voiced.plist
    Applications/Preferences.app/General.plist
    Applications/Preferences.app/Settings.plist
)
SRC_CACHE_IMAGES=(
    /usr/lib/libAccessibility.dylib
    /System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime
    /System/Library/PrivateFrameworks/ScreenReaderCore.framework/ScreenReaderCore
    /System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility
    /System/Library/PrivateFrameworks/VoiceServices.framework/VoiceServices
    /System/Library/PrivateFrameworks/ScreenReaderOutput.framework/ScreenReaderOutput
    /System/Library/PrivateFrameworks/ScreenReaderOutputServer.framework/ScreenReaderOutputServer
    /System/Library/PrivateFrameworks/ScreenReaderBrailleDriver.framework/ScreenReaderBrailleDriver
)

# fetch <device> -> IPSW (downloaded or the user's, SHA-1 checked)
fetch() {
    fw_target "$1" 4.2.1 || die "no firmware entry for $1 4.2.1 in firmware.conf"
    step "Firmware: $1 4.2.1 ($FW_T_BUILD), from $FW_T_SOURCE"
    IPSW="$(get_ipsw "$1 4.2.1" "$(given_for "$FW_T_SHA1" "$FW_T_FILE")" "$FW_T_FILE" "$FW_T_URL" "$FW_T_SHA1" "$FW_T_BYTES")" || exit 1
}
# decrypt <device> <dir name> -> IMG (decrypted raw image); after fetch
decrypt() {
    local key
    key="$(rootfs_key "$1" "$FW_T_BUILD" "")"
    [[ -n $key ]] || die "could not get the $1 $FW_T_BUILD root filesystem key from $FW_KEYS_URL"
    IMG="$INC/${2}_root.dmg"
    decrypt_rootfs "$1 4.2.1" "$IPSW" "$key" "$IMG"
}

# ARMv7 source: VoiceOver's parts, the shared cache, the decached accessibility libraries.
extract_source() { # <device> <dir name>
    local B="$OUT/$2" R="$OUT/$2/vot/rootfs" D="$OUT/$2/vot/decached" MARK="$OUT/$2/.vot2g-extracted" d f p
    fetch "$1"
    if [[ $FORCE != 1 && -s $MARK && "$(cat "$MARK")" == "$(sha1_tag "$IPSW")" ]]; then
        ok "$1 VoiceOver parts already extracted to $B"; return 0
    fi
    decrypt "$1" "$2"
    step "Extracting the VoiceOver parts of the $1 4.2.1 root filesystem to $B"
    for d in "${SRC_DIRS[@]}"; do info "$d/"; hfs_extract_dir "$IMG" "$d" "$R/$d"; done
    for f in "${SRC_FILES[@]}"; do info "$f"; hfs_extract_file "$IMG" "$f" "$R/$f"; done
    info "System/Library/CoreServices/SpringBoard.app/*AP.plist"
    run rm -rf "$B/tmp_rootfs/sb"
    hfs_extract_dir "$IMG" System/Library/CoreServices/SpringBoard.app "$B/tmp_rootfs/sb"
    run mkdir -p "$R/System/Library/CoreServices/SpringBoard.app"
    run_sh "cp -p '$B/tmp_rootfs/sb/'*AP.plist '$R/System/Library/CoreServices/SpringBoard.app/' && rm -rf '$B/tmp_rootfs/sb'"
    info "dyld_shared_cache_armv7"
    hfs_extract_file "$IMG" "$FW_DSC_PATH/dyld_shared_cache_armv7" "$B/tmp_rootfs/dyld_shared_cache_armv7"
    step "Decaching the accessibility libraries from the $1 shared cache"
    local in_cache=()
    for p in "${SRC_CACHE_IMAGES[@]}"; do
        # A library that is a real file on disk (not in the cache) is copied, as extract.sh does.
        if [[ $VOT2G_DRY_RUN != 1 ]] && ( "$HFS" "$IMG" extract "$p" "$R$p" > /dev/null 2>&1 ) 2> /dev/null && [[ -s $R$p ]]; then
            info "on disk, copied: $p"; continue
        fi
        [[ $VOT2G_DRY_RUN == 1 ]] || rm -f "$R$p"
        in_cache+=("$p")
    done
    run mkdir -p "$D"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then
        run py "$VOT2G_REPO/scripts/extract_dsc_dylib.py" "$B/tmp_rootfs/dyld_shared_cache_armv7" "$D" "${in_cache[@]}"
    else
        # Only the images this cache has (inspect_dsc), as extract.sh does; cache_images.txt records it.
        py - "$B/tmp_rootfs/dyld_shared_cache_armv7" "$VOT2G_REPO/scripts" "${in_cache[@]}" > "$B/vot/cache_images.txt" <<'PY' || die "could not read the $1 shared cache"
import sys; sys.path.insert(0, sys.argv[2]); from inspect_dsc import DyldSharedCache
d = DyldSharedCache(sys.argv[1]); have = {i["path"] for i in d.images}
for p in sys.argv[3:]: print(("IN_CACHE " if p in have else "ABSENT ") + p)
PY
        local imgs=()
        while read -r what p; do [[ $what == IN_CACHE ]] && imgs+=("$p"); done < "$B/vot/cache_images.txt"
        py "$VOT2G_REPO/scripts/extract_dsc_dylib.py" "$B/tmp_rootfs/dyld_shared_cache_armv7" "$D" "${imgs[@]}" > /dev/null \
            || die "decaching failed (scripts/extract_dsc_dylib.py)"
        sha1_tag "$IPSW" > "$MARK"
    fi
    run rm -f "${IMG:?}" "$IMG.source-sha1"   # everything needed is extracted
    ok "$1 parts in $R, decached libraries in $D"
}

# --voice-control: only the shared cache of an ARMv7 firmware (the iPhone 4's, for VoiceDial.vsplugin).
extract_cache_only() { # <device> <dir name>
    local B="$OUT/$2" MARK="$OUT/$2/.vot2g-extracted"
    fetch "$1"
    if [[ $FORCE != 1 && -s $MARK && "$(cat "$MARK")" == "$(sha1_tag "$IPSW")" ]]; then
        ok "$1 shared cache already extracted to $B/tmp_rootfs"; return 0
    fi
    decrypt "$1" "$2"
    step "Extracting the $1 4.2.1 shared cache to $B/tmp_rootfs (Voice Control: VoiceDial.vsplugin)"
    run mkdir -p "$B/tmp_rootfs"
    hfs_extract_file "$IMG" "$FW_DSC_PATH/dyld_shared_cache_armv7" "$B/tmp_rootfs/dyld_shared_cache_armv7"
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        [[ -s $B/tmp_rootfs/dyld_shared_cache_armv7 ]] || die "no dyld_shared_cache_armv7 in the $1 root filesystem"
        sha1_tag "$IPSW" > "$MARK"
    fi
    run rm -f "${IMG:?}" "$IMG.source-sha1"
    ok "$1 shared cache in $B/tmp_rootfs"
}

# --voice-control, iPhone 3G: does VoiceDial.vsplugin need the iPhone 4's cache? Not when the 3GS
# cache's copy (extracted above) is the one the stored fixup table (voicedial_fixups.json) was made
# for: same SHA-1 and every recorded pointer location as recorded (standalone_dylib.py --check-cache,
# the same check build_421.py makes). Returns 0 (needed) or 1 (not needed), and says which.
voicedial_needs_iphone4() {
    local C="$OUT/3gs_4.2.1/tmp_rootfs/dyld_shared_cache_armv7" T="$HERE/voicedial_fixups.json" why rc
    if [[ $VOT2G_DRY_RUN == 1 && ! -s $C ]]; then
        info "[dry-run] python3 -I -B $HERE/standalone_dylib.py --table $T --check-cache --cache-a $C"
        info "VoiceDial: the iPhone 4 firmware below is fetched only if the iPhone 3GS copy does not match the stored fixup table."
        return 0
    fi
    why="$(py "$HERE/standalone_dylib.py" --table "$T" --check-cache --cache-a "$C" 2>&1)"; rc=$?
    if (( rc == 0 )); then
        ok "VoiceDial: the iPhone 3GS copy matches the stored fixup table, so the iPhone 4 firmware is not needed."
        return 1
    fi
    (( rc == 3 )) || die "checking VoiceDial against the stored fixup table failed: $why"
    why="$(printf '%s\n' "$why" | sed -n 's/^TABLE MISMATCH: //p' | head -n 1)"
    info "VoiceDial: the iPhone 3GS copy does not match the stored fixup table ($why), so the iPhone 4 firmware is fetched to diff two copies."
    return 0
}

# ARMv6 target: the whole root filesystem and its listing.
extract_target() { # <device> <dir name>
    local B="$OUT/$2" MARK="$OUT/$2/.vot2g-extracted"
    fetch "$1"
    if [[ $FORCE != 1 && -s $MARK && "$(cat "$MARK")" == "$(sha1_tag "$IPSW")" ]]; then
        ok "$1 root filesystem already extracted to $B/rootfs"; return 0
    fi
    decrypt "$1" "$2"
    step "Extracting the whole $1 4.2.1 root filesystem to $B/rootfs"
    [[ -d $B/rootfs ]] && run chmod -R u+w "$B/rootfs"   # the copied volume keeps its read-only folders
    run rm -rf "$B/rootfs"
    run mkdir -p "$B/rootfs"
    # Legacy iOS Kit's hfsplus crashes (segfault) part-way through this volume's Applications, Library
    # and System folders (tested 2026-12-01 on the iPod2,1 8C148 image), so on macOS the image is
    # attached read-only and copied with ditto, exactly as the votdiff extraction this build was
    # verified with was made. Elsewhere hfsplus is tried, and its crash stops the step below.
    if [[ $VOT2G_OS == macos ]]; then
        local mnt="$OUT/mnt_$2"
        run mkdir -p "$mnt"
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            run hdiutil attach -readonly -nobrowse -noverify -noautoopen -mountpoint "$mnt" "$IMG"
            run ditto "$mnt" "$B/rootfs"
            run hdiutil detach "$mnt"
        else
            hdiutil attach -readonly -nobrowse -noverify -noautoopen -mountpoint "$mnt" "$IMG" > /dev/null 2>&1 \
                || die "hdiutil could not attach the decrypted $1 image read-only"
            ditto "$mnt" "$B/rootfs" 2> /dev/null   # /.file cannot be read; everything else is copied
            hdiutil detach "$mnt" > /dev/null 2>&1 || hdiutil detach -force "$mnt" > /dev/null 2>&1
        fi
        run rmdir "$mnt"
    elif [[ $VOT2G_DRY_RUN == 1 ]]; then run "$HFS" "$IMG" extractall / "$B/rootfs"
    else
        ( "$HFS" "$IMG" extractall / "$B/rootfs" > /dev/null 2>&1 ) 2> /dev/null \
            || die "Legacy iOS Kit's hfsplus could not extract the whole $1 root filesystem (it crashes on this volume); for now the 4.2.1 build needs macOS for this step"
    fi
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        [[ -f $B/rootfs/System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv6 ]] \
            || die "the $1 root filesystem has no dyld_shared_cache_armv6 after extraction"
    fi
    run_sh "cd '$B/rootfs' && find . | LC_ALL=C sort > '$B/rootfs_listing.txt'"
    [[ $VOT2G_DRY_RUN == 1 ]] || sha1_tag "$IPSW" > "$MARK"
    run rm -f "${IMG:?}" "$IMG.source-sha1"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then ok "$1 root filesystem in $B/rootfs"
    else ok "$1 root filesystem in $B/rootfs ($(wc -l < "$B/rootfs_listing.txt" | tr -d ' ') entries)"; fi
}

run mkdir -p "$OUT" "$INC"
extract_source iPod3,1 ipod3_4.2.1
extract_source iPhone2,1 3gs_4.2.1
for d in "${DEVICES[@]}"; do
    case "$d" in iPhone1,2) extract_target iPhone1,2 iphone1-2_4.2.1 ;; iPod2,1) extract_target iPod2,1 ipod2_4.2.1 ;; esac
done
if (( VOICE_CONTROL )); then
    for d in "${DEVICES[@]}"; do
        [[ $d == iPhone1,2 ]] || continue
        voicedial_needs_iphone4 && extract_cache_only iPhone3,1 iphone3-1_4.2.1
    done
fi
echo "FIRMWARE 4.2.1 READY: $OUT"
