//! Tests for the columnar export kernels after the mask-output and unrolling work:
//!
//! * a comparison can be stored straight into a mutable `BoolMask` caller buffer
//!   (one byte per row, the layout of a DuckDB `BOOLEAN` vector);
//! * the AVX2 (x86_64) and NEON (`AArch64`) row loops are unrolled, with a 1-step tail
//!   and a scalar tail behind it.
//!
//! Every export is run through the Tier 0 oracle and through a native `.so` loaded by a
//! small C host, for lengths that hit each path (empty, scalar tail only, one vector step,
//! one unrolled trip, and several trips plus every tail size). Output buffers carry guard
//! bytes so a store past `n` is caught. Results must match bit for bit, except that two NaNs
//! count as equal: the sign of a NaN result can differ between Tier 0 and native code (it
//! did before this work as well). Mask bytes must match exactly. When an
//! `aarch64-linux-gnu-gcc` cross compiler and `qemu-aarch64` are installed, the `AArch64`
//! build is checked the same way under qemu.

use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use crate::aot::{compile_shared_lib_elf64_for_target, AotTarget};
use crate::engine::{execute_tier0_export_call, Tier0ExportArg};
use crate::transpiler::assemble_rul;
use crate::verifier::verify_shared_library;

/// `(symbol, number of f64 inputs, output is a mask)`, in `c_export` order.
const EXPORTS: [(&str, usize, bool); 5] = [
    ("rul_t_gt_mask", 2, true),
    ("rul_t_eq_mask", 2, true),
    ("rul_t_muladd", 3, false),
    ("rul_t_dot", 2, false),
    ("rul_t_scale", 1, false),
];

