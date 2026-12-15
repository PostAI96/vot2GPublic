#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck disable=SC2034  # the variables set in run_case are read by the restore.sh functions under test
# Offline test of the VOT2G hooks in a patched Legacy iOS Kit restore.sh. No device, no IPSW, no
# network: it takes the real ipsw_prepare_jailbreak, ipsw_custom_set and option loop out of the
# given restore.sh, runs them with stub helpers and a fake "ipsw" tool that applies the sizing rule
# of Legacy iOS Kit's real one (daibutsuCFW src/xpwn/ipsw-patch/main.c: RootFilesystemSize + every
# package tar rounded up to whole MiB, plus -S, or exactly -s), and checks the result.
#
#   scripts/vot2g/test_restore_hooks.sh [path/to/restore.sh]
# Default: this repo's restore.sh, else the Legacy iOS Kit checkout bootstrap.sh made (patched).
# VOT2G_TEST_TAR=FILE sizes the multilingual case with a real payload tar instead of the recorded one.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
RESTORE="${1:-$ROOT/restore.sh}"
[[ -n ${1:-} || -f $RESTORE ]] || RESTORE="$ROOT/Legacy-iOS-Kit/restore.sh"
[[ -f $RESTORE ]] || { echo "FAIL: no restore.sh to test (give its path, or run bootstrap.sh first)"; exit 1; }
RESTORE="$(cd "$(dirname "$RESTORE")" && pwd)/$(basename "$RESTORE")"
# The source line itself: with $0 = restore.sh in this repo it must load the hooks.
if bash -c "$(grep -F '# VOT2G-HOOK:source' "$RESTORE" | tail -1); declare -F vot2g_applies >/dev/null" "$ROOT/restore.sh"; then
  echo "PASS: restore.sh's source line loads scripts/vot2g/restore_hooks.sh"
else
  echo "FAIL: restore.sh's source line does not load the hooks"; exit 1
fi
fails=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }

python3 "$HERE/patch_restore.py" --check "$RESTORE" >/dev/null || { echo "FAIL: $RESTORE is not patched for VOT2G"; exit 1; }

W="$(mktemp -d "${TMPDIR:-/tmp}/lik-hooktest.XXXXXX")"
trap 'rm -rf "${W:?}"' EXIT
mkdir -p "$W/lik/resources/jailbreak" "$W/lik/build/ipsw" "$W/lik/tmp1/FirmwareBundles/iPhone1,1_3.1.3_7E18.bundle" "$W/lik/bin"
J="$W/lik/resources/jailbreak"
mk() { head -c "$2" /dev/zero > "$1"; }   # <file> <bytes>
# Sizes of Legacy iOS Kit's real resources/jailbreak tars (main, 2026-11-23) used for iPhone1,1 3.1.3.
mk "$J/fstab_old.tar" 10240; mk "$J/melder.tar" 4853760; mk "$J/nostash.tar" 10240; mk "$J/sshdeb.tar" 1628160
mk "$J/cydiasubstrate5.tar" 133120
# Newer Legacy iOS Kit also adds openssh.tar and openssl.tar (gunzipped in tmp) for iOS 3.
mk "$W/openssh.tar" 4720640; gzip -c "$W/openssh.tar" > "$J/openssh.tar.gz"
mk "$W/openssl.tar" 6062080; gzip -c "$W/openssl.tar" > "$J/openssl.tar.gz"
mk "$W/freeze.tar" 22650880; gzip -c "$W/freeze.tar" > "$J/freeze.tar.gz"
mk "$W/lik/build/ipsw/vot2g.tar" 50391040        # the measured multilingual payload tar (48.06 MiB, counted 49)
# VOT2G_TEST_TAR=<a real payload tar, e.g. build/ipsw/vot2g.tar>: size the cases with that tar instead.
if [[ -n ${VOT2G_TEST_TAR:-} ]]; then
  [[ -f $VOT2G_TEST_TAR ]] || { echo "FAIL: VOT2G_TEST_TAR $VOT2G_TEST_TAR not found"; exit 1; }
  cp -f "$VOT2G_TEST_TAR" "$W/lik/build/ipsw/vot2g.tar"
  echo "INFO: sizing with $VOT2G_TEST_TAR ($(wc -c < "$VOT2G_TEST_TAR" | tr -d ' ') bytes)"
fi
echo '<key>RootFilesystemSize</key><integer>420</integer>' > "$W/lik/tmp1/FirmwareBundles/iPhone1,1_3.1.3_7E18.bundle/Info.plist"

# Fake ipsw: prints the system partition size the real tool would write to SystemPartitionSize.
cat > "$W/lik/bin/ipsw" <<'FAKE'
#!/usr/bin/env bash
base=420; add=0; abs=0; i=3; args=("$@")
while (( i <= $# )); do
  a="${args[$((i-1))]}"
  case "$a" in
    -S) add="${args[$i]}"; i=$((i+2)); continue ;;
    -s) abs="${args[$i]}"; i=$((i+2)); continue ;;
    -ramdiskgrow) i=$((i+2)); continue ;;
    -*) i=$((i+1)); continue ;;
  esac
  break
