# Porting Zig's std.math to Rux

Status of the port of Zig 0.14's `lib/std/math` (`/usr/lib/zig0.14/lib/std/math`, the reference used by the tests).
The port is in these modules:

| Module | File | Values | Tests |
|---|---|---|---|
| `zig.math` | `stdlib/zig/math.rux` | integers (i64) | `rux/tests/rux/std_math.rux`, expectations from `rux/tests/rux/zigref/std_math.zig` |
| `rux.zmath` | `rux/zmath.rux` | binary64 bits held in an i64, as `rux/softf64.rux` | `rux/tests/rux/zmath.rux`, expectations from `rux/tests/rux/zigref/zmath.zig` |

The binary64 modules are not in `stdlib/`: their arithmetic goes through `softf64` and is not proved, and `stdlib/` modules
must pass `rux/check_modules.sh`. Generators are in `rux/tests/rux/zigref/` (run them to regenerate the reference and the
tests; they need Zig 0.14, `ZIG=path`).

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
| `sin`, `cos`, `tan` | done below 2^20 pi/2 | `rem_pio2_large` (compiler_rt `rem_pio2_large.zig`, a table of 66 entries) is not ported: for larger |x| the result is wrong |
| `sinh`, `cosh`, `asinh`, `acosh` | done | bit-exact |
| `pow` (f64) | done | bit-exact; `softf64::f2i` covers |x| < 2^53 only, so `zmath_pow` has its own `int63` |
| `hypot` | done | bit-exact, on the exact fma |
| `@mulAdd` (fma) | done | exact: 128-bit product, 127-bit frame with a sticky bit, one rounding through `softf64::fpack` |
| `@round` | done | compiler_rt `round.zig` |
| `@exp2` | open | compiler_rt `exp2.zig` has a 512-entry table. Reading it as written does not reproduce Zig's results (errors up to 7000 ulp in my reading, 1-2 ulp with a signed tail); a glibc `exp2` agrees with Zig to 1 ulp on 726 inputs. Not ported. |
| `gamma` | todo | pure Zig (`gamma.zig`), calls the functions above |
| `float.zig` (`floatMin`, `floatEps`, ...) | used | constants written as bits where needed |
| f32 versions | todo | `rux.zmath*` take only binary64 |

## integers (`zig.math`)

Done: `clamp`, `abs`, `sign`, `divTrunc`, `divFloor`, `divCeil`, `rem`, `mod`, `isPowerOfTwo`, `floorPowerOfTwo`,
`ceilPowerOfTwo`, `log2Int`, `log2IntCeil`, the `add`/`sub`/`mul` checks and saturating forms, `powi`, `gcd`, `lcm`,
`isqrt`. Zig 0.14 has no `abs`, `sign`, `lcm` or saturating forms; the reference is then a builtin or a definition
(see the header of `zigref/gen_std_math.py`).

## Open items

1. `rem_pio2_large` for sin, cos and tan (|x| >= 2^20 pi/2): compiler_rt's `rem_pio2_large.zig` with its table.
2. `exp2`: the table reading above does not match Zig's runtime results; the cause is not found.
3. `gamma` (pure Zig, calls `sin`, `cos`, `log`, `exp`).
4. f32 versions.
