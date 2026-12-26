# The math library of Rux

Four functions on whole numbers: `math::min`, `math::max`, `math::ilog2`, `math::pow2`. They are ordinary Rux functions that run. Their laws are theorems in Lean.
The two tables of this file are the only source of the names, the domains and the laws. `selfhost/math/check_math.sh` reads the tables and compares them with the
Rux contracts and with the Lean theorems.

| Part | Place |
|---|---|
| The tables | this file, sections Functions and Laws |
| The Rux library | `selfhost/math/math.rux` |
| The Lean theorems | `RulSem/Math.lean` of the repository `lean-proof` |
| The gate | `selfhost/math/check_math.sh`, which uses `selfhost/math/table.py` |
| The tests | `selfhost/math/tests` |

Use it from a program with the option `--lib=selfhost`:

```
use math.math

entry fn main() -> i64 {
  return math::ilog2(1000)
}
```

## Functions

| Function | Parameters | Domain | Largest value | Value | Other arguments |
|---|---|---|---|---|---|
| `math::min` | `a: i64, b: i64` | - | - | - | there are none |
| `math::max` | `a: i64, b: i64` | - | - | - | there are none |
| `math::ilog2` | `n: i64` | `1 <= n` | `n <= 9223372036854775807` | - | 0 and negative numbers are refused |
| `math::pow2` | `k: i64` | `0 <= k and k <= 62` | - | `pow2(k)` | negative numbers and numbers from 63 are refused |

- Domain: the `requires` of the function. An argument outside it gives no value. `rulc` refuses a program when the proof kernel cannot show that the argument is in the
  domain. A program built with `--no-kernel` stops with exit code 63 at the call.
- Largest value: a limit that the type gives, so the contract does not repeat it. `pow2` ends at 62 because 2 to the power 63 is not an `i64`.
- Value: what the result is equal to, when a contract can say it. A contract can name `pow2`, as the `spec fn power` of the library.

## Laws

In a statement `min`, `max`, `ilog2` and `pow2` are the mathematical functions on whole numbers of any size. `P and Q => R` means: if P and Q then R. `/` rounds down;
it is used only for positive numbers.

| Law | Function | Statement | Contract |
|---|---|---|---|
| `min_le_left` | `min` | `min(a, b) <= a` | yes |
| `min_le_right` | `min` | `min(a, b) <= b` | yes |
| `min_eq_left` | `min` | `a <= b => min(a, b) == a` | yes |
| `min_eq_right` | `min` | `b <= a => min(a, b) == b` | yes |
| `min_greatest` | `min` | `c <= a and c <= b => c <= min(a, b)` | no |
| `min_only` | `min` | `(r == a or b < a) and (r == b or a < b) => r == min(a, b)` | no |
| `max_ge_left` | `max` | `a <= max(a, b)` | yes |
| `max_ge_right` | `max` | `b <= max(a, b)` | yes |
| `max_eq_left` | `max` | `b <= a => max(a, b) == a` | yes |
| `max_eq_right` | `max` | `a <= b => max(a, b) == b` | yes |
| `max_least` | `max` | `a <= c and b <= c => max(a, b) <= c` | no |
| `max_only` | `max` | `(r == a or a < b) and (r == b or b < a) => r == max(a, b)` | no |
| `max_from_min` | `max` | `max(a, b) == a + b - min(a, b)` | no |
| `pow2_zero` | `pow2` | `pow2(0) == 1` | spec |
| `pow2_one` | `pow2` | `pow2(1) == 2` | spec |
| `pow2_step` | `pow2` | `2 <= k => pow2(k) == 2 * pow2(k - 1)` | spec |
| `pow2_gt` | `pow2` | `0 <= k => k < pow2(k)` | yes |
| `pow2_succ` | `pow2` | `0 <= k => pow2(k + 1) == 2 * pow2(k)` | no |
| `pow2_mono` | `pow2` | `0 <= j and j <= k => pow2(j) <= pow2(k)` | no |
| `pow2_fits` | `pow2` | `0 <= k and k <= 62 => pow2(k) <= 9223372036854775807` | no |
| `ilog2_nonneg` | `ilog2` | `1 <= n => 0 <= ilog2(n)` | yes |
| `ilog2_le_62` | `ilog2` | `1 <= n and n <= 9223372036854775807 => ilog2(n) <= 62` | yes |
| `pow2_ilog2_le` | `ilog2` | `1 <= n => pow2(ilog2(n)) <= n` | yes |
| `lt_pow2_ilog2` | `ilog2` | `1 <= n => n < pow2(ilog2(n) + 1)` | yes |
| `le_ilog2` | `ilog2` | `1 <= n and 0 <= k and pow2(k) <= n => k <= ilog2(n)` | no |
| `ilog2_le` | `ilog2` | `1 <= n and 0 <= k and n < pow2(k + 1) => ilog2(n) <= k` | no |
| `ilog2_mono` | `ilog2` | `1 <= a and a <= b => ilog2(a) <= ilog2(b)` | no |
| `ilog2_half` | `ilog2` | `2 <= n => ilog2(n / 2) == ilog2(n) - 1` | no |
| `ilog2_pow2` | `ilog2` | `0 <= k => ilog2(pow2(k)) == k` | no |
| `ilog2_only` | `ilog2` | `1 <= n and 0 <= r and pow2(r) <= n and n < pow2(r + 1) => r == ilog2(n)` | no |

Contract says where the law is, besides Lean:

- `yes`: an `ensures` of the Rux function. The call of the function is written `result`, `pow2` is written `power`, conditions of the domain are left out, and
  `P => R` is written `R || not P` with the comparison turned round, for example `result == a || b < a`.
- `spec`: a line of the `spec fn power` of the library.
- `no`: only in Lean. The law speaks about a second call or a second number, which a contract cannot do.
