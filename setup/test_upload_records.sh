#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests setup/upload_records.py without GitHub: records seeded with a home path, a user and computer
# name, an e-mail and IP address, an ECID, a UDID and a serial number must come out with none of them;
# --dry-run writes known-good/<branch>/<device>_<os>/<payload12>.json and sends nothing; a record whose
# structured fields still name the user is left out; --compare against a fixture database says same,
# different or no data; and the upload, with a stub gh and local stand-ins for the public repository
# and the user's fork, asks first, commits only to a new branch of the fork as
# <login>@users.noreply.github.com, opens the pull request against the public repository, never
# touches that repository's own branches, and marks the record as shared so it is not offered again.
#
#   setup/test_upload_records.sh [-v]
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UP="$HERE/upload_records.py"
VERBOSE=0; [[ ${1:-} == -v ]] && VERBOSE=1
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vot2g-upload-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "${T:?}"' EXIT
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); [[ $VERBOSE == 1 ]] && echo "PASS: $*"; return 0; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $*"; }
has()   { if grep -qF -- "$2" <<< "$OUT"; then pass "$1"; else fail "$1 (no \"$2\")"; sed 's/^/    | /' <<< "$OUT" | head -40; fi; }
hasnt() { if grep -qiF -- "$2" <<< "$OUT"; then fail "$1 (\"$2\" is there)"; else pass "$1"; fi; }
check() { local d="$1"; shift; if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
export GIT_CONFIG_NOSYSTEM=1 HOME="$T/home" VOT2G_UPLOAD_TEST_IDENTITY="alice alice-mbp" NO_COLOR=1
mkdir -p "$HOME"; git config --global user.name "Test Person"; git config --global user.email test.person@example.invalid
git config --global init.defaultBranch main
up() { OUT="$(python3 -I "$UP" "$@" 2>&1)"; RC=$?; }

# ---- records as setup.sh writes them (one string per line, binaries an object) --------------------
H() { printf '%040x' "$1"; }
# The seeded home folder must look like a real macOS one, since the scrubbing is what is tested, but it is
# put together here so the literal path is not in this file (make_public_export.sh refuses any file that
# holds a home folder path, and this one is published).
AHOME="/Users"; AHOME="$AHOME/alice"
mkrec() { # <file> <commit n> <payload n> <vot n> [extra "key": "value" lines]
    local f="$1"; mkdir -p "$(dirname "$f")"
    cat > "$f" <<EOF
{
  "format": "1",
  "branch": "publish/421",
  "commit": "$(H "$2")",
  "clean": "yes",
  "device": "iPhone1,2",
  "os": "4.2.1",
  "bootstrap": "scripts/armv6_421/bootstrap_421.sh",
  "bootstrap_args": "--lik-dir $AHOME/VOT2G/Legacy-iOS-Kit --device iPhone1,2 --ipsw-dir $AHOME/VOT2G/firmware --yes",
  "firmware": "source421=1127a042c535f7cf0be950ff8946862d5fb05b36,2787bb9fbf18594279d05682e6fd16d2b9612a2a target421=d2ed58586e8ca2153f2e2ec585bba8afc5173378",
  "payload": "$AHOME/VOT2G/worktrees/publish/421/build/ipsw/vot2g.tar",
  "payload_sha1": "$(H "$3")",
  "verified_at": "2026-12-12 17:30",
  "emulator_test_at": "2026-12-12 17:30",
  "emulator_test_commit": "$(H "$2")",
  "checks": "static checks and the emulator test on alice-mbp.local",
  "static_checks": "RESULT iPhone1,2: PASS; RESULT iPod2,1: PASS; device ECID 0x1A2B3C4D5E6F7 UDID 0123456789abcdef0123456789abcdef01234567 serial C8QH6T96DPNG at 192.168.1.20",
  "emulator_test": "difftest total: {'functions': 812, 'runs': 4060, 'same': 4000, 'mismatch': 0}; RESULT difftest: PASS",
  "tools": "os=macOS 15.2 (arm64); python=Python 3.12.1 ($AHOME/VOT2G/.venv-armv6/bin/python); clang=Apple clang version 16.0.0; owner alice@example.com ECID: 1234567890123; ghidra=12.1.4 (pinned)",
${5:-}  "binaries": {
    "System/Library/CoreServices/VoiceOverTouch.app/vot": "$(H "$4")",
    "usr/lib/lib ax.dylib": "$(H 99)"
  }
}
EOF
}
W="$T/worktrees"
mkrec "$W/publish/421/build/setup-verified/a.json" 1 11 21

# ---- 1. scrub and --dry-run --------------------------------------------------------------------------
up --worktrees "$W" --dry-run --out "$T/out"
check "dry run: exits 0" test "$RC" = 0
has "dry run: says nothing was uploaded" "Nothing was uploaded (--dry-run)."
F="$T/out/known-good/421/iPhone1,2_4.2.1/$(H 11 | cut -c 1-12).json"
check "dry run: known-good/<branch without publish/>/<device>_<os>/<payload 12>.json" test -f "$F"
OUT="$(cat "$F")"
for bad in alice /Users example.com 192.168.1.20 1A2B3C4D5E6F7 1234567890123 0123456789abcdef0123456789abcdef01234567 C8QH6T96DPNG \
           Legacy-iOS-Kit /firmware vot2g.tar '"clean"' '"payload":' "Test Person" test.person; do
    hasnt "scrub: no $bad" "$bad"
done
python3 -I - "$F" "$(H 1)" "$(H 11)" "$(H 21)" <<'EOF' && pass "scrub: the fields kept, with their values" || fail "scrub: the fields kept"
import json, sys
d = json.load(open(sys.argv[1])); c, p, v = sys.argv[2:5]
assert d["format"] == "vot2g-known-good-1" and d["branch"] == "421" and d["commit"] == c, d
assert d["device"] == "iPhone1,2" and d["os"] == "4.2.1" and d["bootstrap"] == "scripts/armv6_421/bootstrap_421.sh"
assert d["bootstrap_options"] == ["--device", "iPhone1,2"], d["bootstrap_options"]
assert d["firmware_sha1"]["target421"] == ["d2ed58586e8ca2153f2e2ec585bba8afc5173378"] and len(d["firmware_sha1"]["source421"]) == 2
assert d["payload_sha1"] == p and d["binaries_sha1"]["System/Library/CoreServices/VoiceOverTouch.app/vot"] == v
assert "usr/lib/lib ax.dylib" in d["binaries_sha1"]
ch = d["checks"]
assert ch["emulator_test"] is True and ch["emulator_test_counts"] == {"functions": 812, "runs": 4060, "same": 4000, "mismatch": 0}, ch
assert ch["static"][:2] == ["RESULT iPhone1,2: PASS", "RESULT iPod2,1: PASS"], ch["static"]
assert d["verified_on"] == "2026-12-12" and d["tools"].startswith("os=macOS 15.2 (arm64); python=Python 3.12.1"), d
assert set(d) == {"format", "branch", "commit", "device", "os", "bootstrap", "bootstrap_options", "firmware_sha1", "payload_sha1",
                  "binaries_sha1", "checks", "verified_on", "emulator_test_on", "tools"}, set(d)
EOF
OUT="$(python3 -I "$UP" --worktrees "$W" --dry-run --out "$T/out2" 2>&1)"
has "dry run: prints what it would send" '"payload_sha1": "'"$(H 11)"'"'
hasnt "dry run: the printout is scrubbed too" "alice"

# a user name in a field that cannot be scrubbed (a binary's path): the record is left out
mkrec "$T/odd/b.json" 2 12 22
sed -i.bak 's|"usr/lib/lib ax.dylib"|"usr/lib/alice/lib.dylib"|' "$T/odd/b.json"
up --only "$T/odd/b.json" --dry-run --out "$T/out3"
has "audit: a record still naming the user is left out" "Leaving out b.json: the name 'alice'"
check "audit: nothing written for it" test ! -d "$T/out3/known-good"

# ---- 2. --compare against a fixture database --------------------------------------------------------
DB="$T/db/known-good/421/iPhone1,2_4.2.1"; mkdir -p "$DB"
python3 -I "$UP" --only "$W/publish/421/build/setup-verified/a.json" --dry-run --out "$T/dbsrc" > /dev/null 2>&1
cp "$T/dbsrc/known-good/421/iPhone1,2_4.2.1/"*.json "$DB/same.json"
mkrec "$T/c/b.json" 3 13 23; mkrec "$T/c/c.json" 4 14 24
python3 -I "$UP" --only "$T/c/b.json" --dry-run --out "$T/dbsrc2" > /dev/null 2>&1
python3 -I - "$T/dbsrc2/known-good/421/iPhone1,2_4.2.1/$(H 13 | cut -c 1-12).json" "$DB/other.json" "$(H 77)" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["binaries_sha1"]["System/Library/CoreServices/VoiceOverTouch.app/vot"] = sys.argv[3]
d["tools"] = "os=macOS 14.1 (x86_64)"; json.dump(d, open(sys.argv[2], "w"), indent=2)
EOF
echo 'not json' > "$DB/broken.json"
up --compare --db "$T/db" --only "$W/publish/421/build/setup-verified/a.json" "$T/c/b.json" "$T/c/c.json"
check "compare: exits 0" test "$RC" = 0
has "compare: the same hashes" "421 iPhone1,2 on iOS 4.2.1 at $(H 1 | cut -c 1-7) (a.json): the same hashes as 1 shared build."
has "compare: different hashes, which binary, and the other's tools" "(b.json): DIFFERENT from a shared build verified on 2026-12-12: 1 translated binaries differ (System/Library/CoreServices/VoiceOverTouch.app/vot); its tools: os=macOS 14.1 (x86_64)."
has "compare: no data yet" "(c.json): no data yet for this commit with these options; 2 shared builds of this branch for this device are for other commits or options."
has "compare: an unreadable file is skipped" "(skipped known-good/421/iPhone1,2_4.2.1/broken.json"
check "compare: nothing written, nothing marked" bash -c "! grep -q uploaded '$W/publish/421/build/setup-verified/a.json'"

# ---- 3. the upload, with a stub gh and local repositories --------------------------------------------
git init -q --bare "$T/upstream.git"
git clone -q "$T/upstream.git" "$T/seed" 2> /dev/null && echo readme > "$T/seed/README.md" && git -C "$T/seed" add -A \
    && git -C "$T/seed" commit -qm init && git -C "$T/seed" push -q origin HEAD:main
UPSTREAM_MAIN="$(git -C "$T/upstream.git" rev-parse main)"
mkdir -p "$T/gh/tester" "$T/bin"; git clone -q --bare "$T/upstream.git" "$T/gh/tester/vot2GPublic.git"
cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "GH $*" >> "$GH_LOG"
case "$1 $2" in
    "auth status") exit "${GH_AUTH_RC:-0}" ;;
    "api user") echo tester ;;
    "repo fork") exit 0 ;;
    "repo clone") git clone -q "$GH_FORK" "$4" ;;
    "pr create") echo "https://github.com/PostAI96/vot2GPublic/pull/7" ;;
