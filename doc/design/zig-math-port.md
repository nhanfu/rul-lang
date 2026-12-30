# Porting Zig's std.math to Rux

Status of the port of Zig 0.14's `lib/std/math` (`/usr/lib/zig0.14/lib/std/math`, the reference used by the tests).
The port is in these modules:

| Module | File | Values | Tests |
|---|---|---|---|
| `zig.math` | `stdlib/zig/math.rux` | integers (i64) | `rux/tests/rux/std_math.rux`, expectations from `rux/tests/rux/zigref/std_math.zig` |
| `rux.zmath` | `rux/zmath.rux` | binary64 bits held in an i64, as `rux/softf64.rux` | `rux/tests/rux/zmath.rux`, expectations from `rux/tests/rux/zigref/zmath.zig` |

The binary64 modules are not in `stdlib/`: their arithmetic goes through `softf64` and is not proved, and `stdlib/` modules
must pass `rux/check_modules.sh`. The Zig reference programs and their generators (`rux/tests/rux/zigref/`) were removed
from the tree; the expected values in the tests stay, and the removed files are in git history before the removal commit.

Rule of the port: each Zig function is ported with the same operation order (Zig does not contract `a*b+c` into an FMA
unless asked), so the results are the bits Zig gives. Errors that Zig returns become `std::panic()` in `zig.math`.

## binary64

Modules (all in `rux/`, not in `stdlib/`: they go through `softf64`, which is not proved). Each has a test file under
`rux/tests/rux/` and a generator in `rux/tests/rux/zigref/` that writes the Zig reference and the expectations.

| Module | Functions | Reference |
|---|---|---|
| `rux.zmath` | bit helpers, `ldexp`/`scalbn`, `frexp`, `ilogb`, `modf`, `nextafter`, `sqrt`, `expm1`, `log1p`, `tanh`, `atanh` | `zmath.zig` (`gen_zmath.py`) |
| `rux.zmath_trig` | `cbrt`, `atan`, `atan2`, `asin`, `acos` | `zmath_trig.zig` |
| `rux.zmath_libm` | `exp`, `log`, `log2`, `log10` | `zmath_libm.zig` (`gen_zmath_libm.py`) |
| `rux.zmath_sin` | `sin64`, `cos64`, `tan64` (|x| < 2^20 pi/2 only) | `zmath_sin.zig` |
| `rux.zmath_hyp` | `sinh64`, `cosh64`, `asinh64`, `acosh64` | `zmath_hyp.zig` |
| `rux.zmath_pow` | `pow64` | `zmath_pow.zig` |
| `rux.zmath_round` | `round64` | `zmath_round.zig` |
| `rux.zmath_fma` | `fma64` (`@mulAdd`, correctly rounded) | `zmath_fma.zig` |
| `rux.zmath_hypot` | `hypot64` | `zmath_hypot.zig` |

Every test is bit-exact against Zig 0.14's run-time result (`rt()` keeps the inputs from being folded at compile time).

Where the functions come from. Zig's `@exp`, `@log`, `@log2`, `@log10`, `@sin`, `@cos`, `@tan`, `@exp2`, `@round` and
`@mulAdd` are not Zig code in `lib/std/math`, but they are in `lib/compiler_rt` (`exp.zig`, `log.zig`, `sin.zig`,
`fma.zig`, ...). The reference binaries are static and take their symbols from compiler_rt, so the ports follow those
files. An earlier note said these were libm functions with no source; that was wrong.

