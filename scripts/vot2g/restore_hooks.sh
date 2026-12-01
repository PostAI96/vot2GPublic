# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck disable=SC2154  # device_type, ipsw_jailbreak, sha1sum, FirmwareBundle, ... are restore.sh's
# VOT2G hooks for Legacy iOS Kit's restore.sh. Sourced by restore.sh near its top (the VOT2G patch,
# scripts/vot2g/patch_restore.py, adds the source line, --vot2g and six one-line hook calls); not run directly.
#
# What --vot2g does (a jailbroken restore of the device and version the payload was built for, as
# written next to it in vot2g.target by setup.sh or bootstrap.sh, "<device> <version>": iPhone1,1,
# iPhone1,2, iPod1,1 or iPod2,1 on 3.1.3, iPhone1,2 or iPod2,1 on 4.2.1. Without vot2g.target, an
# older payload, only iPhone1,1 on 3.1.3. Ignored with a warning otherwise. Only the iPhone1,1 3.1.3
# restore has been run on hardware):
#   * appends the VOT2G payload tar to the jailbreak tars that Legacy iOS Kit's ipsw tool merges
#     into the custom IPSW's root filesystem, exactly like Legacy iOS Kit's own tars;
#   * leaves the system partition to Legacy iOS Kit's normal expansion ("-S $system_partition_add",
#     500 today), so the room Legacy iOS Kit keeps for Cydia, Melder, OpenSSH and hacktivation
#     stays, and the VOT2G tar is counted on top like every other tar;
#   * checks before building that the first grow of the root filesystem fits (see below);
#   * names the custom IPSW ...-VOT2G-<first 8 hex of the tar's SHA-1>, so a rebuilt tar never
#     reuses an older custom IPSW by mistake.
#
# How the ipsw tool sizes the partition (LukeZGD/daibutsuCFW, src/xpwn/ipsw-patch/main.c):
# RootFilesystemSize (420 for iPhone1,1 on 3.x, set in restore.sh's ipsw_prepare_bundle) + every
# package tar rounded up to whole MiB + the -S value, all in MiB (1024*1024); that number goes to
# the restore ramdisk's SystemPartitionSize. With the multilingual VOT2G tar (49 MiB) that is about
# 1,001 MiB with this fork's tars and 1,012 MiB with the latest upstream's.
#
# Settings (environment or before sourcing): ipsw_vot2g=1 (same as --vot2g), vot2g_tar=<path>
# (default <Legacy iOS Kit>/build/ipsw/vot2g.tar).

