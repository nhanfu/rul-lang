#!/usr/bin/env python3
"""Translates the scalar subset of a .rul text (the output of `rux`) to C, to measure what the IR of a
program costs once an optimising compiler generates the code. This is a measuring tool, not a backend:
it covers what the programs in examples/ftlc use and stops at anything else.

usage: rul2c.py [--no-checks] [--noinline] < prog.rul > prog.c
  checks (default): the run-time checks of the x64 backend (bounds 71, loop bound 70, division 72,
  call depth 75) stay in the C code. --no-checks drops them. --noinline keeps every call a call.
"""
import re, sys


def c_name(t):
    return "f_" + re.sub(r"[^A-Za-z0-9_]", "_", t)


def val(t):
    if t.startswith("$"):
        return "v_" + t[1:]
    if t.startswith("%"):
        return ("p" if t[1:].isdigit() else "l_") + t[1:]
    if re.match(r"-?(0x[0-9a-fA-F]+|\d+)$", t):
        return f"INT64_C({t})" if t != "-9223372036854775808" else "INT64_MIN"
    return "K_" + t


def main():
    checks = "--no-checks" not in sys.argv
    noinline = "--noinline" in sys.argv
    lines = [l.strip() for l in sys.stdin.read().split("\n")]
    consts, regions, datas, bounds, funcs = [], {}, {}, {}, []
    cur, depth, i = None, 0, 0
    while i < len(lines):
        l = lines[i]
        i += 1
        if not l or l.startswith("#"):
            continue
        w = l.split()
        if w[0] == "const":
            consts.append((w[1], l.split("=", 1)[1].strip()))
        elif w[0] == "proof":
            kv = dict(x.split("=", 1) for x in w[2:] if "=" in x)
            if kv.get("rule") == "region_decl":
                regions[int(kv["target"])] = (kv["witness"].split(":")[0], int(kv["hi"]))
            elif kv.get("rule") == "loop_bound":
                bounds[int(w[1]) + len(datas)] = int(kv["hi"])  # each data segment takes one index of the proof table
        elif w[0] == "data" and w[1] == "seg":
            body = []
            while lines[i] != "}":
                body.append(lines[i])
                i += 1
            i += 1
            m = re.match(r'\w+ = hex "([0-9a-f]*)"$', body[0])
            if not m or len(body) != 1:
                sys.exit("rul2c: only one hex item per data segment")
            datas[int(w[2])] = bytes.fromhex(m.group(1))
        elif w[0] in ("cap", "export", "func_region_effect", "output"):
            continue
        elif w[0] == "Func" or (len(w) > 2 and w[2] == "Func"):
            name = w[1] if w[0] == "Func" else "main"
            entry = w[0] != "Func"
            cur = {"name": name.split("/")[0] + ("_" + name.split("/")[1] if "/" in name else ""),
                   "body": [], "vars": set(), "params": set(), "entry": entry, "frames": [], "n": 0}
            funcs.append(cur)
        elif cur is None:
            sys.exit(f"rul2c: unknown top line: {l}")
        else:
            stmt(l, cur, bounds, regions, checks)
    out = ["#include <stdint.h>", "#include <stdlib.h>", "#include <unistd.h>"]
    values = {}
    for n, v in consts:
        if not re.fullmatch(r"[-+*() 0-9A-Za-z_]+", v):
            sys.exit(f"rul2c: constant {n} = {v}")
        values[n] = eval(v, {"__builtins__": {}}, values)
        out.append(f"#define K_{n} (int64_t)UINT64_C({values[n] & (2**64 - 1)})")
    for s, (ty, n) in sorted(regions.items()):
        out.append(f"static {'uint8_t' if ty == 'u8' else 'int64_t'} r{s}[{max(n, 1)}];")
    for s, b in sorted(datas.items()):
        out.append(f"static const uint8_t d{s}[{len(b)}] = {{{','.join(map(str, b))}}};")
    out.append("static int depth;")
    attr = "__attribute__((noinline)) " if noinline else ""
    sigs = []
    for f in funcs:
        ps = sorted(f["params"], key=lambda p: int(p[1:]))
        n = (max(int(p[1:]) for p in ps) + 1) if ps else 0
        f["n"] = max(f["n"], n)
    arity = {}
    for f in funcs:
        for t in f["body"]:
            for m in re.finditer(r"(f_\w+)\(([^()]*)\)/\*call\*/", t):
                arity[m.group(1)] = len([a for a in m.group(2).split(",") if a.strip()])
    for f in funcs:
        cn = c_name(f["name"])
        f["sig"] = f"static {attr}int64_t {cn}({', '.join(f'int64_t p{k}' for k in range(max(f['n'], arity.get(cn, 0)))) or 'void'})"
        sigs.append(f["sig"] + ";")
    out += sigs
    for f in funcs:
        out.append(f["sig"] + " {")
        if f["vars"]:
            out.append("  int64_t " + ", ".join(sorted(f["vars"])) + ";")
        if checks:
            out.append("  if (++depth > 4096) exit(75);")
        out += ["  " + t for t in f["body"]]
        out.append("}")
    entry = next(f for f in funcs if f["entry"])
    out.append(f"int main(void) {{ return (int){c_name(entry['name'])}(); }}")
    print("\n".join(out))


