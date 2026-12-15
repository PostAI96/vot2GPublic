#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline test of the two-stage restore's two build-side parts: payload.py split (the English part and
# the other languages, which together must be the payload, file for file) and scripts/vot2g/first_grow.sh
# (the first grow worked out before a restore starts). No device, no network, nothing from Apple
# needed: the split is tried on a made-up payload with the paths the real one has, and first_grow.sh on
# a stand-in Legacy iOS Kit whose restore.sh functions are this repository's own and whose jailbreak
# tars have the sizes of Legacy iOS Kit v26.12.27's.
#
#   scripts/vot2g/test_two_stage.sh
#
# With the 3GS firmware extracted (vot/3gs_3.1.3, or VOT2G_TEST_ROOTFS=<it>), it also builds the real
# payload with every language and with --english-only (with VOT2G_TEST_PAYLOAD_ARGS, for example
# "--zoom yes"), and checks that split's English part is byte for byte the --english-only tar and that
# the two parts together are the payload.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
PY="${VOT2G_PYTHON:-python3}"
W="$(mktemp -d "${TMPDIR:-/tmp}/vot2g-twostage.XXXXXX")"
trap 'rm -rf "${W:?}"' EXIT
fails=0; passes=0
pass() { echo "PASS: $*"; passes=$((passes + 1)); }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
pay() { "$PY" -B "$HERE/payload.py" "$@"; }

# ---------------------------------------------------------------- payload.py split, a made-up payload
# Paths as the real payload has them: executables, launchd jobs, plists, English and other languages in
# .lproj folders (VoiceOver's strings, Voice Control's Jibbler.strings), voices in TTSResources (common and
# en-US are English), and Voice Control's recognition data.
"$PY" -B - "$HERE/payload.py" "$W/full.tar" "$W/englishonly.tar" > /dev/null <<'PY' || { echo "FAIL: could not make the test payload"; exit 1; }
import importlib.util, sys
spec = importlib.util.spec_from_file_location("payload", sys.argv[1]); p = importlib.util.module_from_spec(spec); spec.loader.exec_module(p)
VS = p.VS_FW
files = {
    "usr/lib/libAccessibility.dylib": (0o755, b"exe1"),
    p.VOT_APP + "/vot": (0o755, b"vot"),
    p.VOT_APP + "/English.lproj/VOTLocalizedStrings.strings": (0o644, b"en strings"),
    p.VOT_APP + "/French.lproj/VOTLocalizedStrings.strings": (0o644, b"fr strings"),
    p.VOT_APP + "/en_GB.lproj/VOTLocalizedStrings.strings": (0o644, b"en_GB strings"),
    p.VOT_APP + "/Sounds/Click.aiff": (0o644, b"sound"),
    VS + "/VoiceServices": (0o755, b"vs"),
    VS + "/TTSResources/common/data.dat": (0o644, b"common"),
    VS + "/TTSResources/en-US/voice.dat": (0o644, b"en voice"),
    VS + "/TTSResources/fr-FR/voice.dat": (0o644, b"fr voice"),
    VS + "/TTSResources/fr-FR/sub/more.dat": (0o644, b"fr more"),
    VS + "/TTSResources/top.plist": (0o644, b"top"),
    VS + "/" + p.VC_REC + "en-US.bin": (0o644, b"en rec"),
    VS + "/" + p.VC_REC + "fr-FR.bin": (0o644, b"fr rec"),
    VS + "/" + p.VC_REC + "info.plist": (0o644, b"rec info"),
    p.VC_JIBBLER + "/English.lproj/Jibbler.strings": (0o644, b"en jib"),
    p.VC_JIBBLER + "/German.lproj/Jibbler.strings": (0o644, b"de jib"),
    p.FB_PLIST: (0o644, b"<plist/>"),
    p.FB_EXE: (0o755, b"fb"),
    p.M68AP: (0o644, b"m68ap"),
}
def entries(names): return [p.Entry(n, data=files[n][1], mode=files[n][0]) for n in names]
p.write_tar(sys.argv[2], entries(files), 1261180800)
p.write_tar(sys.argv[3], entries([n for n in files if p.language_of(n) is None]), 1261180800)
PY
out="$(pay split --tar "$W/full.tar" --english-out "$W/en.tar" --languages-out "$W/lang.tar" 2>&1)"; rc=$?
echo "$out" | sed 's/^/    /'
[[ $rc == 0 && -s $W/en.tar && -s $W/lang.tar ]] && pass "split: two parts written" || fail "split: rc $rc"
listf() { tar -tf "$1" | grep -v '/$' | LC_ALL=C sort; }
exp_lang="System/Library/CoreServices/SpringBoard.app/German.lproj/Jibbler.strings
System/Library/CoreServices/VoiceOverTouch.app/French.lproj/VOTLocalizedStrings.strings
System/Library/CoreServices/VoiceOverTouch.app/en_GB.lproj/VOTLocalizedStrings.strings
System/Library/PrivateFrameworks/VoiceServices.framework/RecognitionResources/Express/fr-FR.bin
System/Library/PrivateFrameworks/VoiceServices.framework/TTSResources/fr-FR/sub/more.dat
System/Library/PrivateFrameworks/VoiceServices.framework/TTSResources/fr-FR/voice.dat"
[[ "$(listf "$W/lang.tar")" == "$exp_lang" ]] && pass "split: the languages part holds the other languages' strings, voices and recognition data, and nothing else" \
    || { fail "split: the languages part is"; listf "$W/lang.tar" | sed 's/^/      /'; }
