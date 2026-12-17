//! Self-hosting step 1: the `.rl` reader written in Rul (`selfhost/rl_reader.rul`) must agree
//! byte for byte with the Rust reader (`RulProgram::from_rl_bytes`).
//!
//! `rust_dump` below prints the decoded program (or the first `RulFormatError`) in the text
//! format documented at the top of `selfhost/rl_reader.rul`. The test compiles the Rul reader to
//! a native executable, feeds it every image of a corpus (assembled stdlib modules, hand-written
//! programs, random valid images, and systematic and random corruptions of all of them), and
//! compares stdout and exit code with `rust_dump`.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]
#![deny(clippy::panic)]
#![deny(clippy::indexing_slicing)]

use std::fmt::Write as _;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use rul::aot::compile_rl_to_executable;
use rul::bytecode::{
    ArenaDescriptor, ElemType, ExecPolicy, NodeFrame, Opcode, ProofEntry, ProofRuleKind,
    RulFormatError, RulProgram, ScheduleHint, SimdWidth, TokenMode, TokenOp, TypeLane,
};
use rul::transpiler::assemble_rul;

/// Rust reference: the dump the Rul reader must print for `bytes`, and its exit code.
fn rust_dump(bytes: &[u8]) -> (String, i32) {
    let program = match RulProgram::from_rl_bytes(bytes) {
        Ok(program) => program,
        Err(err) => return (format!("ERR {}\n", error_line(&err)), 1),
    };
    let minor = bytes.get(5).copied().unwrap_or(0);
    let mut out = String::new();
    let _ = writeln!(out, "rl 01 {minor:02x}");
    let _ = writeln!(
        out,
        "hash {:016x} cap {:016x} output {:08x}",
        program.compute_graph_hash(),
        program.capability_mask,
        program.output_node
    );
    let _ = writeln!(
        out,
        "counts {:08x} {:08x} {:08x}",
        program.arenas.len(),
        program.proofs.len(),
        program.nodes.len()
    );
    let _ = writeln!(
        out,
        "bytes {:08x} {:08x} {:08x} {:08x}",
        program.const_data.len(),
        program.link_meta.len(),
        program.ffi_meta.len(),
        program.export_meta.len()
    );
    for a in &program.arenas {
        let _ = writeln!(
            out,
            "A {:08x} {:08x} {:02x} {:02x} {:02x} {:04x} {:04x}",
            a.arena_id,
            a.element_count,
            a.type_lane.elem as u8,
            a.type_lane.width as u8,
            u8::from(a.mutable),
            a.alignment,
            a.initial_version
        );
    }
    for p in &program.proofs {
        let _ = writeln!(
            out,
            "P {:04x} {:04x} {:08x} {:08x} {:08x}",
            p.rule_kind as u16, p.target_arena, p.bound_lo, p.bound_hi, p.witness_node
        );
    }
    for n in &program.nodes {
        let _ = writeln!(
            out,
            "N {:02x} {:02x} {:02x} {:02x} {:02x} {:02x} {:02x} {:04x} {:04x} {:08x} {:08x}",
            n.opcode as u8,
            n.type_lane.elem as u8,
            n.type_lane.width as u8,
            n.schedule.fusion_group,
            n.schedule.policy as u8,
            n.proof_idx,
            n.token_op.mode as u8,
            n.token_op.arena_id,
            n.token_op.version,
            n.in_a,
            n.in_b
        );
    }
    for (name, data) in [
        ("const", &program.const_data),
        ("link", &program.link_meta),
        ("ffi", &program.ffi_meta),
        ("export", &program.export_meta),
    ] {
        let _ = writeln!(out, "S {name} {:08x}", data.len());
        for line in data.chunks(32) {
            for b in line {
                let _ = write!(out, "{b:02x}");
            }
            out.push('\n');
        }
    }
    out.push_str("end\n");
    (out, 0)
}

