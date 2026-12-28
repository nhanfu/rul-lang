# Data-dependent cost (T6)

Moved out of `doc/design/master-plan.md` (its section 1.1) on 2026-12-28, without change of text. Status: NOT STARTED. Index: `master-plan.md`.

Not covered by the fixed-loop phase of `cost_min`. Covers:
- loops with `break`, `return` or a second condition: each exit needs its own obligation (the counter is at least E at that exit);
- lower bounds that depend on the data (for example insertion sort on sorted input, binary search at its best);
- cost by a data quantity (for example the number of inversions k), with a ghost variable in the loop body;
- the tight worst case, with a named input and its counted steps.

Not covered by T6: recursion with two calls (refused today), and the lower bound of a class of algorithms (a separate Lean development).
Cases that wait for T6: insertion with early stop, binary search, heap sort (sift-down), and the data-dependent part of the sorting table.
Next step: a plan document of its own, written by an agent, after the fixed-loop phase is merged.
