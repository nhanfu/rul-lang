//! Tests for the `i64x1` counted map-loop fast path (`src/aot_intloop.rs`).
//!
//! Every case runs the same program through the Tier 0 interpreter and through the
//! x86_64 AOT executable, and compares the output region bit for bit, the returned
//! induction variable, and the trap kind (loop bound 70, region bounds 71). The AArch64
//! port (`src/aot_aarch64_intloop.rs`) is checked the same way, natively on an AArch64
//! Linux machine or under `qemu-aarch64` when it is installed.

use std::fmt::Write as _;

use crate::aot::{
    compile_rl_to_executable, compile_rl_to_executable_for_target, detect_int_map_loop,
    run_compiled_scalar_executable, sc_analyze_unit, AotDispatchTables, AotError, AotRegionDecl,
    AotTarget, ScProgramFlags, ScUnitScratch, INTLOOP_AVX512_TEST_MODE,
};
use crate::bytecode::{ElemType, FfiMetadata, Opcode, RegionRole, RulProgram};
use crate::engine::{execute_tier0_interpreter_with_input, ExecError, RuntimeValue};
use crate::transpiler::assemble_rul;
use crate::verifier::verify_program;

#[derive(Clone, Copy, Debug)]
enum Shape {
    /// `e = i + C; if e > n break; ...; i = e`
    AddGt,
    /// `if !(i < n) break; ...; i = i + C`
    LtNot,
}

#[derive(Clone, Copy, Debug)]
enum Body {
    /// DuckDB's `hash(BIGINT)` (Murmur64 finalizer), src -> dst.
    Murmur,
    /// Mixed ALU forms: constant on the left, shifts, wide and narrow immediates,
    /// a dead load, `x + x`, and two stores to the same element.
    Mix,
    /// In-place reverse of each `C`-row group of the source region, then a copy to dst.
    Alias,
}

#[derive(Clone, Copy, Debug)]
struct Case {
    shape: Shape,
    body: Body,
    step: i64,
    start: i64,
    n: i64,
    src_len: i64,
    dst_len: i64,
    bound: Option<u32>,
    /// Limit is a pre-loop SSA node (like the DuckDB kernels) instead of a `LocalGet`.
    limit_pre: bool,
}

const M: i64 = -2_960_836_687_051_489_901; // 0xd6e8feb86659fd93

