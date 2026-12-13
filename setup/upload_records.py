#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""VOT2G known-good builds: share the hashes of your verified builds, or compare yours with others'.

Optional, and never run on its own: setup.sh offers it after a run that recorded a new verified
build (default no), and you can run it by hand. setup.sh keeps those records on this computer, in
each build branch's worktree (worktrees/<branch>/build/setup-verified/*.json).

  python3 setup/upload_records.py [--only RECORD ...] [--dry-run [--out DIR]] [--yes] [--again]
  python3 setup/upload_records.py --compare [--only RECORD ...] [--db DIR]

Sharing: each record is first scrubbed into a new file that holds only the branch, commit, device,
iOS version, the bootstrap's options (without any path), the firmware IPSWs' SHA-1s, every translated
binary's SHA-1, the payload tar's SHA-1, which checks passed (static, and the Unicorn differential
emulation test with its counts), the dates, and the tool versions (OS, Python, clang, ld, ldid,
Ghidra) that help spot a build that differs only by its tools. No local path, user or computer name,
e-mail address, IP address, ECID, UDID or serial number, and no git author; a file that still holds
anything like that after the scrub is refused. Every file is printed in full, and nothing is sent
until you answer yes (--yes answers it). It is sent to GitHub only, as a pull request to the public
VOT2G repository (PostAI96/vot2GPublic, or --repo) adding known-good/<branch>/<device>_<os>/<first 12
hex of the payload's SHA-1>.json: with the GitHub command gh, logged in, it forks the repository if
needed, commits to a new branch of your fork (as <your login>@users.noreply.github.com) and opens the
pull request; it never pushes to the repository itself. A shared record is marked as such on this
computer and not offered again (--again offers it anyway). --dry-run writes the scrubbed files to
--out (default ./known-good-upload) and sends nothing.

