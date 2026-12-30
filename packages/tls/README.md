# packages/tls

Application library, not part of the standard library in `stdlib/`.

- `tls.rux` (`tls`): TLS 1.2 and 1.3 wrapper over OpenSSL 3 Memory BIOs.

Capability: `cap FFI|DIVERGE` (`0x408`). Its FFI imports are bound to `libssl.so.3` and
`libcrypto.so.3`, all `worker_safe`. A program that links it must grant `CAP_FFI`.

Standard functions needed: none from `stdlib/`. The file calls no other stdlib module.
