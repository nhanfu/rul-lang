#!/usr/bin/env python3
"""Per-opcode microbenchmarks of the scalar opcodes: the same loop in Rux (u8 lanes: in Rul, since Rux has no
u8 arithmetic) and in C (gcc -O2 and -O3). Prints nanoseconds per operation; the outputs must match.

usage: bench_scalar.py RUX_BUILD_DIR [--reps=N] [--only=regex] [--extra=NAME=DIR ...] [--no-c]
"""
import os, re, subprocess, sys, tempfile, time

OUT = os.path.join(tempfile.gettempdir(), "bench_scalar")
K = 8          # operations per iteration

# (name, opcode, lane, rux statement, C statement, iterations in millions, setup)
# x is the chain value, y and z come from an arena the compiler cannot see through; i the counter
CASES = []


def c(name, op, lane, rux, cc=None, n=40):
    CASES.append((name, op, lane, rux, cc if cc is not None else rux + ";", n))


BIG = "1311768467294899695"
# ---- i64: constants, locals
c("const32", "ConstI64", "i64", "x = x + 1000000")
c("const64", "ConstI64", "i64", f"x = x ^ {BIG}", f"x ^= {BIG}LL;")
c("local_copy", "LocalGet/Set", "i64", "let t = x\n x = w\n w = t + 1", "{int64_t t = x; x = w; B(x); w = t + 1;}")
# ---- i64 arithmetic and bits, variable and constant right operand
for nm, op, o in [("add", "Add", "+"), ("sub", "Sub", "-"), ("mul", "Mul", "*"), ("and", "BitAnd", "&"),
                  ("or", "BitOr", "|"), ("xor", "BitXor", "^")]:
    c(nm + "_var", op, "i64", f"x = x {o} y")
    c(nm + "_imm", op, "i64", f"x = x {o} 1234567")
c("mul_8", "Mul", "i64", "x = x * 8 + 1")
c("mul_3", "Mul", "i64", "x = x * 3 + 1")
c("mul_10", "Mul", "i64", "x = x * 10 + 1")
c("and_u32", "BitAnd", "i64", "x = (x + y) & 4294967295")
c("and_big", "BitAnd", "i64", f"x = (x + y) & {BIG}", f"x = (x + y) & {BIG}LL;")
c("shl_var", "Shl", "i64", "x = (x << y) + 1", "x = (int64_t)((uint64_t)x << (y & 63)) + 1;")
c("shl_imm", "Shl", "i64", "x = (x << 3) + 1", "x = (int64_t)((uint64_t)x << 3) + 1;")
c("shr_var", "ShrU", "i64", "x = (x >> y) + z", "x = (int64_t)((uint64_t)x >> (y & 63)) + z;")
c("shr_imm", "ShrU", "i64", "x = (x >> 3) + z", "x = (int64_t)((uint64_t)x >> 3) + z;")
c("sar_var", "ShrS", "i64", "x = (x >>s y) - z", "x = (x >> (y & 63)) - z;")
c("sar_imm", "ShrS", "i64", "x = (x >>s 3) - z", "x = (x >> 3) - z;")
c("xorshl", "Shl", "i64", "x = x ^ (x << 13)", "x = x ^ (int64_t)((uint64_t)x << 13);")
# ---- division
c("div_var", "Div", "i64", "x = x / y + z", "x = sdiv(x, y) + z;", 4)
c("rem_var", "Rem", "i64", "x = x % y + z", "x = srem(x, y) + z;", 4)
for d in (2, 8, 7, 10, 1000000007, -7):
    lit = str(d) if d > 0 else f"(0 - {-d})"
    c(f"div_{d}", "Div", "i64", f"x = x / {lit} + z", f"x = x / ({d}LL) + z;", 8)
    c(f"rem_{d}", "Rem", "i64", f"x = x % {lit} + z", f"x = x % ({d}LL) + z;", 8)
c("divu_var", "DivU", "i64", "x = div_u(x, y) + z", "x = (int64_t)udiv(x, y) + z;", 4)
c("remu_var", "RemU", "i64", "x = rem_u(x, y) + z", "x = (int64_t)urem(x, y) + z;", 4)
for d in (8, 7, 10, 1000000007):
    c(f"divu_{d}", "DivU", "i64", f"x = div_u(x, {d}) + z", f"x = (int64_t)((uint64_t)x / {d}ULL) + z;", 8)
    c(f"remu_{d}", "RemU", "i64", f"x = rem_u(x, {d}) + z", f"x = (int64_t)((uint64_t)x % {d}ULL) + z;", 8)
