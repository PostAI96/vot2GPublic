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
#     reuses an older custom IPSW by mistake;
#   * when vot2g-languages.tar waits next to vot2g.tar (setup.sh's two-stage restore: the IPSW gets
#     the English payload, and setup adds the other languages over SSH once the device has started),
#     grows the system partition by that tar's MiB as well, through -S, so the partition ends up the
#     size a one-stage restore with the whole payload would give it and the languages have their
#     room. -S is added after the first grow, so this does not count against the limit below.
#
# How the ipsw tool sizes the partition (LukeZGD/daibutsuCFW, src/xpwn/ipsw-patch/main.c):
# RootFilesystemSize (420 for iPhone1,1 on 3.x, set in restore.sh's ipsw_prepare_bundle) + every
# package tar rounded up to whole MiB + the -S value, all in MiB (1024*1024); that number goes to
# the restore ramdisk's SystemPartitionSize. With the multilingual VOT2G tar (49 MiB) that is about
# 1,001 MiB with this fork's tars and 1,012 MiB with the latest upstream's. scripts/vot2g/first_grow.sh
# works out the first grow the same way before a restore starts, so setup.sh can stop before the
# device is put into recovery or DFU mode.
#
# Two guards, with or without --vot2g, at the end of ipsw_preference_set (the "prefs" hook): before
# the device is prepared, before any IPSW is built or reused, and before any restore. On 2026-12-12
# an iPhone 3G came up jailbroken without VOT2G after restore.sh was started from its menu without
# --vot2g, with the VOT2G custom IPSW given as the target IPSW: restore.sh made a new plain custom
# IPSW from it.
#   * the target IPSW must be Apple's own: a custom IPSW ("_Custom" in its name, as Legacy iOS Kit
#     names them) as the target stops the restore (Legacy iOS Kit's own "Other (Custom IPSW)" restore
#     is a separate mode that does not come here);
#   * a jailbroken restore or custom IPSW without --vot2g, while a VOT2G payload for this device and
#     version waits in build/ipsw (vot2g.tar with its vot2g.target), says it will not include VOT2G
#     and how to start it with VOT2G, then asks whether to go on without it (default no: stop). With
#     no one at the keyboard it stops.
#
# Settings (environment or before sourcing): ipsw_vot2g=1 (same as --vot2g), vot2g_tar=<path>
# (default <Legacy iOS Kit>/build/ipsw/vot2g.tar; the languages of a two-stage restore,
# vot2g-languages.tar, are looked for next to it). For tests: VOT2G_TEST_TTY=1 treats the input as a
# keyboard.

