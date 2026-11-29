#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A small stand-in for Apple's plutil on Linux, covering what the VOT2G scripts use:

  plutil -p FILE                                  print the property list
  plutil -lint FILE                               check that it parses
  plutil -create xml1|binary1 FILE                write an empty dictionary
  plutil -convert xml1|binary1|json FILE [-o OUT] convert in place, or to OUT ("-" for stdout)
  plutil -extract KEYPATH raw|xml1|json [-o OUT] FILE
  plutil -insert|-replace KEYPATH -bool|-integer|-float|-string|-dictionary|-array [VALUE] FILE
  plutil -remove KEYPATH FILE

KEYPATH is dot-separated; array elements are numbers (ProgramArguments.0). The file keeps its
format (binary or XML) when it is changed. scripts/vot2g/build_cctools.sh links it as "plutil".
"""
import json
import plistlib
import sys


def die(msg, code=1):
    sys.stderr.write("plutil: %s\n" % msg)
    sys.exit(code)


def load(path):
    data = sys.stdin.buffer.read() if path == "-" else open(path, "rb").read()
    fmt = plistlib.FMT_BINARY if data[:6] == b"bplist" else plistlib.FMT_XML
    try:
        return plistlib.loads(data), fmt
    except Exception as e:  # plistlib raises several kinds
        die("%s: %s" % (path, e))


def dump(obj, path, fmt):
    data = plistlib.dumps(obj, fmt=fmt, sort_keys=False)
    if path == "-":
        sys.stdout.buffer.write(data)
    else:
        with open(path, "wb") as f:
            f.write(data)


def walk(obj, keypath, create_last=False):
    """(container, last key) for KEYPATH."""
    parts = keypath.split(".")
    cur = obj
    for p in parts[:-1]:
        cur = cur[int(p)] if isinstance(cur, list) else cur[p]
    last = parts[-1]
    return cur, (int(last) if isinstance(cur, list) else last)


def pretty(obj, indent=0):
    pad = "  " * indent
    if isinstance(obj, dict):
        lines = ["{"]
        for k, v in obj.items():
            lines.append("%s  %s => %s" % (pad, json.dumps(k), pretty(v, indent + 1)))
        return "\n".join(lines + [pad + "}"])
    if isinstance(obj, list):
        lines = ["["]
        for i, v in enumerate(obj):
            lines.append("%s  %d => %s" % (pad, i, pretty(v, indent + 1)))
        return "\n".join(lines + [pad + "]"])
    if isinstance(obj, bool):
        return "true" if obj else "false"
    if isinstance(obj, bytes):
        return "{length = %d, bytes = 0x%s}" % (len(obj), obj[:32].hex())
    if isinstance(obj, str):
        return json.dumps(obj)
    return str(obj)


def value(kind, raw):
    if kind == "-bool":
        return raw.strip().lower() in ("yes", "true", "1")
    if kind == "-integer":
        return int(raw)
    if kind == "-float":
        return float(raw)
    if kind == "-string":
        return raw
    if kind == "-dictionary":
        return {}
    if kind == "-array":
        return []
    die("unsupported type %s" % kind)


def main(a):
    if len(a) < 2:
        die(__doc__.strip(), 64)
    cmd = a[0]
    if cmd == "-p":
        obj, _ = load(a[1])
        print(pretty(obj))
    elif cmd == "-lint":
        load(a[1])
        print("%s: OK" % a[1])
    elif cmd == "-create":
        dump({}, a[2], plistlib.FMT_BINARY if a[1] == "binary1" else plistlib.FMT_XML)
    elif cmd == "-convert":
        fmt_name, rest = a[1], a[2:]
        out = None
        if "-o" in rest:
            i = rest.index("-o"); out = rest[i + 1]; rest = rest[:i] + rest[i + 2:]
        src = rest[0]
        obj, _ = load(src)
        if fmt_name == "json":
            text = json.dumps(obj, default=str)
            (sys.stdout.write(text) if out == "-" else open(out or src, "w").write(text))
        else:
            dump(obj, out or src, plistlib.FMT_BINARY if fmt_name == "binary1" else plistlib.FMT_XML)
    elif cmd == "-extract":
        keypath, kind, rest = a[1], a[2], a[3:]
        out = "-"
        if "-o" in rest:
            i = rest.index("-o"); out = rest[i + 1]; rest = rest[:i] + rest[i + 2:]
        obj, _ = load(rest[0])
        try:
            cont, key = walk(obj, keypath)
            v = cont[key]
        except (KeyError, IndexError, TypeError, ValueError):
            die("No value at that key path or invalid key path: %s" % keypath)
        if kind == "raw":
            text = ("true" if v else "false") if isinstance(v, bool) else str(v)
            (sys.stdout.write(text + "\n") if out == "-" else open(out, "w").write(text + "\n"))
        elif kind == "json":
            text = json.dumps(v, default=str)
            (sys.stdout.write(text + "\n") if out == "-" else open(out, "w").write(text + "\n"))
        else:
            dump(v, out, plistlib.FMT_XML)
    elif cmd in ("-insert", "-replace"):
        keypath, kind = a[1], a[2]
        raw = a[3] if kind not in ("-dictionary", "-array") else None
        path = a[-1]
        obj, fmt = load(path)
        cont, key = walk(obj, keypath)
        v = value(kind, raw if raw is not None else "")
        if isinstance(cont, list):
            if cmd == "-insert":
                cont.insert(key, v)
            else:
                cont[key] = v
        else:
            if cmd == "-insert" and key in cont:
                die("Key %s already exists" % keypath)
            cont[key] = v
        dump(obj, path, fmt)
    elif cmd == "-remove":
        obj, fmt = load(a[2])
        cont, key = walk(obj, a[1])
        del cont[key]
        dump(obj, a[2], fmt)
    else:
        die("unsupported command %s" % cmd, 64)


if __name__ == "__main__":
    main(sys.argv[1:])