fn error_line(err: &RulFormatError) -> String {
    match err {
        RulFormatError::BadMagic => "BadMagic".to_owned(),
        RulFormatError::TruncatedSection(section) => format!("TruncatedSection {section}"),
        RulFormatError::SectionTooLarge => "SectionTooLarge".to_owned(),
        RulFormatError::LengthMismatch { expected, actual } => {
            format!("LengthMismatch {expected:016x} {actual:016x}")
        }
        RulFormatError::HashMismatch { expected, actual } => {
            format!("HashMismatch {expected:016x} {actual:016x}")
        }
        RulFormatError::UnknownOpcode(v) => format!("UnknownOpcode {v:016x}"),
        RulFormatError::InvalidTypeLane(v) => format!("InvalidTypeLane {v:016x}"),
        RulFormatError::InvalidScheduleHint(v) => format!("InvalidScheduleHint {v:016x}"),
        RulFormatError::InvalidTokenMode(v) => format!("InvalidTokenMode {v:016x}"),
        RulFormatError::InvalidProofRule(v) => format!("InvalidProofRule {v:016x}"),
        RulFormatError::InvalidReservedHeader => "InvalidReservedHeader".to_owned(),
        RulFormatError::InvalidLinkMetadata(s) => format!("InvalidLinkMetadata {s}"),
        RulFormatError::InvalidFfiMetadata(s) => format!("InvalidFfiMetadata {s}"),
        RulFormatError::InvalidExportMetadata(s) => format!("InvalidExportMetadata {s}"),
    }
}

/// Deterministic xorshift64* generator, so every run checks the same corpus.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn below(&mut self, n: u64) -> u64 {
        self.next() % n.max(1)
    }

    fn pick<T: Copy>(&mut self, items: &[T], fallback: T) -> T {
        let idx = usize::try_from(self.below(items.len() as u64)).unwrap_or(0);
        items.get(idx).copied().unwrap_or(fallback)
    }

    fn bytes(&mut self, len: usize) -> Vec<u8> {
        (0..len).map(|_| (self.next() >> 56) as u8).collect()
    }
}

fn valid_opcodes() -> Vec<u8> {
    (0..=u8::MAX)
        .filter(|b| Opcode::from_u8(*b).is_ok())
        .collect()
}

fn random_lane(rng: &mut Rng) -> TypeLane {
    let elem = rng.pick(
        &[
            ElemType::F64,
            ElemType::I64,
            ElemType::BoolMask,
            ElemType::U8,
        ],
        ElemType::I64,
    );
    let width = rng.pick(
        &[SimdWidth::Scalar, SimdWidth::Lane4, SimdWidth::Lane8],
        SimdWidth::Scalar,
    );
    TypeLane { elem, width }
}

