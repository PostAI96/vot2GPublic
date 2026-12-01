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
: > "$2"
FAKE
chmod 755 "$W/lik/bin/ipsw"

# The functions under test, taken verbatim from restore.sh, plus the hooks file it sources.
{
  sed -n '/^ipsw_prepare_jailbreak() {/,/^}/p' "$RESTORE"
  sed -n '/^ipsw_custom_set() {/,/^}/p' "$RESTORE"
} > "$W/functions.sh"
ARG_LINE="$(grep -F '# VOT2G-HOOK:arg' "$RESTORE")"

run_case() { # <name> <env assignments...>; prints the transcript
  local name="$1"; shift
  ( cd "$W/lik/tmp1" || exit 1
    set +u   # restore.sh is not written for set -u
    # shellcheck disable=SC2163
    (( $# > 0 )) && export "$@"
    log() { echo "LOG: $*"; }; warn() { echo "WARN: $*"; }; print() { echo "$*"; }
    error() { echo "ERROR: $*"; exit 7; }
    ipsw_prepare_bundle() { FirmwareBundle="FirmwareBundles/iPhone1,1_3.1.3_7E18.bundle"; }
    ipsw_prepare_logos_convert() { :; }; ipsw_prepare_logos_add() { :; }; ipsw_bbreplace() { :; }
    hacktivate_prepare() { :; }; ipsw_prepare_systemversion() { :; }
    dir="../bin"; jelbrek="../resources/jailbreak"; system_partition_add=500
    sha1sum="$(command -v sha1sum || echo 'shasum -a 1')"
    device_type="${DT:-iPhone1,1}"; device_target_vers="${DV:-3.1.3}"; device_target_build=7E18; target_vers_maj=3
    device_proc=1; ipsw_openssh=1; ipsw_jailbreak="${JB:-1}"; device_use_bb=0; ipsw_path="../iPhone1,1_3.1.3_7E18_Restore"
    # shellcheck disable=SC1090
    source "$ROOT/scripts/vot2g/restore_hooks.sh"
    for i in ${VOTARG:-}; do eval "case \$i in ${ARG_LINE%%# VOT2G-HOOK:arg*} esac"; done
    # shellcheck disable=SC1090
    source "$W/functions.sh"
    ipsw_custom_set; echo "NAME: $ipsw_custom"
    declare -F vot2g_hook_preferences >/dev/null && vot2g_hook_preferences
    ipsw_prepare_jailbreak; echo "RC: $?"
  ) 2>&1 | sed "s|^|  [$name] |"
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

rm -f "${W:?}/lik/build/ipsw/vot2g.tar"
out="$(run_case notar VOTARG=--vot2g)"; echo "$out"
grep -q 'ERROR: VOT2G payload tar not found' <<< "$out" && pass "missing tar is a clear error" || fail "missing tar not reported"

echo; (( fails == 0 )) && echo "ALL VOT2G RESTORE HOOK TESTS PASSED" || echo "$fails FAILED"
exit $(( fails > 0 ))
