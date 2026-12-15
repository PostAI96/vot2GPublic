#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# VOT2G firmware step: get Apple's iPhone 3GS and iPhone 2G 3.1.3 IPSWs, decrypt their root
# filesystems and lay out the parts the pipeline reads, in the folders the existing scripts use:
#
#   vot/ipsw/<IPSW>                          the IPSWs (downloaded from Apple, or yours with --ipsw-*)
#   vot/incoming/3gs_3.1.3_root.dmg          decrypted 3GS root filesystem (raw HFS+ image)
#   vot/incoming/2g_3.1.3_root.dmg           decrypted 2G root filesystem
#   vot/incoming/{3gs_dyld_shared_cache_armv7,2g_dyld_shared_cache_armv6}
#   tmp_rootfs/3gs_dyld_shared_cache_armv7   (where decompile_all.py and the M3 checks look)
#   vot/3gs_3.1.3/...                        the VoiceOver parts of the 3GS root filesystem
#                                            (scripts/vot2g/firmware.conf lists them)
#   vot/3gs_3.1.3_decached/                  the five shared-cache libraries, decached for Ghidra
#   vot/ipad_3.2/System/Library/CoreServices/VoiceOverTouch.app
#                                            with --ipad only (Touch Typing, SecureCharacter): the
#                                            iPad's 3.2 VoiceOver app, for its typing-mode strings, its
#                                            secure character sound and its vot (the parity checks);
#   vot/ipad_3.2/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit
#   vot/ipad_3.2/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime
#                                            with --ipad: the iPad's UIKit.axbundle binary and its
#                                            AXRuntime, decached from its shared cache, which only
#                                            SecureCharacter's parity checks read. The iPad's root
#                                            filesystem image and shared cache are removed again
#                                            once these are extracted
#
# All of it is Apple's and all of it is gitignored (vot/, tmp_rootfs/). Decryption uses Legacy iOS
# Kit's own dmg tool and the published keys in firmware.conf; extraction uses its hfsplus tool, so
# the same commands work on macOS and Linux and nothing needs mounting or root.
#
#   scripts/vot2g/firmware.sh --lik <Legacy iOS Kit dir> [--ipsw-3gs FILE] [--ipsw-2g FILE]
#                             [--ipsw-dir DIR] [--no-2g] [--ipad] [--ipsw-ipad FILE] [--voice-control]
#                             [--ipsw-ipod3 FILE] [--voicedial] [--ipsw-3gs312 FILE] [--force] [--dry-run]
#
# --ipad downloads Apple's iPad 3.2 IPSW (iPad1,1, 7B367); --ipsw-ipad FILE uses your own 3.2 or
# 3.2.2 (7B500) instead (SHA-1 checked against both; it implies --ipad). --ipad-only does the iPad
# step alone (scripts/vot2g/components/touchtyping.sh and securecharacter.sh, after the bootstrap's own
# firmware step).
#
# --target DEVICE (iPhone1,2, iPod1,1 or iPod2,1; bootstrap.sh --device) also gets that device's own
# 3.1.3 IPSW (firmware.conf fw_target: Apple's, or for the iPod touch the mirror Legacy iOS Kit uses,
# SHA-1 checked either way; --ipsw-target FILE uses yours) and extracts its SpringBoard plists to
#   vot/target/<DEVICE>_3.1.3/System/Library/CoreServices/SpringBoard.app/<model>.plist
# for payload.py --target-rootfs. The IPSW itself is what Legacy iOS Kit restores. --target-only does
# that step alone.
#
# --voice-control (bootstrap.sh --voice-control yes; docs/voicecontrol-313.md) also gets Apple's iPod touch 3G
# 3.1.3 IPSW (iPod3,1, 7E18; --ipsw-ipod3 FILE uses yours, SHA-1 checked) and keeps only its dyld shared cache,
#   vot/voicecontrol/ipod3_dyld_shared_cache_armv7
# (the second copy of VoiceServices and iPod.vsplugin that scripts/armv6_421/standalone_dylib.py pairs with the
# 3GS's), and extracts the 3GS's SpringBoard.app (for its Voice Control strings, Jibbler.strings) to
#   vot/voicecontrol/3gs/System/Library/CoreServices/SpringBoard.app
# from the 3GS root filesystem image the 3GS step leaves in vot/incoming. With --voicedial as well (the iPhones:
# bootstrap.sh adds it for iPhone1,1 and iPhone1,2), it also gets Apple's iPhone 3GS 3.1.2 IPSW (iPhone2,1, 7D11;
# --ipsw-3gs312 FILE uses yours) and keeps only its dyld shared cache, vot/voicecontrol/3gs312_dyld_shared_cache_armv7,
# the second copy of VoiceDial.vsplugin (phone calls by voice), which no iPod touch has. --voice-control-only does
# that step alone (after the 3GS step).
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/vot2g/firmware.conf
source "$VOT2G_LIB_DIR/firmware.conf"

