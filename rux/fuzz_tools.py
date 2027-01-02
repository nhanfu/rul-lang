#!/usr/bin/env python3
"""Mutation fuzzer for the tools of the compiler (compiler-perf-safety.md B5).

Every run of a tool must end with exit 0, 1 or 2 (or another code the tool documents for a refusal): never a
signal, never 63 (a contract check of --dev) and never a trap code 70 to 78. vfy also refuses with 3. Inputs are
mutations of the programs under rux/tests: rux (a .rux source), asm (.rul text) and vfy (.rl images). The back
ends x64 and wasm read only what vfy accepts, so a mutated image goes through vfy first. chain: a mutated .rux
that rux accepts must assemble, and what vfy accepts the back ends must take (a vfy refusal of rux output is
reported too: the front end let something through).

Usage (after rux/bootstrap.sh): python3 -I rux/fuzz_tools.py [--runs N] [--seed S] [--tool T] [--keep DIR]
Failing inputs are written to DIR (default rux/build/fuzz) with the tool name and the exit code.
"""
import argparse
import glob
import os
import random
import shutil
import subprocess
import sys
import tempfile

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B = os.path.join(R, "rux", "build")
OK = {0, 1, 2}


def corpus(pattern, limit=200 * 1024):
    out = []
    for f in sorted(glob.glob(os.path.join(R, "rux", "tests", "**", pattern), recursive=True)):
        if os.path.getsize(f) <= limit:
            out.append(f)
    return out


def words(data):
    return data.split(b" ")


def mutate_text(rng, data, others):
    lines = data.split(b"\n")
    for _ in range(rng.choice([1, 1, 2, 3, 6])):
        k = rng.randrange(9)
        if not lines:
            lines = [b""]
        i = rng.randrange(len(lines))
        if k == 0:
            del lines[i]
        elif k == 1:
            lines.insert(i, lines[rng.randrange(len(lines))])
        elif k == 2:
            o = rng.choice(others).split(b"\n")
            lines[i:i] = o[rng.randrange(len(o)):][:rng.randrange(1, 8)]
        elif k == 3:
            w = words(lines[i])
            if w:
                w[rng.randrange(len(w))] = rng.choice(
                    [b"0", b"-1", b"1", b"65535", b"65536", b"4294967295", b"9223372036854775807",
                     b"-9223372036854775808", b"%0", b"%99999", b"$zz", b"{", b"}", b"(", b")", b"\"", b"=",
                     b"i64", b"u8", b"f64", b"arena", b"fn", b"return", b",", b"", b"[", b"]"])
                lines[i] = b" ".join(w)
        elif k == 4:
            w = words(lines[i])
            j = rng.randrange(len(w))
            w.insert(j, w[rng.randrange(len(w))])
            lines[i] = b" ".join(w)
        elif k == 5:
            l = bytearray(lines[i])
            if l:
                l[rng.randrange(len(l))] = rng.randrange(256)
            lines[i] = bytes(l)
        elif k == 6:
            lines[i] = lines[i] * rng.choice([2, 10, 100])
        elif k == 7:
            lines = lines[:i]
        else:
            lines[i] = lines[i][:rng.randrange(len(lines[i]) + 1)]
    return b"\n".join(lines)