fn build(c: Case) -> String {
    let mut s = String::new();
    let cap = "STDIO|DIVERGE";
    let _ = writeln!(s, "cap {cap}");
    let _ = writeln!(
        s,
        "proof 1 rule=region_decl target=0 lo=0 hi=65536 witness=i64:plain"
    );
    let _ = writeln!(
        s,
        "proof 2 rule=region_decl target=1 lo=0 hi=65536 witness=i64:plain"
    );
    let lp_proof = if let Some(b) = c.bound {
        let _ = writeln!(s, "proof 3 rule=loop_bound target=0 lo=0 hi={b} witness=0");
        3
    } else {
        0
    };
    let _ = writeln!(s, "proof 4 rule=func_sig target=0 lo=0 hi=none witness=i64");
    let _ = writeln!(s, "node $fn = Func i64x1 a=0 b=0");
    let cst = |s: &mut String, name: &str, v: i64| {
        let _ = writeln!(s, "node ${name} = ConstI64 i64x1 const_i64={v}");
    };
    cst(&mut s, "c0", 0);
    cst(&mut s, "c1", 1);
    cst(&mut s, "c3", 3);
    cst(&mut s, "c7", 7);
    cst(&mut s, "c32", 32);
    cst(&mut s, "c100", 100);
    cst(&mut s, "cm", M);
    cst(&mut s, "cwide", 0x0123_4567_89ab_cdef);
    cst(&mut s, "cneg3", -3);
    cst(&mut s, "cstep", c.step);
    cst(&mut s, "cn", c.n);
    cst(&mut s, "cstart", c.start);
    cst(&mut s, "slen", c.src_len);
    cst(&mut s, "dlen", c.dst_len);
    for k in 0..c.step {
        cst(&mut s, &format!("k{k}"), k);
    }
    let _ = writeln!(s, "node $g0 = RegionGrow i64x1 a=0 b=$slen");
    let _ = writeln!(s, "node $g1 = RegionGrow i64x1 a=1 b=$dlen");

    // Fill the source: src[j] = j * 0x9E3779B97F4A7C15 ^ (j << 40) (uses `j` as a value: stays generic).
    cst(&mut s, "cgold", -7_046_029_254_386_353_131);
    cst(&mut s, "c40", 40);
    let _ = writeln!(
        s,
        "node $fs0 = LocalSet i64x1 a=0 b=$c0
node $fblk = Block i64x1 a=0 b=0
node $flp = Loop i64x1 a=0 b=0
node $fj = LocalGet i64x1 a=0
node $fcmp = CmpLt maskx1 a=$fj b=$slen
node $fnot = MaskNot maskx1 a=$fcmp
node $fbr = BrIf i64x1 a=$fnot b=1
node $fm = Mul i64x1 a=$fj b=$cgold
node $fsh = Shl i64x1 a=$fj b=$c40
node $fx = BitXor i64x1 a=$fm b=$fsh
node $fst = RegionStore i64x1 a=0 b=$fj c=$fx
node $fnext = Add i64x1 a=$fj b=$c1
node $fls = LocalSet i64x1 a=0 b=$fnext
node $fbr2 = Br i64x1 a=0 b=0
node $fend = End i64x1 a=0 b=0
node $fendb = End i64x1 a=0 b=0"
    );

    let _ = writeln!(s, "node $si = LocalSet i64x1 a=0 b=$cstart");
    let _ = writeln!(s, "node $sn = LocalSet i64x1 a=1 b=$cn");
    if c.limit_pre {
        let _ = writeln!(s, "node $npre = LocalGet i64x1 a=1");
    }
    let lim = if c.limit_pre { "$npre" } else { "$n" };
    loop_open(&mut s, c, lp_proof, lim, "");
    let idx = |k: i64| {
        if k == 0 {
            "$i".to_owned()
        } else {
            format!("$ix{k}")
        }
    };
    for k in 1..c.step {
        let _ = writeln!(s, "node $ix{k} = Add i64x1 a=$i b=$k{k}");
    }
    match c.body {
        Body::Murmur => {
            for k in 0..c.step {
                let ix = idx(k);
                let _ = writeln!(
                    s,
                    "node $x0_{k} = RegionLoad i64x1 a=0 b={ix}
node $a1_{k} = ShrU i64x1 a=$x0_{k} b=$c32
node $x1_{k} = BitXor i64x1 a=$x0_{k} b=$a1_{k}
node $x2_{k} = Mul i64x1 a=$x1_{k} b=$cm
node $a2_{k} = ShrU i64x1 a=$x2_{k} b=$c32
node $x3_{k} = BitXor i64x1 a=$x2_{k} b=$a2_{k}
node $x4_{k} = Mul i64x1 a=$cm b=$x3_{k}
node $a3_{k} = ShrU i64x1 a=$x4_{k} b=$c32
node $x5_{k} = BitXor i64x1 a=$x4_{k} b=$a3_{k}
node $st_{k} = RegionStore i64x1 a=1 b={ix} c=$x5_{k}"
                );
            }
        }
        Body::Mix => {
            for k in 0..c.step {
                let ix = idx(k);
                let _ = writeln!(
                    s,
                    "node $x_{k} = RegionLoad i64x1 a=0 b={ix}
node $y_{k} = RegionLoad i64x1 a=0 b=$i
node $dead_{k} = RegionLoad i64x1 a=0 b={ix}
node $t1_{k} = Sub i64x1 a=$c100 b=$x_{k}
node $t2_{k} = Shl i64x1 a=$t1_{k} b=$c7
node $t3_{k} = ShrS i64x1 a=$x_{k} b=$c3
node $t4_{k} = Add i64x1 a=$t2_{k} b=$t3_{k}
node $t5_{k} = BitAnd i64x1 a=$t4_{k} b=$cwide
node $t6_{k} = BitOr i64x1 a=$t5_{k} b=$y_{k}
node $t7_{k} = Mul i64x1 a=$t6_{k} b=$cneg3
node $t8_{k} = Sub i64x1 a=$t7_{k} b=$y_{k}
node $t9_{k} = Add i64x1 a=$t8_{k} b=$t8_{k}
node $t10_{k} = Sub i64x1 a=$t9_{k} b=$c7
node $t11_{k} = BitXor i64x1 a=$t10_{k} b=$x_{k}
node $sw_{k} = RegionStore i64x1 a=1 b={ix} c=$cwide
node $st_{k} = RegionStore i64x1 a=1 b={ix} c=$t11_{k}"
                );
            }
        }
        Body::Alias => {
            for k in 0..c.step {
                let _ = writeln!(s, "node $v_{k} = RegionLoad i64x1 a=0 b={}", idx(k));
            }
            for k in 0..c.step {
                let r = c.step - 1 - k;
                let _ = writeln!(
                    s,
                    "node $w_{k} = BitXor i64x1 a=$v_{k} b=$k{k}
node $st_{k} = RegionStore i64x1 a=0 b={} c=$w_{k}",
                    idx(r)
                );
            }
        }
    }
    loop_close(&mut s, c, "");
    // Checksum of the written region (generic loop: it updates a second local), plus the final i.
    let (ck_slot, ck_len) = if matches!(c.body, Body::Alias) {
        (0, "$slen")
    } else {
        (1, "$dlen")
    };
    cst(&mut s, "cfnv", 0x0100_0000_01b3);
    let _ = writeln!(
        s,
        "node $fi = LocalGet i64x1 a=0
node $sfi = LocalSet i64x1 a=2 b=$fi
node $sacc = LocalSet i64x1 a=3 b=$c0
node $sj = LocalSet i64x1 a=0 b=$c0
node $kblk = Block i64x1 a=0 b=0
node $klp = Loop i64x1 a=0 b=0
node $kj = LocalGet i64x1 a=0
node $kcmp = CmpLt maskx1 a=$kj b={ck_len}
node $knot = MaskNot maskx1 a=$kcmp
node $kbr = BrIf i64x1 a=$knot b=1
node $kv = RegionLoad i64x1 a={ck_slot} b=$kj
node $kacc = LocalGet i64x1 a=3
node $kx = BitXor i64x1 a=$kacc b=$kv
node $km = Mul i64x1 a=$kx b=$cfnv
node $kls = LocalSet i64x1 a=3 b=$km
node $knext = Add i64x1 a=$kj b=$c1
node $kls2 = LocalSet i64x1 a=0 b=$knext
node $kbr2 = Br i64x1 a=0 b=0
node $kend = End i64x1 a=0 b=0
node $kendb = End i64x1 a=0 b=0
node $racc = LocalGet i64x1 a=3
node $rfi = LocalGet i64x1 a=2
node $res = Add i64x1 a=$racc b=$rfi"
    );
    let _ = writeln!(s, "node $end_fn = End i64x1 a=$res b=1");
    let _ = writeln!(s, "output $fn");
    s
}