LIK=""; IPSW_3GS=""; IPSW_2G=""; IPSW_DIR="$VOT2G_REPO/vot/ipsw"; WITH_2G=1; FORCE=0; WITH_IPAD=0; IPAD_ONLY=0; IPSW_IPAD=""
TARGET=""; IPSW_TARGET=""; TARGET_ONLY=0; WITH_VC=0; VC_ONLY=0; IPSW_IPOD3=""; WITH_VD=0; IPSW_3GS312=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --lik) LIK="$2"; shift 2 ;;
        --ipsw-3gs) IPSW_3GS="$2"; shift 2 ;;
        --ipsw-2g) IPSW_2G="$2"; shift 2 ;;
        --ipsw-dir) IPSW_DIR="$2"; shift 2 ;;
        --no-2g) WITH_2G=0; shift ;;
        --ipad) WITH_IPAD=1; shift ;;
        --ipad-only) WITH_IPAD=1; IPAD_ONLY=1; shift ;;
        --ipsw-ipad) WITH_IPAD=1; IPSW_IPAD="$2"; shift 2 ;;
        --target) TARGET="$2"; shift 2 ;;
        --ipsw-target) IPSW_TARGET="$2"; shift 2 ;;
        --target-only) TARGET_ONLY=1; shift ;;
        --voice-control) WITH_VC=1; shift ;;
        --voice-control-only) WITH_VC=1; VC_ONLY=1; shift ;;
        --ipsw-ipod3) WITH_VC=1; IPSW_IPOD3="$2"; shift 2 ;;
        --voicedial) WITH_VC=1; WITH_VD=1; shift ;;
        --ipsw-3gs312) WITH_VC=1; WITH_VD=1; IPSW_3GS312="$2"; shift 2 ;;
        --force) FORCE=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1 (see --help)" ;;
    esac
done
detect_platform
case "$TARGET" in ""|iPhone1,1) TARGET="" ;; iPhone1,2|iPod1,1|iPod2,1) ;; *) die "--target takes iPhone1,2, iPod1,1 or iPod2,1" ;; esac
[[ -z $IPSW_TARGET || -n $TARGET ]] || die "--ipsw-target needs --target"
[[ -n $LIK ]] || die "--lik <Legacy iOS Kit dir> is required (its dmg and hfsplus tools do the work)"
BIN="$(lik_bin_dir "$LIK")"
DMG="$BIN/dmg"; HFS="$BIN/hfsplus"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    [[ -x $DMG && -x $HFS ]] || die "Legacy iOS Kit's dmg/hfsplus not found in $BIN (is $LIK a Legacy iOS Kit checkout?)"
    python3_ok || die "Python 3.8 or newer is needed (python3)"
fi
V="$VOT2G_REPO/vot"; INC="$V/incoming"; REF="$V/3gs_3.1.3"; DEC="$V/3gs_3.1.3_decached"; TMPR="$VOT2G_REPO/tmp_rootfs"

# get_ipsw, rootfs_key, rootfs_from_ipsw, decrypt_rootfs, sha1_tag, hfs_extract_dir, hfs_extract_file
# shellcheck source=scripts/vot2g/fw_functions.sh
source "$VOT2G_LIB_DIR/fw_functions.sh"