grep -q 'English.lproj\|/en-US\|/common/\|/vot$\|firstboot\|M68AP' <<< "$(listf "$W/lang.tar")" && fail "split: English or a binary in the languages part" \
    || pass "split: nothing English, no binary, job or plist in the languages part"
cmp -s "$W/en.tar" "$W/englishonly.tar" && pass "split: the English part is byte for byte the payload made from the English files alone" \
    || fail "split: the English part differs from the English-only payload"
[[ "$( (listf "$W/en.tar"; listf "$W/lang.tar") | LC_ALL=C sort)" == "$(listf "$W/full.tar")" && -z "$(comm -12 <(listf "$W/en.tar") <(listf "$W/lang.tar"))" ]] \
    && pass "split: the two parts together have every file of the payload, none twice" || fail "split: files left out or in both parts"
mkdir -p "$W/x_full" "$W/x_two"
tar -xf "$W/full.tar" -C "$W/x_full" && tar -xf "$W/en.tar" -C "$W/x_two" && tar -xf "$W/lang.tar" -C "$W/x_two"
diff -r "$W/x_full" "$W/x_two" > /dev/null && pass "split: unpacking both parts over each other gives the payload's files, byte for byte" || fail "split: unpacked parts differ from the payload"
dirs_ok="$("$PY" -B -c '
import sys, tarfile
def d(p): return {m.name for m in tarfile.open(p).getmembers() if m.isdir()}
full, en, la = (d(p) for p in sys.argv[1:4])
lf = {m.name for m in tarfile.open(sys.argv[3]).getmembers() if not m.isdir()}
parents = {"/".join(n.split("/")[:i]) for n in lf for i in range(1, n.count("/") + 1)}
print("yes" if en | la == full and la == parents else "no")' "$W/full.tar" "$W/en.tar" "$W/lang.tar")"
[[ $dirs_ok == yes ]] && pass "split: the languages part carries every parent folder of its files (hfs_untar and tar on the phone need them)" \
    || fail "split: folders"
modes="$("$PY" -B -c '
import sys, tarfile
for m in tarfile.open(sys.argv[1]).getmembers():
    if m.uid or m.gid or m.uname != "root" or m.gname != "wheel" or m.mtime != 1261180800: print("bad", m.name)' "$W/lang.tar")"
[[ -z $modes ]] && pass "split: root:wheel and the payload's time on every entry" || fail "split: owners or times: $modes"
out="$(pay split --tar "$W/en.tar" --english-out "$W/en2.tar" --languages-out "$W/lang.tar" 2>&1)"; rc=$?
[[ $rc == 0 && ! -e $W/lang.tar && ! -e $W/en2.tar ]] && grep -q 'has English only' <<< "$out" \
    && pass "split: an English-only payload is not split, and an old languages part is removed" || fail "split of an English-only payload (rc $rc): $out"
"$PY" -B -c 'import tarfile, io, sys
t = tarfile.open(sys.argv[1], "w", format=tarfile.GNU_FORMAT)
i = tarfile.TarInfo("System/link"); i.type = tarfile.SYMTYPE; i.linkname = "x"; t.addfile(i); t.close()' "$W/odd.tar"
out="$(pay split --tar "$W/odd.tar" --english-out "$W/o1.tar" --languages-out "$W/o2.tar" 2>&1)"; rc=$?
[[ $rc != 0 ]] && grep -q 'neither a file nor a folder' <<< "$out" && pass "split: a tar that is not a VOT2G payload is refused" || fail "split: odd tar accepted"

