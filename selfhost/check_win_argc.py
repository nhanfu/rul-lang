#!/usr/bin/env python3
"""selfhost/check_win_argc.py: the argv table of a PE image from the Rul backend (M6).

SysArgc and SysArgv exclude argv[0]: the Linux start code stores RT_ARGC = max(0, argc - 1) and
RT_ARGV = &argv[1] (x64.rul, Linux start), as the Rust oracle does (src/aot.rs, SysArgc). On Windows,
argv_win takes the count from CommandLineToArgvW, which counts the program name too, so it must
subtract 1 and point RT_ARGV one slot past the block base.

Usage:
  check_win_argc.py structure FILE.exe
    Static check of the argv code in the .text section, from objdump (binutils) disassembly:
    1. the call to CommandLineToArgvW (through its IAT slot) occurs exactly once;
    2. after that call, the value stored to RT_ARGC ([r15+0x18]) is argc - 1 (lea R,[X-0x1]);
    3. after that call, the value stored to RT_ARGV ([r15+0x10]) is the block base + 8 (lea R,[X+0x8]).
  The exit code of the image (the behaviour) is checked by selfhost/check_win_argc.sh.
Exit 0 when the structure holds; otherwise print the first problem and exit 1.
"""
import os
import re
import struct
import subprocess
import sys

sys.dont_write_bytecode = True  # no __pycache__ in the repo
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_pe  # noqa: E402  (same directory: PE parser)

RT_ARGV = 0x10  # r15-relative runtime block (x64.rul: RT_ARGV, RT_ARGC)
RT_ARGC = 0x18


def iat_slot_vas(img, names):
    """Map each import name in names to the VA of its IAT slot."""
    out = {}
    if img.ndd <= check_pe.DIR_IMPORT or img.dirs[check_pe.DIR_IMPORT][0] == 0:
        return out
    p = img.off(img.dirs[check_pe.DIR_IMPORT][0])
    while True:
        if p + 20 > len(img.d):
            raise check_pe.CheckError("import descriptor runs past the end of the file")
        ilt, _ts, _fwd, name, iat = struct.unpack_from("<5I", img.d, p)
        if name == 0 and ilt == 0 and iat == 0:
            break
        q = img.off(ilt)
        k = 0
        while True:
            (v,) = struct.unpack_from("<Q", img.d, q)
            if v == 0:
                break
            if not v & check_pe.IMAGE_ORDINAL_FLAG64:
                sym = img.cstr(v + 2)
                if sym in names:
                    out[sym] = img.image_base + iat + 8 * k
            q += 8
            k += 1
        p += 20
    return out


def disassemble(path):
    """(address, instruction text) pairs, in file order, from objdump -d -M intel."""
    try:
        r = subprocess.run(
            ["objdump", "-d", "-M", "intel", "--no-show-raw-insn", path],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, check=False)
    except FileNotFoundError:
        raise check_pe.CheckError("objdump not found (install binutils)")
    if r.returncode != 0:
        raise check_pe.CheckError("objdump failed: %s" % r.stderr.strip())
    ins = []
    for line in r.stdout.splitlines():
        m = re.match(r"\s*([0-9a-f]+):\t(.*)$", line)
        if m:
            ins.append((int(m.group(1), 16), m.group(2).strip()))
    return ins


def call_target(text):
    """The absolute target of `call QWORD PTR [rip+...]  # <addr>`, or None."""
    if not text.startswith("call"):
        return None
    m = re.search(r"#\s+(?:0x)?([0-9a-f]+)", text)
    return int(m.group(1), 16) if m else None


def first_store(ins, start, disp):
    """Index and source register of the first `mov QWORD PTR [r15+disp],R` after start."""
    pat = re.compile(r"mov\s+QWORD PTR \[r15\+0x%x\],(\w+)$" % disp)
    for j in range(start + 1, len(ins)):
        m = pat.match(ins[j][1])
        if m:
            return j, m.group(1)
    return None, None


def check(path):
    img = check_pe.parse(path)
    slots = iat_slot_vas(img, ("CommandLineToArgvW", "GetCommandLineW"))
    for name in ("GetCommandLineW", "CommandLineToArgvW"):
        if name not in slots:
            return "image does not import %s" % name
    ins = disassemble(path)
    cla = slots["CommandLineToArgvW"]
    calls = [i for i, (_, t) in enumerate(ins) if call_target(t) == cla]
    if len(calls) != 1:
        return "CommandLineToArgvW is called %d times, want 1" % len(calls)
    c = calls[0]
    j_argc, r_argc = first_store(ins, c, RT_ARGC)
    if j_argc is None:
        return "no store to RT_ARGC ([r15+0x%x]) after CommandLineToArgvW" % RT_ARGC
    dec = [t for _, t in ins[c + 1:j_argc]
           if re.match(r"lea\s+%s,\[\w+-0x1\]$" % r_argc, t)]
    if not dec:
        return "RT_ARGC is stored without argc - 1 (CommandLineToArgvW counts argv[0])"
    j_argv, r_argv = first_store(ins, c, RT_ARGV)
    if j_argv is None:
        return "no store to RT_ARGV ([r15+0x%x]) after CommandLineToArgvW" % RT_ARGV
    bump = [t for _, t in ins[c + 1:j_argv]
            if re.match(r"lea\s+%s,\[\w+\+0x8\]$" % r_argv, t)]
    if not bump:
        return "RT_ARGV is not argv[1] (block base + 8)"
    return None


def main(argv):
    if len(argv) == 3 and argv[1] == "structure":
        try:
            problem = check(argv[2])
        except check_pe.CheckError as e:
            problem = str(e)
        if problem is None:
            print("structure: %s ok (argc - 1 into RT_ARGC, argv[1] into RT_ARGV)" % argv[2])
            return 0
        print("FAIL %s: %s" % (argv[2], problem))
        return 1
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