esac
EOF
chmod +x "$T/bin/gh"
export GH_LOG="$T/gh.log" GH_FORK="$T/gh/tester/vot2GPublic.git" VOT2G_UPSTREAM_URL="file://$T/upstream.git"
upr() { OUT="$(printf '%b' "$1" | PATH="$T/bin:$PATH" python3 -I "$UP" "${@:2}" 2>&1)"; RC=$?; }
REC="$W/publish/421/build/setup-verified/a.json"

: > "$GH_LOG"; upr 'no\n' --only "$REC"
has "upload: asks first" "Send this file above to GitHub, as a pull request to PostAI96/vot2GPublic?"
has "upload: no sends nothing" "Nothing was uploaded."
check "upload: no means no gh call" test ! -s "$GH_LOG"
check "upload: no leaves the record unmarked" bash -c "! grep -q uploaded '$REC'"

GH_AUTH_RC=1 upr 'yes\n' --only "$REC"
has "upload: gh not logged in" "gh is not logged in to GitHub; run gh auth login, then try again. Nothing was sent."
check "upload: not logged in exits non-zero" test "$RC" != 0
OUT="$(printf 'yes\n' | PATH="/usr/bin:/bin" python3 -I "$UP" --only "$REC" 2>&1)"
has "upload: no gh at all" "Sharing needs the GitHub command gh"