fn loop_open(s: &mut String, c: Case, lp_proof: u32, lim: &str, sfx: &str) {
    let (i, n) = if sfx.is_empty() {
        ("$i".to_owned(), "$n".to_owned())
    } else {
        (format!("$i_{sfx}"), format!("$n_{sfx}"))
    };
    let lim = if lim == "$n" {
        n.clone()
    } else {
        lim.to_owned()
    };
    let step = if c.step == 1 { "$c1" } else { "$cstep" };
    let _ = writeln!(s, "node $blk{sfx} = Block i64x1 a=0 b=0");
    let _ = writeln!(s, "node $lp{sfx} = Loop i64x1 proof={lp_proof} a=0 b=0");
    let _ = writeln!(s, "node {i} = LocalGet i64x1 a=0");
    let _ = writeln!(s, "node {n} = LocalGet i64x1 a=1");
    match c.shape {
        Shape::AddGt => {
            let _ = writeln!(s, "node $e{sfx} = Add i64x1 a={i} b={step}");
            let _ = writeln!(s, "node $gt{sfx} = CmpGt maskx1 a=$e{sfx} b={lim}");
            let _ = writeln!(s, "node $bri{sfx} = BrIf i64x1 a=$gt{sfx} b=1");
        }
        Shape::LtNot => {
            let _ = writeln!(s, "node $lt{sfx} = CmpLt maskx1 a={i} b={lim}");
            let _ = writeln!(s, "node $not{sfx} = MaskNot maskx1 a=$lt{sfx}");
            let _ = writeln!(s, "node $bri{sfx} = BrIf i64x1 a=$not{sfx} b=1");
        }
    }
}

