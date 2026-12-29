#!/usr/bin/env python3
# embed.py LIB.so OUT.h: the bytes of the library as a C array for glue.h
import sys

data = open(sys.argv[1], "rb").read()
with open(sys.argv[2], "w") as f:
    f.write("#pragma once\nalignas(16) inline constexpr unsigned char rl_so[] = {\n")
    for i in range(0, len(data), 24):
        f.write(",".join(str(b) for b in data[i : i + 24]) + ",\n")
    f.write("};\n")