def stmt(l, f, bounds, regions, checks):
    b, fr = f["body"], f["frames"]
    w = l.split()

    def v(t):
        r = val(t)
        if r[0] == "p" and r[1:].isdigit():
            f["params"].add(r)
            f["n"] = max(f["n"], int(r[1:]) + 1)
        elif r.startswith(("v_", "l_")):
            f["vars"].add(r)
        return r

    if w[0] == "local":
        v(w[1])
        return
    dst = None
    if len(w) > 2 and w[1] == "=":
        dst, w = w[0], w[2:]
    op, a = w[0], w[1:]

    def put(e):
        b.append(f"{v(dst)} = {e};" if dst and dst != "_" else f"{e};")

    u = lambda t: f"(uint64_t){v(t)}"
    if op == "Block":
        fr.append(["block", len(b), f"L{len(b)}"])
    elif op == "Loop":
        lab = f"L{len(b)}"
        kv = dict(x.split("=") for x in a if "=" in x)
        if checks and int(kv.get("proof", -1)) in bounds:
            f["vars"].add(f"c_{lab}")
            b.append(f"c_{lab} = 0;")
        b.append(f"{lab}_top:;")
        if checks and int(kv.get("proof", -1)) in bounds:
            b.append(f"if (++c_{lab} > {bounds[int(kv['proof'])] + 1}) exit(70);")
        fr.append(["loop", len(b), lab])
    elif op == "If":
        b.append(f"if ({v(a[0])}) {{")
        fr.append(["if", len(b), f"L{len(b)}"])
    elif op == "Else":
        b.append("} else {")
    elif op == "End":
        if fr:
            kind, _, lab = fr.pop()
            if kind == "if":
                b.append("}")
            if kind != "loop":
                b.append(f"{lab}_end:;")
        else:
            if checks:
                b.append("--depth;")
            b.append(f"return {v(a[0]) if a else 0};")
    elif op in ("Br", "BrIf"):
        d = int(a[-1])
        kind, _, lab = fr[-1 - d]
        g = f"goto {lab}_{'top' if kind == 'loop' else 'end'};"
        b.append(g if op == "Br" else f"if ({v(a[0])}) {g}")
    elif op == "Return":
        if checks:
            b.append("--depth;")
        b.append(f"return {v(a[0]) if a else 0};")
    elif op == "Call":
        m = re.match(r"Call ([^()]+)\((.*)\)$", " ".join(w))
        args = [v(x.strip()) for x in m.group(2).split(",") if x.strip()]
        name = m.group(1)
        name = name.split("/")[0] + ("_" + name.split("/")[1] if "/" in name else "")
        put(f"{c_name(name)}({', '.join(args)})/*call*/")
    elif op in ("RegionLoad", "RegionStore"):
        slot, ix = int(a[1]), v(a[2])
        if checks:
            b.append(f"if ((uint64_t){ix} >= {regions[slot][1]}u) exit(71);")
        if op == "RegionLoad":
            put(f"r{slot}[{ix}]")
        else:
            b.append(f"r{slot}[{ix}] = {v(a[3])};")
    elif op == "ConstDataLoad":
        put(f"d{int(a[1])}[{v(a[2])}]")
    elif op == "Cast":
        put(f"(uint8_t){v(a[1])}" if len(a) == 2 and a[0] == "u8x1" else v(a[-1]))
    elif op in ("Add", "Sub", "Mul", "BitAnd", "BitOr", "BitXor", "MaskAnd", "MaskOr"):
        s = {"Add": "+", "Sub": "-", "Mul": "*", "BitAnd": "&", "BitOr": "|", "BitXor": "^", "MaskAnd": "&", "MaskOr": "|"}[op]
        put(f"(int64_t)({u(a[0])} {s} {u(a[1])})")
    elif op == "Shl":
        put(f"(int64_t)({u(a[0])} << ({v(a[1])} & 63))")
    elif op == "ShrU":
        put(f"(int64_t)({u(a[0])} >> ({v(a[1])} & 63))")
    elif op == "ShrS":
        put(f"({v(a[0])} >> ({v(a[1])} & 63))")
    elif op in ("Div", "Rem"):
        if checks:
            b.append(f"if ({v(a[1])} == 0 || ({v(a[1])} == -1 && {v(a[0])} == INT64_MIN)) exit(72);")
        put(f"{v(a[0])} {'/' if op == 'Div' else '%'} {v(a[1])}")
    elif op in ("CmpLt", "CmpEq"):
        put(f"{v(a[0])} {'<' if op == 'CmpLt' else '=='} {v(a[1])}")
    elif op == "CmpLtU":
        put(f"{u(a[0])} < {u(a[1])}")
    elif op == "MaskNot":
        put(f"{v(a[0])} ^ 1")
    elif op == "SysWrite":
        fd, slot, off, n = a[0], int(a[1]), v(a[2]), v(a[3])
        put(f"write({v(fd)}, r{slot} + {off}, {n})")
    elif op == "SysExit":
        b.append(f"exit({v(a[0])});")
    elif op == "FailExit":
        b.append("exit(1);")
    elif re.match(r"-?(0x[0-9a-fA-F]+|\d+)$|[%$]", op) or re.match(r"[A-Z_0-9]+$", op):
        put(v(op))
    else:
        sys.exit(f"rul2c: unknown node: {l}")


if __name__ == "__main__":
    main()
