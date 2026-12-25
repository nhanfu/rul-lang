# Packages: the application libraries move out of stdlib/

Decision (lead, final). The standard library stays in `stdlib/`. The application-level libraries
move to `packages/`, one directory per library, keeping the file names.

## Why the split

`stdlib/` keeps what other languages also ship in their standard library: collections, strings,
byte buffers, I/O, hashing and codecs. The rest are crate-level libraries in those languages (a
database driver, an HTTP stack, a WebSocket framing crate, a TLS wrapper). They have their own
capability needs (FFI, network) and their own package boundaries, so they live apart.

## Moved (git mv, file names unchanged)

| From | To | Capability | Reason |
| --- | --- | --- | --- |
| `stdlib/sqlite.rux` | `packages/sqlite/sqlite.rux` | `FFI\|DIVERGE` (`0x408`) | SQLite3 wrapper over `libsqlite3`: a database driver, not a language primitive. |
| `stdlib/sqlite_stmt.rux` | `packages/sqlite/sqlite_stmt.rux` | `FFI\|DIVERGE` (`0x408`) | Generic SQLite3 statement wrapper, companion of `sqlite.rux`: same package. |
| `stdlib/http.rux` | `packages/http/http.rux` | `cap 0` | HTTP/1.1 server-side parser, formatter and KV store: an HTTP stack. |
| `stdlib/http_client.rux` | `packages/http/http_client.rux` | `cap 0x0` | HTTP/1.1 client and WebSocket upgrade builder: part of the same HTTP stack. |
| `stdlib/ws_frame.rux` | `packages/ws_frame/ws_frame.rux` | `cap 0x0` | RFC 6455 WebSocket framing: a protocol crate. |
| `stdlib/tls.rux` | `packages/tls/tls.rux` | `FFI\|DIVERGE` (`0x408`) | TLS wrapper over OpenSSL 3: a crypto-protocol binding that needs FFI. |

Each package directory holds only its own file(s) and a `README.md` that says what the library
is, which standard functions it needs (none from `stdlib/`: each file calls no other stdlib
module, checked by grep), and which capability it uses.

## Kept in stdlib/ (not moved)

`io`, `vec`, `string`, `str_buf`, `hashmap`, `slab`, `hex`, `base64`, `sha256`, `json_tape` (a module since D-N19 in `rux-modules.md`).
Reason: these are what other languages also ship in their standard library (I/O, growable
arrays, strings and byte buffers, maps, handle slabs, codecs, hashing, JSON parsing).

## References updated

- `selfhost/golden/check/summary.txt`: the seven lines that name a moved path now name the new
  path (`stdlib/http.rul` becomes `packages/http/http.rul`, and so on). `check_summary` reads
  these paths from the repository tree. The sources are `.rul` files that are absent before and
  after the move, so each line stays unsupported: 1169 same, 0 different, 40 unsupported, as
  before.
- `selfhost/tools/rux/inventory.sh`: the search for `.rul` files also covers `packages/`. No
  `.rul` file exists under `packages/`, so the corpus is unchanged.
- Comment in `packages/sqlite/sqlite_stmt.rux`: "Companion to stdlib/sqlite.rux" now names
  `packages/sqlite/sqlite.rux`.
- `README.md` (stdlib item, now 10 modules in `stdlib/` plus the new packages sub-item; the
  library count line now reads 16 library modules, 10 in `stdlib/` and 6 in `packages/`).
- `docs/rul_isa_card_v1.md`: the built-in module list, split into `stdlib/` and `packages/`.

## Goldens: not changed, and why (stop and record)

The golden files for the Rust-era oracle are keyed by the original source name (`stdlib/http.rul`
and so on). The gates read them inside `selfhost/golden/` (`check_asm`, `check_vfy`,
`check_reader`, the opt and decompile goldens), not from the repository tree. Moving those
keys means moving the golden images too (`golden/asm/stdlib/*.rl`, `golden/vfy/mutants/stdlib/*`).
That is more than a path-text change, so it is not done here. The keys are left as they were:

- `selfhost/golden/asm/SHA256SUMS` (lines for `stdlib/http.rl`, `stdlib/http_client.inspect`,
  `stdlib/sqlite.inspect`, `stdlib/sqlite_stmt.inspect`, `stdlib/tls.inspect`,
  `stdlib/ws_frame.inspect`)
- `selfhost/golden/vfy/corpus.txt` (six `stdlib/*.rul` rows), `mutants.txt` and `SHA256SUMS`
  (`mutants/stdlib/http.{1,2,3}.rl`)
- `selfhost/golden/reader/cases.txt` (`asm/stdlib/http.rl` and the three mutants)
- `selfhost/golden/opt/{json,lint}/asm/stdlib/http.rl.json`
- `selfhost/golden/tools/decompile/{plain,compact}/stdlib/http.rl.out`

The `check_asm`, `check_reader` and `check_vfy` gates keep their counts with these keys. A later
change can move the golden images and rewrite the keys in one step.

## Not touched

- `.github/workflows/*`: `release.yml` names `stdlib/tls` and `stdlib/sqlite_stmt` in its smoke
  test. That workflow is known to fail and is not edited by this change.
- `CHANGELOG.md`, `ROADMAP.md` and the spec history (`docs/rul_spec_v0.md`,
  `docs/rul_v1_1_v1_2_rfc.md`): left as they are.
- Golden files of programs that do not use the moved libraries.

## Gate counts (before and after the move)

| Gate | Before | After |
| --- | --- | --- |
| `sh selfhost/bootstrap.sh` | asm 391009, vfy 506997, x64 318470 bytes; stage 2 == stage 3 | same |
| `check_rux` | pass=202 fail=0 | same |
| `check_vfy` | corpus 217 same / 0 diff; mutants 684 same / 0 diff | same |
| `check_x64` | 291 same / 0 different | same |
| `check_cli` | 115 same / 0 different | same |
| `check_summary` | 1169 same / 0 different / 40 unsupported | same |
| `check_bench` | 83 same / 0 different | same |
| `tier0/check_tier0` | 30 same / 0 different | same |
| `tier0/check_tier0_f64` | 20 same / 0 different | same |
| `check_issue` | 199 same / 47 different (pre-existing baseline) | same |

The counts are the same in both runs. The `check_summary` warnings now name the `packages/` paths
in its missing-file lines, and they are the same pre-existing kind of warning.