Comparing (--compare): downloads known-good/ from the public repository (read-only, no login), or
reads --db DIR, and says for each local record whether others got the same hashes for the same
branch, commit, device, version, options and firmware, different ones, or whether there is no data yet.
"""
import argparse
import datetime
import getpass
import glob
import io
import json
import os
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

REPO = "PostAI96/vot2GPublic"
FORMAT = "vot2g-known-good-1"
HEX40 = re.compile(r"^[0-9a-f]{40}$")
# bootstrap options whose value is a file or folder on this computer: left out with their value
PATH_OPTIONS = {"--lik-dir", "--ipsw-dir", "--ipsw", "--ipsw-3gs", "--ipsw-2g", "--ipsw-ipad", "--ipsw-target",
                "--worktrees", "--tar"}
DROP_OPTIONS = {"--yes", "-y", "--dry-run"}


def say(*a):
    print(*a, flush=True)


# ------------------------------------------------------------------------------------------ scrub
def identity_words():
    """Names that must never leave this computer: user, computer, home folder, git identity."""
    words = set()
    for w in [getpass.getuser(), socket.gethostname(), os.path.basename(os.path.expanduser("~"))]:
        if w:
            words.add(w)
            words.add(w.split(".")[0])
    for key in ("user.name", "user.email"):
        try:
            v = subprocess.run(["git", "config", "--get", key], capture_output=True, text=True).stdout.strip()
        except OSError:
            v = ""
        if v:
            words.add(v)                       # the whole name or address (e-mail addresses are scrubbed anyway)
            if "@" in v:
                words.add(v.split("@")[0])
    words.update(os.environ.get("VOT2G_UPLOAD_TEST_IDENTITY", "").split())   # (the tests' own names)
    # a name that is only one of the words a record itself is made of identifies no one
    return {w for w in words if len(w) >= 3 and w.lower() not in RECORD_WORDS}


RECORD_WORDS = {"test", "tests", "static", "checks", "check", "emulator", "the", "and", "build", "builds", "root", "user",
                "admin", "mac", "macos", "python", "clang", "ghidra", "pinned", "present", "none", "system", "library",
                "result", "pass", "ldid", "arm64", "iphone", "ipod", "vot", "vot2g", "local", "localhost", "unknown"}


def scrub_text(s, ident):
    s = str(s)
    s = re.sub(r"(?<![\w.])(?:~|/)[^\s;,'\"()]+", "<path>", s)                  # paths
    s = re.sub(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+", "<redacted>", s)                 # e-mail addresses
    s = re.sub(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", "<redacted>", s)                 # IPv4
    s = re.sub(r"\b(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b", "<redacted>", s)     # MAC
    s = re.sub(r"(?i)\b(ecid|udid|serial(?: number)?|imei)\b\s*[:=]?\s*\S+", r"\1 <redacted>", s)
    s = re.sub(r"\b(?:0x)?[0-9a-fA-F]{12,}\b", "<redacted>", s)                 # ECID, UDID and other long hex
    s = re.sub(r"\b\d{12,}\b", "<redacted>", s)                                 # ECID in decimal
    s = re.sub(r"\b(?=[A-Z0-9]*\d[A-Z0-9]*[A-Z][A-Z0-9]*\b)(?=[A-Z0-9]*[A-Z][A-Z0-9]*\d)[A-Z0-9]{11,12}\b", "<redacted>", s)  # serials
    for w in sorted(ident, key=len, reverse=True):
        s = re.sub(re.escape(w), "<redacted>", s, flags=re.I)
    return s


def safe_rel_path(p):
    return (isinstance(p, str) and p and not p.startswith(("/", "~")) and ".." not in p.split("/")
            and re.fullmatch(r"[\w .,+@()\[\]{}-]+(?:/[\w .,+@()\[\]{}-]+)*", p) is not None)


def scrub(rec, ident):
    """The shareable form of a local record: only allow-listed fields, each checked or scrubbed."""
    out = {"format": FORMAT}
    branch = str(rec.get("branch", ""))
    if branch.startswith("publish/"):
        branch = branch[len("publish/"):]      # the public repository's name for it
    out["branch"] = branch if re.fullmatch(r"[A-Za-z0-9._-]+", branch) else "unknown"
    out["commit"] = rec.get("commit", "") if HEX40.match(rec.get("commit", "")) else ""
    out["device"] = rec.get("device", "") if re.fullmatch(r"(iPhone|iPod)\d,\d", rec.get("device", "")) else "unknown"
    out["os"] = rec.get("os", "") if re.fullmatch(r"\d+\.\d+(\.\d+)?", rec.get("os", "")) else "unknown"
    boot = rec.get("bootstrap", "")
    out["bootstrap"] = boot if safe_rel_path(boot) else "unknown"
    opts, words, i = [], shlex.split(rec.get("bootstrap_args", "")), 0
    while i < len(words):
        w = words[i]
        if w in PATH_OPTIONS:
            i += 2
            continue
        i += 1
        if w in DROP_OPTIONS:
            continue
        opts.append(w if re.fullmatch(r"[A-Za-z0-9.,_=+-]+", w) else "<redacted>")
    out["bootstrap_options"] = opts
    fw = {}
    for part in rec.get("firmware", "").split():
        role, _, shas = part.partition("=")
        good = [x for x in shas.split(",") if HEX40.match(x)]
        if re.fullmatch(r"[a-z0-9]+", role) and good:
            fw[role] = good
    out["firmware_sha1"] = fw
    out["payload_sha1"] = rec.get("payload_sha1", "") if HEX40.match(rec.get("payload_sha1", "")) else ""
    out["binaries_sha1"] = {p: h for p, h in (rec.get("binaries") or {}).items() if safe_rel_path(p) and HEX40.match(str(h))}
    static = scrub_text(rec.get("static_checks", ""), ident)
    emu = scrub_text(rec.get("emulator_test", ""), ident)
    out["checks"] = {
        "summary": scrub_text(rec.get("checks", ""), ident),
        "static": [x.strip() for x in static.split(";") if x.strip()],
        "emulator_test": bool(re.search(r"RESULT difftest: PASS", emu)),
        "emulator_test_counts": {k: int(v) for k, v in re.findall(r"'(\w+)': (\d+)", emu)},
        "emulator_test_commit": rec.get("emulator_test_commit", "") if HEX40.match(rec.get("emulator_test_commit", "")) else "",
    }
    out["verified_on"] = (rec.get("verified_at", "") or "")[:10] if re.match(r"\d{4}-\d\d-\d\d", rec.get("verified_at", "") or "") else ""
    out["emulator_test_on"] = (rec.get("emulator_test_at", "") or "")[:10] if re.match(r"\d{4}-\d\d-\d\d", rec.get("emulator_test_at", "") or "") else ""
    out["tools"] = scrub_text(rec.get("tools", ""), ident)
    return out


def audit(text, ident):
    """What in this text could still identify someone or their computer (nothing, after scrub())."""
    found = []
    for pat, what in [(r"/Users/|/home/|C:\\\\", "a home folder path"), (r"[\w.+-]+@[\w-]+\.[\w.-]+", "an e-mail address"),
                      (r"\b\d{1,3}(?:\.\d{1,3}){3}\b", "an IP address"), (r"(?i)\b(?:ecid|udid|imei)\b(?! <redacted>)", "a device identifier"),
                      (r"\b0x[0-9a-fA-F]{8,}\b", "a long hexadecimal number")]:
        if re.search(pat, text):
            found.append(what)
    low = text.lower()
    found += ["the name %r" % w for w in ident if re.search(r"(?<![a-z0-9])" + re.escape(w.lower()) + r"(?![a-z0-9])", low)]
    return found


def known_good_path(s):
    return os.path.join("known-good", s["branch"], "%s_%s" % (s["device"], s["os"]), s["payload_sha1"][:12] + ".json")


# ------------------------------------------------------------------------------------------ records
def local_records(args):
    """The local records to work on, each one readable: (path, record)."""
    if args.only:
        found = [os.path.abspath(p) for p in args.only]
    else:
        wt = args.worktrees or os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "worktrees")
        found = glob.glob(os.path.join(wt, "*", "build", "setup-verified", "*.json"))
        found += glob.glob(os.path.join(wt, "*", "*", "build", "setup-verified", "*.json"))   # worktrees/publish/<n>
    out = []
    for p in sorted(set(found)):
        try:
            rec = load(p)
            if not isinstance(rec, dict):
                raise ValueError("not a record")
            out.append((p, rec))
        except (OSError, ValueError) as e:
            say("(skipped %s: not a readable record: %s)" % (p, e.__class__.__name__))
    return out


def load(path):
    with open(path) as f:
        return json.load(f)


def same_build(a, b):
    keys = ("branch", "commit", "device", "os", "bootstrap", "bootstrap_options", "firmware_sha1")
    return all(a.get(k) == b.get(k) for k in keys)


def differences(a, b):
    out = []
    if a.get("payload_sha1") != b.get("payload_sha1"):
        out.append("the payload differs")
    ba, bb = a.get("binaries_sha1", {}), b.get("binaries_sha1", {})
    diff = sorted(p for p in set(ba) | set(bb) if ba.get(p) != bb.get(p))
    if diff:
        out.append("%d translated binaries differ (%s%s)" % (len(diff), ", ".join(diff[:5]), ", ..." if len(diff) > 5 else ""))
    return out


# ------------------------------------------------------------------------------------------ compare
def fetch_db(args, tmp):
    """A folder holding known-good/: --db, or the public repository's, downloaded without a login."""
    if args.db:
        return args.db
    url = os.environ.get("VOT2G_KNOWN_GOOD_URL", "https://codeload.github.com/%s/tar.gz/refs/heads/main" % args.repo)
    say("Downloading the known-good builds others shared, from %s (read-only)." % url)
    data = urllib.request.urlopen(url, timeout=60).read()
    root = os.path.join(tmp, "db")
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as t:
        for m in t.getmembers():
            parts = m.name.split("/")
            if len(parts) < 3 or parts[1] != "known-good" or not m.isfile() or not m.name.endswith(".json") or ".." in parts:
                continue
            dest = os.path.join(root, *parts[1:])
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as f:
                f.write(t.extractfile(m).read())
    return root


