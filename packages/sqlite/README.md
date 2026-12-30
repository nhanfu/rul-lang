# packages/sqlite

Application library, not part of the standard library in `stdlib/`.

- `sqlite.rux`: a wrapper over SQLite3 with one hardcoded key/value table, `ledger`
  (`k TEXT PRIMARY KEY`, `v BLOB`, `sha256_hex TEXT`, `byte_len INTEGER`).
- `sqlite_stmt.rux`: a reusable, parameterized statement wrapper for arbitrary schemas
  (open/close, prepare, bind, step, column access, finalize). Companion to `sqlite.rux`.

Capability: `cap FFI|DIVERGE` (`0x408`). Its FFI imports are bound to `libsqlite3.so.0`
and `libc.so.6` (`memcpy`), all `worker_safe`. A program that links it must grant `CAP_FFI`.

Standard functions needed: none from `stdlib/`. The file calls no other stdlib module.