done
min=$base
for ((; i <= $#; i++)); do
  f="${args[$((i-1))]}"; [[ -f "$f" ]] || { echo "FAKE-IPSW: missing tar $f"; exit 1; }
  n=$(wc -c < "$f"); min=$(( min + (n + 1048575) / 1048576 )); echo "FAKE-IPSW: tar $f"
done
size=$(( abs > 0 ? abs : min + add ))
echo "FAKE-IPSW: minimum $min MiB, SystemPartitionSize $size MiB"
(( min > size )) && echo "FAKE-IPSW: image larger than the partition"
echo "root filesystem" > "$2"
# FilesystemPatches, as the real tool applies them: every Patch entry of the bundle's Info.plist.
# The "IPSW" records the SHA-1 of each patch file it applied. FAKE_PATCH_FAIL=1 says "patch failed"
# and still makes the IPSW, with Apple's lockdownd in it: what the check after the build must catch
# when the patch did not take (the real tool stops without an IPSW then, but a tar merged after the
# patch can put Apple's lockdownd back, which the real tools showed it catches).
plists=(FirmwareBundles/*/Info.plist)
[[ ${#plists[@]} == 1 && -f ${plists[0]} ]] || { echo "FAKE-IPSW: expected one bundle Info.plist"; exit 1; }
b="$(dirname "${plists[0]}")"
for name in $(grep -oE '<key>Patch</key><string>[^<]*</string>' "${plists[0]}" | sed 's|.*<string>\(.*\)</string>|\1|'); do
  [[ -f $b/$name ]] || { echo "FAKE-IPSW: missing patch $b/$name"; exit 1; }
  sum="$(shasum -a 1 "$b/$name" | awk '{print $1}')"
  echo "FAKE-IPSW: patching usr/libexec/lockdownd with $name ($sum)"
  if [[ ${FAKE_PATCH_FAIL:-0} == 1 ]]; then echo "FAKE-IPSW: patch failed"; else echo "applied $sum" >> "$2"; fi
done
exit 0
FAKE
chmod 755 "$W/lik/bin/ipsw"

# ---- the 4.2.1 lockdownd patch: the committed patches, and fakes of Legacy iOS Kit's dmg and hfsplus
LD="$ROOT/scripts/vot2g/lockdownd"
VOT_PSHA="$(awk '$2 == "vot2g_lockdownd.patch" {print $1}' "$LD/SHA1SUMS")"
COMB_PSHA="$(awk '$2 == "vot2g_hact_lockdownd.patch" {print $1}' "$LD/SHA1SUMS")"
# The "lockdownd" the fake hfsplus takes out of the fake IPSW, by the patch the fake ipsw applied.
cat > "$W/lik/bin/dmg" <<'FAKE'
#!/usr/bin/env bash
[[ $1 == extract && -f $2 ]] && cp "$2" "$3"
FAKE
cat > "$W/lik/bin/hfsplus" <<FAKE
#!/usr/bin/env bash
[[ \$2 == extract && \$3 == usr/libexec/lockdownd ]] || exit 1
if grep -q "applied $COMB_PSHA" "\$1"; then echo "lockdownd vot2g+hacktivation" > "\$4"
elif grep -q "applied $VOT_PSHA" "\$1"; then echo "lockdownd vot2g" > "\$4"
elif grep -q "applied" "\$1"; then echo "lockdownd other" > "\$4"
else echo "lockdownd stock" > "\$4"; fi
FAKE
chmod 755 "$W/lik/bin/dmg" "$W/lik/bin/hfsplus"
sha_of() { shasum -a 1 "$@" | awk '{print $1}'; }
FAKE_SHA_VOT="$(echo "lockdownd vot2g" | sha_of)"; FAKE_SHA_HACT="$(echo "lockdownd vot2g+hacktivation" | sha_of)"
# Legacy iOS Kit's own hacktivation patch for this lockdownd: the real one when the restore.sh under
# test is in a Legacy iOS Kit checkout, else a stand-in (and the hooks are told its SHA-1).
LIK_HACT="$(dirname "$RESTORE")/resources/firmware/FirmwareBundles/Down_iPhone1,2_4.2.1_8C148.bundle/lockdownd.patch"
if [[ -s $LIK_HACT ]]; then
  FIX_LIK_SHA=""; echo "INFO: Legacy iOS Kit's own hacktivation patch: $LIK_HACT"
else
  LIK_HACT="$W/lik_hact_lockdownd.patch"; echo "stand-in for Legacy iOS Kit's hacktivation patch" > "$LIK_HACT"
  FIX_LIK_SHA="$(sha_of "$LIK_HACT")"; echo "INFO: no Legacy iOS Kit resources next to $RESTORE; a stand-in hacktivation patch"
fi
echo "some other hacktivation patch" > "$W/other_hact.patch"
# The FilesystemPatches lines of restore.sh's own ipsw_prepare_bundle (hacktivation entry, or empty).
sed -n '/^ipsw_prepare_bundle() {/,/^}/p' "$RESTORE" \
  | sed -n '/^    if \[\[ \$ipsw_hacktivate == 1 && \$hacktivate_dap != 1 \]\]; then$/,/^    fi$/p' > "$W/fsp_block.sh"
grep -qF '<key>FilesystemPatches</key><dict/>' "$W/fsp_block.sh" && grep -qF '<string>lockdownd.patch</string>' "$W/fsp_block.sh" \
  && pass "restore.sh's ipsw_prepare_bundle writes an empty FilesystemPatches, or the Hacktivation entry for lockdownd.patch" \
  || fail "restore.sh's ipsw_prepare_bundle: its FilesystemPatches lines are not what the lockdownd step expects"

# The functions under test, taken verbatim from restore.sh, plus the hooks file it sources.
{
  sed -n '/^ipsw_prepare_jailbreak() {/,/^}/p' "$RESTORE"
  sed -n '/^ipsw_custom_set() {/,/^}/p' "$RESTORE"
} > "$W/functions.sh"
ARG_LINE="$(grep -F '# VOT2G-HOOK:arg' "$RESTORE")"

run_case() { # <name> <env assignments...>; prints the transcript
  local name="$1"; shift
  rm -f "$W"/lik/*_Custom*.ipsw   # each case builds its own (else "Found existing Custom IPSW")
  ( cd "$W/lik/tmp1" || exit 1
    set +u   # restore.sh is not written for set -u
    # shellcheck disable=SC2163
    (( $# > 0 )) && export "$@"
    log() { echo "LOG: $*"; }; warn() { echo "WARN: $*"; }; print() { echo "$*"; }
    error() { echo "ERROR: $*"; exit 7; }
    select_yesno() { echo "ASK: $1"; [[ ${ANS:-} == y ]] && return 1 || return 0; }   # restore.sh's: 1 is yes
    ipsw_prepare_bundle() { # Info.plist as restore.sh writes it, with its own FilesystemPatches lines
      local NewPlist
      rm -rf FirmwareBundles temp.ipsw vot2g_lockdownd_check
      if [[ $device_target_vers == 4.2.1 ]]; then
        FirmwareBundle="FirmwareBundles/Down_${device_type}_4.2.1_8C148.bundle"
      else
        FirmwareBundle="FirmwareBundles/iPhone1,1_3.1.3_7E18.bundle"
      fi
      mkdir -p "$FirmwareBundle"; NewPlist="$FirmwareBundle/Info.plist"
      { echo '<plist><dict>'; echo '<key>RootFilesystem</key><string>038-0015-002.dmg</string>'
        echo '<key>RootFilesystemSize</key><integer>420</integer>'; } > "$NewPlist"
      # restore.sh copies Legacy iOS Kit's Down_ bundle in, which has lockdownd.patch for the iPhone 3G.
      [[ $device_type == iPhone1,2 && $device_target_vers == 4.2.1 ]] && cp "$LIK_HACT" "$FirmwareBundle/lockdownd.patch"
      # shellcheck disable=SC1091
      source "$W/fsp_block.sh"
      [[ ${DUPFSP:-0} == 1 ]] && echo '<key>FilesystemPatches</key><dict/>' >> "$NewPlist"
      return 0
    }
    file_extract_from_archive() { cp "$1" "${3:-.}/$2"; }
    ipsw_prepare_logos_convert() { :; }; ipsw_prepare_logos_add() { :; }; ipsw_bbreplace() { :; }
    hacktivate_prepare() { hacktivate_patch="${HACTPATCH:-$LIK_HACT}"; }; ipsw_prepare_systemversion() { :; }
    ipsw_hacktivate="${IH:-}"; hacktivate_dap="${DAP:-}"
    vot2g_lockdownd_sha1_vot="$FAKE_SHA_VOT"; vot2g_lockdownd_sha1_hact="$FAKE_SHA_HACT"
    [[ -n $FIX_LIK_SHA ]] && vot2g_lik_hact_patch_sha1="$FIX_LIK_SHA"
    dir="../bin"; jelbrek="../resources/jailbreak"; system_partition_add=500
    sha1sum="$(command -v sha1sum || echo 'shasum -a 1')"
    device_type="${DT:-iPhone1,1}"; device_target_vers="${DV:-3.1.3}"; device_target_build="${DB:-7E18}"; target_vers_maj="${DV:-3}"; target_vers_maj="${target_vers_maj%%.*}"
    device_proc=1; ipsw_openssh=1; ipsw_jailbreak="${JB:-1}"; device_use_bb=0; ipsw_path="${IP:-../iPhone1,1_3.1.3_7E18_Restore}"
    mode="${MODE:-downgrade}"
    # shellcheck disable=SC1090
    source "$ROOT/scripts/vot2g/restore_hooks.sh"
    for i in ${VOTARG:-}; do eval "case \$i in ${ARG_LINE%%# VOT2G-HOOK:arg*} esac"; done
    # shellcheck disable=SC1090
    source "$W/functions.sh"
    declare -F vot2g_hook_preferences >/dev/null && vot2g_hook_preferences
    declare -F vot2g_hook_stash_note >/dev/null && vot2g_hook_stash_note
    ipsw_custom_set; echo "NAME: $ipsw_custom"
    ipsw_prepare_jailbreak; echo "RC: $?"
  ) < /dev/null 2>&1 | sed "s|^|  [$name] |"
}

sizes() { # <transcript> -> "minimum partition"
  sed -n 's/.*FAKE-IPSW: minimum \([0-9]*\) MiB, SystemPartitionSize \([0-9]*\) MiB.*/\1 \2/p' <<< "$1"
}
out="$(run_case stock)"; echo "$out"
read -r smin spart <<< "$(sizes "$out")"
[[ -n ${smin:-} && ${spart:-} == $(( smin + 500 )) ]] && pass "no --vot2g: Legacy iOS Kit's own sizing untouched ($smin MiB of root and tars + 500 = $spart MiB)" || fail "stock sizing changed"
grep -qi 'vot2g' <<< "$out" && fail "stock run mentions vot2g" || pass "no --vot2g: no VOT2G tar or name"

out="$(run_case multilingual VOTARG=--vot2g)"; echo "$out"
read -r vmin vpart <<< "$(sizes "$out")"
grep -q 'temp.ipsw  -S 500 ' <<< "$out" && pass "--vot2g: Legacy iOS Kit's own -S 500 expansion is kept" || fail "--vot2g changed the -S expansion"
tmib=$(( ($(wc -c < "$W/lik/build/ipsw/vot2g.tar") + 1048575) / 1048576 ))
[[ -n ${vmin:-} && $vmin == $(( smin + tmib )) && $vpart == $(( vmin + 500 )) ]] \
  && pass "--vot2g: the tar is counted like any jailbreak tar ($smin + $tmib = $vmin MiB, + 500 = $vpart MiB)" || fail "--vot2g sizing (got ${vmin:-?} / ${vpart:-?})"
grep -q 'tar vot2g.tar' <<< "$out" && pass "--vot2g: payload tar passed to ipsw" || fail "--vot2g tar not passed"
grep -q 'NAME: .*-VOT2G-[0-9a-f]\{8\}' <<< "$out" && pass "--vot2g: custom IPSW name carries the tar hash" || fail "--vot2g custom name"
grep -q 'ERROR' <<< "$out" && fail "the multilingual tar was refused" || pass "the multilingual tar fits the first grow (${vmin} <= 512 MiB)"

out="$(run_case notjb VOTARG=--vot2g JB=0)"; echo "$out"
grep -q 'WARN: --vot2g only applies' <<< "$out" && pass "--vot2g without jailbreak: warns that it is ignored" || fail "no warning without jailbreak"
grep -q 'tar vot2g.tar' <<< "$out" && fail "the tar went in without jailbreak" || pass "--vot2g without jailbreak: no tar added"

mk "$W/lik/build/ipsw/vot2g.tar" 73400320   # a 70 MiB payload
out="$(run_case firstgrow VOTARG=--vot2g)"; echo "$out"
grep -q 'ERROR: VOT2G: the ipsw tool would have to grow the stock root filesystem to [0-9]* MiB in one step' <<< "$out" \
  && pass "a first grow above 512 MiB (the stock image's bitmap) is refused" || fail "first-grow limit not enforced"
grep -q 'FAKE-IPSW' <<< "$out" && fail "ipsw ran despite the size error" || pass "ipsw not run after the size error"

# The iPhone 3G's 3.1.3 image has the same measured limit (Legacy iOS Kit v26.12.27, 2026-12-14: 420 + 98 = 518
# MiB stopped with "rawfile.c: allocate"). Sized from the stock run, so it holds for any Legacy iOS Kit's tars.
echo "iPhone1,2 3.1.3" > "$W/lik/build/ipsw/vot2g.target"
mk "$W/lik/build/ipsw/vot2g.tar" $(( (518 - smin) * 1048576 ))
out="$(run_case iphone3g-518 VOTARG=--vot2g DT=iPhone1,2)"; echo "$out"
grep -q 'ERROR: VOT2G: the ipsw tool would have to grow the stock root filesystem to 518 MiB in one step, 6 MiB over the 512 MiB that the iPhone1,2 3.1.3 image allows' <<< "$out" \
  && pass "iPhone1,2 3.1.3: a 518 MiB first grow (the restore of 2026-12-14) is refused, 6 MiB over" || fail "iPhone1,2 3.1.3: 518 MiB not refused"
grep -q 'setup.sh restores with the English payload and adds the other languages afterwards' <<< "$out" \
  && pass "the refusal names setup.sh's two-stage restore" || fail "the refusal does not name the two-stage restore"
grep -q 'FAKE-IPSW' <<< "$out" && fail "iPhone1,2 3.1.3: ipsw ran despite the size error" || pass "iPhone1,2 3.1.3: ipsw not run after the size error"
mk "$W/lik/build/ipsw/vot2g.tar" $(( (512 - smin) * 1048576 ))
out="$(run_case iphone3g-512 VOTARG=--vot2g DT=iPhone1,2)"; echo "$out"
grep -q '= 512 MiB first grow (limit 512)' <<< "$out" && grep -q 'tar vot2g.tar' <<< "$out" && ! grep -q 'ERROR' <<< "$out" \
  && pass "iPhone1,2 3.1.3: exactly 512 MiB fits" || fail "iPhone1,2 3.1.3: 512 MiB refused"

# A two-stage restore (setup.sh): the English payload goes in, and -S grows by the languages' MiB, which
# are added after the restore, so the partition is what the whole payload would make; the first grow is not.
mk "$W/lik/build/ipsw/vot2g.tar" 13631488; mk "$W/lik/build/ipsw/vot2g-languages.tar" 41943040   # 13 and 40 MiB
out="$(run_case twostage VOTARG=--vot2g DT=iPhone1,2)"; echo "$out"
read -r tmin tpart <<< "$(sizes "$out")"
grep -q 'temp.ipsw  -S 540 ' <<< "$out" && [[ ${tmin:-} == $(( smin + 13 )) && ${tpart:-} == $(( smin + 13 + 540 )) ]] \
  && pass "two-stage: -S 540 (500 + the 40 MiB of languages); first grow $tmin MiB without them, partition $tpart MiB" || fail "two-stage sizing (got ${tmin:-?} / ${tpart:-?})"
grep -q 'two-stage restore: the payload is the English one' <<< "$out" && grep -q 'and by the 40 MiB of the other languages' <<< "$out" \
  && pass "two-stage: says so, and the stash note counts the languages" || fail "two-stage: not said"
grep -q 'FAKE-IPSW: tar .*vot2g-languages' <<< "$out" && fail "two-stage: the languages went into the IPSW" || pass "two-stage: the languages are not merged into the IPSW"
mk "$W/lik/build/ipsw/vot2g.tar" $(( (512 - smin) * 1048576 ))
out="$(run_case twostage-512 VOTARG=--vot2g DT=iPhone1,2)"; echo "$out"
! grep -q 'ERROR' <<< "$out" && grep -q 'temp.ipsw  -S 540 ' <<< "$out" \
  && pass "two-stage: the languages' MiB do not count against the 512 MiB first grow" || fail "two-stage: the languages counted against the first grow"
out="$(run_case twostage-notjb VOTARG=--vot2g DT=iPhone1,2 JB=0)"; echo "$out"
grep -q 'temp.ipsw  -S 500 ' <<< "$out" && ! grep -q 'two-stage' <<< "$out" \
  && pass "two-stage: without the payload (no jailbreak), -S stays Legacy iOS Kit's own" || fail "two-stage: -S changed without the payload"
rm -f "${W:?}/lik/build/ipsw/vot2g-languages.tar"

lim="$( ( source "$ROOT/scripts/vot2g/restore_hooks.sh"; for c in "iPhone1,1 3.1.3" "iPhone1,2 3.1.3" "iPod1,1 3.1.3" "iPod2,1 3.1.3" "iPhone1,2 4.2.1" "iPod2,1 4.2.1"; do
          printf '%s=%s;' "$c" "$(vot2g_measured_limit $c)"; done ) )"
