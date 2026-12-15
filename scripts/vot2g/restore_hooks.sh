# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck disable=SC2154  # device_type, ipsw_jailbreak, sha1sum, FirmwareBundle, ... are restore.sh's
# VOT2G hooks for Legacy iOS Kit's restore.sh. Sourced by restore.sh near its top (the VOT2G patch,
# scripts/vot2g/patch_restore.py, adds the source line, --vot2g and seven one-line hook calls); not run directly.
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
#     reuses an older custom IPSW by mistake (on 4.2.1 also -LD1, for the lockdownd patch below);
#   * when vot2g-languages.tar waits next to vot2g.tar (setup.sh's two-stage restore: the IPSW gets
#     the English payload, and setup adds the other languages over SSH once the device has started),
#     grows the system partition by that tar's MiB as well, through -S, so the partition ends up the
#     size a one-stage restore with the whole payload would give it and the languages have their
#     room. -S is added after the first grow, so this does not count against the limit below.
#   * on 4.2.1 (iPhone1,2 and iPod2,1) patches /usr/libexec/lockdownd in the custom IPSW, through
#     the ipsw tool's FilesystemPatches as Legacy iOS Kit's hacktivation does, so that it keeps
#     SupportsAccessibility and AccessibilityLanguages (VoiceOver's Language Rotor list is built
#     from them), and after the build checks that the lockdownd in the custom IPSW is the patched one.
#
# The lockdownd patch (scripts/vot2g/lockdownd/, made and checked by lockdownd_patches.py there).
# Apple's 4.2.1 lockdownd (the same file on both devices) removes those two keys from the
# com.apple.mobile.iTunes domain for these models (_twiddle_checkpoint); one branch skips that.
# restore.sh's ipsw_prepare_bundle writes the bundle's Info.plist with an empty FilesystemPatches
# dictionary, or, with hacktivation (ipsw_hacktivate=1 and not hacktivate_dap), a "Hacktivation"
# entry that patches usr/libexec/lockdownd with lockdownd.patch, which ipsw_prepare_jailbreak then
# copies in from Legacy iOS Kit's Down_iPhone1,2_4.2.1_8C148.bundle. Just before the ipsw tool runs
# (the "check" hook), with hacktivation that lockdownd.patch is checked to be the one VOT2G knows and
# replaced by VOT2G's combined patch (VOT2G + hacktivation); without it, the empty dictionary becomes
# a "VOT2G" entry with vot2g_lockdownd.patch. The ipsw tool applies these patches before it merges
# the tars. When a patch fails it says "patch failed" and stops without an IPSW, but exits 0 (then
# restore.sh's own check finds no temp.ipsw); a patch is not checked against the file it patches,
# and a tar merged afterwards can replace the file. So right after the tool (the "verify" hook) the
# lockdownd is taken out of the new IPSW's root filesystem (unencrypted; Legacy iOS Kit's dmg and
# hfsplus) and its SHA-1 compared; a wrong one removes temp.ipsw and stops. Tried on 2026-12-12 with
# Legacy iOS Kit's own ipsw, dmg and hfsplus and Apple's 4.2.1 IPSWs: the iPod touch 2G's patched
# (c9f7097f...), the iPhone 3G's with hacktivation (6ab41fee...), and a tar carrying Apple's lockdownd
# caught (247ed5cf...).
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
# vot2g-languages.tar, are looked for next to it), vot2g_lockdownd_dir=<folder with the lockdownd
# patches> (default: lockdownd/ next to this file), vot2g_lockdownd_verify=0 skips the check of the
# built IPSW's lockdownd (it needs about 1.2 GB of free space for a moment). For tests:
# VOT2G_TEST_TTY=1 treats the input as a keyboard; the vot2g_lockdownd_sha1_* and
# vot2g_lik_hact_patch_sha1 values below can be set from the environment.

