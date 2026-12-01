# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Firmware helpers shared by scripts/vot2g/firmware.sh (3.1.3) and scripts/armv6_421/firmware_421.sh
# (4.2.1). Sourced, not run. They use these settings of the script that sources them: IPSW_DIR (where
# downloads go), DMG and HFS (Legacy iOS Kit's dmg and hfsplus), FORCE (1 = redo), FW_KEYS_URL
# (firmware.conf), and lib.sh's run/info/ok/die/download/verify_file/py.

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

