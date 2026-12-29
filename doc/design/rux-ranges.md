# Ranged arenas: a range on the elements of an arena

Date: 2026-12-29. Code: `rux/rx/rng.rux`, hooks in `rux/rx/obc.rux` and `rux/rx/spec.rux`. Tests: `rux/tests/proof/*rng*`.

## 1. Rule

```rux
arena bucket: i64 slot 1 len 65536 range 0..81921
```

`range LO..HI` (half open) states that every element of the arena is always in `[LO, HI)`.

- Each store `bucket[i] = v` has the obligations `v - LO >= 0` and `HI - 1 - v >= 0` (kind 29).
- Each read `bucket[i]` in a function body gives the two facts `x >= LO` and `x <= HI - 1` for the value read.

`LO` is `0` or `-N`; `HI` is positive; each is a literal or a constant; both are at most 2^24 in size. So the range
holds 0, and the zero fill of a fixed arena at program start satisfies it.

Why this is sound: take the first step of a run at which an element of a ranged arena leaves the range, or at which
another proved property fails. All reads before it saw elements in the range, so every fact used by the obligations of
that step holds, and the obligation of that step (a store) shows the new value is in the range. The range is a property
of single values, so a fact about a value read stays true after later stores, calls, branches and loops.

## 2. What existed already

D-P47 (cell and store records) lets a read see a value that the same function stored before; nothing is known after a
call, a loop head or a branch end, and nothing is known about what another function stored. `forall` in a `requires` or
`ensures` is over values, not over the contents of an arena. Neither states a property of an arena.

## 3. Every way to change the contents of an arena

The check does not try to follow each way. It allows four forms of the arena's name and refuses every other use, on the
tokens of the whole program (`rng::check`):

1. the declaration;
2. `NAME[...]`, a read;
3. `NAME[...] = v`, a store;
4. `len(NAME)`.

Every change to a region in Rux names it. So:

| Way | How it is handled |
|---|---|
| element store `R[i] = v` | obligations |
| compound store `R[i] += v` (and `-=` ...) | refused: write `R[i] = R[i] + v` |
| `R[i] @bound(n)`, `R[i].f`, `R[i][j]` | refused |
| loops that the back end turns into bulk copies or vector code | the source statement is an element store, so it has its obligations |
| bulk builtins (copy, fill, find, `col`, `store_col`, loads and stores of words) | refused: they name the arena |
| `new`, `grow`, `free` | refused: they name the arena; a ranged arena has a fixed `len` |
| system calls and FFI buffers (`ro`, `mut`, `nul`) that write memory | refused: they name the arena |
| region parameters (`f(R)`), two names for one arena | refused: the arena cannot be an argument |
| channels, `move`, `drop`, `lease` | refused: they name the arena |
| `input` and `output` arenas | refused in the declaration |
| data initialisers | none exist for arenas; a `data` block is separate constant memory |
| zero fill at start | the range holds 0 |
| tasks: `worker`, `coro`, `spawn` | a program with a ranged arena may not contain these words |
| shared library exports and FFI: `c_export`, `extern` | the same: refused |
| modules (`use`), a module compiled on its own | refused: the check covers one file only |
| u8, f64, record, union, pool arenas | refused: only `i64` |
| a local, parameter or field with the arena's name | refused: it is another use of the name |

## 4. That no store is missed

The obligation generator writes the store obligation in the one place that handles `R[i] = v`. As a second check,
`rng::check` lists every `NAME[` of the program and whether it is a store; the generator marks each one it visits, and
`rng::done` refuses the program when a use was not visited, or a store has no obligation (a function that the
generator does not walk, for example).

The facts of reads are pushed only for reads that the body makes (`emit` set, not inside a contract, not in the
`requires` of a callee read at a call), so a fact never stands as a goal or as one side of an `||`. A read in a contract
gives no fact. An index with no bounds proof cannot reach this: `@bound` on a ranged arena is refused, and the bounds
obligations of a read are written before its facts.

## 5. Trust

No kernel rule is added. The range facts are hypotheses with tag `ssa`, taken from the generator, like the length facts
(D-P63) and the values of constants. New trusted items of the generator: the token rule of section 3 (that a region is
only reachable by its name), and the placing of the store obligation. `--shared` libraries get no obligations, so they
make no claim. `--dev` builds check no range at run time.