/// A random image that the Rust reader accepts (it checks the container, not the program).
fn random_valid_program(rng: &mut Rng) -> RulProgram {
    let arenas = (0..rng.below(4))
        .map(|i| ArenaDescriptor {
            arena_id: u32::try_from(i).unwrap_or(0),
            element_count: rng.next() as u32,
            type_lane: random_lane(rng),
            mutable: rng.below(2) == 1,
            alignment: rng.next() as u16,
            initial_version: rng.next() as u16,
        })
        .collect();
    let rules = [
        ProofRuleKind::SliceBounds,
        ProofRuleKind::GatherIndexInBounds,
        ProofRuleKind::BlockSig,
        ProofRuleKind::LoopBound,
        ProofRuleKind::FuncSig,
        ProofRuleKind::RegionDecl,
        ProofRuleKind::RegionIndexInBounds,
        ProofRuleKind::FuncRegionEffect,
        ProofRuleKind::ConstDataSeg,
        ProofRuleKind::ConstDataInBounds,
        ProofRuleKind::BrTableSpec,
        ProofRuleKind::CallTable,
        ProofRuleKind::ChanDecl,
        ProofRuleKind::FuncProofBase,
    ];
    let with_fpb = rng.below(4) == 0;
    let proofs = (0..rng.below(6))
        .map(|_| {
            let mut rule = rng.pick(&rules, ProofRuleKind::LoopBound);
            if rule == ProofRuleKind::FuncProofBase && !with_fpb {
                rule = ProofRuleKind::FuncSig;
            }
            ProofEntry {
                rule_kind: rule,
                target_arena: rng.next() as u16,
                bound_lo: rng.next() as u32,
                bound_hi: rng.next() as u32,
                witness_node: rng.next() as u32,
            }
        })
        .collect();
    let opcodes = valid_opcodes();
    let nodes = (0..rng.below(40))
        .map(|_| {
            let opcode = rng.pick(&opcodes, 0x05);
            let mode = rng.pick(
                &[
                    TokenMode::PureValue,
                    TokenMode::ReadLease,
                    TokenMode::AffineConsume,
                ],
                TokenMode::PureValue,
            );
            let policy = rng.pick(
                &[
                    ExecPolicy::AutoL1Tile,
                    ExecPolicy::SimdStream,
                    ExecPolicy::MultiCore,
                    ExecPolicy::GpuDma,
                ],
                ExecPolicy::AutoL1Tile,
            );
            NodeFrame {
                opcode: Opcode::from_u8(opcode).unwrap_or(Opcode::ConstI64),
                type_lane: random_lane(rng),
                schedule: ScheduleHint {
                    fusion_group: (rng.next() & 0x0F) as u8,
                    policy,
                },
                proof_idx: rng.next() as u8,
                token_op: TokenOp {
                    mode,
                    arena_id: (rng.next() & 0x3FFF) as u16,
                    version: rng.next() as u16,
                },
                in_a: rng.next() as u32,
                in_b: rng.next() as u32,
            }
        })
        .collect();
    let section = |rng: &mut Rng| {
        if rng.below(2) == 0 {
            Vec::new()
        } else {
            let len = usize::try_from(rng.below(70)).unwrap_or(0) + 1;
            rng.bytes(len)
        }
    };
    let const_data = section(rng);
    let link_meta = section(rng);
    let mut ffi_meta = section(rng);
    match rng.below(4) {
        0 => ffi_meta = b"RLFF\x02\x00\x01\x00".to_vec(),
        1 => ffi_meta = b"RLFF\x01\x00\x01\x00".to_vec(),
        _ => {}
    }
    let export_meta = if rng.below(4) == 0 {
        section(rng)
    } else {
        Vec::new()
    };
    RulProgram {
        capability_mask: rng.next(),
        arenas,
        proofs,
        nodes,
        output_node: rng.next() as u32,
        const_data,
        link_meta,
        ffi_meta,
        export_meta,
    }
}

fn set(bytes: &mut [u8], at: usize, value: u8) {
    if let Some(b) = bytes.get_mut(at) {
        *b = value;
    }
}

fn put_u32(bytes: &mut [u8], at: usize, value: u32) {
    for (k, b) in value.to_le_bytes().into_iter().enumerate() {
        set(bytes, at + k, b);
    }
}

/// Rewrites the header hash so the image gets past the hash check (when nothing else fails).
fn fix_hash(bytes: &mut [u8]) {
    if let Err(RulFormatError::HashMismatch { actual, .. }) = RulProgram::from_rl_bytes(bytes) {
        for (k, b) in actual.to_le_bytes().into_iter().enumerate() {
            set(bytes, 8 + k, b);
        }
    }
}

fn u32_at(bytes: &[u8], at: usize) -> usize {
    let mut v = [0u8; 4];
    for (k, b) in v.iter_mut().enumerate() {
        *b = bytes.get(at + k).copied().unwrap_or(0);
    }
    u32::from_le_bytes(v) as usize
}