fn loop_close(s: &mut String, c: Case, sfx: &str) {
    let i = if sfx.is_empty() {
        "$i".to_owned()
    } else {
        format!("$i_{sfx}")
    };
    let step = if c.step == 1 { "$c1" } else { "$cstep" };
    if matches!(c.shape, Shape::LtNot) {
        let _ = writeln!(s, "node $e{sfx} = Add i64x1 a={i} b={step}");
    }
    let _ = writeln!(s, "node $ls{sfx} = LocalSet i64x1 a=0 b=$e{sfx}");
    let _ = writeln!(s, "node $br{sfx} = Br i64x1 a=0 b=0");
    let _ = writeln!(s, "node $end_lp{sfx} = End i64x1 a=0 b=0");
    let _ = writeln!(s, "node $end_blk{sfx} = End i64x1 a=0 b=0");
}

fn empty_tables() -> AotDispatchTables {
    AotDispatchTables {
        const_segs: Vec::new(),
        br_tables: Vec::new(),
        call_tables: Vec::new(),
        chans: [None; 64],
        task_table_offset: 0,
        shared_trap_code_offset: 0,
        has_task_table: false,
        total_chan_bytes: 0,
        ffi_meta: FfiMetadata::default(),
        pthread_create_got_id: None,
        pthread_join_got_id: None,
        shared_lib: false,
        func_proof_windows: Vec::new(),
    }
}

/// Number of loops in `prog` that the fast-path detector accepts, and how many of those
/// qualify for the AVX-512 row path.
fn detected_loops(prog: &RulProgram) -> Result<(usize, usize), String> {
    let scan = ScProgramFlags::scan_program(prog).map_err(|e| e.to_string())?;
    let mut scratch = ScUnitScratch::new(scan.flags);
    let mut regions: [Option<AotRegionDecl>; 64] = [None; 64];
    for (slot, role) in [(0usize, RegionRole::Plain), (1, RegionRole::Plain)] {
        if let Some(r) = regions.get_mut(slot) {
            *r = Some(AotRegionDecl {
                min_len: 0,
                max_len: 65536,
                elem: ElemType::I64,
                role,
            });
        }
    }
    let sig = prog.proofs.iter().find_map(|pr| pr.decode_func_sig());
    let func_sigs = vec![sig];
    let tables = empty_tables();
    sc_analyze_unit(
        &prog.nodes,
        &regions,
        &func_sigs,
        &tables,
        sig,
        None,
        &mut scratch,
    )
    .map_err(|e| e.to_string())?;
    let mut count = 0;
    let mut vec = 0;
    for (idx, f) in prog.nodes.iter().enumerate() {
        if f.opcode == Opcode::Loop {
            let end_idx = scratch.nodes.get(idx).map_or(0, |n| n.aux as usize);
            if let Some(lp) = detect_int_map_loop(&prog.nodes, &scratch, &regions, idx, end_idx) {
                count += 1;
                vec += usize::from(lp.vectorizable());
            }
        }
    }
    Ok((count, vec))
}

#[derive(Debug, PartialEq, Eq)]
enum Outcome {
    Ok(i64),
    LoopBound,
    Oob,
}

