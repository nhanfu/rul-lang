//! Fast path for counted `i64x1` map loops in the `AArch64` scalar backend.
//!
//! This is the `AArch64` counterpart of the x86-64 prefix in `src/aot_intloop.rs`, and it uses
//! the same loop detector ([`detect_int_map_loop`]). For a loop of the shape
//!
//! ```text
//! loop {
//!     i = local[i_slot]
//!     if i + C > n { break }          // or: if !(i < n) { break }
//!     ...pure i64 arithmetic on RegionLoad(s, i + k)...   (0 <= k < C)
//!     RegionStore(s', i + k, v)
//!     local[i_slot] = i + C
//! }
//! ```
//!
//! it emits, right before the unchanged generic loop, a prefix that runs as many whole
//! iterations as are provably safe (every access in bounds, `LoopBound` fuel positive at each
//! back edge, and the generic loop would have run the iteration too). The prefix keeps one
//! row pointer per region and every wide constant in registers, has no per-access checks,
//! and runs four rows per trip. It executes the same loads, arithmetic and stores in the same
//! order as the generic loop, then hands `i` and the remaining fuel back to the generic loop,
//! which runs the tail, the exit test and any trap at the exact iteration where the original
//! code would trap. Results, trap codes and partial writes are therefore unchanged.
//!
//! There is no NEON path: `AArch64` has no 64-bit lane multiply, which the common kernels
//! (hashes) need.

use super::{
    a64_load_home_gpr, a64_spill_off, detect_int_map_loop, sc_region_off, AotError, AotRegionDecl,
    Arm64Asm, IntLoopAlu, IntLoopLimit, IntLoopOp, IntLoopOperand, IntMapLoop, NodeFrame, ScHome,
    ScLocalHome, ScUnitScratch, CC_EQ, CC_GT, CC_HI, CC_LE, CC_LT, CC_NE, MAX_REGION_SLOTS, SP, X0,
    X1, X10, X11, X12, X13, X15, X16, X17, X19, X2, X20, X21, X22, X23, X24, X25, X26, X28_META,
    X3, X4, X5, X6, X8, X9, XZR,
};

/// Registers the prefix may allocate. Every one it writes is saved on the stack first and
/// restored after. `x14` (address temporary of the `*_uoff` helpers), `x15`/`x16`/`x17`
/// (staging of `i`, the limit and the fuel), `x18` (platform), `x27` (budget), `x28`
/// (context), `x29`/`x30` and `sp` are never allocated.
const POOL: [u8; 22] = [
    X9, X10, X11, X12, X13, X0, X1, X2, X3, X4, X5, X6, X7, X8, X19, X20, X21, X22, X23, X24, X25,
    X26,
];

/// `x7` (last AAPCS64 argument register; never a value home in this backend).
const X7: u8 = 7;

/// Rows one trip of the main loop covers, for a step of 1.
const UNROLL_ROWS: i64 = 4;

/// Whether `v` fits an `ADD`/`SUB` (immediate) operand.
fn imm12(v: i64) -> Option<u16> {
    u16::try_from(v).ok().filter(|&x| x <= 0xFFF)
}

#[derive(Debug, Clone, Copy)]
enum Ins {
    /// `ldr dst, [ptr, #k*8 + row0*8]`
    Load { dst: u8, ptr: u8, k: i64 },
    /// `str src, [ptr, #k*8 + row0*8]`
    Store { src: u8, ptr: u8, k: i64 },
    /// Three-register ALU op `dst = a op b`.
    Rrr {
        op: IntLoopAlu,
        dst: u8,
        a: u8,
        b: u8,
    },
    /// `add`/`sub` with a 12-bit immediate.
    Rri {
        op: IntLoopAlu,
        dst: u8,
        a: u8,
        imm: u16,
    },
    /// Shift by a constant (`& 63`).
    Shift {
        op: IntLoopAlu,
        dst: u8,
        a: u8,
        cnt: u8,
    },
}

