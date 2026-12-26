# Sorting programs

Each program sorts a fixed array of 8 values and returns the sorted digits as one number, which the program writes to standard output as 8 bytes. The exit code is 1 when a value
is smaller than the one before it, and 2 when `counting` meets a value outside 0 to 9.

| Program | Output | Cost clause, for `1 <= n && n <= 8` |
|---|---|---|
| `insertion.rux` | 12345789 | `6 * n * n - 2 * n + 3` |
| `selection.rux` | 12345789 | `5 * n * n + 3 * n + 3` |
| `bubble.rux` | 12345789 | `6 * n * n - 2 * n + 3` |
| `counting.rux` | 2357799 (the first digit is 0) | `46 * n + 78` |

Proved when `rulc` builds the program, for every array: each index is inside its region, and no run takes more steps than the cost clause.
Tested, not proved: the result is in order and has the same values as the input. The gate is `selfhost/check_sort.sh`.

Two rules of Rux shape these programs:

- `&&` evaluates both sides. `while 0 < j && a[j - 1] > a[j]` reads `a[-1]` when `j` is 0, so `insertion.rux` tests the order in the body, with `break if`.
- After an `if`, the proof knows nothing about a variable that the `if` assigns. Only an `if` at the end of a loop body is followed on both paths, so `selection.rux` adds 1 to `j`
  before the `if` that assigns `m`.