def compare(args, ident):
    tmp = tempfile.mkdtemp(prefix="vot2g-known-good.")
    try:
        root = fetch_db(args, tmp)
        db = []
        for p in glob.glob(os.path.join(root, "known-good", "*", "*", "*.json")):
            try:
                db.append(load(p))
            except (OSError, ValueError):
                say("(skipped %s: not a readable record)" % os.path.relpath(p, root))
        recs = local_records(args)
        if not recs:
            say("There are no verified builds on this computer yet; setup.sh records one after a build passes every check.")
            return 0
        for path, rec in recs:
            s = scrub(rec, ident)
            what = "%s %s on iOS %s at %s (%s)" % (s["branch"], s["device"], s["os"], s["commit"][:7], os.path.basename(path))
            same = [d for d in db if same_build(s, d)]
            if not same:
                other = [d for d in db if d.get("branch") == s["branch"] and d.get("device") == s["device"] and d.get("os") == s["os"]]
                say("%s: no data yet for this commit with these options%s." % (
                    what, "" if not other else "; %d shared builds of this branch for this device are for other commits or options" % len(other)))
                continue
            agree = [d for d in same if not differences(s, d)]
            disagree = [d for d in same if differences(s, d)]
            if agree:
                say("%s: the same hashes as %d shared build%s." % (what, len(agree), "" if len(agree) == 1 else "s"))
            for d in disagree:
                say("%s: DIFFERENT from a shared build verified on %s: %s; its tools: %s." % (
                    what, d.get("verified_on", "?"), "; ".join(differences(s, d)), d.get("tools", "?")))
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# ------------------------------------------------------------------------------------------ upload
def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def ask(question, assume_yes):
    say(question)
    if assume_yes:
        say("Answered yes, because of --yes.")
        return True
    try:
        ans = input("Type yes or no, or press Return for no: ").strip().lower()
    except EOFError:
        say("")
        ans = ""
    return ans in ("y", "yes")