[[ $lim == "iPhone1,1 3.1.3=512;iPhone1,2 3.1.3=512;iPod1,1 3.1.3=;iPod2,1 3.1.3=;iPhone1,2 4.2.1=;iPod2,1 4.2.1=;" ]] \
  && pass "measured limits: 512 MiB for the iPhone 2G and iPhone 3G on 3.1.3, none for the rest" || fail "measured limits: $lim"

mk "$W/lik/build/ipsw/vot2g.tar" 10485760   # a 10 MiB payload, for the target checks
echo "iPod1,1 3.1.3" > "$W/lik/build/ipsw/vot2g.target"
out="$(run_case wrongtarget VOTARG=--vot2g)"; echo "$out"
grep -q 'WARN: --vot2g only applies .* iPod1,1 3.1.3' <<< "$out" && pass "a payload built for the iPod1,1 is not put into an iPhone1,1 restore" || fail "payload for another device accepted"
grep -q 'tar vot2g.tar' <<< "$out" && fail "the other device's tar went in" || pass "wrong target: no tar added"
out="$(run_case ipod1 VOTARG=--vot2g DT=iPod1,1)"; echo "$out"
grep -q 'tar vot2g.tar' <<< "$out" && pass "iPod1,1 3.1.3 with its own payload: tar added" || fail "iPod1,1 payload not added"
grep -q 'limit not measured for this firmware' <<< "$out" && pass "iPod1,1: first-grow limit reported as not measured" || fail "iPod1,1 limit line"
echo "iPhone1,2 4.2.1" > "$W/lik/build/ipsw/vot2g.target"
out="$(run_case iphone3g421 VOTARG=--vot2g DT=iPhone1,2 DV=4.2.1)"; echo "$out"
grep -q 'tar vot2g.tar' <<< "$out" && pass "iPhone1,2 4.2.1 with its own payload: tar added" || fail "iPhone1,2 4.2.1 payload not added"
out="$(run_case iphone3g313 VOTARG=--vot2g DT=iPhone1,2 DV=3.1.3)"; echo "$out"
grep -q 'tar vot2g.tar' <<< "$out" && fail "a 4.2.1 payload went into a 3.1.3 restore" || pass "a 4.2.1 payload is not put into a 3.1.3 restore"
rm -f "$W/lik/build/ipsw/vot2g.target"

