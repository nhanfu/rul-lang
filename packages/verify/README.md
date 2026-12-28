# verify: a model checker for designs

A package (`package.toml`, capability `STDIO`) that searches every reachable state of a model, breadth first. The model
is a Rux program that drives the search; the header of `verify.rux` shows the loop. A state is up to 32 `i64` fields, at
most 262144 states.

| Answer | Exit | Meaning |
|---|---|---|
| `PROVED` | 0 | every reachable state of the model was visited. It says nothing about the code the model stands for. |
| `BOUNDED` | 1 | the limit of states was reached; never a proof |
| `VIOLATED` | 2 | an invariant failed (its number) or a state is `stuck`; the shortest trace follows |
| `UNKNOWN` | 3 | the model left the range it can represent |

The first line is the answer, the number of states and the number of transitions.

## Liveness

`verify::label` marks the states where P and Q hold, `verify::fair` names the weakly fair actions, and after a `PROVED`
report `verify::live()` checks "after P, eventually Q": it looks, with Tarjan's components, for a fair loop that is
reached from P and never meets Q. It keeps at most 1048576 transitions; with more the answer is `BOUNDED`. `models/cancel.rux`
checks that a started cancel is followed by the join.

## Models of the runtime

| Model | Protocol | Result |
|---|---|---|
| `models/chan_futex.rux` | channel, lock, progress word and deadlock exit of `Io.threaded` (`rux/rt/sys.S`) | PROVED, 124492 states; 9 planted faults VIOLATED |
| `models/cancel.rux` | the hidden cancel channel (D-L5) | PROVED, 29 states; 7 planted faults VIOLATED |

`rux/check_verify.sh` runs both with every fault. Both models have a fixed small shape (two producers and one consumer
over a channel of one slot; one worker on one `io_async` site, twice): a fault that needs more is not found.

## One finding about the runtime (fixed)

`FUTEX_WAIT` may return without a wake, which the kernel documents as possible. The model found that the process then
exited with 75 although two threads could still run: `rt_wait` went back to its caller and was counted in `nwait` a
second time, and only `rt_progress` resets the count. Reproduced on the real runtime with gdb
(`rux/tests/spurious/`, run by `rux/check_verify.sh`). `rt_wait` now sleeps again when the progress word has not moved,
so it stays counted once. The model has the wake-ups without a wake, and mutant 9 is the old `rt_wait`.

## Not done

Strong fairness, liveness of the channel model, symmetry reduction, linearizability, replaying the real runtime against a model.