struct Plan {
    ins: Vec<Ins>,
    /// `(slot, row pointer register)`: the pointer tracks `&region[slot][idx]`.
    ptrs: Vec<(usize, u8)>,
    /// `(register, constant)` kept in a register for the whole prefix.
    consts: Vec<(u8, i64)>,
    idx: u8,
    end: u8,
    fin: u8,
    /// Every pool register the prefix writes (saved and restored around it).
    used: Vec<u8>,
}

struct RegFile {
    free: Vec<u8>,
    used: Vec<u8>,
}

impl RegFile {
    fn take(&mut self) -> Option<u8> {
        let r = self.free.pop()?;
        if !self.used.contains(&r) {
            self.used.push(r);
        }
        Some(r)
    }
    fn give(&mut self, r: u8) {
        if r != XZR && !self.free.contains(&r) {
            self.free.push(r);
        }
    }
}

#[expect(
    clippy::too_many_lines,
    reason = "small linear-scan allocator over one loop body"
)]
fn plan(lp: &IntMapLoop, excluded: &[u8]) -> Option<Plan> {
    let mut pool: Vec<u8> = Vec::new();
    for r in POOL {
        if !excluded.contains(&r) && !pool.contains(&r) {
            pool.push(r);
        }
    }
    pool.reverse(); // `pop()` hands out registers in POOL order
    let mut rf = RegFile {
        free: pool,
        used: Vec::new(),
    };
    let idx = rf.take()?;
    let end = rf.take()?;
    let fin = rf.take()?;
    let mut ptrs = Vec::new();
    for &s in &lp.slots {
        ptrs.push((s, rf.take()?));
    }
    let ptr_of = |slot: usize| ptrs.iter().find(|(s, _)| *s == slot).map(|(_, r)| *r);

    // Constants that live in a register: everything but zero (`xzr`), 12-bit `add`/`sub`
    // immediates and shift counts.
    let mut consts: Vec<(u8, i64)> = Vec::new();
    let mut need = |c: i64, rf: &mut RegFile| -> Option<()> {
        if c != 0 && !consts.iter().any(|(_, v)| *v == c) {
            consts.push((rf.take()?, c));
        }
        Some(())
    };
    for o in &lp.ops {
        match *o {
            IntLoopOp::Alu {
                op,
                a: IntLoopOperand::Node(_),
                b: IntLoopOperand::Const(c),
                ..
            } if !op.is_shift() => {
                let as_imm = matches!(op, IntLoopAlu::Add | IntLoopAlu::Sub) && imm12(c).is_some();
                if !as_imm {
                    need(c, &mut rf)?;
                }
            }
            IntLoopOp::Alu {
                op,
                a: IntLoopOperand::Const(c),
                b: IntLoopOperand::Node(_),
                ..
            } if !op.is_shift() => need(c, &mut rf)?,
            IntLoopOp::Store {
                val: IntLoopOperand::Const(c),
                ..
            } => need(c, &mut rf)?,
            _ => {}
        }
    }
    let const_reg = |c: i64| -> Option<u8> {
        if c == 0 {
            return Some(XZR);
        }
        consts.iter().find(|(_, v)| *v == c).map(|(r, _)| *r)
    };

    // Last op index that reads each node.
    let mut last_read: Vec<(usize, usize)> = Vec::new();
    for (oi, o) in lp.ops.iter().enumerate() {
        let mut note = |op: IntLoopOperand| {
            if let IntLoopOperand::Node(n) = op {
                if let Some(e) = last_read.iter_mut().find(|(m, _)| *m == n) {
                    e.1 = oi;
                } else {
                    last_read.push((n, oi));
                }
            }
        };
        match *o {
            IntLoopOp::Alu { a, b, .. } => {
                note(a);
                note(b);
            }
            IntLoopOp::Store { val, .. } => note(val),
            IntLoopOp::Load { .. } => {}
        }
    }
    let dies_at = |n: usize, oi: usize| last_read.iter().any(|&(m, l)| m == n && l == oi);
    let is_read = |n: usize| last_read.iter().any(|&(m, _)| m == n);

    let mut reg_of: Vec<(usize, u8)> = Vec::new();
    let find =
        |reg_of: &[(usize, u8)], n: usize| reg_of.iter().find(|(m, _)| *m == n).map(|(_, r)| *r);
    let mut ins = Vec::new();

    for (oi, o) in lp.ops.iter().enumerate() {
        match *o {
            IntLoopOp::Load { node, slot, k } => {
                if !is_read(node) {
                    continue; // dead load: in bounds by construction, nothing to do
                }
                let dst = rf.take()?;
                ins.push(Ins::Load {
                    dst,
                    ptr: ptr_of(slot)?,
                    k,
                });
                reg_of.push((node, dst));
            }
            IntLoopOp::Store { slot, k, val } => {
                let ptr = ptr_of(slot)?;
                let src = match val {
                    IntLoopOperand::Node(n) => find(&reg_of, n)?,
                    IntLoopOperand::Const(c) => const_reg(c)?,
                };
                ins.push(Ins::Store { src, ptr, k });
                if let IntLoopOperand::Node(n) = val {
                    if dies_at(n, oi) {
                        rf.give(src);
                    }
                }
            }
            IntLoopOp::Alu { node, op, a, b } => {
                // Operand registers, then free the ones that die here: a three-register
                // instruction may write a register it reads.
                let reg = |x: IntLoopOperand, reg_of: &[(usize, u8)]| match x {
                    IntLoopOperand::Node(n) => find(reg_of, n),
                    IntLoopOperand::Const(c) => const_reg(c),
                };
                let free_dying = |rf: &mut RegFile, reg_of: &[(usize, u8)]| {
                    for x in [a, b] {
                        if let IntLoopOperand::Node(n) = x {
                            if dies_at(n, oi) {
                                if let Some(r) = find(reg_of, n) {
                                    rf.give(r);
                                }
                            }
                        }
                    }
                };
                if !is_read(node) {
                    free_dying(&mut rf, &reg_of);
                    continue;
                }
                let one = match (op.is_shift(), a, b) {
                    (true, IntLoopOperand::Node(na), IntLoopOperand::Const(c)) => {
                        let ra = find(&reg_of, na)?;
                        free_dying(&mut rf, &reg_of);
                        let dst = rf.take()?;
                        #[expect(clippy::cast_sign_loss, reason = "masked")]
                        Ins::Shift {
                            op,
                            dst,
                            a: ra,
                            cnt: (c & 63) as u8,
                        }
                    }
                    (true, _, _) => return None, // dynamic shift counts stay on the generic path
                    (false, IntLoopOperand::Node(na), IntLoopOperand::Const(c))
                        if matches!(op, IntLoopAlu::Add | IntLoopAlu::Sub)
                            && imm12(c).is_some() =>
                    {
                        let ra = find(&reg_of, na)?;
                        free_dying(&mut rf, &reg_of);
                        let dst = rf.take()?;
                        Ins::Rri {
                            op,
                            dst,
                            a: ra,
                            imm: imm12(c)?,
                        }
                    }
                    (false, IntLoopOperand::Const(_), IntLoopOperand::Const(_)) => return None,
                    (false, _, _) => {
                        let ra = reg(a, &reg_of)?;
                        let rb = reg(b, &reg_of)?;
                        free_dying(&mut rf, &reg_of);
                        let dst = rf.take()?;
                        Ins::Rrr {
                            op,
                            dst,
                            a: ra,
                            b: rb,
                        }
                    }
                };
                ins.push(one);
                let dst = match one {
                    Ins::Shift { dst, .. }
                    | Ins::Rri { dst, .. }
                    | Ins::Rrr { dst, .. }
                    | Ins::Load { dst, .. } => dst,
                    Ins::Store { .. } => return None,
                };
                reg_of.push((node, dst));
            }
        }
    }
    Some(Plan {
        ins,
        ptrs,
        consts,
        idx,
        end,
        fin,
        used: rf.used,
    })
}