fn run_both(c: Case, tag: &str) -> Result<Outcome, String> {
    let src = build(c);
    let prog = assemble_rul(&src).map_err(|e| format!("{tag}: assemble: {e}\n{src}"))?;
    verify_program(&prog).map_err(|e| format!("{tag}: verify: {e}"))?;
    let t0 = match execute_tier0_interpreter_with_input(&prog, &[], &[]) {
        Ok(r) => {
            let RuntimeValue::TypedScalar(ts) = r.output else {
                return Err(format!("{tag}: unexpected Tier 0 output {:?}", r.output));
            };
            if ts.elem != ElemType::I64 {
                return Err(format!("{tag}: unexpected Tier 0 scalar {ts:?}"));
            }
            Outcome::Ok(ts.bits.cast_signed())
        }
        Err(ExecError::LoopBoundExceeded { .. }) => Outcome::LoopBound,
        Err(ExecError::RegionBoundsOutOfRange { .. }) => Outcome::Oob,
        Err(e) => return Err(format!("{tag}: Tier 0 error {e:?}")),
    };
    // Three AOT builds: with the AVX-512 row path (taken when the CPU has it), without it,
    // and with it but the CPU probe forced to "unavailable" (the fallback taken on older CPUs).
    for mode in [0u8, 1, 2] {
        let exe =
            std::env::temp_dir().join(format!("rul_intloop_{tag}_{mode}_{}", std::process::id()));
        INTLOOP_AVX512_TEST_MODE.with(|f| f.set(mode));
        let built = compile_rl_to_executable(&prog, &exe);
        INTLOOP_AVX512_TEST_MODE.with(|f| f.set(0));
        built.map_err(|e| format!("{tag}: compile: {e}"))?;
        let res = run_compiled_scalar_executable(&exe);
        let _ = std::fs::remove_file(&exe);
        let aot = match res {
            Ok(v) => Outcome::Ok(v.to_bits().cast_signed()),
            Err(AotError::ContractAssertionFailed) => Outcome::LoopBound,
            Err(AotError::GatherOutOfBounds) => Outcome::Oob,
            Err(e) => return Err(format!("{tag}: AOT error {e:?}")),
        };
        if t0 != aot {
            return Err(format!(
                "{tag} (avx512 mode {mode}): Tier 0 {t0:?} != AOT {aot:?}"
            ));
        }
    }
    // The AArch64 port of the fast path, under qemu when this is not an AArch64 machine.
    if let Some(runner) = aarch64_runner() {
        let exe =
            std::env::temp_dir().join(format!("rul_intloop_{tag}_a64_{}", std::process::id()));
        compile_rl_to_executable_for_target(&prog, &exe, AotTarget::AArch64Linux)
            .map_err(|e| format!("{tag}: aarch64 compile: {e}"))?;
        let mut cmd = match runner.split_first() {
            Some((prog, args)) => {
                let mut c = std::process::Command::new(prog);
                c.args(args).arg(&exe);
                c
            }
            None => std::process::Command::new(&exe),
        };
        let out = cmd
            .output()
            .map_err(|e| format!("{tag}: run aarch64: {e}"))?;
        let _ = std::fs::remove_file(&exe);
        let a64 = match out.status.code() {
            Some(0) => {
                let bytes: [u8; 8] =
                    out.stdout.as_slice().try_into().map_err(|_e| {
                        format!("{tag}: aarch64 stdout is {} bytes", out.stdout.len())
                    })?;
                Outcome::Ok(i64::from_le_bytes(bytes))
            }
            Some(70) => Outcome::LoopBound,
            Some(71) => Outcome::Oob,
            other => return Err(format!("{tag}: aarch64 exit {other:?}")),
        };
        if t0 != a64 {
            return Err(format!("{tag} (aarch64): Tier 0 {t0:?} != AOT {a64:?}"));
        }
    }
    Ok(t0)
}

/// How to run an AArch64 Linux executable here: directly on an AArch64 Linux machine,
/// through `qemu-aarch64` elsewhere, or not at all when neither is possible.
fn aarch64_runner() -> Option<&'static [&'static str]> {
    if cfg!(all(target_os = "linux", target_arch = "aarch64")) {
        return Some(&[]);
    }
    let has_qemu = std::process::Command::new("qemu-aarch64")
        .arg("--version")
        .output()
        .is_ok_and(|o| o.status.success());
    (cfg!(target_os = "linux") && has_qemu).then_some(&["qemu-aarch64"])
}

fn base(shape: Shape, body: Body, step: i64) -> Case {
    Case {
        shape,
        body,
        step,
        start: 0,
        n: 0,
        src_len: 0,
        dst_len: 0,
        bound: Some(100_000),
        limit_pre: false,
    }
}

#[test]
fn intloop_detects_canonical_shapes_and_bails_on_others() -> Result<(), String> {
    for shape in [Shape::AddGt, Shape::LtNot] {
        for body in [Body::Murmur, Body::Mix, Body::Alias] {
            for step in [1, 2, 4, 8] {
                for limit_pre in [false, true] {
                    let c = Case {
                        n: 16,
                        src_len: 16,
                        dst_len: 16,
                        limit_pre,
                        ..base(shape, body, step)
                    };
                    let prog = assemble_rul(&build(c)).map_err(|e| e.to_string())?;
                    // The fill and checksum loops are not map loops, so only the target loop is taken.
                    let (got, vec) = detected_loops(&prog)?;
                    assert_eq!(got, 1, "{shape:?} {body:?} step={step} pre={limit_pre}");
                    // The row path needs every copy of the body to touch only its own row:
                    // Murmur always does; Mix reads row `i` from every copy and Alias reverses
                    // the rows of a group, so those two only qualify with step 1.
                    let want_vec = usize::from(matches!(body, Body::Murmur) || step == 1);
                    assert_eq!(vec, want_vec, "vec: {shape:?} {body:?} step={step}");
                }
            }
        }
    }
    // A step that is not a power of two, or an index outside `0..step`, is left to the generic loop.
    let c = Case {
        n: 16,
        src_len: 16,
        dst_len: 16,
        ..base(Shape::AddGt, Body::Murmur, 3)
    };
    let prog = assemble_rul(&build(c)).map_err(|e| e.to_string())?;
    assert_eq!(detected_loops(&prog)?.0, 0);
    Ok(())
}

