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
#
# All of it is Apple's and all of it is gitignored (vot/, tmp_rootfs/). Decryption uses Legacy iOS
# Kit's own dmg tool and the published keys in firmware.conf; extraction uses its hfsplus tool, so
# the same commands work on macOS and Linux and nothing needs mounting or root.
#
#   scripts/vot2g/firmware.sh --lik <Legacy iOS Kit dir> [--ipsw-3gs FILE] [--ipsw-2g FILE]
#                             [--ipsw-dir DIR] [--no-2g] [--force] [--dry-run]
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/vot2g/firmware.conf
source "$VOT2G_LIB_DIR/firmware.conf"

LIK=""; IPSW_3GS=""; IPSW_2G=""; IPSW_DIR="$VOT2G_REPO/vot/ipsw"; WITH_2G=1; FORCE=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --lik) LIK="$2"; shift 2 ;;
        --ipsw-3gs) IPSW_3GS="$2"; shift 2 ;;
        --ipsw-2g) IPSW_2G="$2"; shift 2 ;;
        --ipsw-dir) IPSW_DIR="$2"; shift 2 ;;
        --no-2g) WITH_2G=0; shift ;;
        --force) FORCE=1; shift ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1 (see --help)" ;;
    esac
done
detect_platform
[[ -n $LIK ]] || die "--lik <Legacy iOS Kit dir> is required (its dmg and hfsplus tools do the work)"
BIN="$(lik_bin_dir "$LIK")"
DMG="$BIN/dmg"; HFS="$BIN/hfsplus"
if [[ $VOT2G_DRY_RUN != 1 ]]; then
    [[ -x $DMG && -x $HFS ]] || die "Legacy iOS Kit's dmg/hfsplus not found in $BIN (is $LIK a Legacy iOS Kit checkout?)"
    python3_ok || die "Python 3.8 or newer is needed (python3)"
fi
V="$VOT2G_REPO/vot"; INC="$V/incoming"; REF="$V/3gs_3.1.3"; DEC="$V/3gs_3.1.3_decached"; TMPR="$VOT2G_REPO/tmp_rootfs"

# get_ipsw <label> <user path or ""> <file> <url> <sha1> <bytes> -> prints the IPSW path
get_ipsw() {
    local label="$1" user="$2" file="$3" url="$4" sha1="$5" bytes="$6"
    if [[ -n $user ]]; then
        verify_file "$user" "$sha1" "$label IPSW" >&2
        echo "$user"
    else
        download "$url" "$IPSW_DIR/$file" "$sha1" "$bytes" >&2
        echo "$IPSW_DIR/$file"
    fi
}

# rootfs_key <device> <build> <key from firmware.conf or ""> -> the root filesystem key. Fetched from
# Legacy iOS Kit's keys repository (the same JSON its restore.sh reads) unless firmware.conf has it.
# VOT2G_FETCH_KEYS=1 ignores firmware.conf's keys.
rootfs_key() {
    if [[ -n $3 && ${VOT2G_FETCH_KEYS:-0} != 1 ]]; then echo "$3"; return 0; fi
    if [[ $VOT2G_DRY_RUN == 1 ]]; then info "[dry-run] would fetch the $1 $2 RootFS key from $FW_KEYS_URL" >&2; echo dry-run-key; return 0; fi
    curl -fsSL --retry 3 "$FW_KEYS_URL/$1/$2/index.html" | py -c '
import json, sys
keys = [k for k in json.load(sys.stdin)["keys"] if k.get("image") == "RootFS" and k.get("key")]
print(keys[0]["key"] if keys else "")'
}

# rootfs_from_ipsw <ipsw> <out encrypted dmg>: the root filesystem is Restore.plist's
# SystemRestoreImages/User (the largest dmg in the IPSW).
rootfs_from_ipsw() {
    if [[ $VOT2G_DRY_RUN == 1 ]]; then info "[dry-run] would unpack the root filesystem dmg of $1 to $2"; return 0; fi
    py - "$1" "$2" <<'PY'
import plistlib, shutil, sys, zipfile
ipsw, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(ipsw) as z:
    name = None
    try:
        rp = plistlib.loads(z.read("Restore.plist"))
        name = rp.get("SystemRestoreImages", {}).get("User")
    except KeyError:
        pass
    if not name:
        dmgs = [i for i in z.infolist() if i.filename.endswith(".dmg")]
        name = max(dmgs, key=lambda i: i.file_size).filename
    with z.open(name) as src, open(out + ".part", "wb") as dst:
        shutil.copyfileobj(src, dst, 1 << 20)
import os
os.replace(out + ".part", out)
print("    root filesystem %s -> %s" % (name, out))
PY
}

# decrypt_rootfs <label> <ipsw> <key> <out raw image>
decrypt_rootfs() {
    local label="$1" ipsw="$2" key="$3" out="$4" enc="$4.encrypted"
    if [[ -s $out && $FORCE != 1 && -s "$out.source-sha1" && "$(cat "$out.source-sha1")" == "$(sha1_tag "$ipsw")" ]]; then
        ok "$label root filesystem already decrypted ($out)"
        return 0
    fi
    step "Decrypting the $label root filesystem"
    run mkdir -p "$(dirname "$out")"
    rootfs_from_ipsw "$ipsw" "$enc" || die "could not unpack the root filesystem from $ipsw"
    run "$DMG" extract "$enc" "$out" -k "$key" > /dev/null || die "Legacy iOS Kit's dmg could not decrypt the $label root filesystem (wrong key in firmware.conf?)"
    run rm -f "${enc:?}"
    if [[ $VOT2G_DRY_RUN != 1 ]]; then
        listing="$("$HFS" "$out" ls /System/Library 2>/dev/null)"   # not piped: see measure_partition.sh
        "$HFS" "$out" ls / > /dev/null 2>&1 && grep -q CoreServices <<< "$listing" \
            || die "the decrypted $label image does not read as an HFS+ root filesystem"
        sha1_tag "$ipsw" > "$out.source-sha1"
        ok "$label root filesystem: $out ($(size_of "$out") bytes)"
    fi
}

# The IPSW's identity for the "already done" markers, without re-hashing 300 MB every run.
sha1_tag() { printf '%s:%s\n' "$(basename "$1")" "$(size_of "$1" 2>/dev/null || echo 0)"; }

hfs_extract_dir() { # <image> <dir in image> <dest dir>
    run mkdir -p "$3"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then run "$HFS" "$1" extractall "/$2" "$3"; return 0; fi
    "$HFS" "$1" extractall "/$2" "$3" > /dev/null 2>&1
    [[ -n "$(ls -A "$3" 2>/dev/null)" ]] || die "nothing extracted from /$2 (is it in this firmware?)"
}
hfs_extract_file() { # <image> <file in image> <dest file>
    run mkdir -p "$(dirname "$3")"
    if [[ $VOT2G_DRY_RUN == 1 ]]; then run "$HFS" "$1" extract "/$2" "$3"; return 0; fi
    "$HFS" "$1" extract "/$2" "$3" > /dev/null 2>&1
    [[ -s $3 ]] || die "could not extract /$2"
}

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

if [[ $WITH_2G == 1 ]]; then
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
echo
echo "FIRMWARE READY: 3GS $IPSW_3GS${IPSW_2G:+, 2G $IPSW_2G}"
