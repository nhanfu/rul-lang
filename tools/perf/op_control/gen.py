import os
RUX_HEAD = '''cap STDIO|DIVERGE

arena outb: u8 slot 0 len 32

fn put_hex(v: i64) -> i64 {
  var i = 0
  while i < 16 {
    let d = (v >> (60 - i * 4)) & 15
    if d < 10 {
      outb[i] = u8(48 + d)
    } else {
      outb[i] = u8(87 + d)
    }
    i += 1
  }
  outb[16] = u8(10)
  sys_write(1, outb, 0, 17)
  return 0
}
'''
C_HEAD = '''#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
'''
def emit(name, note, rfuncs, rmain, cfuncs, cmain):
    open(name + ".rux", "w").write("# " + note + "\n" + RUX_HEAD + rfuncs + "\nentry fn main() -> i64 {\n" + rmain + "  put_hex(s)\n  sys_exit(0)\n  return 0\n}\n")
    open(name + ".c", "w").write("/* " + note + " */\n" + C_HEAD + cfuncs + "\nint main(int argc, char **argv) {\n  (void)argv;\n" + cmain + "  printf(\"%016llx\\n\", (unsigned long long)s);\n  return 0;\n}\n")

LCG = "x = x * 6364136223846793005 + 1442695040888963407"
CLCG = "x = x * A + B;"

emit("loop", "Loop, BrIf, Br, Block: a counted loop with one dependent operation",
 "", """  var s = sys_argc()
  var i = 0
  while i < 400000000 {
    s = (s ^ i) * 31
    i += 1
  }
""", "", """  u64 s = argc - 1;
  for (i64 i = 0; i < 400000000; i++) s = (s ^ i) * 31;
""")

emit("loop_bound", "Loop with a @bound (loop fuel, trap 70), entered 400 times; C has no such count",
 "", """  var s = sys_argc()
  var j = 0
  while j < 400 {
    var i = 0
    while i < 999999 @bound(1000000) {
      s = (s ^ i) * 31
      i += 1
    }
    j += 1
  }
""", "", """  u64 s = argc - 1;
  for (i64 j = 0; j < 400; j++) for (i64 i = 0; i < 999999; i++) s = (s ^ i) * 31;
""")

emit("if_else", "If/Else/End on an unpredictable bit",
 "", f"""  var x = sys_argc() + 1
  var s = 0
  var i = 0
  while i < 100000000 {{
    {LCG}
    if ((x >> 40) & 1) == 1 {{
      s += x >> 3
    }} else {{
      s = s ^ (x >> 5)
    }}
    i += 1
  }}
""", "", f"""  u64 x = argc, s = 0;
  for (i64 i = 0; i < 100000000; i++) {{
    {CLCG}
    if ((x >> 40) & 1) s += x >> 3; else s ^= x >> 5;
  }}
""")

emit("if_min", "If without Else that updates one local, unpredictable (a running minimum of noise)",
 "", f"""  var x = sys_argc() + 1
  var s = 0
  var m = 0
  var i = 0
  while i < 100000000 {{
    {LCG}
    let v = x >> 34
    if v < m {{
      m = v
    }}
    if ((x >> 50) & 1) == 1 {{
      m = m + 100000
    }}
    s += m
    i += 1
  }}
""", "", f"""  u64 x = argc, s = 0; i64 m = 0;
  for (i64 i = 0; i < 100000000; i++) {{
    {CLCG}
    i64 v = x >> 34;
    if (v < m) m = v;
    if ((x >> 50) & 1) m += 100000;
    s += m;
  }}
""")

emit("if_expr", "if as a value: If/Else/End with a result",
 "", f"""  var x = sys_argc() + 1
  var s = 0
  var i = 0
  while i < 100000000 {{
    {LCG}
    let v = if ((x >> 40) & 1) == 1 @sig(i64) {{ x >> 3 }} else {{ x >> 7 }}
    s += v
    i += 1
  }}
""", "", f"""  u64 x = argc, s = 0;
  for (i64 i = 0; i < 100000000; i++) {{
    {CLCG}
    u64 v = ((x >> 40) & 1) ? x >> 3 : x >> 7;
    s += v;
  }}
""")