const SRC: &str = r#"
cap NONE
c_export 0 func=0 sym="rul_t_gt_mask" params=buf_ro(0),buf_ro(1),buf_mut(3),i64 ret=i64
c_export 1 func=1 sym="rul_t_eq_mask" params=buf_ro(0),buf_ro(1),buf_mut(3),i64 ret=i64
c_export 2 func=2 sym="rul_t_muladd" params=buf_ro(0),buf_ro(1),buf_ro(2),buf_mut(4),i64 ret=i64
c_export 3 func=3 sym="rul_t_dot" params=buf_ro(0),buf_ro(1),buf_mut(4),i64 ret=f64
c_export 4 func=4 sym="rul_t_scale" params=buf_ro(0),buf_mut(4),i64 ret=i64
proof 1 rule=region_decl target=0 lo=0 hi=65536 witness=f64:plain
proof 2 rule=region_decl target=1 lo=0 hi=65536 witness=f64:plain
proof 3 rule=region_decl target=2 lo=0 hi=65536 witness=f64:plain
proof 4 rule=region_decl target=3 lo=0 hi=65536 witness=mask:plain
proof 5 rule=region_decl target=4 lo=0 hi=65536 witness=f64:plain
proof 10 rule=func_sig target=0 lo=1 hi=i64 witness=i64
proof 11 rule=func_region_effect func=0 slot=0 pre=leased post=leased
proof 12 rule=func_region_effect func=0 slot=1 pre=leased post=leased
proof 13 rule=func_region_effect func=0 slot=3 pre=owned post=owned
proof 20 rule=func_sig target=1 lo=1 hi=i64 witness=i64
proof 21 rule=func_region_effect func=1 slot=0 pre=leased post=leased
proof 22 rule=func_region_effect func=1 slot=1 pre=leased post=leased
proof 23 rule=func_region_effect func=1 slot=3 pre=owned post=owned
proof 30 rule=func_sig target=2 lo=1 hi=i64 witness=i64
proof 31 rule=func_region_effect func=2 slot=0 pre=leased post=leased
proof 32 rule=func_region_effect func=2 slot=1 pre=leased post=leased
proof 33 rule=func_region_effect func=2 slot=2 pre=leased post=leased
proof 34 rule=func_region_effect func=2 slot=4 pre=owned post=owned
proof 40 rule=func_sig target=3 lo=1 hi=i64 witness=f64
proof 41 rule=func_region_effect func=3 slot=0 pre=leased post=leased
proof 42 rule=func_region_effect func=3 slot=1 pre=leased post=leased
proof 43 rule=func_region_effect func=3 slot=4 pre=owned post=owned
proof 50 rule=func_sig target=4 lo=1 hi=i64 witness=i64
proof 51 rule=func_region_effect func=4 slot=0 pre=leased post=leased
proof 52 rule=func_region_effect func=4 slot=4 pre=owned post=owned
node $f0 = Func i64x1 a=0 b=0
node $f0n = LocalGet i64x1 a=0 b=0
node $f0a = RegionColumn f64x4 a=0 b=$f0n
node $f0b = RegionColumn f64x4 a=1 b=$f0n
node $f0m = CmpGt maskx4 a=$f0a b=$f0b
node $f0st = RegionColumnStore maskx4 a=3 b=$f0n c=$f0m
node $f0r = Return i64x1 a=$f0n b=0
node $f0e = End i64x1 a=0 b=0
node $f1 = Func i64x1 a=1 b=0
node $f1n = LocalGet i64x1 a=0 b=0
node $f1a = RegionColumn f64x4 a=0 b=$f1n
node $f1b = RegionColumn f64x4 a=1 b=$f1n
node $f1m = CmpEq maskx4 a=$f1a b=$f1b
node $f1st = RegionColumnStore maskx4 a=3 b=$f1n c=$f1m
node $f1r = Return i64x1 a=$f1n b=0
node $f1e = End i64x1 a=0 b=0
node $f2 = Func i64x1 a=2 b=0
node $f2n = LocalGet i64x1 a=0 b=0
node $f2a = RegionColumn f64x4 a=0 b=$f2n
node $f2b = RegionColumn f64x4 a=1 b=$f2n
node $f2c = RegionColumn f64x4 a=2 b=$f2n
node $f2p = Mul f64x4 a=$f2a b=$f2b
node $f2s = Add f64x4 a=$f2p b=$f2c
node $f2st = RegionColumnStore f64x4 a=4 b=$f2n c=$f2s
node $f2r = Return i64x1 a=$f2n b=0
node $f2e = End i64x1 a=0 b=0
node $f3 = Func f64x1 a=3 b=0
node $f3n = LocalGet i64x1 a=0 b=0
node $f3a = RegionColumn f64x4 a=0 b=$f3n
node $f3b = RegionColumn f64x4 a=1 b=$f3n
node $f3p = Mul f64x4 a=$f3a b=$f3b
node $f3st = RegionColumnStore f64x4 a=4 b=$f3n c=$f3p
node $f3sum = ReduceSum f64x1 a=$f3p b=0
node $f3e = End f64x1 a=$f3sum b=1
node $f4 = Func i64x1 a=4 b=0
node $f4n = LocalGet i64x1 a=0 b=0
node $f4a = RegionColumn f64x4 a=0 b=$f4n
node $f4k = ConstF64 f64x4 const=-2.5
node $f4p = Mul f64x4 a=$f4a b=$f4k
node $f4st = RegionColumnStore f64x4 a=4 b=$f4n c=$f4p
node $f4r = Return i64x1 a=$f4n b=0
node $f4e = End i64x1 a=0 b=0
output $f0
"#;

/// Lengths around every boundary of the unrolled loops (x86: 16 rows a trip, 4 a step;
/// `AArch64`: 8 rows a trip, 2 a step) and the DuckDB vector size.
fn lengths() -> Vec<usize> {
    let mut v: Vec<usize> = (0..=40).collect();
    v.extend([
        47, 48, 49, 63, 64, 65, 127, 128, 129, 1003, 2047, 2048, 2049, 2051,
    ]);
    v
}

