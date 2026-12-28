# Writes rux/zmath_gamma.rux from the Zig 0.14 gamma.zig constants (the series is unrolled in the same operation order).
# Reads the constants from /usr/lib/zig0.14/lib/std/math/gamma.zig. Run: python3 rux/tests/rux/zigref/gen_zmath_gamma_module.py
import struct
from pathlib import Path

ZIG = Path("/usr/lib/zig0.14/lib/std/math/gamma.zig")
OUT = Path(__file__).resolve().parents[3] / "zmath_gamma.rux"


def h(v):
    return "0x%016X" % struct.unpack("<Q", struct.pack("<d", v))[0]


def consts():
    src = ZIG.read_text()

    def arr(name):
        i = src.index(name)
        j = src.index("};", i)
        body = src[src.index("{", i) + 1:j]
        return [l.split("//")[0].strip().rstrip(",") for l in body.split("\n") if l.split("//")[0].strip().rstrip(",")]

    num = [h(float(x)) for x in arr("const numerator")]
    den = [h(float(x)) for x in arr("const denominator")]
    tab = [h(float("inf")) if "inf" in x else h(float(x)) for x in arr("const integer_result_table")]
    lanczos = 6.024680040776729583740234375
    return {"NUM": num, "DEN": den, "TAB": tab, "LANC": h(lanczos), "LMH": h(lanczos - 0.5), "PI": h(3.141592653589793)}


K = consts()
N=K['NUM']; D=K['DEN']; T=K['TAB']
def horner():  # a < 8: num = num*a + N[i] from the top index
    L=[f"  num = {N[12]}", f"  den = {D[12]}"]
    for i in range(11,-1,-1):
        L.append(f"  num = softf64::fadd(softf64::fmul(num, a), {N[i]})")
        L.append(f"  den = softf64::fadd(softf64::fmul(den, a), {D[i]})")
    return L
def forward():  # a >= 8: num = num/a + N[i] from the bottom index
    L=[f"  num = {N[0]}", f"  den = {D[0]}"]
    for i in range(1,13):
        L.append(f"  num = softf64::fadd(softf64::fdiv(num, a), {N[i]})")
        L.append(f"  den = softf64::fadd(softf64::fdiv(den, a), {D[i]})")
    return L
def tree(lo,hi,ind):
    pad='  '*ind
    if hi-lo==1: return [f"{pad}return {T[lo]}"]
    mid=(lo+hi)//2
    return [f"{pad}if i < {mid} {{"]+tree(lo,mid,ind+1)+[f"{pad}}}"]+tree(mid,hi,ind)
head='''# rux/zmath_gamma.rux: Zig 0.14's gamma for binary64 on the bits of an f64 held in an i64 (as rux/zmath.rux). The
# function is lib/std/math/gamma.zig (the f64 case: the integer table, the Lanczos series and the reflection), with the
# same operation order, so the bits agree. It uses zmath_libm's exp, zmath_pow's pow64 and zmath_sin's sin64 and cos64,
# as Zig's gamma uses @exp, std.math.pow, @sin and @cos. The coefficients are the Zig literals as bit patterns.
#
# Not proved: built like softf64, without the proof kernel; it is not in stdlib/.

use rux.softf64
use rux.zmath
use rux.zmath_libm
use rux.zmath_pow
use rux.zmath_sin

# the remainder of x by 2 (exact: 2 is a power of two), as @rem(x, 2)
fn rem2(x: i64) -> i64 {
  let q = zmath::ftrunc(softf64::fdiv(x, 0x4000000000000000))
  return softf64::fsub(x, softf64::fmul(0x4000000000000000, q))
}

# @mod(x, 2) for binary64: @rem(x, 2), and 2 added when that is negative (as Zig's @mod does: no rounding for x >= 0)
fn mod2(x: i64) -> i64 {
  let r = rem2(x)
  if softf64::fcmp(r, 0, 1) == 1 {
    return softf64::fadd(r, 0x4000000000000000)
  }
  return r
}

# integer_result_table of gamma.zig: entry i is gamma(i) = (i - 1)!, for 0 <= i < 23 (entry 0 is +inf)
fn int_table(i: i64) -> i64 {
'''
series=["","# the series of gamma.zig for |x| (series), the loop written out with its coefficients",
        "fn series64(a: i64) -> i64 {","  var num = 0","  var den = 0",
        "  if softf64::fcmp(a, 0x4020000000000000, 1) == 1 {"]+horner()+["  } else {"]+forward()+["  }",
        "  return softf64::fdiv(num, den)","}",""]