#[test]
fn intloop_results_match_tier0_across_lengths() -> Result<(), String> {
    let mut checked = 0usize;
    for shape in [Shape::AddGt, Shape::LtNot] {
        for body in [Body::Murmur, Body::Mix, Body::Alias] {
            for step in [1, 2, 4, 8] {
                for (start, n) in [
                    (0, 0),
                    (0, 1),
                    (0, 3),
                    (0, 4),
                    (0, 5),
                    (0, 7),
                    (0, 8),
                    (0, 9),
                    (0, 17),
                    (0, 64),
                    (0, 67),
                    (3, 50),
                    (5, 5),
                    (9, 4),
                    // Long enough for the 8- and 16-row vector loop plus a scalar tail.
                    (0, 128),
                    (1, 160),
                    (8, 203),
                    (2, 210),
                ] {
                    let limit_pre = n % 2 == 1;
                    let c = Case {
                        start,
                        n,
                        src_len: 220,
                        dst_len: 220,
                        limit_pre,
                        ..base(shape, body, step)
                    };
                    let tag = format!("ok_{shape:?}_{body:?}_{step}_{start}_{n}");
                    match run_both(c, &tag)? {
                        Outcome::Ok(..) => {}
                        other => return Err(format!("{tag}: expected success, got {other:?}")),
                    }
                    checked += 1;
                }
            }
        }
    }
    assert!(checked > 200);
    Ok(())
}

#[test]
fn intloop_trap_parity_bounds_and_loop_bound() -> Result<(), String> {
    // (start, n, src_len, dst_len, bound, expected)
    let cases = [
        // Source too short: generic loop reaches the bad row and traps 71.
        (0i64, 40i64, 20i64, 80i64, Some(1000u32), Outcome::Oob),
        // Destination too short.
        (0, 40, 80, 23, Some(1000), Outcome::Oob),
        // Loop bound reached before any bad index: 70.
        (0, 40, 80, 80, Some(10), Outcome::LoopBound),
        // Bound and OOB race: OOB at row 20 comes first (bound 30 iterations).
        (0, 60, 20, 80, Some(30), Outcome::Oob),
        // Bound first (10 iterations), OOB would only come at row 20.
        (0, 60, 20, 80, Some(10), Outcome::LoopBound),
        // Negative start: first access traps.
        (-3, 10, 80, 80, Some(1000), Outcome::Oob),
        // Loop bound of 1: the second back edge traps.
        (0, 10, 80, 80, Some(1), Outcome::LoopBound),
    ];
    for shape in [Shape::AddGt, Shape::LtNot] {
        for body in [Body::Murmur, Body::Mix] {
            for step in [1, 4, 8] {
                for (ci, (start, n, src_len, dst_len, bound, want)) in cases.iter().enumerate() {
                    // Scale rows by the step so every case runs the same number of iterations.
                    let c = Case {
                        start: start * step,
                        n: n * step,
                        src_len: src_len * step,
                        dst_len: dst_len * step,
                        bound: *bound,
                        ..base(shape, body, step)
                    };
                    let tag = format!("trap_{shape:?}_{body:?}_{step}_{ci}");
                    let got = run_both(c, &tag)?;
                    if std::mem::discriminant(&got) != std::mem::discriminant(want) {
                        return Err(format!("{tag}: expected {want:?}, got {got:?}"));
                    }
                }
            }
        }
    }
    // Exactly at the bound: `bound` back edges are allowed, the next one traps.
    for (n, want_trap) in [(10i64, false), (11, true), (12, true)] {
        let c = Case {
            n,
            src_len: 80,
            dst_len: 80,
            bound: Some(10),
            ..base(Shape::AddGt, Body::Murmur, 1)
        };
        let got = run_both(c, &format!("edge_{n}"))?;
        assert_eq!(
            matches!(got, Outcome::LoopBound),
            want_trap,
            "n={n}: {got:?}"
        );
    }
    Ok(())
}