/// Systematic corruptions of one valid image, each aimed at one check of the reader.
fn mutations(base: &[u8], rng: &mut Rng) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    let mut with = |f: &dyn Fn(&mut Vec<u8>)| {
        let mut m = base.to_vec();
        f(&mut m);
        out.push(m);
    };
    // Every header byte, set to a few values (with and without a fixed-up hash).
    for at in 0..64 {
        for value in [0u8, 1, 2, 0x80, 0xFF] {
            with(&|m| set(m, at, value));
            with(&|m| {
                set(m, at, value);
                fix_hash(m);
            });
        }
    }
    // Length: truncations and trailing bytes.
    with(&|m| m.clear());
    with(&|m| m.truncate(63));
    with(&|m| {
        let n = m.len().saturating_sub(1);
        m.truncate(n);
    });
    with(&|m| m.push(0));
    // Section limits.
    with(&|m| put_u32(m, 24, 1_000_001));
    with(&|m| put_u32(m, 32, 1_000_000));
    with(&|m| put_u32(m, 40, 8 * 1024 * 1024 + 1));
    with(&|m| put_u32(m, 52, 2 * 1024 * 1024 + 1));
    let arenas = u32_at(base, 24);
    let proofs = u32_at(base, 28);
    let nodes = u32_at(base, 32);
    for i in 0..arenas.min(3) {
        let at = 64 + i * 16;
        for lane in [0x00u8, 0x12, 0x21, 0x41, 0x58, 0xFF] {
            with(&|m| {
                set(m, at + 8, lane);
                fix_hash(m);
            });
        }
        for mutable in [0u8, 1, 2, 0xFF] {
            with(&|m| {
                set(m, at + 9, mutable);
                fix_hash(m);
            });
        }
        with(&|m| {
            put_u32(m, at + 12, 0x0001_0000);
            fix_hash(m);
        });
    }
    for i in 0..proofs.min(4) {
        let at = 64 + (arenas + i) * 16;
        for rule in [0u8, 14, 15, 0xFF] {
            with(&|m| {
                set(m, at, rule);
                fix_hash(m);
            });
        }
        with(&|m| {
            set(m, at + 1, 1);
            fix_hash(m);
        });
    }
    for _ in 0..nodes.min(6) {
        let i = usize::try_from(rng.below(nodes as u64)).unwrap_or(0);
        let at = 64 + (arenas + proofs + i) * 16;
        for op in [0x00u8, 0x0A, 0x31, 0x38, 0x3A, 0x93, 0xFF] {
            with(&|m| {
                set(m, at, op);
                fix_hash(m);
            });
        }
        for lane in [0x00u8, 0x22, 0x55, 0x61] {
            with(&|m| {
                set(m, at + 1, lane);
                fix_hash(m);
            });
        }
        for sched in [0x04u8, 0xF3, 0xFF, 0x10] {
            with(&|m| {
                set(m, at + 2, sched);
                fix_hash(m);
            });
        }
        for top in [0x40u8, 0x80, 0xC0, 0xFF] {
            with(&|m| {
                set(m, at + 7, top);
                fix_hash(m);
            });
        }
    }
    // Random byte flips anywhere, half of them with a fixed-up hash.
    for k in 0..40 {
        let len = base.len().max(1) as u64;
        let at = usize::try_from(rng.below(len)).unwrap_or(0);
        let value = (rng.next() >> 56) as u8;
        with(&|m| {
            set(m, at, value);
            if k % 2 == 0 {
                fix_hash(m);
            }
        });
    }
    out
}

fn hand_written_sources() -> Vec<(&'static str, &'static str)> {
    vec![
        (
            "columnar_arena",
            "\
cap 0x0
arena 0 len=8 lane=f64x8
node $x = ArenaInput f64x8 fg=1 pol=simd tok=read(0,1) a=0 b=0
node $c = ConstF64 f64x1 fg=1 pol=simd const=5.0
node $m = CmpGt maskx8 fg=1 pol=simd a=$x b=$c
node $s = SelectZero f64x8 fg=1 pol=simd a=$m b=$x
node $r = ReduceSum f64x1 fg=1 pol=simd a=$s b=0
node $o = AssertContract f64x1 fg=1 pol=simd a=$r b=0
output $o
",
        ),
        (
            "mutable_arenas",
            "\
cap 0x0
arena 0 len=16 lane=f64x8
arena 1 len=16 lane=f64x8 mut=true ver=1
node $x = ArenaInput f64x8 fg=1 pol=simd tok=read(0,1) a=0 b=0
node $c = ConstF64 f64x1 fg=1 pol=simd const=2.0
node $y = Mul f64x8 fg=1 pol=simd a=$x b=$c
node $w = ArenaMutate f64x8 fg=1 pol=simd tok=consume(1,1) a=1 b=$y
node $r = ReduceSum f64x1 fg=1 pol=simd a=$y b=0
output $r
",
        ),
        (
            "empty_header_only",
            "\
cap 0x0
node $z = ConstI64 i64x1 const_i64=0
output $z
",
        ),
    ]
}

