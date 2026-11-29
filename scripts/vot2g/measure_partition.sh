#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Measures, without a device or an IPSW build, how full the iPhone 2G's system partition will be
# after a --vot2g restore. It repeats what Legacy iOS Kit's ipsw tool does to the root filesystem
# (LukeZGD/daibutsuCFW src/xpwn/ipsw-patch/main.c), with Legacy iOS Kit's own hfsplus tool, which
# is built from the same grow_hfs and hfs_untar code:
#   1. take the decrypted stock 2G 3.1.3 root filesystem (vot/incoming/2g_3.1.3_root.dmg);
#   2. grow it to the minimum: RootFilesystemSize (420 MiB) + every tar rounded up to whole MiB;
#   3. grow it to the partition size: by default Legacy iOS Kit's own, the minimum plus its
#      system_partition_add (500 today, read from its restore.sh), or --size N MiB in total;
#   4. merge the jailbreak tars in Legacy iOS Kit's order, then the VOT2G tar;
#   5. read the free space from the HFS+ volume header.
# Step 2 has a hard limit: the stock image is completely full and its allocation bitmap covers
# exactly 512 MiB, so a minimum above 512 MiB fails ("rawfile.c: allocate"), in the ipsw tool too.
#
#   scripts/vot2g/measure_partition.sh --lik <Legacy iOS Kit dir> [--tar build/ipsw/vot2g.tar]
#                                      [--size MiB] [--rootfs vot/incoming/2g_3.1.3_root.dmg]
# Works on a scratch copy in build/measure/ (about 1 GB, removed afterwards).
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
LIK=""; TAR="$VOT2G_REPO/build/ipsw/vot2g.tar"; SIZE=auto; ROOTFS="$VOT2G_REPO/vot/incoming/2g_3.1.3_root.dmg"; BASE=420
while [[ $# -gt 0 ]]; do
    case "$1" in
        --lik) LIK="$2"; shift 2 ;;
        --tar) TAR="$2"; shift 2 ;;
        --size) SIZE="$2"; shift 2 ;;
        --rootfs) ROOTFS="$2"; shift 2 ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' -e '^# VOT2G-[A-Z]*-[BE][EN][GD]' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
detect_platform
[[ -n $LIK ]] || die "--lik <Legacy iOS Kit dir> is required"
HFS="$(lik_bin_dir "$LIK")/hfsplus"; J="$LIK/resources/jailbreak"
[[ -x $HFS ]] || die "no hfsplus in $(lik_bin_dir "$LIK")"
[[ -s $ROOTFS ]] || die "no decrypted 2G root filesystem at $ROOTFS (run scripts/vot2g/firmware.sh)"
[[ -s $TAR ]] || die "no VOT2G tar at $TAR"
W="$VOT2G_REPO/build/measure"; mkdir -p "$W"; trap 'rm -rf "${W:?}"' EXIT

# The tars Legacy iOS Kit's ipsw_prepare_jailbreak passes for iPhone1,1 3.1.3 (jailbreak, OpenSSH
# on, stashing off). Newer Legacy iOS Kit also passes openssh.tar and openssl.tar for iOS 3.
TARS=("$J/fstab_old.tar" "$W/freeze.tar" "$J/melder.tar" "$J/nostash.tar" "$J/cydiasubstrate5.tar" "$J/sshdeb.tar")
gzip -dc "$J/freeze.tar.gz" > "$W/freeze.tar" || die "cannot unpack $J/freeze.tar.gz"
# (Read the function first and search it after: with pipefail, "sed | grep -q" can fail when grep
# stops at the first match and sed is killed while still writing.)
jbfunc="$(sed -n '/^ipsw_prepare_jailbreak() {/,/^}/p' "$LIK/restore.sh")"
if grep -qF 'JBFiles+=("$jelbrek/sshdeb.tar" "openssh.tar" "openssl.tar")' <<< "$jbfunc"; then
    gzip -dc "$J/openssh.tar.gz" > "$W/openssh.tar"; gzip -dc "$J/openssl.tar.gz" > "$W/openssl.tar"
    TARS+=("$W/openssh.tar" "$W/openssl.tar")
fi
TARS+=("$TAR")
min=$BASE
for t in "${TARS[@]}"; do
    [[ -f $t ]] || die "missing $t"
    min=$(( min + ($(size_of "$t") + 1048575) / 1048576 ))
done
if [[ $SIZE == auto ]]; then
    add="$(sed -n 's/^system_partition_add=\([0-9]*\).*/\1/p' "$LIK/restore.sh" | head -1)"
    [[ -n $add ]] || die "could not read system_partition_add from $LIK/restore.sh (give --size)"
    SIZE=$(( min + add ))
    how="Legacy iOS Kit's normal size: minimum + system_partition_add $add"
else
    how="--size"
fi
step "Measuring a $SIZE MiB system partition ($how): stock root $BASE MiB + ${#TARS[@]} tars = first grow $min MiB"
img="$W/root.img"
cp "$ROOTFS" "$img"
py -c 'import sys; f=open(sys.argv[1], "r+b"); f.truncate(int(sys.argv[2]) * 1048576)' "$img" "$(( SIZE > min ? SIZE : min ))"
"$HFS" "$img" grow $(( min * 1048576 )) > "$W/grow1.log" 2>&1 && grep -q '^grew volume' "$W/grow1.log" \
    || die "growing the stock root filesystem to the $min MiB minimum failed ($(tail -1 "$W/grow1.log")): the ipsw tool would fail the same way. The stock image's allocation bitmap covers 512 MiB; build a smaller payload."
if (( SIZE > min )); then
    "$HFS" "$img" grow $(( SIZE * 1048576 )) > "$W/grow2.log" 2>&1 && grep -q '^grew volume' "$W/grow2.log" || die "growing to $SIZE MiB failed"
fi
for t in "${TARS[@]}"; do
    "$HFS" "$img" untar "$t" > "$W/untar.log" 2>&1 || die "merging $(basename "$t") failed: $(tail -1 "$W/untar.log")"
    info "merged $(basename "$t")"
done
py - "$img" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read(1536)[1024:]
bs, tot, free = struct.unpack(">III", d[40:52])
print("RESULT: system partition %.0f MiB, used %.1f MiB, free %.1f MiB (%.0f%%)"
      % (tot * bs / 1048576, (tot - free) * bs / 1048576, free * bs / 1048576, 100.0 * free / tot))
PY