# ---- v1.2
c("mulhi_var", "MulHiU", "i64", "x = mul_high_u(x, y) + z", "x = (int64_t)mulhi(x, y) + z;")
c("mulhi_imm", "MulHiU", "i64", f"x = mul_high_u(x, {BIG}) + z", f"x = (int64_t)mulhi(x, {BIG}ULL) + z;")
c("rotr_var", "Rotr32", "i64", "x = rotr32(x, y) + z", "x = (int64_t)rotr32((uint32_t)x, (uint32_t)y) + z;")
c("rotr_imm", "Rotr32", "i64", "x = rotr32(x, 7) + z", "x = (int64_t)rotr32((uint32_t)x, 7) + z;")
# ---- compares: as a value and as a branch
for nm, op, o, co in [("gt", "CmpGt", ">", "x > y"), ("lt", "CmpLt", "<", "x < y"), ("eq", "CmpEq", "==", "x == y"),
                      ("ltu", "CmpLtU", "<u", "(uint64_t)x < (uint64_t)y")]:
    c(f"cmp{nm}_var", op, "i64", f"x = x + i64(x {o} y) + z", f"x = x + ({co}) + z;")
    c(f"cmp{nm}_imm", op, "i64", f"x = x + i64(x {o} 1000) + z", f"x = x + ({co.replace('y', '1000')}) + z;")
    c(f"cmp{nm}_br", op, "i64", f"if x {o} y {{ x = x + 3 }} else {{ x = x + z }}",
      f"if ({co}) {{ x = x + 3; }} else {{ x = x + z; }}")
c("masknot_val", "MaskNot", "mask", "x = x + i64(!(x < y)) + z", "x = x + !(x < y) + z;")
c("masknot_br", "MaskNot", "mask", "if !(x < y) { x = x + 3 } else { x = x + z }", "if (!(x < y)) { x += 3; } else { x += z; }")
c("cmpne_val", "MaskNot", "mask", "x = x + i64(x != y) + z", "x = x + (x != y) + z;")
c("cmple_val", "MaskNot", "mask", "x = x + i64(x <= y) + z", "x = x + (x <= y) + z;")
c("maskand_val", "MaskAnd", "mask", "x = x + i64(x < y && x > z) + 1", "x = x + ((x < y) & (x > z)) + 1;")
c("maskor_val", "MaskOr", "mask", "x = x + i64(x < y || x > z) + 1", "x = x + ((x < y) | (x > z)) + 1;")
c("maskand_br", "MaskAnd", "mask", "if x < y && x > z { x = x + 3 } else { x = x + z }",
  "if ((x < y) & (x > z)) { x += 3; } else { x += z; }")
# ---- casts
c("cast_u8", "Cast", "i64>u8>i64", "x = i64(u8(x & 255)) + z", "x = (int64_t)(uint8_t)x + z;")
c("cast_mask", "Cast", "mask>i64", "let m = x < y\n x = x + i64(m) + i64(m) + z", "{int m = x < y; x = x + m + m + z;}")
# ---- f64: x is an f64 here (fx), fy and fz from an f64 arena
def f(name, op, rux, cc=None, n=20):
    CASES.append((name, op, "f64", rux, cc if cc is not None else rux + ";", n))


f("fconst", "ConstF64", "fx = fx + 1.5")
f("fadd", "Add", "fx = fx + fy")
f("fsub", "Sub", "fx = fx - fy")
f("fmul", "Mul", "fx = fx * fn2")
f("fdiv", "Div", "fx = fx / fn2")
f("fmadd", "Mul", "fx = fx * fm + fy")
f("fpoly", "Mul", "fx = (fx * fm + fy) * fm - fy * fm")
f("flocal", "LocalGet/Set", "var ft = fx\n fx = fw\n fw = ft + fy", "{double ft = fx; fx = fw; BF(fx); fw = ft + fy;}")
for nm, op, o in [("gt", "CmpGt", ">"), ("lt", "CmpLt", "<"), ("eq", "CmpEq", "==")]:
    f(f"fcmp{nm}_val", op, f"x = x + i64(fx {o} fy) + z\n fx = fx + fm", f"x = x + (fx {o} fy) + z; fx = fx + fm;")
    f(f"fcmp{nm}_br", op, f"if fx {o} fy {{ fx = fx - fy }} else {{ fx = fx + fm }}",
      f"if (fx {o} fy) {{ fx = fx - fy; }} else {{ fx = fx + fm; }}")
