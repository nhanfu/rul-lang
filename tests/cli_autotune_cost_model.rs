//! `rul autotune` with the test-only cost model `RUL_TEST_COST_MODEL` (selfhost WP-tools, owner decision 2).
//!
//! The variable fixes the exec time of each schedule policy, so the policy choice is deterministic:
//! `RUL_TEST_COST_MODEL=AutoL1Tile=400,SimdStream=100,MultiCore=900` makes `ExecNs` of every candidate
//! that policy's value. Without the variable the timings are measured (the default, not tested here).

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]
#![deny(clippy::panic)]
#![deny(clippy::indexing_slicing)]

use std::fs;
use std::path::PathBuf;
use std::process::Command;

const PROGRAM: &str = "arena 0 len=1024 lane=f64x8\n\
node $a = ArenaInput f64x8 a=0\n\
node $s = ReduceSum f64x1 a=$a\n\
output $s\n";

const MODEL: &str = "AutoL1Tile=400,SimdStream=100,MultiCore=900";

fn run_autotune(tag: &str, model: Option<&str>) -> Result<String, String> {
    let bin = env!("CARGO_BIN_EXE_rul");
    let dir = std::env::temp_dir().join(format!("rul_cost_model_{tag}_{}", std::process::id()));
    fs::create_dir_all(&dir).map_err(|e| format!("create {}: {e}", dir.display()))?;
    let src: PathBuf = dir.join("tune.rul");
    fs::write(&src, PROGRAM).map_err(|e| format!("write {}: {e}", src.display()))?;
    let mut cmd = Command::new(bin);
    cmd.arg("autotune").arg(&src).env_remove("RUL_TEST_COST_MODEL");
    if let Some(m) = model {
        cmd.env("RUL_TEST_COST_MODEL", m);
    }
    let out = cmd.output().map_err(|e| format!("run rul autotune: {e}"))?;
    let _ = fs::remove_dir_all(&dir);
    if !out.status.success() {
        return Err(format!(
            "rul autotune failed: {:?}\n{}",
            out.status,
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    String::from_utf8(out.stdout).map_err(|e| format!("stdout not UTF-8: {e}"))
}

/// The `ExecNs` value printed on a candidate line (`  - Policy=... | ExecNs=N ...`).
fn exec_ns_of(line: &str) -> Option<&str> {
    line.split("ExecNs=").nth(1)?.split_whitespace().next()
}

#[test]
fn test_autotune_cost_model_fixes_policy_choice() -> Result<(), String> {
    let first = run_autotune("a", Some(MODEL))?;
    let second = run_autotune("b", Some(MODEL))?;
    if first != second {
        return Err(format!("two runs under the cost model differ:\n{first}\n---\n{second}"));
    }
    let best = first
        .lines()
        .next()
        .ok_or_else(|| "empty output".to_string())?;
    if !best.starts_with("[RUL AUTOTUNE OK] BestPolicy=SimdStream (group=1)") {
        return Err(format!("unexpected best line: {best}"));
    }
    let cands: Vec<&str> = first.lines().filter(|l| l.starts_with("  - Policy=")).collect();
    let want = ["400", "400", "100", "900"];
    if cands.len() != want.len() {
        return Err(format!("expected {} candidates, got {}", want.len(), cands.len()));
    }
    for (line, w) in cands.iter().zip(want) {
        let got = exec_ns_of(line).ok_or_else(|| format!("no ExecNs in: {line}"))?;
        if got != w {
            return Err(format!("ExecNs {got}, want {w} in: {line}"));
        }
    }
    Ok(())
}

/// The whole stdout under the cost model is the golden `tests/golden/autotune_cost_model/fixed.out`,
/// generated from `target/release/rul` (not from a Rul tool).
#[test]
fn test_autotune_cost_model_golden() -> Result<(), String> {
    let got = run_autotune("golden", Some(MODEL))?;
    let want = include_str!("golden/autotune_cost_model/fixed.out");
    if got != want {
        return Err(format!("stdout differs from golden:\n{got}\n--- golden ---\n{want}"));
    }
    Ok(())
}

#[test]
fn test_autotune_cost_model_rejects_malformed_value() -> Result<(), String> {
    let r = run_autotune("bad", Some("AutoL1Tile=fast"));
    match r {
        Err(e) if e.contains("RUL_TEST_COST_MODEL") => Ok(()),
        Err(e) => Err(format!("wrong error: {e}")),
        Ok(out) => Err(format!("malformed model accepted:\n{out}")),
    }
}