fn corpus(root: &Path) -> Result<Vec<(String, Vec<u8>)>, String> {
    let mut bases: Vec<(String, Vec<u8>)> = Vec::new();
    let mut add_source = |name: String, src: &str| -> Result<(), String> {
        let program = assemble_rul(src).map_err(|e| format!("assemble {name}: {e}"))?;
        bases.push((name, program.to_rl_bytes()));
        Ok(())
    };
    let mut paths: Vec<PathBuf> = std::fs::read_dir(root.join("stdlib"))
        .map_err(|e| e.to_string())?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|x| x == "rul"))
        .collect();
    paths.push(root.join("selfhost").join("rl_reader.rul"));
    paths.sort();
    for path in paths {
        let src = std::fs::read_to_string(&path).map_err(|e| e.to_string())?;
        add_source(path.display().to_string(), &src)?;
    }
    for (name, src) in hand_written_sources() {
        add_source(name.to_owned(), src)?;
    }
    // The 64-byte image of an empty program (header only).
    bases.push((
        "empty".to_owned(),
        RulProgram {
            capability_mask: 0,
            arenas: Vec::new(),
            proofs: Vec::new(),
            nodes: Vec::new(),
            output_node: 0,
            const_data: Vec::new(),
            link_meta: Vec::new(),
            ffi_meta: Vec::new(),
            export_meta: Vec::new(),
        }
        .to_rl_bytes(),
    ));
    let mut rng = Rng(0x9E37_79B9_7F4A_7C15);
    for i in 0..60 {
        bases.push((
            format!("random_valid_{i}"),
            random_valid_program(&mut rng).to_rl_bytes(),
        ));
    }
    let mut all = Vec::new();
    for (name, bytes) in &bases {
        all.push((name.clone(), bytes.clone()));
        // Mutating every node of the big stdlib images adds nothing; sample them.
        for (k, m) in mutations(bytes, &mut rng).into_iter().enumerate() {
            all.push((format!("{name}#m{k}"), m));
        }
    }
    Ok(all)
}

fn run_reader(exe: &Path, input: &[u8]) -> Result<(String, i32), String> {
    let mut child = Command::new(exe)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| e.to_string())?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(input).map_err(|e| e.to_string())?;
    }
    let out = child.wait_with_output().map_err(|e| e.to_string())?;
    let stdout = String::from_utf8(out.stdout).map_err(|e| e.to_string())?;
    Ok((stdout, out.status.code().unwrap_or(-1)))
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
#[test]
fn selfhost_rl_reader_matches_rust_byte_for_byte() -> Result<(), String> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let src = std::fs::read_to_string(root.join("selfhost").join("rl_reader.rul"))
        .map_err(|e| e.to_string())?;
    let reader = assemble_rul(&src).map_err(|e| format!("assemble rl_reader.rul: {e}"))?;
    let work = std::env::temp_dir().join(format!("rul_selfhost_rl_reader_{}", std::process::id()));
    std::fs::create_dir_all(&work).map_err(|e| e.to_string())?;
    let exe = work.join("rl_reader");
    compile_rl_to_executable(&reader, &exe).map_err(|e| format!("compile: {e:?}"))?;

    let corpus = corpus(&root)?;
    let mut accepted = 0usize;
    let mut kinds: std::collections::BTreeMap<String, usize> = std::collections::BTreeMap::new();
    let mut failures = Vec::new();
    for (name, bytes) in &corpus {
        let expected = rust_dump(bytes);
        let actual = run_reader(&exe, bytes)?;
        if expected.1 == 0 {
            accepted += 1;
        }
        let kind = expected
            .0
            .split_whitespace()
            .take(2)
            .collect::<Vec<_>>()
            .join(" ");
        let kind = if expected.1 == 0 {
            "OK".to_owned()
        } else {
            kind
        };
        *kinds.entry(kind).or_default() += 1;
        if actual != expected {
            failures.push(format!(
                "{name}: rust={:?} rul={:?}",
                expected.0.lines().next(),
                actual.0.lines().next()
            ));
        }
    }
    let _ = std::fs::remove_dir_all(&work);
    println!(
        "selfhost rl_reader: {} images ({accepted} accepted), {} mismatches",
        corpus.len(),
        failures.len()
    );
    println!("by outcome: {kinds:?}");
    if failures.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "{} of {} images differ:\n{}",
            failures.len(),
            corpus.len(),
            failures.join("\n")
        ))
    }
}