if [[ $IPAD_ONLY != 1 && $TARGET_ONLY != 1 && $VC_ONLY != 1 ]]; then
step "Firmware: iPhone 3GS 3.1.3 (VoiceOver and its resources, every language)"
IPSW_3GS="$(get_ipsw "iPhone 3GS 3.1.3" "$IPSW_3GS" "$FW_3GS_FILE" "$FW_3GS_URL" "$FW_3GS_SHA1" "$FW_3GS_BYTES")" || exit 1
KEY="$(rootfs_key "$FW_3GS_DEVICE" "$FW_3GS_BUILD" "$FW_3GS_ROOTFS_KEY")"
[[ -n $KEY ]] || die "could not get the $FW_3GS_DEVICE $FW_3GS_BUILD root filesystem key from $FW_KEYS_URL"
decrypt_rootfs "iPhone 3GS" "$IPSW_3GS" "$KEY" "$INC/3gs_3.1.3_root.dmg"

MARK="$REF/.vot2g-extracted"
if [[ $FORCE != 1 && -s $MARK && "$(cat "$MARK")" == "$(sha1_tag "$IPSW_3GS")" && -d "$DEC" ]]; then
    ok "VoiceOver parts already extracted to $REF"
else
    step "Extracting the VoiceOver parts of the 3GS root filesystem to vot/3gs_3.1.3"
    IMG="$INC/3gs_3.1.3_root.dmg"
    for d in "${FW_3GS_DIRS[@]}"; do info "$d/"; hfs_extract_dir "$IMG" "$d" "$REF/$d"; done
    for f in "${FW_3GS_FILES[@]}"; do info "$f"; hfs_extract_file "$IMG" "$f" "$REF/$f"; done
    info "dyld_shared_cache_armv7"
    hfs_extract_file "$IMG" "$FW_DSC_PATH/dyld_shared_cache_armv7" "$INC/3gs_dyld_shared_cache_armv7"
    run mkdir -p "$TMPR"
    run cp -f "$INC/3gs_dyld_shared_cache_armv7" "$TMPR/3gs_dyld_shared_cache_armv7"
    step "Decaching the five 3GS shared-cache libraries for Ghidra (vot/3gs_3.1.3_decached)"
    run mkdir -p "$DEC"
    run py "$VOT2G_REPO/scripts/extract_dsc_dylib.py" "$INC/3gs_dyld_shared_cache_armv7" "$DEC" "${FW_3GS_CACHE_IMAGES[@]}" \
        || die "decaching failed (scripts/extract_dsc_dylib.py)"
    [[ $VOT2G_DRY_RUN == 1 ]] || sha1_tag "$IPSW_3GS" > "$MARK"
    ok "3GS parts in $REF, cache in $INC and $TMPR, decached libraries in $DEC"
fi

fi   # IPAD_ONLY

if [[ $WITH_2G == 1 && $IPAD_ONLY != 1 && $TARGET_ONLY != 1 && $VC_ONLY != 1 ]]; then
    step "Firmware: iPhone 2G 3.1.3 (what Legacy iOS Kit restores; reference for the static checks)"
    IPSW_2G="$(get_ipsw "iPhone 2G 3.1.3" "$IPSW_2G" "$FW_2G_FILE" "$FW_2G_URL" "$FW_2G_SHA1" "$FW_2G_BYTES")" || exit 1
    KEY="$(rootfs_key "$FW_2G_DEVICE" "$FW_2G_BUILD" "$FW_2G_ROOTFS_KEY")"
    [[ -n $KEY ]] || die "could not get the $FW_2G_DEVICE $FW_2G_BUILD root filesystem key from $FW_KEYS_URL"
    decrypt_rootfs "iPhone 2G" "$IPSW_2G" "$KEY" "$INC/2g_3.1.3_root.dmg"
    if [[ $FORCE == 1 || ! -s "$INC/2g_dyld_shared_cache_armv6" ]]; then
        hfs_extract_file "$INC/2g_3.1.3_root.dmg" "$FW_DSC_PATH/dyld_shared_cache_armv6" "$INC/2g_dyld_shared_cache_armv6"
        run cp -f "$INC/2g_dyld_shared_cache_armv6" "$TMPR/2g_dyld_shared_cache_armv6"
    fi
    ok "2G root filesystem and dyld cache in $INC"
    echo "$IPSW_2G" > /dev/null