| Zig function | Status | Note |
|---|---|---|
| `copysign`, `signbit`, `isNan`, `isInf`, `isFinite`, `isNormal`, ... | done | |
| `ldexp`, `scalbn`, `frexp`, `ilogb`, `modf`, `nextAfter`, `sqrt` | done | `frexp` and `modf` are two functions each (no tuples in Rux) |
| `log1p`, `expm1`, `tanh`, `atanh` | done | fdlibm, bit-exact |
| `cbrt`, `atan`, `atan2`, `asin`, `acos` | done | bit-exact |
| `exp`, `log`, `log2`, `log10` | done | compiler_rt, bit-exact |
| `sin`, `cos`, `tan` | done | all finite |x| (binary64): `rem_pio2_large` is `zmath_big` (prec 1), its 690-entry table is `zmath_pio2_table` and `zmath_pio2_table_hi` |
| `sinh`, `cosh`, `asinh`, `acosh` | done | bit-exact |
| `pow` (f64) | done | bit-exact; `softf64::f2i` covers |x| < 2^53 only, so `zmath_pow` has its own `int63` |
| `hypot` | done | bit-exact, on the exact fma |
| `@mulAdd` (fma) | done | exact: 128-bit product, 127-bit frame with a sticky bit, one rounding through `softf64::fpack` |
| `@round` | done | compiler_rt `round.zig` |
| `@exp2` | done | `zmath_exp2`, bit-exact on 758 inputs. The earlier mismatch came from a wrong reading of the table and of the low 32 bits of `x + redux` (the table is `exp2dt`, 512 values, with `z -= eps`) |
| `gamma` | done | `zmath_gamma`, bit-exact on 676 inputs (`gamma.zig`, f64 case), calls `exp`, `pow`, `sin`, `cos` |
| `lgamma` | done | `zmath_lgamma` (f64) and `zmath32_lgamma` (f32), bit-exact, see the f32 row |
| `complex` (f64 and f32) | done | `rux/zmath_complex.rux` (f64) and `rux/zmath32_complex.rux` (f32): every function of complex.zig and complex/*.zig; bit-exact on 17024 (f64) and 19936 (f32) expectations. `big` is out of scope by the user's decision (not ported; to be planned later). |
| `log_int` (integers) | done | `stdlib/zig/math.rux`, `log_int(base, x)`, tested against Zig in `std_math.rux` |
| `float.zig` (`floatMin`, `floatEps`, ...) | used | constants written as bits where needed |
| f32 versions | started | `rux/zmath32.rux`: `to32`/`to64` (binary64 <-> binary32 bits, ties to even, subnormals), `negf`, `is_nan32`, `exp2f`, bit-exact on 523 inputs. `rux/zmath32_trig.rux`: `sin32`, `cos32`, `tan32` (compiler_rt sin.zig, cos.zig, tan.zig, trig.zig's f32 kernels, rem_pio2f), bit-exact on 2160 inputs. `rux/zmath32_log.rux`: `logf32`, `log2f32`, `log10f32` (log.zig, log2.zig, log10.zig, every operation in binary32), bit-exact on 510 inputs each. `rux/zmath32_exp.rux`: `expf32` (exp.zig, every operation in binary32), bit-exact on 503 inputs. `rux/zmath32_pow.rux`: `pow32`, std.math.pow at f32 (its modf, frexp, isOddInteger, scalbn at f32; expf32 and logf32), bit-exact on 2060 inputs. `rux/zmath32_round.rux`: `floorf32`, `ceilf32`, `truncf32`, `roundf32`, `fabsf32` (exact), bit-exact on 1900 inputs. `rux/zmath32_hypot.rux`: `hypot32` (std.math.hypot at f32: fma64, fsqrt, one rounding to f32), bit-exact on 552 inputs. `rux/zmath32_fma.rux`: `fmaf32` (compiler_rt fmaf: the exact product, one binary64 sum, then to f32), bit-exact on 570 triples. `rux/zmath32_cbrt.rux`: `cbrt32` (std.math.cbrt at f32: binary64 Newton steps, one rounding), bit-exact on 518 inputs. `rux/zmath32_atan.rux`: `atan32`, `asin32`, `acos32`, `atan2_32` (Zig's std atan, asin, acos, atan2 at f32, every operation in binary32), bit-exact on 1073 inputs. `rux/zmath32_hyp.rux`: `expm1_32`, `log1p_32`, `expo2_32`, `sinh32`, `cosh32`, `tanh32`, `asinh32`, `acosh32`, `atanh32` (Zig's std at f32, every operation in binary32; exp and log via expf32 and logf32), bit-exact on 2368 inputs; expm1 inputs below -88 are left out because Zig's safe build panics there (2^k with k <= -127). `rux/zmath32_bits.rux`: `copysign32`, `ilogb32`, `frexp32_sig`/`frexp32_exp`, `modf32_ipart`/`modf32_fpart`, `ldexp32`, `nextafter32` (the generic std.math code at f32), bit-exact on 16120 cases. `rux/zmath32_gamma.rux`: `gamma32` (std.math.gamma at f32, every operation in binary32), bit-exact on 709 inputs. Each f32 operation is done in binary64 and rounded by `to32` (correct for + - * /). `rux/zmath_lgamma.rux` and `rux/zmath32_lgamma.rux`: `lgamma64`, `lgamma32` (std.math.lgamma, gamma.zig), bit-exact on 686 and 582 inputs. Not ported: `complex.zig` and `big.zig`, which are types rather than functions. |

## integers (`zig.math`)

Done: `clamp`, `abs`, `sign`, `divTrunc`, `divFloor`, `divCeil`, `rem`, `mod`, `isPowerOfTwo`, `floorPowerOfTwo`,
`ceilPowerOfTwo`, `log2Int`, `log2IntCeil`, the `add`/`sub`/`mul` checks and saturating forms, `powi`, `gcd`, `lcm`,
`isqrt`. Zig 0.14 has no `abs`, `sign`, `lcm` or saturating forms; the reference is then a builtin or a definition
(see the header of `zigref/gen_std_math.py`).

## Open items

1. f32 versions of the rest: none listed here any more (see the status table for what is left outside the f32 list). The f32 variants of those compiler_rt files are separate sources.