export VOT2G_HOOKS_VERSION=6
ipsw_vot2g="${ipsw_vot2g:-0}"
# The ipsw tool first grows the stock root filesystem in one step to RootFilesystemSize + tars,
# before it adds -S. The stock iPhone1,1 3.1.3 root filesystem is completely full and its
# allocation bitmap covers exactly 512 MiB (16384 bytes at 4 KiB blocks), so that first step fails
# above 512 MiB with "rawfile.c: allocate" (reproduced with Legacy iOS Kit's hfsplus grow: 512
# grows, 513 does not). That limit does not depend on -S.
# Measured (vot2g_measured_limit below): the iPhone1,1 3.1.3 image, as above, and the iPhone1,2
# 3.1.3 image: on 2026-12-14 an iPhone 3G restore to 3.1.3 with Legacy iOS Kit v26.12.27 and the
# multilingual payload with every option stopped the same way (stock root filesystem 420 MiB +
# tars 98 MiB = 518 MiB, "Growing root to minimum: 518", then "rawfile.c:233: allocate"), and that
# image's volume header shows the same full volume and 512 MiB bitmap. For the other firmwares the
# check is skipped (set vot2g_first_grow_limit to enforce one) and the ipsw tool's own error is what
# shows a payload that is too big. (The iPod touch 1G and 2G 3.1.3 images' volume headers show a
# full volume and a 512 MiB bitmap too, but no grow or restore has been tried with them.)
vot2g_first_grow_limit="${vot2g_first_grow_limit:-}"
# The first-grow limit measured for "<device> <version>" in MiB, or nothing when it was not measured.
vot2g_measured_limit() {
    case "$1 $2" in
        "iPhone1,1 3.1.3"|"iPhone1,2 3.1.3") echo 512 ;;
    esac
}
# restore.sh works inside <Legacy iOS Kit>/tmp<pid>, so a relative vot2g_tar given by the user is
# resolved now, against the directory restore.sh was started from. The default is relative to the
# tmp folder on purpose: ../build/ipsw/vot2g.tar is <Legacy iOS Kit>/build/ipsw/vot2g.tar.
if [[ -n ${vot2g_tar:-} && ${vot2g_tar} != /* ]]; then
    vot2g_tar="$PWD/$vot2g_tar"
fi

vot2g_tar_path() {
    echo "${vot2g_tar:-../build/ipsw/vot2g.tar}"
}

# The languages a two-stage restore adds after the restore (setup.sh puts them there), or nothing.
vot2g_languages_tar() {
    local f
    f="$(dirname "$(vot2g_tar_path)")/vot2g-languages.tar"
    [[ -s $f ]] && echo "$f"
    return 0
}
vot2g_mib() { echo $(( ($(wc -c < "$1" | tr -d ' ') + 1048575) / 1048576 )); }   # <file>: its size in whole MiB, rounded up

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

# The target IPSW must be Apple's own (see the guards above). ipsw_path is the selected target
# IPSW without ".ipsw" (restore.sh's menu_ipsw_browse).
vot2g_guard_target() {
    local name stock
    [[ -n ${ipsw_path:-} ]] || return 0
    name="$(basename "$ipsw_path")"
    [[ $name == *_Custom* ]] || return 0
    stock="${device_type}_${device_target_vers}_${device_target_build}_Restore.ipsw"
    error "The target IPSW you selected, $name.ipsw, is a custom IPSW. The target IPSW must be Apple's own stock IPSW: $stock for this device and version." \
          "* Select $stock as the target IPSW instead. With --vot2g on, Legacy iOS Kit finds the VOT2G custom IPSW (${device_type}_${device_target_vers}_${device_target_build}_Custom...-VOT2G-<hash>.ipsw, next to restore.sh) by its name and restores from it (\"Found existing Custom IPSW\"). Given a custom IPSW as the target, it would build a new custom IPSW from it, without VOT2G. Nothing was changed."
}

# A VOT2G payload waits for this device and version, but --vot2g is off (see the guards above).
vot2g_guard_missing_flag() {
    local tar dir lik what setup_cmd run_cmd
    [[ ${ipsw_vot2g:-0} != 1 && ${ipsw_jailbreak:-} == 1 ]] || return 0
    tar="$(vot2g_tar_path)"; dir="$(dirname "$tar")"
    [[ -s $tar && -s $dir/vot2g.target ]] || return 0
    [[ "$device_type $device_target_vers" == "$(vot2g_payload_target)" ]] || return 0
    lik="$(cd .. 2>/dev/null && pwd)"
    if [[ ${mode:-} == custom-ipsw ]]; then
        what="custom IPSW"
        setup_cmd="./setup.sh --device $device_type --os $device_target_vers --install ipsw"
        run_cmd="bash scripts/vot2g/run_restore.sh --lik $lik --old-menu --jailbreak --no-device --device=$device_type"
    else
        what="restore"
        setup_cmd="./setup.sh --device $device_type --os $device_target_vers --install restore"
        run_cmd="bash scripts/vot2g/run_restore.sh --lik $lik --old-menu --jailbreak"
    fi
    warn "VOT2G: a payload for the $device_type on iOS $device_target_vers is waiting in $dir, but Legacy iOS Kit was started without --vot2g, so this $what will NOT include VOT2G: the device would come up jailbroken, without VoiceOver."
    print "* To include VOT2G, stop here and start again with --vot2g: from your VOT2G setup folder, $setup_cmd"
    print "* or from the VOT2G build branch's folder: $run_cmd"
    print "* (./restore.sh --vot2g here does the same.) The target IPSW is Apple's stock IPSW either way."
    if [[ ! -t 0 && ${VOT2G_TEST_TTY:-0} != 1 ]]; then
        error "VOT2G: stopped, because this $what would not include VOT2G and there is no one at the keyboard to confirm that." \
              "* Start it again with --vot2g as above. Nothing was changed."
    fi
    select_yesno "Continue without VOT2G?" 0
    if [[ $? != 1 ]]; then
        error "VOT2G: stopped, so that VOT2G is not left out." "* Start it again with --vot2g as above. Nothing was changed."
    fi
    warn "VOT2G: continuing without VOT2G, as you chose."
}

# Called at the end of ipsw_preference_set, once every option is known: the two guards above, then
# says whether the payload goes in, and warns when --vot2g was given for a restore it cannot apply to.
vot2g_hook_preferences() {
    vot2g_guard_target
    vot2g_guard_missing_flag
    [[ $ipsw_vot2g == 1 ]] || return 0
    if vot2g_applies; then
        log "VOT2G: the payload $(vot2g_tar_path) will be added to the jailbreak tars."
        local lang
        lang="$(vot2g_languages_tar)"
        [[ -n $lang ]] && log "VOT2G: two-stage restore: the payload is the English one; the other languages ($lang, $(vot2g_mib "$lang") MiB) are added over SSH after the restore, and the system partition grows by their size as well."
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
    local tar n lang
    tar="$(vot2g_tar_path)"
    [[ -s "$tar" ]] || return 0
    n="$(vot2g_mib "$tar")"
    print "* VOT2G: the system partition also grows by the VOT2G payload's $n MiB, as for every jailbreak tar."
    lang="$(vot2g_languages_tar)"
    [[ -n $lang ]] && print "* VOT2G: and by the $(vot2g_mib "$lang") MiB of the other languages, which setup adds after the restore."
    return 0
}

# Called from ipsw_prepare_jailbreak in place of 'ExtraArgs+=" -S $system_partition_add"'.
# JBFiles and ExtraArgs are that function's locals (bash functions share their caller's scope).
vot2g_hook_prepare() {
    local tar lang add="$system_partition_add"
    if vot2g_applies; then
        lang="$(vot2g_languages_tar)"
        if [[ -n $lang ]]; then
            add=$(( system_partition_add + $(vot2g_mib "$lang") ))
            log "VOT2G: -S $add: Legacy iOS Kit's $system_partition_add MB plus the $(vot2g_mib "$lang") MiB of the languages added after the restore ($lang)"
        fi
    fi
    ExtraArgs+=" -S $add"
    vot2g_applies || return 0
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
    [[ -n $limit ]] || limit="$(vot2g_measured_limit "$device_type" "$device_target_vers")"
    log "VOT2G: stock root filesystem $base MiB + tars $sum MiB = $(( base + sum )) MiB first grow (limit ${limit:-not measured for this firmware}); system partition $(( base + sum + add )) MiB"
    [[ -n $limit ]] || return 0
    if (( base + sum > limit )); then
        error "VOT2G: the ipsw tool would have to grow the stock root filesystem to $(( base + sum )) MiB in one step, $(( base + sum - limit )) MiB over the $limit MiB that the $device_type $device_target_vers image allows" \
              "* The stock image is full and its allocation bitmap covers $limit MiB. setup.sh restores with the English payload and adds the other languages afterwards over SSH; by hand, build a smaller payload (fewer voices with bootstrap.sh --tts, or --english-only)."
    fi
}