# ---- the guards (with or without --vot2g): a custom IPSW as the target; a payload waiting without --vot2g
# Where they run in the real restore.sh: the prefs hook is the line before ipsw_custom_set at the end of
# ipsw_preference_set, and main() runs ipsw_preference_set before restore_deviceprepare, ipsw_prepare
# (which builds or reuses the custom IPSW) and restore_prepare, in both the restore and the custom IPSW mode.
pf="$(sed -n '/^ipsw_preference_set() {/,/^}/p' "$RESTORE")"
[[ "$(tail -3 <<< "$pf" | head -1)" == *"# VOT2G-HOOK:prefs" && "$(tail -2 <<< "$pf" | head -1)" == "    ipsw_custom_set" ]] \
  && pass "restore.sh: the prefs hook is the last thing ipsw_preference_set does before ipsw_custom_set" || fail "restore.sh: the prefs hook is not where the guards need it"
mn="$(sed -n '/^main() {/,/^}/p' "$RESTORE")"
for m in custom-ipsw downgrade; do
  seq="$(sed -n "/\"$m\" )/,/;;/p" <<< "$mn" | grep -oE 'ipsw_preference_set|restore_deviceprepare|ipsw_prepare|restore_prepare' | tr '\n' ' ')"
  [[ $seq == "ipsw_preference_set restore_deviceprepare ipsw_prepare "* ]] \
    && pass "restore.sh main, $m: ipsw_preference_set runs before the device is prepared and any IPSW is made ($seq)" || fail "restore.sh main, $m: order is $seq"