fn emit_ins(asm: &mut Arm64Asm, ins: &[Ins], row0: i64) -> Option<()> {
    let off = |k: i64| -> Option<u32> { u32::try_from(row0.checked_add(k)?.checked_mul(8)?).ok() };
    for i in ins {
        match *i {
            Ins::Load { dst, ptr, k } => asm.ldr_x_uoff(dst, ptr, off(k)?),
            Ins::Store { src, ptr, k } => asm.str_x_uoff(src, ptr, off(k)?),
            Ins::Rrr { op, dst, a, b } => match op {
                IntLoopAlu::Add => asm.add_x(dst, a, b),
                IntLoopAlu::Sub => asm.sub_x(dst, a, b),
                IntLoopAlu::Mul => asm.mul_x(dst, a, b),
                IntLoopAlu::And => asm.and_x(dst, a, b),
                IntLoopAlu::Or => asm.orr_x(dst, a, b),
                IntLoopAlu::Xor => asm.eor_x(dst, a, b),
                IntLoopAlu::Shl | IntLoopAlu::ShrU | IntLoopAlu::ShrS => return None,
            },
            Ins::Rri { op, dst, a, imm } => match op {
                IntLoopAlu::Add => asm.add_imm(dst, a, imm),
                IntLoopAlu::Sub => asm.sub_imm(dst, a, imm),
                _ => return None,
            },
            Ins::Shift { op, dst, a, cnt } => match op {
                IntLoopAlu::Shl => asm.lsl_imm(dst, a, cnt),
                IntLoopAlu::ShrU => asm.lsr_imm(dst, a, cnt),
                IntLoopAlu::ShrS => asm.asr_imm(dst, a, cnt),
                _ => return None,
            },
        }
    }
    Some(())
}

