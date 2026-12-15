#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Before a restore starts: would the custom IPSW's first grow of the root filesystem fit? It works
# out, without a device and without building anything, what restore_hooks.sh's own check works out
# only once Legacy iOS Kit is about to build the IPSW, when the device is already in recovery or DFU
# mode: RootFilesystemSize + every tar Legacy iOS Kit's ipsw tool merges, each rounded up to whole
# MiB, against the limit measured for this device and version (vot2g_measured_limit in
# restore_hooks.sh). setup.sh runs it before it starts a restore or builds a custom IPSW.
#
#   scripts/vot2g/first_grow.sh --lik <Legacy iOS Kit dir> --device MODEL --os 3.1.3|4.2.1 --tar <payload tar>
#
# --tar is the payload that goes into the custom IPSW (for setup.sh's two-stage restore, the English
# one). Exit status: 0 when it fits, or when no limit has been measured for this device and version
# (it says so); 3 when it does not fit (the line starting "TOO BIG:" says by how many MiB); 1 when it
# cannot tell (a missing file or folder), with the reason.
#
# RootFilesystemSize: on iOS 3, what Legacy iOS Kit's ipsw_prepare_bundle writes: 420 for the S5L8900
# devices (iPhone 2G, iPhone 3G, iPod touch 1G) and 450 for the iPod touch 2G (checked against its
# restore.sh). On iOS 4 Legacy iOS Kit reads it from the IPSW's restore ramdisk, which only the
# restore decrypts, and no 4.2.1 limit has been measured, so nothing is worked out there.
#
# Legacy iOS Kit's tars, for a jailbroken restore with OpenSSH (ipsw_openssh=1, its default), as
# setup.sh's restores are: what its restore.sh's ipsw_prepare_jailbreak passes on iOS 3 (Legacy iOS
# Kit v26.12.27: fstab_old.tar, freeze.tar, melder.tar, nostash.tar, cydiasubstrate5.tar, sshdeb.tar,
# openssh.tar and openssl.tar, 43 MiB in all, the 3.1.3 restore of 2026-12-14). Some depend on answers
# given later in its menus, so the count errs on the safe side: nostash.tar is counted (Cydia stashing
# off, the default), the greenpois0n tar for the iPod touch 2G whenever Legacy iOS Kit has one (not
# with its 24o option), and the largest activation record or baseband tar saved in its saved/<device>/
# folder. The function
# is read too: when a line this script relies on is gone, or it names a tar this script does not know,
# that is said, and a known tar is still counted, an unknown one when Legacy iOS Kit has it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIK=""; DEVICE=""; OS=""; TAR=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --lik) LIK="${2:-}"; shift 2 ;;
        --device) DEVICE="${2:-}"; shift 2 ;;
        --os) OS="${2:-}"; shift 2 ;;
        --tar) TAR="${2:-}"; shift 2 ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) echo "first_grow.sh: unknown option $1" >&2; exit 1 ;;
    esac
done
cannot() { echo "CANNOT TELL: $*"; exit 1; }
[[ -n $LIK && -n $DEVICE && -n $OS && -n $TAR ]] || cannot "first_grow.sh needs --lik, --device, --os and --tar"
# shellcheck source=scripts/vot2g/restore_hooks.sh
source "$HERE/restore_hooks.sh"
case "$DEVICE" in
    iPhone1,1) NAME="iPhone 2G" ;; iPhone1,2) NAME="iPhone 3G" ;;
    iPod1,1) NAME="iPod touch 1st generation" ;; iPod2,1) NAME="iPod touch 2nd generation" ;;
    *) cannot "the device $DEVICE is not one VOT2G builds for" ;;
esac
case "$OS" in 3.1.3) BUILD=7E18 ;; 4.2.1) BUILD=8C148 ;; *) cannot "the version $OS is not one VOT2G builds for" ;; esac
LIMIT="${vot2g_first_grow_limit:-}"
[[ -n $LIMIT ]] || LIMIT="$(vot2g_measured_limit "$DEVICE" "$OS")"
if [[ $OS != 3.* ]]; then
    echo "No first-grow limit has been measured for the $NAME on $OS, and Legacy iOS Kit reads that image's root filesystem size from the IPSW during the restore, so there is nothing to check before it."
    exit 0
fi
[[ -s $TAR ]] || cannot "there is no payload at $TAR"
RS="$LIK/restore.sh"; J="$LIK/resources/jailbreak"
[[ -f $RS ]] || cannot "there is no Legacy iOS Kit restore.sh in $LIK"
[[ -d $J ]] || cannot "there is no resources/jailbreak folder in $LIK"
mib() { echo $(( ($1 + 1048575) / 1048576 )); }   # <bytes>: whole MiB, rounded up

# RootFilesystemSize, as ipsw_prepare_bundle sets it for iOS 3.
bundle="$(sed -n '/^ipsw_prepare_bundle() {/,/^}/p' "$RS")"
NOTES=()
if [[ $DEVICE == iPod2,1 ]]; then
    BASE=450; grep -qF '[[ $device_type == "iPod2,1" ]] && root_size=450' <<< "$bundle" \
        || NOTES+=("Legacy iOS Kit's restore.sh no longer sets root_size=450 for the iPod touch 2G where this script expects it; 450 is assumed")
else
    BASE=420; grep -qF '[[ $device_proc == 1 ]] && root_size=420' <<< "$bundle" \
        || NOTES+=("Legacy iOS Kit's restore.sh no longer sets root_size=420 for these devices where this script expects it; 420 is assumed")