# ---------------------------------------------------------------- first_grow.sh, a stand-in Legacy iOS Kit
L="$W/lik"; J="$L/resources/jailbreak"; mkdir -p "$J/greenpois0n" "$L/saved"
mk() { head -c "$2" /dev/zero > "$1"; }   # <file> <bytes>
{ echo '#!/usr/bin/env bash'; sed -n '/^ipsw_prepare_bundle() {/,/^}/p; /^ipsw_prepare_jailbreak() {/,/^}/p' "$ROOT/restore.sh"; } > "$L/restore.sh"
grep -q 'root_size=420' "$L/restore.sh" || cp "$ROOT/restore.sh" "$L/restore.sh"
# Legacy iOS Kit v26.12.27's sizes (bytes): 1 + 22 + 5 + 1 + 1 + 2 + 5 + 6 = 43 MiB on 3.1.3
mk "$J/fstab_old.tar" 10240; mk "$J/melder.tar" 5222400; mk "$J/nostash.tar" 10240; mk "$J/cydiasubstrate5.tar" 133120
mk "$J/sshdeb.tar" 1628160; mk "$J/greenpois0n/iPod2,1_7E18.tar" 512000; mk "$J/greenpois0n/iPhone1,2_7E18.tar" 512000
mk "$W/f" 22650880; gzip -c "$W/f" > "$J/freeze.tar.gz"; mk "$W/f" 4720640; gzip -c "$W/f" > "$J/openssh.tar.gz"
mk "$W/f" 6062080; gzip -c "$W/f" > "$J/openssl.tar.gz"
mk "$W/p55.tar" 57303040; mk "$W/p13.tar" 13631488
fg() { bash "$HERE/first_grow.sh" --lik "$L" "$@" 2>&1; }
out="$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p55.tar")"; rc=$?; echo "$out" | sed 's/^/    /'
[[ $rc == 3 ]] && grep -q 'stock root filesystem 420 MiB + Legacy iOS Kit.s tars 43 MiB (fstab_old.tar 1, freeze.tar 22, melder.tar 5, nostash.tar 1, cydiasubstrate5.tar 1, sshdeb.tar 2, openssh.tar 5, openssl.tar 6) + VOT2G.s payload 55 MiB = 518 MiB' <<< "$out" \
    && grep -q '^TOO BIG: 518 MiB is 6 MiB over the 512 MiB' <<< "$out" \
    && pass "first_grow: the 2026-12-14 iPhone 3G restore, 420 + 43 + 55 = 518 MiB, is 6 MiB over (exit 3)" || fail "first_grow: the 518 MiB case (rc $rc)"
out="$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")"; rc=$?
[[ $rc == 0 ]] && grep -q '= 476 MiB' <<< "$out" && grep -q 'It fits the 512 MiB .* with 36 MiB to spare' <<< "$out" \
    && pass "first_grow: a 13 MiB English payload fits (476 MiB, exit 0)" || fail "first_grow: the 13 MiB case (rc $rc): $out"
out="$(fg --device iPhone1,1 --os 3.1.3 --tar "$W/p55.tar")"; rc=$?
[[ $rc == 3 ]] && pass "first_grow: the iPhone 2G has the same limit" || fail "first_grow: iPhone 2G (rc $rc)"
out="$(fg --device iPod1,1 --os 3.1.3 --tar "$W/p55.tar")"; rc=$?
[[ $rc == 0 ]] && grep -q '= 518 MiB' <<< "$out" && grep -q 'No first-grow limit has been measured for the iPod touch 1st generation on 3.1.3, so this is not checked' <<< "$out" \
    && pass "first_grow: the iPod touch 1G is worked out but not checked (not measured)" || fail "first_grow: iPod touch 1G (rc $rc): $out"
out="$(fg --device iPod2,1 --os 3.1.3 --tar "$W/p13.tar")"; rc=$?
[[ $rc == 0 ]] && grep -q 'stock root filesystem 450 MiB + Legacy iOS Kit.s tars 44 MiB (.*greenpois0n/iPod2,1_7E18.tar 1)' <<< "$out" \
    && pass "first_grow: the iPod touch 2G: 450 MiB and greenpois0n's tar counted" || fail "first_grow: iPod touch 2G (rc $rc): $out"
grep -q 'greenpois0n/iPhone1,2' <<< "$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")" && fail "first_grow: greenpois0n counted for the S5L8900 iPhone 3G" \
    || pass "first_grow: greenpois0n's tar is not counted for the S5L8900 devices, as Legacy iOS Kit does not pass it"