/// Deterministic inputs with NaN, infinities, signed zeros, small integers (for ties) and
/// wide-range values.
fn inputs(n: usize, salt: u64) -> [Vec<f64>; 3] {
    let mut s = 0x9E37_79B9_7F4A_7C15u64 ^ salt.wrapping_mul(0xD6E8_FEB8_6659_FD93);
    let mut next = move || {
        s ^= s << 13;
        s ^= s >> 7;
        s ^= s << 17;
        s
    };
    let mut cols: [Vec<f64>; 3] = [Vec::new(), Vec::new(), Vec::new()];
    for col in &mut cols {
        col.reserve(n);
        for _ in 0..n {
            let r = next();
            let v = match r % 9 {
                0 => f64::NAN,
                1 => f64::INFINITY,
                2 => f64::NEG_INFINITY,
                3 => -0.0,
                4 => 0.0,
                5 | 6 => f64::from(u32::try_from((r >> 40) % 5).unwrap_or(0)),
                _ => {
                    f64::from_bits((r >> 1) & 0x43FF_FFFF_FFFF_FFFF)
                        * if r & 1 == 0 { 1.0 } else { -1.0 }
                }
            };
            col.push(v);
        }
    }
    // Exact ties every third row, so CmpEq and CmpGt see equal pairs too.
    for i in (0..n).step_by(3) {
        if let (Some(a), Some(b)) = (cols[0].get(i).copied(), cols[1].get_mut(i)) {
            *b = a;
        }
    }
    cols
}

fn f64_bytes(v: &[f64]) -> Vec<u8> {
    v.iter().flat_map(|x| x.to_le_bytes()).collect()
}

/// Runs every export through Tier 0 for every length and writes the cases file the C host
/// reads: per case `u32 export, u64 n`, the `n`-row inputs it takes, `u64` expected return
/// bits, and the expected output bytes.
fn write_cases(prog: &crate::bytecode::RulProgram, path: &Path) -> Result<usize, String> {
    let mut file = Vec::new();
    let mut count = 0usize;
    for n in lengths() {
        for (ex, (sym, n_in, mask)) in EXPORTS.iter().enumerate() {
            let cols = inputs(n, (n * 31 + ex) as u64);
            let ins: Vec<Vec<u8>> = cols.iter().take(*n_in).map(|c| f64_bytes(c)).collect();
            let mut out = vec![0xA5u8; if *mask { n } else { n * 8 }];
            let n_i64 = i64::try_from(n).map_err(|e| e.to_string())?;
            let mut args: Vec<Tier0ExportArg<'_>> =
                ins.iter().map(|b| Tier0ExportArg::BufRo(b)).collect();
            args.push(Tier0ExportArg::BufMut(&mut out));
            args.push(Tier0ExportArg::I64(n_i64));
            let res = execute_tier0_export_call(prog, sym, &mut args)
                .map_err(|e| format!("tier0 {sym} n={n}: {e}"))?;
            if res.status != 0 {
                return Err(format!("tier0 {sym} n={n}: status {}", res.status));
            }
            if *mask && out.iter().any(|&b| b > 1) {
                return Err(format!("tier0 {sym} n={n}: mask byte other than 0/1"));
            }
            file.extend_from_slice(&u32::try_from(ex).map_err(|e| e.to_string())?.to_le_bytes());
            file.extend_from_slice(&(n as u64).to_le_bytes());
            for b in &ins {
                file.extend_from_slice(b);
            }
            file.extend_from_slice(&res.bits.to_le_bytes());
            file.extend_from_slice(&out);
            count += 1;
        }
    }
    fs::write(path, &file).map_err(|e| format!("write cases: {e}"))?;
    Ok(count)
}

const HOST_C: &str = r#"
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { const void *ptr; uint64_t len; } sl_t;
typedef struct { void *ptr; uint64_t len; } slm_t;
typedef struct { int32_t status; uint32_t reserved; uint64_t bits; } res_t;
typedef res_t (*f1_t)(const sl_t *, slm_t *, int64_t);
typedef res_t (*f2_t)(const sl_t *, const sl_t *, slm_t *, int64_t);
typedef res_t (*f3_t)(const sl_t *, const sl_t *, const sl_t *, slm_t *, int64_t);
static const char *SYM[] = { "rul_t_gt_mask", "rul_t_eq_mask", "rul_t_muladd", "rul_t_dot", "rul_t_scale" };
static const int NIN[] = { 2, 2, 3, 2, 1 };
static const int MASK[] = { 1, 1, 0, 0, 0 };
#define GUARD 64
/* Bit-exact, except that any two NaNs are equal: Tier 0 and the native code can produce
   NaNs with different sign bits (the case before the unrolling work too). */