export VOT2G_HOOKS_VERSION=7
ipsw_vot2g="${ipsw_vot2g:-0}"
vot2g_hooks_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
vot2g_lockdownd_dir="${vot2g_lockdownd_dir:-$vot2g_hooks_dir/lockdownd}"
vot2g_lockdownd_verify="${vot2g_lockdownd_verify:-1}"
# SHA-1s (scripts/vot2g/lockdownd/SHA1SUMS): the two patch files, the lockdownd each one makes from
# Apple's (247ed5cf...), and Legacy iOS Kit's own hacktivation patch for this lockdownd.
vot2g_lockdownd_patch_sha1="19ac9b0b981a34c85ebec3d8696c84cffeaf7fc6"
vot2g_lockdownd_hact_patch_sha1="3d560b6afae86879c84d1705c3dc47bccf7f9782"
vot2g_lockdownd_sha1_vot="${vot2g_lockdownd_sha1_vot:-c9f7097f6a2467bca18e0a06e3b65f55331f2f47}"
vot2g_lockdownd_sha1_hact="${vot2g_lockdownd_sha1_hact:-6ab41fee6b43a01c7a75c932f13b2f9f0618b6e1}"
vot2g_lik_hact_patch_sha1="${vot2g_lik_hact_patch_sha1:-7e7a2098aea45a3aab94b9a31d09e8d2ec02c98e}"
vot2g_lockdownd_expect=""   # set by vot2g_lockdownd_prepare, checked by vot2g_hook_verify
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

# True when this restore also gets the lockdownd patch: a VOT2G restore of an iPhone 3G or iPod touch
# 2G to 4.2.1 (the lockdownd the patch was made for; see the top of this file).
vot2g_lockdownd_applies() {
    vot2g_applies || return 1
    case "$device_type $device_target_vers" in
        "iPhone1,2 4.2.1"|"iPod2,1 4.2.1") return 0 ;;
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
          "* Select $stock as the target IPSW instead. With --vot2g on, Legacy iOS Kit finds the VOT2G custom IPSW (${device_type}_${device_target_vers}_${device_target_build}_Custom...-VOT2G-<hash>.ipsw, on 4.2.1 ending in -LD1, next to restore.sh) by its name and restores from it (\"Found existing Custom IPSW\"). Given a custom IPSW as the target, it would build a new custom IPSW from it, without VOT2G. Nothing was changed."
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
    # LD1: this custom IPSW has the lockdownd patch (version 1), so one made before it is not reused.
    vot2g_lockdownd_applies && ipsw_custom+="-LD1"
    return 0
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

# Called from ipsw_prepare_jailbreak just before the ipsw tool runs, after ipsw_prepare_bundle wrote
# the bundle's Info.plist and Legacy iOS Kit copied its hacktivation patch in: the size check below,
# then the lockdownd patch on 4.2.1.
vot2g_hook_check() {
    vot2g_applies || return 0
    vot2g_check_first_grow
    vot2g_lockdownd_prepare
}