f("i2f", "Cast", "fx = fx + f64(x)\n x = x + z", "fx = fx + (double)x; x = x + z;")
f("f2i", "Cast", "x = x + i64(fx)\n fx = fx + fy", "x = x + f2i(fx); fx = fx + fy;")
f("f32round", "Cast", "fx = f64(f32(fx + fy))", "fx = (double)(float)(fx + fy);")

# ---- u8 lanes, written in Rul
def u(name, op, rul, cc, n=40):
    CASES.append((name, op, "u8", rul, cc, n))


for nm, op, o in [("add", "Add", "+"), ("sub", "Sub", "-"), ("mul", "Mul", "*"), ("and", "BitAnd", "&"),
                  ("or", "BitOr", "|"), ("xor", "BitXor", "^")]:
    u(f"u8_{nm}", op, f"{op} u8x1 $x $y", f"x = x {o} y;")
u("u8_shl", "Shl", "Shl u8x1 $x $y|Add u8x1 $r $one", "x = (uint8_t)((x << (y & 7)) + 1);")
u("u8_shr", "ShrU", "ShrU u8x1 $x $y|Add u8x1 $r $k", "x = (uint8_t)((x >> (y & 7)) + k);")
u("u8_div", "Div", "Div u8x1 $x $y|Add u8x1 $r $k", "if (y == 0) _exit(72); x = (uint8_t)(x / y + k);", 8)
u("u8_rem", "Rem", "Rem u8x1 $x $y|Add u8x1 $r $k", "if (y == 0) _exit(72); x = (uint8_t)(x % y + k);", 8)
u("u8_div_7", "Div", "Div u8x1 $x $seven|Add u8x1 $r $k", "x = (uint8_t)(x / 7 + k);", 8)
for nm, op, o in [("cmpgt", "CmpGt", ">"), ("cmplt", "CmpLt", "<"), ("cmpeq", "CmpEq", "==")]:
    u(f"u8_{nm}", op, f"{op} maskx1 $x $y|Cast $r|Cast u8x1 $r|Add u8x1 $x $r", f"x = (uint8_t)(x + (x {o} y));")


def u8_sources(case):
    name, op, lane, rul, cc, mil = case
    n = mil * 1000000 // K
    body = []
    for i in range(K):
        body += [f"$x{i} = LocalGet u8x1 0", f"$y{i} = LocalGet u8x1 1"]
        prev = None
        for j, step in enumerate(rul.split("|")):
            text = step.replace("$x", f"$x{i}").replace("$y", f"$y{i}")
            if prev:
                text = text.replace("$r", prev)
            prev = f"$s{i}x{j}"
            body.append(f"{prev} = {text}")
        body.append(f"_ = LocalSet u8x1 0 {prev}")
    head = []
    # stored at an index the compiler does not know (element 2, never written, is 0), so that it cannot forward the
    # values to the loads
    head += ["$at2 = ConstI64 2", "$p0 = RegionLoad i64x1 0 $at2", "$p1q = ConstI64 1", "$p1 = Add $p0 $p1q"]
    for slot, v in enumerate((121, 13)):
        head += [f"$c{slot} = ConstI64 {v}", f"RegionStore i64x1 0 $p{slot} $c{slot}", f"$a{slot} = ConstI64 {slot}",
                 f"$l{slot} = RegionLoad i64x1 0 $a{slot}", f"$b{slot} = Cast u8x1 $l{slot}",
                 f"_ = LocalSet u8x1 {slot} $b{slot}"]
    for nm, v in (("one", 1), ("k", 200), ("seven", 7)):
        head += [f"$q{nm} = ConstI64 {v}", f"${nm} = Cast u8x1 $q{nm}"]
    lines = ["cap DIVERGE", "proof 1 rule=region_decl target=0 lo=8 hi=8 witness=i64:plain", "export func main 0",
             "proof auto rule=func_sig target=main lo=0 hi=0 witness=i64",
             "func_region_effect func=main slots=0 pre=owned post=owned", "$e = Func i64x1 main"] + head + [
             "$z = ConstI64 0", "_ = LocalSet i64x1 2 $z", "Block", "Loop", "$i = LocalGet i64x1 2",
             f"$last = ConstI64 {n - 1}", "$done = CmpGt maskx1 $i $last", "BrIf $done 1"] + body + [
             "$j = LocalGet i64x1 2", "$o = ConstI64 1", "$nx = Add $j $o", "_ = LocalSet i64x1 2 $nx", "Br 0", "End",
             "End", "$res = LocalGet u8x1 0", "$out = Cast $res", "End i64x1 $out", "output $e"]
    cbody = "\n".join(f"    {cc} B(x);" for _ in range(K))
    cs = HEAD_C + f"""
int main(void) {{
  p[0] = 121; p[1] = 13;
  __asm__ volatile("" :: "r"(p) : "memory");
  uint8_t x = (uint8_t)p[0]; const uint8_t y = (uint8_t)p[1], k = 200;
  (void)k;
  for (int64_t i = 0; i < {n}; i++) {{
{cbody}
  }}
  int64_t out = x;
  return write(1, &out, 8) != 8;
}}
"""
    return "\n".join(lines) + "\n", cs, n * K


