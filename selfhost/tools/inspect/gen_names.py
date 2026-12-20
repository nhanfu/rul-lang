# selfhost/tools/inspect/gen_names.py: prints the name tables of inspect.rux (Debug names of the
# Rust enums, as `rul inspect` prints them) as data lines of the d0 group. Usage: python3 -I gen_names.py SRC_BYTECODE_RS
# Record layout: 24 bytes per name, byte 0 = length, then the name, zero padded.
import re, sys

src = open(sys.argv[1], encoding="utf-8").read().split("\n")

def variants(enum):
    start = next(i for i, l in enumerate(src) if re.match(r"pub enum %s \{" % enum, l))
    out = []
    for l in src[start + 1:]:
        if l.startswith("}"):
            break
        m = re.match(r"^\s+([A-Za-z0-9]+)\s*=\s*(0x[0-9a-fA-F]+|0b[01]+|\d+)\s*,", l)
        if m:
            out.append((m.group(1), int(m.group(2), 0)))
    return out

def record(name):
    b = name.encode("ascii")
    assert len(b) <= 23, name
    return bytes([len(b)]) + b + bytes(23 - len(b))

def table(label, size, entries):
    rec = [b"\0" * 24] * size
    for value, name in entries:
        rec[value] = record(name)
    blob = b"".join(rec)
    print('  %s = hex "%s"' % (label, blob.hex()))

ops = variants("Opcode")
table("K_OPN", 256, [(v, n) for n, v in ops])
table("K_ELEMN", 16, [(v, n) for n, v in variants("ElemType")])
table("K_WIDN", 16, [(v, n) for n, v in variants("SimdWidth")])
table("K_POLN", 4, [(v, n) for n, v in variants("ExecPolicy")])
table("K_TOKN", 4, [(v, n) for n, v in variants("TokenMode")])
table("K_RULEN", 16, [(v, n) for n, v in variants("ProofRuleKind")])
# FFI names as the transpiler formats them (format_ffi_buf_mode, format_ffi_param, format_ffi_ret)
table("K_FBMN", 16, [(0, "ptr_ro"), (1, "ptr_nul"), (2, "ptr_mut")])
table("K_FFIPN", 8, [(0, "i64"), (1, "f64"), (2, "ptr_ro"), (3, "ptr_nul"), (4, "ptr_mut")])
table("K_FFIRN", 4, [(0, "void"), (1, "i64"), (2, "f64")])
# element names as graph export spells them (type_lane_label in src/graph.rs)
table("K_ELEML", 16, [(1, "f64"), (2, "i64"), (3, "mask"), (5, "u8")])
