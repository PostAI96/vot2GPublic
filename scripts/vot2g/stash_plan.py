#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""EXPERIMENTAL: the plan behind live_install.sh --stash (runs on the computer, not on the phone).

A live install over a full system partition can move the payload's bulky NEW folders and NEW files
to the data partition, as Cydia's old stash did: each such folder or file is unpacked under the stash
folder (/var/stash/vot2g by default, mirroring its path on /) and a symlink at its place on / points
there (a folder link or a file link).

  stash_plan.py list <payload.tar>
      every path the tar holds, with the folders it implies, parents first, one per line: the list
      the phone answers about (status-script).
  stash_plan.py status-script [--root R] [--stash-dir S]
      the sh script the phone runs on that list; it prints "<code> <path>" per line: d a real folder,
      f any other existing entry, l a symlink to <S>/<path> (an earlier --stash install), L any other
      symlink, - absent.
  stash_plan.py plan --tar T --status F --out DIR --backup B [--root R] [--stash-dir S] [--min-kb N]
      decides, writes DIR/root.tar (unpacked over /), DIR/stash.tar (unpacked in S), DIR/links.sh
      (makes the folder and file links), DIR/undo.sh (takes the install away again, over SSH alone),
      DIR/plan.txt (what goes where), and prints KEY=VALUE lines for live_install.sh.