emit("br_exit", "Br out of two loops and continue: BrIf and Br to several depths",
 "", """  var s = sys_argc()
  var i = 0
  while i < 20000000 {
    var j = 0
    loop {
      j += 1
      if j > 16 { break }
      if ((i + j) & 3) == 0 { continue }
      if ((i ^ j) & 15) == 7 { break }
      s += j
    }
    i += 1
  }
""", "", """  u64 s = argc - 1;
  for (i64 i = 0; i < 20000000; i++) {
    i64 j = 0;
    for (;;) {
      j++;
      if (j > 16) break;
      if (((i + j) & 3) == 0) continue;
      if (((i ^ j) & 15) == 7) break;
      s += j;
    }
  }
""")

arms = ["s += i", "s = s ^ (s << 7)", "s = s * 3 + 1", "s -= i >> 2", "s = s ^ (s >> 11)", "s += 40503", "s = s | 1", "s = s * 2654435761"]
carms = ["s += i;", "s ^= s << 7;", "s = s * 3 + 1;", "s -= i >> 2;", "s ^= s >> 11;", "s += 40503;", "s |= 1;", "s *= 2654435761ULL;"]
rsw = "".join(f"      {k} => {{ {a} }}\n" for k, a in enumerate(arms[:-1])) + f"      else => {{ {arms[-1]} }}\n"
csw = "".join(f"    case {k}: {a} break;\n" for k, a in enumerate(carms[:-1])) + f"    default: {carms[-1]} break;\n"
emit("br_table", "BrTable: a switch of 8 arms on unpredictable values",
 "", f"""  var x = sys_argc() + 1
  var s = 0
  var i = 0
  while i < 50000000 {{
    {LCG}
    let op = (x >> 40) & 7
    switch op {{
{rsw}    }}
    i += 1
  }}
""", "", f"""  u64 x = argc, s = 0;
  for (u64 i = 0; i < 50000000; i++) {{
    {CLCG}
    u64 op = (x >> 40) & 7;
    switch (op) {{
{csw}    }}
  }}
""")

emit("call_small", "Call of a small function (inlined by both)",
 """fn mix(a: i64, b: i64) -> i64 {
  return (a ^ b) * 31 + (a >> 7)
}
""", """  var s = sys_argc()
  var i = 0
  while i < 200000000 {
    s = mix(s, i)
    i += 1
  }
""", """static u64 mix(u64 a, u64 b) { return (a ^ b) * 31 + (a >> 7); }
""", """  u64 s = argc - 1;
  for (i64 i = 0; i < 200000000; i++) s = mix(s, i);
""")

# a body of more than 80 nodes, so that Rux does not inline it; C is told not to
body = "".join(f"  h = h ^ (h >> {7 + k % 5})\n  h = h * {2654435761 + 2 * k}\n" for k in range(12))
cbody = "".join(f"  h = h ^ (h >> {7 + k % 5});\n  h = h * {2654435761 + 2 * k}ULL;\n" for k in range(12))
emit("call_big", "Call of a function too large to inline (about 100 nodes)",
 f"""fn big(a: i64, b: i64) -> i64 {{
  var h = a ^ b
{body}  return h
}}
""", """  var s = sys_argc()
  var i = 0
  while i < 20000000 {
    s = big(s, i)
    i += 1
  }
""", f"""NOINLINE static u64 big(u64 a, u64 b) {{
  u64 h = a ^ b;
{cbody}  return h;
}}
""", """  u64 s = argc - 1;
  for (i64 i = 0; i < 20000000; i++) s = big(s, i);
""")

emit("call_loop", "Call of a small function that holds a loop",
 """fn steps(a: i64, n: i64) -> i64 {
  var h = a
  var k = 0
  while k < n {
    h = (h ^ k) * 31
    k += 1
  }
  return h
}
""", """  var s = sys_argc()
  var i = 0
  while i < 40000000 {
    s = steps(s, i & 7)
    i += 1
  }
""", """static u64 steps(u64 a, i64 n) { u64 h = a; for (i64 k = 0; k < n; k++) h = (h ^ k) * 31; return h; }
""", """  u64 s = argc - 1;
  for (i64 i = 0; i < 40000000; i++) s = steps(s, i & 7);
""")

