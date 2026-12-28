# Porting Zig's std.math to Rux

Status of the port of Zig 0.14's `lib/std/math` (`/usr/lib/zig0.14/lib/std/math`, the reference used by the tests).
Two modules hold it:

| Module | File | Values | Tests |
|---|---|---|---|
| `zig.math` | `stdlib/zig/math.rux` | integers (i64) | `rux/tests/rux/std_math.rux`, expectations from `rux/tests/rux/zigref/std_math.zig` |
| `rux.zmath` | `rux/zmath.rux` | binary64 bits held in an i64, as `rux/softf64.rux` | `rux/tests/rux/zmath.rux`, expectations from `rux/tests/rux/zigref/zmath.zig` |

`rux.zmath` is not in `stdlib/`: its arithmetic goes through `softf64` and is not proved, and `stdlib/` modules must pass
`rux/check_modules.sh`. Generators: `rux/tests/rux/zigref/gen_std_math.py` and `gen_zmath.py` (run them to regenerate
the reference and the tests; they need Zig 0.14, `ZIG=path`).

Rule of the port: each Zig function is ported with the same operation order (Zig does not contract `a*b+c` into an FMA
unless asked), so the results are the bits Zig gives. Errors that Zig returns become `std::panic()` in `zig.math`.

## binary64 (`rux.zmath`)

| Zig function | Status | Note |
|---|---|---|
| `copysign`, `signbit`, `isNan`, `isSignalNan`, `isInf`, `isFinite`, `isNormal`, `isPositiveZero`, `isNegativeZero` | done | integer operations on the bits |
| `ldexp`, `scalbn` | done | `scalbn` is `ldexp` in Zig |
| `frexp` | done | two functions: `frexp_significand`, `frexp_exponent` (Zig returns a struct; Rux has no tuple) |
| `ilogb` | done | |
| `modf` | done | two functions: `modf_ipart`, `modf_fpart` |
| `nextAfter` | done | `nextafter` |
| `sqrt` | done | `@sqrt` is correctly rounded: `softf64::fsqrt` gives the same bits |
| `log1p` | done | fdlibm |
| `expm1` | done | fdlibm |
| `tanh` | done | uses `expm1` |
| `atanh` | done | uses `log1p` |
| `sinh` | partial | the branch for `|x| < 709.78` is pure and can be ported; the rest uses `expo2`, which calls `@exp` |
| `cbrt` | todo | pure, 163 lines |
| `atan`, `atan2`, `asin`, `acos` | todo | pure (fdlibm); `asin` and `acos` call `@sqrt`, which is done |
| `hypot` | blocked | `@mulAdd`: needs an exact fused multiply-add in `softf64` |
| `log`, `log2`, `log10` | blocked | builtins `@log`, `@log2`, `@log10`: the platform libm, not Zig code |
| `exp`, `exp2` | blocked | builtin `@exp`: the platform libm |
| `pow` | blocked | `@exp` and `@log` |
| `expo2`, `cosh`, `asinh`, `acosh` | blocked | call `@exp` or `@log` |
| `gamma` | blocked | calls `@sin`, `@cos`, `@log`, `@exp` |
| `sin`, `cos`, `tan` | blocked | builtins: the platform libm |
| `float.zig` (`floatMin`, `floatEps`, ...) | todo | constants of each float type, not functions of the module |
| f32 versions (`log1p_32`, `expm1_32`, ...) | todo | `rux.zmath` takes only binary64 |

"Blocked" means the Zig source does not hold the algorithm. The reference is then the platform's libm (glibc on
Linux) and a bit-exact port needs the algorithm that libm uses, or a decision to accept a ulp tolerance against a named
algorithm. That decision is open; see the end of this note.

## integers (`zig.math`)

Done: `clamp`, `abs`, `sign`, `divTrunc`, `divFloor`, `divCeil`, `rem`, `mod`, `isPowerOfTwo`, `floorPowerOfTwo`,
`ceilPowerOfTwo`, `log2Int`, `log2IntCeil`, the `add`/`sub`/`mul` checks and saturating forms, `powi`, `gcd`, `lcm`,
`isqrt`. Zig 0.14 has no `abs`, `sign`, `lcm` or saturating forms; the reference is then a builtin or a definition
(see the header of `zigref/gen_std_math.py`).

## Open decisions

1. Blocked libm functions (`log`, `exp`, `pow`, `sin`, ...): port a named algorithm (for example fdlibm, the same family
   Zig's own functions come from) and test with a ulp bound, or fix a reference implementation of the libm in the tests.
2. `hypot` needs an exact `fma` in `softf64`. An exact fma is a 128-bit computation, like `fmul`.
3. Float `sinh` for large |x| and `cosh`, `asinh`, `acosh` depend on the decision 1.
