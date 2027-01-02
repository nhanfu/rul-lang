#!/usr/bin/env python3
"""Builds the site: every demo is compiled (proved) by ruxc and to WebAssembly by rux/wasm, every refused
program under demos/bad must be refused, and index.html is written from these files, so that no code or
compiler message on the page is typed by hand.

    python3 -I site/build.py [--out DIR]     (after rux/bootstrap.sh; DIR default: site itself)
"""
import argparse
import html
import os
import shutil
import subprocess
import sys
import tempfile

S = os.path.dirname(os.path.abspath(__file__))
R = os.path.dirname(S)
B = os.path.join(R, "rux", "build")
LIB = "--lib=" + os.path.join(R, "stdlib")

# name, title, text, standard input offered on the page (None: no input box), refused program, its lead
SECTIONS = [
    ("divide", "A crash is a compile error",
     "Division by zero, an index out of range, a region past its size: the compiler proves that none of them "
     "can happen, or it refuses the program and says why. Here the divisor comes from the input, so the program "
     "has to test it.", "100 7", "divide", "Without the test, the program does not build:"),
    ("month", "Types with conditions",
     "A value of <code>Month</code> is proved to be from 1 to 12 wherever one is made. There is no check left "
     "in the program.", None, "month", "A caller that cannot prove it is refused:"),
    ("sort", "Proved cost",
     "A function may state an upper bound on the steps it takes. The compiler proves the bound, with the loop "
     "invariants that the proof needs.", None, None, None),
    ("files", "Errors from outside are values",
     "A file that is missing is not a crash: <code>res_open_at</code> gives a <code>SysResult</code> that the "
     "program has to look at. In this page the files live in memory.", None, "files",
     "An error that nobody looks at does not build:"),
]


def run(cmd, **kw):
    p = subprocess.run(cmd, capture_output=True, text=True, **kw)
    return p.returncode, p.stdout, p.stderr


def must(cmd, **kw):
    rc, out, err = run(cmd, **kw)
    if rc != 0:
        sys.exit("site: %s: exit %d\n%s%s" % (" ".join(cmd), rc, out, err))
    return out


def wasm_backend(tmp):
    exe = os.path.join(tmp, "wasmbe")
    must([os.path.join(B, "ruxc"), "--allow-unverified", LIB, "wasm.rux", exe], cwd=os.path.join(R, "rux", "wasm"))
    return exe


def to_wasm(backend, src, tmp, out):
    rul = os.path.join(tmp, "p.rul")
    with open(src, "rb") as fi, open(rul, "wb") as fo:
        # --proved as ruxc does after the kernel accepts: no run-time checks of what is proved
        if subprocess.run([os.path.join(B, "rux"), os.path.basename(src), LIB, "--proved"], stdin=fi, stdout=fo,
                          stderr=subprocess.DEVNULL, cwd=os.path.dirname(src)).returncode != 0:
            sys.exit("site: rux refused " + src)
    rl = subprocess.run([os.path.join(B, "asm")], stdin=open(rul, "rb"), capture_output=True, check=True).stdout
    vrl = subprocess.run([os.path.join(B, "vfy")], input=rl, capture_output=True, check=True).stdout
    wasm = subprocess.run([backend], input=vrl, capture_output=True, check=True).stdout
    with open(out, "wb") as fh:
        fh.write(wasm)


def refusal(name, tmp):
    rc, out, err = run([os.path.join(B, "ruxc"), LIB, name + ".rux", os.path.join(tmp, "bad")],
                       cwd=os.path.join(S, "demos", "bad"))
    if rc == 0:
        sys.exit("site: demos/bad/%s.rux builds, and the page says that it does not" % name)
    lines = [l for l in (err + out).splitlines()
             if l and not l.startswith("ruxc:") and "warning:" not in l]
    return "\n".join(lines)


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def code(text):
    return "<pre><code>%s</code></pre>" % html.escape(text.rstrip("\n"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=S)
    out = os.path.abspath(ap.parse_args().out)
    os.makedirs(os.path.join(out, "wasm"), exist_ok=True)
    tmp = tempfile.mkdtemp()
    backend = wasm_backend(tmp)
    parts = []
    for name, title, text, stdin, bad, lead in SECTIONS:
        src = os.path.join(S, "demos", name + ".rux")
        must([os.path.join(B, "ruxc"), LIB, name + ".rux", os.path.join(tmp, name)], cwd=os.path.join(S, "demos"))
        to_wasm(backend, src, tmp, os.path.join(out, "wasm", name + ".wasm"))
        box = ""
        if stdin is not None:
            box = '<label>Input <input id="in-%s" value="%s"></label> ' % (name, html.escape(stdin))
        part = ['<section id="%s">' % name, "<h2>%s</h2>" % title, "<p>%s</p>" % text, code(read(src)),
                '<p>%s<button data-demo="%s">Run</button></p>' % (box, name),
                '<pre class="out" id="out-%s" aria-live="polite"></pre>' % name]
        if bad:
            part += ["<p>%s</p>" % lead, code(read(os.path.join(S, "demos", "bad", bad + ".rux"))),
                     '<pre class="err"><code>%s</code></pre>' % html.escape(refusal(bad, tmp))]
        part.append("</section>")
        parts.append("\n".join(part))
    tests = must([os.path.join(B, "rul"), "test", "sort.rux"], cwd=os.path.join(S, "demos"))
    parts.append("\n".join([
        '<section id="tests">', "<h2>Tests in the source</h2>",
        "<p>A <code>test</code> block stands beside the code it tests; a normal build leaves it out. "
        "<code>rul test</code> runs the ones of the sort above:</p>", code(tests), "</section>"]))
    page = read(os.path.join(S, "page.html")).replace("<!-- SECTIONS -->", "\n".join(parts))
    with open(os.path.join(out, "index.html"), "w", encoding="utf-8") as fh:
        fh.write(page)
    shutil.copyfile(os.path.join(R, "rux", "wasm", "web", "host.js"), os.path.join(out, "host.js"))
    shutil.rmtree(tmp)


if __name__ == "__main__":
    main()