/// Pushes `regs` in pairs (`stp ..., [sp, #-16]!`), padding an odd count with `xzr`.
fn save_regs(asm: &mut Arm64Asm, regs: &[u8]) {
    for pair in regs.chunks(2) {
        let a = pair.first().copied().unwrap_or(XZR);
        let b = pair.get(1).copied().unwrap_or(XZR);
        asm.stp_pre(a, b, SP, -16);
    }
}

/// Pops what [`save_regs`] pushed, in reverse order.
fn restore_regs(asm: &mut Arm64Asm, regs: &[u8]) {
    let pairs: Vec<&[u8]> = regs.chunks(2).collect();
    for pair in pairs.iter().rev() {
        let a = pair.first().copied().unwrap_or(XZR);
        let b = pair.get(1).copied().unwrap_or(XZR);
        asm.ldp_post(a, b, SP, 16);
    }
}

fn load_local(asm: &mut Arm64Asm, dst: u8, lh: ScLocalHome) -> Option<()> {
    match lh {
        ScLocalHome::Gpr(r) => asm.mov_x(dst, r),
        ScLocalHome::Slot(off) => asm.ldr_x_uoff(dst, SP, u32::try_from(off).ok()?),
        ScLocalHome::Xmm(_) | ScLocalHome::Unused => return None,
    }
    Some(())
}