export VOT2G_HOOKS_VERSION=4
ipsw_vot2g="${ipsw_vot2g:-0}"
# The ipsw tool first grows the stock root filesystem in one step to RootFilesystemSize + tars,
# before it adds -S. The stock iPhone1,1 3.1.3 root filesystem is completely full and its
# allocation bitmap covers exactly 512 MiB (16384 bytes at 4 KiB blocks), so that first step fails
# above 512 MiB with "rawfile.c: allocate" (reproduced with Legacy iOS Kit's hfsplus grow: 512
# grows, 513 does not). That limit does not depend on -S.
# It was measured for the iPhone1,1 3.1.3 image only; for the other firmwares the check is skipped
# (set vot2g_first_grow_limit to enforce one) and the ipsw tool's own error is what shows a payload
# that is too big.
vot2g_first_grow_limit="${vot2g_first_grow_limit:-}"
# restore.sh works inside <Legacy iOS Kit>/tmp<pid>, so a relative vot2g_tar given by the user is
# resolved now, against the directory restore.sh was started from. The default is relative to the
# tmp folder on purpose: ../build/ipsw/vot2g.tar is <Legacy iOS Kit>/build/ipsw/vot2g.tar.
if [[ -n ${vot2g_tar:-} && ${vot2g_tar} != /* ]]; then
    vot2g_tar="$PWD/$vot2g_tar"
fi

vot2g_tar_path() {
    echo "${vot2g_tar:-../build/ipsw/vot2g.tar}"
}

# "<device> <version>" the payload is for: vot2g.target next to the tar, else the original iPhone 2G.
vot2g_payload_target() {
    local t f
    f="$(dirname "$(vot2g_tar_path)")/vot2g.target"
    [[ -s $f ]] && t="$(head -1 "$f")"
    echo "${t:-iPhone1,1 3.1.3}"
}

# True when this restore gets the VOT2G payload.
vot2g_applies() {
    [[ $ipsw_vot2g == 1 && $ipsw_jailbreak == 1 ]] || return 1
    [[ "$device_type $device_target_vers" == "$(vot2g_payload_target)" ]] || return 1
    case "$device_type $device_target_vers" in
        "iPhone1,1 3.1.3"|"iPhone1,2 3.1.3"|"iPod1,1 3.1.3"|"iPod2,1 3.1.3"|"iPhone1,2 4.2.1"|"iPod2,1 4.2.1") return 0 ;;
    esac
    return 1
}

# Called at the end of ipsw_preference_set, once every option is known: says whether the payload
# goes in, and warns when --vot2g was given for a restore it cannot apply to.
vot2g_hook_preferences() {
    [[ $ipsw_vot2g == 1 ]] || return 0
    if vot2g_applies; then
        log "VOT2G: the payload $(vot2g_tar_path) will be added to the jailbreak tars."
    else
        warn "--vot2g only applies to a jailbroken restore (jailbreak option on) of the device and version the payload was built for, $(vot2g_payload_target). It is ignored for this restore."
    fi
}

# Called from ipsw_custom_set (which runs more than once): suffix for the custom IPSW name.
vot2g_hook_custom_name() {
    vot2g_applies || return 0
    local tar
    tar="$(vot2g_tar_path)"
    if [[ -s "$tar" ]]; then
        ipsw_custom+="-VOT2G-$($sha1sum "$tar" | awk '{print $1}' | cut -c 1-8)"
    else
        ipsw_custom+="-VOT2G"
    fi
}

# Called from ipsw_preference_set, right after Legacy iOS Kit's "expanded by ... MB" line.
vot2g_hook_stash_note() {
    vot2g_applies || return 0
    local tar n
    tar="$(vot2g_tar_path)"
    [[ -s "$tar" ]] || return 0
    n=$(( ($(wc -c < "$tar" | tr -d ' ') + 1048575) / 1048576 ))
    print "* VOT2G: the system partition also grows by the VOT2G payload's $n MiB, as for every jailbreak tar."
}

# Called from ipsw_prepare_jailbreak in place of 'ExtraArgs+=" -S $system_partition_add"'.
# JBFiles and ExtraArgs are that function's locals (bash functions share their caller's scope).
vot2g_hook_prepare() {
    ExtraArgs+=" -S $system_partition_add"
    vot2g_applies || return 0
    local tar
    tar="$(vot2g_tar_path)"
    if [[ ! -s "$tar" ]]; then
        error "VOT2G payload tar not found at $tar" \
              "* Build it first with the VOT2G bootstrap (bootstrap.sh in the VOT2G repo), or set vot2g_tar=<path to vot2g.tar>."
    fi
    # restore.sh passes ${JBFiles[@]} unquoted, so a path with spaces would split: work on a copy
    # in restore.sh's own tmp folder (the current directory), as it does with freeze.tar.
    cp "$tar" vot2g.tar || error "VOT2G: could not copy $tar into $PWD"
    log "VOT2G: adding payload $tar ($(wc -c < vot2g.tar | tr -d ' ') bytes) to the jailbreak tars"
    JBFiles+=("vot2g.tar")
}

# Called from ipsw_prepare_jailbreak just before the ipsw tool runs: the tool first grows the stock
# root filesystem to RootFilesystemSize + every tar (whole MiB), which must stay within the limit.
vot2g_hook_check() {
    vot2g_applies || return 0
    local base sum=0 f n words add=0 w prev=""
    base="$(sed -n 's|.*<key>RootFilesystemSize</key><integer>\([0-9]*\)</integer>.*|\1|p' "$FirmwareBundle/Info.plist" 2>/dev/null | head -1)"
    if [[ -z $base ]]; then
        warn "VOT2G: could not read RootFilesystemSize from $FirmwareBundle/Info.plist; skipping the size check"
        return 0
    fi
    read -r -a words <<< "$ExtraArgs"
    for w in "${words[@]}"; do [[ $prev == -S ]] && add="$w"; prev="$w"; done
    for f in "${JBFiles[@]}" "${words[@]}"; do
        [[ $f == *.tar && -f $f ]] || continue
        n=$(wc -c < "$f" | tr -d ' ')
        sum=$(( sum + (n + 1048575) / 1048576 ))
    done
    local limit="$vot2g_first_grow_limit"
    [[ -z $limit && "$device_type $device_target_vers" == "iPhone1,1 3.1.3" ]] && limit=512
    log "VOT2G: stock root filesystem $base MiB + tars $sum MiB = $(( base + sum )) MiB first grow (limit ${limit:-not measured for this firmware}); system partition $(( base + sum + add )) MiB"
    [[ -n $limit ]] || return 0
    if (( base + sum > limit )); then
        error "VOT2G: the ipsw tool would have to grow the stock root filesystem to $(( base + sum )) MiB in one step; above $limit MiB that fails on the iPhone 2G 3.1.3 image" \
              "* The stock image is full and its allocation bitmap covers $limit MiB. Build a smaller payload (fewer voices with bootstrap.sh --tts, or --english-only)."
    fi
}