done
grep -q '"customipsw" *) restore_customipsw;;' <<< "$mn" && ! sed -n '/^restore_customipsw() {/,/^}/p' "$RESTORE" | grep -q ipsw_preference_set \
  && pass "restore.sh: Legacy iOS Kit's own Other (Custom IPSW) restore does not reach the guards" || fail "restore.sh: the Other (Custom IPSW) mode reaches ipsw_preference_set"

C="../iPhone1,2_4.2.1_8C148_CustomHJ-VOT2G-a51c6f62"
for v in "" --vot2g; do
  out="$(run_case "customtarget${v}" VOTARG="$v" DT=iPhone1,2 DV=4.2.1 DB=8C148 IP="$C")"; echo "$out"
  grep -q "ERROR: The target IPSW you selected, iPhone1,2_4.2.1_8C148_CustomHJ-VOT2G-a51c6f62.ipsw, is a custom IPSW. The target IPSW must be Apple's own stock IPSW: iPhone1,2_4.2.1_8C148_Restore.ipsw" <<< "$out" \
    && pass "custom IPSW as the target, ${v:-without --vot2g}: stopped, naming the stock IPSW" || fail "custom IPSW as the target, ${v:-without --vot2g}: not stopped"
  grep -q 'finds the VOT2G custom IPSW .* by its name' <<< "$out" && pass "custom IPSW as the target, ${v:-without --vot2g}: says the custom one is found by name" || fail "custom target: no word on how it is found"
  grep -qE 'FAKE-IPSW|NAME:' <<< "$out" && fail "custom IPSW as the target, ${v:-without --vot2g}: went on to make an IPSW" || pass "custom IPSW as the target, ${v:-without --vot2g}: no IPSW made"
done

mk "$W/lik/build/ipsw/vot2g.tar" 10485760; echo "iPhone1,2 4.2.1" > "$W/lik/build/ipsw/vot2g.target"
LIKD="$(cd "$W/lik" && pwd)"
out="$(run_case waiting-no DT=iPhone1,2 DV=4.2.1 DB=8C148 VOT2G_TEST_TTY=1)"; echo "$out"
grep -q "WARN: VOT2G: a payload for the iPhone1,2 on iOS 4.2.1 is waiting in ../build/ipsw, but Legacy iOS Kit was started without --vot2g, so this restore will NOT include VOT2G" <<< "$out" \
  && pass "payload waiting, no --vot2g: says the restore will not include VOT2G" || fail "payload waiting: no warning"
