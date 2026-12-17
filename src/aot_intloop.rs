//! Fast path for counted `i64x1` map loops in the x86_64 scalar backend. The loop detector
//! ([`detect`]) is shared with the `AArch64` backend (`src/aot_aarch64_intloop.rs`).
//!
//! A loop of the shape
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
//! is lowered by the generic emitter with a bounds check on every `RegionLoad` /
//! `RegionStore`, a reload of every region base, a re-materialized 64-bit constant per
//! use, and a four-instruction `LoopBound` fuel step per iteration.
//!
//! This module emits, right before the unchanged generic loop, a prefix that runs as many
//! whole iterations as are provably safe:
//!
//! * every access `i + k` of every touched region is below that region's length,
//! * the `LoopBound` fuel stays positive at each back edge, and
//! * the generic loop would also have run that iteration.
//!
//! The prefix has no per-access checks, keeps region bases and wide constants in registers,
//! and unrolls the body. It executes the same loads, arithmetic and stores in the same order
//! as the generic loop, then hands the induction variable and the remaining fuel to the
//! generic loop, which runs the rest (the tail, the exit test, and any trap at the exact
//! iteration where the original code would trap). Results, trap codes and partial writes
//! before a trap are therefore identical to the generic lowering.

use super::{
    emit_load_gpr_rbp, emit_load_home_into_gpr, emit_mov_gpr_gpr, emit_mov_gpr_imm64, emit_pop_gpr,
    emit_push_gpr, emit_store_rbp_gpr, patch_rel32, sc_region_off, sc_rex, sc_spill_disp, AotError,
    AotRegionDecl, ElemType, Opcode, ScHome, ScLocalHome, ScUnitScratch, MAX_REGION_SLOTS, REG_R10,
    REG_R11, REG_R12, REG_R13, REG_R15, REG_R8, REG_R9, REG_RAX, REG_RBX, REG_RCX, REG_RDI,
    REG_RDX, REG_RSI, SC_CPU_FEAT_OFF,
};

/// GPRs the prefix may use as scratch. All of them are pushed before use and popped after,
/// except the homes of the induction variable and of the fuel counter, which the prefix
/// writes on purpose. `rsp`, `rbp` (spill base), `r14` (stack budget) and `r15` (context)
/// are never touched.
const POOL: [u8; 12] = [
    REG_RAX, REG_RCX, REG_RDX, REG_RBX, REG_RSI, REG_RDI, REG_R8, REG_R9, REG_R10, REG_R11,
    REG_R12, REG_R13,
];

/// Largest loop body the detector looks at (nodes between `Loop` and `End`).
const MAX_BODY_NODES: usize = 400;

/// How many body copies one fast iteration runs, for a step of 1.
const UNROLL_ROWS: i64 = 4;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum LimitVal {
    Const(i64),
    PreNode(usize),
    Local(usize),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum AluOp {
    Add,
    Sub,
    Mul,
    And,
    Or,
    Xor,
    Shl,
    ShrU,
    ShrS,
}

impl AluOp {
    pub(crate) const fn commutative(self) -> bool {
        matches!(
            self,
            Self::Add | Self::Mul | Self::And | Self::Or | Self::Xor
        )
    }

    pub(crate) const fn is_shift(self) -> bool {
        matches!(self, Self::Shl | Self::ShrU | Self::ShrS)
    }

    /// Same wrapping semantics as the generic emitter (`imul`, `add`, ..., shift count `& 63`).
    #[expect(clippy::cast_sign_loss, reason = "x86 shift count")]
    const fn fold(self, a: i64, b: i64) -> i64 {
        let cnt = (b & 63) as u32;
        match self {
            Self::Add => a.wrapping_add(b),
            Self::Sub => a.wrapping_sub(b),
            Self::Mul => a.wrapping_mul(b),
            Self::And => a & b,
            Self::Or => a | b,
            Self::Xor => a ^ b,
            Self::Shl => a.wrapping_shl(cnt),
            Self::ShrU => ((a as u64) >> cnt) as i64,
            Self::ShrS => a >> cnt,
        }
    }
}

/// A value inside the loop body: an SSA node computed in the body, or a constant.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Operand {
    Node(usize),
    Const(i64),
}

#[derive(Debug, Clone, Copy)]
pub(crate) enum BodyOp {
    Load {
        node: usize,
        slot: usize,
        k: i64,
    },
    Alu {
        node: usize,
        op: AluOp,
        a: Operand,
        b: Operand,
    },
    Store {
        slot: usize,
        k: i64,
        val: Operand,
    },
}

/// Recognized counted `i64x1` map loop.
#[derive(Debug)]
pub(crate) struct IntMapLoop {
    pub(crate) i_slot: usize,
    pub(crate) step: i64,
    pub(crate) limit: LimitVal,
    pub(crate) ops: Vec<BodyOp>,
    pub(crate) slots: Vec<usize>,
    /// The per-row computation when the body is `step` identical copies of it (see [`row_body`]).
    row: Option<Vec<BodyOp>>,
}

#[cfg(test)]
impl IntMapLoop {
    /// Whether the body qualifies for the AVX-512 row path (before the CPU check).
    pub(crate) fn vectorizable(&self) -> bool {
        self.row.as_deref().and_then(vplan).is_some()
    }
}

/// What each body node is, while scanning.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum NodeKind {
    /// `LocalGet(i_slot)`.
    LoopVar,
    /// `i + k` for a constant `k`.
    Index(i64),
    /// A value computed in the body (load or arithmetic).
    Value,
    /// A constant (possibly folded).
    Const(i64),
}

fn alu_of(op: Opcode) -> Option<AluOp> {
    Some(match op {
        Opcode::Add => AluOp::Add,
        Opcode::Sub => AluOp::Sub,
        Opcode::Mul => AluOp::Mul,
        Opcode::BitAnd => AluOp::And,
        Opcode::BitOr => AluOp::Or,
        Opcode::BitXor => AluOp::Xor,
        Opcode::Shl => AluOp::Shl,
        Opcode::ShrU => AluOp::ShrU,
        Opcode::ShrS => AluOp::ShrS,
        _ => return None,
    })
}

