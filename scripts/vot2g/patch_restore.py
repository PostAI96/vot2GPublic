#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Add (or check, or remove) the VOT2G --vot2g hooks in a Legacy iOS Kit restore.sh.

  patch_restore.py <restore.sh>            patch in place (idempotent: an already patched file is left alone)
  patch_restore.py --check <restore.sh>    exit 0 if fully patched, 1 if not patched, 2 if partly patched
  patch_restore.py --unpatch <restore.sh>  remove the hooks again (back to Legacy iOS Kit's own file)
  patch_restore.py --stdout <restore.sh>   print the patched file instead of writing it

The hooks themselves live in scripts/vot2g/restore_hooks.sh (sourced by restore.sh). This script
adds only a source line, the --vot2g option, its help line and seven one-line hook calls, each
tagged "# VOT2G-HOOK:<id>" (the help line, inside restore.sh's help text, is matched by its text). Every insertion point is found by an exact line of Legacy iOS Kit's
restore.sh inside a named function; if Legacy iOS Kit changes one of those lines, the patch stops
and names the line rather than guessing.
"""

import os
import re
import sys

TAG = "# VOT2G-HOOK:"
IDS = ["source", "help", "arg", "stash", "prefs", "name", "prepare", "check", "verify"]
PREPARE_ORIG = '    ExtraArgs+=" -S $system_partition_add"'
HELP_LINE = "    --vot2g                   Add the VOT2G VoiceOver payload (iPhone1,1 3.1.3 with jailbreak; VOT2G overlay)"

LINES = {
    "source": [
        '# VOT2G overlay: --vot2g (scripts/vot2g/restore_hooks.sh; added by scripts/vot2g/patch_restore.py)  ' + TAG + "source",
        'vot2g_hooks="$(dirname "$0")/scripts/vot2g/restore_hooks.sh"; [[ -s "$vot2g_hooks" ]] && source "$vot2g_hooks"  ' + TAG + "source",
    ],
    # The help line sits inside restore.sh's help text, so it carries no tag; it is found by its text.
    "help": [HELP_LINE],
    "arg": [
        '        "--vot2g"           ) ipsw_vot2g=1; declare -F vot2g_applies >/dev/null || { echo "[Error] --vot2g needs the VOT2G overlay (scripts/vot2g/restore_hooks.sh): run the VOT2G bootstrap"; exit 1; };;  ' + TAG + "arg",
    ],
    "stash": [
        "        declare -F vot2g_hook_stash_note >/dev/null && vot2g_hook_stash_note  " + TAG + "stash",
    ],
    "prefs": [
        "    declare -F vot2g_hook_preferences >/dev/null && vot2g_hook_preferences  " + TAG + "prefs",
    ],
    "name": [
        "    declare -F vot2g_hook_custom_name >/dev/null && vot2g_hook_custom_name  " + TAG + "name",
    ],
    "prepare": [
        '    if declare -F vot2g_hook_prepare >/dev/null; then vot2g_hook_prepare; else ExtraArgs+=" -S $system_partition_add"; fi  ' + TAG + "prepare",
    ],
    "check": [
        "    declare -F vot2g_hook_check >/dev/null && vot2g_hook_check  " + TAG + "check",
    ],
    # Right after the ipsw tool: on 4.2.1, checks the lockdownd in the IPSW it made.
    "verify": [
        "    declare -F vot2g_hook_verify >/dev/null && vot2g_hook_verify  " + TAG + "verify",
    ],
}


class PatchError(Exception):
    pass


def func_range(lines, name):
    start = None
    for i, l in enumerate(lines):
        if l.startswith(name + "() {"):
            start = i
            break
    if start is None:
        raise PatchError("function %s() not found" % name)
    for j in range(start + 1, len(lines)):
        if lines[j] == "}":
            return start, j
    raise PatchError("end of function %s() not found" % name)


def find(lines, lo, hi, pred, what):
    for i in range(lo, hi):
        if pred(lines[i]):
            return i
    raise PatchError("line not found: %s (Legacy iOS Kit's restore.sh changed; update scripts/vot2g/patch_restore.py)" % what)


def present(lines):
    have = set()
    for l in lines:
        if l == HELP_LINE:
            have.add("help")
            continue
        k = l.rfind(TAG)
        if k >= 0:
            have.add(l[k + len(TAG):].strip())
    return have


def patch(lines):
    if any(l.startswith("vot2g_partition_add=") for l in lines):
        raise PatchError("this restore.sh has the older inline VOT2G changes (vot2g_partition_add, from the "
                         "vot2g-ipsw branch); take Legacy iOS Kit's own restore.sh and patch that instead")
    if any(re.search(r'"--vot2g"\s*\)', l) and TAG not in l for l in lines):
        raise PatchError("this restore.sh already handles --vot2g some other way; not patching it")
    out = list(lines)
    # Work from the bottom of the file up, so earlier indexes stay valid.
    plan = []

    i = find(out, 0, len(out), lambda l: re.match(r'^\s*"--skip-first"\s*\)', l) is not None,
             '"--skip-first" ) in the option loop')
    plan.append((i + 1, "arg", None))

    lo, hi = func_range(out, "ipsw_custom_set")
    i = find(out, lo, hi - 2, lambda l: l == "    if [[ $ipsw_verbose == 1 ]]; then", "ipsw_custom_set: if [[ $ipsw_verbose == 1 ]]")
    if out[i + 1].strip() != 'ipsw_custom+="V"' or out[i + 2] != "    fi":
        raise PatchError('ipsw_custom_set: expected ipsw_custom+="V" / fi after the verbose check')
    plan.append((i + 3, "name", None))

    lo, hi = func_range(out, "ipsw_prepare_jailbreak")
    i = find(out, lo, hi, lambda l: l.startswith('    "$dir/ipsw" "$ipsw_path.ipsw" temp.ipsw $ExtraArgs'),
             'ipsw_prepare_jailbreak: "$dir/ipsw" "$ipsw_path.ipsw" temp.ipsw $ExtraArgs ...')
    plan.append((i, "check", None))
    plan.append((i + 1, "verify", None))
    i = find(out, lo, hi, lambda l: l == PREPARE_ORIG, "ipsw_prepare_jailbreak: " + PREPARE_ORIG.strip())
    plan.append((i, "prepare", "replace"))

    lo, hi = func_range(out, "ipsw_preference_set")
    i = find(out, lo, hi, lambda l: "already expanded by $system_partition_add MB" in l,
             'ipsw_preference_set: print "* Not recommended, as the system partition is already expanded by ..."')
    plan.append((i + 1, "stash", None))
    if out[hi - 1].strip() != "ipsw_custom_set":
        raise PatchError("ipsw_preference_set: expected it to end with ipsw_custom_set")
    plan.append((hi - 1, "prefs", None))

    lo, hi = func_range(out, "display_help")
    i = find(out, lo, hi, lambda l: re.match(r"^\s*--skip-first\s", l) is not None, "display_help: --skip-first")
    plan.append((i + 1, "help", None))

    i = find(out, 0, 200, lambda l: l.startswith("system_partition_add="), "system_partition_add= near the top")
    plan.append((i + 1, "source", None))

    for idx, hid, how in sorted(plan, key=lambda p: p[0], reverse=True):
        if how == "replace":
            out[idx:idx + 1] = LINES[hid]
        else:
            out[idx:idx] = LINES[hid]
    return out


def unpatch(lines):
    out = []
    for l in lines:
        if TAG + "prepare" in l:
            out.append(PREPARE_ORIG)
        elif TAG in l or l == HELP_LINE:
            continue
        else:
            out.append(l)
    return out


def main(argv):
    mode = "patch"
    args = []
    for a in argv[1:]:
        if a in ("--check", "--unpatch", "--stdout"):
            mode = a[2:]
        elif a in ("-h", "--help"):
            print(__doc__)
            return 0
        else:
            args.append(a)
    if len(args) != 1:
        print(__doc__, file=sys.stderr)
        return 64
    path = args[0]
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        text = f.read()
    trailing_nl = text.endswith("\n")
    lines = text.split("\n")
    if trailing_nl:
        lines = lines[:-1]
    have = present(lines)
    if mode == "check":
        if have >= set(IDS):
            print("%s: VOT2G hooks present (%s)" % (path, ", ".join(IDS)))
            return 0
        if not have:
            print("%s: not patched for VOT2G" % path)
            return 1
        print("%s: partly patched for VOT2G; missing: %s" % (path, ", ".join(i for i in IDS if i not in have)))
        return 2
    if mode == "unpatch":
        new = unpatch(lines)
    else:
        if have >= set(IDS):
            if mode == "stdout":
                sys.stdout.write("\n".join(lines) + ("\n" if trailing_nl else ""))
            else:
                print("%s: already patched for VOT2G" % path)
            return 0
        if have:
            lines = unpatch(lines)
        try:
            new = patch(lines)
        except PatchError as e:
            print("patch_restore.py: %s: %s" % (path, e), file=sys.stderr)
            return 3
    data = "\n".join(new) + ("\n" if trailing_nl else "")
    if mode == "stdout":
        sys.stdout.write(data)
        return 0
    tmp = path + ".vot2g-tmp"
    with open(tmp, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write(data)
    os.chmod(tmp, os.stat(path).st_mode)
    os.replace(tmp, path)
    print("%s: %s" % (path, "VOT2G hooks removed" if mode == "unpatch" else "VOT2G hooks added (%s)" % ", ".join(IDS)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