def compile_rux(d, src, exe):
    if src.endswith(".rux"):
        p = subprocess.run([os.path.join(d, "ruxc"), "--dev", src, exe], capture_output=True, text=True)
        return None if p.returncode == 0 else p.stderr[-200:] + p.stdout[-200:]
    data = open(src, "rb").read()
    for tool in ("asm", "vfy", "x64"):
        p = subprocess.run([os.path.join(d, tool)], input=data, capture_output=True)
        if p.returncode != 0:
            return f"{tool}: {(p.stderr or p.stdout)[-200:]!r}"
        data = p.stdout
    open(exe, "wb").write(data)
    os.chmod(exe, 0o755)
    return None


HEAD_C = r"""
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#define B(v) __asm__ volatile("" : "+r"(v))
#define BF(v) __asm__ volatile("" : "+x"(v))
static inline int64_t sdiv(int64_t a, int64_t b) { if (b == 0 || (b == -1 && a == INT64_MIN)) _exit(72); return a / b; }
static inline int64_t srem(int64_t a, int64_t b) { if (b == 0 || (b == -1 && a == INT64_MIN)) _exit(72); return a % b; }
static inline uint64_t udiv(uint64_t a, uint64_t b) { if (b == 0) _exit(72); return a / b; }
static inline uint64_t urem(uint64_t a, uint64_t b) { if (b == 0) _exit(72); return a % b; }
static inline uint64_t mulhi(uint64_t a, uint64_t b) { return (uint64_t)(((unsigned __int128)a * b) >> 64); }
static inline uint32_t rotr32(uint32_t v, uint32_t n) { n &= 31; return (v >> n) | (v << ((32 - n) & 31)); }
static inline int64_t f2i(double v) { if (!(v >= -9223372036854775808.0 && v < 9223372036854775808.0)) _exit(73); return (int64_t)v; }
static int64_t p[8]; static double q[8];
"""


