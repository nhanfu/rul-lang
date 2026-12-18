#!/usr/bin/env python3
"""selfhost/check_win_entry.py: the PE entry point sets the runtime base before it calls the program.

Every function the Rul backend emits starts with a prologue that counts the call depth and the
budget in the runtime block: `inc QWORD PTR [r15+0x0]` and `add QWORD PTR [r15+0x28], ...`. So r15
must hold the runtime base before the first call into the program body. On Linux, start always
maps the block and sets r15. On Windows, start_win maps it (VirtualAlloc) only when the program
needs it (function mode, argv, regions); a program without them, such as const42 or add, reached
the body with r15 unset and faulted on the first prologue (exit 139 on windows-latest).

Usage:
  check_win_entry.py FILE.exe
    Disassembles from the entry point (objdump, Intel syntax) up to the first direct call (a call
    whose target is not an indirect IAT slot). That call enters the program body. Exit 0 when a
    `mov r15,...` occurs before it; otherwise print the problem and exit 1.
"""
import os
import re
import sys

sys.dont_write_bytecode = True  # no __pycache__ in the repo
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_pe  # noqa: E402  (same directory: PE parser)
from check_win_argc import disassemble  # noqa: E402  (same directory: objdump wrapper)


def check(path):
    img = check_pe.parse(path)
    entry = img.image_base + img.entry_rva
    ins = disassemble(path)
    start = [i for i, (a, _) in enumerate(ins) if a == entry]
    if not start:
        return "entry point 0x%x is not in the disassembly" % entry
    i = start[0]
    seen_r15 = False
    while i < len(ins):
        text = ins[i][1]
        if re.match(r"mov\s+r15,", text):
            seen_r15 = True
        if text.startswith("call") and "QWORD PTR" not in text:
            if not seen_r15:
                return ("the entry point calls the program body at 0x%x with r15 unset "
                        "(the body's prologue uses [r15+...])" % ins[i][0])
            return None
        i += 1
    return "no direct call to the program body after the entry point"


def main(argv):
    if len(argv) != 2:
        print(__doc__)
        return 2
    problem = check(argv[1])
    if problem is not None:
        print("FAIL %s: %s" % (argv[1], problem))
        return 1
    print("OK %s: r15 set before the program body" % argv[1])
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except check_pe.CheckError as e:
        print("FAIL %s" % e)
        sys.exit(1)
