# packages/ws_frame

Application library, not part of the standard library in `stdlib/`.

- `ws_frame.rux` (`ws`): RFC 6455 WebSocket frame encoder and decoder, with 32-bit XOR masking,
  over zero-copy `Plain` regions (`ws.rx`, `ws.tx`, `ws.payload`, `ws.meta`).

Capability: `cap 0` (`CAP_NONE`). No FFI, no syscalls; it needs no capability to link.

Standard functions needed: none from `stdlib/`. The file calls no other stdlib module.