def upload(args, prepared):
    gh = shutil.which("gh")
    if not gh:
        say("Sharing needs the GitHub command gh (https://cli.github.com), logged in with gh auth login. Nothing was sent.")
        return 1
    if run([gh, "auth", "status"]).returncode != 0:
        say("gh is not logged in to GitHub; run gh auth login, then try again. Nothing was sent.")
        return 1
    login = run([gh, "api", "user", "--jq", ".login"]).stdout.strip()
    if not re.fullmatch(r"[A-Za-z0-9-]+", login):
        say("Could not read your GitHub login from gh. Nothing was sent.")
        return 1
    name = args.repo.split("/")[1]
    run([gh, "repo", "fork", args.repo, "--clone=false"])          # nothing to do when the fork is there
    tmp = tempfile.mkdtemp(prefix="vot2g-upload.")
    try:
        work = os.path.join(tmp, "fork")
        r = run([gh, "repo", "clone", "%s/%s" % (login, name), work, "--", "--depth", "1"])
        if r.returncode != 0:
            say("Could not clone your fork %s/%s: %s. Nothing was sent." % (login, name, r.stderr.strip()))
            return 1
        upstream = os.environ.get("VOT2G_UPSTREAM_URL", "https://github.com/%s.git" % args.repo)
        if run(["git", "-C", work, "fetch", "--depth", "1", upstream, "main"]).returncode != 0:
            say("Could not read %s. Nothing was sent." % upstream)
            return 1
        branch = "known-good-" + datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        run(["git", "-C", work, "checkout", "-q", "-b", branch, "FETCH_HEAD"])
        added, already = [], []
        for path, s, rel in prepared:
            dest = os.path.join(work, rel)
            if os.path.exists(dest):
                try:
                    if not differences(s, load(dest)) and same_build(s, load(dest)):
                        already.append(path)
                        continue
                except (OSError, ValueError):
                    pass
                base, n = dest[:-5], 2
                while os.path.exists(dest):
                    dest = "%s-%d.json" % (base, n)
                    n += 1
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "w") as f:
                json.dump(s, f, indent=2)
                f.write("\n")
            added.append(path)
        url = ""
        if added:
            run(["git", "-C", work, "add", "known-good"])
            ident = ["-c", "user.name=%s" % login, "-c", "user.email=%s@users.noreply.github.com" % login, "-c", "commit.gpgsign=false"]
            r = run(["git", "-C", work] + ident + ["commit", "-q", "-m", "known-good: %d verified build%s" % (len(added), "" if len(added) == 1 else "s")])
            if r.returncode != 0:
                say("Could not commit the records: %s. Nothing was sent." % r.stderr.strip())
                return 1
            origin = run(["git", "-C", work, "remote", "get-url", "origin"]).stdout.strip()
            if "/%s/" % login not in origin.replace(":", "/") and not origin.rstrip("/").endswith("%s/%s.git" % (login, name)):
                say("Refusing to push: origin is %s, not your fork. Nothing was sent." % origin)
                return 1
            r = run(["git", "-C", work, "push", "-q", "origin", "HEAD:refs/heads/" + branch])
            if r.returncode != 0:
                say("Could not push to your fork: %s. Nothing was sent." % r.stderr.strip())
                return 1
            body = ("Hashes of %d VOT2G build%s that passed setup.sh's checks, for the known-good database. Made with "
                    "setup/upload_records.py; scrubbed of paths and names." % (len(added), "" if len(added) == 1 else "s"))
            r = run([gh, "pr", "create", "--repo", args.repo, "--base", "main", "--head", "%s:%s" % (login, branch),
                     "--title", "known-good: %d verified build%s" % (len(added), "" if len(added) == 1 else "s"), "--body", body])
            if r.returncode != 0:
                say("The records are on branch %s of your fork, but the pull request was not opened: %s" % (branch, r.stderr.strip()))
                return 1
            url = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
            say("Opened the pull request %s." % url)
        if already:
            say("%d of them %s already in the database with the same hashes, so %s not sent again." % (
                len(already), "is" if len(already) == 1 else "are", "it was" if len(already) == 1 else "they were"))
        stamp = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
        for path in added + already:
            mark(path, "%s %s" % (stamp, url or "already in the database"))
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def mark(path, value):
    rec = load(path)
    rec["uploaded"] = value
    with open(path + ".tmp", "w") as f:
        json.dump(rec, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(path + ".tmp", path)


def share(args, ident):
    recs = local_records(args)
    if not args.again:
        skipped = [p for p, r in recs if r.get("uploaded")]
        recs = [(p, r) for p, r in recs if not r.get("uploaded")]
        if skipped:
            say("%d verified build%s already shared (--again offers %s anyway)." % (
                len(skipped), " was" if len(skipped) == 1 else "s were", "it" if len(skipped) == 1 else "them"))
    if not recs:
        say("There is nothing to share: no verified build on this computer that was not shared yet.")
        return 0
    prepared = []
    for path, rec in recs:
        s = scrub(rec, ident)
        text = json.dumps(s, indent=2)
        bad = audit(text, ident)
        if bad or not (s["commit"] and s["payload_sha1"]):
            say("Leaving out %s: %s." % (os.path.basename(path), ", ".join(bad) if bad else "it lacks its commit or payload hash"))
            continue
        prepared.append((path, s, known_good_path(s)))
    if not prepared:
        say("Nothing was sent.")
        return 1
    for path, s, rel in prepared:
        say("")
        say("== %s (from %s)" % (rel, os.path.basename(path)))
        say(json.dumps(s, indent=2))
    say("")
    if args.dry_run:
        for path, s, rel in prepared:
            dest = os.path.join(args.out, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "w") as f:
                json.dump(s, f, indent=2)
                f.write("\n")
            say("Wrote %s" % dest)
        say("Nothing was uploaded (--dry-run).")
        return 0
    if not ask("Send %s above to GitHub, as a pull request to %s?" % (
            "this file" if len(prepared) == 1 else "these %d files" % len(prepared), args.repo), args.yes):
        say("Nothing was uploaded.")
        return 0
    return upload(args, prepared)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--only", nargs="+", metavar="RECORD", help="these records instead of every one in the worktrees")
    ap.add_argument("--worktrees", help="where setup.sh checked out the build branches (default: worktrees/ in this clone)")
    ap.add_argument("--compare", action="store_true", help="compare the local records with the shared ones; send nothing")
    ap.add_argument("--db", help="--compare with this folder holding known-good/ instead of downloading it")
    ap.add_argument("--repo", default=REPO, help="the public repository (default %(default)s)")
    ap.add_argument("--dry-run", action="store_true", help="write the scrubbed files to --out; send nothing")
    ap.add_argument("--out", default="known-good-upload", help="where --dry-run writes (default %(default)s)")
    ap.add_argument("--yes", action="store_true", help="send without asking")
    ap.add_argument("--again", action="store_true", help="also records shared before")
    args = ap.parse_args()
    ident = identity_words()
    return compare(args, ident) if args.compare else share(args, ident)


if __name__ == "__main__":
    sys.exit(main())