sinpi='''
# sinpi(x) of gamma.zig, for binary64
fn sinpi64(x: i64) -> i64 {
  let xmod2 = mod2(x)
  let n = (softf64::f2i(softf64::fmul(0x4010000000000000, xmod2)) + 1) / 2
  let y = softf64::fsub(xmod2, softf64::fmul(0x3FE0000000000000, softf64::fcast(n)))
  let py = softf64::fmul(@PI@, y)
  if n == 0 || n == 4 {
    return zmath_sin::sin64(py)
  }
  if n == 1 {
    return zmath_sin::cos64(py)
  }
  if n == 2 {
    return zmath_sin::sin64(py) ^ 0x8000000000000000
  }
  return zmath_sin::cos64(py) ^ 0x8000000000000000
}

# gamma(x) for binary64 (gamma.zig, f64)
fn gamma64(x: i64) -> i64 {
  if zmath::ftrunc(x) == x {
    if softf64::fcmp(x, 0, 1) == 1 {
      return 0x7FF8000000000000
    }
    if (x & 0x7FFFFFFFFFFFFFFF) == 0 {
      return softf64::fdiv(0x3FF0000000000000, x)
    }
    if softf64::fcmp(x, 0x4037000000000000, 1) == 1 {
      return int_table(softf64::f2i(x))
    }
  }
  if softf64::fcmp(x, 0xC067000000000000, 1) == 1 {
    if softf64::fcmp(mod2(x), 0x3FF0000000000000, 0) == 1 {
      return 0x8000000000000000
    }
    return 0
  }
  if softf64::fcmp(x, 0x4065800000000000, 0) == 1 {
    return 0x7FF0000000000000
  }
  let ab = x & 0x7FFFFFFFFFFFFFFF
  if softf64::fcmp(ab, 0x3C90000000000000, 1) == 1 {
    return softf64::fdiv(0x3FF0000000000000, x)
  }
  let base = softf64::fadd(ab, @LMH@)
  let exponent = softf64::fsub(ab, 0x3FE0000000000000)
  var e = softf64::fsub(softf64::fsub(base, @LMH@), ab)
  if softf64::fcmp(ab, @LMH@, 0) == 1 {
    e = softf64::fsub(softf64::fsub(base, ab), @LMH@)
  }
  let correction = softf64::fdiv(softf64::fmul(@LANC@, e), base)
  let initial = softf64::fmul(series64(ab), zmath_libm::exp(base ^ 0x8000000000000000))
  if (x >> 63) != 0 {
    let reflected = softf64::fdiv(@PI@ ^ 0x8000000000000000, softf64::fmul(softf64::fmul(ab, sinpi64(ab)), initial))
    let corrected = softf64::fsub(reflected, softf64::fmul(reflected, correction))
    let hp = zmath_pow::pow64(base, softf64::fmul(0xBFE0000000000000, exponent))
    return softf64::fmul(softf64::fmul(corrected, hp), hp)
  }
  let corrected = softf64::fadd(initial, softf64::fmul(initial, correction))
  let hp = zmath_pow::pow64(base, softf64::fmul(0x3FE0000000000000, exponent))
  return softf64::fmul(softf64::fmul(corrected, hp), hp)
}
'''
def tree_fn():
    return tree(0,23,1)+["  return 0","}",""]
text=head+"\n".join(tree_fn())+"\n"+"\n".join(series)+sinpi
for k,v in {'@PI@':K['PI'],'@LANC@':K['LANC'],'@LMH@':K['LMH']}.items():
    text=text.replace(k,v)
OUT.write_text(text)
print('lines', text.count('\n'))