: > "$GH_LOG"; upr 'yes\n' --only "$REC"
check "upload: exits 0" test "$RC" = 0
has "upload: opens the pull request" "Opened the pull request https://github.com/PostAI96/vot2GPublic/pull/7."
check "upload: the pull request goes to the public repository, from the fork's branch" \
    grep -qE "^GH pr create --repo PostAI96/vot2GPublic --base main --head tester:known-good-[0-9]{8}-[0-9]{6} " "$GH_LOG"
BR="$(git -C "$GH_FORK" for-each-ref --format='%(refname:short)' refs/heads/ | grep known-good- | head -1)"
check "upload: a new branch on the fork" test -n "$BR"
check "upload: the file at known-good/421/iPhone1,2_4.2.1/<payload 12>.json" \
    git -C "$GH_FORK" cat-file -e "$BR:known-good/421/iPhone1,2_4.2.1/$(H 11 | cut -c 1-12).json"
check "upload: committed as the GitHub login's noreply address" \
    bash -c "[ \"\$(git -C '$GH_FORK' log -1 --format='%an <%ae> %cn <%ce>' '$BR')\" = 'tester <tester@users.noreply.github.com> tester <tester@users.noreply.github.com>' ]"
check "upload: the public repository's main is untouched" test "$(git -C "$T/upstream.git" rev-parse main)" = "$UPSTREAM_MAIN"
check "upload: nothing pushed to the public repository at all" test "$(git -C "$T/upstream.git" for-each-ref refs/heads | wc -l | tr -d ' ')" = 1
check "upload: the sent file is scrubbed" bash -c "! git -C '$GH_FORK' show '$BR:known-good/421/iPhone1,2_4.2.1/$(H 11 | cut -c 1-12).json' | grep -qiE 'alice|/Users|Test Person'"
check "upload: the record is marked as shared, with the pull request" grep -q '"uploaded": "2.* https://github.com/PostAI96/vot2GPublic/pull/7"' "$REC"
check "upload: the marked record is still one string per line" grep -q '^  "commit": "' "$REC"