# The ipsw tool first grows the stock root filesystem to RootFilesystemSize + every tar (whole MiB),
# which must stay within the limit.
vot2g_check_first_grow() {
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

vot2g_sha1_of() { # <file>: its SHA-1, or nothing
    [[ -f $1 ]] || return 0
    $sha1sum "$1" | awk '{print $1}'
}

# A patch file in vot2g_lockdownd_dir must be there and have its recorded SHA-1.
vot2g_lockdownd_patch_file() { # <name> <sha1>
    local f="$vot2g_lockdownd_dir/$1" have
    if [[ ! -s $f ]]; then
        error "VOT2G: the lockdownd patch $f is missing." \
              "* It comes with VOT2G (scripts/vot2g/lockdownd/); run the VOT2G bootstrap or setup again, which copies it next to restore_hooks.sh. Nothing was built."
    fi
    have="$(vot2g_sha1_of "$f")"
    if [[ $have != "$2" ]]; then
        error "VOT2G: the lockdownd patch $f is not the one VOT2G made (SHA-1 $have, expected $2)." \
              "* Get it again from VOT2G (scripts/vot2g/lockdownd/). Nothing was built."
    fi
}

# Part of the "check" hook, on 4.2.1 only: puts the lockdownd patch into the bundle the ipsw tool
# reads (see the top of this file).
vot2g_lockdownd_prepare() {
    vot2g_lockdownd_applies || return 0
    local plist="$FirmwareBundle/Info.plist" src have n content
    local empty='<key>FilesystemPatches</key><dict/>'
    local entry='<key>FilesystemPatches</key><dict><key>VOT2G</key><array><dict><key>Action</key><string>Patch</string><key>File</key><string>usr/libexec/lockdownd</string><key>Patch</key><string>vot2g_lockdownd.patch</string></dict></array></dict>'
    if [[ -z ${FirmwareBundle:-} || ! -s $plist ]]; then
        error "VOT2G: no firmware bundle Info.plist ($plist) to add the lockdownd patch to." \
              "* Legacy iOS Kit's restore.sh may have changed; report it. Nothing was built."
    fi
    # Both patch files are checked first, so a missing one stops before anything is changed.
    vot2g_lockdownd_patch_file vot2g_lockdownd.patch "$vot2g_lockdownd_patch_sha1"
    vot2g_lockdownd_patch_file vot2g_hact_lockdownd.patch "$vot2g_lockdownd_hact_patch_sha1"
    if [[ ${ipsw_hacktivate:-} == 1 && ${hacktivate_dap:-} != 1 ]]; then
        # Legacy iOS Kit's hacktivation patches lockdownd itself: its lockdownd.patch becomes VOT2G's
        # combined patch (the same hacktivation change, plus VOT2G's), if it is the one VOT2G knows.
        if ! grep -qF '<key>Hacktivation</key>' "$plist" || ! grep -qF '<string>usr/libexec/lockdownd</string>' "$plist"; then
            error "VOT2G: hacktivation is on, but $plist has no Hacktivation entry for usr/libexec/lockdownd." \
                  "* Legacy iOS Kit's restore.sh may have changed; report it. Nothing was built."
        fi
        have="$(vot2g_sha1_of "$FirmwareBundle/lockdownd.patch")"
        if [[ $have != "$vot2g_lik_hact_patch_sha1" ]]; then
            error "VOT2G: Legacy iOS Kit's hacktivation patch for lockdownd ($FirmwareBundle/lockdownd.patch, SHA-1 ${have:-missing}) is not the one VOT2G's combined patch was made for (SHA-1 $vot2g_lik_hact_patch_sha1)." \
                  "* Legacy iOS Kit has changed its hacktivation, so VOT2G's lockdownd patch has to be made again for it. Restore without hacktivation, or report it. Nothing was built."
        fi
        src="$vot2g_lockdownd_dir/vot2g_hact_lockdownd.patch"
        cp -f "$src" "$FirmwareBundle/lockdownd.patch" || error "VOT2G: could not copy $src into $FirmwareBundle"
        [[ "$(vot2g_sha1_of "$FirmwareBundle/lockdownd.patch")" == "$vot2g_lockdownd_hact_patch_sha1" ]] \
            || error "VOT2G: the combined lockdownd patch did not copy correctly into $FirmwareBundle"
        vot2g_lockdownd_expect="$vot2g_lockdownd_sha1_hact"
        log "VOT2G: lockdownd: Legacy iOS Kit's hacktivation patch replaced by VOT2G's combined patch (hacktivation, and keeping SupportsAccessibility and AccessibilityLanguages)"
        return 0
    fi
    # No lockdownd patch from Legacy iOS Kit: its empty FilesystemPatches dictionary gets VOT2G's entry.
    n="$(grep -oF "$empty" "$plist" | wc -l | tr -d ' ')"
    if [[ $n != 1 ]]; then
        error "VOT2G: expected exactly one empty FilesystemPatches dictionary in $plist, found $n." \
              "* Legacy iOS Kit's restore.sh may have changed; report it. Nothing was built."
    fi
    src="$vot2g_lockdownd_dir/vot2g_lockdownd.patch"
    cp -f "$src" "$FirmwareBundle/vot2g_lockdownd.patch" || error "VOT2G: could not copy $src into $FirmwareBundle"
    content="$(cat "$plist")"
    # Prefix and suffix around the one match (bash 3.2 keeps quotes in a ${var/pattern/"string"}).
    printf '%s\n' "${content%%"$empty"*}$entry${content#*"$empty"}" > "$plist"
    if ! grep -qF "$entry" "$plist" || grep -qF "$empty" "$plist"; then
        error "VOT2G: could not add the lockdownd patch to $plist"
    fi
    vot2g_lockdownd_expect="$vot2g_lockdownd_sha1_vot"
    log "VOT2G: lockdownd: patch added to the custom IPSW (keeps SupportsAccessibility and AccessibilityLanguages, for VoiceOver's Language Rotor)"
}

# Called from ipsw_prepare_jailbreak right after the ipsw tool: on 4.2.1, the lockdownd in the new
# IPSW's root filesystem must be the patched one (the ipsw tool exits 0 even when a patch fails).
vot2g_hook_verify() {
    vot2g_lockdownd_applies || return 0
    [[ -n $vot2g_lockdownd_expect ]] || return 0
    [[ -e temp.ipsw ]] || return 0   # restore.sh's own check right after says the IPSW was not made
    if [[ $vot2g_lockdownd_verify == 0 ]]; then
        warn "VOT2G: not checking the lockdownd in the custom IPSW (vot2g_lockdownd_verify=0)"
        return 0
    fi
    local plist="$FirmwareBundle/Info.plist" rootfs have d="vot2g_lockdownd_check"
    rootfs="$(sed -n 's|.*<key>RootFilesystem</key><string>\([^<]*\)</string>.*|\1|p' "$plist" 2>/dev/null | head -1)"
    [[ -n $rootfs ]] || error "VOT2G: could not read RootFilesystem from $plist to check the lockdownd in the custom IPSW"
    log "VOT2G: checking the lockdownd in the custom IPSW ($rootfs)"
    rm -rf vot2g_lockdownd_check
    mkdir -p "$d"
    if declare -F file_extract_from_archive >/dev/null; then
        file_extract_from_archive temp.ipsw "$rootfs" "$d"
    else
        unzip -o -j -q temp.ipsw "$rootfs" -d "$d"
    fi
    [[ -s $d/$rootfs ]] && "$dir/dmg" extract "$d/$rootfs" "$d/rootfs.raw" > /dev/null 2>&1
    rm -f "${d:?}/${rootfs:?}"
    [[ -s $d/rootfs.raw ]] && "$dir/hfsplus" "$d/rootfs.raw" extract usr/libexec/lockdownd "$d/lockdownd" > /dev/null 2>&1
    have="$(vot2g_sha1_of "$d/lockdownd")"
    rm -rf vot2g_lockdownd_check
    if [[ $have == "$vot2g_lockdownd_expect" ]]; then
        log "VOT2G: the custom IPSW's lockdownd is the patched one (SHA-1 $have)"
        return 0
    fi
    rm -f temp.ipsw
    error "VOT2G: the lockdownd in the custom IPSW is not the patched one (SHA-1 ${have:-not found}, expected $vot2g_lockdownd_expect). The custom IPSW was removed." \
          "* A jailbreak tar may carry its own usr/libexec/lockdownd (tars are merged after the patch), or this IPSW's lockdownd is not Apple's 4.2.1 one. Without the patch, VoiceOver's Language Rotor list stays empty until the first-boot job fills it."
}