/// Detects a counted `i64x1` map loop at `loop_idx` and, when it fits, emits the fast prefix
/// (see the module docs). Emits nothing and returns `Ok(false)` otherwise.
#[expect(clippy::too_many_lines, reason = "codegen entry point")]
#[expect(
    clippy::too_many_arguments,
    reason = "mirrors the generic loop lowering state"
)]
pub(super) fn try_emit(
    asm: &mut Arm64Asm,
    unit_nodes: &[NodeFrame],
    scratch: &ScUnitScratch,
    regions: &[Option<AotRegionDecl>; MAX_REGION_SLOTS],
    loop_idx: usize,
    end_idx: usize,
    local_home: &[ScLocalHome; 64],
    spill_base_slot: u32,
    fuel_home: Option<ScHome>,
) -> Result<bool, AotError> {
    let Some(lp) = detect_int_map_loop(unit_nodes, scratch, regions, loop_idx, end_idx) else {
        return Ok(false);
    };
    let i_home = local_home
        .get(lp.i_slot)
        .copied()
        .unwrap_or(ScLocalHome::Unused);
    let mut excluded: Vec<u8> = Vec::new();
    match i_home {
        ScLocalHome::Gpr(r) => excluded.push(r),
        ScLocalHome::Slot(off) if off >= 0 => {}
        _ => return Ok(false),
    }
    match fuel_home {
        None | Some(ScHome::Spill(_)) => {}
        Some(ScHome::Gpr(r) | ScHome::AliasGpr(r)) => excluded.push(r),
        Some(_) => return Ok(false),
    }
    let limit_ok = match lp.limit {
        IntLoopLimit::Const(_) => true,
        IntLoopLimit::PreNode(n) => matches!(
            scratch.get_home(n, unit_nodes),
            ScHome::Gpr(_) | ScHome::AliasGpr(_) | ScHome::Spill(_) | ScHome::ConstI64(_)
        ),
        IntLoopLimit::Local(s) => matches!(
            local_home.get(s).copied(),
            Some(ScLocalHome::Gpr(_) | ScLocalHome::Slot(_))
        ),
    };
    if !limit_ok {
        return Ok(false);
    }
    let Some(pl) = plan(&lp, &excluded) else {
        return Ok(false);
    };
    let step = lp.step;
    let Ok(step_u16) = u16::try_from(step) else {
        return Ok(false);
    };
    let log2_step = u8::try_from(step.trailing_zeros()).unwrap_or(0);
    let unroll = (UNROLL_ROWS / step).max(1);
    let log2_unroll = u8::try_from(unroll.trailing_zeros()).unwrap_or(0);
    let Ok(trip_rows) = u16::try_from(unroll * step) else {
        return Ok(false);
    };
    let Some(trip_bytes) = imm12(unroll * step * 8) else {
        return Ok(false);
    };
    let Some(step_bytes) = imm12(step * 8) else {
        return Ok(false);
    };

    // Stage i (x16), the limit (x17) and the fuel (x15) before `sp` moves: spill homes are
    // `sp`-relative.
    let (t_i, t_n, t_f) = (X16, X17, X15);
    load_local(asm, t_i, i_home).ok_or(AotError::UnsupportedGraph("int map loop i home"))?;
    match lp.limit {
        #[expect(clippy::cast_sign_loss, reason = "bit pattern")]
        IntLoopLimit::Const(c) => asm.mov_imm64(t_n, c as u64),
        IntLoopLimit::PreNode(n) => {
            a64_load_home_gpr(asm, t_n, scratch.get_home(n, unit_nodes), spill_base_slot);
        }
        IntLoopLimit::Local(s) => {
            load_local(
                asm,
                t_n,
                local_home.get(s).copied().unwrap_or(ScLocalHome::Unused),
            )
            .ok_or(AotError::UnsupportedGraph("int map loop limit home"))?;
        }
    }
    if let Some(fh) = fuel_home {
        a64_load_home_gpr(asm, t_f, fh, spill_base_slot);
    }

    let mut saved = pl.used.clone();
    saved.sort_unstable();
    save_regs(asm, &saved);

    let mut skip_patches: Vec<usize> = Vec::new();
    // i >= 0
    asm.cmp_imm(t_i, 0);
    skip_patches.push(asm.b_cond_placeholder(CC_LT));
    // L = min(n, len(slot)...)  (signed; lengths are small and non-negative)
    for &s in &lp.slots {
        asm.ldr_x_uoff(pl.end, X28_META, sc_region_off(s, 8) as u32);
        asm.cmp_x(t_n, pl.end);
        asm.csel_x(t_n, pl.end, t_n, CC_GT);
    }
    // if L <= i: skip
    asm.cmp_x(t_n, t_i);
    skip_patches.push(asm.b_cond_placeholder(CC_LE));
    // avail = L - i (in 1..=L); if avail < step: skip; K = avail >> log2(step)
    asm.sub_x(t_n, t_n, t_i);
    asm.cmp_imm(t_n, step_u16);
    skip_patches.push(asm.b_cond_placeholder(CC_LT));
    if log2_step > 0 {
        asm.lsr_imm(t_n, t_n, log2_step);
    }
    if fuel_home.is_some() {
        // K = min(K, fuel) (unsigned); fuel may be 0, and then the generic loop traps on its
        // first back edge.
        asm.cmp_x(t_n, t_f);
        asm.csel_x(t_n, t_f, t_n, CC_HI);
        skip_patches.push(asm.cbz_placeholder(t_n));
        asm.sub_x(t_f, t_f, t_n); // fuel_end
    }
    // fin = i + K*step ; end = i + ((K >> log2U) << log2(U*step)) ; idx = i
    asm.lsl_imm(pl.fin, t_n, log2_step);
    asm.add_x(pl.fin, pl.fin, t_i);
    asm.lsr_imm(pl.end, t_n, log2_unroll);
    asm.lsl_imm(pl.end, pl.end, log2_unroll + log2_step);
    asm.add_x(pl.end, pl.end, t_i);
    asm.mov_x(pl.idx, t_i);

    for &(slot, r) in &pl.ptrs {
        asm.ldr_x_uoff(r, X28_META, sc_region_off(slot, 0) as u32);
        asm.add_x_lsl(r, r, pl.idx, 3);
    }
    for &(r, c) in &pl.consts {
        #[expect(clippy::cast_sign_loss, reason = "bit pattern")]
        asm.mov_imm64(r, c as u64);
    }

    // Main loop: `unroll` copies of the body per trip.
    asm.cmp_x(pl.idx, pl.end);
    let main_skip = asm.b_cond_placeholder(CC_EQ);
    let main_top = asm.pos();
    for u in 0..unroll {
        emit_ins(asm, &pl.ins, u * step)
            .ok_or(AotError::UnsupportedGraph("int map loop encode"))?;
    }
    asm.add_imm(pl.idx, pl.idx, trip_rows);
    for &(_, r) in &pl.ptrs {
        asm.add_imm(r, r, trip_bytes);
    }
    asm.cmp_x(pl.idx, pl.end);
    asm.b_cond_to(CC_NE, main_top)?;
    let after_main = asm.pos();
    asm.patch_b_cond(main_skip, after_main)?;

    // Remainder: fewer than `unroll` iterations.
    asm.cmp_x(pl.idx, pl.fin);
    let rem_skip = asm.b_cond_placeholder(CC_EQ);
    let rem_top = asm.pos();
    emit_ins(asm, &pl.ins, 0).ok_or(AotError::UnsupportedGraph("int map loop encode"))?;
    asm.add_imm(pl.idx, pl.idx, step_u16);
    for &(_, r) in &pl.ptrs {
        asm.add_imm(r, r, step_bytes);
    }
    asm.cmp_x(pl.idx, pl.fin);
    asm.b_cond_to(CC_NE, rem_top)?;
    let after_rem = asm.pos();
    asm.patch_b_cond(rem_skip, after_rem)?;

    // Hand i and the fuel back to the generic loop. Their homes are not in `saved`.
    asm.mov_x(t_i, pl.idx);
    restore_regs(asm, &saved);
    match i_home {
        ScLocalHome::Gpr(r) => asm.mov_x(r, t_i),
        ScLocalHome::Slot(off) => asm.str_x_uoff(t_i, SP, u32::try_from(off).unwrap_or(0)),
        _ => {}
    }
    match fuel_home {
        Some(ScHome::Gpr(r) | ScHome::AliasGpr(r)) => asm.mov_x(r, t_f),
        Some(ScHome::Spill(s)) => asm.str_x_uoff(t_f, SP, a64_spill_off(spill_base_slot, s)),
        _ => {}
    }
    let done = asm.b_placeholder();

    // Skipped: nothing changed, restore and fall into the generic loop.
    let skip_target = asm.pos();
    for p in skip_patches {
        // `B.cond` and `CBZ` share the imm19 field.
        asm.patch_b_cond(p, skip_target)?;
    }
    restore_regs(asm, &saved);
    let after = asm.pos();
    asm.patch_b(done, after)?;
    Ok(true)
}