def mutate_bin(rng, data, others):
    d = bytearray(data)
    for _ in range(rng.choice([1, 1, 2, 4, 8])):
        if not d:
            d = bytearray(b"\0")
        k = rng.randrange(6)
        i = rng.randrange(len(d))
        if k == 0:
            d[i] ^= 1 << rng.randrange(8)
        elif k == 1:
            d[i] = rng.choice([0, 1, 2, 127, 128, 255])
        elif k == 2:
            v = rng.choice([0, 1, 0xFFFF, 0x10000, 0x7FFFFFFF, 0xFFFFFFFF, len(d), len(d) // 16])
            d[i:i + 4] = v.to_bytes(4, "little")
        elif k == 3:
            del d[i:i + rng.choice([1, 2, 16, 64])]
        elif k == 4:
            o = rng.choice(others)
            j = rng.randrange(len(o) + 1)
            d[i:i] = o[j:j + rng.choice([16, 32, 64])]
        else:
            j = rng.randrange(len(d))
            d[i:i + 16] = d[j:j + 16]
    return bytes(d)


def main():
    global B
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--tool", action="append")
    ap.add_argument("--keep", default=os.path.join(B, "fuzz"))
    ap.add_argument("--build", help="directory of the tools to fuzz, e.g. built with x64 --checks, which finds reads "
                    "out of range that do not crash (default rux/build)")
    a = ap.parse_args()
    if a.build:
        B = os.path.abspath(a.build)
    os.makedirs(a.keep, exist_ok=True)
    work = tempfile.mkdtemp()
    ruls = corpus("*.rul")
    rls = []
    for i, f in enumerate(ruls[::max(1, len(ruls) // 300)]):
        p = subprocess.run([os.path.join(B, "asm")], stdin=open(f, "rb"), capture_output=True, timeout=60)
        if p.returncode == 0:
            rls.append(p.stdout)
    rux = [open(f, "rb").read() for f in corpus("*.rux", 40 * 1024)]
    rultext = [open(f, "rb").read() for f in ruls]
    tools = {
        "rux": (mutate_text, rux, ["rux", "in.rux", "--lib=" + os.path.join(R, "stdlib")]),
        "asm": (mutate_text, rultext, ["asm"]),
        "vfy": (mutate_bin, rls, ["vfy"]),
        "x64": (mutate_bin, rls, ["x64"]),
        "wasm": (mutate_bin, rls, ["wasm"]),
    }
    wasm = os.path.join(work, "wasm")
    if not a.tool or "wasm" in a.tool:
        subprocess.run([os.path.join(B, "ruxc"), "--allow-unverified", "--lib=" + os.path.join(R, "stdlib"),
                        os.path.join(R, "rux", "wasm", "wasm.rux"), wasm], capture_output=True, check=True,
                       cwd=os.path.join(R, "rux", "wasm"))
    bad = 0
    for name, (mutate, src, cmd) in tools.items():
        if a.tool and name not in a.tool:
            continue
        exe = wasm if name == "wasm" else os.path.join(B, cmd[0])
        ok = OK | {3} if name == "vfy" else OK
        rng = random.Random("%s/%d" % (name, a.seed))
        codes = {}
        seen = set()
        for n in range(a.runs):
            data = mutate(rng, rng.choice(src), src)
            path = os.path.join(work, "in.rux")
            with open(path, "wb") as fh:
                fh.write(data)
            if name in ("x64", "wasm"):
                with open(path, "rb") as fh:
                    v = subprocess.run([os.path.join(B, "vfy")], stdin=fh, capture_output=True, timeout=20)
                if v.returncode != 0:
                    codes["refused by vfy"] = codes.get("refused by vfy", 0) + 1
                    continue
                with open(path, "wb") as fh:
                    fh.write(v.stdout)
            try:
                with open(path, "rb") as fh:
                    p = subprocess.run([exe] + cmd[1:], stdin=fh, capture_output=True, timeout=20, cwd=work)
                rc = p.returncode
                err = p.stderr
            except subprocess.TimeoutExpired:
                rc, err = "timeout", b""
            codes[rc] = codes.get(rc, 0) + 1
            if rc not in ok:
                last = err.strip().split(b"\n")[-1][:200] if err.strip() else b""
                key = (rc, last)
                if key not in seen:
                    seen.add(key)
                    bad += 1
                    keep = os.path.join(a.keep, "%s-%s-%d" % (name, rc, n))
                    with open(keep, "wb") as fh:
                        fh.write(data)
                    print("%s: exit %s: %s (%s)" % (name, rc, keep, last.decode("latin1")), flush=True)
        print("%s: %d runs, exits %s" % (name, a.runs, dict(sorted(codes.items(), key=str))), flush=True)
    if not a.tool or "chain" in a.tool:
        rng = random.Random("chain/%d" % a.seed)
        codes = {}
        seen = set()

        def step(cmd, data):
            try:
                p = subprocess.run(cmd, input=data, capture_output=True, timeout=30, cwd=work)
            except subprocess.TimeoutExpired:
                return "timeout", b"", b""
            return p.returncode, p.stdout, p.stderr

        for n in range(a.runs):
            data = mutate_text(rng, rng.choice(rux), rux)
            path = os.path.join(work, "in.rux")
            with open(path, "wb") as fh:
                fh.write(data)
            rc, text, _ = step([os.path.join(B, "rux"), "in.rux", "--lib=" + os.path.join(R, "stdlib")], data)
            if rc != 0:
                continue
            for what, cmd in (("asm", [os.path.join(B, "asm")]), ("vfy", [os.path.join(B, "vfy")]),
                              ("x64", [os.path.join(B, "x64")])):
                rc, text, err = step(cmd, text)
                if rc != 0:
                    break
            codes[(what, rc)] = codes.get((what, rc), 0) + 1
            if rc != 0:
                last = err.strip().split(b"\n")[-1][:200] if err.strip() else b""
                key = (what, rc, last[:60])
                if key not in seen:
                    seen.add(key)
                    bad += 1
                    keep = os.path.join(a.keep, "chain-%s-%s-%d.rux" % (what, rc, n))
                    with open(keep, "wb") as fh:
                        fh.write(data)
                    print("chain: %s exit %s: %s (%s)" % (what, rc, keep, last.decode("latin1")), flush=True)
        print("chain: %d runs, last step and exit %s" % (a.runs, codes), flush=True)
    shutil.rmtree(work)
    print("fuzz: %d distinct failures" % bad)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