What is stashed: only folders and files the phone does not have (status -), and those that are already
our own stash symlink (status l):
  - folder links: whole absent folders at the coarsest level, that is each absent folder whose parent
    the phone has. A folder that holds a launchd plist (.../LaunchDaemons/*.plist) or SpringBoard's
    device plist (SpringBoard.app/*AP.plist) is not stashed itself (those files stay real files on /),
    only its absent subfolders.
  - file links: each absent regular file put straight into a folder the phone has (VoiceOverTouch.app/vot
    in practice), except those launchd and device plists and the libraries straight in /usr/lib
    (libAccessibility.dylib in the 3.1.3 payload), which always stay real files on /.
Never anything the phone already has: a file that replaces one of the phone's stays a real file on /
(and is backed up), so none of Apple's files or folders is moved or linked. A folder or file smaller
than --min-kb (default 16 KB, four 4 KiB blocks; its symlink takes one) stays on /, since stashing it
saves nothing worthwhile; an earlier stash link is stashed again whatever its size. A path the phone
did not answer about counts as existing, so it is never stashed and never deleted by the undo.

The scripts run on the phone use only sh, readlink, ln, rm, rmdir, tar and launchctl (no wc), and
each checks first for the ones it needs (live_install.sh asks for all of them before installing).

Sizes are estimates of what the files take on an HFS+ volume with 4 KiB allocation blocks: each
regular file rounded up to whole blocks, plus one block per symlink on /. Owners, groups, modes and
times of every tar member are copied unchanged into root.tar and stash.tar (root:wheel in the
payload), so "tar -xpf" as root on the phone sets them as an ordinary live install does.
"""
import argparse
import copy
import os
import sys
import tarfile

BLOCK = 4096
DEFAULT_STASH = "/var/stash/vot2g"


def norm(name):
    while name.startswith("./"):
        name = name[2:]
    return name.rstrip("/")


def parent(p):
    return p.rsplit("/", 1)[0] if "/" in p else ""


def blocks_kb(size):
    return -(-size // BLOCK) * (BLOCK // 1024)


def is_keep(p):
    """Files that must stay real files on / (never reached through a symlink)."""
    head, _, base = p.rpartition("/")
    if head.endswith("LaunchDaemons") and base.endswith(".plist"):
        return True
    if head.endswith("SpringBoard.app") and base.endswith("AP.plist"):
        return True
    if head == "usr/lib":   # a library straight in /usr/lib (libAccessibility.dylib on 3.1.3): as Cydia's stash, never linked
        return True
    return False


def sh_quote(p):
    if "'" in p or "\n" in p:
        sys.exit("stash_plan: a path with a quote or a newline cannot be handled: %r" % p)
    return "'" + p + "'"


def read_tar(path):
    tf = tarfile.open(path, "r:")
    members = tf.getmembers()
    return tf, members


def all_paths(members):
    seen, out = set(), []
    for m in members:
        p = norm(m.name)
        if not p:
            continue
        chain = []
        q = parent(p)
        while q and q not in seen:
            chain.append(q)
            q = parent(q)
        for q in reversed(chain):
            seen.add(q)
            out.append(q)
        if p not in seen:
            seen.add(p)
            out.append(p)
    return out


def cmd_list(a):
    _, members = read_tar(a.tar)
    for p in all_paths(members):
        print(p)


STATUS_SCRIPT = r"""#!/bin/sh
# VOT2G live install, EXPERIMENTAL --stash: what the phone has of each payload path (read-only).
R=%(root)s
S=%(stash)s
command -v readlink >/dev/null 2>&1 || { echo "STOPPED: the phone has no readlink"; exit 1; }
while IFS= read -r p; do
    if [ -L "$R/$p" ]; then
        if [ "$(readlink "$R/$p" 2>/dev/null)" = "$S/$p" ]; then echo "l $p"; else echo "L $p"; fi
    elif [ -d "$R/$p" ]; then echo "d $p"
    elif [ -e "$R/$p" ]; then echo "f $p"
    else echo "- $p"
    fi
done < "$1"
"""


def cmd_status_script(a):
    sys.stdout.write(STATUS_SCRIPT % {"root": sh_quote(a.root), "stash": sh_quote(a.root + a.stash_dir)})


def plan(members, status, min_kb):
    """-> (roots, file_roots, dirs, files): the folders to stash (folder links), the files to stash
    (file links), the payload's folders, and its other members by path."""
    kids = {}
    dirs = set()
    files = {}
    for m in members:
        p = norm(m.name)
        if not p:
            continue
        if m.isdir():
            dirs.add(p)
        else:
            files[p] = m
    for p in all_paths(members):
        if p not in files:
            dirs.add(p)
        kids.setdefault(parent(p), []).append(p)

    def under(d):
        pre = d + "/"
        return [p for p in files if p.startswith(pre)]

    def est(d):
        return sum(blocks_kb(files[p].size) for p in under(d) if files[p].isreg())

    def has_keep(d):
        return any(is_keep(p) for p in under(d))

    roots = []
    file_roots = []

    def consider(d):  # d is absent on the phone, its parent is (or will be) a real folder on /
        if has_keep(d):
            for c in kids.get(d, []):
                if c in dirs:
                    consider(c)
        elif est(d) >= min_kb:
            roots.append(d)

    def consider_file(c):  # c is a file of the payload put straight into a real folder of the phone
        m = files[c]
        code = status.get(c, "f")   # unknown: treat as existing, never stash it
        if code == "l":
            if is_keep(c) or not m.isreg():
                sys.exit("stash_plan: /%s is an earlier stash link but must now stay a real file on /; "
                         "undo the earlier --stash install first" % c)
            file_roots.append(c)
        elif code == "-" and m.isreg() and not is_keep(c) and blocks_kb(m.size) >= min_kb:
            file_roots.append(c)
        # f, d or L (the phone has something there: replaced as without --stash, never stashed), or a
        # small, kept or non-regular new file: a real file on /

    def walk(d):  # d is a real folder on the phone
        for c in kids.get(d, []):
            if c not in dirs:
                if c in files:
                    consider_file(c)
                continue
            code = status.get(c, "d")   # unknown: treat as existing, never stash it
            if code == "d":
                walk(c)
            elif code == "l":
                if has_keep(c):
                    sys.exit("stash_plan: /%s is an earlier stash link but now holds a file that must stay on /; "
                             "undo the earlier --stash install first" % c)
                roots.append(c)
            elif code == "-":
                consider(c)
            # f or L: something else is there; leave it to the ordinary install (as without --stash)

    walk("")
    return roots, file_roots, dirs, files


def write_tar(path, items, src):
    with tarfile.open(path, "w", format=tarfile.GNU_FORMAT) as out:
        for m in items:
            ti = copy.copy(m)
            if m.isreg():
                out.addfile(ti, src.extractfile(m))
            else:
                out.addfile(ti)

UNDO_LISTS = ("DAEMONS", "LINKS", "ADDED_FILES", "ADDED_DIRS", "REPLACED")


def merge(old, new):
    seen, out = set(), []
    for x in list(old) + list(new):
        if x not in seen:
            seen.add(x)
            out.append(x)
    return out


def read_undo_lists(path):
    """The lists an earlier undo.sh carries in its VOT2G_<NAME> here-documents."""
    lists = {k: [] for k in UNDO_LISTS}
    cur = None
    with open(path, encoding="utf-8", errors="surrogateescape") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if cur is None:
                for k in UNDO_LISTS:
                    if line.endswith("<<'VOT2G_%s'" % k):
                        cur = k
            elif line == "VOT2G_%s" % cur:
                cur = None
            else:
                lists[cur].append(line)
    if cur is not None:
        sys.exit("stash_plan: the earlier undo script %s is cut short" % path)
    return lists


def write_undo(path, a, lists):
    """undo.sh: plain sh, run as root over SSH alone (no SpringBoard); its lists are here-documents."""
    for k in UNDO_LISTS:
        for line in lists[k]:
            if "\n" in line or line.startswith("VOT2G_"):
                sys.exit("stash_plan: cannot write %r into the undo script" % line)
    q = sh_quote
    backups = sorted({line.split("\t", 1)[0] for line in lists["REPLACED"]})
    w = [
        "#!/bin/sh",
        "# VOT2G live install, EXPERIMENTAL --stash: the undo. Run it on the phone as root, over SSH; it",
        "# needs no SpringBoard:   sh %s" % a.undo_path,
        "# It unloads the launchd jobs VOT2G added, removes VOT2G's symlinks on /, the files and the",
        "# (then empty) folders VOT2G added on /, puts back the files VOT2G replaced from the backup tars,",
        "# and deletes the stash folder and this script. Nothing else: never a file or folder the phone",
        "# had before the first --stash install, never anything under /var/mobile. The backups stay.",
        "R=%s" % q(a.root),
        "S=%s" % q(a.root + a.stash_dir),
        'case "$S" in *%s) ;; *) echo "STOPPED: unexpected stash folder $S"; exit 1 ;; esac' % a.stash_dir,
        'for c in readlink rm rmdir tar; do command -v $c >/dev/null 2>&1 || { echo "STOPPED: the phone has no $c, which the undo needs; nothing was changed"; exit 1; }; done',
    ]
    for b in backups:
        w.append('[ -f "$R"%s ] || { echo "STOPPED: the backup %s is missing; nothing was changed"; exit 1; }' % (q(b), b))
    w.append('TAB="$(printf \'\\t\')"')
    w.append('while IFS= read -r p; do [ -n "$p" ] || continue; [ -f "$R/$p" ] && launchctl unload "$R/$p" 2>/dev/null; done <<\'VOT2G_DAEMONS\'')
    w += lists["DAEMONS"] + ["VOT2G_DAEMONS"]
    w.append('while IFS= read -r p; do [ -n "$p" ] || continue; if [ -L "$R/$p" ] && [ "$(readlink "$R/$p")" = "$S/$p" ]; then rm -f "$R/$p"; fi; done <<\'VOT2G_LINKS\'')
    w += lists["LINKS"] + ["VOT2G_LINKS"]
    w.append('while IFS= read -r p; do [ -n "$p" ] || continue; [ -L "$R/$p" ] || rm -f "$R/$p"; done <<\'VOT2G_ADDED_FILES\'')
    w += lists["ADDED_FILES"] + ["VOT2G_ADDED_FILES"]
    w.append('while IFS= read -r p; do [ -n "$p" ] || continue; [ -L "$R/$p" ] || rmdir "$R/$p" 2>/dev/null; done <<\'VOT2G_ADDED_DIRS\'')
    w += lists["ADDED_DIRS"] + ["VOT2G_ADDED_DIRS"]
    w.append('bad=0')
    w.append('while IFS="$TAB" read -r b p; do [ -n "$p" ] || continue; (cd "$R/" && tar -xpf "$R$b" "$p") || bad=1; done <<\'VOT2G_REPLACED\'')
    w += lists["REPLACED"] + ["VOT2G_REPLACED"]
    w.append('rm -rf "$S"')
    w.append('rm -f "$R"%s' % q(a.undo_path))
    w.append('[ $bad = 0 ] || echo "WARNING: not every replaced file could be put back from its backup"')
    w.append('echo "VOT2G removed: %d links, %d added files, the stash folder; %d replaced files put back. '
             'Reboot, or respring (killall SpringBoard), to finish."'
             % (len(lists["LINKS"]), len(lists["ADDED_FILES"]), len(lists["REPLACED"])))
    with open(path, "w") as fh:
        fh.write("\n".join(w) + "\n")


def cmd_plan(a):
    src, members = read_tar(a.tar)
    status = {}
    with open(a.status, encoding="utf-8", errors="surrogateescape") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if len(line) >= 3 and line[1] == " ":
                status[line[2:]] = line[0]
    dir_roots, file_roots, dirs, files = plan(members, status, a.min_kb)
    roots = dir_roots + file_roots   # every symlink on /: folder links, then file links
    roots_set = set(roots)

    def stashed(p):
        q = p
        while q:
            if q in roots_set:
                return True
            q = parent(q)
        return False

    by_name = {}
    for m in members:
        p = norm(m.name)
        if p:
            by_name.setdefault(p, m)
    stash_items, root_items = [], []
    anc_needed = set()
    for r in roots:
        q = parent(r)
        while q:
            anc_needed.add(q)
            q = parent(q)
    for p in sorted(anc_needed, key=lambda s: (s.count("/"), s)):
        m = by_name.get(p)
        if m is None or not m.isdir():
            m = tarfile.TarInfo(p)
            m.type = tarfile.DIRTYPE
            m.mode, m.uid, m.gid, m.uname, m.gname = 0o755, 0, 0, "root", "wheel"
        stash_items.append(m)
    for m in members:
        p = norm(m.name)
        if not p:
            continue
        (stash_items if stashed(p) else root_items).append(m)

    os.makedirs(a.out, exist_ok=True)
    write_tar(os.path.join(a.out, "root.tar"), root_items, src)
    write_tar(os.path.join(a.out, "stash.tar"), stash_items, src)

    root_files = [norm(m.name) for m in root_items if not m.isdir()]
    root_kb = sum(blocks_kb(m.size) for m in root_items if m.isreg()) + len(roots) * (BLOCK // 1024)
    stash_kb = sum(blocks_kb(m.size) for m in stash_items if m.isreg())
    sizes = {r: sum(blocks_kb(files[p].size) for p in files if p.startswith(r + "/") and files[p].isreg()) for r in dir_roots}
    sizes.update({r: blocks_kb(files[r].size) for r in file_roots})

    # For the undo: what this install adds on / and what it replaces there. An earlier --stash
    # install's undo (--previous-undo) is merged in, so the one undo script always goes back to the
    # phone as it was before the FIRST --stash install: what that install added stays "added" even
    # though the phone now has it, and a replaced file is put back from the oldest backup holding it.
    prev = read_undo_lists(a.previous_undo) if a.previous_undo else {k: [] for k in UNDO_LISTS}
    prev_added = set(prev["ADDED_FILES"])
    prev_replaced = {line.split("\t", 1)[1] for line in prev["REPLACED"]}
    added_files = [p for p in root_files if status.get(p) == "-"]
    replaced_files = [p for p in root_files if status.get(p) == "f" and p not in prev_added]
    root_dirs = [norm(m.name) for m in root_items if m.isdir()]
    for p in all_paths(root_items):
        if p not in root_dirs and p not in root_files:
            root_dirs.append(p)
    added_dirs = [d for d in set(root_dirs) if status.get(d) == "-"]
    unknown = [p for p in all_paths(members) if p not in status]
    daemons = [p for p in added_files if is_keep(p) and "LaunchDaemons/" in p]
    lists = {
        "DAEMONS": merge(prev["DAEMONS"], daemons),
        "LINKS": merge(prev["LINKS"], roots),
        "ADDED_FILES": merge(prev["ADDED_FILES"], added_files),
        "ADDED_DIRS": sorted(set(prev["ADDED_DIRS"]) | set(added_dirs), key=lambda s: (-s.count("/"), s)),
        "REPLACED": merge(prev["REPLACED"], ["%s\t%s" % (a.backup, p) for p in replaced_files if p not in prev_replaced]),
    }
    write_undo(os.path.join(a.out, "undo.sh"), a, lists)

    q = sh_quote
    with open(os.path.join(a.out, "links.sh"), "w") as fh:
        fh.write("#!/bin/sh\n# VOT2G live install, EXPERIMENTAL --stash: a symlink on / for each stashed folder (link)\n"
                 "# and each stashed file (flink).\n")
        fh.write("R=%s\nS=%s\n" % (q(a.root), q(a.root + a.stash_dir)))
        fh.write('for c in readlink ln; do command -v $c >/dev/null 2>&1 || { echo "STOPPED: the phone has no $c"; exit 1; }; done\n')
        fh.write('link() {\n'
                 '    if [ -L "$R/$1" ]; then\n'
                 '        [ "$(readlink "$R/$1")" = "$S/$1" ] && return 0\n'
                 '        echo "STOPPED: /$1 is a symlink to somewhere else"; return 1\n'
                 '    fi\n'
                 '    [ -e "$R/$1" ] && { echo "STOPPED: /$1 already exists"; return 1; }\n'
                 '    [ -d "$S/$1" ] || { echo "STOPPED: $S/$1 is missing"; return 1; }\n'
                 '    ln -s "$S/$1" "$R/$1"\n'
                 '}\n'
                 'flink() {\n'
                 '    if [ -L "$R/$1" ]; then\n'
                 '        [ "$(readlink "$R/$1")" = "$S/$1" ] && return 0\n'
                 '        echo "STOPPED: /$1 is a symlink to somewhere else"; return 1\n'
                 '    fi\n'
                 '    [ -e "$R/$1" ] && { echo "STOPPED: /$1 already exists"; return 1; }\n'
                 '    [ -f "$S/$1" ] || { echo "STOPPED: $S/$1 is missing"; return 1; }\n'
                 '    ln -s "$S/$1" "$R/$1"\n'
                 '}\n')
        for r in dir_roots:
            fh.write("link %s || exit 1\n" % q(r))
        for r in file_roots:
            fh.write("flink %s || exit 1\n" % q(r))
        fh.write('echo "linked %d stashed folders and %d stashed files"\n' % (len(dir_roots), len(file_roots)))

    with open(os.path.join(a.out, "plan.txt"), "w") as fh:
        fh.write("stash folder: %s\n" % a.stash_dir)
        for r in dir_roots:
            fh.write("stash %6d KB  /%s\n" % (sizes[r], r))
        for r in file_roots:
            fh.write("stash %6d KB  /%s  (a file)\n" % (sizes[r], r))
        fh.write("stays on /: %d files, %d KB with the symlinks\n" % (len(root_files), root_kb))
        for p in root_files:
            fh.write("keep  %s%s\n" % (p, "  (replaces the phone's)" if p in replaced_files else ""))
        for p in unknown:
            fh.write("unknown status (treated as existing): %s\n" % p)

    for k, v in (("ROOTS", len(roots)), ("DIR_ROOTS", len(dir_roots)), ("FILE_ROOTS", len(file_roots)),
                 ("ROOT_KB", root_kb), ("STASH_KB", stash_kb),
                 ("ROOT_TAR_KB", os.path.getsize(os.path.join(a.out, "root.tar")) // 1024),
                 ("STASH_TAR_KB", os.path.getsize(os.path.join(a.out, "stash.tar")) // 1024),
                 ("BACKUP_KB", sum(blocks_kb(files[p].size) for p in files if files[p].isreg() and status.get(p) == "f")),
                 ("ROOT_FILES", len(root_files)), ("STASH_FILES", sum(1 for m in stash_items if not m.isdir())),
                 ("ADDED_FILES", len(added_files)), ("REPLACED_FILES", len(replaced_files)), ("UNKNOWN", len(unknown)),
                 ("MERGED_EARLIER_UNDO", 1 if a.previous_undo else 0)):
        print("%s=%s" % (k, v))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("list"); s.add_argument("tar")
    s = sub.add_parser("status-script")
    s.add_argument("--root", default=""); s.add_argument("--stash-dir", default=DEFAULT_STASH)
    s = sub.add_parser("plan")
    s.add_argument("--tar", required=True); s.add_argument("--status", required=True); s.add_argument("--out", required=True)
    s.add_argument("--backup", required=True, help="the backup tar on the phone, for undo.sh")
    s.add_argument("--undo-path", default="/var/root/vot2g-undo.sh", help="where undo.sh is kept on the phone")
    s.add_argument("--previous-undo", help="an earlier --stash install's undo.sh, to merge")
    s.add_argument("--root", default="", help="tests only: a folder standing in for the phone's /")
    s.add_argument("--stash-dir", default=DEFAULT_STASH)
    s.add_argument("--min-kb", type=int, default=16)
    a = ap.parse_args()
    if a.cmd in ("status-script", "plan"):
        if not a.stash_dir.startswith("/var/") or a.stash_dir.startswith("/var/mobile"):
            sys.exit("stash_plan: the stash folder must be under /var and not under /var/mobile")
    {"list": cmd_list, "status-script": cmd_status_script, "plan": cmd_plan}[a.cmd](a)


if __name__ == "__main__":
    main()