fi
if [[ $WITH_IPAD == 1 && $VC_ONLY != 1 ]]; then
    step "Firmware: iPad 3.2 (Touch Typing and SecureCharacter: its VoiceOver)"
    if [[ -n $IPSW_IPAD ]]; then
        [[ -s $IPSW_IPAD ]] || die "iPad IPSW not found at $IPSW_IPAD"
        if [[ $VOT2G_DRY_RUN == 1 ]]; then
            info "[dry-run] would check that $IPSW_IPAD is Apple's iPad1,1 3.2 or 3.2.2 IPSW"; IPAD_BUILD="$FW_IPAD_BUILD"
        else
            got="$(sha1_of "$IPSW_IPAD")"
            case "$got" in
                "$FW_IPAD_SHA1") IPAD_BUILD="$FW_IPAD_BUILD" ;;
                "$FW_IPAD322_SHA1") IPAD_BUILD="$FW_IPAD322_BUILD" ;;
                *) die "$IPSW_IPAD is not Apple's iPad1,1 3.2 or 3.2.2 IPSW (SHA-1 $got, expected $FW_IPAD_SHA1 or $FW_IPAD322_SHA1)" ;;
            esac
            ok "iPad IPSW verified (build $IPAD_BUILD, SHA-1 $got)"
        fi
    else
        IPSW_IPAD="$(get_ipsw "iPad 3.2" "" "$FW_IPAD_FILE" "$FW_IPAD_URL" "$FW_IPAD_SHA1" "$FW_IPAD_BYTES")" || exit 1
        IPAD_BUILD="$FW_IPAD_BUILD"
    fi
    IPAD_REF="$V/ipad_3.2"; IPAD_MARK="$IPAD_REF/.vot2g-extracted"
    APP="${FW_IPAD_DIRS[0]}"
    # Everything the extraction makes (an older one, from before SecureCharacter, is redone).
    ipad_complete() {
        local f
        [[ -f "$IPAD_REF/$APP/vot" && -f "$IPAD_REF/$APP/English.lproj/VOTLocalizedStrings.strings" \
           && -f "$IPAD_REF/$FW_IPAD_SOUND" ]] || return 1
        for f in "${FW_IPAD_FILES[@]}" "${FW_IPAD_CACHE_IMAGES[@]}"; do [[ -f "$IPAD_REF/${f#/}" ]] || return 1; done
    }
    if [[ $FORCE != 1 && -s $IPAD_MARK && "$(cat "$IPAD_MARK")" == "$(sha1_tag "$IPSW_IPAD")" ]] && ipad_complete; then
        ok "iPad VoiceOver already extracted to $IPAD_REF"
    else
        KEY="$(rootfs_key "$FW_IPAD_DEVICE" "$IPAD_BUILD" "")"
        [[ -n $KEY ]] || die "could not get the $FW_IPAD_DEVICE $IPAD_BUILD root filesystem key from $FW_KEYS_URL"
        IMG="$INC/ipad_${IPAD_BUILD}_root.dmg"
        decrypt_rootfs "iPad" "$IPSW_IPAD" "$KEY" "$IMG"
        step "Extracting the iPad's VoiceOverTouch.app, UIKit.axbundle binary and AXRuntime to vot/ipad_3.2"
        for d in "${FW_IPAD_DIRS[@]}"; do info "$d/"; hfs_extract_dir "$IMG" "$d" "$IPAD_REF/$d"; done
        for f in "${FW_IPAD_FILES[@]}"; do info "$f"; hfs_extract_file "$IMG" "$f" "$IPAD_REF/$f"; done
        # AXRuntime lives only in the iPad's shared cache: decache it to its own path, drop the cache.
        IPAD_DSC="$INC/ipad_${IPAD_BUILD}_dyld_shared_cache_armv7"
        info "dyld_shared_cache_armv7 -> ${FW_IPAD_CACHE_IMAGES[*]}"
        hfs_extract_file "$IMG" "$FW_DSC_PATH/dyld_shared_cache_armv7" "$IPAD_DSC"
        for f in "${FW_IPAD_CACHE_IMAGES[@]}"; do
            run mkdir -p "$IPAD_REF$(dirname "$f")"
            run py "$VOT2G_REPO/scripts/extract_dsc_dylib.py" "$IPAD_DSC" "$IPAD_REF$(dirname "$f")" "$f" > /dev/null \
                || die "decaching $f from the iPad's shared cache failed (scripts/extract_dsc_dylib.py)"
        done
        run rm -f "${IPAD_DSC:?}"
        if [[ $VOT2G_DRY_RUN != 1 ]]; then
            [[ -f "$IPAD_REF/$APP/vot" && -f "$IPAD_REF/$APP/English.lproj/VOTLocalizedStrings.strings" ]] \
                || die "the iPad root filesystem has no VoiceOverTouch.app with vot and English strings"
            [[ -f "$IPAD_REF/$FW_IPAD_SOUND" ]] || die "the iPad root filesystem has no /$FW_IPAD_SOUND"
            ipad_complete || die "the iPad extraction is incomplete (UIKit.axbundle or AXRuntime missing)"
            sha1_tag "$IPSW_IPAD" > "$IPAD_MARK"
        fi
        # Only these files are needed: drop the 1,000 MiB image again.
        run rm -f "${IMG:?}" "$IMG.source-sha1"
        ok "iPad VoiceOver in $IPAD_REF"
    fi