def sources(case):
    name, op, lane, rux, cc, mil = case
    n = mil * 1000000 // K
    isf = lane == "f64"
    body = "\n".join(" " + rux.replace("\n", "\n ") for _ in range(K))
    if "let " in rux or "var " in rux:          # one scope per copy, so the names do not clash
        body = "\n".join(f" if i >= 0 {{\n {rux}\n }}" for _ in range(K))
        body = "\n".join(" " + rux.replace("let t ", f"let t{k} ").replace("= t ", f"= t{k} ").replace("let m ", f"let m{k} ")
                         .replace("i64(m)", f"i64(m{k})").replace("var ft ", f"var ft{k} ").replace("= ft ", f"= ft{k} ")
                         for k in range(K))
    fdecl = "arena q: f64 slot 2 len 8\n" if isf else ""
    fload = "  var fx = q[0]\n  var fw = q[3]\n  let fy = q[1]\n  let fm = q[2]\n  let fn2 = q[4]\n" if isf else "  var w = p[3]\n"
    fend = "  x = x + i64(fx * 1000.0) + i64(fw)\n" if isf else "  x = x + w\n"
    finit = "  q[0] = 1.5\n  q[1] = 0.25\n  q[2] = 0.999\n  q[3] = 2.0\n  q[4] = 1.0000001\n" if isf else ""
    r = f"""cap DIVERGE

arena p: i64 slot 1 len 8
{fdecl}
# @depth keeps the call: copied into main, the values main stores would be known constants here
fn kernel() -> i64 @depth(4) {{
  var x = p[0]
  let y = p[1]
  let z = p[2]
{fload}  var i = 0
  while i < {n} {{
{body}
    i = i + 1
  }}
{fend}  return x
}}

entry fn main() -> i64 {{
  p[0] = 123456789012345
  p[1] = 13
  p[2] = 1000000000000
  p[3] = 7
{finit}  return kernel()
}}
"""
    cbody = []
    for _ in range(K):
        stmt = cc
        barrier = "BF(fx);" if isf else "B(x);"
        if isf and ("x = x" in cc):
            barrier = "BF(fx); B(x);"
        cbody.append(f"    {stmt} {barrier}")
    cfl = "  double fx = q[0], fw = q[3]; const double fy = q[1], fm = q[2], fn2 = q[4];\n" if isf else "  int64_t w = p[3];\n"
    cfe = "  x = x + f2i(fx * 1000.0) + f2i(fw);\n" if isf else "  x = x + w;\n"
    cinit = "  q[0] = 1.5; q[1] = 0.25; q[2] = 0.999; q[3] = 2.0; q[4] = 1.0000001;\n" if isf else ""
    cs = HEAD_C + f"""
int main(void) {{
  p[0] = 123456789012345LL; p[1] = 13; p[2] = 1000000000000LL; p[3] = 7;
{cinit}  __asm__ volatile("" :: "r"(p), "r"(q) : "memory");
  int64_t x = p[0]; const int64_t y = p[1], z = p[2];
{cfl}  for (int64_t i = 0; i < {n}; i++) {{
{chr(10).join(cbody)}
  }}
{cfe}  return write(1, &x, 8) != 8;
}}
"""
    return r, cs, n * K


def run(exe, reps):
    ts = []
    for _ in range(reps):
        t = time.perf_counter()
        p = subprocess.run([exe], capture_output=True)
        ts.append(time.perf_counter() - t)
    return min(ts), (p.returncode, p.stdout)


def main():
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a and not a.startswith("--extra="))
    extra = [a[len("--extra="):].split("=", 1) for a in sys.argv[1:] if a.startswith("--extra=")]
    build = os.path.abspath(sys.argv[1])
    reps = int(opts.get("reps", 3))
    os.makedirs(OUT, exist_ok=True)
    cols = ["rux"] + [n for n, _ in extra] + ([] if "--no-c" in sys.argv else ["O2", "O3"])
    print("\t".join(["case", "opcode", "lane"] + cols))
    for case in CASES:
        name = case[0]
        if "only" in opts and not re.search(opts["only"], name):
            continue
        r, cs, ops = u8_sources(case) if case[2] == "u8" else sources(case)
        base = os.path.join(OUT, name)
        src = base + (".rul" if case[2] == "u8" else ".rux")
        open(src, "w").write(r)
        open(base + ".c", "w").write(cs)
        res, outs = {}, {}
        for col, d in [("rux", build)] + extra:
            exe = base + ".bin_" + col
            err = compile_rux(os.path.abspath(d), src, exe)
            if err:
                res[col] = "fail"
                print(f"# {name} {col}: {err.strip()}", file=sys.stderr)
                continue
            res[col], outs[col] = run(exe, reps)
        for col in ("O2", "O3"):
            if col in cols:
                exe = base + ".bin_" + col
                subprocess.run(["gcc", "-" + col, "-fwrapv", "-ffp-contract=off", "-o", exe, base + ".c"], check=True)
                res[col], outs[col] = run(exe, reps)
        vals = set(outs.values())
        if len(vals) > 1:
            print(f"# {name}: outputs differ {outs}", file=sys.stderr)
        row = [name, case[1], case[2]]
        for col in cols:
            v = res.get(col)
            row.append(v if isinstance(v, str) else f"{v * 1e9 / ops:.2f}")
        print("\t".join(row), flush=True)


main()