#[expect(
    clippy::too_many_lines,
    reason = "structural matcher for one loop idiom"
)]
pub(crate) fn detect(
    unit_nodes: &[crate::bytecode::NodeFrame],
    scratch: &ScUnitScratch,
    regions: &[Option<AotRegionDecl>; MAX_REGION_SLOTS],
    loop_idx: usize,
    end_idx: usize,
) -> Option<IntMapLoop> {
    if end_idx <= loop_idx.saturating_add(6) || end_idx - loop_idx > MAX_BODY_NODES {
        return None;
    }
    // Tail: `LocalSet(i_slot, next)` then `Br(0)` right before `End`.
    let br = unit_nodes.get(end_idx - 1)?;
    if br.opcode != Opcode::Br || br.in_a != 0 {
        return None;
    }
    let lset_idx = end_idx - 2;
    let lset = unit_nodes.get(lset_idx)?;
    if lset.opcode != Opcode::LocalSet {
        return None;
    }
    let i_slot = lset.in_a as usize;
    if i_slot >= 64 {
        return None;
    }
    let next_idx = lset.in_b as usize;
    if next_idx <= loop_idx || next_idx >= lset_idx {
        return None;
    }

    let elem = |n: usize| scratch.node_elem(n);
    let is_const = |n: usize| -> Option<i64> {
        let f = unit_nodes.get(n)?;
        (f.opcode == Opcode::ConstI64 && elem(n) == ElemType::I64).then(|| f.decode_const_i64())
    };
    let is_loop_var = |n: usize| -> bool {
        n > loop_idx
            && n < lset_idx
            && unit_nodes.get(n).is_some_and(|f| {
                f.opcode == Opcode::LocalGet
                    && f.in_a as usize == i_slot
                    && elem(n) == ElemType::I64
            })
    };

    // The increment must be `Add(i, C)` with `C` a power of two in `1..=64`.
    let next = unit_nodes.get(next_idx)?;
    if next.opcode != Opcode::Add || elem(next_idx) != ElemType::I64 {
        return None;
    }
    let step = if is_loop_var(next.in_a as usize) {
        is_const(next.in_b as usize)?
    } else if is_loop_var(next.in_b as usize) {
        is_const(next.in_a as usize)?
    } else {
        return None;
    };
    if !(1..=64).contains(&step) || step.count_ones() != 1 {
        return None;
    }

    // No other `LocalSet` anywhere in the loop, and no nested control flow.
    for k in (loop_idx + 1)..end_idx {
        let f = unit_nodes.get(k)?;
        match f.opcode {
            Opcode::LocalSet if k != lset_idx => return None,
            Opcode::Block | Opcode::Loop | Opcode::If | Opcode::Else | Opcode::End => return None,
            _ => {}
        }
    }

    // Header: skip `LocalGet`/`ConstI64` (and the increment in shape A), then find the exit.
    let mut p = loop_idx + 1;
    let skip = |mut p: usize| -> usize {
        while p < lset_idx {
            match unit_nodes.get(p).map(|f| f.opcode) {
                Some(Opcode::LocalGet | Opcode::ConstI64) => p += 1,
                _ => break,
            }
        }
        p
    };
    p = skip(p);
    let limit_node;
    let brif_idx;
    let first = unit_nodes.get(p)?;
    if p == next_idx {
        // Shape A: `e = i + C; if e > n break` (`CmpGt(e, n)`), or `if n < e break` (`CmpLt(n, e)`).
        p = skip(p + 1);
        let cmp = unit_nodes.get(p)?;
        let cmp_idx = p;
        limit_node = match cmp.opcode {
            Opcode::CmpGt if cmp.in_a as usize == next_idx => cmp.in_b as usize,
            Opcode::CmpLt if cmp.in_b as usize == next_idx => cmp.in_a as usize,
            _ => return None,
        };
        p = skip(p + 1);
        let bi = unit_nodes.get(p)?;
        if bi.opcode != Opcode::BrIf || bi.in_a as usize != cmp_idx || bi.in_b != 1 {
            return None;
        }
        brif_idx = p;
    } else {
        // Shape B: `if !(i < n) break` (`CmpLt` + `MaskNot`).
        let cmp_idx = p;
        match first.opcode {
            Opcode::CmpLt if is_loop_var(first.in_a as usize) => {
                limit_node = first.in_b as usize;
                p = skip(p + 1);
                let not = unit_nodes.get(p)?;
                if not.opcode != Opcode::MaskNot || not.in_a as usize != cmp_idx {
                    return None;
                }
                let not_idx = p;
                p = skip(p + 1);
                let bi = unit_nodes.get(p)?;
                if bi.opcode != Opcode::BrIf || bi.in_a as usize != not_idx || bi.in_b != 1 {
                    return None;
                }
            }
            _ => return None,
        }
        brif_idx = p;
        if next_idx <= brif_idx {
            return None;
        }
    }
    if elem(limit_node) != ElemType::I64 {
        return None;
    }
    let limit = if let Some(c) = is_const(limit_node) {
        LimitVal::Const(c)
    } else if limit_node < loop_idx {
        LimitVal::PreNode(limit_node)
    } else {
        let f = unit_nodes.get(limit_node)?;
        let slot = f.in_a as usize;
        if f.opcode != Opcode::LocalGet || limit_node >= brif_idx || slot >= 64 || slot == i_slot {
            return None;
        }
        LimitVal::Local(slot)
    };

    // Body.
    let mut kinds: Vec<Option<NodeKind>> = vec![None; end_idx - loop_idx];
    let kind_of = |kinds: &[Option<NodeKind>], n: usize| -> Option<NodeKind> {
        if let Some(c) = is_const(n) {
            return Some(NodeKind::Const(c));
        }
        if is_loop_var(n) {
            return Some(NodeKind::LoopVar);
        }
        if n > loop_idx && n < end_idx {
            return kinds.get(n - loop_idx).copied().flatten();
        }
        None
    };
    let operand = |kinds: &[Option<NodeKind>], n: usize| -> Option<Operand> {
        if elem(n) != ElemType::I64 {
            return None;
        }
        match kind_of(kinds, n)? {
            NodeKind::Const(c) => Some(Operand::Const(c)),
            NodeKind::Value => Some(Operand::Node(n)),
            NodeKind::LoopVar | NodeKind::Index(_) => None,
        }
    };
    let index_k = |kinds: &[Option<NodeKind>], n: usize| -> Option<i64> {
        let k = match kind_of(kinds, n)? {
            NodeKind::LoopVar => 0,
            NodeKind::Index(k) => k,
            _ => return None,
        };
        (0..step).contains(&k).then_some(k)
    };
    let i64_region = |slot: usize| -> bool {
        regions
            .get(slot)
            .and_then(|d| *d)
            .is_some_and(|d| d.elem == ElemType::I64)
    };

    let mut ops: Vec<BodyOp> = Vec::new();
    let mut slots: Vec<usize> = Vec::new();
    for cur in (brif_idx + 1)..lset_idx {
        let f = unit_nodes.get(cur)?;
        let kind = match f.opcode {
            Opcode::LocalGet => {
                if is_loop_var(cur) {
                    NodeKind::LoopVar
                } else {
                    return None;
                }
            }
            Opcode::ConstI64 => NodeKind::Const(is_const(cur)?),
            Opcode::RegionLoad => {
                let slot = f.in_a as usize;
                if !i64_region(slot) || elem(cur) != ElemType::I64 {
                    return None;
                }
                let k = index_k(&kinds, f.in_b as usize)?;
                if !slots.contains(&slot) {
                    slots.push(slot);
                }
                ops.push(BodyOp::Load { node: cur, slot, k });
                NodeKind::Value
            }
            Opcode::RegionStore => {
                let slot = f.in_a as usize;
                if !i64_region(slot) {
                    return None;
                }
                let (idx_node, val_node) = f.decode_u16_pair();
                let k = index_k(&kinds, idx_node as usize)?;
                let val = operand(&kinds, val_node as usize)?;
                if !slots.contains(&slot) {
                    slots.push(slot);
                }
                ops.push(BodyOp::Store { slot, k, val });
                // A store defines no value; mark it so any use of it is rejected.
                NodeKind::Index(i64::MIN)
            }
            op => {
                let alu = alu_of(op)?;
                if elem(cur) != ElemType::I64 {
                    return None;
                }
                let a = f.in_a as usize;
                let b = f.in_b as usize;
                // `i + k` / `k + i` index arithmetic.
                if alu == AluOp::Add {
                    let ka = kind_of(&kinds, a);
                    let kb = kind_of(&kinds, b);
                    match (ka, kb) {
                        (Some(NodeKind::LoopVar), Some(NodeKind::Const(k)))
                        | (Some(NodeKind::Const(k)), Some(NodeKind::LoopVar)) => {
                            if let Some(slot) = kinds.get_mut(cur - loop_idx) {
                                *slot = Some(NodeKind::Index(k));
                            }
                            continue;
                        }
                        _ => {}
                    }
                }
                let oa = operand(&kinds, a)?;
                let ob = operand(&kinds, b)?;
                if let (Operand::Const(x), Operand::Const(y)) = (oa, ob) {
                    NodeKind::Const(alu.fold(x, y))
                } else {
                    ops.push(BodyOp::Alu {
                        node: cur,
                        op: alu,
                        a: oa,
                        b: ob,
                    });
                    NodeKind::Value
                }
            }
        };
        if let Some(slot) = kinds.get_mut(cur - loop_idx) {
            *slot = Some(kind);
        }
    }
    if slots.is_empty() || !ops.iter().any(|o| matches!(o, BodyOp::Store { .. })) {
        return None;
    }
    // Body values must die inside the body: the fast prefix does not leave them in their homes.
    for o in &ops {
        let n = match *o {
            BodyOp::Load { node, .. } | BodyOp::Alu { node, .. } => node,
            BodyOp::Store { .. } => continue,
        };
        let lu = scratch
            .nodes
            .get(n)
            .map_or(usize::MAX, |i| i.last_use as usize);
        if lu >= lset_idx {
            return None;
        }
    }
    let row = row_body(&ops, step);
    Some(IntMapLoop {
        i_slot,
        step,
        limit,
        ops,
        slots,
        row,
    })
}

// ---------------------------------------------------------------------------------------------
// AVX-512 path: 8 rows per `zmm` register.
// ---------------------------------------------------------------------------------------------

/// Rows one vector body copy handles.
const VEC_LANES: i64 = 8;

