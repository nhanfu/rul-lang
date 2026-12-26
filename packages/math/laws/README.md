# Derived laws of min, ilog2 and pow2

Certificates of the laws that follow from the five accepted ones (`selfhost/design/cost-format.md`, section 2) and from the recurrence of `pow2`.
They are the output of `make.py` (`python3 make.py --write`); without `--write` it compares. The gate is `selfhost/check_cost.sh`: both checkers accept every file.
They stand in this directory and not one above, so that the count of `check_proof.sh` stays.

| File | Law of `selfhost/design/math-library.md` | Last claim |
|---|---|---|
| `pow2_pos` | `pow2_gt` | pow2(k) >= 1 for k >= 0 |
| `pow2_gt` | `pow2_gt` | k + 1 <= pow2(k) for k >= 0 |
| `pow2_succ` | `pow2_succ` | pow2(k + 1) = 2 * pow2(k) for k >= 0, one claim for each direction |
| `pow2_mono` | `pow2_mono` | pow2(j) <= pow2(t) for 0 <= j <= t |
| `le_ilog2` | `le_ilog2` | t <= ilog2(n) for n >= 1, t >= 0, pow2(t) <= n |
| `ilog2_le` | `ilog2_le` | ilog2(n) <= t for n >= 1, t >= 0, n < pow2(t + 1) |
| `ilog2_mono` | `ilog2_mono` | ilog2(a) <= ilog2(b) for 1 <= a <= b |
| `ilog2_half` | `ilog2_half` | ilog2(n / 2) = ilog2(n) - 1 for n >= 2, one claim for each direction; n / 2 is h with 2h <= n <= 2h + 1 |
| `min_le` | `min_le_left`, `min_le_right` | min(a, b) <= a, then min(a, b) <= b |
| `min_greatest` | `min_greatest` | c <= min(a, b) for c <= a and c <= b |

`max` needs no file: it is `a + b - min(a, b)`, so its laws are those of `min` with the signs turned.
