# Reference Desktop Host: Thin Native Rust Shell + Verified Rul Core

This standalone zero-external-crate Cargo workspace demonstrates the **Rul v1.2** desktop architecture described in [`docs/rul_v1_1_v1_2_rfc.md`](../../docs/rul_v1_1_v1_2_rfc.md) §4.1:

- **`desktop_host`** (`src/main.rs`, `#![forbid(unsafe_code)]`, zero-panic Clippy lints): Thin native Rust desktop host shell with zero external crate dependencies.
- **`abi_bridge`** (`abi_bridge/src/lib.rs`): Minimal cross-OS dynamic loader (`dlopen`/`dlsym`/`dlclose` on Unix; `LoadLibraryW`/`GetProcAddress`/`FreeLibrary` on Windows) wrapping Rul Section 5d (`RLFX` v1) `rul_abi_result_t`, `rul_slice_t`, and `rul_slice_mut_t` into safe RAII handles.
- **`rul_core/desktop_core.rux`**: Pure `CAP_NONE` (`0x0`) Rux desktop core (the port of `desktop_core.rul`) linked with `stdlib/{slab, json_tape, http_client, ws_frame}.rux` exporting zero-copy `CallerBuf` C-ABI entrypoints (`rul_core_apply_json_cmd`, `rul_core_build_http_sync`, `rul_core_parse_http_and_wrap_ws`).
- **`rul_core/ai_rule_plugin.rux`** & **`rul_core/ai_faulty_plugin.rux`**: Hot-compiled `CAP_NONE` customer AI rule plugins demonstrating `< 1 ms` AOT compilation, guaranteed termination, and fail-closed `status = 72` (`RUL_TRAP_INT_DIV_ERR`) trap isolation without crashing or corrupting the host or desktop core.

## Building & Running

```bash
# 1. Lower the Rux sources to Rul, then link and compile the Verified Rul Desktop Core shared library
for m in slab json_tape http_client ws_frame; do selfhost/build/rux $m.rux < stdlib/$m.rux > /tmp/$m.rul; done
selfhost/build/rux desktop_core.rux < examples/desktop_host/rul_core/desktop_core.rux > /tmp/desktop_core.rul
rul link --shared /tmp/slab.rul /tmp/json_tape.rul /tmp/http_client.rul /tmp/ws_frame.rul /tmp/desktop_core.rul -o /tmp/desktop_core.rl
rul build --shared /tmp/desktop_core.rl -o /tmp/libdesktop_core.so

# 2. Compile the valid and faulty CAP_NONE AI rule plugins
selfhost/build/rulc --shared examples/desktop_host/rul_core/ai_rule_plugin.rux /tmp/libai_rule.so
selfhost/build/rulc --shared examples/desktop_host/rul_core/ai_faulty_plugin.rux /tmp/libai_faulty.so

# 3. Run the #![forbid(unsafe_code)] Rust desktop host shell
cargo run --manifest-path examples/desktop_host/Cargo.toml -- \
    --core /tmp/libdesktop_core.so \
    --plugin /tmp/libai_rule.so \
    --faulty-plugin /tmp/libai_faulty.so
```