fi
if [[ -n $TARGET && $IPAD_ONLY != 1 && $VC_ONLY != 1 ]]; then
    fw_target "$TARGET" 3.1.3 || die "no firmware entry for $TARGET 3.1.3 in firmware.conf"
    step "Firmware: $TARGET 3.1.3, the device's own (from $FW_T_SOURCE)"
    IPSW_TARGET="$(get_ipsw "$TARGET 3.1.3" "$IPSW_TARGET" "$FW_T_FILE" "$FW_T_URL" "$FW_T_SHA1" "$FW_T_BYTES")" || exit 1
    T_REF="$V/target/${TARGET}_3.1.3"; T_MARK="$T_REF/.vot2g-extracted"
    if [[ $FORCE != 1 && -s $T_MARK && "$(cat "$T_MARK")" == "$(sha1_tag "$IPSW_TARGET")" ]]; then
        ok "$TARGET SpringBoard plists already extracted to $T_REF"
    else
        KEY="$(rootfs_key "$TARGET" "$FW_T_BUILD" "")"
        [[ -n $KEY ]] || die "could not get the $TARGET $FW_T_BUILD root filesystem key from $FW_KEYS_URL"
        IMG="$INC/target_${TARGET}_3.1.3_root.dmg"
        decrypt_rootfs "$TARGET" "$IPSW_TARGET" "$KEY" "$IMG"
        step "Extracting $TARGET's SpringBoard plists to $T_REF"
        got=0
        for m in M68AP N82AP N45AP N72AP; do
            f="$FW_TARGET_FILES_GLOB/$m.plist"
            run mkdir -p "$T_REF/$FW_TARGET_FILES_GLOB"
            if [[ $VOT2G_DRY_RUN == 1 ]]; then run "$HFS" "$IMG" extract "/$f" "$T_REF/$f"; got=1; continue; fi
            "$HFS" "$IMG" extract "/$f" "$T_REF/$f" > /dev/null 2>&1
            if [[ -s $T_REF/$f ]]; then info "$f"; got=$((got + 1)); else rm -f "$T_REF/$f"; fi
        done
        (( got > 0 )) || die "no SpringBoard plist found in the $TARGET root filesystem"
        [[ $VOT2G_DRY_RUN == 1 ]] || sha1_tag "$IPSW_TARGET" > "$T_MARK"
        run rm -f "${IMG:?}" "$IMG.source-sha1"   # only the plists are needed
        ok "$TARGET plists in $T_REF"
    fi
