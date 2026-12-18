//! `rul run --tier2-bits`: prints the f64 bits of the Tier 2 result (selfhost WP-tier2, D-T2).
//!
//! The default `rul run` line prints the Tier 2 value with `{:.6}`, which hides the bits. The flag
//! adds one line `[RUL RUN TIER2 BITS] 0x<16 hex digits>` after the normal output. Nothing else
//! changes: the same run without the flag prints no such line.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]
#![deny(clippy::panic)]
#![deny(clippy::indexing_slicing)]

use std::fs;
use std::path::PathBuf;
use std::process::Command;

/// 2053 elements: three L1 tiles (1024 + 1024 + 5), so the Tier 2 sum is multi-tile.
const PROGRAM: &str = "arena 0 len=2053 lane=f64x8\n\
node $a = ArenaInput f64x8 a=0\n\
node $s = ReduceSum f64x1 a=$a\n\
output $s\n";

const BITS_PREFIX: &str = "[RUL RUN TIER2 BITS] 0x";

fn run_rul(tag: &str, extra: &[&str]) -> Result<(String, String), String> {
    let bin = env!("CARGO_BIN_EXE_rul");
    let dir: PathBuf = std::env::temp_dir().join(format!("rul_tier2_bits_{tag}_{}", std::process::id()));
    fs::create_dir_all(&dir).map_err(|e| format!("create {}: {e}", dir.display()))?;
    let src = dir.join("sum.rul");
    fs::write(&src, PROGRAM).map_err(|e| format!("write {}: {e}", src.display()))?;
    let mut cmd = Command::new(bin);
    cmd.arg("run").args(extra).arg(&src).current_dir(&dir).stdin(std::process::Stdio::null());
    let out = cmd.output().map_err(|e| format!("run rul run: {e}"))?;
    let _ = fs::remove_dir_all(&dir);
    if !out.status.success() {
        return Err(format!(
            "rul run {extra:?} failed: {:?}\n{}",
            out.status,
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    let stdout = String::from_utf8(out.stdout).map_err(|e| format!("stdout not UTF-8: {e}"))?;
    Ok((stdout, String::from_utf8_lossy(&out.stderr).into_owned()))
}

/// The `Output=` value printed on the `[RUL RUN OK]` line (`{:.6}` text).
fn output_text(stdout: &str) -> Option<&str> {
    let line = stdout.lines().find(|l| l.starts_with("[RUL RUN OK] Output="))?;
    line.strip_prefix("[RUL RUN OK] Output=")?.split_whitespace().next()
}

#[test]
fn test_tier2_bits_flag_prints_bits_matching_output() -> Result<(), String> {
    let (stdout, _stderr) = run_rul("on", &["--tier2-bits"])?;
    let bits_line = stdout
        .lines()
        .find(|l| l.starts_with(BITS_PREFIX))
        .ok_or_else(|| format!("no `{BITS_PREFIX}` line in stdout:\n{stdout}"))?;
    let hex = bits_line
        .strip_prefix(BITS_PREFIX)
        .ok_or_else(|| format!("bad bits line: {bits_line}"))?;
    if hex.len() != 16 {
        return Err(format!("want 16 hex digits, got {} in: {bits_line}", hex.len()));
    }
    let bits = u64::from_str_radix(hex, 16).map_err(|e| format!("bits not hex: {e}"))?;
    let value = f64::from_bits(bits);
    let shown = output_text(&stdout).ok_or_else(|| format!("no Output= line:\n{stdout}"))?;
    if format!("{value:.6}") != shown {
        return Err(format!("bits decode to {value:.6}, but Output= is {shown}"));
    }
    Ok(())
}

#[test]
fn test_tier2_bits_flag_is_off_by_default() -> Result<(), String> {
    let (stdout, _stderr) = run_rul("off", &[])?;
    if stdout.lines().any(|l| l.starts_with(BITS_PREFIX)) {
        return Err(format!("bits line printed without the flag:\n{stdout}"));
    }
    if output_text(&stdout).is_none() {
        return Err(format!("no Output= line:\n{stdout}"));
    }
    Ok(())
}