static int is_nan(uint64_t x) { return ((x >> 52) & 0x7ff) == 0x7ff && (x << 12) != 0; }
static int same_f64(uint64_t a, uint64_t b) { return a == b || (is_nan(a) && is_nan(b)); }
int main(int argc, char **argv) {
    if (argc < 3) return 2;
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!h) { printf("dlopen: %s\n", dlerror()); return 3; }
    FILE *f = fopen(argv[2], "rb");
    if (!f) return 4;
    fseek(f, 0, SEEK_END); long sz = ftell(f); fseek(f, 0, SEEK_SET);
    unsigned char *d = malloc(sz); if (fread(d, 1, sz, f) != (size_t)sz) return 5; fclose(f);
    long off = 0, cases = 0, bad = 0;
    while (off < sz) {
        uint32_t ex; uint64_t n, want;
        memcpy(&ex, d + off, 4); off += 4; memcpy(&n, d + off, 8); off += 8;
        sl_t in[3];
        for (int k = 0; k < NIN[ex]; k++) {
            /* Copy each input to its own heap block so an over-read past n is a real over-read. */
            void *p = malloc(n * 8 + 1); memcpy(p, d + off, n * 8); off += n * 8;
            in[k].ptr = p; in[k].len = n * 8;
        }
        memcpy(&want, d + off, 8); off += 8;
        uint64_t ob = MASK[ex] ? n : n * 8;
        unsigned char *out = malloc(ob + GUARD); memset(out, 0xA5, ob + GUARD);
        slm_t o = { out, ob };
        void *fp = dlsym(h, SYM[ex]); if (!fp) { printf("dlsym %s\n", SYM[ex]); return 6; }
        res_t r;
        if (NIN[ex] == 1) r = ((f1_t)fp)(&in[0], &o, (int64_t)n);
        else if (NIN[ex] == 2) r = ((f2_t)fp)(&in[0], &in[1], &o, (int64_t)n);
        else r = ((f3_t)fp)(&in[0], &in[1], &in[2], &o, (int64_t)n);
        int ok = r.status == 0 && same_f64(r.bits, want);
        if (MASK[ex]) {
            if (memcmp(out, d + off, ob) != 0) ok = 0;
        } else {
            for (uint64_t i = 0; i < n; i++) {
                uint64_t a, b; memcpy(&a, out + i * 8, 8); memcpy(&b, d + off + i * 8, 8);
                if (!same_f64(a, b)) ok = 0;
            }
        }
        for (int g = 0; g < GUARD; g++) if (out[ob + g] != 0xA5) ok = 0;
        if (!ok) {
            if (bad < 8) {
                printf("MISMATCH %s n=%llu status=%d bits=%016llx want=%016llx\n", SYM[ex],
                       (unsigned long long)n, r.status, (unsigned long long)r.bits, (unsigned long long)want);
                for (uint64_t i = 0; i < ob + GUARD; i++) {
                    unsigned char e = i < ob ? d[off + i] : 0xA5;
                    if (out[i] != e) { printf("  first byte diff at %llu: %02x want %02x\n", (unsigned long long)i, out[i], e); break; }
                }
            }
            bad++;
        }
        off += ob;
        for (int k = 0; k < NIN[ex]; k++) free((void *)in[k].ptr);
        free(out);
        cases++;
    }
    printf("cases=%ld bad=%ld\n", cases, bad);
    return bad ? 1 : 0;
}
"#;

fn tmp_dir(tag: &str) -> Result<PathBuf, String> {
    let dir = std::env::temp_dir().join(format!("rul_v13_mask_{tag}_{}", std::process::id()));
    fs::create_dir_all(&dir).map_err(|e| format!("mkdir: {e}"))?;
    Ok(dir)
}

fn tool_exists(name: &str) -> bool {
    Command::new(name)
        .arg("--version")
        .output()
        .is_ok_and(|o| o.status.success())
}

