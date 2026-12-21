# packages/http

Application library, not part of the standard library in `stdlib/`.

- `http.rux` (`http`): zero-new-opcode HTTP/1.1 streaming request parser, canonical response
  formatter, shard envelope codec and a worker-private byte-slice KV store.
- `http_client.rux` (`httpc`): HTTP/1.1 request builder, WebSocket upgrade handshake builder and
  an incremental parser for `Transfer-Encoding: chunked` responses.

Capability: `cap 0` (`CAP_NONE`). No FFI, no syscalls; it needs no capability to link.

Standard functions needed: none from `stdlib/`. Both files are self-contained and call no other
stdlib module.