/// First `zmm` register the vector path uses. `zmm16..zmm31` exist only with EVEX encoding, so
/// the AVX2 code around the loop never keeps values there, and they are volatile on both the
/// System V and the Win64 ABI.
const ZMM_FIRST: u8 = 16;
const ZMM_COUNT: u8 = 16;

#[cfg(test)]
thread_local! {
    /// Test hook for the AVX-512 path: `0` = normal, `1` = do not emit it, `2` = emit it but
    /// make the CPU probe report "unavailable" (exercises the fallback on any machine).
    pub(crate) static AVX512_TEST_MODE: std::cell::Cell<u8> = const { std::cell::Cell::new(0) };
}

fn avx512_test_mode() -> u8 {
    #[cfg(test)]
    {
        AVX512_TEST_MODE.with(std::cell::Cell::get)
    }
    #[cfg(not(test))]
    {
        0
    }
}

/// Splits the body by row: copy `k` of a body with step `C` may only touch row `i + k`
/// (every load and store at index `i + k`, every operand from the same copy or a constant).
/// When all `C` copies are the same computation, returns copy 0. Running copy 0 on each row
/// `i, i+1, ..., i+C-1` in turn then does exactly what one iteration does, as long as two
/// different regions never share memory (checked at run time before the vector loop).
fn row_body(ops: &[BodyOp], step: i64) -> Option<Vec<BodyOp>> {
    // A vector iteration covers 8 rows, which must be whole scalar iterations.
    if !matches!(step, 1 | 2 | 4 | 8) {
        return None;
    }
    let mut node_k: Vec<(usize, i64)> = Vec::new();
    let k_of = |node_k: &[(usize, i64)], o: Operand| -> Option<Option<i64>> {
        match o {
            Operand::Const(_) => Some(None),
            Operand::Node(n) => node_k.iter().find(|(m, _)| *m == n).map(|&(_, k)| Some(k)),
        }
    };
    let mut parts: Vec<Vec<BodyOp>> = vec![Vec::new(); usize::try_from(step).ok()?];
    for o in ops {
        let k = match *o {
            BodyOp::Load { node, k, .. } => {
                node_k.push((node, k));
                k
            }
            BodyOp::Alu { node, a, b, .. } => {
                let k = match (k_of(&node_k, a)?, k_of(&node_k, b)?) {
                    (Some(x), Some(y)) if x == y => x,
                    (Some(x), None) | (None, Some(x)) => x,
                    _ => return None,
                };
                node_k.push((node, k));
                k
            }
            BodyOp::Store { k, val, .. } => {
                if let Some(kv) = k_of(&node_k, val)? {
                    if kv != k {
                        return None;
                    }
                }
                k
            }
        };
        parts.get_mut(usize::try_from(k).ok()?)?.push(*o);
    }
    let p0 = parts.first()?;
    if p0.is_empty() {
        return None;
    }
    let pos = |part: &[BodyOp], n: usize| {
        part.iter().position(|o| match *o {
            BodyOp::Load { node, .. } | BodyOp::Alu { node, .. } => node == n,
            BodyOp::Store { .. } => false,
        })
    };
    for p in parts.iter().skip(1) {
        if p.len() != p0.len() {
            return None;
        }
        let same = |a: Operand, b: Operand| match (a, b) {
            (Operand::Const(x), Operand::Const(y)) => x == y,
            (Operand::Node(m), Operand::Node(n)) => pos(p0, m).is_some() && pos(p0, m) == pos(p, n),
            _ => false,
        };
        for (x, y) in p0.iter().zip(p) {
            let ok = match (*x, *y) {
                (BodyOp::Load { slot: s1, .. }, BodyOp::Load { slot: s2, .. }) => s1 == s2,
                (
                    BodyOp::Alu {
                        op: o1,
                        a: a1,
                        b: b1,
                        ..
                    },
                    BodyOp::Alu {
                        op: o2,
                        a: a2,
                        b: b2,
                        ..
                    },
                ) => o1 == o2 && same(a1, a2) && same(b1, b2),
                (
                    BodyOp::Store {
                        slot: s1, val: v1, ..
                    },
                    BodyOp::Store {
                        slot: s2, val: v2, ..
                    },
                ) => s1 == s2 && same(v1, v2),
                _ => false,
            };
            if !ok {
                return None;
            }
        }
    }
    Some(p0.clone())
}

#[derive(Debug, Clone, Copy)]
enum VIns {
    /// `vmovdqu64 zdst, [base + idx*8 + row*8]`
    Load { dst: u8, base: u8 },
    /// `vmovdqu64 [base + idx*8 + row*8], zsrc`
    Store { src: u8, base: u8 },
    /// `vp<op>q zdst, za, zb`
    Op { op: AluOp, dst: u8, a: u8, b: u8 },
    /// `vps{ll,rl,ra}q zdst, zsrc, imm8`
    ShiftI {
        op: AluOp,
        dst: u8,
        src: u8,
        cnt: u8,
    },
}

struct VPlan {
    /// One copy of the row body over value registers `0..vals` (relative numbers).
    ins: Vec<VIns>,
    /// Broadcast constants: `(relative register, value)`, numbered after the values.
    consts: Vec<(u8, i64)>,
    vals: u8,
    /// Copies per vector iteration (1 or 2).
    copies: u8,
}

/// Value register `v` of copy `u`, or constant register `c`, as a physical `zmm` number.
fn vreg(vp: &VPlan, u: u8, r: u8) -> u8 {
    if r >= vp.vals {
        // constant: after all copies of the values
        ZMM_FIRST + vp.vals * vp.copies + (r - vp.vals)
    } else {
        ZMM_FIRST + u * vp.vals + r
    }
}

