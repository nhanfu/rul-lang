#!/usr/bin/env python3
"""Replaces the bodies of a few functions in the C that rul2c.py made with what a Rux builtin would compile
to: unsigned 64-bit divide, multiply with overflow flag, high half of a multiply, 8-byte load, SSE2 byte
scan. A measuring tool: it shows how much of the gap to C++ each missing builtin explains.

usage: builtins_sim.py MODULE < module.c   (MODULE names a directory of examples/ftlc; others pass through)
"""
import re, sys
def body(src, name, new):
    m = re.search(r"^static [^\n;]*int64_t f_%s\(([^)]*)\) \{\n.*?^\}\n" % name, src, re.M | re.S)
    head = src[m.start():src.index("{", m.start())]
    return src[:m.start()] + head + "{\n" + new + "\n}\n" + src[m.end():]
mod, src = sys.argv[1], sys.stdin.read()
if mod == "hasher":
    src = body(src, "mulhi", "  return (int64_t)(uint64_t)(((unsigned __int128)(uint64_t)p0 * (uint64_t)p1) >> 64);")
    for fn, reg, n in (("word_1", "r2", 16), ("word_2", "r0", 1048576)):
        src = body(src, fn, "  int64_t x; if ((uint64_t)p0 + 8 > %du) exit(71); __builtin_memcpy(&x, %s + p0, 8); return x;" % (n, reg))
if mod == "intarith":
    src = body(src, "udiv", "  return (int64_t)((uint64_t)p0 / (uint64_t)p1);")
    src = body(src, "mul_ovf", "  int64_t r; return __builtin_mul_overflow(p0, p1, &r);")
if mod == "scan":
    src = "#include <emmintrin.h>\n" + body(src, "find3", """  int64_t i = p0; __m128i a = _mm_set1_epi8(p2), b = _mm_set1_epi8(p2 >> 8), c = _mm_set1_epi8(p2 >> 16);
  if (p1 > 4194304 || i < 0) exit(71);
  for (; i + 16 <= p1; i += 16) {
    __m128i w = _mm_loadu_si128((const __m128i*)(r0 + i));
    int z = _mm_movemask_epi8(_mm_or_si128(_mm_or_si128(_mm_cmpeq_epi8(w, a), _mm_cmpeq_epi8(w, b)), _mm_cmpeq_epi8(w, c)));
    if (z) return i + __builtin_ctz(z);
  }
  for (; i < p1; i++) { uint8_t x = r0[i]; if (x == (uint8_t)p2 || x == (uint8_t)(p2 >> 8) || x == (uint8_t)(p2 >> 16)) return i; }
  return p1;""")
    src = body(src, "count_byte", """  int64_t n = 0, i = p0; __m128i v = _mm_set1_epi8(p2);
  if (p1 > 4194304 || i < 0) exit(71);
  for (; i + 16 <= p1; i += 16) n += __builtin_popcount(_mm_movemask_epi8(_mm_cmpeq_epi8(_mm_loadu_si128((const __m128i*)(r0 + i)), v)));
  for (; i < p1; i++) n += r0[i] == (uint8_t)p2;
  return n;""")
print(src)