out="$(fg --device iPhone1,2 --os 4.2.1 --tar "$W/p55.tar")"; rc=$?
[[ $rc == 0 ]] && grep -q 'nothing to check' <<< "$out" && pass "first_grow: 4.2.1 has nothing measured to check (exit 0)" || fail "first_grow: 4.2.1 (rc $rc)"
out="$(vot2g_first_grow_limit=470 fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")"; rc=$?
[[ $rc == 3 ]] && grep -q '6 MiB over the 470 MiB' <<< "$out" && pass "first_grow: vot2g_first_grow_limit sets another limit" || fail "first_grow: limit override (rc $rc)"
mkdir -p "$L/saved/iPhone1,2"; mk "$L/saved/iPhone1,2/activation-123.tar" 20480; mk "$L/saved/iPhone1,2/activation-456.tar" 2097153
out="$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")"
grep -q 'a saved activation tar 3) + VOT2G.s payload 13 MiB = 479 MiB' <<< "$out" && pass "first_grow: the largest saved activation record is counted" || fail "first_grow: activation record: $out"
rm -f "${L:?}/saved/iPhone1,2/activation-123.tar" "${L:?}/saved/iPhone1,2/activation-456.tar"
cp "$L/restore.sh" "$W/restore.orig"
sed 's|JBFiles+=("$jelbrek/melder.tar")|JBFiles+=("$jelbrek/melder.tar" "$jelbrek/extra.tar")|' "$W/restore.orig" > "$L/restore.sh"
mk "$J/extra.tar" 3145728
out="$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")"
grep -q 'Note: ipsw_prepare_jailbreak names extra.tar, which this script does not know; it is counted to be safe.' <<< "$out" && grep -q 'extra.tar 3) + VOT2G' <<< "$out" \
    && pass "first_grow: a tar Legacy iOS Kit adds that this script does not know is counted, with a note" || fail "first_grow: unknown tar: $out"
sed 's|JBFiles+=("$jelbrek/nostash.tar")|:|' "$W/restore.orig" > "$L/restore.sh"
out="$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")"
grep -q 'Note: ipsw_prepare_jailbreak no longer has the line this script expects for nostash.tar; it is counted anyway.' <<< "$out" && grep -q '= 476 MiB' <<< "$out" \
    && pass "first_grow: a line gone from Legacy iOS Kit is said, and its tar still counted" || fail "first_grow: missing line: $out"
cp "$W/restore.orig" "$L/restore.sh"; rm -f "${J:?}/melder.tar"
out="$(fg --device iPhone1,2 --os 3.1.3 --tar "$W/p13.tar")"; rc=$?
[[ $rc == 1 ]] && grep -q '^CANNOT TELL: Legacy iOS Kit has no melder.tar' <<< "$out" && pass "first_grow: a missing tar means it cannot tell (exit 1)" || fail "first_grow: missing tar (rc $rc)"

# ---------------------------------------------------------------- the real payload, when the firmware is here
RFS="${VOT2G_TEST_ROOTFS:-$ROOT/vot/3gs_3.1.3}"
if [[ -d $RFS ]]; then
    # shellcheck disable=SC2206  # extra payload options, word-split on purpose
    XA=(${VOT2G_TEST_PAYLOAD_ARGS:---touch-typing no --direct-touch-typing no --secure-character no})
    if pay tar --rootfs "$RFS" --out "$W/real_full.tar" "${XA[@]}" > "$W/real.log" 2>&1 \
       && pay tar --rootfs "$RFS" --out "$W/real_en.tar" --english-only "${XA[@]}" >> "$W/real.log" 2>&1; then
        out="$(pay split --tar "$W/real_full.tar" --english-out "$W/real_s_en.tar" --languages-out "$W/real_s_lang.tar" 2>&1)"; rc=$?
        echo "$out" | sed 's/^/    /'
        [[ $rc == 0 ]] && cmp -s "$W/real_en.tar" "$W/real_s_en.tar" \
            && pass "real payload (${XA[*]}): split's English part is byte for byte payload.py tar --english-only" || fail "real payload: English part differs from --english-only"
        rm -rf "${W:?}/x_full" "${W:?}/x_two"; mkdir -p "$W/x_full" "$W/x_two"
        tar -xf "$W/real_full.tar" -C "$W/x_full" && tar -xf "$W/real_s_en.tar" -C "$W/x_two" && tar -xf "$W/real_s_lang.tar" -C "$W/x_two"
        diff -r "$W/x_full" "$W/x_two" > /dev/null && pass "real payload: both parts unpacked give the whole payload, byte for byte" || fail "real payload: unpacked parts differ"
    else
        fail "real payload: payload.py tar failed"; tail -5 "$W/real.log"
    fi
else
    echo "SKIP: no extracted 3GS firmware at $RFS, so the real payload is not split (VOT2G_TEST_ROOTFS=<it>)"
fi

echo; echo "test_two_stage: $passes passed, $fails failed"
exit $(( fails > 0 ))