#[expect(
    clippy::too_many_lines,
    reason = "linear-scan allocator over one row body"
)]
fn vplan(row: &[BodyOp]) -> Option<VPlan> {
    // Constants that need a broadcast register (shift counts are immediates).
    let mut const_vals: Vec<i64> = Vec::new();
    let mut need = |c: i64| {
        if !const_vals.contains(&c) {
            const_vals.push(c);
        }
    };
    for o in row {
        match *o {
            BodyOp::Alu { op, a, b, .. } => {
                if op.is_shift() {
                    match (a, b) {
                        (Operand::Node(_), Operand::Const(_)) => {}
                        _ => return None, // variable or constant-left shift
                    }
                } else {
                    for x in [a, b] {
                        if let Operand::Const(c) = x {
                            need(c);
                        }
                    }
                }
            }
            BodyOp::Store {
                val: Operand::Const(c),
                ..
            } => need(c),
            _ => {}
        }
    }
    let n_consts = u8::try_from(const_vals.len()).ok()?;

    // Last op that reads each node.
    let mut last_read: Vec<(usize, usize)> = Vec::new();
    for (oi, o) in row.iter().enumerate() {
        let mut note = |op: Operand| {
            if let Operand::Node(n) = op {
                if let Some(e) = last_read.iter_mut().find(|(m, _)| *m == n) {
                    e.1 = oi;
                } else {
                    last_read.push((n, oi));
                }
            }
        };
        match *o {
            BodyOp::Alu { a, b, .. } => {
                note(a);
                note(b);
            }
            BodyOp::Store { val, .. } => note(val),
            BodyOp::Load { .. } => {}
        }
    }
    let is_read = |n: usize| last_read.iter().any(|&(m, _)| m == n);
    let dies_at = |n: usize, oi: usize| last_read.iter().any(|&(m, l)| m == n && l == oi);

    // Relative value registers 0.. ; constants get `vals + index` once `vals` is known, so
    // record them symbolically as `CONST_TAG + index` and fix up afterwards.
    const CONST_TAG: u8 = 0x80;
    let const_reg = |c: i64| -> Option<u8> {
        let i = const_vals.iter().position(|&v| v == c)?;
        Some(CONST_TAG + u8::try_from(i).ok()?)
    };
    let mut free: Vec<u8> = Vec::new();
    let mut next: u8 = 0;
    let mut take = |free: &mut Vec<u8>| -> u8 {
        free.pop().unwrap_or_else(|| {
            let r = next;
            next += 1;
            r
        })
    };
    let mut reg_of: Vec<(usize, u8)> = Vec::new();
    let find =
        |reg_of: &[(usize, u8)], n: usize| reg_of.iter().find(|(m, _)| *m == n).map(|(_, r)| *r);
    let mut ins: Vec<VIns> = Vec::new();
    for (oi, o) in row.iter().enumerate() {
        match *o {
            BodyOp::Load { node, slot, .. } => {
                if !is_read(node) {
                    continue;
                }
                let dst = take(&mut free);
                ins.push(VIns::Load {
                    dst,
                    base: u8::try_from(slot).ok()?,
                });
                reg_of.push((node, dst));
            }
            BodyOp::Store { slot, val, .. } => {
                let src = match val {
                    Operand::Node(n) => {
                        let r = find(&reg_of, n)?;
                        if dies_at(n, oi) {
                            free.push(r);
                        }
                        r
                    }
                    Operand::Const(c) => const_reg(c)?,
                };
                ins.push(VIns::Store {
                    src,
                    base: u8::try_from(slot).ok()?,
                });
            }
            BodyOp::Alu { node, op, a, b } => {
                let opnd = |x: Operand, reg_of: &[(usize, u8)]| -> Option<u8> {
                    match x {
                        Operand::Node(n) => find(reg_of, n),
                        Operand::Const(c) => const_reg(c),
                    }
                };
                // Read operands, then free the ones that die here, then pick the result register
                // (EVEX is three-operand, so the result may reuse a dying operand's register).
                let ra = opnd(a, &reg_of)?;
                let shift_cnt = if op.is_shift() {
                    match b {
                        #[expect(clippy::cast_sign_loss, reason = "masked")]
                        Operand::Const(c) => Some((c & 63) as u8),
                        Operand::Node(_) => return None,
                    }
                } else {
                    None
                };
                let rb = if shift_cnt.is_some() {
                    0
                } else {
                    opnd(b, &reg_of)?
                };
                for x in [a, b] {
                    if let Operand::Node(n) = x {
                        if dies_at(n, oi) {
                            if let Some(r) = find(&reg_of, n) {
                                if !free.contains(&r) {
                                    free.push(r);
                                }
                            }
                        }
                    }
                }
                if !is_read(node) {
                    continue;
                }
                let dst = take(&mut free);
                if let Some(cnt) = shift_cnt {
                    ins.push(VIns::ShiftI {
                        op,
                        dst,
                        src: ra,
                        cnt,
                    });
                } else {
                    ins.push(VIns::Op {
                        op,
                        dst,
                        a: ra,
                        b: rb,
                    });
                }
                reg_of.push((node, dst));
            }
        }
    }
    let vals = next;
    let total1 = u16::from(vals) + u16::from(n_consts);
    if total1 > u16::from(ZMM_COUNT) || vals == 0 {
        return None;
    }
    let copies: u8 = if 2 * u16::from(vals) + u16::from(n_consts) <= u16::from(ZMM_COUNT) {
        2
    } else {
        1
    };
    // Fix up constant tags to relative numbers `vals + i`.
    let fix = |r: u8| {
        if r >= CONST_TAG {
            vals + (r - CONST_TAG)
        } else {
            r
        }
    };
    for i in &mut ins {
        match i {
            VIns::Load { dst, .. } => *dst = fix(*dst),
            VIns::Store { src, .. } => *src = fix(*src),
            VIns::Op { dst, a, b, .. } => {
                *dst = fix(*dst);
                *a = fix(*a);
                *b = fix(*b);
            }
            VIns::ShiftI { dst, src, .. } => {
                *dst = fix(*dst);
                *src = fix(*src);
            }
        }
    }
    let consts = const_vals
        .iter()
        .enumerate()
        .map(|(i, &c)| (vals + u8::try_from(i).unwrap_or(0), c))
        .collect();
    Some(VPlan {
        ins,
        consts,
        vals,
        copies,
    })
}

/// EVEX.512.W1 prefix. `reg` and `vvvv` are 5-bit register numbers (`vvvv = 0` when unused);
/// `x` and `b` are the 4th bits (or 4th/5th for a vector `rm`) per the operand kind.
fn evex(out: &mut Vec<u8>, map: u8, pp: u8, reg: u8, vvvv: u8, x: bool, b: bool) {
    let r = (reg >> 3) & 1;
    let r2 = (reg >> 4) & 1;
    let p0 = ((r ^ 1) << 7)
        | ((u8::from(x) ^ 1) << 6)
        | ((u8::from(b) ^ 1) << 5)
        | ((r2 ^ 1) << 4)
        | (map & 3);
    let p1 = 0x80 | (((!vvvv) & 0xF) << 3) | 0x04 | (pp & 3);
    let v2 = (vvvv >> 4) & 1;
    let p2 = (0b10 << 5) | ((v2 ^ 1) << 3); // L'L = 512, no mask, no broadcast
    out.extend_from_slice(&[0x62, p0, p1, p2]);
}

/// `vmovdqu64` (EVEX.512.F3.0F.W1 `opc`) between `zmm(zreg)` and `[base + idx*8 + disp32]`.
fn vmovdqu64_mem(out: &mut Vec<u8>, opc: u8, zreg: u8, base: u8, idx: u8, disp: i32) {
    evex(out, 1, 2, zreg, 0, idx >= 8, base >= 8);
    out.push(opc);
    out.push(0x84 | ((zreg & 7) << 3));
    out.push(0xC0 | ((idx & 7) << 3) | (base & 7));
    out.extend_from_slice(&disp.to_le_bytes());
}

/// `op zmm(reg), zmm(vvvv), zmm(rm)`
fn evex_rrr(out: &mut Vec<u8>, map: u8, opc: u8, reg: u8, vvvv: u8, rm: u8) {
    evex(
        out,
        map,
        1,
        reg,
        vvvv,
        (rm >> 4) & 1 == 1,
        (rm >> 3) & 1 == 1,
    );
    out.push(opc);
    out.push(0xC0 | ((reg & 7) << 3) | (rm & 7));
}

/// `vpbroadcastq zmm, r64`
fn vpbroadcastq_gpr(out: &mut Vec<u8>, z: u8, gpr: u8) {
    evex(out, 2, 1, z, 0, false, gpr >= 8);
    out.push(0x7C);
    out.push(0xC0 | ((z & 7) << 3) | (gpr & 7));
}

fn emit_vins(
    out: &mut Vec<u8>,
    vp: &VPlan,
    u: u8,
    bases: &[(usize, u8)],
    idx: u8,
    row0: i64,
) -> Option<()> {
    let disp = i32::try_from(row0.checked_mul(8)?).ok()?;
    let base_of = |slot: u8| {
        bases
            .iter()
            .find(|(s, _)| *s == usize::from(slot))
            .map(|(_, r)| *r)
    };
    for i in &vp.ins {
        match *i {
            VIns::Load { dst, base } => {
                // vmovdqu64 zmm, m512: EVEX.512.F3.0F.W1 6F
                vmovdqu64_mem(out, 0x6F, vreg(vp, u, dst), base_of(base)?, idx, disp);
            }
            VIns::Store { src, base } => {
                // vmovdqu64 m512, zmm: EVEX.512.F3.0F.W1 7F
                vmovdqu64_mem(out, 0x7F, vreg(vp, u, src), base_of(base)?, idx, disp);
            }
            VIns::Op { op, dst, a, b } => {
                let (map, opc) = match op {
                    AluOp::Add => (1, 0xD4),
                    AluOp::Sub => (1, 0xFB),
                    AluOp::And => (1, 0xDB),
                    AluOp::Or => (1, 0xEB),
                    AluOp::Xor => (1, 0xEF),
                    AluOp::Mul => (2, 0x40), // vpmullq (AVX-512DQ)
                    AluOp::Shl | AluOp::ShrU | AluOp::ShrS => return None,
                };
                evex_rrr(
                    out,
                    map,
                    opc,
                    vreg(vp, u, dst),
                    vreg(vp, u, a),
                    vreg(vp, u, b),
                );
            }
            VIns::ShiftI { op, dst, src, cnt } => {
                let (opc, ext) = match op {
                    AluOp::Shl => (0x73, 6),
                    AluOp::ShrU => (0x73, 2),
                    AluOp::ShrS => (0x72, 4),
                    _ => return None,
                };
                // EVEX.NDD: vvvv = destination, rm = source, reg = opcode extension.
                evex_rrr(out, 1, opc, ext, vreg(vp, u, dst), vreg(vp, u, src));
                out.push(cnt);
            }
        }
    }
    Some(())
}