fi
if [[ $WITH_VC == 1 && $IPAD_ONLY != 1 && $TARGET_ONLY != 1 ]]; then
    step "Firmware: Voice Control (the iPod touch 3G's 3.1.3 dyld cache; the 3GS's SpringBoard strings)"
    VC="$V/voicecontrol"; VC_MARK="$VC/.vot2g-extracted"; VC_CACHE="$VC/ipod3_dyld_shared_cache_armv7"
    IMG3GS="$INC/3gs_3.1.3_root.dmg"
    IPSW_IPOD3="$(get_ipsw "iPod touch 3G 3.1.3" "$IPSW_IPOD3" "$FW_IPOD3_FILE" "$FW_IPOD3_URL" "$FW_IPOD3_SHA1" "$FW_IPOD3_BYTES")" || exit 1
    vc_complete() {
        [[ -s $VC_CACHE ]] || return 1
        compgen -G "$VC/3gs/${FW_VC_3GS_DIRS[0]}/*.lproj/Jibbler.strings" > /dev/null
    }
    if [[ $FORCE != 1 && -s $VC_MARK && "$(cat "$VC_MARK")" == "$(sha1_tag "$IPSW_IPOD3")" ]] && vc_complete; then
        ok "Voice Control firmware parts already in $VC"
    else
        [[ $VOT2G_DRY_RUN == 1 || -s $IMG3GS ]] || die "no decrypted 3GS root filesystem at $IMG3GS: run the firmware step without --voice-control-only first"
        KEY="$(rootfs_key "$FW_IPOD3_DEVICE" "$FW_IPOD3_BUILD" "$FW_IPOD3_ROOTFS_KEY")"
        [[ -n $KEY ]] || die "could not get the $FW_IPOD3_DEVICE $FW_IPOD3_BUILD root filesystem key from $FW_KEYS_URL"
        IMG="$VC/ipod3_3.1.3_root.dmg"
        decrypt_rootfs "iPod touch 3G" "$IPSW_IPOD3" "$KEY" "$IMG"
        info "dyld_shared_cache_armv7 (iPod touch 3G)"
        hfs_extract_file "$IMG" "$FW_DSC_PATH/dyld_shared_cache_armv7" "$VC_CACHE"
        run rm -f "${IMG:?}" "$IMG.source-sha1"   # only the cache is needed
        for d in "${FW_VC_3GS_DIRS[@]}"; do info "3GS $d/"; hfs_extract_dir "$IMG3GS" "$d" "$VC/3gs/$d"; done
        if [[ $VOT2G_DRY_RUN != 1 ]]; then
            vc_complete || die "the Voice Control extraction is incomplete (no cache, or no Jibbler.strings in the 3GS SpringBoard.app)"
            sha1_tag "$IPSW_IPOD3" > "$VC_MARK"
        fi
        ok "Voice Control parts in $VC"
    fi
    if [[ $WITH_VD == 1 ]]; then
        step "Firmware: VoiceDial for Voice Control on the iPhones (the iPhone 3GS's 3.1.2 dyld cache)"
        VD_CACHE="$VC/3gs312_dyld_shared_cache_armv7"; VD_MARK="$VC/.vot2g-extracted-3gs312"
        IPSW_3GS312="$(get_ipsw "iPhone 3GS 3.1.2" "$IPSW_3GS312" "$FW_3GS312_FILE" "$FW_3GS312_URL" "$FW_3GS312_SHA1" "$FW_3GS312_BYTES")" || exit 1
        if [[ $FORCE != 1 && -s $VD_MARK && "$(cat "$VD_MARK")" == "$(sha1_tag "$IPSW_3GS312")" && -s $VD_CACHE ]]; then
            ok "the 3GS 3.1.2 dyld cache is already in $VC"
        else
            KEY="$(rootfs_key "$FW_3GS312_DEVICE" "$FW_3GS312_BUILD" "$FW_3GS312_ROOTFS_KEY")"
            [[ -n $KEY ]] || die "could not get the $FW_3GS312_DEVICE $FW_3GS312_BUILD root filesystem key from $FW_KEYS_URL"
            IMG="$VC/3gs_3.1.2_root.dmg"
            decrypt_rootfs "iPhone 3GS 3.1.2" "$IPSW_3GS312" "$KEY" "$IMG"
            hfs_extract_file "$IMG" "$FW_DSC_PATH/dyld_shared_cache_armv7" "$VD_CACHE"
            run rm -f "${IMG:?}" "$IMG.source-sha1"   # only the cache is needed
            [[ $VOT2G_DRY_RUN == 1 ]] || sha1_tag "$IPSW_3GS312" > "$VD_MARK"
            ok "the 3GS 3.1.2 dyld cache is in $VD_CACHE"
        fi
    fi
fi
echo
ready="${IPSW_3GS:+ 3GS $IPSW_3GS}"
[[ -n $IPSW_2G ]] && ready+="${ready:+,} 2G $IPSW_2G"
[[ -n $IPSW_IPAD ]] && ready+="${ready:+,} iPad $IPSW_IPAD"
[[ -n $IPSW_TARGET ]] && ready+="${ready:+,} $TARGET $IPSW_TARGET"
[[ -n $IPSW_IPOD3 ]] && ready+="${ready:+,} iPod3,1 $IPSW_IPOD3"
[[ -n $IPSW_3GS312 ]] && ready+="${ready:+,} iPhone2,1 3.1.2 $IPSW_3GS312"
echo "FIRMWARE READY:$ready"
