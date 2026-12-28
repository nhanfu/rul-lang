# Obligations: what rux must emit, rule by rule (Z0)

This table is the contract of the Zig oracle `rux-zig` (selfhost/oracle/zig). It is written from the spec text (design/highlevel.md last section, rux-coverage.md, rux-open-questions.md, rux-diagnostics.md) and checked against the output of `selfhost/build/rux` as a black box by `selfhost/check_rux_zig.sh`.

## Numbering rule (the preference shift)

- Labels start at 1. Channels take labels first, then region declarations, then in-body proofs in the order the lowering meets them. Header lines print `proof LABEL ...`.
- A node that cites a proof writes `proof=POS`, where `POS = LABEL + (data segments + call tables + br tables emitted before it)`. `Loop proof=` follows the same rule. So a program with a `data` group, an `fntable` or a `switch` before a loop gives `proof 1 ...` in the header and `Loop proof=2` (or more) in the body.
- The label of `r[i] @bound(N)` is taken after the index is evaluated and before the stored value is evaluated (`buf[i] @bound(8) = v`): the index proof gets the lower label. Test: oracle/tests/pref_shift.rux and the unit test "the index proof is numbered before the stored value".
- `func_sig` is printed as `proof auto rule=func_sig ...` and takes no label.

## The 14 proof rules

| Rule | Trigger construct | Fields (target / lo / hi / witness) | Numbering | Spec section |
|---|---|---|---|---|
| slice_bounds | pipeline `slice(arena, lo, hi)` | target = arena index, lo, hi as written, witness 0 | label from the counter, node `ArenaSlice ... proof=POS` | rux-open-questions.md decision 31/32, pipeline_gather |
| gather_bounds | pipeline `gather(slice, idx, lo, hi)` | target 0, lo, hi as written, witness = index of the last emitted node | label from the counter, node `Gather ... proof=POS` | same |
| block_sig | `if c @sig(i64) { a } else { b }` as a value | target 0, lo 0, hi 0, witness 33 (i64) or 17 (f64) | label, `If proof=POS c` | highlevel.md, value_if |
| loop_bound | `while c @bound(N)` or `loop @bound(N)` | target 0, lo 0, hi N, witness 0 | label, `Loop proof=POS` | highlevel.md loops |
| func_sig | every `fn` | target = function name (module prefixed), lo 0, hi 0, witness = result type | none (`proof auto`) | highlevel.md functions |
| region_decl | `region` declaration | target = slot, lo = min, hi = max (source text), witness = `elem:io` (`u8:plain`) | label after chans | highlevel.md regions |
| region_index_in_bounds | `r[i] @bound(N)` on a load or a store | target = slot, lo 0, hi N, witness 0 | label at the index, node `RegionLoad/RegionStore ... proof=POS` | rux-coverage.md |
| func_region_effect | `effects(...)` or the footprint of a function | line `func_region_effect func=F slots=.. pre=.. post=..` (not a `proof` line) | no label | rux-open-questions.md typestate |
| const_data_seg | `data` group | line `data seg N { ... }` with the source block verbatim | counts in the shift | highlevel.md data |
| const_data_in_bounds | `group[i] @bound(N)` | target = segment, lo 0, hi N, witness 0 | label, `ConstDataLoad ... proof=POS` | rux-coverage.md |
| br_table_spec | `switch` | line `br_table K default=D targets=...`; lowest case subtracted when lo is not 0 | counts in the shift | highlevel.md switch |
| call_table | `fntable` | line `call_table K funcs=ids` | counts in the shift | highlevel.md fntable |
| chan_decl | `chan` | line `chan K cap=N kind=i64|region..` | takes a label first | highlevel.md concurrency |
| func_proof_base | none (linker artifact) | n/a | n/a | rux-coverage.md last table; not reachable from Rux, listed as corpus-only |

Typestate obligations (owned, dropped, moved) are not proof lines; they are the checks that produce the messages below.

## Error messages

All messages of design/rux-diagnostics.md are in `selfhost/oracle/obligations_messages.txt` with one of three states: emitted by rux-zig, emitted and compared with rux by a test or mutant, or not emitted. Format on stderr: `name:line:col: message` (plus the offending token in backticks for some), exit 1, nothing on stdout. With `--no-check` the semantic checks are skipped but syntax errors stay.

Messages with state `missing` in obligations_messages.txt (27 of 166) are not reproduced: the capacity limits of rux (`too many ...`, `more than 255 proofs`, `a local slot is below 64`: rux-zig has its own 64-local and 8-fntable checks but the other rux table sizes were not measured), and messages that belong to the raw `asm`/`declare` forms (rux-zig rejects `asm {` in the lexer with the rux text). `the argument has the wrong type:` and the sys table dump are internal strings of rux, not user-facing messages of rux-zig.
