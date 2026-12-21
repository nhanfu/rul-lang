# Rux compiler: the r_globals keys (selfhost/rux.rux)

Status: decided. The MEM_TAB / G_EDGEB collision is real and is fixed by moving G_EDGEB (section 3).
Other overlaps found while checking are listed in section 4 and are not fixed.

## 1. How the keys are computed

`r_globals` is one region of 4096 words (`region r_globals: i64 slot 3 min 4096 max 4096`, rux.rux line 36).
Several tables live in it at a base constant plus an index. A string literal used as such a key is lowered by the
seed compiler to the value of the `const` with that spelling (`selfhost/seed-rux`; see the memory note on string
keys). So `"G_EDGEB" + i` is `G_EDGEB + i` and `(base + i) + "MEM_TAB"` is `MEM_TAB + base + i`: plain integer
arithmetic.

| table | key | index bound (where it is enforced) | keys |
|---|---|---|---|
| ENUM_TAB | 128 + 4k + f | k < 16 (`parse_enum`) | 128..191 |
| DATA_TAB | 256 + 2s + f | s < 16 (data segments) | 256..287 |
| MEM_TAB | 512 + room, room = G_NMEM + cnt | room < 400 (`parse_enum`, line ~2594 `r_globals[room + "MEM_TAB"] = mt`) | 512..911 |
| FT_TAB | 700 + 4k + f | k < 8 (`fntable` parse) | 700..731 |
| CAPREQ_TAB | 960 + n | n < 24 (`need_cap`) | 960..983 |
| G_EDGEB | 600 + i (before), 1100 + i (after) | i < EDGE_CAP = 380 (`add_edge`) | 600..979 (before); 1100..1479 (after) |
| UM_TAB | 3072 + room | room < 400 (same room as MEM_TAB) | 3072..3471 |
| G_AB | 400 + 5i + f | i = arena index (G_NARENA); no bound found in rux.rux | 400.. |
| G_AVER | 500 + k | k = arena index; no bound found | 500.. |
| single names | G_* constants | one key each | 0..~1017 (G_NOIB 990..G_CORO_MOVE 1017), G_SWUNI 3600 |

`f` is a field offset inside an entry. `CO_DONE = 4095` is a value, not a key.

## 2. Collision found: MEM_TAB and G_EDGEB

MEM_TAB keys 512..911 and G_EDGEB keys 600..979 overlap on 600..911. The key of member room r is 512 + r, and the
key of call edge n is 600 + n. They are equal when r = n + 88. So a program with at least 89 enum members and at
least one call edge between two different functions writes the edge code into the token of member 88.

Evidence (`selfhost/tests/rux/enum_member_edge_key.rux`, 90 members, one call, reads `E.m88`):

| program | result before the fix |
|---|---|
| 90 members, no call, `E.m88` | compiles |
| 90 members, one call, `E.m5` | compiles, correct |
| 90 members, one call, `E.m88` | `unknown enum member 'E_m88'` (rejects a valid program) |
| 89 members, one call, `E.m88` | `unknown enum member 'E_m88'` |
| 89 members, one call, `E.m87` | compiles, correct |

The member constants that are emitted (`const E_m88 = 88`) stay correct when the member is not used, so the
damage is a rejected valid program, not silently wrong code.

Mutual recursion was checked too: it is refused with the DIVERGE capability error both with and without the
collision, so the cycle check is not hidden by it.

## 3. Decision: G_EDGEB moves to 1100

`const G_EDGEB = 1100`, so the call edges use 1100..1479. No other key uses that range: the singles stop at 1017,
the caps 1024 are values, and the next table is UM_TAB at 3072. The same move removes the two other overlaps of
G_EDGEB (FT_TAB at 700..731 and CAPREQ_TAB at 960..983).

Test: `selfhost/tests/rux/enum_member_edge_key.rux` (exit 27 = (88 + 3) & 63). It failed before the change with
`unknown enum member 'E_m88'` and passes after it. `check_rux` reports 230 pass and 0 fail, and every existing
test has the same `.rul` and `.rl` bytes, so no output changed.

## 4. Overlaps found and not fixed

These are outside the pair that was asked about, so they are recorded and not changed.

- **MEM_TAB and FT_TAB (verified).** FT_TAB keys 700..731 cover MEM_TAB rooms 188..219. A program with 200 enum
  members and a `fntable` fails with `unknown enum member 'E_m188'`; with 188 members it compiles. The one-line fix
  is `const FT_TAB = 1480` (1480..1511, which is free after the move above), but it is not applied here.
- **G_AB and G_AVER against the arena keys (not run).** G_AB keys use the arena index with no bound found in
  rux.rux. With 21 or more arenas G_AB reaches 500 (G_AVER), and G_AVER + k reaches 512 (MEM_TAB) with 13 or more
  arenas. Whether a program can declare that many arenas was not checked.

## 5. How to check this file

Each key formula is in rux.rux; the table above is from reading those lines. The collisions in sections 2 and 4 were
checked by compiling the programs in section 2 and by the 200-member `fntable` program of section 4 (not kept in the
tree). Re-run `selfhost/check_rux.sh enum_member_edge_key` after any change to a base constant.