grep -q "./setup.sh --device iPhone1,2 --os 4.2.1 --install restore" <<< "$out" && grep -q "bash scripts/vot2g/run_restore.sh --lik $LIKD --old-menu --jailbreak\$" <<< "$out" \
  && pass "payload waiting: says how to start it with VOT2G (setup.sh, run_restore.sh with this Legacy iOS Kit)" || fail "payload waiting: the commands"
grep -q 'ASK: Continue without VOT2G?' <<< "$out" && pass "payload waiting: asks whether to continue without VOT2G" || fail "payload waiting: no question"
grep -q 'ERROR: VOT2G: stopped, so that VOT2G is not left out' <<< "$out" && ! grep -qE 'FAKE-IPSW|NAME:' <<< "$out" \
  && pass "payload waiting, no answer (default no): stopped before any IPSW" || fail "payload waiting: the default did not stop it"
out="$(run_case waiting-yes DT=iPhone1,2 DV=4.2.1 DB=8C148 VOT2G_TEST_TTY=1 ANS=y)"; echo "$out"
grep -q 'WARN: VOT2G: continuing without VOT2G, as you chose' <<< "$out" && grep -q 'FAKE-IPSW' <<< "$out" && ! grep -q 'tar vot2g.tar' <<< "$out" \
  && pass "payload waiting, yes: goes on, without VOT2G, as asked" || fail "payload waiting, yes"
out="$(run_case waiting-notty DT=iPhone1,2 DV=4.2.1 DB=8C148)"; echo "$out"
grep -q 'ERROR: VOT2G: stopped, because this restore would not include VOT2G and there is no one at the keyboard' <<< "$out" && ! grep -q 'ASK:' <<< "$out" && ! grep -q 'FAKE-IPSW' <<< "$out" \
  && pass "payload waiting, no keyboard: stopped without asking" || fail "payload waiting, no keyboard"
out="$(run_case waiting-ipsw DT=iPhone1,2 DV=4.2.1 DB=8C148 MODE=custom-ipsw)"; echo "$out"
grep -q "this custom IPSW will NOT include VOT2G" <<< "$out" && grep -q "./setup.sh --device iPhone1,2 --os 4.2.1 --install ipsw" <<< "$out" \
  && grep -q -- "--no-device --device=iPhone1,2" <<< "$out" \
  && pass "payload waiting, Create Custom IPSW: says so, with the --install ipsw and --no-device commands" || fail "payload waiting, Create Custom IPSW"
out="$(run_case waiting-vot2g VOTARG=--vot2g DT=iPhone1,2 DV=4.2.1 DB=8C148)"; echo "$out"
! grep -qE 'will NOT include|ASK:' <<< "$out" && grep -q 'tar vot2g.tar' <<< "$out" \
  && pass "payload waiting, with --vot2g: no warning, the payload goes in" || fail "payload waiting, with --vot2g"
out="$(run_case waiting-otherdevice DT=iPod2,1 DV=4.2.1 DB=8C148)"; echo "$out"
! grep -qE 'will NOT include|ASK:|ERROR' <<< "$out" && pass "a payload for another device: no warning" || fail "payload for another device warned or stopped"
out="$(run_case waiting-nojb DT=iPhone1,2 DV=4.2.1 DB=8C148 JB=0)"; echo "$out"
! grep -qE 'will NOT include|ASK:|ERROR' <<< "$out" && pass "no jailbreak: no warning (a VOT2G restore is always jailbroken)" || fail "no jailbreak warned or stopped"
rm -f "$W/lik/build/ipsw/vot2g.target"
out="$(run_case waiting-notarget DT=iPhone1,2 DV=4.2.1 DB=8C148)"; echo "$out"
! grep -qE 'will NOT include|ASK:|ERROR' <<< "$out" && pass "a payload without vot2g.target: no warning" || fail "payload without vot2g.target warned or stopped"
out="$(run_case stocktarget DT=iPhone1,2 DV=4.2.1 DB=8C148 IP=../iPhone1,2_4.2.1_8C148_Restore)"; echo "$out"
! grep -q 'ERROR' <<< "$out" && pass "Apple's stock IPSW as the target: not stopped" || fail "the stock IPSW was refused"