body4 = "".join(f"  h = h ^ (h >> {7 + k % 5})\n  h = h * {2654435761 + 2 * k}\n" for k in range(8))
cbody4 = "".join(f"  h = h ^ (h >> {7 + k % 5});\n  h = h * {2654435761 + 2 * k}ULL;\n" for k in range(8))
emit("call_args4", "CallArg: a call with 4 arguments, not inlined",
 f"""fn four(a: i64, b: i64, c: i64, d: i64) -> i64 {{
  var h = (a ^ b) + (c ^ d)
{body4}  return h
}}
""", """  var s = sys_argc()
  var i = 0
  while i < 30000000 {
    s = four(s, i, s >> 9, i * 3)
    i += 1
  }
""", f"""NOINLINE static u64 four(u64 a, u64 b, u64 c, u64 d) {{
  u64 h = (a ^ b) + (c ^ d);
{cbody4}  return h;
}}
""", """  u64 s = argc - 1;
  for (i64 i = 0; i < 30000000; i++) s = four(s, i, s >> 9, i * 3);
""")

emit("recursion", "Func, Call, Return in a recursion (fib): the checks of the call stack stay",
 """fn fib(n: i64) -> i64 {
  if n < 2 {
    return n
  }
  return fib(n - 1) + fib(n - 2)
}
""", """  var s = fib(34 + sys_argc())
""", """static u64 fib(i64 n) { if (n < 2) return n; return fib(n - 1) + fib(n - 2); }
""", """  u64 s = fib(34 + argc - 1);
""")

emit("call_return", "Return from inside a loop of a callee (a linear search)",
 """arena tab: i64 slot 1 len 64

fn find(key: i64) -> i64 {
  var k = 0
  while k < 64 {
    if tab[k] == key {
      return k
    }
    k += 1
  }
  return 0 - 1
}
""", """  var k = 0
  while k < 64 {
    tab[k] = (k * 37) & 63
    k += 1
  }
  var s = sys_argc()
  var i = 0
  while i < 10000000 {
    s += find((i * 11 + s) & 63)
    i += 1
  }
""", """static i64 tab[64];
static i64 find(i64 key) { for (i64 k = 0; k < 64; k++) if (tab[k] == key) return k; return -1; }
""", """  for (i64 k = 0; k < 64; k++) tab[k] = (k * 37) & 63;
  u64 s = argc - 1;
  for (i64 i = 0; i < 10000000; i++) s += find((i * 11 + s) & 63);
""")

ops = [("op0", "a + b"), ("op1", "a ^ (b << 3)"), ("op2", "a * 31 + b"), ("op3", "a - (b >> 2)")]
rops = "".join(f"fn {n}(a: i64, b: i64) -> i64 {{\n  return {e}\n}}\n" for n, e in ops) + "fntable ops = [op0, op1, op2, op3]\n"
cops = "".join(f"static u64 {n}(u64 a, u64 b) {{ return {e}; }}\n" for n, e in ops) + "static u64 (*const volatile ops[4])(u64, u64) = {op0, op1, op2, op3};\n"
emit("call_indirect", "CallIndirect through a table of 4, unpredictable entry", rops,
 f"""  var x = sys_argc() + 1
  var s = 0
  var i = 0
  while i < 40000000 {{
    {LCG}
    s = call ops[(x >> 40) & 3](s, i)
    i += 1
  }}
""", cops, f"""  u64 x = argc, s = 0;
  for (i64 i = 0; i < 40000000; i++) {{
    {CLCG}
    s = ops[(x >> 40) & 3](s, i);
  }}
""")
emit("call_indirect_same", "CallIndirect to the same entry every time (predictable)", rops,
 """  var s = 0
  let k = sys_argc() & 3
  var i = 0
  while i < 100000000 {
    s = call ops[k](s, i)
    i += 1
  }
""", cops, """  u64 s = 0;
  u64 k = (argc - 1) & 3;
  for (i64 i = 0; i < 100000000; i++) s = ops[k](s, i);
""")