/// `cmp qword [r15 + disp32], imm8`
fn cmp_r15_imm8(out: &mut Vec<u8>, disp: i32, imm: i8) {
    out.extend_from_slice(&[0x49, 0x83, 0xBF]);
    out.extend_from_slice(&disp.to_le_bytes());
    out.push(imm.to_le_bytes()[0]);
}

/// `mov qword [r15 + disp32], imm32`
fn mov_r15_imm32(out: &mut Vec<u8>, disp: i32, imm: i32) {
    out.extend_from_slice(&[0x49, 0xC7, 0x87]);
    out.extend_from_slice(&disp.to_le_bytes());
    out.extend_from_slice(&imm.to_le_bytes());
}

/// Probes AVX-512 F + DQ once per context (`[r15 + SC_CPU_FEAT_OFF]`: 1 = no, 2 = yes).
/// Must run where RAX is free; saves RBX, RCX and RDX itself.
fn emit_cpu_probe(out: &mut Vec<u8>) -> Result<(), AotError> {
    if avx512_test_mode() == 2 {
        mov_r15_imm32(out, SC_CPU_FEAT_OFF, 1);
    }
    cmp_r15_imm8(out, SC_CPU_FEAT_OFF, 0);
    let have = jcc(out, JNE);
    out.extend_from_slice(&[0x53, 0x51, 0x52]); // push rbx; push rcx; push rdx
    mov_r15_imm32(out, SC_CPU_FEAT_OFF, 1);
    out.extend_from_slice(&[0xB8, 1, 0, 0, 0, 0x31, 0xC9, 0x0F, 0xA2]); // eax=1; ecx=0; cpuid
    out.extend_from_slice(&[0x0F, 0xBA, 0xE1, 27]); // bt ecx, 27 (OSXSAVE)
    let no1 = jcc(out, 0x83); // jnc
    out.extend_from_slice(&[0x31, 0xC9, 0x0F, 0x01, 0xD0]); // ecx=0; xgetbv
    out.extend_from_slice(&[0x25, 0xE6, 0, 0, 0, 0x3D, 0xE6, 0, 0, 0]); // and/cmp eax, 0xE6
    let no2 = jcc(out, JNE); // SSE, AVX, opmask, ZMM_Hi256, Hi16_ZMM state enabled
    out.extend_from_slice(&[0xB8, 7, 0, 0, 0, 0x31, 0xC9, 0x0F, 0xA2]); // eax=7; ecx=0; cpuid
    out.extend_from_slice(&[0x81, 0xE3, 0, 0, 3, 0, 0x81, 0xFB, 0, 0, 3, 0]); // ebx & F|DQ
    let no3 = jcc(out, JNE);
    mov_r15_imm32(out, SC_CPU_FEAT_OFF, 2);
    let done = out.len();
    for p in [no1, no2, no3] {
        patch_rel32(out, p, done)?;
    }
    out.extend_from_slice(&[0x5A, 0x59, 0x5B]); // pop rdx; pop rcx; pop rbx
    let have_pos = out.len();
    patch_rel32(out, have, have_pos)?;
    Ok(())
}

// ---------------------------------------------------------------------------------------------
// Register plan for one iteration of the body.
// ---------------------------------------------------------------------------------------------

#[derive(Debug, Clone, Copy)]
enum Ins {
    /// `mov dst, [base + idx*8 + k*8 + disp]`
    Load {
        dst: u8,
        base: u8,
        k: i64,
    },
    /// `mov [base + idx*8 + k*8 + disp], src`
    Store {
        src: u8,
        base: u8,
        k: i64,
    },
    /// `mov qword [base + idx*8 + k*8 + disp], imm32`
    StoreImm {
        imm: i32,
        base: u8,
        k: i64,
    },
    MovRR {
        dst: u8,
        src: u8,
    },
    MovRI {
        dst: u8,
        imm: i64,
    },
    AluRR {
        op: AluOp,
        dst: u8,
        src: u8,
    },
    AluRI {
        op: AluOp,
        dst: u8,
        imm: i32,
    },
    /// `imul dst, src, imm32`
    MulRRI {
        dst: u8,
        src: u8,
        imm: i32,
    },
    Shift {
        op: AluOp,
        dst: u8,
        cnt: u8,
    },
}

struct Plan {
    ins: Vec<Ins>,
    /// `(slot, base register)`.
    bases: Vec<(usize, u8)>,
    /// `(register, constant)` kept in a register for the whole prefix.
    consts: Vec<(u8, i64)>,
    idx: u8,
    end: u8,
    fin: u8,
    /// Every pool register the prefix writes (pushed and popped around it).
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
        if !self.free.contains(&r) {
            self.free.push(r);
        }
    }
}

fn fits_i32(v: i64) -> Option<i32> {
    i32::try_from(v).ok()
}

#[expect(
    clippy::too_many_lines,
    reason = "small linear-scan allocator over one loop body"
)]
fn plan(lp: &IntMapLoop, excluded: &[u8]) -> Option<Plan> {
    // Reverse so `pop()` hands out registers in POOL order (caller-saved first).
    let mut rf = RegFile {
        free: POOL
            .iter()
            .rev()
            .copied()
            .filter(|r| !excluded.contains(r))
            .collect(),
        used: Vec::new(),
    };
    let idx = rf.take()?;
    let end = rf.take()?;
    let fin = rf.take()?;
    let mut bases = Vec::new();
    for &s in &lp.slots {
        bases.push((s, rf.take()?));
    }
    let base_of = |slot: usize| bases.iter().find(|(s, _)| *s == slot).map(|(_, r)| *r);

    // Constants that have to live in a register: wide `imul`/ALU operands and wide stored values.
    let mut consts: Vec<(u8, i64)> = Vec::new();
    let need_const = |c: i64, rf: &mut RegFile, consts: &mut Vec<(u8, i64)>| -> Option<()> {
        if !consts.iter().any(|(_, v)| *v == c) {
            consts.push((rf.take()?, c));
        }
        Some(())
    };
    for o in &lp.ops {
        match *o {
            BodyOp::Alu { op, a, b, .. } if !op.is_shift() => {
                if let (Operand::Node(_), Operand::Const(c)) = (a, b) {
                    if fits_i32(c).is_none() {
                        need_const(c, &mut rf, &mut consts)?;
                    }
                }
                if let (Operand::Const(c), Operand::Node(_)) = (a, b) {
                    if op.commutative() && fits_i32(c).is_none() {
                        need_const(c, &mut rf, &mut consts)?;
                    }
                }
            }
            BodyOp::Store {
                val: Operand::Const(c),
                ..
            } if fits_i32(c).is_none() => {
                need_const(c, &mut rf, &mut consts)?;
            }
            _ => {}
        }
    }
    let const_reg = |c: i64| consts.iter().find(|(_, v)| *v == c).map(|(r, _)| *r);

    // Last op index that reads each node.
    let mut last_read: Vec<(usize, usize)> = Vec::new();
    for (oi, o) in lp.ops.iter().enumerate() {
        let mut note = |op: Operand| {
            if let Operand::Node(n) = op {
                if let Some(e) = last_read.iter_mut().find(|(m, _)| *m == n) {
                    e.1 = oi;
                } else {
                    last_read.push((n, oi));
                }
            }
        };
        match *o {
            BodyOp::Alu { a, b, .. } => {
                note(a);
                note(b);
            }
            BodyOp::Store { val, .. } => note(val),
            BodyOp::Load { .. } => {}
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
            BodyOp::Load { node, slot, k } => {
                if !is_read(node) {
                    continue; // dead load: in bounds by construction, nothing to do
                }
                let dst = rf.take()?;
                ins.push(Ins::Load {
                    dst,
                    base: base_of(slot)?,
                    k,
                });
                reg_of.push((node, dst));
            }
            BodyOp::Store { slot, k, val } => {
                let base = base_of(slot)?;
                match val {
                    Operand::Node(n) => {
                        let src = find(&reg_of, n)?;
                        ins.push(Ins::Store { src, base, k });
                        if dies_at(n, oi) {
                            rf.give(src);
                        }
                    }
                    Operand::Const(c) => {
                        if let Some(imm) = fits_i32(c) {
                            ins.push(Ins::StoreImm { imm, base, k });
                        } else {
                            ins.push(Ins::Store {
                                src: const_reg(c)?,
                                base,
                                k,
                            });
                        }
                    }
                }
            }
            BodyOp::Alu { node, op, a, b } => {
                if !is_read(node) {
                    // Dead pure arithmetic: still free operands that die here.
                    for x in [a, b] {
                        if let Operand::Node(n) = x {
                            if dies_at(n, oi) {
                                if let Some(r) = find(&reg_of, n) {
                                    rf.give(r);
                                }
                            }
                        }
                    }
                    continue;
                }
                let (mut a, mut b) = (a, b);
                if op.commutative() && matches!(a, Operand::Const(_)) {
                    std::mem::swap(&mut a, &mut b);
                }
                let dst = match (a, b) {
                    (Operand::Node(na), Operand::Const(c)) => {
                        let ra = find(&reg_of, na)?;
                        let a_dies = dies_at(na, oi);
                        if op.is_shift() {
                            let dst = if a_dies { ra } else { rf.take()? };
                            if dst != ra {
                                ins.push(Ins::MovRR { dst, src: ra });
                            }
                            #[expect(clippy::cast_sign_loss, reason = "masked")]
                            ins.push(Ins::Shift {
                                op,
                                dst,
                                cnt: (c & 63) as u8,
                            });
                            dst
                        } else if let Some(imm) = fits_i32(c) {
                            let dst = if a_dies { ra } else { rf.take()? };
                            if op == AluOp::Mul {
                                ins.push(Ins::MulRRI { dst, src: ra, imm });
                            } else {
                                if dst != ra {
                                    ins.push(Ins::MovRR { dst, src: ra });
                                }
                                ins.push(Ins::AluRI { op, dst, imm });
                            }
                            dst
                        } else {
                            let rc = const_reg(c)?;
                            let dst = if a_dies { ra } else { rf.take()? };
                            if dst != ra {
                                ins.push(Ins::MovRR { dst, src: ra });
                            }
                            ins.push(Ins::AluRR { op, dst, src: rc });
                            dst
                        }
                    }
                    (Operand::Node(na), Operand::Node(nb)) => {
                        if op.is_shift() {
                            return None; // dynamic shift counts are left to the generic path
                        }
                        let ra = find(&reg_of, na)?;
                        let rb = find(&reg_of, nb)?;
                        let a_dies = dies_at(na, oi);
                        let b_dies = dies_at(nb, oi) && nb != na;
                        if a_dies {
                            ins.push(Ins::AluRR {
                                op,
                                dst: ra,
                                src: rb,
                            });
                            if b_dies {
                                rf.give(rb);
                            }
                            ra
                        } else if b_dies && op.commutative() {
                            ins.push(Ins::AluRR {
                                op,
                                dst: rb,
                                src: ra,
                            });
                            rb
                        } else {
                            let dst = rf.take()?;
                            ins.push(Ins::MovRR { dst, src: ra });
                            ins.push(Ins::AluRR { op, dst, src: rb });
                            if b_dies {
                                rf.give(rb);
                            }
                            dst
                        }
                    }
                    (Operand::Const(c), Operand::Node(nb)) => {
                        // Non-commutative with a constant on the left: `c - x`, `c << x`, ...
                        if op.is_shift() {
                            return None;
                        }
                        let rb = find(&reg_of, nb)?;
                        let dst = rf.take()?;
                        ins.push(Ins::MovRI { dst, imm: c });
                        ins.push(Ins::AluRR { op, dst, src: rb });
                        if dies_at(nb, oi) {
                            rf.give(rb);
                        }
                        dst
                    }
                    (Operand::Const(_), Operand::Const(_)) => return None, // folded by detect
                };
                reg_of.push((node, dst));
            }
        }
    }
    Some(Plan {
        ins,
        bases,
        consts,
        idx,
        end,
        fin,
        used: rf.used,
    })
}