/// Builds the `.so` for `target`, compiles the host with `cc`, runs it (through `runner`
/// when given) and checks it reports every case equal to Tier 0.
fn run_native(
    prog: &crate::bytecode::RulProgram,
    dir: &Path,
    cases: &Path,
    n_cases: usize,
    target: AotTarget,
    cc: &str,
    runner: &[&str],
) -> Result<(), String> {
    let so = dir.join(format!("libt_{cc}.so"));
    compile_shared_lib_elf64_for_target(prog, &so, target)
        .map_err(|e| format!("compile .so ({cc}): {e}"))?;
    let host_c = dir.join("host.c");
    fs::write(&host_c, HOST_C).map_err(|e| format!("write host.c: {e}"))?;
    let host = dir.join(format!("host_{cc}"));
    let out = Command::new(cc)
        .args(["-O2", "-Wall"])
        .arg(&host_c)
        .arg("-o")
        .arg(&host)
        .arg("-ldl")
        .output()
        .map_err(|e| format!("{cc}: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "{cc} failed: {}",
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    let mut cmd = if let Some((first, rest)) = runner.split_first() {
        let mut c = Command::new(first);
        c.args(rest).arg(&host);
        c
    } else {
        Command::new(&host)
    };
    let run = cmd
        .arg(&so)
        .arg(cases)
        .output()
        .map_err(|e| format!("run host ({cc}): {e}"))?;
    let stdout = String::from_utf8_lossy(&run.stdout);
    if !run.status.success() {
        return Err(format!(
            "host ({cc}) failed {:?}:\n{stdout}\n{}",
            run.status.code(),
            String::from_utf8_lossy(&run.stderr)
        ));
    }
    let want = format!("cases={n_cases} bad=0");
    if !stdout.contains(&want) {
        return Err(format!("host ({cc}) output: {stdout} (want {want})"));
    }
    Ok(())
}

#[test]
fn mask_and_unrolled_columnar_exports_match_tier0_natively() -> Result<(), String> {
    let prog = assemble_rul(SRC).map_err(|e| format!("assemble: {e}"))?;
    verify_shared_library(&prog).map_err(|e| format!("verify: {e}"))?;
    let dir = tmp_dir("native")?;
    let cases = dir.join("cases.bin");
    let n_cases = write_cases(&prog, &cases)?;
    assert_eq!(n_cases, lengths().len() * EXPORTS.len());

    if cfg!(all(
        unix,
        any(target_arch = "x86_64", target_arch = "aarch64")
    )) {
        run_native(&prog, &dir, &cases, n_cases, AotTarget::host(), "cc", &[])?;
    }
    // AArch64 on an x86_64 machine: cross compile the host and run it under qemu.
    if cfg!(target_arch = "x86_64")
        && tool_exists("aarch64-linux-gnu-gcc")
        && tool_exists("qemu-aarch64")
        && Path::new("/usr/aarch64-linux-gnu").is_dir()
    {
        run_native(
            &prog,
            &dir,
            &cases,
            n_cases,
            AotTarget::AArch64Linux,
            "aarch64-linux-gnu-gcc",
            &["qemu-aarch64", "-L", "/usr/aarch64-linux-gnu"],
        )?;
    } else {
        eprintln!("note: aarch64 cross toolchain or qemu-aarch64 not found; AArch64 run skipped");
    }
    let _ = fs::remove_dir_all(&dir);
    Ok(())
}

#[test]
fn mask_output_needs_a_mutable_buffer() -> Result<(), String> {
    // A mask can only be an output: as a read-only input its bytes would come straight from
    // the caller and nothing would hold them to 0/1.
    let mut src = String::new();
    let _ = writeln!(
        src,
        "cap NONE
c_export 0 func=0 sym=\"rul_bad\" params=buf_ro(3),i64 ret=i64
proof 1 rule=region_decl target=3 lo=0 hi=1024 witness=mask:plain
proof 2 rule=func_sig target=0 lo=1 hi=i64 witness=i64
proof 3 rule=func_region_effect func=0 slot=3 pre=leased post=leased
node $f = Func i64x1 a=0 b=0
node $n = LocalGet i64x1 a=0 b=0
node $r = Return i64x1 a=$n b=0
node $e = End i64x1 a=0 b=0
output $f"
    );
    let prog = assemble_rul(&src).map_err(|e| format!("assemble: {e}"))?;
    let err = match verify_shared_library(&prog) {
        Ok(_) => return Err("read-only mask buffer was accepted".to_owned()),
        Err(e) => e.to_string(),
    };
    assert!(
        err.contains("bool mask allowed for mutable buffers"),
        "{err}"
    );
    Ok(())
}