fi

# The tars ipsw_prepare_jailbreak passes for this device and version (see the top of this file).
jb="$(sed -n '/^ipsw_prepare_jailbreak() {/,/^}/p' "$RS")"
[[ -n $jb ]] || cannot "Legacy iOS Kit's restore.sh has no ipsw_prepare_jailbreak, so its tars cannot be known"
TOTAL=0; PARTS=""
count() { # <name shown> <bytes>
    local m; m="$(mib "$2")"
    TOTAL=$(( TOTAL + m )); PARTS+="${PARTS:+, }$1 $m"
}
size_tar() { # <name in resources/jailbreak>: its size, unpacking a .gz copy; nothing when Legacy iOS Kit has neither
    if [[ -f $J/$1 ]]; then wc -c < "$J/$1" | tr -d ' '
    elif [[ -f $J/$1.gz ]]; then gzip -dc "$J/$1.gz" | wc -c | tr -d ' '; fi
}
for t in fstab_old.tar freeze.tar melder.tar nostash.tar cydiasubstrate5.tar sshdeb.tar openssh.tar openssl.tar; do
    case "$t" in
        freeze.tar) line='JBFiles+=("freeze.tar")' ;;
        sshdeb.tar|openssh.tar|openssl.tar) line="$t" ;;
        *) line="JBFiles+=(\"\$jelbrek/$t\")" ;;
    esac
    grep -qF "$line" <<< "$jb" || NOTES+=("ipsw_prepare_jailbreak no longer has the line this script expects for $t; it is counted anyway")
    n="$(size_tar "$t")"
    [[ -n $n ]] || cannot "Legacy iOS Kit has no $t (or $t.gz) in $J"
    count "$t" "$n"
done
# greenpois0n's tar: on 3.1.3 Legacy iOS Kit passes it only for devices that are not S5L8900 (of these,
# the iPod touch 2G; not with its old-bootrom 24o option). Without that line, whenever it has one.
g="greenpois0n/${DEVICE}_$BUILD.tar"
if [[ -f $J/$g ]]; then
    if grep -qF 'if [[ $device_proc != 1 && $device_type != "iPhone2,1" && $ipsw_24o != 1 ]]; then' <<< "$jb"; then
        [[ $DEVICE == iPod2,1 ]] && count "$g" "$(wc -c < "$J/$g" | tr -d ' ')"
    else
        NOTES+=("ipsw_prepare_jailbreak no longer has the line that passes $g only for devices that are not S5L8900; it is counted anyway")
        count "$g" "$(wc -c < "$J/$g" | tr -d ' ')"
    fi
fi
for kind in activation baseband; do
    big=0
    for f in "$LIK/saved/$DEVICE/$kind-"*.tar; do [[ -f $f ]] && (( $(wc -c < "$f") > big )) && big=$(wc -c < "$f"); done
    (( big > 0 )) && count "a saved $kind tar" "$big"
done
# Any other tar the function names, which this script does not know.
known=" aquila_6.tar g1lbertJB/\${device_type}_\${device_target_build}.tar aquila_4.tar greenpois0n/\${device_type}_\${device_target_build}.tar fstab_old.tar fstab_rw.tar freeze.tar melder.tar nostash.tar cydiasubstrate5.tar sshdeb.tar openssh.tar openssl.tar LukeZGD.tar bspqmishim.tar ../saved/\$device_type/baseband-\$device_ecid.tar ../saved/\$device_type/activation-\$device_ecid.tar iBoot.tar systemversion.tar hacktivate_dap.tar "
while IFS= read -r t; do
    [[ -n $t ]] || continue
    case "$known" in *" $t "*) continue ;; esac
    n="$(size_tar "$t")"
    if [[ -n $n ]]; then
        NOTES+=("ipsw_prepare_jailbreak names $t, which this script does not know; it is counted to be safe")
        count "$t" "$n"
    else
        NOTES+=("ipsw_prepare_jailbreak names $t, which this script does not know and Legacy iOS Kit's resources/jailbreak does not have; it is not counted")
    fi
done < <(grep -E 'JBFiles|ExtraArgs' <<< "$jb" | grep -oE '[A-Za-z0-9_./${}-]+\.tar\b' | sed 's|^\$jelbrek/||' | LC_ALL=C sort -u)

PAY="$(mib "$(wc -c < "$TAR" | tr -d ' ')")"
GROW=$(( BASE + TOTAL + PAY ))
for n in ${NOTES[@]+"${NOTES[@]}"}; do echo "Note: $n."; done
echo "First grow for the $NAME on $OS: stock root filesystem $BASE MiB + Legacy iOS Kit's tars $TOTAL MiB ($PARTS) + VOT2G's payload $PAY MiB = $GROW MiB."
if [[ -z $LIMIT ]]; then
    echo "No first-grow limit has been measured for the $NAME on $OS, so this is not checked; Legacy iOS Kit's ipsw tool stops by itself if it does not fit."
    exit 0
fi
if (( GROW > LIMIT )); then
    echo "TOO BIG: $GROW MiB is $(( GROW - LIMIT )) MiB over the $LIMIT MiB the $NAME's $OS image allows."
    exit 3
fi
echo "It fits the $LIMIT MiB the $NAME's $OS image allows, with $(( LIMIT - GROW )) MiB to spare."
exit 0