// ---------------------------------------------------------------------------------------------
// Encoding.
// ---------------------------------------------------------------------------------------------

/// `[base + idx*8 + disp]` with `reg` in ModRM.reg.
fn mem_sib(out: &mut Vec<u8>, reg: u8, base: u8, idx: u8, disp: i32) {
    let sib = 0xC0 | ((idx & 7) << 3) | (base & 7);
    if let Ok(d8) = i8::try_from(disp) {
        out.push(0x44 | ((reg & 7) << 3));
        out.push(sib);
        out.push(d8.to_le_bytes()[0]);
    } else {
        out.push(0x84 | ((reg & 7) << 3));
        out.push(sib);
        out.extend_from_slice(&disp.to_le_bytes());
    }
}

/// `[r15 + disp32]` with `reg` in ModRM.reg (REX.B must be set by the caller).
fn mem_r15(out: &mut Vec<u8>, reg: u8, disp: i32) {
    out.push(0x87 | ((reg & 7) << 3));
    out.extend_from_slice(&disp.to_le_bytes());
}

fn rr(out: &mut Vec<u8>, opc: &[u8], reg: u8, rm: u8) {
    out.push(sc_rex(true, reg, 0, rm));
    out.extend_from_slice(opc);
    out.push(0xC0 | ((reg & 7) << 3) | (rm & 7));
}

fn ri32(out: &mut Vec<u8>, ext: u8, dst: u8, imm: i32) {
    out.push(sc_rex(true, 0, 0, dst));
    if let Ok(i8v) = i8::try_from(imm) {
        out.push(0x83);
        out.push(0xC0 | (ext << 3) | (dst & 7));
        out.push(i8v.to_le_bytes()[0]);
    } else {
        out.push(0x81);
        out.push(0xC0 | (ext << 3) | (dst & 7));
        out.extend_from_slice(&imm.to_le_bytes());
    }
}

fn shift_ri(out: &mut Vec<u8>, ext: u8, dst: u8, cnt: u8) {
    out.push(sc_rex(true, 0, 0, dst));
    out.push(0xC1);
    out.push(0xC0 | (ext << 3) | (dst & 7));
    out.push(cnt);
}

/// `jcc rel32` placeholder; returns the patch position.
fn jcc(out: &mut Vec<u8>, cc: u8) -> usize {
    out.extend_from_slice(&[0x0F, cc, 0, 0, 0, 0]);
    out.len() - 4
}

const JE: u8 = 0x84;
const JNE: u8 = 0x85;
const JS: u8 = 0x88;
const JL: u8 = 0x8C;
const JLE: u8 = 0x8E;

fn emit_ins(out: &mut Vec<u8>, ins: &[Ins], idx: u8, row0: i64) -> Option<()> {
    let disp = |k: i64| -> Option<i32> { i32::try_from(row0.checked_add(k)?.checked_mul(8)?).ok() };
    for i in ins {
        match *i {
            Ins::Load { dst, base, k } => {
                out.push(sc_rex(true, dst, idx, base));
                out.push(0x8B);
                mem_sib(out, dst, base, idx, disp(k)?);
            }
            Ins::Store { src, base, k } => {
                out.push(sc_rex(true, src, idx, base));
                out.push(0x89);
                mem_sib(out, src, base, idx, disp(k)?);
            }
            Ins::StoreImm { imm, base, k } => {
                out.push(sc_rex(true, 0, idx, base));
                out.push(0xC7);
                mem_sib(out, 0, base, idx, disp(k)?);
                out.extend_from_slice(&imm.to_le_bytes());
            }
            Ins::MovRR { dst, src } => emit_mov_gpr_gpr(out, dst, src),
            #[expect(clippy::cast_sign_loss, reason = "bit pattern")]
            Ins::MovRI { dst, imm } => emit_mov_gpr_imm64(out, dst, imm as u64),
            Ins::AluRR { op, dst, src } => match op {
                AluOp::Add => rr(out, &[0x01], src, dst),
                AluOp::Sub => rr(out, &[0x29], src, dst),
                AluOp::And => rr(out, &[0x21], src, dst),
                AluOp::Or => rr(out, &[0x09], src, dst),
                AluOp::Xor => rr(out, &[0x31], src, dst),
                AluOp::Mul => rr(out, &[0x0F, 0xAF], dst, src),
                AluOp::Shl | AluOp::ShrU | AluOp::ShrS => return None,
            },
            Ins::AluRI { op, dst, imm } => {
                let ext = match op {
                    AluOp::Add => 0,
                    AluOp::Or => 1,
                    AluOp::And => 4,
                    AluOp::Sub => 5,
                    AluOp::Xor => 6,
                    _ => return None,
                };
                ri32(out, ext, dst, imm);
            }
            Ins::MulRRI { dst, src, imm } => {
                out.push(sc_rex(true, dst, 0, src));
                if let Ok(i8v) = i8::try_from(imm) {
                    out.push(0x6B);
                    out.push(0xC0 | ((dst & 7) << 3) | (src & 7));
                    out.push(i8v.to_le_bytes()[0]);
                } else {
                    out.push(0x69);
                    out.push(0xC0 | ((dst & 7) << 3) | (src & 7));
                    out.extend_from_slice(&imm.to_le_bytes());
                }
            }
            Ins::Shift { op, dst, cnt } => {
                let ext = match op {
                    AluOp::Shl => 4,
                    AluOp::ShrU => 5,
                    AluOp::ShrS => 7,
                    _ => return None,
                };
                shift_ri(out, ext, dst, cnt);
            }
        }
    }
    Some(())
}

