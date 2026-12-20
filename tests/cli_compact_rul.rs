//! Integration tests for Issue #82: `rul decompile --compact` CLI and its round trip through `rul check`.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]
#![deny(clippy::panic)]
#![deny(clippy::indexing_slicing)]

use std::fmt::Write as _;
use std::fs;
use std::process::Command;

use rul::mcp_catalog::STDLIB_WS_FRAME_RUL;
use rul::suite10::save_rl_file;
use rul::transpiler::{assemble_rul, program_to_compact_rul, program_to_rul};

fn to_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        let _ = write!(out, "{b:02x}");
    }
    out
}

#[test]
fn compact_rul_cli_decompile() -> Result<(), String> {
    let rul_bin = env!("CARGO_BIN_EXE_rul");
    let prog = assemble_rul(STDLIB_WS_FRAME_RUL).map_err(|e| format!("assemble ws_frame: {e}"))?;
    let expected_bytes = prog.to_rl_bytes();
    let expected_hash = prog.compute_graph_hash();
    let expected_canon = program_to_rul(&prog);
    let expected_compact = program_to_compact_rul(&prog);

    let rl_path = std::env::temp_dir().join(format!(
        "rul_cli_compact_decompile_{}.rl",
        std::process::id()
    ));
    save_rl_file(&rl_path, &prog).map_err(|e| format!("save_rl_file: {e}"))?;

    // 1. CLI default `rul decompile <file.rl>` emits canonical `.rul` unchanged.
    let out_canon = Command::new(rul_bin)
        .args(["decompile", &rl_path.to_string_lossy()])
        .output()
        .map_err(|e| format!("spawn rul decompile: {e}"))?;
    assert!(
        out_canon.status.success(),
        "rul decompile failed: {}",
        String::from_utf8_lossy(&out_canon.stderr)
    );
    let cli_canon_str =
        String::from_utf8(out_canon.stdout).map_err(|e| format!("utf8 cli canon: {e}"))?;
    assert_eq!(cli_canon_str, expected_canon);

    // 2. CLI `rul decompile --compact <file.rl>` emits lossless Compact `.rul`.
    let out_compact = Command::new(rul_bin)
        .args(["decompile", "--compact", &rl_path.to_string_lossy()])
        .output()
        .map_err(|e| format!("spawn rul decompile --compact: {e}"))?;
    assert!(
        out_compact.status.success(),
        "rul decompile --compact failed: {}",
        String::from_utf8_lossy(&out_compact.stderr)
    );
    let cli_compact_str =
        String::from_utf8(out_compact.stdout).map_err(|e| format!("utf8 cli compact: {e}"))?;
    assert_eq!(cli_compact_str, expected_compact);
    let re_cli =
        assemble_rul(&cli_compact_str).map_err(|e| format!("re-assemble cli compact: {e}"))?;
    assert_eq!(re_cli.to_rl_bytes(), expected_bytes);
    assert_eq!(re_cli.compute_graph_hash(), expected_hash);

    // 3. CLI trailing flag `rul decompile <file.rl> --compact` also works, and `rul check --module`
    //    verifies the Compact `.rul` file cleanly.
    let out_compact_trail = Command::new(rul_bin)
        .args(["decompile", &rl_path.to_string_lossy(), "--compact"])
        .output()
        .map_err(|e| format!("spawn rul decompile <file> --compact: {e}"))?;
    assert!(out_compact_trail.status.success());
    assert_eq!(
        String::from_utf8_lossy(&out_compact_trail.stdout),
        expected_compact
    );

    let compact_rul_path =
        std::env::temp_dir().join(format!("rul_cli_compact_check_{}.rul", std::process::id()));
    fs::write(&compact_rul_path, &cli_compact_str)
        .map_err(|e| format!("write compact rul: {e}"))?;
    let check_out = Command::new(rul_bin)
        .args(["check", "--module", &compact_rul_path.to_string_lossy()])
        .output()
        .map_err(|e| format!("spawn rul check --module: {e}"))?;
    let _ = fs::remove_file(&compact_rul_path);
    assert!(
        check_out.status.success(),
        "rul check --module on compact .rul failed: {}",
        String::from_utf8_lossy(&check_out.stderr)
    );

    Ok(())
}
