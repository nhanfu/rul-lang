//! Tier 2 zone-map path versus the plain path, on the whole-column lane shape
//! (`ExactPredicatedKernel`, `run_fast_predicated_range` in `src/engine.rs`).
//!
//! The plain path (no zone map, what `rul run` and the oracle `.bits` goldens use) keeps 8 lanes
//! over the whole column. The zone-map path must give the same bits: a skipped tile adds +0.0 to
//! every lane, an all-pass tile adds its values to the same lanes, and the lane tree is applied once.
//! The three programs below were the recorded zone-map divergences (`golden/tier2/*.zonemap.bits`).

use crate::engine::{execute_tier2_fused, execute_tier2_with_zonemap, ArenaZoneMap, RuntimeValue};
use crate::transpiler::assemble_rul;

const GOLDEN: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/selfhost/golden/tier2");

fn read_column(name: &str) -> Vec<f64> {
    let bytes = std::fs::read(format!("{GOLDEN}/arena/{name}.bin")).expect("arena data file");
    bytes
        .chunks_exact(8)
        .map(|c| f64::from_le_bytes(c.try_into().expect("8-byte chunk")))
        .collect()
}

fn scalar_bits(v: &RuntimeValue) -> u64 {
    match v {
        RuntimeValue::Scalar(x) => x.to_bits(),
        other => panic!("expected a scalar result, got {other:?}"),
    }
}

/// Runs `prog` on `col` with and without the zone map and returns (plain bits, zone-map bits).
fn plain_and_zone_bits(prog: &crate::bytecode::RulProgram, col: &[f64]) -> (u64, u64) {
    let inputs: [&[f64]; 1] = [col];
    let plain = execute_tier2_fused(prog, &inputs).expect("plain path");
    let zm = ArenaZoneMap::build(col);
    let zone = execute_tier2_with_zonemap(prog, &inputs, Some(&zm)).expect("zone-map path");
    (scalar_bits(&plain.output), scalar_bits(&zone.output))
}

#[test]
fn tier2_zonemap_matches_plain_on_recorded_divergences() {
    // (program, arena length, oracle `.bits` of the plain path)
    let cases = [
        ("t2_fast_id_2053", 2053, "4110fe8bff06d2d4"),
        ("t2_fast_div_4099", 4099, "40f73a4dbc734678"),
        ("t2_zone_8191", 8191, "41e272d88146ef44"),
    ];
    for (name, len, want) in cases {
        let src = std::fs::read_to_string(format!("{GOLDEN}/programs/{name}.rul"))
            .expect("golden program");
        let prog = assemble_rul(&src).unwrap_or_else(|e| panic!("{name}: assemble: {e:?}"));
        let col = read_column(name);
        assert_eq!(col.len(), len, "{name}: arena length");
        let (plain, zone) = plain_and_zone_bits(&prog, &col);
        assert_eq!(format!("{plain:016x}"), want, "{name}: plain path vs oracle .bits");
        assert_eq!(zone, plain, "{name}: zone-map path vs plain path");
    }
}

/// Deterministic sweep over the whole-column shapes, thresholds and column contents: clustered
/// tiles (all-pass, all-skip and mixed), NaN in some tiles, signed zeros and a partial last tile.
#[test]
fn tier2_zonemap_matches_plain_sweep() {
    let shapes: [(&str, &str); 5] = [
        ("Identity", "node $v = ArenaInput f64x8 a=0"),
        ("Square", "node $v = Mul f64x8 a=$x b=$x"),
        ("MulConst", "node $c = ConstF64 f64x1 const=3.0\nnode $v = Mul f64x8 a=$x b=$c"),
        ("DivConst", "node $c = ConstF64 f64x1 const=4.0\nnode $v = Div f64x8 a=$x b=$c"),
        ("AddConst", "node $c = ConstF64 f64x1 const=0.25\nnode $v = Add f64x8 a=$x b=$c"),
    ];
    let thresholds = ["-0.5", "0.0", "100.0", "1000.0"];
    let lens = [1024usize, 1025, 2053, 4099, 8191];
    let mut state: u64 = 0x9e37_79b9_7f4a_7c15;
    let mut next = move || {
        state = state.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        (state >> 11) as f64 / (1u64 << 53) as f64
    };
    for &len in &lens {
        // Tiles of 1024: a mix of small (skipped), large (all-pass), NaN and signed-zero tiles.
        let mut col = Vec::with_capacity(len);
        for i in 0..len {
            let tile = i / 1024;
            let r = next();
            let v = match tile % 4 {
                0 => -3.0 * r,                 // small: skipped for thresholds >= 0
                1 => 200.0 + 900.0 * r,        // large: all-pass for thresholds < 200
                2 => {
                    if i % 37 == 0 {
                        f64::NAN
                    } else if i % 53 == 0 {
                        -0.0
                    } else {
                        1000.0 * r - 500.0
                    }
                }
                _ => 1000.0 * r - 500.0,       // mixed
            };
            col.push(v);
        }
        for (shape, body) in shapes {
            for thr in thresholds {
                let src = format!(
                    "arena 0 len={len} lane=f64x8\n\
                     node $x = ArenaInput f64x8 a=0\n\
                     node $t = ConstF64 f64x1 const={thr}\n\
                     node $m = CmpGt maskx8 a=$x b=$t\n\
                     {body}\n\
                     node $sel = SelectZero f64x8 a=$m b=$v\n\
                     node $s = ReduceSum f64x1 a=$sel\n\
                     output $s\n"
                );
                let prog = assemble_rul(&src)
                    .unwrap_or_else(|e| panic!("{shape} thr={thr} len={len}: assemble: {e:?}"));
                let (plain, zone) = plain_and_zone_bits(&prog, &col);
                assert_eq!(
                    zone, plain,
                    "{shape} thr={thr} len={len}: zone-map path vs plain path"
                );
            }
        }
    }
}