fn load_local(out: &mut Vec<u8>, dst: u8, lh: ScLocalHome) -> Option<()> {
    match lh {
        ScLocalHome::Gpr(r) => emit_mov_gpr_gpr(out, dst, r),
        ScLocalHome::Slot(d) => emit_load_gpr_rbp(out, dst, d),
        ScLocalHome::Xmm(_) | ScLocalHome::Unused => return None,
    }
    Some(())
}

/// Emits the fast prefix for `lp` (see the module docs). Emits nothing and returns `Ok(false)`
/// when the homes or the register budget do not fit.
#[expect(clippy::too_many_lines, reason = "codegen entry point")]
pub(super) fn emit(
    out: &mut Vec<u8>,
    lp: &IntMapLoop,
    unit_nodes: &[crate::bytecode::NodeFrame],
    scratch: &ScUnitScratch,
    local_home: &[ScLocalHome; 64],
    spill_base_slot: u32,
    fuel_home: Option<ScHome>,
) -> Result<bool, AotError> {
    let i_home = local_home
        .get(lp.i_slot)
        .copied()
        .unwrap_or(ScLocalHome::Unused);
    let mut excluded: Vec<u8> = Vec::new();
    match i_home {
        ScLocalHome::Gpr(r) if r != REG_RAX && r != REG_R11 => excluded.push(r),
        ScLocalHome::Slot(_) => {}
        _ => return Ok(false),
    }
    match fuel_home {
        None => {}
        Some(ScHome::Gpr(r) | ScHome::AliasGpr(r)) if r != REG_RAX && r != REG_R11 => {
            excluded.push(r);
        }
        Some(ScHome::Spill(_)) => {}
        Some(_) => return Ok(false),
    }
    let limit_ok = match lp.limit {
        LimitVal::Const(_) => true,
        LimitVal::PreNode(n) => {
            matches!(
                scratch.get_home(n, unit_nodes),
                ScHome::Gpr(_) | ScHome::AliasGpr(_) | ScHome::Spill(_) | ScHome::ConstI64(_)
            ) && !matches!(
                scratch.get_home(n, unit_nodes),
                ScHome::Gpr(REG_RAX) | ScHome::AliasGpr(REG_RAX)
            )
        }
        LimitVal::Local(s) => matches!(
            local_home.get(s).copied(),
            Some(ScLocalHome::Gpr(_) | ScLocalHome::Slot(_))
        ),
    };
    if !limit_ok {
        return Ok(false);
    }
    let Some(pl) = plan(lp, &excluded) else {
        return Ok(false);
    };
    let vp = if avx512_test_mode() == 1 {
        None
    } else {
        lp.row.as_deref().and_then(vplan)
    };

    let step = lp.step;
    let log2_step = u8::try_from(step.trailing_zeros()).unwrap_or(0);
    let unroll = (UNROLL_ROWS / step).max(1);
    let log2_unroll = u8::try_from(unroll.trailing_zeros()).unwrap_or(0);

    // Every pool register written below: the plan's, plus the three preheader temporaries.
    let pool: Vec<u8> = POOL
        .iter()
        .copied()
        .filter(|r| !excluded.contains(r))
        .collect();
    let (t0, t1, t2) = match (pool.first(), pool.get(1), pool.get(2)) {
        (Some(&a), Some(&b), Some(&c)) if a != REG_RAX && b != REG_RAX && c != REG_RAX => (a, b, c),
        (Some(_), Some(&b), Some(&c)) => {
            // POOL starts with RAX, which is the staging register; take the next three.
            match pool.get(3) {
                Some(&d) => (b, c, d),
                None => return Ok(false),
            }
        }
        _ => return Ok(false),
    };
    let mut saved: Vec<u8> = pl.used.clone();
    for r in [REG_RAX, t0, t1, t2] {
        if !saved.contains(&r) {
            saved.push(r);
        }
    }
    saved.sort_unstable();

    for &r in &saved {
        emit_push_gpr(out, r);
    }
    if vp.is_some() {
        emit_cpu_probe(out)?; // RAX is saved above and not staged yet
    }

    // Stage i, n and fuel through RAX (RAX and R11 never hold a home across nodes).
    load_local(out, REG_RAX, i_home).ok_or(AotError::UnsupportedGraph("int map loop i home"))?;
    emit_push_gpr(out, REG_RAX);
    match lp.limit {
        #[expect(clippy::cast_sign_loss, reason = "bit pattern")]
        LimitVal::Const(c) => emit_mov_gpr_imm64(out, REG_RAX, c as u64),
        LimitVal::PreNode(n) => {
            emit_load_home_into_gpr(
                out,
                REG_RAX,
                scratch.get_home(n, unit_nodes),
                spill_base_slot,
            );
        }
        LimitVal::Local(s) => {
            load_local(
                out,
                REG_RAX,
                local_home.get(s).copied().unwrap_or(ScLocalHome::Unused),
            )
            .ok_or(AotError::UnsupportedGraph("int map loop limit home"))?;
        }
    }
    emit_push_gpr(out, REG_RAX);
    if let Some(fh) = fuel_home {
        emit_load_home_into_gpr(out, REG_RAX, fh, spill_base_slot);
        emit_push_gpr(out, REG_RAX);
        emit_pop_gpr(out, t2);
    }
    emit_pop_gpr(out, t1);
    emit_pop_gpr(out, t0);

    let mut skip_patches: Vec<usize> = Vec::new();
    // i >= 0
    rr(out, &[0x85], t0, t0); // test t0, t0
    skip_patches.push(jcc(out, JS));
    // L = min(n, len(slot)...)  (signed; lengths are small and non-negative)
    for &s in &lp.slots {
        let off_len = sc_region_off(s, 8);
        out.push(sc_rex(true, t1, 0, REG_R15));
        out.extend_from_slice(&[0x3B]); // cmp t1, [r15 + len]
        mem_r15(out, t1, off_len);
        out.push(sc_rex(true, t1, 0, REG_R15));
        out.extend_from_slice(&[0x0F, 0x4F]); // cmovg t1, [r15 + len]
        mem_r15(out, t1, off_len);
    }
    // if L <= i: skip
    rr(out, &[0x39], t0, t1); // cmp t1, t0
    skip_patches.push(jcc(out, JLE));
    // avail = L - i  (in 1..=L, no overflow)
    rr(out, &[0x29], t0, t1); // sub t1, t0
                              // if avail < step: skip
    ri32(out, 7, t1, i32::try_from(step).unwrap_or(1)); // cmp t1, step
    skip_patches.push(jcc(out, JL));
    if log2_step > 0 {
        shift_ri(out, 5, t1, log2_step); // K = avail >> log2(step)
    }
    if fuel_home.is_some() {
        // K = min(K, fuel); fuel may be 0, in which case the generic loop traps on the first back edge.
        rr(out, &[0x39], t2, t1); // cmp t1, t2
        rr(out, &[0x0F, 0x47], t1, t2); // cmova t1, t2
        rr(out, &[0x85], t1, t1);
        skip_patches.push(jcc(out, JE));
        rr(out, &[0x29], t1, t2); // sub t2, t1  -> fuel_end
        emit_push_gpr(out, t2);
    }

    // fin = i + K*step ; end = i + (K >> log2U) << log2(U*step) ; idx = i
    emit_mov_gpr_gpr(out, REG_RAX, t1);
    if log2_step > 0 {
        shift_ri(out, 4, REG_RAX, log2_step);
    }
    rr(out, &[0x01], t0, REG_RAX); // add rax, t0
                                   // t0/t1 may be among the plan's registers: move them out through RAX and the stack.
    emit_push_gpr(out, REG_RAX); // fin
    emit_mov_gpr_gpr(out, REG_RAX, t1);
    if log2_unroll > 0 {
        shift_ri(out, 5, REG_RAX, log2_unroll);
    }
    shift_ri(out, 4, REG_RAX, log2_unroll + log2_step);
    rr(out, &[0x01], t0, REG_RAX); // add rax, t0  -> end
    emit_push_gpr(out, REG_RAX); // end
    emit_push_gpr(out, t0); // idx
    emit_pop_gpr(out, pl.idx);
    emit_pop_gpr(out, pl.end);
    emit_pop_gpr(out, pl.fin);

    for &(slot, r) in &pl.bases {
        out.push(sc_rex(true, r, 0, REG_R15));
        out.push(0x8B);
        mem_r15(out, r, sc_region_off(slot, 0));
    }
    for &(r, c) in &pl.consts {
        #[expect(clippy::cast_sign_loss, reason = "bit pattern")]
        emit_mov_gpr_imm64(out, r, c as u64);
    }

    if let Some(vp) = &vp {
        emit_vector_loop(out, lp, &pl, vp, log2_unroll + log2_step)?;
    }

    // Main loop: `unroll` copies of the body per iteration.
    rr(out, &[0x39], pl.end, pl.idx); // cmp idx, end
    let main_skip = jcc(out, JE);
    let main_top = out.len();
    for u in 0..unroll {
        emit_ins(out, &pl.ins, pl.idx, u * step)
            .ok_or(AotError::UnsupportedGraph("int map loop encode"))?;
    }
    ri32(out, 0, pl.idx, i32::try_from(unroll * step).unwrap_or(1));
    rr(out, &[0x39], pl.end, pl.idx);
    let p = jcc(out, JNE);
    patch_rel32(out, p, main_top)?;
    let after_main = out.len();
    patch_rel32(out, main_skip, after_main)?;

    // Remainder: fewer than `unroll` iterations.
    rr(out, &[0x39], pl.fin, pl.idx);
    let rem_skip = jcc(out, JE);
    let rem_top = out.len();
    emit_ins(out, &pl.ins, pl.idx, 0).ok_or(AotError::UnsupportedGraph("int map loop encode"))?;
    ri32(out, 0, pl.idx, i32::try_from(step).unwrap_or(1));
    rr(out, &[0x39], pl.fin, pl.idx);
    let p = jcc(out, JNE);
    patch_rel32(out, p, rem_top)?;
    let after_rem = out.len();
    patch_rel32(out, rem_skip, after_rem)?;

    // Hand i and fuel back to the generic loop. Their homes are not in `saved`.
    emit_mov_gpr_gpr(out, REG_RAX, pl.idx);
    match i_home {
        ScLocalHome::Gpr(r) => emit_mov_gpr_gpr(out, r, REG_RAX),
        ScLocalHome::Slot(d) => emit_store_rbp_gpr(out, d, REG_RAX),
        _ => {}
    }
    match fuel_home {
        Some(ScHome::Gpr(r) | ScHome::AliasGpr(r)) => emit_pop_gpr(out, r),
        Some(ScHome::Spill(s)) => {
            emit_pop_gpr(out, REG_RAX);
            emit_store_rbp_gpr(out, sc_spill_disp(spill_base_slot, s), REG_RAX);
        }
        _ => {}
    }
    let restore = out.len();
    for p in skip_patches {
        patch_rel32(out, p, restore)?;
    }
    for &r in saved.iter().rev() {
        emit_pop_gpr(out, r);
    }
    Ok(true)
}