# ---- the 4.2.1 lockdownd patch (iPhone1,2 and iPod2,1): into the bundle's FilesystemPatches, checked after the build
mk "$W/lik/build/ipsw/vot2g.tar" 10485760; mk "$J/hacktivate_dap.tar" 10240
T="$W/lik/tmp1"
plist_of() { cat "$T"/FirmwareBundles/*/Info.plist; }
nfsp() { grep -o '<key>FilesystemPatches</key>' <<< "$1" | wc -l | tr -d ' '; }
EMPTY='<key>FilesystemPatches</key><dict/>'
VOTENTRY='<key>FilesystemPatches</key><dict><key>VOT2G</key><array><dict><key>Action</key><string>Patch</string><key>File</key><string>usr/libexec/lockdownd</string><key>Patch</key><string>vot2g_lockdownd.patch</string></dict></array></dict>'
HACTENTRY='<key>Patch</key><string>lockdownd.patch</string>'
for dt in iPhone1,2 iPod2,1; do
  echo "$dt 4.2.1" > "$W/lik/build/ipsw/vot2g.target"
  out="$(run_case "lockdownd-$dt" VOTARG=--vot2g DT="$dt" DV=4.2.1 DB=8C148 IP="../${dt}_4.2.1_8C148_Restore")"; echo "$out"
  p="$(plist_of)"; b="$(echo "$T"/FirmwareBundles/*)"
  grep -qF "$VOTENTRY" <<< "$p" && ! grep -qF "$EMPTY" <<< "$p" && [[ $(nfsp "$p") == 1 ]] \
    && pass "$dt 4.2.1: restore.sh's empty FilesystemPatches became the VOT2G lockdownd entry (still one FilesystemPatches)" || fail "$dt 4.2.1: Info.plist FilesystemPatches"
  cmp -s "$b/vot2g_lockdownd.patch" "$LD/vot2g_lockdownd.patch" && pass "$dt 4.2.1: VOT2G's patch copied into the bundle" || fail "$dt 4.2.1: patch not in the bundle"
  [[ $(grep -c 'FAKE-IPSW: patching' <<< "$out") == 1 ]] && grep -qF "FAKE-IPSW: patching usr/libexec/lockdownd with vot2g_lockdownd.patch ($VOT_PSHA)" <<< "$out" \
    && pass "$dt 4.2.1: the ipsw tool patches lockdownd with VOT2G's patch, and nothing else" || fail "$dt 4.2.1: what the ipsw tool patched"
  grep -qF "LOG: VOT2G: the custom IPSW's lockdownd is the patched one (SHA-1 $FAKE_SHA_VOT)" <<< "$out" && grep -q 'RC: 0' <<< "$out" && [[ ! -e $T/vot2g_lockdownd_check ]] \
    && pass "$dt 4.2.1: the lockdownd taken out of the built IPSW is checked (and the work folder removed)" || fail "$dt 4.2.1: the check after the build"
  grep -qE "NAME: \.\./${dt}_4\.2\.1_8C148_CustomJ-VOT2G-[0-9a-f]{8}-LD1$" <<< "$out" \
    && pass "$dt 4.2.1: the custom IPSW name ends in -LD1, so a custom IPSW from before the patch is not reused" || fail "$dt 4.2.1: no -LD1 in the name"
  if [[ $dt == iPhone1,2 ]]; then
    cmp -s "$b/lockdownd.patch" "$LIK_HACT" && pass "iPhone1,2 4.2.1 without hacktivation: Legacy iOS Kit's own lockdownd.patch in the bundle is left alone (unused)" || fail "iPhone1,2: Legacy iOS Kit's lockdownd.patch changed"
  fi
done

echo "iPhone1,2 4.2.1" > "$W/lik/build/ipsw/vot2g.target"
out="$(run_case lockdownd-hacktivate VOTARG=--vot2g DT=iPhone1,2 DV=4.2.1 DB=8C148 IH=1)"; echo "$out"
p="$(plist_of)"; b="$(echo "$T"/FirmwareBundles/*)"
grep -qF '<key>Hacktivation</key>' <<< "$p" && grep -qF "$HACTENTRY" <<< "$p" && ! grep -qF '<key>VOT2G</key>' <<< "$p" && [[ $(nfsp "$p") == 1 ]] \
  && pass "hacktivation: Info.plist keeps Legacy iOS Kit's Hacktivation entry, and no second one is added" || fail "hacktivation: Info.plist"
cmp -s "$b/lockdownd.patch" "$LD/vot2g_hact_lockdownd.patch" && pass "hacktivation: lockdownd.patch is now VOT2G's combined patch" || fail "hacktivation: lockdownd.patch not replaced"
[[ $(grep -c 'FAKE-IPSW: patching' <<< "$out") == 1 ]] && grep -qF "FAKE-IPSW: patching usr/libexec/lockdownd with lockdownd.patch ($COMB_PSHA)" <<< "$out" \
  && pass "hacktivation: the ipsw tool patches lockdownd once, with the combined patch" || fail "hacktivation: what the ipsw tool patched"
grep -qF "the custom IPSW's lockdownd is the patched one (SHA-1 $FAKE_SHA_HACT)" <<< "$out" && grep -q 'RC: 0' <<< "$out" \
  && pass "hacktivation: the check after the build expects the combined lockdownd" || fail "hacktivation: the check after the build"
grep -qE 'NAME: .*_CustomHJ-VOT2G-[0-9a-f]{8}-LD1$' <<< "$out" && pass "hacktivation: the name has Legacy iOS Kit's H and -LD1" || fail "hacktivation: the name"

out="$(run_case lockdownd-hact-other VOTARG=--vot2g DT=iPhone1,2 DV=4.2.1 DB=8C148 IH=1 HACTPATCH="$W/other_hact.patch")"; echo "$out"
grep -q "ERROR: VOT2G: Legacy iOS Kit's hacktivation patch for lockdownd (.*SHA-1 $(sha_of "$W/other_hact.patch")) is not the one VOT2G's combined patch was made for" <<< "$out" \
  && ! grep -q 'FAKE-IPSW' <<< "$out" && pass "hacktivation with a hacktivation patch VOT2G does not know: stopped before the build" || fail "an unknown hacktivation patch was not refused"

out="$(run_case lockdownd-dap VOTARG=--vot2g DT=iPhone1,2 DV=4.2.1 DB=8C148 IH=1 DAP=1)"; echo "$out"
grep -qF "$VOTENTRY" <<< "$(plist_of)" && grep -qF "with vot2g_lockdownd.patch ($VOT_PSHA)" <<< "$out" && grep -q 'RC: 0' <<< "$out" \
  && pass "hacktivation by data_ark (hacktivate_dap): no lockdownd patch from Legacy iOS Kit, so VOT2G's own entry" || fail "hacktivate_dap case"

echo "iPod2,1 4.2.1" > "$W/lik/build/ipsw/vot2g.target"
out="$(run_case lockdownd-patchfailed VOTARG=--vot2g DT=iPod2,1 DV=4.2.1 DB=8C148 FAKE_PATCH_FAIL=1)"; echo "$out"
grep -q "ERROR: VOT2G: the lockdownd in the custom IPSW is not the patched one (SHA-1 $(echo "lockdownd stock" | sha_of), expected $FAKE_SHA_VOT). The custom IPSW was removed." <<< "$out" \
  && [[ ! -e $T/temp.ipsw && ! -e $T/vot2g_lockdownd_check ]] && ! grep -q 'RC:' <<< "$out" \
  && pass "an IPSW whose lockdownd is not the patched one is caught after the build: temp.ipsw removed, stopped" || fail "an unpatched lockdownd in the IPSW was not caught"
out="$(run_case lockdownd-noverify VOTARG=--vot2g DT=iPod2,1 DV=4.2.1 DB=8C148 FAKE_PATCH_FAIL=1 vot2g_lockdownd_verify=0)"; echo "$out"
grep -q 'WARN: VOT2G: not checking the lockdownd in the custom IPSW (vot2g_lockdownd_verify=0)' <<< "$out" && grep -q 'RC: 0' <<< "$out" \
  && pass "vot2g_lockdownd_verify=0 skips the check after the build, with a warning" || fail "vot2g_lockdownd_verify=0"
out="$(run_case lockdownd-twoempty VOTARG=--vot2g DT=iPod2,1 DV=4.2.1 DB=8C148 DUPFSP=1)"; echo "$out"
grep -q 'ERROR: VOT2G: expected exactly one empty FilesystemPatches dictionary in .*, found 2' <<< "$out" && ! grep -q 'FAKE-IPSW' <<< "$out" \
  && pass "two empty FilesystemPatches dictionaries: stopped before the build" || fail "two empty FilesystemPatches not refused"
mkdir -p "$W/nolockdownd"
out="$(run_case lockdownd-missing VOTARG=--vot2g DT=iPod2,1 DV=4.2.1 DB=8C148 vot2g_lockdownd_dir="$W/nolockdownd")"; echo "$out"
grep -q "ERROR: VOT2G: the lockdownd patch $W/nolockdownd/vot2g_lockdownd.patch is missing" <<< "$out" && ! grep -q 'FAKE-IPSW' <<< "$out" \
  && grep -qF "$EMPTY" <<< "$(plist_of)" && pass "missing lockdownd patch: a clear error before the build, Info.plist unchanged" || fail "missing lockdownd patch"
cp "$LD/vot2g_lockdownd.patch" "$LD/vot2g_hact_lockdownd.patch" "$W/nolockdownd/"; echo x >> "$W/nolockdownd/vot2g_lockdownd.patch"
out="$(run_case lockdownd-changed VOTARG=--vot2g DT=iPod2,1 DV=4.2.1 DB=8C148 vot2g_lockdownd_dir="$W/nolockdownd")"; echo "$out"
grep -q "ERROR: VOT2G: the lockdownd patch $W/nolockdownd/vot2g_lockdownd.patch is not the one VOT2G made" <<< "$out" && ! grep -q 'FAKE-IPSW' <<< "$out" \
  && pass "a changed lockdownd patch file: refused by its SHA-1" || fail "a changed lockdownd patch was used"

# Untouched: other devices and versions, and 4.2.1 without --vot2g.
untouched() { # <case name> <what> <env...>
  local name="$1" what="$2"; shift 2
  out="$(run_case "$name" "$@")"; echo "$out"
  p="$(plist_of)"
  grep -qF "$EMPTY" <<< "$p" && ! grep -qF '<key>VOT2G</key>' <<< "$p" && ! grep -q 'lockdownd' <<< "$(grep -v 'FAKE-IPSW: tar' <<< "$out")" \
    && ! grep -q 'NAME: .*-LD1' <<< "$out" && ! ls "$T"/FirmwareBundles/*/vot2g_lockdownd.patch > /dev/null 2>&1 && grep -q 'RC: 0' <<< "$out" \
    && pass "$what: no lockdownd patch, no -LD1, Info.plist as restore.sh wrote it" || fail "$what: touched by the lockdownd step"
}
rm -f "$W/lik/build/ipsw/vot2g.target"
untouched untouched-2g313 "iPhone1,1 3.1.3 with --vot2g" VOTARG=--vot2g
echo "iPhone1,2 3.1.3" > "$W/lik/build/ipsw/vot2g.target"
untouched untouched-3g313 "iPhone1,2 3.1.3 with --vot2g" VOTARG=--vot2g DT=iPhone1,2 DV=3.1.3
echo "iPod2,1 3.1.3" > "$W/lik/build/ipsw/vot2g.target"
untouched untouched-ipod313 "iPod2,1 3.1.3 with --vot2g" VOTARG=--vot2g DT=iPod2,1 DV=3.1.3
rm -f "$W/lik/build/ipsw/vot2g.target"
untouched untouched-novot2g "iPod2,1 4.2.1 without --vot2g" DT=iPod2,1 DV=4.2.1 DB=8C148
out="$(run_case untouched-hact-novot2g DT=iPhone1,2 DV=4.2.1 DB=8C148 IH=1)"; echo "$out"
cmp -s "$(echo "$T"/FirmwareBundles/*)/lockdownd.patch" "$LIK_HACT" && ! grep -q 'VOT2G' <<< "$out" && grep -q 'RC: 0' <<< "$out" \
  && pass "iPhone1,2 4.2.1 hacktivation without --vot2g: Legacy iOS Kit's own hacktivation patch, untouched" || fail "hacktivation without --vot2g was changed"

rm -f "${W:?}/lik/build/ipsw/vot2g.tar"
out="$(run_case notar VOTARG=--vot2g)"; echo "$out"
grep -q 'ERROR: VOT2G payload tar not found' <<< "$out" && pass "missing tar is a clear error" || fail "missing tar not reported"

echo; (( fails == 0 )) && echo "ALL VOT2G RESTORE HOOK TESTS PASSED" || echo "$fails FAILED"
exit $(( fails > 0 ))