: > "$GH_LOG"; upr 'yes\n' --only "$REC"
has "upload: a shared record is not offered again" "There is nothing to share"
check "upload: ... and nothing is sent" test ! -s "$GH_LOG"

# a record already in the database with the same hashes: not sent again, marked
git -C "$T/seed" pull -q origin main 2> /dev/null; mkdir -p "$T/seed/known-good/421/iPhone1,2_4.2.1"
mkrec "$T/d/x.json" 5 15 25
python3 -I "$UP" --only "$T/d/x.json" --dry-run --out "$T/xs" > /dev/null 2>&1
cp "$T/xs/known-good/421/iPhone1,2_4.2.1/"*.json "$T/seed/known-good/421/iPhone1,2_4.2.1/"
git -C "$T/seed" add -A && git -C "$T/seed" commit -qm db && git -C "$T/seed" push -q origin HEAD:main
: > "$GH_LOG"; upr 'yes\n' --only "$T/d/x.json"
has "upload: already in the database" "1 of them is already in the database with the same hashes, so it was not sent again."
check "upload: ... no pull request" bash -c "! grep -q 'pr create' '$GH_LOG'"
check "upload: ... and marked" grep -q '"uploaded": ".*already in the database"' "$T/d/x.json"

echo; echo "upload_records tests: $PASS passed, $FAIL failed"
(( FAIL == 0 ))