/// Emits the AVX-512 loop over rows `idx..` (a multiple of 8 rows, so whole scalar iterations)
/// when the CPU has AVX-512 F + DQ and no two touched regions overlap in memory, then
/// recomputes the scalar unrolled loop's `end` from the new `idx`.
fn emit_vector_loop(
    out: &mut Vec<u8>,
    lp: &IntMapLoop,
    pl: &Plan,
    vp: &VPlan,
    log2_scalar_rows: u8,
) -> Result<(), AotError> {
    let rows = VEC_LANES * i64::from(vp.copies);
    let rows_i32 = i32::try_from(rows).unwrap_or(8);
    let mut novec: Vec<usize> = Vec::new();

    // Rows are reordered against each other, so regions written in the loop must not share
    // memory with any other touched region (caller buffers of a shared library may alias).
    let stored = |slot: usize| {
        lp.ops
            .iter()
            .any(|o| matches!(*o, BodyOp::Store { slot: s, .. } if s == slot))
    };
    let end_into_rax = |out: &mut Vec<u8>, slot: usize| {
        out.push(sc_rex(true, REG_RAX, 0, REG_R15));
        out.push(0x8B); // mov rax, [r15 + len]
        mem_r15(out, REG_RAX, sc_region_off(slot, 8));
        shift_ri(out, 4, REG_RAX, 3); // shl rax, 3
        out.push(sc_rex(true, REG_RAX, 0, REG_R15));
        out.push(0x03); // add rax, [r15 + base]
        mem_r15(out, REG_RAX, sc_region_off(slot, 0));
    };
    emit_push_gpr(out, REG_RAX);
    for (i, &s) in lp.slots.iter().enumerate() {
        for &t in lp.slots.iter().skip(i + 1) {
            if !stored(s) && !stored(t) {
                continue;
            }
            let mut ok = Vec::new();
            end_into_rax(out, s);
            out.push(sc_rex(true, REG_RAX, 0, REG_R15));
            out.push(0x3B); // cmp rax, [r15 + base t]
            mem_r15(out, REG_RAX, sc_region_off(t, 0));
            ok.push(jcc(out, 0x86)); // jbe ok: s ends before t starts
            end_into_rax(out, t);
            out.push(sc_rex(true, REG_RAX, 0, REG_R15));
            out.push(0x3B); // cmp rax, [r15 + base s]
            mem_r15(out, REG_RAX, sc_region_off(s, 0));
            ok.push(jcc(out, 0x86));
            emit_pop_gpr(out, REG_RAX);
            out.extend_from_slice(&[0xE9, 0, 0, 0, 0]); // jmp novec
            novec.push(out.len() - 4);
            let ok_pos = out.len();
            for p in ok {
                patch_rel32(out, p, ok_pos)?;
            }
        }
    }
    cmp_r15_imm8(out, SC_CPU_FEAT_OFF, 2);
    emit_pop_gpr(out, REG_RAX); // flags survive
    novec.push(jcc(out, JNE));

    // vend = idx + ((fin - idx) & -rows), held in `end`.
    emit_mov_gpr_gpr(out, pl.end, pl.fin);
    rr(out, &[0x29], pl.idx, pl.end); // sub end, idx
    ri32(out, 4, pl.end, -rows_i32); // and end, -rows
    rr(out, &[0x01], pl.idx, pl.end); // add end, idx
    rr(out, &[0x39], pl.end, pl.idx); // cmp idx, end
    novec.push(jcc(out, JE));

    emit_push_gpr(out, REG_RAX);
    for &(r, c) in &vp.consts {
        #[expect(clippy::cast_sign_loss, reason = "bit pattern")]
        emit_mov_gpr_imm64(out, REG_RAX, c as u64);
        vpbroadcastq_gpr(out, vreg(vp, 0, r), REG_RAX);
    }
    emit_pop_gpr(out, REG_RAX);

    let top = out.len();
    for u in 0..vp.copies {
        emit_vins(out, vp, u, &pl.bases, pl.idx, VEC_LANES * i64::from(u))
            .ok_or(AotError::UnsupportedGraph("int map loop vector encode"))?;
    }
    ri32(out, 0, pl.idx, rows_i32); // add idx, rows
    rr(out, &[0x39], pl.end, pl.idx);
    let p = jcc(out, JNE);
    patch_rel32(out, p, top)?;

    let novec_pos = out.len();
    for p in novec {
        patch_rel32(out, p, novec_pos)?;
    }
    // Scalar `end` for the rows left: idx + ((fin - idx) >> s << s).
    emit_mov_gpr_gpr(out, pl.end, pl.fin);
    rr(out, &[0x29], pl.idx, pl.end);
    if log2_scalar_rows > 0 {
        shift_ri(out, 5, pl.end, log2_scalar_rows);
        shift_ri(out, 4, pl.end, log2_scalar_rows);
    }
    rr(out, &[0x01], pl.idx, pl.end);
    Ok(())
}
