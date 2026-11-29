#!/usr/bin/env python3
"""Audit re-decompiled Ghidra C files against fix_decompilation.md acceptance criteria."""

import os
import random
import re
import sys

ROOT = os.environ.get("VO2G_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GHIDRA_DIR = os.path.join(ROOT, "analysis/ghidra")
VOT_BIN = os.path.join(ROOT, "vot/3gs_3.1.3/System/Library/CoreServices/VoiceOverTouch.app/vot")
VOT_HEADER = os.path.join(ROOT, "analysis/headers_3gs/vot.h")

sys.path.insert(0, os.path.join(ROOT, "scripts"))
from macho_objc_dump import MachOImage

PIC_RE = re.compile(
    r"// PIC stats: total=(\d+) resolved=(\d+) sel_in_selrefs=(\d+) sel_outside_selrefs=(\d+) invalid=(\d+) funcs_typed=(\d+)"
)
CALL_RE = re.compile(r"\b(_objc_msgSend(?:Super2?)?(?:_stret)?)\(")
IN_R_RE = re.compile(r"\bin_r\d+\b")
UNAFF_RE = re.compile(r"\bunaff_")
UNDEF4_RE = re.compile(r"\bundefined4\b")
THISCALL_RE = re.compile(r"\b__thiscall\b")
DAT_PLUS_RE = re.compile(r"\bDAT_[0-9a-fA-F]+\s*\+\s*0x[0-9a-fA-F]+\b")
EXTRAOUT_S_RE = re.compile(r"\bextraout_[sd]\d+\b")
LOCAL_STR_ASSIGN_RE = re.compile(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
CAST_PREFIX_RE = re.compile(r"^(?:\([^)]*\)\s*)+")
GHIDRA_WARNING_RE = re.compile(r"/\*\s*WARNING:")
JUMPTABLE_WARNING_RE = re.compile(r"jumptable|jump table", re.IGNORECASE)
UNEXPECTED_SEL_RE = re.compile(r"\bDAT_[0-9a-fA-F]+\b|^0x[0-9a-fA-F]+$|^\d+$")

VARIADIC_SELECTORS = {
    "stringWithFormat:",
    "initWithFormat:",
    "appendFormat:",
    "localizedStringWithFormat:",
    "initWithObjects:",
    "arrayWithObjects:",
    "dictionaryWithObjectsAndKeys:",
    "raise:format:",
    "performSelector:withThreadKey:waitTime:cancelMask:count:objects:",
    "performSelector:onTarget:cancelMask:count:objects:",
    "performSelector:onTarget:count:objects:",
    "postNotification:withObject:...",
}


def extract_balanced_call(text, open_paren_idx):
    """Extract balanced (...) call text starting at '('."""
    depth = 0
    i = open_paren_idx
    in_str = False
    esc = False
    n = len(text)
    while i < n:
        ch = text[i]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    return text[open_paren_idx + 1 : i], text[open_paren_idx : i + 1]
        i += 1
    return text[open_paren_idx + 1 : min(n, open_paren_idx + 240)], text[open_paren_idx : min(n, open_paren_idx + 240)]


def split_top_level_args(arg_text):
    """Split C call arguments on top-level commas."""
    args = []
    cur = []
    depth_p = 0
    depth_b = 0
    in_str = False
    esc = False
    for ch in arg_text:
        if in_str:
            cur.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
            cur.append(ch)
        elif ch == "(":
            depth_p += 1
            cur.append(ch)
        elif ch == ")":
            depth_p = max(0, depth_p - 1)
            cur.append(ch)
        elif ch == "[":
            depth_b += 1
            cur.append(ch)
        elif ch == "]":
            depth_b = max(0, depth_b - 1)
            cur.append(ch)
        elif ch == "," and depth_p == 0 and depth_b == 0:
            args.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if cur or args:
        args.append("".join(cur).strip())
    return args


def strip_c_casts(expr):
    return CAST_PREFIX_RE.sub("", expr.strip()).strip()


def unquote_c_literal(expr):
    cleaned = strip_c_casts(expr)
    m = re.match(r'^"((?:[^"\\]|\\.)*)"$', cleaned)
    if not m:
        return None
    raw = m.group(1)
    try:
        return bytes(raw, "utf-8").decode("unicode_escape")
    except Exception:
        return raw


def split_functions(text):
    """Split a decompiled .c file into per-function blocks anchored at // @addr lines."""
    lines = text.splitlines()
    blocks = []
    cur_header = None
    cur_start = 1
    cur_lines = []
    for idx, line in enumerate(lines, 1):
        if line.startswith("// @addr "):
            if cur_header is not None:
                blocks.append((cur_header, cur_start, cur_lines))
            cur_header = line
            cur_start = idx
            cur_lines = [line]
        else:
            if cur_header is not None:
                cur_lines.append(line)
    if cur_header is not None:
        blocks.append((cur_header, cur_start, cur_lines))
    return blocks


def load_vot_selrefs():
    im = MachOImage(VOT_BIN)
    sels = set()
    sec = im.sections.get(("__DATA", "__objc_selrefs"))
    if sec:
        addr = sec["addr"]
        end = addr + sec["size"]
        for va in range(addr, end, 4):
            ptr = im.read_u32_va(va)
            if ptr:
                s = im.read_cstring_va(ptr, max_len=256)
                if s:
                    sels.add(s)
    im.close()
    return sels


def load_header_selectors(header_path):
    """Extract selector strings declared in an ObjC header dump."""
    sels = set()
    with open(header_path, "r", errors="replace") as f:
        for line in f:
            s = line.split("//", 1)[0].strip()
            if not (s.startswith("- (") or s.startswith("+ (") or s.startswith("-(") or s.startswith("+(")):
                continue
            if not s.endswith(";"):
                continue
            i = s.find("(")
            if i == -1:
                continue
            depth = 0
            end_ret = -1
            while i < len(s):
                if s[i] == "(":
                    depth += 1
                elif s[i] == ")":
                    depth -= 1
                    if depth == 0:
                        end_ret = i
                        break
                i += 1
            if end_ret == -1:
                continue
            sig = s[end_ret + 1 : -1].strip()
            if not sig:
                continue
            if " " not in sig and "\t" not in sig:
                sels.add(sig)
            elif ":" not in sig:
                sels.add(sig.split()[0])
            else:
                parts = re.findall(r"([A-Za-z0-9_]+):", sig)
                if parts:
                    sels.add("".join(p + ":" for p in parts))
    return sels


def analyze_file(path):
    with open(path, "r", errors="replace") as f:
        text = f.read()

    pic = {"total": 0, "resolved": 0, "sel_in": 0, "sel_out": 0, "invalid": 0, "funcs_typed": 0}
    m = PIC_RE.search(text[:500])
    if m:
        pic = {
            "total": int(m.group(1)),
            "resolved": int(m.group(2)),
            "sel_in": int(m.group(3)),
            "sel_out": int(m.group(4)),
            "invalid": int(m.group(5)),
            "funcs_typed": int(m.group(6)),
        }

    blocks = split_functions(text)
    msg_total = 0
    msg_inline_quoted = 0
    msg_local_resolved = 0
    msg_dynamic = 0
    msg_dynamic_var = 0
    msg_dynamic_unexpected = 0
    dynamic_samples = []
    vot_call_sites = []

    for header, start_line, flines in blocks:
        ftext = "\n".join(flines)
        # Collect string literal assignments in this function (e.g. spilled local_134 = "length";)
        local_str_vars = {}
        for lm in LOCAL_STR_ASSIGN_RE.finditer(ftext):
            vname = lm.group(1)
            val = unquote_c_literal('"' + lm.group(2) + '"')
            if val is not None:
                local_str_vars[vname] = val

        for cm in CALL_RE.finditer(ftext):
            fn_name = cm.group(1)
            sel_idx = 2 if "_stret" in fn_name else 1
            arg_text, raw_parens = extract_balanced_call(ftext, cm.end() - 1)
            args = split_top_level_args(arg_text)
            msg_total += 1
            if len(args) <= sel_idx:
                msg_dynamic += 1
                msg_dynamic_var += 1
                continue
            sel_arg = strip_c_casts(args[sel_idx])
            lit = unquote_c_literal(sel_arg)
            line_offset = ftext[: cm.start()].count("\n")
            if lit is not None:
                msg_inline_quoted += 1
                vot_call_sites.append(
                    {
                        "line": start_line + line_offset,
                        "func": header.replace("// @addr ", ""),
                        "callee": fn_name,
                        "sel": lit,
                        "extra_args": len(args) - (sel_idx + 1),
                        "call": fn_name + raw_parens.replace("\n", " "),
                    }
                )
            elif sel_arg in local_str_vars:
                msg_local_resolved += 1
                vot_call_sites.append(
                    {
                        "line": start_line + line_offset,
                        "func": header.replace("// @addr ", ""),
                        "callee": fn_name,
                        "sel": local_str_vars[sel_arg],
                        "extra_args": len(args) - (sel_idx + 1),
                        "call": fn_name + raw_parens.replace("\n", " "),
                    }
                )
            else:
                msg_dynamic += 1
                is_unexpected = bool(UNEXPECTED_SEL_RE.search(sel_arg))
                if is_unexpected:
                    msg_dynamic_unexpected += 1
                else:
                    msg_dynamic_var += 1
                if is_unexpected or len(dynamic_samples) < 8:
                    dynamic_samples.append(
                        {
                            "line": start_line + line_offset,
                            "func": header.replace("// @addr ", ""),
                            "sel_expr": sel_arg,
                            "unexpected": is_unexpected,
                            "call": fn_name + raw_parens.replace("\n", " "),
                        }
                    )

    warning_lines = [l.strip() for l in text.splitlines() if GHIDRA_WARNING_RE.search(l)]
    jumptable_lines = [l for l in warning_lines if JUMPTABLE_WARNING_RE.search(l)]

    # Also capture functions with in_r* or unaff_*
    in_r_unaff_funcs = []
    for header, start_line, flines in blocks:
        ftext = "\n".join(flines)
        in_r_cnt = len(IN_R_RE.findall(ftext))
        unaff_cnt = len(UNAFF_RE.findall(ftext))
        if in_r_cnt or unaff_cnt:
            sig = ""
            for l in flines[1:12]:
                if l and not l.startswith("/*") and not l.startswith(" ") and not l.startswith("{"):
                    sig = l
                    break
            matched_lines = [
                f"    L{start_line + idx}: {l}"
                for idx, l in enumerate(flines)
                if IN_R_RE.search(l) or UNAFF_RE.search(l)
            ]
            in_r_unaff_funcs.append(
                {
                    "header": header,
                    "line": start_line,
                    "sig": sig,
                    "in_r": in_r_cnt,
                    "unaff": unaff_cnt,
                    "matched_lines": matched_lines[:20],
                }
            )

    return {
        "pic": pic,
        "funcs": len(blocks),
        "msg_total": msg_total,
        "msg_inline": msg_inline_quoted,
        "msg_local": msg_local_resolved,
        "msg_dynamic": msg_dynamic,
        "msg_dynamic_var": msg_dynamic_var,
        "msg_dynamic_unexpected": msg_dynamic_unexpected,
        "dynamic_samples": dynamic_samples,
        "warnings": len(warning_lines),
        "jumptable_warnings": len(jumptable_lines),
        "in_r": len(IN_R_RE.findall(text)),
        "unaff": len(UNAFF_RE.findall(text)),
        "undefined4": len(UNDEF4_RE.findall(text)),
        "__thiscall": len(THISCALL_RE.findall(text)),
        "dat_plus": len(DAT_PLUS_RE.findall(text)),
        "extraout_s": len(EXTRAOUT_S_RE.findall(text)),
        "in_r_unaff_funcs": in_r_unaff_funcs,
        "call_sites": vot_call_sites,
    }


def main():
    c_files = []
    for grp in ("core", "axbundles_tierA", "axbundles_tierB"):
        gdir = os.path.join(GHIDRA_DIR, grp)
        if not os.path.isdir(gdir):
            continue
        for fn in sorted(os.listdir(gdir)):
            if fn.endswith(".c"):
                c_files.append((grp, fn, os.path.join(gdir, fn)))

    totals = {
        "files": len(c_files),
        "funcs": 0,
        "pic_total": 0,
        "pic_resolved": 0,
        "pic_sel_in": 0,
        "pic_sel_out": 0,
        "pic_invalid": 0,
        "funcs_typed": 0,
        "msg_total": 0,
        "msg_inline": 0,
        "msg_local": 0,
        "msg_dynamic": 0,
        "msg_dynamic_var": 0,
        "msg_dynamic_unexpected": 0,
        "warnings": 0,
        "jumptable_warnings": 0,
        "in_r": 0,
        "unaff": 0,
        "undefined4": 0,
        "__thiscall": 0,
        "dat_plus": 0,
        "extraout_s": 0,
    }

    per_file = []
    all_dynamic_samples = []
    mapkit_jt = None
    in_r_report_lines = [
        "================================================================================",
        "REMAINING in_r* / unaff_* FUNCTIONS ACROSS ALL DECOMPILED BINARIES",
        "================================================================================",
        "",
    ]
    vot_stats = None

    for grp, fn, path in c_files:
        st = analyze_file(path)
        per_file.append((grp, fn, st))
        if grp == "core" and fn == "vot.c":
            vot_stats = st
        if grp == "axbundles_tierB" and fn == "MapKitFramework.c":
            mapkit_jt = st["jumptable_warnings"]
        for ds in st["dynamic_samples"]:
            all_dynamic_samples.append((grp, fn, ds))
        totals["funcs"] += st["funcs"]
        totals["pic_total"] += st["pic"]["total"]
        totals["pic_resolved"] += st["pic"]["resolved"]
        totals["pic_sel_in"] += st["pic"]["sel_in"]
        totals["pic_sel_out"] += st["pic"]["sel_out"]
        totals["pic_invalid"] += st["pic"]["invalid"]
        totals["funcs_typed"] += st["pic"]["funcs_typed"]
        totals["msg_total"] += st["msg_total"]
        totals["msg_inline"] += st["msg_inline"]
        totals["msg_local"] += st["msg_local"]
        totals["msg_dynamic"] += st["msg_dynamic"]
        totals["msg_dynamic_var"] += st["msg_dynamic_var"]
        totals["msg_dynamic_unexpected"] += st["msg_dynamic_unexpected"]
        totals["warnings"] += st["warnings"]
        totals["jumptable_warnings"] += st["jumptable_warnings"]
        totals["in_r"] += st["in_r"]
        totals["unaff"] += st["unaff"]
        totals["undefined4"] += st["undefined4"]
        totals["__thiscall"] += st["__thiscall"]
        totals["dat_plus"] += st["dat_plus"]
        totals["extraout_s"] += st["extraout_s"]

        if st["in_r_unaff_funcs"]:
            in_r_report_lines.append(
                f"--- {grp}/{fn} (in_r={st['in_r']}, unaff={st['unaff']}, functions={len(st['in_r_unaff_funcs'])}) ---"
            )
            for info in st["in_r_unaff_funcs"]:
                in_r_report_lines.append(
                    f"  L{info['line']} {info['header']} | in_r={info['in_r']} unaff={info['unaff']} | {info['sig']}"
                )
                in_r_report_lines.extend(info["matched_lines"])
            in_r_report_lines.append("")

    # 20 random call-site spot check on vot.c
    vot_selrefs = load_vot_selrefs()
    vot_header_sels = load_header_selectors(VOT_HEADER)
    all_header_sels = set(vot_header_sels)
    hdir = os.path.dirname(VOT_HEADER)
    for hfn in sorted(os.listdir(hdir)):
        if hfn.endswith(".h"):
            all_header_sels.update(load_header_selectors(os.path.join(hdir, hfn)))
    spot_checks = []
    if vot_stats and vot_stats["call_sites"]:
        rng = random.Random(20261122)
        sample_size = min(20, len(vot_stats["call_sites"]))
        sampled = sorted(rng.sample(vot_stats["call_sites"], sample_size), key=lambda x: x["line"])
        for s in sampled:
            sel = s["sel"]
            in_selrefs = sel in vot_selrefs
            in_vot_h = sel in vot_header_sels
            in_any_h = sel in all_header_sels
            colons = sel.count(":")
            is_variadic = sel in VARIADIC_SELECTORS
            arg_ok = (s["extra_args"] >= colons) if is_variadic else (s["extra_args"] == colons)
            # Multi-word AAPCS struct/64-bit parameters (e.g., NSRange) expand to 2+ 32-bit GPR args in varargs _objc_msgSend
            is_known_multiword = (not arg_ok) and sel == "rangeOfCharacterFromSet:options:range:" and s["extra_args"] == 4
            spot_checks.append(
                {
                    **s,
                    "in_selrefs": in_selrefs,
                    "in_vot_h": in_vot_h,
                    "in_any_h": in_any_h,
                    "colons": colons,
                    "is_variadic": is_variadic,
                    "is_known_multiword": is_known_multiword,
                    "arg_ok": arg_ok,
                }
            )

    inline_pct = 100.0 * totals["msg_inline"] / max(1, totals["msg_total"])
    static_resolved = totals["msg_inline"] + totals["msg_local"]
    static_pct = 100.0 * static_resolved / max(1, totals["msg_total"])

    rep = [
        "================================================================================",
        "GHIDRA DECOMPILATION FIX - ACCEPTANCE AUDIT REPORT",
        "================================================================================",
        f"Files audited:               {totals['files']} (expected 49)",
        f"Total functions:             {totals['funcs']}",
        f"Total ObjC methods typed:    {totals['funcs_typed']}",
        "",
        "BEFORE vs AFTER (Baseline from fix_decompilation.md):",
        f"  objc_msgSend* resolution:  Before ~51.7% (~4,632 / 8,964), ~45 wrong",
        f"                             After inline quoted: {totals['msg_inline']} / {totals['msg_total']} ({inline_pct:.2f}%)",
        f"                             After +spilled local: {static_resolved} / {totals['msg_total']} ({static_pct:.2f}%)",
        f"                             Remaining dynamic/indirect: {totals['msg_dynamic']} (var_expr={totals['msg_dynamic_var']}, unexpected_dat_or_hex={totals['msg_dynamic_unexpected']})",
        f"  PIC pairs resolved:        {totals['pic_resolved']} / {totals['pic_total']} ({100.0 * totals['pic_resolved'] / max(1, totals['pic_total']):.2f}%)",
        f"  sel_in_selrefs:            {totals['pic_sel_in']}",
        f"  sel_outside_selrefs:       {totals['pic_sel_out']} (target: 0)",
        f"  pic_invalid:               {totals['pic_invalid']} (target: 0)",
        f"  undefined4 tokens:         Before 8,368 -> After {totals['undefined4']}",
        f"  in_r* tokens:              Before 173   -> After {totals['in_r']}",
        f"  unaff_* tokens:            Before 368   -> After {totals['unaff']}",
        f"  __thiscall tokens:         After {totals['__thiscall']}",
        f"  DAT_xxxx + 0x remaining:   After {totals['dat_plus']}",
        f"  extraout_s*/d* tokens:     After {totals['extraout_s']}",
        f"  Ghidra WARNING comments:   total={totals['warnings']}, jumptable={totals['jumptable_warnings']} (MapKitFramework.c jumptable={mapkit_jt})",
        "",
        "PER-FILE SUMMARY:",
    ]

    for grp, fn, st in per_file:
        p = st["pic"]
        st_res = st["msg_inline"] + st["msg_local"]
        pct = 100.0 * st_res / max(1, st["msg_total"])
        in_pct = 100.0 * st["msg_inline"] / max(1, st["msg_total"])
        rep.append(
            f"  {grp:15s} {fn:35s} funcs={st['funcs']:4d} pic={p['resolved']:4d}/{p['total']:4d} "
            f"sel_out={p['sel_out']} inv={p['invalid']} msg={st_res:4d}/{st['msg_total']:4d} "
            f"({pct:6.2f}%, inline={in_pct:6.2f}%) in_r={st['in_r']:2d} unaff={st['unaff']:3d} "
            f"undef4={st['undefined4']:4d} dat+={st['dat_plus']}"
        )

    # Prefer unexpected dynamic expressions first, then up to 15 total samples
    all_dynamic_samples.sort(key=lambda item: (0 if item[2]["unexpected"] else 1, item[0], item[1], item[2]["line"]))
    rep.extend([
        "",
        "SAMPLE REMAINING DYNAMIC / INDIRECT objc_msgSend* SELECTOR EXPRESSIONS (up to 15):",
    ])
    for grp, fn, ds in all_dynamic_samples[:15]:
        tag = "UNEXPECTED" if ds["unexpected"] else "VAR"
        rep.append(
            f"  [{tag}] {grp}/{fn}:L{ds['line']} ({ds['func']}) sel={ds['sel_expr']} | {ds['call'][:120]}"
        )

    rep.extend([
        "",
        "20-CALL-SITE RANDOM SPOT CHECK ON core/vot.c (seed=20261122):",
        f"  vot.c __objc_selrefs loaded: {len(vot_selrefs)} unique selectors",
        f"  vot.h declarations loaded:   {len(vot_header_sels)} unique selectors ({len(all_header_sels)} across all headers_3gs/*.h)",
        f"  Spot checks passed (in __objc_selrefs & exact 1:1 colon/arg count): "
        f"{sum(1 for x in spot_checks if x['in_selrefs'] and x['arg_ok'])}/{len(spot_checks)}",
        f"  Spot checks passed incl. verified 8-byte NSRange arg expansion:     "
        f"{sum(1 for x in spot_checks if x['in_selrefs'] and (x['arg_ok'] or x['is_known_multiword']))}/{len(spot_checks)}",
        f"  Declared in vot.h / headers_3gs: {sum(1 for x in spot_checks if x['in_vot_h'])}/{len(spot_checks)} vot.h, "
        f"{sum(1 for x in spot_checks if x['in_any_h'])}/{len(spot_checks)} headers_3gs (rest target Foundation/UIKit classes)",
        "",
    ])
    for idx, x in enumerate(spot_checks, 1):
        status = "PASS" if (x["in_selrefs"] and (x["arg_ok"] or x["is_known_multiword"])) else "CHECK"
        note = " (8-byte NSRange=2 regs)" if x["is_known_multiword"] else (" (variadic)" if x["is_variadic"] else "")
        rep.append(
            f"  [{status}] #{idx:2d} L{x['line']:5d} ({x['func']}) sel=\"{x['sel']}\" "
            f"selrefs={x['in_selrefs']} vot_h={x['in_vot_h']} hdrs={x['in_any_h']} colons={x['colons']} args={x['extra_args']}{note}"
        )
        rep.append(f"         {x['call'][:140]}")

    rep_path = os.path.join(GHIDRA_DIR, "ACCEPTANCE_REPORT.txt")
    in_r_path = os.path.join(GHIDRA_DIR, "IN_R_UNAFF_REPORT.txt")
    with open(rep_path, "w") as f:
        f.write("\n".join(rep) + "\n")
    with open(in_r_path, "w") as f:
        f.write("\n".join(in_r_report_lines) + "\n")

    print(f"Wrote {rep_path}")
    print(f"Wrote {in_r_path}")
    print(f"Summary: files={totals['files']} funcs={totals['funcs']} msg={static_resolved}/{totals['msg_total']} ({static_pct:.2f}%, inline={inline_pct:.2f}%) sel_outside={totals['pic_sel_out']} pic_invalid={totals['pic_invalid']} in_r={totals['in_r']} unaff={totals['unaff']} undef4={totals['undefined4']}")


if __name__ == "__main__":
    main()
