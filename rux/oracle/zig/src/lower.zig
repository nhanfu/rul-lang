const std = @import("std");
const ast = @import("ast.zig");
const parse = @import("parse.zig");
const lex = @import("lex.zig");
const Diag = lex.Diag;
const Pos = ast.Pos;

pub const Error = error{ Syntax, OutOfMemory };

pub const Options = struct { check: bool = true, target_any: bool = false, proved: bool = false };

pub const T = enum { i64, u8, f64, bool, void, col, mask, i8, i16, i32, u16, u32, u64, f32, io, future, cfuture, group, t, coro };

fn fromAst(t: ast.Ty) T {
    return switch (t) {
        inline else => |x| @field(T, @tagName(x)),
    };
}

fn toAst(t: T) ?ast.Ty {
    return switch (t) {
        .col, .mask, .coro => null,
        inline else => |x| @field(ast.Ty, @tagName(x)),
    };
}

pub const Cap = struct {
    pub const NONE: u32 = 0;
    pub const NET_RING: u32 = 0x1;
    pub const DIVERGE: u32 = 0x8;
    pub const FS_READ: u32 = 0x10;
    pub const FS_WRITE: u32 = 0x20;
    pub const NET: u32 = 0x40;
    pub const CLOCK: u32 = 0x80;
    pub const STDIO: u32 = 0x100;
    pub const TASK: u32 = 0x200;
    pub const FFI: u32 = 0x400;
};

fn capBit(name: []const u8) ?u32 {
    const tbl = [_]struct { n: []const u8, v: u32 }{
        .{ .n = "NONE", .v = Cap.NONE },
        .{ .n = "NET_RING", .v = Cap.NET_RING },
        .{ .n = "DIVERGE", .v = Cap.DIVERGE },
        .{ .n = "FS_READ", .v = Cap.FS_READ },
        .{ .n = "FS_WRITE", .v = Cap.FS_WRITE },
        .{ .n = "NET", .v = Cap.NET },
        .{ .n = "CLOCK", .v = Cap.CLOCK },
        .{ .n = "STDIO", .v = Cap.STDIO },
        .{ .n = "TASK", .v = Cap.TASK },
        .{ .n = "FFI", .v = Cap.FFI },
    };
    for (tbl) |e| if (std.mem.eql(u8, e.n, name)) return e.v;
    return null;
}

const Builtin = struct { name: []const u8, val: i64 };
const builtins = [_]Builtin{
    .{ .name = "CLOCK_REALTIME", .val = 0 },
    .{ .name = "CLOCK_MONOTONIC", .val = 1 },
    .{ .name = "CLOCK_PROCESS_CPUTIME_ID", .val = 2 },
    .{ .name = "AT_FDCWD", .val = -100 },
    .{ .name = "O_RDONLY", .val = 0 },
    .{ .name = "O_WRONLY", .val = 1 },
    .{ .name = "O_RDWR", .val = 2 },
    .{ .name = "O_CREAT", .val = 64 },
    .{ .name = "O_EXCL", .val = 128 },
    .{ .name = "O_TRUNC", .val = 512 },
    .{ .name = "O_APPEND", .val = 1024 },
    .{ .name = "O_DIRECTORY", .val = 65536 },
    .{ .name = "STDIN", .val = 0 },
    .{ .name = "STDOUT", .val = 1 },
    .{ .name = "STDERR", .val = 2 },
    .{ .name = "AT_SYMLINK_NOFOLLOW", .val = 256 },
    .{ .name = "CLOCK_THREAD_CPUTIME_ID", .val = 3 },
    .{ .name = "ENOENT", .val = -2 },
    .{ .name = "EINTR", .val = -4 },
    .{ .name = "EBADF", .val = -9 },
    .{ .name = "EAGAIN", .val = -11 },
    .{ .name = "ENOMEM", .val = -12 },
    .{ .name = "EACCES", .val = -13 },
    .{ .name = "EEXIST", .val = -17 },
    .{ .name = "EINVAL", .val = -22 },
    .{ .name = "ENOSPC", .val = -28 },
    .{ .name = "EPIPE", .val = -32 },
    .{ .name = "ERANGE", .val = -34 },
    .{ .name = "EADDRINUSE", .val = -98 },
    .{ .name = "ECONNRESET", .val = -104 },
    .{ .name = "ETIMEDOUT", .val = -110 },
    .{ .name = "ECONNREFUSED", .val = -111 },
};

/// a field of a struct as it is laid out in cells (i64 words): a scalar takes one cell, an array of i64 one cell per
/// element, an array of u8 or bool 8 elements per cell, an array of f64 none (its elements are in the f64 region
/// that goes with the region of structs), a struct its cells
pub const SField = struct {
    name: []const u8,
    ty: []const u8,
    arr: ?u64,
    sub: ?*Layout,
    cell: u64,
    fcell: u64,
};

pub const Layout = struct {
    name: []const u8,
    fields: []SField,
    cells: u64,
    fwords: u64,
};

pub const Region = struct {
    name: []const u8,
    ty: ast.Ty,
    rec: ?*Layout = null,
    /// the index of the f64 region of a region of structs with f64 array fields
    fcomp: ?usize = null,
    /// a region that holds one struct value (a let, a parameter or the result of a function)
    value: bool = false,
    slot: i64,
    lo: i64,
    hi: i64,
    lo_text: []const u8,
    hi_text: []const u8,
    io: ast.RegionIo,
    pos: Pos,
    exported: bool = false,
    imported: bool = false,
    /// the record of a coro fn (its fn index): state, result, epoll fd, fd, then its parameters and top-level lets
    coro_of: ?usize = null,
    coro_gen: bool = false,
    /// `[T; N]`: a fixed array, never grown, freed, moved, dropped or leased
    fixed: bool = false,
    /// a region of a tagged union (enum with payloads): its enum, words per element, elements
    uni: ?[]const u8 = null,
    ustride: i64 = 0,
    ulen: i64 = 0,
};

fn simpleText(e: *const ast.Expr) []const u8 {
    return switch (e.data) {
        .int, .name => |t| t,
        else => "",
    };
}

pub const Chan = struct { name: []const u8, idx: usize, cap: []const u8, region_ty: ?ast.Ty, max: []const u8, pos: Pos = .{ .line = 0, .col = 0 }, open: bool = false, sent: bool = false, recvd: bool = false, worker: ?usize = null, used: bool = false };
pub const Extern = struct { name: []const u8, idx: usize, lib: []const u8, params: []const []const u8, ret: ast.Ty, worker_safe: bool };

pub const FnTable = struct { name: []const u8, idx: usize, members: []const []const u8, pos: []Pos, ids: []usize };

pub const Arena = struct { name: []const u8, idx: usize, len: []const u8, mut: bool, align_: []const u8, ver: i64, cur_ver: i64, ver_decl: bool };

pub const DataGroup = struct { name: []const u8, seg: usize, entries: []const ast.DataEntry };

/// a trait (D-D25): its operations, and for each operation the functions of the impls for i64 and u8
pub const Trait = struct { name: []const u8, ops: []ast.Fn, impl: [2][]?[]const u8, impl_pos: [2]?Pos = .{ null, null } };

/// a field of a generic struct (parse_struct_field): kind 0 an i64, 1 an `[i64; N]`, 2 a `[T; N]`, 3 another type
/// (its cells among the words), 4 a nested `G<T>`; off is the word (kinds 0, 1, 3) or the element of T (kind 2)
/// kind 0 i64, 1 [i64; N], 2 [T; N], 3 a field of a fixed type (u8, bool, f64, their arrays, a struct), 4 a generic
/// struct of T (D-D58): its fixed words at w4 + off, its words of T at (words of the own [T; N] fields + m) * size,
/// 5 a generic struct with the type argument arg, which is not T: w words at off, as a field of a fixed type
pub const GField = struct { name: []const u8, kind: u8, len: i64, off: i64, ty: []const u8, w: i64 = 1, arr: bool = false, ng: usize = 0, m: i64 = 0, targ: i64 = 0, arg: []const u8 = "" };

/// a generic struct: its fields, the words that do not depend on T (w4) and the elements of T (w5); holds: it is an
/// `opaque` struct or a field at some depth is one
pub const GStruct = struct { name: []const u8, tparam: []const u8, fields: []GField, w4: i64 = 0, w5: i64 = 0, w6: i64 = 0, w7: i64 = 0, pos: Pos, own: u8 = 0, unit: usize = 0, holds: bool = false };

/// a region of a generic struct (D-D27): its struct, its type argument and its first word in the shared region;
/// or a region of bound structs (bs, D-D66): n structs of bs in the shared region
pub const Pool = struct { name: []const u8, g: usize, targ: i64, word: i64 = 0, pos: Pos, arg: []const u8, arg_pos: Pos, bs: ?[]const u8 = null, n: i64 = 0 };

/// what a name of a pool is in an expression: its struct, its type argument and its first word. For a place inside a
/// bound struct the first word is base + k, and the Add is written even when k is 0 (force). m elements of the type
/// argument mt (of targ, when mt is null) come before it
pub const PoolRef = struct { g: usize, targ: i64, base: Op, region: bool, k: i64 = 0, force: bool = false, m: i64 = 0, mt: ?i64 = null };

/// a field of a bound struct (D-D62): a scalar, an array of scalars, a plain struct, a bound struct or a generic one
pub const BField = struct { name: []const u8, kind: enum { scalar, arr, rec, bound, gen }, ty: []const u8, n: u64 = 0, off: i64, words: i64, rec: ?*Layout = null, sub: ?*BLayout = null, g: usize = 0, targ: i64 = 0, pos: Pos };
pub const BLayout = struct { name: []const u8, fields: []BField, words: i64 };

/// a call of a generic function with its type argument (D-D24): `who` is the caller (a generic one, when the type
/// argument is its own T), -1 a call with a record, -2 a call with u8, -3 a mark: the callee makes T from an i64
pub const GnEdge = struct { who: i64, callee: usize, pos: Pos, name: []const u8 = "", file: []const u8 = "" };

pub const FnInfo = struct {
    name: []const u8,
    full: []const u8,
    id: usize,
    decl: *const ast.Fn,
    params: []const ast.Param,
    ret: ast.Ty,
    imported: bool,
    /// the index of the function in the list of functions (a copy has the index of its function)
    idx: usize = 0,
};

/// a copy of a function with region parameters for one tuple of regions (D-N26): `NAME/k`
pub const RpCopy = struct { tmpl: usize, regs: []usize, k: usize, mask: u64 = 0, id: usize = 0 };

pub const Buf = struct {
    list: std.ArrayList(u8) = .empty,
    alloc: std.mem.Allocator,

    pub fn print(self: *Buf, comptime fmt: []const u8, args: anytype) !void {
        try self.list.print(self.alloc, fmt, args);
    }
    pub fn str(self: *Buf, s: []const u8) !void {
        try self.list.appendSlice(self.alloc, s);
    }
};

pub const Op = struct {
    text: []const u8,
    ty: T,
    fresh: bool = false,
    lit: ?i64 = null,
    local: bool = false,
    lane: []const u8 = "",
};

pub const Dest = union(enum) { none, discard, label: []const u8, local: []const u8 };

const BindKind = enum { param, local, label, alias };
/// a SysResult bound by let: the depth of its block, and whether a switch or a return took it
const SrVar = struct { depth: u32, taken: bool = false, pos: Pos };
const Binding = struct {
    name: []const u8,
    kind: BindKind,
    op: Op,
    is_let: bool,
    sr: ?SrVar = null,
    /// a struct value: its region, and the loop depth where it was bound
    rec_rg: ?usize = null,
    rec_depth: usize = 0,
    /// a future, a concurrent future or a group (linear): the block depth of its let, and whether it was consumed
    fut: ?FutVar = null,
    /// a parameter that is a region of a generic struct: its struct and its type argument
    pool: ?[2]i64 = null,
    /// a top-level local of a coro fn: the segment whose guard loaded its value
    co_seg: ?u32 = null,
    /// an Io: 1 blocking, 7 threaded, 12 evented
    io_kind: u8 = 0,
    /// a value of a bound struct (D-D63): its cells in the shared region
    bv: ?BVal = null,
};

/// the cells of a value of a bound struct in the shared region: its first word and its struct
const BVal = struct { word: i64, name: []const u8, pos: Pos };

const FutVar = struct { depth: u32, done: bool = false, pos: Pos, worker: ?usize = null, tasks: std.ArrayList(Op) = .empty, coro: ?usize = null };

const LnVal = struct { name: []const u8, pos: Pos, rec: []const u8 };
const LnLoop = struct { label: ?[]const u8, n: usize, st: u64 };

const FrameKind = enum { block, loop, iff };
const Frame = struct { kind: FrameKind, id: u32 };

const HdrKind = enum { other, pref };
const HdrLine = struct { text: []const u8, counts: bool };

pub const Lower = struct {
    alloc: std.mem.Allocator,
    file: ast.File,
    name: []const u8,
    opts: Options,
    diag: *Diag,

    module: []const u8 = "",
    have_module: bool = false,
    cap_auto: bool = false,
    cap_text: []const u8 = "",
    cap_mask: u32 = 0,
    have_cap: bool = false,
    cap_pos: Pos = .{ .line = 1, .col = 1 },
    cap_need: u32 = 0,
    /// the name a missing capability is reported for, when a builtin is lowered through another (res_X, queue_put)
    cap_name: ?[]const u8 = null,

    consts: std.StringHashMapUnmanaged(i64) = .empty,
    const_names: std.StringHashMapUnmanaged(void) = .empty,
    const_lines: std.ArrayList([]const u8) = .empty,
    used_builtins: std.ArrayList(usize) = .empty,
    records: std.StringHashMapUnmanaged(void) = .empty,
    structs: std.StringHashMapUnmanaged(*Layout) = .empty,
    struct_items: std.StringHashMapUnmanaged(*const ast.Item) = .empty,
    /// bound structs (D-D58..D-D70): name -> its layout in words, once computed
    blays: std.StringHashMapUnmanaged(*BLayout) = .empty,
    /// the values of bound structs: a parameter, a function (its result) or a let -> its cells
    bvals: std.AutoHashMapUnmanaged(usize, BVal) = .empty,
    /// the values of bound structs of the function that were moved, by their first word
    f_bvmv: std.AutoHashMapUnmanaged(i64, void) = .empty,
    bound_memo: std.StringHashMapUnmanaged(bool) = .empty,
    bound_done: std.StringHashMapUnmanaged(void) = .empty,
    /// the linear values of the function being checked (learn-from-blood B), and its enclosing loops
    ln_vals: std.ArrayList(LnVal) = .empty,
    ln_loops: std.ArrayList(LnLoop) = .empty,
    struct_open: std.StringHashMapUnmanaged(void) = .empty,
    /// the region of each struct value: keyed by the address of its let, its parameter or its function
    rv_of: std.AutoHashMapUnmanaged(usize, usize) = .empty,
    /// per function: the struct value regions moved away (bit = region index), the struct values moved, and
    /// whether the statement just lowered ends the path
    f_moved: u64 = 0,
    rp_copies: std.ArrayList(RpCopy) = .empty,
    /// the copy being lowered (its region parameters name its regions)
    f_rp: ?*const RpCopy = null,
    /// the region parameters that each function writes (bit i: its i-th region parameter)
    rpw: []u64 = &.{},
    mut_warn_n: usize = 0,
    mut_warn_pos: Pos = .{ .line = 0, .col = 0 },
    mut_warn_name: []const u8 = "",
    mut_warn_file: []const u8 = "",
    /// a warning line for stderr, after a successful lowering
    warn_line: ?[]const u8 = null,
    /// a future may be read here (the argument of io_await, io_cancel or io_status)
    fut_ok: bool = false,
    /// the io_protect depth of the worker being lowered, and the last io_protect or io_unprotect
    prot: usize = 0,
    prot_pos: Pos = .{ .line = 0, .col = 0 },
    prot_name: []const u8 = "",
    /// the worker of the last io_async or io_concurrent (its future remembers it)
    io_fn: ?usize = null,
    /// the kind of the Io of the last io_blocking/io_threaded/io_evented (1, 7, 12 as rux numbers them)
    io_kind: u8 = 0,
    f_rmv: u64 = 0,
    f_unreach: bool = false,
    enums: std.StringHashMapUnmanaged(void) = .empty,
    /// the tagged unions: enum name -> its declaration
    unions: std.StringHashMapUnmanaged(*const ast.Item) = .empty,
    calls: std.ArrayList([2]usize) = .empty,
    /// generics (rux-data-types-plan.md D-D19 to D-D27): the program has a generic declaration, the traits, the words
    /// of the type descriptor table, the word of the descriptor of each type argument (0 i64, 1 u8, 2 + k the struct k,
    /// 18 + k the enum k), the calls between generic functions and the functions that read or write values of T
    gn_use: bool = false,
    gstructs: std.ArrayList(GStruct) = .empty,
    pools: std.ArrayList(Pool) = .empty,
    /// the region that holds every region of a generic struct (an index into regions)
    gs_region: ?usize = null,
    gs_f64: ?usize = null,
    /// coroutines (rux-io-v2): the regions of the close result, the resume result, the read buffer and the epoll output
    co_res: usize = 0,
    co_rr: usize = 0,
    co_u8: usize = 0,
    co_out: usize = 0,
    co_any: bool = false,
    /// the coro fn being lowered: its record region, the segment, the state index operand, its locals in record order
    co_rec: ?usize = null,
    co_seg: u32 = 0,
    co_zi: []const u8 = "",
    co_vars: std.ArrayList([]const u8) = .empty,
    co_ret: bool = false,
    /// a coroutine handle passed to io_async goes as its site value; the coro fn of the last io_coroutine
    co_move: bool = false,
    co_fn: ?usize = null,
    /// the workers that receive a coroutine handle (io_async with a handle argument)
    hworkers: std.ArrayList(usize) = .empty,
    traits: std.ArrayList(Trait) = .empty,
    dsw: std.ArrayList(i64) = .empty,
    dso: std.AutoHashMapUnmanaged(i64, usize) = .empty,
    rec_order: std.ArrayList([]const u8) = .empty,
    enum_order: std.ArrayList(ast.Item) = .empty,
    gn_edges: std.ArrayList(GnEdge) = .empty,
    gn_v: []bool = &.{},
    /// the ownership check (rx::ow_*): the pools each function moves, the function checked, the moves of the call
    /// being checked and its call, and the states at the breaks and continues of the loops
    ow_masks: []i64 = &.{},
    ow_v: i64 = 0,
    ow_fn: ?*const ast.Fn = null,
    ow_m: i64 = 0,
    ow_t: ?*const ast.Expr = null,
    ow_a: i64 = 0,
    ow_b: i64 = 0,
    ow_c: i64 = 0,
    /// the descriptor parameter of the function being lowered, and the type argument of the last generic call
    f_desc: []const u8 = "",
    gn_ta: i64 = -1,
    /// the name of the generic call being lowered, as written
    gn_name: []const u8 = "",

    regions: std.ArrayList(Region) = .empty,
    region_lines: std.ArrayList([]const u8) = .empty,
    data_lines: std.ArrayList([]const u8) = .empty,
    groups: std.ArrayList(DataGroup) = .empty,
    chans: std.ArrayList(Chan) = .empty,
    arenas: std.ArrayList(Arena) = .empty,
    fg: i64 = 1,
    pol: []const u8 = "simd",
    pipeline: bool = false,
    node_count: usize = 0,
    len_cache: std.StringHashMapUnmanaged([]const u8) = .empty,
    last_mask_lane: []const u8 = "maskx8",
    tables: std.ArrayList(FnTable) = .empty,
    n_brtable_idx: usize = 0,
    externs: std.ArrayList(Extern) = .empty,
    leased: std.ArrayList(usize) = .empty,
    /// for each open lease: the number of enclosing loops when it opened
    lease_at: std.ArrayList(usize) = .empty,
    cap_flex: std.ArrayList(u32) = .empty,
    warning: ?Pos = null,
    skipped_jumps: usize = 0,
    cap_union: u32 = 0,
    /// the program uses sized integers: its output says that it must be proved
    sized: bool = false,
    fns: std.ArrayList(FnInfo) = .empty,
    fn_index: std.StringHashMapUnmanaged(usize) = .empty,

    label_counter: usize = 1,
    last_comment: u32 = 0,
    last_comment_file: []const u8 = "",
    n_data: usize = 0,
    n_calltable: usize = 0,
    n_brtable: usize = 0,
    hdr_body: std.ArrayList([]const u8) = .empty,

    body: Buf,
    hdr_funcs: Buf,

    // per-function state
    f_tmp: usize = 0,
    f_labels: std.StringHashMapUnmanaged(void) = .empty,
    f_locals_used: std.StringHashMapUnmanaged(void) = .empty,
    f_scopes: std.ArrayList(std.ArrayList(Binding)) = .empty,
    f_next_slot: usize = 0,
    f_frames: std.ArrayList(Frame) = .empty,
    f_next_loop_id: u32 = 0,
    f_loops: std.ArrayList(LoopInfo) = .empty,
    f: ?*const FnInfo = null,
    f_has_loop_nobound: bool = false,
    f_rstate: []u8 = &.{},
    cur_kind: ast.FnKind = .plain,
    lease_loops: usize = 0,
    /// the clause being checked (D-M16): 0 none, 1 requires, 2 ensures, 3 invariant
    ctr: u8 = 0,
    /// the returned operand, which `result` names in an ensures
    res: Op = .{ .text = "", .ty = .void },
    /// the block depth (an if adds 1, a loop 2): a SysResult is matched at the depth where it was bound
    depth: u32 = 0,
    /// the call of the expression statement being lowered (a noreturn call has no value elsewhere)
    stmt_call: ?*const ast.Expr = null,
    /// the call that a let or a return takes as a SysResult
    sr_at: ?*const ast.Expr = null,
    /// the region whose state the next statement, the switch on a SysResult, settles: `recv`: owned after Ok, dropped after
    /// Err; else (try_send) the other way round
    sr_reg: ?struct { ri: usize, recv: bool, name: []const u8 = "", pos: Pos, text: []const u8 } = null,

    const LoopInfo = struct { label: ?[]const u8, id: u32, block_idx: usize, loop_idx: usize, depth_lease: usize, depth: u32 = 0 };

    pub fn init(alloc: std.mem.Allocator, file: ast.File, name: []const u8, opts: Options, diag: *Diag) Lower {
        return .{ .alloc = alloc, .file = file, .name = name, .opts = opts, .diag = diag, .body = .{ .alloc = alloc }, .hdr_funcs = .{ .alloc = alloc }, .sized = file.sized };
    }

    fn curFile(self: *Lower) []const u8 {
        return if (self.f) |f| f.decl.file else "";
    }

    fn fail(self: *Lower, p: Pos, msg: []const u8) Error {
        self.diag.* = .{ .line = p.line, .col = p.col, .msg = msg, .file = self.curFile() };
        return error.Syntax;
    }

    fn failD(self: *Lower, p: Pos, msg: []const u8, detail: []const u8) Error {
        self.diag.* = .{ .line = p.line, .col = p.col, .msg = msg, .detail = detail, .file = self.curFile() };
        return error.Syntax;
    }

    fn softBound(self: *Lower, p: Pos, b: u64) Error!void {
        const d = try self.fmt("{d}", .{b});
        try self.softD(p, "the loop bound is above 1000000, the most vfy accepts:", d);
    }

    fn soft(self: *Lower, p: Pos, msg: []const u8) Error!void {
        if (self.opts.check) return self.fail(p, msg);
    }

    fn softD(self: *Lower, p: Pos, msg: []const u8, detail: []const u8) Error!void {
        if (self.opts.check) return self.failD(p, msg, detail);
    }

    fn fmt(self: *Lower, comptime f: []const u8, args: anytype) ![]const u8 {
        return std.fmt.allocPrint(self.alloc, f, args);
    }

    // ---------------------------------------------------------------- constants

    fn constExprText(self: *Lower, e: *const ast.Expr) Error![]const u8 {
        switch (e.data) {
            .int, .float => |s| return s,
            .name => |s| {
                _ = try self.constValue(e);
                return s;
            },
            .unary => |u| {
                if (u.op != '-') return self.fail(e.pos, "this is not a constant expression");
                const inner = try self.constExprText(u.a);
                return self.fmt("-{s}", .{inner});
            },
            .binary => |b| {
                if (!(std.mem.eql(u8, b.op, "+") or std.mem.eql(u8, b.op, "-") or std.mem.eql(u8, b.op, "*")))
                    return self.fail(e.pos, "a constant expression allows only `+`, `-` and `*`");
                const l = try self.constExprText(b.a);
                const r = try self.constExprText(b.b);
                return self.fmt("({s}{s}{s})", .{ l, b.op, r });
            },
            else => return self.fail(e.pos, "this is not a constant expression"),
        }
    }

    fn parseIntText(s: []const u8) ?i64 {
        if (s.len > 2 and (s[1] == 'x' or s[1] == 'X')) {
            const v = std.fmt.parseInt(u64, s[2..], 16) catch return null;
            return @bitCast(v);
        }
        const v = std.fmt.parseInt(u64, s, 10) catch return null;
        return @bitCast(v);
    }

    fn builtinIndex(name: []const u8) ?usize {
        for (builtins, 0..) |b, i| if (std.mem.eql(u8, b.name, name)) return i;
        return null;
    }

    fn useBuiltin(self: *Lower, i: usize) !void {
        for (self.used_builtins.items) |u| if (u == i) return;
        try self.used_builtins.append(self.alloc, i);
    }

    fn constValue(self: *Lower, e: *const ast.Expr) Error!?i64 {
        switch (e.data) {
            .int => |s| return parseIntText(s) orelse self.fail(e.pos, "expected a number"),
            .name => |s| {
                if (self.consts.get(s)) |v| return v;
                if (builtinIndex(s)) |i| {
                    try self.useBuiltin(i);
                    return builtins[i].val;
                }
                if (self.const_names.contains(s)) return null;
                if (std.mem.indexOfScalar(u8, s, '.')) |d| {
                    if (self.records.contains(s[0..d])) return null;
                }
                return self.failD(e.pos, "undefined name", s);
            },
            .unary => |u| {
                const v = (try self.constValue(u.a)) orelse return null;
                return -%v;
            },
            .binary => |b| {
                const l = (try self.constValue(b.a)) orelse return null;
                const r = (try self.constValue(b.b)) orelse return null;
                if (std.mem.eql(u8, b.op, "+")) return l +% r;
                if (std.mem.eql(u8, b.op, "-")) return l -% r;
                return l *% r;
            },
            else => return null,
        }
    }

    /// `mem N` (crash-proof-plan.md P2): the longest lengths of all regions together, in bytes, are at most N
    fn memCheck(self: *Lower) Error!void {
        const e = for (self.file.items) |it| {
            if (it.data == .mem) break it.data.mem;
        } else return;
        const most = self.memNum(e) orelse -1;
        if (most < 0) return self.failD(e.pos, "the budget `mem` is a number of bytes or a constant with a known value:", origName(simpleText(e)));
        var sum: i128 = 0;
        for (self.regions.items) |r| {
            if (r.hi < 0) return self.failD(r.pos, "with a budget `mem` the bound of a region must have a known value:", r.hi_text);
            sum += @as(i128, r.hi) * @as(i128, if (r.ty == .u8 or r.ty == .bool) 1 else 8);
        }
        if (most < sum) return self.fail(e.pos, try self.fmt("the regions of the program may take {d} bytes, more than its budget `mem {s}`", .{ sum, origName(simpleText(e)) }));
    }

    fn memNum(self: *Lower, e: *const ast.Expr) ?i64 {
        return switch (e.data) {
            .int => |s| parseIntText(s),
            .name => |s| self.consts.get(s),
            else => null,
        };
    }

    fn numOf(self: *Lower, e: *const ast.Expr) Error!i64 {
        return (try self.constValue(e)) orelse self.fail(e.pos, "expected a number or a constant name");
    }

    // ---------------------------------------------------------------- declarations

    fn collect(self: *Lower) Error!void {
        for (self.file.items) |*it| if (it.data == .struct_) try self.struct_items.put(self.alloc, it.data.struct_.name, it);
        var next_label: usize = 1;
        var chan_count: usize = 0;
        _ = &chan_count;
        for (self.file.items) |*it| {
            switch (it.data) {
                .mem => {},
                .module => |m| {
                    if (self.have_module) return self.fail(it.pos, "duplicate `module`");
                    self.have_module = true;
                    self.module = m;
                },
                .cap => |c| {
                    if (self.have_cap) return self.fail(it.pos, "duplicate `cap`");
                    self.have_cap = true;
                    self.cap_pos = .{ .line = it.pos.line, .col = it.pos.col + 4 };
                    if (c.names.len == 1 and std.mem.eql(u8, c.names[0], "auto")) {
                        self.cap_auto = true;
                    } else {
                        var m: u32 = 0;
                        var text: std.ArrayList(u8) = .empty;
                        for (c.names, 0..) |n, i| {
                            if (n.len > 0 and n[0] >= '0' and n[0] <= '9') {
                                m |= @intCast(parseIntText(n) orelse 0);
                            } else {
                                m |= capBit(n) orelse return self.failD(it.pos, "unknown capability", n);
                            }
                            if (i > 0) try text.append(self.alloc, '|');
                            try text.appendSlice(self.alloc, n);
                        }
                        self.cap_mask = m;
                        self.cap_text = text.items;
                    }
                },
                .default => |dattrs| {
                    for (dattrs) |at| {
                        if (std.mem.eql(u8, at.name, "fg") and at.args.len > 0) self.fg = parseIntText(at.args[0]) orelse 1;
                        if (std.mem.eql(u8, at.name, "pol") and at.args.len > 0) self.pol = at.args[0];
                    }
                },
                .const_ => |c| {
                    if (self.const_names.contains(c.name) or builtinIndex(c.name) != null) return self.fail(it.pos, "duplicate constant");
                    const text = try self.constExprText(c.value);
                    const v = try self.constValue(c.value);
                    try self.const_names.put(self.alloc, c.name, {});
                    if (v) |x| try self.consts.put(self.alloc, c.name, x);
                    try self.const_lines.append(self.alloc, try self.fmt("const {s} = {s}", .{ c.name, text }));
                },
                .record => |r| {
                    var b: Buf = .{ .alloc = self.alloc };
                    try b.print("record {s} {{ ", .{r.name});
                    for (r.fields, 0..) |f, i| {
                        if (i > 0) try b.str(", ");
                        try b.print("{s}: {s}", .{ f.name, tyName(f.ty) });
                    }
                    try b.str(" }");
                    try self.records.put(self.alloc, r.name, {});
                    try self.const_lines.append(self.alloc, b.list.items);
                },
                .enum_ => |en| {
                    try self.enum_order.append(self.alloc, it.*);
                    try self.enums.put(self.alloc, en.name, {});
                    if (en.is_union) try self.unions.put(self.alloc, en.name, it);
                    for (en.members, 0..) |m, i| {
                        const nm = try self.fmt("{s}_{s}", .{ en.name, m });
                        try self.const_names.put(self.alloc, nm, {});
                        try self.consts.put(self.alloc, nm, @intCast(i));
                        try self.const_lines.append(self.alloc, try self.fmt("const {s} = {d}", .{ nm, i }));
                    }
                    const nm = try self.fmt("{s}_COUNT", .{en.name});
                    try self.const_names.put(self.alloc, nm, {});
                    try self.consts.put(self.alloc, nm, @intCast(en.members.len));
                    try self.const_lines.append(self.alloc, try self.fmt("const {s} = {d}", .{ nm, en.members.len }));
                },
                .data => |d| {
                    try self.data_lines.append(self.alloc, try self.fmt("data seg {d} {s}", .{ self.groups.items.len, d.raw }));
                    try self.groups.append(self.alloc, .{ .name = d.name, .seg = self.groups.items.len, .entries = d.entries });
                },
                .region => |r| {
                    if (r.gs) |gn| {
                        const g = self.gsIndex(gn).?;
                        for (self.pools.items) |o| if (std.mem.eql(u8, o.name, r.name)) return self.failD(r.name_pos, "this name is taken or cannot be declared here:", r.name);
                        if (self.pools.items.len >= 16) return self.failD(r.name_pos, "too many generic declarations or uses:", r.name);
                        try self.pools.append(self.alloc, .{ .name = r.name, .g = g, .targ = 0, .pos = r.name_pos, .arg = r.gs_arg, .arg_pos = r.gs_arg_pos });
                        continue;
                    }
                    if (r.struct_ty) |sn| if (self.isBound(sn)) {
                        if (r.slot != null) return self.fail(r.slot_pos, "an arena of structs that hold a struct with a type parameter is declared `arena R: NAME len N`, N at least 1, without `slot`: the compiler places it");
                        const n = try self.numOf(r.hi);
                        if (n < 1 or r.lo != r.hi) return self.fail(r.slot_pos, "an arena of structs that hold a struct with a type parameter is declared `arena R: NAME len N`, N at least 1, without `slot`: the compiler places it");
                        for (self.pools.items) |o| if (std.mem.eql(u8, o.name, r.name)) return self.failD(r.name_pos, "this name is taken or cannot be declared here:", r.name);
                        try self.pools.append(self.alloc, .{ .name = r.name, .g = 0, .targ = 0, .pos = r.name_pos, .arg = "", .arg_pos = r.name_pos, .bs = sn, .n = n });
                        continue;
                    };
                    const sx = r.slot orelse return self.fail(r.slot_pos, "expected `slot`");
                    const slot = try self.numOf(sx);
                    var lo = try self.numOf(r.lo);
                    var hi = try self.numOf(r.hi);
                    var rec: ?*Layout = null;
                    var lo_text = simpleText(r.lo);
                    var hi_text = simpleText(r.hi);
                    var uni: ?[]const u8 = null;
                    var ustride: i64 = 0;
                    const ulen = hi;
                    if (r.struct_ty) |sn| if (self.unions.get(sn)) |ui| {
                        // a union region: a tag word and the largest payload for each element
                        var mx: i64 = 0;
                        for (ui.data.enum_.arity) |a| mx = @max(mx, a);
                        ustride = mx + 1;
                        uni = sn;
                        lo *= ustride;
                        hi *= ustride;
                        lo_text = try self.fmt("{d}", .{lo});
                        hi_text = try self.fmt("{d}", .{hi});
                    };
                    if (uni == null and r.struct_ty != null) {
                        const sn = r.struct_ty.?;
                        // a region of structs is an i64 region of their cells
                        const lay = try self.layoutStruct(sn);
                        rec = lay;
                        lo *= @intCast(lay.cells);
                        hi *= @intCast(lay.cells);
                        lo_text = try self.fmt("{d}", .{lo});
                        hi_text = try self.fmt("{d}", .{hi});
                        if (lay.fwords > 0 and r.lo != r.hi) return self.failD(r.name_pos, "a record with an f64 array field needs an arena of fixed length (`len N`):", r.name);
                    }
                    if (slot < 0 or slot > 63) return self.fail(sx.pos, "an arena slot must be in 0..63");
                    for (self.regions.items) |o| {
                        if (std.mem.eql(u8, o.name, r.name)) return self.fail(it.pos, "duplicate arena");
                        if (o.slot == slot) return self.fail(sx.pos, "this arena slot is already used");
                    }
                    if (self.regions.items.len >= 64) return self.fail(it.pos, "too many regions (64 at most)");
                    try self.regions.append(self.alloc, .{ .name = r.name, .ty = r.ty, .rec = rec, .slot = slot, .lo = lo, .hi = hi, .lo_text = lo_text, .hi_text = hi_text, .io = r.io, .pos = it.pos, .exported = r.exported, .imported = r.imported, .fixed = r.fixed, .uni = uni, .ustride = ustride, .ulen = ulen });
                    // f32 elements are f64 cells rounded before each store; an input or output arena would hold other values
                    if (r.ty.ext() and (r.ty != .f32 or r.io != .plain)) return self.failD(r.name_pos, "an arena or channel element cannot be a sized integer or f32:", r.name);
                },
                .chan => |c| {
                    if (self.chans.items.len >= 16) return self.fail(it.pos, "too many channels (16 at most)");
                    for (self.chans.items) |o| if (std.mem.eql(u8, o.name, c.name)) return self.fail(it.pos, "duplicate channel");
                    try self.chans.append(self.alloc, .{ .name = c.name, .idx = self.chans.items.len, .cap = simpleText(c.cap), .region_ty = c.region_ty, .max = if (c.region_max) |m| simpleText(m) else "", .pos = c.name_pos, .open = c.exported or c.imported });
                },
                .extern_ => |x| {
                    if (x.params.len > 6) try self.softD(x.name_pos, "an extern function takes at most 6 arguments", x.name);
                    if (x.ret != .i64 and x.ret != .f64 and x.ret != .void) try self.softD(x.name_pos, "an extern function returns i64, f64 or void", x.name);
                    try self.externs.append(self.alloc, .{ .name = x.name, .idx = self.externs.items.len, .lib = x.lib, .params = x.params, .ret = x.ret, .worker_safe = x.worker_safe });
                },
                .use_ => {},
                .type_ => {},
                .part_ => return self.failD(it.pos, "only a module has parts, a program or a package has none:", "part"),
                .struct_ => |st| {
                    if (st.tparam != null) {
                        try self.gsLayout(it);
                        continue;
                    }
                    if (!self.isBound(st.name)) _ = try self.layoutStruct(st.name) else try self.boundCycle(st.name);
                    try self.rec_order.append(self.alloc, st.name);
                },
                .trait_ => |tr| {
                    if (self.traits.items.len >= 8) return self.failD(tr.name_pos, "too many generic declarations or uses:", tr.name);
                    var im: [2][]?[]const u8 = undefined;
                    for (0..2) |a| {
                        im[a] = try self.alloc.alloc(?[]const u8, tr.ops.len);
                        @memset(im[a], null);
                    }
                    try self.traits.append(self.alloc, .{ .name = tr.name, .ops = tr.ops, .impl = im });
                },
                .impl_ => |im| {
                    const k = self.traitIndex(im.trait) orelse return self.failD(im.trait_pos, "unknown trait:", im.trait);
                    const a: usize = if (std.mem.eql(u8, im.ty, "i64")) 0 else if (std.mem.eql(u8, im.ty, "u8")) 1 else return self.failD(im.ty_pos, "an impl is for `i64` or `u8`, not:", im.ty);
                    const tr = &self.traits.items[k];
                    if (tr.impl_pos[a] != null) return self.failD(im.ty_pos, "a second impl of the same trait or operation:", im.ty);
                    tr.impl_pos[a] = im.ty_pos;
                    for (im.pairs) |pr| {
                        var oi: ?usize = null;
                        for (tr.ops, 0..) |op, i| if (std.mem.eql(u8, op.name, pr.op)) {
                            oi = i;
                        };
                        const i = oi orelse return self.failD(pr.op_pos, "not an operation of this trait:", pr.op);
                        if (tr.impl[a][i] != null) return self.failD(pr.op_pos, "a second impl of the same trait or operation:", pr.op);
                        for (self.file.items) |*o| if (o.data == .fn_ and std.mem.eql(u8, o.data.fn_.name, pr.func) and o.data.fn_.sr)
                            return self.failD(pr.func_pos, "a function with the result SysResult can only be called:", pr.func);
                        tr.impl[a][i] = pr.func;
                    }
                    for (tr.ops, 0..) |op, i| if (tr.impl[a][i] == null) return self.failD(op.name_pos, "the impl gives no function for the operation:", op.name);
                },
                .fntable => |ft| {
                    if (self.tables.items.len >= 8) return self.fail(it.pos, "too many fntables (8 at most)");
                    try self.tables.append(self.alloc, .{ .name = ft.name, .idx = self.tables.items.len, .members = ft.members, .pos = ft.member_pos, .ids = &.{} });
                },
                .arena => |a| {
                    for (self.arenas.items) |o| if (std.mem.eql(u8, o.name, a.name)) return self.fail(it.pos, "duplicate arena");
                    const v: i64 = if (a.ver) |x| try self.numOf(x) else 1;
                    try self.arenas.append(self.alloc, .{ .name = a.name, .idx = self.arenas.items.len, .len = simpleText(a.len), .mut = a.mut, .align_ = if (a.align_) |x| simpleText(x) else "", .ver = v, .cur_ver = v, .ver_decl = a.ver != null });
                },
                .fn_ => |*f| {
                    const full = if (self.have_module and std.mem.indexOf(u8, f.name, "::") == null)
                        try self.fmt("{s}::{s}", .{ self.module, f.name })
                    else
                        f.name;
                    if (self.fn_index.contains(f.name)) return self.fail(f.name_pos, "duplicate function");
                    try self.fn_index.put(self.alloc, f.name, self.fns.items.len);
                    var pl = try self.plainParams(f.params);
                    if (f.tparam != null) {
                        self.gn_use = true;
                        try self.gnParams(f);
                        var l2: std.ArrayList(ast.Param) = .empty;
                        try l2.appendSlice(self.alloc, pl);
                        try l2.append(self.alloc, .{ .name = "", .ty = .i64, .pos = f.tparam_pos });
                        pl = l2.items;
                    }
                    try self.fns.append(self.alloc, .{ .name = f.name, .full = full, .id = self.fns.items.len, .decl = f, .params = pl, .ret = f.ret, .imported = f.imported, .idx = self.fns.items.len });
                },
            }
        }
        _ = &next_label;
        try self.gnSetup();
        // the f64 region of each region of structs with f64 array fields, at the highest free slot
        const nreg = self.regions.items.len;
        for (0..nreg) |ri| {
            const r = self.regions.items[ri];
            const lay = r.rec orelse continue;
            if (lay.fwords == 0) continue;
            var sl: i64 = 63;
            while (sl >= 0) : (sl -= 1) {
                var used = false;
                for (self.regions.items) |o| if (o.slot == sl) {
                    used = true;
                };
                if (!used) break;
            }
            const n = @divTrunc(r.lo, @as(i64, @intCast(lay.cells))) * @as(i64, @intCast(lay.fwords));
            const t = try self.fmt("{d}", .{n});
            self.regions.items[ri].fcomp = self.regions.items.len;
            try self.regions.append(self.alloc, .{ .name = "", .ty = .f64, .slot = sl, .lo = n, .hi = n, .lo_text = t, .hi_text = t, .io = .plain, .pos = r.pos });
        }
    }

    pub fn tyName(t: ast.Ty) []const u8 {
        return t.wire();
    }

    fn laneOf(t: ast.Ty) []const u8 {
        return switch (t) {
            .i64 => "i64x1",
            .u8 => "u8x1",
            .f64 => "f64x1",
            .bool => "maskx1",
            else => "i64x1",
        };
    }

    // ---------------------------------------------------------------- function state

    fn resetFn(self: *Lower) void {
        // a `# file:line` comment is once per line within a function (generated functions share a line)
        self.last_comment = 0;
        self.prot = 0;
        self.f_moved = 0;
        self.f_rmv = 0;
        self.f_bvmv = .empty;
        self.f_unreach = false;
        self.depth = 0;
        self.sr_at = null;
        self.f_tmp = 0;
        self.f_labels = .empty;
        self.f_locals_used = .empty;
        self.f_scopes = .empty;
        self.f_next_slot = 0;
        self.f_frames = .empty;
        self.f_loops = .empty;
        self.f_next_loop_id = 0;
        self.f_rstate = &.{};
        self.leased = .empty;
        self.lease_at = .empty;
        self.lease_loops = 0;
    }

    fn isReservedTemp(name: []const u8) bool {
        if (name.len < 2 or name[0] != 't') return false;
        for (name[1..]) |c| if (c < '0' or c > '9') return false;
        return true;
    }

    fn uniqueLabel(self: *Lower, name: []const u8) ![]const u8 {
        if (!isReservedTemp(name) and !self.f_labels.contains(name)) {
            try self.f_labels.put(self.alloc, name, {});
            return name;
        }
        var k: usize = 2;
        while (true) : (k += 1) {
            const cand = try self.fmt("{s}__{d}", .{ name, k });
            if (!self.f_labels.contains(cand)) {
                try self.f_labels.put(self.alloc, cand, {});
                return cand;
            }
        }
    }

    fn uniqueLocal(self: *Lower, name: []const u8) ![]const u8 {
        // a local named like a temporary (t0, t12) takes a suffix, so that `%tN` never means two things
        if (!isReservedTemp(name) and !self.f_locals_used.contains(name)) {
            try self.f_locals_used.put(self.alloc, name, {});
            return name;
        }
        var k: usize = 2;
        while (true) : (k += 1) {
            const cand = try self.fmt("{s}__{d}", .{ name, k });
            if (!self.f_locals_used.contains(cand)) {
                try self.f_locals_used.put(self.alloc, cand, {});
                return cand;
            }
        }
    }

    fn pushScope(self: *Lower) !void {
        try self.f_scopes.append(self.alloc, .empty);
    }

    const ScopeMark = struct { slot: usize };

    fn popScope(self: *Lower, mark: usize) void {
        _ = self.f_scopes.pop();
        self.f_next_slot = mark;
    }

    fn lookup(self: *Lower, name: []const u8) ?*Binding {
        var i = self.f_scopes.items.len;
        while (i > 0) {
            i -= 1;
            var j = self.f_scopes.items[i].items.len;
            while (j > 0) {
                j -= 1;
                const b = &self.f_scopes.items[i].items[j];
                if (std.mem.eql(u8, b.name, name)) return b;
            }
        }
        return null;
    }

    fn bind(self: *Lower, b: Binding) !void {
        try self.f_scopes.items[self.f_scopes.items.len - 1].append(self.alloc, b);
    }

    // ---------------------------------------------------------------- emission

    fn emitLine(self: *Lower, comptime f: []const u8, args: anytype) !void {
        const line = try self.fmt(f, args);
        try self.body.print("{s}\n", .{try self.keyMarks(line)});
    }

    /// a data key of a module named where it may not be (marked by the linker): refused when the line is written
    fn keyMarks(self: *Lower, line: []const u8) Error![]const u8 {
        const a = std.mem.indexOfScalar(u8, line, 1) orelse return line;
        const b = std.mem.indexOfScalarPos(u8, line, a, 2).?;
        const c = std.mem.indexOfScalarPos(u8, line, b, 3).?;
        const d = std.mem.indexOfScalarPos(u8, line, c, 4).?;
        var it = std.mem.splitScalar(u8, line[a + 1 .. b], ':');
        const ln = std.fmt.parseInt(u32, it.next().?, 10) catch 0;
        const col = std.fmt.parseInt(u32, it.next().?, 10) catch 0;
        const kind = it.next().?;
        if (self.opts.check) {
            const msg = if (kind[0] == '0') "this key belongs to the `data` block of a module, which only that module reads:" else "a module names only the keys of its own `data` blocks:";
            return self.failD(.{ .line = ln, .col = col }, msg, line[b + 1 .. c]);
        }
        return self.keyMarks(try self.fmt("{s}{s}{s}", .{ line[0..a], line[c + 1 .. d], line[d + 1 ..] }));
    }

    fn comment(self: *Lower, p: Pos) !void {
        const file = self.curFile();
        if (self.last_comment == p.line and std.mem.eql(u8, self.last_comment_file, file)) return;
        self.last_comment = p.line;
        self.last_comment_file = file;
        try self.emitLine("# {s}:{d}", .{ if (file.len > 0) file else self.name, p.line });
    }

    fn newTemp(self: *Lower) ![]const u8 {
        self.f_tmp += 1;
        const nm = try self.fmt("t{d}", .{self.f_tmp});
        try self.f_labels.put(self.alloc, nm, {});
        return nm;
    }

    fn node(self: *Lower, dest: Dest, ty: T, comptime f: []const u8, args: anytype) !Op {
        const rhs = try self.fmt(f, args);
        self.node_count += 1;
        switch (dest) {
            .discard => {
                try self.emitLine("_ = {s}", .{rhs});
                return .{ .text = "", .ty = .void };
            },
            .none => {
                const nm = try self.newTemp();
                try self.emitLine("${s} = {s}", .{ nm, rhs });
                return .{ .text = try self.fmt("${s}", .{nm}), .ty = ty };
            },
            .label => |l| {
                const nm = try self.uniqueLabel(l);
                try self.emitLine("${s} = {s}", .{ nm, rhs });
                return .{ .text = try self.fmt("${s}", .{nm}), .ty = ty, .fresh = true };
            },
            .local => |l| {
                try self.emitLine("%{s} = {s}", .{ l, rhs });
                return .{ .text = try self.fmt("%{s}", .{l}), .ty = ty, .fresh = true };
            },
        }
    }

    fn nodeNoResult(self: *Lower, comptime f: []const u8, args: anytype) !void {
        try self.emitLine(f, args);
    }

    fn discard(self: *Lower, comptime f: []const u8, args: anytype) !void {
        try self.emitLine("_ = " ++ f, args);
    }

    // ---------------------------------------------------------------- expressions

    /// the value of a refused expression under --no-check: the number 0
    fn noValue(self: *Lower) Op {
        _ = self;
        return .{ .text = "0", .ty = .i64 };
    }

    fn lit(self: *Lower, text: []const u8, v: ?i64) Op {
        _ = self;
        return .{ .text = text, .ty = .i64, .lit = v };
    }

    fn need(self: *Lower, bit: u32) void {
        self.cap_need |= bit;
    }

    pub fn expr(self: *Lower, e: *const ast.Expr, dest: Dest) Error!Op {
        switch (e.data) {
            .int => |s| {
                _ = parseIntText(s) orelse return self.fail(e.pos, "expected a number");
                return self.lit(s, parseIntText(s));
            },
            .float => |s| return self.node(dest, .f64, "ConstF64 {s}", .{s}),
            .str => |t| {
                // a key of a module that this unit may not name: the mark stays in the operand (keyMarks)
                if (t.len > 0 and t[0] == 1) {
                    const c = std.mem.indexOfScalar(u8, t, 3).?;
                    const d = std.mem.indexOfScalar(u8, t, 4).?;
                    const res = t[c + 1 .. d];
                    const inner = if (res.len >= 2 and res[0] == '"') res[1 .. res.len - 1] else res;
                    return .{ .text = try self.fmt("{s}{s}\x04", .{ t[0 .. c + 1], inner }), .ty = .i64 };
                }
                // the string form of a key or a constant: "KEY.off", "KEY.len", "NAME"
                if (t.len >= 2 and t[0] == '"') {
                    const inner = t[1 .. t.len - 1];
                    if (std.mem.indexOfScalar(u8, inner, '.')) |d| {
                        for (self.groups.items) |g| for (g.entries) |en| if (std.mem.eql(u8, en.name, inner[0..d])) return .{ .text = inner, .ty = .i64 };
                    }
                    var nm = inner;
                    if (std.mem.indexOfScalar(u8, inner, '.')) |d| if (self.enums.contains(inner[0..d])) {
                        nm = try self.fmt("{s}_{s}", .{ inner[0..d], inner[d + 1 ..] });
                    };
                    if (self.consts.get(nm)) |v| return .{ .text = nm, .ty = .i64, .lit = v };
                    if (self.const_names.contains(nm)) return .{ .text = nm, .ty = .i64 };
                }
                return self.fail(e.pos, "expected an expression");
            },
            .name => |s| return self.nameExpr(e, s, dest),
            .unary => |u| return self.unaryExpr(e, u.op, u.a, dest),
            .binary => |b| return self.binaryExpr(e, b.op, b.a, b.b, dest),
            .call => |c| return self.callExpr(e, c.name, c.args, dest),
            .index => |ix| return self.indexExpr(e, ix.base, ix.idx, ix.bound, ix.bound_pos, dest),
            .call_table => |c| return self.callTable(e, c.table, c.idx, c.args, dest),
            .value_if => |v| return self.valueIf(e, v.cond, v.sig, v.sig_pos, v.a, v.b, dest),
            .forall => {
                try self.softD(e.pos, "a forall must be a whole clause or a conjunct of one:", "forall");
                return self.lit("0", 0);
            },
            .rec_lit => |r| return self.failD(e.pos, "expected a record value (a literal `NAME { f: e, .. }`, the name of a record value or a call that returns one):", r.name),
            .arr_lit => return self.fail(e.pos, "expected an expression"),
        }
    }

    fn nameExpr(self: *Lower, e: *const ast.Expr, s: []const u8, dest: Dest) Error!Op {
        if (self.ctr > 0 and std.mem.eql(u8, s, "result")) {
            if (self.ctr == 2) return self.res;
            try self.softD(e.pos, "only an ensures clause may use", "result");
        }
        if (self.lookup(s)) |b| if (b.sr != null) {
            if (e.sr != 3) return self.failD(e.pos, "a SysResult can only be matched by a switch or returned:", s);
            return b.op;
        };
        if (parse.srMember(s) != null) return self.failD(e.pos, "`SysResult.Ok(..)` and `SysResult.Err(..)` are only returned, by a function with the result SysResult:", s);
        if (self.lookup(s)) |b| if (b.fut) |fv| {
            if (b.op.ty == .coro and self.co_move) {
                if (fv.done) try self.softD(e.pos, "a future was already awaited or cancelled:", s);
                return .{ .text = b.op.text, .ty = .i64 };
            }
            if (!self.fut_ok) try self.softD(e.pos, "a future can only be awaited, cancelled or checked:", s);
            if (fv.done) try self.softD(e.pos, "a future was already awaited or cancelled:", s);
            return b.op;
        };
        if (self.lookup(s)) |b| if (b.rec_rg != null) {
            try self.softD(e.pos, "a record value is not a number, name one of its fields:", s);
            return self.lit("0", 0);
        };
        if (std.mem.indexOfScalar(u8, s, '.')) |d| if (self.lookup(s[0..d])) |b| if (b.rec_rg != null) return self.recLoad(b, s, e.pos, if (dest == .label) .none else dest);
        if (std.mem.indexOfScalar(u8, s, '.')) |d| if (self.poolRef(s[0..d])) |pr| return self.gsRead(pr, s, e.pos, null, null, e.pos, dest);
        if (try self.bvAt(s, e.pos)) |b| return self.bRead(b, null, s, e.pos, if (dest == .label) .none else dest);
        if (self.poolRef(s) != null) return self.failD(e.pos, "an arena of a generic struct is only passed to a function, not bound to a name:", s);
        if (self.lookup(s)) |b| {
            if (self.co_rec != null) if (b.co_seg) |sg| if (sg != self.co_seg) try self.softD(e.pos, "a local of a type other than i64 is used after a suspend point:", s);
            return b.op;
        }
        if (self.regionIndex(s) != null) {
            if (self.opts.check) return self.failD(e.pos, "this expression has no value", s);
            return .{ .text = s, .ty = .i64 };
        }
        if (self.consts.get(s)) |v| return .{ .text = s, .ty = .i64, .lit = v };
        if (self.const_names.contains(s)) return .{ .text = s, .ty = .i64 };
        if (builtinIndex(s)) |i| {
            try self.useBuiltin(i);
            return .{ .text = s, .ty = .i64, .lit = builtins[i].val };
        }
        if (std.mem.indexOfScalar(u8, s, '.')) |d| if (self.lookup(s[0..d]) == null and self.isBound(s[0..d]))
            return self.failD(e.pos, "a struct that holds a struct with a type parameter has no byte offsets:", s);
        if (std.mem.indexOfScalar(u8, s, '.')) |d| {
            const pre = s[0..d];
            const post = s[d + 1 ..];
            if (self.records.contains(pre)) return .{ .text = s, .ty = .i64 };
            for (self.groups.items) |g| {
                for (g.entries) |en| {
                    if (std.mem.eql(u8, en.name, pre) and (std.mem.eql(u8, post, "off") or std.mem.eql(u8, post, "len"))) return .{ .text = s, .ty = .i64 };
                }
            }
            if (std.mem.indexOfScalar(u8, pre, '_') == null) {
                // enum member written State.x with unknown member
            }
        }
        if (std.mem.indexOfScalar(u8, s, '_')) |_| {
            // possibly an unknown enum member (parser rewrote `E.m` to `E_m`)
        }
        if (std.mem.indexOfScalar(u8, s, '_')) |u| {
            if (self.enums.contains(s[0..u])) {
                try self.softD(e.pos, "unknown enum member", s);
                return .{ .text = s, .ty = .i64 };
            }
        }
        if (self.fn_index.get(s)) |fi| {
            if (hasRp(self.fns.items[fi].decl)) return self.failD(e.pos, "a function with arena parameters is only called by its name, not passed, spawned or started:", s);
            if (self.fns.items[fi].decl.sr) return self.failD(e.pos, "a function with the result SysResult can only be called:", s);
            try self.softD(e.pos, "function used as a value", s);
            return .{ .text = s, .ty = .i64 };
        }
        try self.softD(e.pos, "undefined name", s);
        return .{ .text = s, .ty = .i64 };
    }

    fn isNum(t: T) bool {
        return t == .i64 or t == .f64;
    }

    fn unaryExpr(self: *Lower, e: *const ast.Expr, op: u8, a: *const ast.Expr, dest: Dest) Error!Op {
        if (op == '-') {
            if (a.data == .int) {
                const s = a.data.int;
                const v = parseIntText(s) orelse return self.fail(a.pos, "expected a number");
                const txt = try self.fmt("-{s}", .{s});
                return self.lit(txt, -%v);
            }
            const x = try self.expr(a, .none);
            if (isIntTy(x.ty)) {
                if (!sizedSigned(x.ty)) try self.softD(e.pos, "cannot negate an unsigned value:", "-");
                return self.node(dest, x.ty, "Sub 0 {s}", .{x.text});
            }
            if (x.ty == .f64 or x.ty == .f32) {
                const z = try self.node(.none, .f64, "ConstF64 0.0", .{});
                return self.node(dest, x.ty, "Sub f64x1 {s} {s}", .{ z.text, x.text });
            }
            if (x.ty != .i64) return self.fail(e.pos, "`-` needs an i64 or f64 operand");
            return self.node(dest, .i64, "Sub 0 {s}", .{x.text});
        }
        const x = try self.expr(a, .none);
        if (x.ty != .bool) return self.fail(e.pos, "`!` needs a bool operand");
        return self.node(dest, .bool, "MaskNot {s}", .{x.text});
    }

    fn binaryExpr(self: *Lower, e: *const ast.Expr, op: []const u8, ae: *const ast.Expr, be: *const ast.Expr, dest: Dest) Error!Op {
        const a = try self.expr(ae, .none);
        const b = try self.expr(be, .none);
        return self.binaryOps(e, op, a, b, dest);
    }

    /// the operator `op` on two lowered operands (also the operator of a compound assignment)
    fn binaryOps(self: *Lower, e: *const ast.Expr, op: []const u8, a: Op, b: Op, dest: Dest) Error!Op {
        const eq = std.mem.eql;
        if (self.colMode(a.ty, b.ty, op)) return self.colBinary(e, op, a, b, dest);
        if (a.ty == .t or b.ty == .t) return self.failD(e.pos, "an operator does not take a value of a type parameter, give the parameter a bound and call an operation of the trait:", op);
        if (a.ty != b.ty) try self.soft(e.pos, "the operands have different types");
        const arith = eq(u8, op, "+") or eq(u8, op, "-") or eq(u8, op, "*") or eq(u8, op, "/");
        const is_cmp = eq(u8, op, "<") or eq(u8, op, ">") or eq(u8, op, "<=") or eq(u8, op, ">=") or eq(u8, op, "==") or eq(u8, op, "!=");
        if (a.ty == b.ty and isIntTy(a.ty)) {
            if (try self.sizedBinary(e, op, a, b, dest)) |r| return r;
        }
        if (a.ty == b.ty and a.ty == .f32) {
            if (arith) {
                const nm = if (eq(u8, op, "+")) "Add" else if (eq(u8, op, "-")) "Sub" else if (eq(u8, op, "*")) "Mul" else "Div";
                const raw = try self.node(.none, .f64, "{s} f64x1 {s} {s}", .{ nm, a.text, b.text });
                return self.node(dest, .f32, "RoundF32  f64x1 {s}", .{raw.text});
            }
            if (!is_cmp) try self.soft(e.pos, "this operator needs i64 operands");
        }
        if (arith) {
            if (!isNum(a.ty)) try self.soft(e.pos, "arithmetic needs i64 or f64 operands");
            const nm = if (eq(u8, op, "+")) "Add" else if (eq(u8, op, "-")) "Sub" else if (eq(u8, op, "*")) "Mul" else "Div";
            if (a.ty == .f64 or a.ty == .f32) return self.node(dest, .f64, "{s} f64x1 {s} {s}", .{ nm, a.text, b.text });
            return self.node(dest, a.ty, "{s} {s} {s}", .{ nm, a.text, b.text });
        }
        const bitop = eq(u8, op, "%") or eq(u8, op, "&") or eq(u8, op, "|") or eq(u8, op, "^") or eq(u8, op, "<<") or eq(u8, op, ">>") or eq(u8, op, ">>s");
        if (bitop) {
            if (a.ty != .i64) try self.soft(e.pos, "this operator needs i64 operands");
            const nm: []const u8 = if (eq(u8, op, "%")) "Rem" else if (eq(u8, op, "&")) "BitAnd" else if (eq(u8, op, "|")) "BitOr" else if (eq(u8, op, "^")) "BitXor" else if (eq(u8, op, "<<")) "Shl" else if (eq(u8, op, ">>")) "ShrU" else "ShrS";
            return self.node(dest, .i64, "{s} {s} {s}", .{ nm, a.text, b.text });
        }
        if (eq(u8, op, "&&") or eq(u8, op, "||")) {
            if (a.ty != .bool) try self.soft(e.pos, "`&&` and `||` need bool operands");
            return self.node(dest, .bool, "{s} {s} {s}", .{ if (eq(u8, op, "&&")) "MaskAnd" else "MaskOr", a.text, b.text });
        }
        if (!(a.ty == .i64 or a.ty == .u8 or a.ty == .f64 or toAst(a.ty) != null and toAst(a.ty).?.ext())) try self.soft(e.pos, "comparison needs i64, u8 or f64 operands");
        if (eq(u8, op, "<u") or eq(u8, op, ">u")) {
            if (a.ty != .i64) try self.soft(e.pos, "unsigned comparison needs i64 operands");
            if (eq(u8, op, "<u")) return self.node(dest, .bool, "CmpLtU {s} {s}", .{ a.text, b.text });
            return self.node(dest, .bool, "CmpLtU {s} {s}", .{ b.text, a.text });
        }
        if (eq(u8, op, "<")) return self.node(dest, .bool, "CmpLt {s} {s}", .{ a.text, b.text });
        if (eq(u8, op, ">")) return self.node(dest, .bool, "CmpLt {s} {s}", .{ b.text, a.text });
        if (eq(u8, op, "==")) return self.node(dest, .bool, "CmpEq {s} {s}", .{ a.text, b.text });
        const inner = if (eq(u8, op, "<=")) try self.node(.none, .bool, "CmpLt {s} {s}", .{ b.text, a.text }) else if (eq(u8, op, ">=")) try self.node(.none, .bool, "CmpLt {s} {s}", .{ a.text, b.text }) else try self.node(.none, .bool, "CmpEq {s} {s}", .{ a.text, b.text });
        return self.node(dest, .bool, "MaskNot {s}", .{inner.text});
    }

    /// an operator on two values of one sized integer type; null when the plain i64 rule applies
    fn sizedBinary(self: *Lower, e: *const ast.Expr, op: []const u8, a: Op, b: Op, dest: Dest) Error!?Op {
        const eq = std.mem.eql;
        const t = a.ty;
        if (eq(u8, op, "==") or eq(u8, op, "!=")) return null;
        if (eq(u8, op, "<") or eq(u8, op, ">") or eq(u8, op, "<=") or eq(u8, op, ">=")) {
            if (t != .u64) return null;
            // u64 compares without sign
            if (eq(u8, op, "<")) return try self.node(dest, .bool, "CmpLtU {s} {s}", .{ a.text, b.text });
            if (eq(u8, op, ">")) return try self.node(dest, .bool, "CmpLtU {s} {s}", .{ b.text, a.text });
            const c = if (eq(u8, op, "<=")) try self.node(.none, .bool, "CmpLtU {s} {s}", .{ b.text, a.text }) else try self.node(.none, .bool, "CmpLtU {s} {s}", .{ a.text, b.text });
            return try self.node(dest, .bool, "MaskNot {s}", .{c.text});
        }
        if (eq(u8, op, "<u") or eq(u8, op, ">u")) {
            try self.soft(e.pos, "unsigned comparison needs i64 operands");
            return null;
        }
        if (eq(u8, op, "&&") or eq(u8, op, "||")) {
            try self.soft(e.pos, "`&&` and `||` need bool operands");
            return null;
        }
        if (eq(u8, op, "<<")) try self.softD(e.pos, "a left shift is not supported on a sized integer, multiply instead:", op);
        if ((eq(u8, op, ">>") and sizedSigned(t)) or (eq(u8, op, ">>s") and !sizedSigned(t)))
            try self.softD(e.pos, "use `>>` on an unsigned value and `>>s` on a signed one:", op);
        if (t == .u64 and (eq(u8, op, "/") or eq(u8, op, "%"))) return try self.unsignedDiv(op, a, b, dest);
        const nm: []const u8 = if (eq(u8, op, "+")) "Add" else if (eq(u8, op, "-")) "Sub" else if (eq(u8, op, "*")) "Mul" else if (eq(u8, op, "/")) "Div" else if (eq(u8, op, "%")) "Rem" else if (eq(u8, op, "&")) "BitAnd" else if (eq(u8, op, "|")) "BitOr" else if (eq(u8, op, "^")) "BitXor" else if (eq(u8, op, "<<")) "Shl" else if (eq(u8, op, ">>")) "ShrU" else "ShrS";
        return try self.node(dest, t, "{s} {s} {s}", .{ nm, a.text, b.text });
    }

    /// n / d and n % d of u64 values with i64 nodes: q2 = ((n >>u 1) / d) << 1, corrected by one when the remainder
    /// n - q2 * d is at least d (unsigned), then the case d >= 2^63 (the quotient is n >=u d)
    fn unsignedDiv(self: *Lower, op: []const u8, n: Op, d: Op, dest: Dest) Error!Op {
        const h = try self.node(.none, .u64, "ShrU {s} 1", .{n.text});
        const q0 = try self.node(.none, .u64, "Div {s} {s}", .{ h.text, d.text });
        const q1 = try self.node(.none, .u64, "Shl {s} 1", .{q0.text});
        const m = try self.node(.none, .u64, "Mul {s} {s}", .{ q1.text, d.text });
        const r = try self.node(.none, .u64, "Sub {s} {s}", .{ n.text, m.text });
        const lt = try self.node(.none, .bool, "CmpLtU {s} {s}", .{ r.text, d.text });
        const ge = try self.node(.none, .bool, "MaskNot {s}", .{lt.text});
        const gi = try self.node(.none, .i64, "Cast {s}", .{ge.text});
        const q2 = try self.node(.none, .u64, "Add {s} {s}", .{ q1.text, gi.text });
        const big = try self.node(.none, .bool, "CmpLt {s} 0", .{d.text});
        const bi = try self.node(.none, .i64, "Cast {s}", .{big.text});
        const bl = try self.node(.none, .bool, "CmpLtU {s} {s}", .{ n.text, d.text });
        const bg = try self.node(.none, .bool, "MaskNot {s}", .{bl.text});
        const qn = try self.node(.none, .i64, "Cast {s}", .{bg.text});
        const df = try self.node(.none, .u64, "Sub {s} {s}", .{ qn.text, q2.text });
        const sel = try self.node(.none, .u64, "Mul {s} {s}", .{ bi.text, df.text });
        if (std.mem.eql(u8, op, "/")) return self.node(dest, .u64, "Add {s} {s}", .{ q2.text, sel.text });
        const q = try self.node(.none, .u64, "Add {s} {s}", .{ q2.text, sel.text });
        const qd = try self.node(.none, .u64, "Mul {s} {s}", .{ q.text, d.text });
        return self.node(dest, .u64, "Sub {s} {s}", .{ n.text, qd.text });
    }

    fn colMode(self: *Lower, at: T, bt: T, op: []const u8) bool {
        const in_col = self.cur_kind == .pipeline or self.cur_kind == .kernel;
        if (!in_col) return false;
        if (at == .col or bt == .col or at == .mask or bt == .mask) return true;
        if (at == .f64 and bt == .f64) {
            const arith = std.mem.eql(u8, op, "+") or std.mem.eql(u8, op, "-") or std.mem.eql(u8, op, "*") or std.mem.eql(u8, op, "/");
            return arith;
        }
        return false;
    }

    fn attrs(self: *Lower) ![]const u8 {
        return self.fmt("fg={d} pol={s}", .{ self.fg, self.pol });
    }

    fn colBinary(self: *Lower, e: *const ast.Expr, op: []const u8, a: Op, b: Op, dest: Dest) Error!Op {
        const eq = std.mem.eql;
        const at = try self.attrs();
        if (a.ty == .mask or b.ty == .mask) {
            if (a.ty != b.ty or !(eq(u8, op, "&") or eq(u8, op, "|"))) return self.fail(e.pos, "this operator is not defined for these column operands");
            const nm: []const u8 = if (eq(u8, op, "&")) "MaskAnd" else "MaskOr";
            var r = try self.node(dest, .mask, "{s} {s} {s} a={s} b={s}", .{ nm, a.lane, at, a.text, b.text });
            r.lane = a.lane;
            return r;
        }
        const colop = a.ty == .col or b.ty == .col;
        if (!(a.ty == .col or a.ty == .f64) or !(b.ty == .col or b.ty == .f64)) return self.fail(e.pos, "this operator is not defined for these column operands");
        const lane: []const u8 = if (colop) "f64x8" else "f64x1";
        const cmp: ?[]const u8 = if (eq(u8, op, "<")) "CmpLt" else if (eq(u8, op, ">")) "CmpGt" else if (eq(u8, op, "==")) "CmpEq" else null;
        if (cmp) |cn| {
            if (!colop) return self.fail(e.pos, "this operator is not defined for these column operands");
            var r = try self.node(dest, .mask, "{s} maskx8 {s} a={s} b={s}", .{ cn, at, a.text, b.text });
            r.lane = "maskx8";
            return r;
        }
        const arith = eq(u8, op, "+") or eq(u8, op, "-") or eq(u8, op, "*") or eq(u8, op, "/");
        if (!arith) return self.fail(e.pos, "this operator is not defined for these column operands");
        const nm = if (eq(u8, op, "+")) "Add" else if (eq(u8, op, "-")) "Sub" else if (eq(u8, op, "*")) "Mul" else "Div";
        return self.node(dest, if (colop) .col else .f64, "{s} {s} {s} a={s} b={s}", .{ nm, lane, at, a.text, b.text });
    }

    fn arenaByName(self: *Lower, e: *const ast.Expr) Error!*Arena {
        if (e.data == .name) for (self.arenas.items) |*a| if (std.mem.eql(u8, a.name, e.data.name)) return a;
        return self.failD(e.pos, "unknown arena", if (e.data == .name) e.data.name else "");
    }

    fn lenNode(self: *Lower, a: *const ast.Expr) Error![]const u8 {
        const key: []const u8 = switch (a.data) {
            .name => |n| n,
            .int => |n| n,
            else => "",
        };
        if (key.len > 0) if (self.len_cache.get(key)) |t| return t;
        const x = try self.expr(a, .none);
        if (x.ty != .i64) return self.fail(a.pos, "the argument has the wrong type");
        const m = try self.mat(x);
        if (key.len > 0) try self.len_cache.put(self.alloc, key, m.text);
        return m.text;
    }

    fn colArg(self: *Lower, a: *const ast.Expr, want: T) Error!Op {
        const x = try self.expr(a, .none);
        if (x.ty != want) return self.fail(a.pos, "the argument has the wrong type");
        return x;
    }

    fn colCall(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!?Op {
        const eq = std.mem.eql;
        const at = try self.attrs();
        if (self.cur_kind == .pipeline) {
            if (eq(u8, name, "col")) {
                if (args.len < 1 or args.len > 2) return self.failD(e.pos, "wrong number of arguments for", name);
                const ar = try self.arenaByName(args[0]);
                const ver: i64 = if (args.len == 2) try self.numOf(args[1]) else ar.cur_ver;
                return try self.node(dest, .col, "ArenaInput f64x8 {s} tok=read({d},{d}) a={d} b=0", .{ at, ar.idx, ver, ar.idx });
            }
            if (eq(u8, name, "store_col")) {
                if (args.len != 2) return self.failD(e.pos, "wrong number of arguments for", name);
                const ar = try self.arenaByName(args[0]);
                const v = try self.colArg(args[1], .col);
                const r = try self.node(dest, .col, "ArenaMutate f64x8 {s} tok=consume({d},{d}) a={d} b={s}", .{ at, ar.idx, ar.cur_ver, ar.idx, v.text });
                ar.cur_ver += 1;
                return r;
            }
            const red = [_]struct { n: []const u8, op: []const u8 }{ .{ .n = "sum", .op = "ReduceSum" }, .{ .n = "max_of", .op = "ReduceMax" }, .{ .n = "min_of", .op = "ReduceMin" } };
            for (red) |rd| {
                if (!eq(u8, rd.n, name)) continue;
                if (args.len != 1) return self.failD(e.pos, "wrong number of arguments for", name);
                const v = try self.colArg(args[0], .col);
                return try self.node(dest, .f64, "{s} f64x1 {s} a={s} b=0", .{ rd.op, at, v.text });
            }
            if (eq(u8, name, "select") or eq(u8, name, "compact")) {
                if (args.len != 2) return self.failD(e.pos, "wrong number of arguments for", name);
                const m = try self.colArg(args[0], .mask);
                const v = try self.colArg(args[1], .col);
                const op: []const u8 = if (eq(u8, name, "select")) "SelectZero" else "FilterCompact";
                return try self.node(dest, .col, "{s} f64x8 {s} a={s} b={s}", .{ op, at, m.text, v.text });
            }
            if (eq(u8, name, "assert_finite") or eq(u8, name, "ring_enqueue")) {
                if (args.len != 1) return self.failD(e.pos, "wrong number of arguments for", name);
                const v = try self.colArg(args[0], .f64);
                if (eq(u8, name, "ring_enqueue")) {
                    self.cap_need |= Cap.NET_RING;
                    return try self.node(dest, .f64, "RingEnqueue f64x1 {s} a={s} b=0", .{ at, v.text });
                }
                return try self.node(dest, .f64, "AssertContract f64x1 {s} a={s} b=0", .{ at, v.text });
            }
            if (eq(u8, name, "slice")) {
                if (args.len != 3) return self.failD(e.pos, "wrong number of arguments for", name);
                const ar = try self.arenaByName(args[0]);
                const lo = try self.numOf(args[1]);
                const hi = try self.numOf(args[2]);
                const inp = try self.node(.none, .col, "ArenaInput f64x8 {s} tok=read({d},{d}) a={d} b=0", .{ at, ar.idx, ar.cur_ver, ar.idx });
                const lab = self.newProofLabel();
                try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=slice_bounds target={d} lo={d} hi={d} witness=0", .{ lab, ar.idx, lo, hi }));
                return try self.node(dest, .col, "ArenaSlice f64x8 {s} proof={d} a={s} b=0", .{ at, self.proofPos(lab), inp.text });
            }
            if (eq(u8, name, "gather")) {
                if (args.len != 4) return self.failD(e.pos, "wrong number of arguments for", name);
                const sl = try self.colArg(args[0], .col);
                const idx = try self.colArg(args[1], .col);
                const lo = try self.numOf(args[2]);
                const hi = try self.numOf(args[3]);
                const lab = self.newProofLabel();
                try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=gather_bounds target=0 lo={d} hi={d} witness={d}", .{ lab, lo, hi, self.node_count - 1 }));
                return try self.node(dest, .col, "Gather f64x8 {s} proof={d} a={s} b={s}", .{ at, self.proofPos(lab), sl.text, idx.text });
            }
        }
        if (self.cur_kind == .kernel) {
            const lanes = [_]struct { n: []const u8, lane: []const u8 }{ .{ .n = "col", .lane = "maskx8" }, .{ .n = "col4", .lane = "maskx4" }, .{ .n = "col1", .lane = "maskx1" } };
            for (lanes) |ln| {
                if (!eq(u8, ln.n, name)) continue;
                if (args.len != 2) return self.failD(e.pos, "wrong number of arguments for", name);
                const ri = try self.regionAny(args[0]);
                const r = self.regions.items[ri];
                if (r.ty == .f32) return self.failD(args[0].pos, "a column operation does not work on an f32 region yet:", exprText(args[0]));
                const len = try self.lenNode(args[1]);
                if (r.ty == .bool) {
                    self.last_mask_lane = ln.lane;
                    var res = try self.node(dest, .mask, "RegionColumn {s} {s} proof=0 tok=pure a={d} b={s}", .{ ln.lane, at, r.slot, len });
                    res.lane = ln.lane;
                    return res;
                }
                if (!eq(u8, name, "col")) return self.fail(e.pos, "the argument has the wrong type");
                return try self.node(dest, .col, "RegionColumn f64x8 {s} proof=0 tok=pure a={d} b={s}", .{ at, r.slot, len });
            }
            if (eq(u8, name, "store_col")) {
                if (args.len != 3) return self.failD(e.pos, "wrong number of arguments for", name);
                const ri = try self.regionAny(args[0]);
                const r = self.regions.items[ri];
                if (r.ty == .f32) return self.failD(args[0].pos, "a column operation does not work on an f32 region yet:", exprText(args[0]));
                const len = try self.lenNode(args[1]);
                const v = try self.expr(args[2], .none);
                const lane: []const u8 = if (r.ty == .bool) self.last_mask_lane else "f64x8";
                return try self.node(.none, .void, "RegionColumnStore {s} {s} proof=0 tok=pure a={d} b={s} c={s}", .{ lane, at, r.slot, len, v.text });
            }
        }
        const fl = [_]struct { n: []const u8, op: []const u8, argc: usize }{
            .{ .n = "sqrt", .op = "Sqrt", .argc = 1 },
            .{ .n = "floor", .op = "Floor", .argc = 1 },
            .{ .n = "ceil", .op = "Ceil", .argc = 1 },
            .{ .n = "abs", .op = "Abs", .argc = 1 },
            .{ .n = "ln", .op = "Ln", .argc = 1 },
            .{ .n = "exp", .op = "Exp", .argc = 1 },
            .{ .n = "min", .op = "Min", .argc = 2 },
            .{ .n = "max", .op = "Max", .argc = 2 },
            .{ .n = "fma", .op = "Fma", .argc = 3 },
        };
        for (fl) |f| {
            if (!eq(u8, f.n, name)) continue;
            if (args.len != f.argc) return self.failD(e.pos, "wrong number of arguments for", name);
            var ops: [3]Op = undefined;
            var anycol = false;
            for (args, 0..) |a, i| {
                ops[i] = try self.expr(a, .none);
                if (ops[i].ty == .col) anycol = true else if (ops[i].ty != .f64) return self.failD(e.pos, "this function takes f64 arguments:", name);
            }
            const lane: []const u8 = if (anycol) "f64x8" else "f64x1";
            const rt: T = if (anycol) .col else .f64;
            if (f.argc == 1) return try self.node(dest, rt, "{s} {s} {s} a={s} b=0", .{ f.op, lane, at, ops[0].text });
            if (f.argc == 2) return try self.node(dest, rt, "{s} {s} {s} a={s} b={s}", .{ f.op, lane, at, ops[0].text, ops[1].text });
            return try self.node(dest, rt, "{s} {s} {s} a={s} b={s} c={s}", .{ f.op, lane, at, ops[0].text, ops[1].text, ops[2].text });
        }
        return null;
    }

    fn findRegion(self: *Lower, name: []const u8) ?Region {
        if (self.regionIndex(name)) |i| return self.regions.items[i];
        return null;
    }

    fn findGroup(self: *Lower, name: []const u8) ?DataGroup {
        for (self.groups.items) |g| if (std.mem.eql(u8, g.name, name)) return g;
        return null;
    }

    fn indexExpr(self: *Lower, e: *const ast.Expr, base: []const u8, idx: *const ast.Expr, bound: ?u64, bpos: Pos, dest: Dest) Error!Op {
        if (std.mem.indexOfScalar(u8, base, '.')) |d| if (self.poolRef(base[0..d])) |pr| {
            if (bound != null) return self.failD(bpos, "an element of a generic struct takes no @bound:", base);
            return self.gsRead(pr, base, bpos, idx, e.data.index.field, e.data.index.field_pos, dest);
        };
        if (self.boundPool(base) != null) return self.bRead((try self.bRegionAt(e)).?, e.data.index.elem, origName(base), e.pos, dest);
        if (try self.bvAt(base, bpos)) |b| {
            if (e.data.index.field != null) return self.failD(bpos, "the element is not a record: the arena does not hold records", base);
            return self.bRead(b, idx, base, bpos, dest);
        }
        if (e.data.index.field != null) return self.fieldLoad(try self.fieldAddr(e), dest);
        if (std.mem.indexOfScalar(u8, base, '.')) |d| if (self.lookup(base[0..d])) |b| if (b.rec_rg != null) return self.fieldLoad(try self.recElemAddr(b, base, bpos, idx), dest);
        if (self.findRegion(base)) |r| {
            if (r.uni != null) {
                try self.softD(e.pos, "a union arena is used only in `switch R[i]` and in `R[i] = NAME.m(..)`, not here:", origName(base));
                return self.lit("0", 0);
            }
            try self.checkOwned(e.pos, base);
            try self.fixedIdx(r, idx);
            const i = try self.expr(idx, .none);
            if (i.ty != .i64) return self.fail(idx.pos, "an index must be i64");
            const ty = fromAst(r.ty);
            if (bound) |bn| {
                if (bn > 1000000) try self.softBound(bpos, bn);
                const lab = self.newProofLabel();
                try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=region_index_in_bounds target={d} lo=0 hi={d} witness=0", .{ lab, r.slot, bn }));
                return self.node(dest, ty, "RegionLoad {s} {d} {s} proof={d}", .{ laneOf(r.ty), r.slot, i.text, self.proofPos(lab) });
            }
            return self.node(dest, ty, "RegionLoad {s} {d} {s}", .{ laneOf(r.ty), r.slot, i.text });
        }
        if (self.findGroup(base)) |g| {
            const i = try self.expr(idx, .none);
            if (i.ty != .i64) return self.fail(idx.pos, "an index must be i64");
            if (bound) |bn| {
                if (bn > 1000000) try self.softBound(bpos, bn);
                const lab = self.newProofLabel();
                try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=const_data_in_bounds target={d} lo=0 hi={d} witness=0", .{ lab, g.seg, bn }));
                return self.node(dest, .u8, "ConstDataLoad u8x1 {d} {s} proof={d}", .{ g.seg, i.text, self.proofPos(lab) });
            }
            return self.node(dest, .u8, "ConstDataLoad u8x1 {d} {s}", .{ g.seg, i.text });
        }
        if (!self.opts.check) return self.noValue();
        return self.fail(e.pos, "only an arena can be indexed");
    }

    fn regionIndex(self: *Lower, name: []const u8) ?usize {
        if (self.f_rp) |c| {
            var j: usize = 0;
            for (self.fns.items[c.tmpl].decl.params) |p| if (p.rp) {
                if (std.mem.eql(u8, p.name, name)) return c.regs[j];
                j += 1;
            };
        }
        for (self.regions.items, 0..) |r, i| if (std.mem.eql(u8, r.name, name)) return i;
        return null;
    }

    fn workerOk(r: Region) bool {
        return r.io == .plain and (std.mem.eql(u8, r.lo_text, "0") or r.coro_gen);
    }

    fn checkOwned(self: *Lower, pos: Pos, name: []const u8) Error!void {
        const ri = self.regionIndex(name) orelse return;
        if (self.cur_kind == .worker and !workerOk(self.regions.items[ri])) try self.softD(pos, "a worker function must not touch an input/output arena or one with a minimum length:", origName(name));
        if (self.f_rstate.len > ri and self.f_rstate[ri] != 0) try self.softD(pos, "use of an arena that was dropped or moved:", origName(name));
    }

    /// the name as the program wrote it: a region or constant of a program with modules is written m0_NAME
    fn origName(n: []const u8) []const u8 {
        if (n.len < 3 or n[0] != 'm') return n;
        var i: usize = 1;
        while (i < n.len and n[i] >= '0' and n[i] <= '9') : (i += 1) {}
        if (i == 1 or i >= n.len or n[i] != '_') return n;
        return n[i + 1 ..];
    }

    /// a region parameter belongs to the caller: it is not dropped, made, moved, freed, sent or received (D-N33)
    fn rpOwn(self: *Lower, a: *const ast.Expr) Error!void {
        const c = self.f_rp orelse return;
        if (a.data != .name) return;
        if (rpIndex(self.fns.items[c.tmpl].decl, a.data.name) != null)
            try self.softD(a.pos, "an arena parameter belongs to the caller: the function it is given to does not drop, new, move, free, send or receive it:", a.data.name);
    }

    fn regionArg(self: *Lower, e: *const ast.Expr) Error!Region {
        if (e.data == .name) {
            if (self.findRegion(e.data.name)) |r| {
                try self.checkOwned(e.pos, r.name);
                return r;
            }
            if (self.poolRef(e.data.name) != null) return self.failD(e.pos, "a value of a type parameter is i64 or u8:", origName(e.data.name));
        }
        return self.fail(e.pos, "expected an arena name in");
    }

    fn regionAny(self: *Lower, e: *const ast.Expr) Error!usize {
        if (e.data == .name) {
            if (self.regionIndex(e.data.name)) |i| return i;
        }
        return self.fail(e.pos, "expected an arena name in");
    }

    // ---------------------------------------------------------------- conversions and sized integers
    // doc/design/highlevel.md, "Types": `i8 i16 i32 u16 u32 u64 usize isize` are 64-bit values whose range is a proof
    // obligation; `T(x)` converts, `truncate_T(x)` keeps the low bits on purpose, `f32` is an f64 rounded after every
    // operation and converts only from and to f64.

    fn isIntTy(t: T) bool {
        return switch (t) {
            .i8, .i16, .i32, .u16, .u32, .u64 => true,
            else => false,
        };
    }

    fn sizedSigned(t: T) bool {
        return t == .i64 or t == .i8 or t == .i16 or t == .i32;
    }

    fn sizedBits(t: T) u7 {
        return switch (t) {
            .u8, .i8 => 8,
            .i16, .u16 => 16,
            .i32, .u32 => 32,
            else => 64,
        };
    }

    /// every value of s is a value of t
    fn sizedFits(s: T, t: T) bool {
        if (s == t) return true;
        const ss = sizedSigned(s);
        if (sizedSigned(t)) return if (ss) sizedBits(s) <= sizedBits(t) else sizedBits(s) < sizedBits(t);
        return !ss and sizedBits(s) <= sizedBits(t);
    }

    /// the value of an integer literal or of `-literal`, null for any other expression
    fn literalValue(e: *const ast.Expr) ?i64 {
        switch (e.data) {
            .int => |s| return parseIntText(s),
            .unary => |u| if (u.op == '-' and u.a.data == .int) {
                const v = parseIntText(u.a.data.int) orelse return null;
                return -%v;
            },
            else => {},
        }
        return null;
    }

    /// a literal argument of a conversion to `to` must fit; true when the argument is a literal (that fits)
    fn sizedLiteral(self: *Lower, a: *const ast.Expr, to: T, at: Pos, tok: []const u8) Error!bool {
        const v = literalValue(a) orelse return false;
        const b = sizedBits(to);
        var ok = true;
        if (sizedSigned(to)) {
            if (b < 64) {
                const lim = @as(i64, 1) << @intCast(b - 1);
                ok = -lim <= v and v < lim;
            }
        } else {
            ok = 0 <= v;
            if (b < 64) ok = ok and v < (@as(i64, 1) << @intCast(b));
        }
        if (!ok) try self.softD(at, "the literal does not fit", tok);
        return true;
    }

    /// the value is statically a byte (highlevel.md: an in-range literal or constant, `x & m` with m a byte,
    /// `a | b` of two bytes, `+` of bytes whose largest sum is at most 255, `i64(b)` of a bool or a u8)
    fn u8Static(self: *Lower, e: *const ast.Expr) bool {
        switch (e.data) {
            .int => |s| {
                const v = parseIntText(s) orelse return false;
                return 0 <= v and v < 256;
            },
            .name => |s| {
                if (self.lookup(s) != null) return false;
                const v = self.consts.get(s) orelse return false;
                return 0 <= v and v < 256;
            },
            .binary => |b| {
                if (std.mem.eql(u8, b.op, "&")) return self.u8Static(b.a) or self.u8Static(b.b);
                if (std.mem.eql(u8, b.op, "|")) return self.u8Static(b.a) and self.u8Static(b.b);
                if (std.mem.eql(u8, b.op, "+")) return self.u8Hi(e) >= 0;
                return false;
            },
            .call => |c| {
                if (std.mem.eql(u8, c.name, "i64") and c.args.len == 1) return self.byteConv(c.args[0]);
                return false;
            },
            else => return false,
        }
    }

    /// i64(x) of a bool or of a u8 (the compiler marks these calls while it lowers them)
    fn byteConv(self: *Lower, a: *const ast.Expr) bool {
        return self.staticTy(a) == .u8 or self.staticTy(a) == .bool;
    }

    fn u8Hi(self: *Lower, e: *const ast.Expr) i64 {
        switch (e.data) {
            .binary => |b| if (std.mem.eql(u8, b.op, "+")) {
                const x = self.u8Hi(b.a);
                const y = self.u8Hi(b.b);
                if (x < 0 or y < 0 or 255 < x + y) return -1;
                return x + y;
            },
            .call => |c| if (std.mem.eql(u8, c.name, "i64") and c.args.len == 1 and self.staticTy(c.args[0]) == .bool) return 1,
            else => {},
        }
        if (!self.u8Static(e)) return -1;
        switch (e.data) {
            .int => |s| return parseIntText(s) orelse -1,
            .name => |s| return self.consts.get(s) orelse -1,
            else => return 255,
        }
    }

    /// the type of an expression that can be known without lowering it (names and conversions), null otherwise
    fn staticTy(self: *Lower, e: *const ast.Expr) ?T {
        switch (e.data) {
            .name => |s| if (self.lookup(s)) |b| return b.op.ty,
            .call => |c| {
                if (convTarget(c.name)) |t| return fromAst(t);
            },
            .int => return .i64,
            else => {},
        }
        return null;
    }

    fn convTarget(name: []const u8) ?ast.Ty {
        const tbl = [_]struct { n: []const u8, t: ast.Ty }{
            .{ .n = "i64", .t = .i64 }, .{ .n = "u8", .t = .u8 },     .{ .n = "f64", .t = .f64 },   .{ .n = "f32", .t = .f32 },
            .{ .n = "i8", .t = .i8 },   .{ .n = "i16", .t = .i16 },   .{ .n = "i32", .t = .i32 },   .{ .n = "u16", .t = .u16 },
            .{ .n = "u32", .t = .u32 }, .{ .n = "u64", .t = .u64 },   .{ .n = "usize", .t = .u64 }, .{ .n = "isize", .t = .i64 },
        };
        for (tbl) |x| if (std.mem.eql(u8, x.n, name)) return x.t;
        return null;
    }

    fn convert(self: *Lower, e: *const ast.Expr, to_ast: ast.Ty, name: []const u8, args: []*ast.Expr, dest: Dest) Error!Op {
        const to = fromAst(to_ast);
        if (args.len != 1) {
            try self.softD(e.pos, "conversion takes exactly one argument", name);
            return .{ .text = "0", .ty = to, .lit = 0 };
        }
        const a = args[0];
        var x = try self.expr(a, .none);
        const t = x.ty;
        if (t == .t and to == .i64) {
            x.ty = .i64;
            return x;
        }
        if (t == .t) return self.failD(e.pos, "an operator does not take a value of a type parameter, give the parameter a bound and call an operation of the trait:", name);
        if (isIntTy(t) or isIntTy(to) or (to == .u8 and (t == .i64 or t == .f64))) return self.sizedConv(e, a, x, to, name, dest);
        if (t == .f32 and to != .f32 and to != .f64) {
            try self.softD(e.pos, "f32 converts only to f64, use f64() first:", name);
            // under --no-check rux goes on to its check for a type parameter (f32 is numbered above the coro type)
            return self.failD(e.pos, "an operator does not take a value of a type parameter, give the parameter a bound and call an operation of the trait:", name);
        }
        if (to == .f32) {
            if (t == .f64) {
                var r = try self.node(dest, .f32, "RoundF32  f64x1 {s}", .{x.text});
                r.ty = .f32;
                return r;
            }
            if (t != .f32) try self.softD(e.pos, "a value converts to f32 only from f64, use f64() first:", name);
            var r = x;
            r.ty = .f32;
            return r;
        }
        if (t == .f32 and to == .f64) {
            var r = x;
            r.ty = .f64;
            return r;
        }
        if (t == to) return x;
        if (t == .bool and to != .i64) try self.softD(e.pos, "a bool converts only to i64", name);
        const lane: []const u8 = if (to == .u8) "u8x1 " else if (to == .f64) "f64x1 " else "";
        return self.node(dest, to, "Cast {s}{s}", .{ lane, x.text });
    }

    fn sizedConv(self: *Lower, e: *const ast.Expr, a: *const ast.Expr, x: Op, to: T, name: []const u8, dest: Dest) Error!Op {
        const t = x.ty;
        if (to == .f64) {
            if (t == .u64) try self.softD(e.pos, "a u64 does not convert to f64:", name);
        } else {
            const src = t == .i64 or t == .u8 or isIntTy(t);
            if (!src) try self.softD(e.pos, "a sized integer converts only from an integer:", name);
            const nar = to == .u8 and t == .i64;
            if (!nar) self.sized = true;
            var is_lit = false;
            if (isIntTy(to) or to == .u8) is_lit = try self.sizedLiteral(a, to, e.pos, name);
            if (nar and !is_lit) is_lit = self.u8Static(a);
            if (t == to or (isIntTy(to) and t != .u8) or (to == .i64 and t != .u8)) {
                var r = x;
                r.ty = to;
                return r;
            }
        }
        const lane: []const u8 = if (to == .u8) "u8x1 " else if (to == .f64) "f64x1 " else "";
        return self.node(dest, to, "Cast {s}{s}", .{ lane, x.text });
    }

    /// the lane word of a value of type t where the default lane is i64x1: only u8 and the floats name theirs
    fn laneOpt(t: T) []const u8 {
        return switch (t) {
            .bool => "maskx1 ",
            .u8 => "u8x1 ",
            .f64, .f32 => "f64x1 ",
            else => "",
        };
    }

    /// `i64_sat(x)` of an f64 (crash-proof-plan.md P1, trap 73): NaN gives 0, x < -2^63 the least i64, x >= 2^63 the
    /// greatest, any other x its value truncated toward zero. The Cast runs only in the last case, so it cannot trap;
    /// the result is a hidden local that each case sets.
    fn saturate(self: *Lower, e: *const ast.Expr, args: []*ast.Expr, dest: Dest) Error!Op {
        var x: Op = undefined;
        var ok = args.len == 1;
        if (ok) {
            x = try self.expr(args[0], .none);
            ok = x.ty == .f64;
        }
        if (!ok) {
            try self.softD(e.pos, "i64_sat takes one f64:", "i64_sat");
            return .{ .text = "0", .ty = .i64, .lit = 0 };
        }
        const slot = self.f_next_slot;
        self.f_next_slot += 1;
        const alias = try self.uniqueLocal("i64_sat");
        const loc = try self.fmt("%{s}", .{alias});
        try self.emitLine("local {s} = {d}", .{ loc, slot });
        const z = try self.node(.none, .i64, "ConstI64 0", .{});
        try self.emitLine("{s} = {s}", .{ loc, z.text });
        const lo = try self.node(.none, .f64, "ConstF64 -9223372036854775808.0", .{});
        const below = try self.node(.none, .bool, "CmpLt {s} {s}", .{ x.text, lo.text });
        try self.emitLine("If {s}", .{below.text});
        const mn = try self.node(.none, .i64, "ConstI64 -9223372036854775808", .{});
        try self.emitLine("{s} = {s}", .{ loc, mn.text });
        try self.emitLine("End", .{});
        const hi = try self.node(.none, .f64, "ConstF64 9223372036854775808.0", .{});
        const under = try self.node(.none, .bool, "CmpLt {s} {s}", .{ x.text, hi.text });
        const top = try self.node(.none, .bool, "MaskNot {s}", .{under.text});
        try self.emitLine("If {s}", .{top.text});
        const same = try self.node(.none, .bool, "CmpEq {s} {s}", .{ x.text, x.text });
        try self.emitLine("If {s}", .{same.text});
        const mx = try self.node(.none, .i64, "ConstI64 9223372036854775807", .{});
        try self.emitLine("{s} = {s}", .{ loc, mx.text });
        try self.emitLine("End", .{});
        try self.emitLine("End", .{});
        try self.emitLine("If {s}", .{under.text});
        const above = try self.node(.none, .bool, "MaskNot {s}", .{below.text});
        try self.emitLine("If {s}", .{above.text});
        const c = try self.node(.none, .i64, "Cast {s}", .{x.text});
        try self.emitLine("{s} = {s}", .{ loc, c.text });
        try self.emitLine("End", .{});
        try self.emitLine("End", .{});
        return self.node(dest, .i64, "Add {s} 0", .{loc});
    }

    fn truncTarget(name: []const u8) ?ast.Ty {
        if (!std.mem.startsWith(u8, name, "truncate_")) return null;
        const t = name["truncate_".len..];
        if (std.mem.eql(u8, t, "f32") or std.mem.eql(u8, t, "f64")) return null;
        return convTarget(t);
    }

    fn wrapOp(name: []const u8) ?[]const u8 {
        if (std.mem.eql(u8, name, "wrapping_add")) return "Add";
        if (std.mem.eql(u8, name, "wrapping_sub")) return "Sub";
        if (std.mem.eql(u8, name, "wrapping_mul")) return "Mul";
        return null;
    }

    /// keep the low bits of a value of type t (a two's complement value of t): u8 by a Cast, a signed type by a
    /// shift up and an arithmetic shift down, an unsigned type by a mask
    fn trim(self: *Lower, raw: []const u8, t: T, dest: Dest) Error!Op {
        const bits = sizedBits(t);
        if (t == .u8) return self.node(dest, t, "Cast u8x1 {s}", .{raw});
        if (sizedSigned(t)) {
            const up = try self.node(.none, t, "Shl {s} {d}", .{ raw, 64 - @as(u32, bits) });
            return self.node(dest, t, "ShrS {s} {d}", .{ up.text, 64 - @as(u32, bits) });
        }
        return self.node(dest, t, "BitAnd {s} {d}", .{ raw, (@as(u64, 1) << @intCast(bits)) - 1 });
    }

    fn truncate(self: *Lower, e: *const ast.Expr, name: []const u8, to: T, args: []*ast.Expr, dest: Dest) Error!Op {
        if (args.len != 1) return self.failD(e.pos, "a truncation takes one integer value:", name);
        var x = try self.expr(args[0], .none);
        const t = x.ty;
        if (!(t == .i64 or t == .u8 or isIntTy(t))) return self.failD(e.pos, "a truncation takes one integer value:", name);
        if (isIntTy(to)) self.sized = true;
        if (t != to) {
            if (to == .u8) return self.node(dest, to, "Cast u8x1 {s}", .{x.text});
            if (sizedBits(to) < 64) {
                if (t == .u8) x = try self.node(.none, .i64, "Cast {s}", .{x.text});
                return self.trim(x.text, to, dest);
            }
        }
        x.ty = to;
        return x;
    }

    fn wrapping(self: *Lower, e: *const ast.Expr, name: []const u8, op: []const u8, args: []*ast.Expr, dest: Dest) Error!Op {
        if (args.len != 2) return self.failD(e.pos, "a wrapping operation takes two values of one integer type:", name);
        var a = try self.expr(args[0], .none);
        const t = a.ty;
        var b = try self.expr(args[1], .none);
        if (!(b.ty == t and (t == .i64 or t == .u8 or isIntTy(t)))) try self.softD(e.pos, "a wrapping operation takes two values of one integer type:", name);
        if (t == .u8) {
            a = try self.node(.none, .i64, "Cast {s}", .{a.text});
            b = try self.node(.none, .i64, "Cast {s}", .{b.text});
        }
        const bits = sizedBits(t);
        if (bits < 64) {
            const r = try self.node(.none, t, "{s} {s} {s}", .{ op, a.text, b.text });
            return self.trim(r.text, t, dest);
        }
        return self.node(dest, t, "{s} {s} {s}", .{ op, a.text, b.text });
    }

    fn callExpr(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!Op {
        _ = &std.mem.eql;
        if (std.mem.startsWith(u8, name, "op_") or std.mem.startsWith(u8, name, "nd_") or std.mem.startsWith(u8, name, "st_") or std.mem.startsWith(u8, name, "un_"))
            return self.fail(e.pos, "raw node forms (`op_`, `nd_`, `st_`, `un_` calls) are not Rux: use the operator or the statement `op_Add`");
        if (parse.srMember(name) != null) return self.failD(e.pos, "`SysResult.Ok(..)` and `SysResult.Err(..)` are only returned, by a function with the result SysResult:", name);
        if (self.srCall(e) and self.sr_at != e) return self.failD(e.pos, "a SysResult must be bound by let or returned at once:", written(e));
        if (convTarget(name)) |to| return self.convert(e, to, name, args, dest);
        const ufi = self.fn_index.get(name);
        if (ufi == null) {
            if (self.f) |cf| if (cf.decl.tparam) |tp| if (std.mem.eql(u8, name, tp) or std.mem.eql(u8, name, "truncate_t")) return self.tconv(e, name, args, dest);
            if (std.mem.eql(u8, name, "size_of")) return self.sizeOf(e, args, dest);
            if (std.mem.eql(u8, name, "byte_at")) {
                const at = try self.gsByteAt(e, args);
                const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ self.gsSlot(), at.word.text });
                const a = try self.node(.none, .i64, "ShrU {s} {s}", .{ w.text, at.sh.?.text });
                const b = try self.node(.none, .i64, "BitAnd {s} {s}", .{ a.text, at.mk.?.text });
                return self.node(dest, .u8, "Cast u8x1 {s}", .{b.text});
            }
            if (self.traitOp(name)) |ko| return self.traitCall(e, ko, args, dest);
            if (truncTarget(name)) |to| return self.truncate(e, name, fromAst(to), args, dest);
            if (std.mem.eql(u8, name, "i64_sat")) return self.saturate(e, args, dest);
            if (wrapOp(name)) |op| return self.wrapping(e, name, op, args, dest);
        }
        // D-P6: a contract, and a pure fn, calls only pure fns; a builtin is not pure
        if (self.ctr > 0 or (self.f != null and self.f.?.decl.pure)) {
            if (ufi == null or !self.fns.items[ufi.?].decl.pure) try self.softD(e.pos, "a contract or a pure fn may call only a pure fn, not", name);
        }
        if (ufi == null) if (try self.ioCall(e, name, args, dest)) |op| return op;
        if (ufi) |fi| return self.userCall(e, &self.fns.items[fi], args, dest);
        for (self.externs.items) |x| if (std.mem.eql(u8, x.name, name)) return self.ffiCall(e, x, args, dest);
        const cn0 = self.cap_name;
        self.cap_name = name;
        const bop = try self.builtinCall(e, srSys(name), args, dest);
        self.cap_name = cn0;
        if (bop) |op| return op;
        return self.failD(e.pos, "unknown function", written(e));
    }

    fn anyNotOwned(self: *Lower) bool {
        for (self.f_rstate) |st| if (st != 0) return true;
        return false;
    }


    fn mat(self: *Lower, o: Op) Error!Op {
        if (o.text.len > 0 and o.text[0] == '$') return o;
        if (o.local) return self.node(.none, .i64, "Add {s} 0", .{o.text});
        return self.node(.none, .i64, "ConstI64 {s}", .{o.text});
    }

    fn callArgOp(self: *Lower, o: Op) Error!Op {
        if (o.text.len > 0 and (o.text[0] == '$' or o.text[0] == '%')) return o;
        return self.node(.none, .i64, "ConstI64 {s}", .{o.text});
    }

    fn matArg(self: *Lower, a: *const ast.Expr) Error!Op {
        const x = try self.expr(a, .none);
        if (x.ty != .i64) return self.fail(a.pos, "the argument has the wrong type");
        return self.mat(x);
    }

    fn chanByName(self: *Lower, e: *const ast.Expr) Error!Chan {
        if (e.data == .name) {
            for (self.chans.items) |c| if (std.mem.eql(u8, c.name, e.data.name)) return c;
            return self.failD(e.pos, "unknown channel", e.data.name);
        }
        return self.fail(e.pos, "expected a channel name in");
    }

    /// an Io builtin records the capability it uses (need_cap): only cap_final checks it, at the end
    fn needTaskIo(self: *Lower, e: *const ast.Expr, name: []const u8, diverge: bool) Error!void {
        _ = e;
        _ = name;
        self.cap_need |= Cap.TASK;
        if (diverge) self.cap_need |= Cap.DIVERGE;
    }

    /// `res_X` for the call X that a program wrote as res_X, else the name
    fn asWritten(self: *Lower, name: []const u8) []const u8 {
        if (self.cap_name) |c| if (parse.resSys(c)) |x| if (std.mem.eql(u8, x, name)) return c;
        return name;
    }

    fn needTask(self: *Lower, e: *const ast.Expr, name: []const u8, diverge: bool) Error!void {
        self.cap_need |= Cap.TASK;
        if (diverge) self.cap_need |= Cap.DIVERGE;
        if (self.cap_auto) return;
        if ((self.cap_mask & Cap.TASK) == 0 and self.opts.check) return self.failD(e.pos, "missing capability for", self.cap_name orelse name);
        if (diverge and (self.cap_mask & Cap.DIVERGE) == 0 and self.opts.check) return self.failD(e.pos, "missing capability DIVERGE for", self.asWritten(name));
    }

    fn concCall(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!?Op {
        const eq = std.mem.eql;
        const chan_ops = [_]struct { n: []const u8, op: []const u8, diverge: bool, has_val: bool }{
            .{ .n = "send", .op = "ChanSend", .diverge = true, .has_val = true },
            .{ .n = "try_send", .op = "ChanTrySend", .diverge = false, .has_val = true },
            .{ .n = "recv", .op = "ChanRecv", .diverge = true, .has_val = false },
            .{ .n = "try_recv", .op = "ChanTryRecv", .diverge = false, .has_val = false },
            .{ .n = "recv_val", .op = "ChanRecvVal", .diverge = false, .has_val = false },
            .{ .n = "close", .op = "ChanClose", .diverge = false, .has_val = false },
            .{ .n = "bind_eventfd", .op = "ChanBindEventfd", .diverge = false, .has_val = true },
        };
        for (chan_ops) |co| {
            if (!eq(u8, co.n, name)) continue;
            if (args.len > 0 and args[0].data == .name) for (self.chans.items) |*c| if (eq(u8, c.name, args[0].data.name)) {
                if (eq(u8, name, "send") or eq(u8, name, "try_send")) c.sent = true;
                if (eq(u8, name, "recv") or eq(u8, name, "try_recv")) c.recvd = true;
            };
            try self.needTask(e, name, co.diverge);
            const want: usize = if (co.has_val or eq(u8, name, "recv") or eq(u8, name, "try_recv")) 2 else 1;
            const min: usize = if (eq(u8, name, "recv") or eq(u8, name, "try_recv")) 1 else want;
            if (args.len < min or args.len > want) return self.failD(e.pos, "wrong number of arguments for", self.asWritten(name));
            const ch = try self.chanByName(args[0]);
            var b: []const u8 = "0";
            var opn = co.op;
            if (args.len == 2) {
                if (ch.region_ty != null) {
                    try self.rpOwn(args[1]);
                    const ri = try self.regionAny(args[1]);
                    const r = self.regions.items[ri];
                    if (eq(u8, name, "send")) {
                        try self.checkOwned(args[1].pos, r.name);
                        self.f_rstate[ri] = 2;
                    } else if (eq(u8, name, "recv")) {
                        self.f_rstate[ri] = 0;
                    }
                    const res = self.cap_name != null and parse.resSys(self.cap_name.?) != null;
                    if (res and !eq(u8, name, "send")) {
                        const recv = !eq(u8, name, "try_send");
                        if (recv) {
                            opn = if (eq(u8, name, "recv")) "ChanRecvRes" else "ChanTryRecvRes";
                        } else try self.checkOwned(args[1].pos, r.name);
                        self.f_rstate[ri] = 1;
                        self.sr_reg = .{ .ri = ri, .recv = recv, .pos = args[1].pos, .text = exprText(args[1]) };
                    }
                    b = try self.fmt("{d}", .{r.slot});
                } else {
                    const xv = try self.expr(args[1], .none);
                    if (xv.ty == .io) try self.softD(args[1].pos, "an Io cannot be sent through a channel:", exprText(args[1]));
                    if (xv.ty != .i64 and xv.ty != .io) return self.fail(args[1].pos, "the argument has the wrong type");
                    const v = try self.mat(xv);
                    b = v.text;
                }
            }
            return try self.node(dest, .i64, "{s} i64x1 a={d} b={s}", .{ opn, if (eq(u8, name, "recv_val")) 0 else ch.idx, b });
        }
        if (eq(u8, name, "spawn")) {
            try self.needTask(e, name, true);
            if (args.len < 1 or args.len > 2) return self.failD(e.pos, "wrong number of arguments for", self.asWritten(name));
            if (args[0].data != .name) return self.fail(args[0].pos, "expected a worker function name in");
            const fi = self.fn_index.get(args[0].data.name) orelse return self.failD(args[0].pos, "unknown function", args[0].data.name);
            const f = &self.fns.items[fi];
            if (f.decl.kind != .worker) try self.softD(args[0].pos, "spawn needs a `worker fn`:", f.name);
            if (self.hiddenSlot(fi) != null) try self.softD(args[0].pos, "a worker that reads cancellation can be started only by io_async or io_concurrent:", args[0].data.name);
            var b: []const u8 = "none";
            if (args.len == 2) b = (try self.matArg(args[1])).text;
            return try self.node(dest, .i64, "TaskSpawn i64x1 a={d} b={s} c=none", .{ f.id, b });
        }
        if (eq(u8, name, "join")) {
            try self.needTask(e, name, true);
            if (args.len != 1) return self.failD(e.pos, "wrong number of arguments for", name);
            const h = try self.matArg(args[0]);
            return try self.node(dest, .i64, "TaskJoin i64x1 a={s} b=0", .{h.text});
        }
        if (eq(u8, name, "task_self")) {
            try self.needTask(e, name, false);
            return try self.node(dest, .i64, "TaskSelf i64x1 a=0 b=0", .{});
        }
        if (eq(u8, name, "cpu_count")) {
            try self.needTask(e, name, false);
            return try self.node(dest, .i64, "SysCpuCount i64x1 a=0 b=0", .{});
        }
        return null;
    }

    fn nodePrefixed(self: *Lower, dest: Dest, comptime f: []const u8, args: anytype) Error!Op {
        const rhs = try self.fmt(f, args);
        var nm: []const u8 = undefined;
        switch (dest) {
            .label => |l| nm = try self.uniqueLabel(l),
            .local => |l| {
                try self.emitLine("node ${s} = {s}", .{ "tmp__", rhs });
                _ = l;
                return .{ .text = "", .ty = .i64 };
            },
            else => nm = try self.newTemp(),
        }
        try self.emitLine("node ${s} = {s}", .{ nm, rhs });
        return .{ .text = try self.fmt("${s}", .{nm}), .ty = .i64, .fresh = dest == .label };
    }

    fn netCall(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!?Op {
        const eq = std.mem.eql;
        const table = [_]struct { n: []const u8, op: []const u8, shape: []const u8 }{
            .{ .n = "sys_socket", .op = "SysSocket", .shape = "vvv" },
            .{ .n = "sys_setsockopt", .op = "SysSetsockopt", .shape = "vvv" },
            .{ .n = "sys_bind", .op = "SysBind", .shape = "vrvv" },
            .{ .n = "sys_listen", .op = "SysListen", .shape = "vv" },
            .{ .n = "sys_accept", .op = "SysAccept", .shape = "vrvv" },
            .{ .n = "sys_getsockname", .op = "SysGetsockname", .shape = "vrvv" },
            .{ .n = "sys_connect", .op = "SysConnect", .shape = "vrvv" },
            .{ .n = "sys_epoll_create", .op = "SysEpollCreate", .shape = "v" },
            .{ .n = "sys_eventfd", .op = "SysEventfd", .shape = "vv" },
        };
        // sys_accept(fd, flags): the address of the peer is not wanted
        if (eq(u8, name, "sys_accept") and args.len == 2) {
            try self.checkCap(e, name, Cap.NET, null);
            const fd = try self.matArg(args[0]);
            const fl = try self.matArg(args[1]);
            return try self.nodePrefixed(dest, "SysAccept i64x1 a={s} b=none c=none d={s}", .{ fd.text, fl.text });
        }
        for (table) |t| {
            if (!eq(u8, t.n, name)) continue;
            if (args.len != t.shape.len) return self.failD(e.pos, "wrong number of arguments for", self.cap_name orelse name);
            try self.checkCap(e, name, Cap.NET, null);
            var keys: std.ArrayList(u8) = .empty;
            var k: u8 = 'a';
            for (args, 0..) |a, i| {
                var piece: []const u8 = undefined;
                if (t.shape[i] == 'r') {
                    const r = try self.regionArg(a);
                    piece = try self.fmt("{d}", .{r.slot});
                } else piece = (try self.matArg(a)).text;
                try keys.print(self.alloc, " {c}={s}", .{ k, piece });
                k += 1;
            }
            if (eq(u8, name, "sys_epoll_create")) try keys.appendSlice(self.alloc, " b=0");
            return try self.nodePrefixed(dest, "{s} i64x1{s}", .{ t.op, keys.items });
        }
        if (eq(u8, name, "sys_sendto") or eq(u8, name, "sys_recvfrom")) {
            if (args.len != 4 and args.len != 7) return self.failD(e.pos, "wrong number of arguments for", self.cap_name orelse name);
            try self.checkCap(e, name, Cap.NET, null);
            const fd = try self.matArg(args[0]);
            const r = try self.regionArg(args[1]);
            const off = try self.matArg(args[2]);
            const len = try self.matArg(args[3]);
            if (args.len == 7) {
                const r2 = try self.regionArg(args[4]);
                const o2 = try self.matArg(args[5]);
                const l2 = try self.matArg(args[6]);
                _ = try self.nodePrefixed(.none, "CallArg i64x1 a={d} b={s} c={s}", .{ r2.slot, o2.text, l2.text });
            } else {
                _ = try self.nodePrefixed(.none, "CallArg i64x1 a=none b=none c=none", .{});
            }
            const op: []const u8 = if (eq(u8, name, "sys_sendto")) "SysSendTo" else "SysRecvFrom";
            return try self.nodePrefixed(dest, "{s} i64x1 a={s} b={d} c={s} d={s}", .{ op, fd.text, r.slot, off.text, len.text });
        }
        if (eq(u8, name, "sys_epoll_ctl")) {
            if (args.len != 5) return self.failD(e.pos, "wrong number of arguments for", self.cap_name orelse name);
            try self.checkCap(e, name, Cap.NET, null);
            const ep = try self.matArg(args[0]);
            const op = try self.matArg(args[1]);
            const fd = try self.matArg(args[2]);
            const ev = try self.matArg(args[3]);
            const data = try self.matArg(args[4]);
            _ = try self.nodePrefixed(.none, "CallArg i64x1 a={s} b={s}", .{ ev.text, data.text });
            return try self.nodePrefixed(dest, "SysEpollCtl i64x1 a={s} b={s} c={s}", .{ ep.text, op.text, fd.text });
        }
        if (eq(u8, name, "sys_epoll_wait")) {
            if (args.len != 5) return self.failD(e.pos, "wrong number of arguments for", self.cap_name orelse name);
            try self.checkCap(e, name, Cap.NET, null);
            const ep = try self.matArg(args[0]);
            const r = try self.regionArg(args[1]);
            const off = try self.matArg(args[2]);
            const mx = try self.matArg(args[3]);
            const to = try self.matArg(args[4]);
            _ = try self.nodePrefixed(.none, "CallArg i64x1 a={s} b={s}", .{ mx.text, to.text });
            return try self.nodePrefixed(dest, "SysEpollWait i64x1 a={s} b={d} c={s}", .{ ep.text, r.slot, off.text });
        }
        return null;
    }

    fn bufKind(name: []const u8) ?[]const u8 {
        if (std.mem.eql(u8, name, "ro")) return "ptr_ro";
        if (std.mem.eql(u8, name, "mut")) return "ptr_mut";
        if (std.mem.eql(u8, name, "nul")) return "ptr_nul";
        return null;
    }

    fn isLeased(self: *Lower, ri: usize) bool {
        for (self.leased.items) |l| if (l == ri) return true;
        return false;
    }

    fn ffiCall(self: *Lower, e: *const ast.Expr, x: Extern, args: []*ast.Expr, dest: Dest) Error!Op {
        if (args.len != x.params.len) return self.failD(e.pos, "wrong number of arguments for", x.name);
        if (self.cur_kind == .worker and !x.worker_safe) try self.softD(e.pos, "a worker function may call only `worker_safe` extern functions:", x.name);
        self.cap_need |= Cap.FFI;
        const Buf3 = struct { ri: usize, kind: []const u8, off: []const u8, len: []const u8, pos: Pos, is_mut: bool, off_op: Op, len_op: Op };
        var bufs: std.ArrayList(Buf3) = .empty;
        var vals: std.ArrayList([]const u8) = .empty;
        var val_ops: std.ArrayList(?Op) = .empty;
        var arg_texts: std.ArrayList(?usize) = .empty;
        for (args, 0..) |a, i| {
            const pk = x.params[i];
            if (std.mem.eql(u8, pk, "ro") or std.mem.eql(u8, pk, "mut") or std.mem.eql(u8, pk, "nul")) {
                if (a.data != .call or !std.mem.eql(u8, a.data.call.name, pk) or a.data.call.args.len != 3)
                    return self.failD(e.pos, "expected ro(...), mut(...) or nul(...) for this argument of", x.name);
                const ca = a.data.call.args;
                const ri = try self.regionAny(ca[0]);
                try self.checkOwned(ca[0].pos, self.regions.items[ri].name);
                // the offset and the length are materialized after every argument is lowered (a call may write the region)
                const off = try self.expr(ca[1], .none);
                const len = try self.expr(ca[2], .none);
                try arg_texts.append(self.alloc, bufs.items.len);
                try bufs.append(self.alloc, .{ .ri = ri, .kind = bufKind(pk).?, .off = "", .len = "", .pos = a.pos, .is_mut = std.mem.eql(u8, pk, "mut"), .off_op = off, .len_op = len });
                try vals.append(self.alloc, "");
                try val_ops.append(self.alloc, null);
            } else {
                const v = try self.expr(a, .none);
                const want: T = if (std.mem.eql(u8, pk, "f64")) .f64 else .i64;
                if (v.ty != want) return self.fail(a.pos, "the argument has the wrong type");
                try arg_texts.append(self.alloc, null);
                try vals.append(self.alloc, v.text);
                try val_ops.append(self.alloc, if (want == .f64) null else v);
            }
        }
        for (arg_texts.items, 0..) |bi, i| {
            if (bi) |k| {
                const b = &bufs.items[k];
                b.off = (try self.mat(b.off_op)).text;
                b.len = (try self.mat(b.len_op)).text;
            } else if (val_ops.items[i]) |v| vals.items[i] = (try self.mat(v)).text;
        }
        for (bufs.items) |b| {
            if (!b.is_mut) continue;
            for (bufs.items) |o| {
                if (!o.is_mut and o.ri == b.ri) try self.softD(b.pos, "a mut buffer must not overlap a leased or ro arena:", "mut");
            }
            if (self.isLeased(b.ri)) try self.softD(b.pos, "a mut buffer must not overlap a leased or ro arena:", "mut");
        }
        var made: std.ArrayList(usize) = .empty;
        for (bufs.items) |b| {
            if (b.is_mut) continue;
            if (self.isLeased(b.ri)) continue;
            var dup = false;
            for (made.items) |m| if (m == b.ri) {
                dup = true;
            };
            if (dup) continue;
            const r = self.regions.items[b.ri];
            _ = try self.node(.none, .i64, "RegionLease {s} a={d} b=0", .{ laneOf(r.ty), r.slot });
            try made.append(self.alloc, b.ri);
        }
        var final: std.ArrayList([]const u8) = .empty;
        for (arg_texts.items, 0..) |bi, i| {
            if (bi) |k| {
                const b = bufs.items[k];
                const op = try self.node(.none, .i64, "FfiBuf i64x1 a={d} b={s} c={s} d={s}", .{ self.regions.items[b.ri].slot, b.kind, b.off, b.len });
                try final.append(self.alloc, op.text);
            } else try final.append(self.alloc, vals.items[i]);
        }
        const none: []const u8 = "none";
        if (final.items.len > 3) {
            const a4 = final.items[3];
            const a5 = if (final.items.len > 4) final.items[4] else none;
            const a6 = if (final.items.len > 5) final.items[5] else none;
            _ = try self.node(.none, .i64, "CallArg i64x1 proof=1 a={s} b={s} c={s}", .{ a4, a5, a6 });
        }
        const b1 = if (final.items.len > 0) final.items[0] else none;
        const c1 = if (final.items.len > 1) final.items[1] else none;
        const d1 = if (final.items.len > 2) final.items[2] else none;
        const lane: []const u8 = if (x.ret == .f64) "f64x1" else "i64x1";
        const rt: T = if (x.ret == .void) .void else fromAst(x.ret);
        const res = try self.node(dest, rt, "FfiCall {s} a={d} b={s} c={s} d={s}", .{ lane, x.idx, b1, c1, d1 });
        for (made.items) |ri| {
            const r = self.regions.items[ri];
            try self.emitLine("_ = RegionEndLease {s} a={d} b=0", .{ laneOf(r.ty), r.slot });
        }
        return res;
    }

    fn valueIf(self: *Lower, e: *const ast.Expr, cond: *const ast.Expr, sig: []const u8, sig_pos: Pos, a: *const ast.Expr, b: *const ast.Expr, dest: Dest) Error!Op {
        _ = e;
        const ty: T = if (std.mem.eql(u8, sig, "i64")) .i64 else if (std.mem.eql(u8, sig, "f64")) .f64 else return self.fail(sig_pos, "@sig needs i64 or f64");
        const c = try self.condition(cond);
        try self.recHeal();
        const lab = self.newProofLabel();
        try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=block_sig target=0 lo=0 hi=0 witness={d}", .{ lab, @as(u32, if (ty == .i64) 33 else 17) }));
        try self.emitLine("If proof={d} {s}", .{ self.proofPos(lab), c.text });
        const av = try self.expr(a, .none);
        if (av.ty != ty) try self.softD(a.pos, "an arm of a value `if` does not have the @sig type", exprText(a));
        try self.emitLine("Else {s}", .{av.text});
        const bv = try self.expr(b, .none);
        if (bv.ty != ty) try self.softD(b.pos, "an arm of a value `if` does not have the @sig type", exprText(b));
        const lane: []const u8 = if (bv.ty == .f64) "f64x1 " else "";
        return self.node(dest, ty, "End {s}{s}", .{ lane, bv.text });
    }

    /// the text of the token of an argument, as the program wrote it
    fn argText(e: *const ast.Expr) []const u8 {
        return switch (e.data) {
            .int, .float => |t| t,
            .name => |t| origName(t),
            .call => written(e),
            .binary => |b| b.op,
            .index => |ix| origName(ix.base),
            else => "",
        };
    }

    fn exprText(e: *const ast.Expr) []const u8 {
        return switch (e.data) {
            .int, .float, .name => |t| t,
            else => "",
        };
    }

    fn callTable(self: *Lower, e: *const ast.Expr, table: []const u8, idx: *const ast.Expr, args: []*ast.Expr, dest: Dest) Error!Op {
        var tbl: ?FnTable = null;
        for (self.tables.items) |t| if (std.mem.eql(u8, t.name, table)) {
            tbl = t;
        };
        const t = tbl orelse return self.failD(e.pos, "unknown fntable", table);
        // vfy takes a call through a table with a function that is not earlier than this one as a call round a circle (rec.ft_edges)
        if (self.f) |cf| for (t.ids) |id| if (self.fns.items[id].id >= cf.id) self.need(Cap.DIVERGE);
        const sigf = self.fns.items[t.ids[0]];
        if (args.len != sigf.params.len) return self.failD(e.pos, "wrong number of arguments for", table);
        const iv = try self.expr(idx, .none);
        if (iv.ty != .i64) return self.fail(idx.pos, "the index of a call through a fntable must be i64:");
        var vals: [5]Op = undefined;
        for (args, 0..) |a, i| {
            const x = try self.expr(a, .none);
            if (x.ty != fromAst(sigf.params[i].ty)) return self.fail(a.pos, "the argument has the wrong type");
            vals[i + 1] = x;
        }
        vals[0] = iv;
        try self.recHeal();
        var ops: [5][]const u8 = undefined;
        for (0..args.len + 1) |i| ops[i] = (try self.callArgOp(vals[i])).text;
        const none: []const u8 = "none";
        if (args.len > 2) {
            const b4 = if (args.len > 3) ops[4] else none;
            _ = try self.node(.none, .i64, "CallArg i64x1 a={s} b={s}", .{ ops[3], b4 });
        }
        const b1 = if (args.len > 0) ops[1] else none;
        const c1 = if (args.len > 1) ops[2] else none;
        const rt = fromAst(sigf.ret);
        return self.node(dest, if (rt == .void) .void else rt, "CallIndirect table={d} idx={s} b={s} c={s}", .{ t.idx, ops[0], b1, c1 });
    }

    fn userCall(self: *Lower, e: *const ast.Expr, fi: *const FnInfo, args: []*ast.Expr, dest: Dest) Error!Op {
        if (fi.decl.tparam != null) return self.genCall(e, fi, args, dest);
        if (fi.decl.kind == .coro) {
            try self.softD(e.pos, "a coro fn is started only by io_coroutine:", fi.name);
            return self.lit("0", 0);
        }
        if (fi.decl.nr and self.stmt_call != e) try self.softD(e.pos, "a noreturn function has no value:", written(e));
        const dps = fi.decl.params;
        for (args) |x| try self.gsArgPath(x);
        if (args.len != dps.len) try self.softD(e.pos, "wrong number of arguments for", fi.name);
        try self.calls.append(self.alloc, .{ self.f.?.idx, fi.idx });
        var full = fi.full;
        if (hasRp(fi.decl)) {
            // under --no-check rux calls the function by its own name when a region argument is refused
            if (try self.rpTuple(fi.idx, args, true)) |regs| {
                full = try self.copyName(self.rpCopyOf(fi.idx, regs, false) orelse return self.failD(e.pos, "unknown function", fi.name));
            } else if (self.opts.check) return self.lit("0", 0);
        }
        if (self.anyNotOwned()) try self.softD(e.pos, "call while an arena is dropped or moved:", fi.name);
        var txt: std.ArrayList(u8) = .empty;
        var takes: std.ArrayList([2]usize) = .empty;
        var btakes: std.ArrayList([2]BVal) = .empty;
        var na: usize = 0;
        for (args, 0..) |a, i| {
            if (i < dps.len and dps[i].rp) continue;
            if (i < dps.len and dps[i].rec != null) if (self.bvals.get(@intFromPtr(&dps[i]))) |dbv| {
                try btakes.append(self.alloc, .{ try self.bvTake(a, dbv.name, false), dbv });
                continue;
            };
            if (i < dps.len and dps[i].rec != null) {
                const src = try self.recTake(a, self.structs.get(dps[i].rec.?).?, false);
                try takes.append(self.alloc, .{ src, self.rv_of.get(@intFromPtr(&dps[i])).? });
                continue;
            }
            if (i < dps.len and dps[i].gs != null) {
                const pr = (try self.poolArg(a)) orelse return self.failD(a.pos, "this argument is not an arena of the generic struct that the function takes:", argText(a));
                if (pr.g != (self.gsIndex(dps[i].gs.?) orelse pr.g)) return self.failD(a.pos, "this argument is not an arena of the generic struct that the function takes:", argText(a));
                if ((self.gnTarg(dps[i].gs_arg) orelse -1) != pr.targ) try self.softD(a.pos, "an argument has the wrong type in a call to", argText(a));
                if (na > 0) try txt.appendSlice(self.alloc, ", ");
                na += 1;
                try txt.appendSlice(self.alloc, (try self.gsBase(pr, 0)).text);
                continue;
            }
            if (a.data == .name and self.findRegion(a.data.name) != null and self.lookup(a.data.name) == null) {
                if (self.opts.check) return self.fail(a.pos, "an arena cannot be passed to a function");
                if (na > 0) try txt.appendSlice(self.alloc, ", ");
                na += 1;
                try txt.appendSlice(self.alloc, "0");
                continue;
            }
            const x = try self.expr(a, .none);
            if (i < dps.len and x.ty != fromAst(dps[i].ty) and self.opts.check) {
                var gsig = false;
                for (dps) |dp| if (dp.gs != null) {
                    gsig = true;
                };
                if (gsig) return self.failD(a.pos, "an argument has the wrong type in a call to", argText(a));
                return self.failD(e.pos, "an argument has the wrong type in a call to", written(e));
            }
            if (na > 0) try txt.appendSlice(self.alloc, ", ");
            na += 1;
            try txt.appendSlice(self.alloc, x.text);
        }
        for (takes.items) |t| try self.recShift(t[0], t[1]);
        for (btakes.items) |t| try self.bvCopy(t[0], t[1]);
        try self.recHeal();
        if (fi.decl.ret_rec != null and dest != .discard) return self.failD(e.pos, "expected a record value (a literal `NAME { f: e, .. }`, the name of a record value or a call that returns one):", fi.name);
        const rt = fromAst(fi.ret);
        return self.node(dest, if (rt == .void) .void else rt, "Call {s}{s}({s})", .{ laneOpt(rt), full, txt.items });
    }

    const SysShape = struct { name: []const u8, op: []const u8, shape: []const u8, mask: u32 };
    const sys_table = [_]SysShape{
        .{ .name = "sys_argc", .op = "SysArgc", .shape = "", .mask = 256 },
        .{ .name = "sys_argv", .op = "SysArgv", .shape = "vrvv", .mask = 256 },
        .{ .name = "sys_read", .op = "SysRead", .shape = "vrvv", .mask = 336 },
        .{ .name = "sys_write", .op = "SysWrite", .shape = "vrvv", .mask = 352 },
        .{ .name = "sys_close", .op = "SysClose", .shape = "v", .mask = 112 },
        .{ .name = "sys_exit", .op = "SysExit", .shape = "v", .mask = 256 },
        .{ .name = "sys_clock", .op = "SysClockGettime", .shape = "v", .mask = 128 },
    };

    fn capFor(self: *Lower, mask: u32, fd: ?i64) u32 {
        _ = self;
        if (fd) |f| {
            if (f >= 0 and f <= 2 and (mask & Cap.STDIO) != 0) return Cap.STDIO;
        }
        if (fd == null and (mask & Cap.STDIO) != 0 and (mask & ~Cap.STDIO) == 0) return Cap.STDIO;
        const low = mask & (~mask +% 1);
        return low;
    }

    fn checkCap(self: *Lower, e: *const ast.Expr, name: []const u8, mask: u32, fd: ?i64) Error!void {
        {
            self.cap_union |= mask;
            const single = (mask & (mask - 1)) == 0;
            const stdio_fd = fd != null and fd.? >= 0 and fd.? <= 2 and (mask & Cap.STDIO) != 0;
            if (single or stdio_fd or mask == Cap.STDIO) {
                self.cap_need |= if (stdio_fd) Cap.STDIO else mask;
            } else try self.cap_flex.append(self.alloc, mask);
            if (self.cap_auto) return;
        }
        if ((self.cap_mask & mask) == 0 and self.opts.check) return self.failD(e.pos, "missing capability for", self.cap_name orelse name);
    }

    fn builtinCall(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!?Op {
        const eq = std.mem.eql;
        for (sys_table) |s| {
            if (!eq(u8, s.name, name)) continue;
            if (args.len != s.shape.len) return self.failD(e.pos, "wrong number of arguments for", name);
            var fd: ?i64 = null;
            if (eq(u8, name, "sys_read") or eq(u8, name, "sys_write") or eq(u8, name, "sys_close")) {
                if (args[0].data == .int) fd = parseIntText(args[0].data.int);
            }
            var txt: std.ArrayList(u8) = .empty;
            for (args, 0..) |a, i| {
                var piece: []const u8 = undefined;
                if (s.shape[i] == 'r') {
                    const r = try self.regionArg(a);
                    piece = try self.fmt("{d}", .{r.slot});
                } else {
                    const x = try self.expr(a, .none);
                    if (x.ty != .i64) return self.fail(a.pos, "the argument has the wrong type");
                    piece = x.text;
                }
                try txt.append(self.alloc, ' ');
                try txt.appendSlice(self.alloc, piece);
            }
            // lower_builtin checks the capability after the arguments
            try self.checkCap(e, name, s.mask, fd);
            const op = s.op;
            if (eq(u8, name, "sys_close") and self.co_any) return try self.coroClose(txt.items);
            if (eq(u8, name, "sys_exit")) return try self.node(dest, .void, "{s}{s}", .{ op, txt.items });
            return try self.node(dest, .i64, "{s}{s}", .{ op, txt.items });
        }
        if (eq(u8, name, "sys_open_at") or eq(u8, name, "sys_stat") or eq(u8, name, "sys_fstat")) {
            const is_open = eq(u8, name, "sys_open_at");
            const is_stat = eq(u8, name, "sys_stat");
            const want: usize = if (is_open) 6 else if (is_stat) 7 else 3;
            if (args.len != want) return self.failD(e.pos, "wrong number of arguments for", name);
            var vals: [8]Op = undefined;
            var rslot: [2]i64 = .{ 0, 0 };
            var ri: usize = 0;
            const shape: []const u8 = if (is_open) "vrvvvv" else if (is_stat) "vrvvvrv" else "vrv";
            for (args, 0..) |a, i| {
                if (shape[i] == 'r') {
                    const r = try self.regionArg(a);
                    rslot[ri] = r.slot;
                    ri += 1;
                } else {
                    const x = try self.expr(a, .none);
                    if (x.ty != .i64) return self.fail(a.pos, "the argument has the wrong type");
                    vals[i] = x;
                }
            }
            try self.checkCap(e, name, if (is_open) 48 else 16, null);
            if (is_open) {
                const a0 = try self.mat(vals[0]);
                var ops: [4][]const u8 = undefined;
                const idxs = [4]usize{ 2, 3, 4, 5 };
                for (idxs, 0..) |ix, k| ops[k] = (try self.callArgOp(vals[ix])).text;
                _ = try self.node(.none, .i64, "CallArg {s} {s} {s} {s}", .{ ops[0], ops[1], ops[2], ops[3] });
                return try self.node(dest, .i64, "SysOpenAt a={s} b={d}", .{ a0.text, rslot[0] });
            }
            if (is_stat) {
                const a0 = try self.mat(vals[0]);
                const d0 = try self.mat(vals[6]);
                var ops: [3][]const u8 = undefined;
                const idxs = [3]usize{ 2, 3, 4 };
                for (idxs, 0..) |ix, k| ops[k] = (try self.callArgOp(vals[ix])).text;
                _ = try self.node(.none, .i64, "CallArg {s} {s} {s}", .{ ops[0], ops[1], ops[2] });
                return try self.node(dest, .i64, "SysStat a={s} b={d} c={d} d={s}", .{ a0.text, rslot[0], rslot[1], d0.text });
            }
            const a0 = try self.mat(vals[0]);
            const d0 = try self.mat(vals[2]);
            return try self.node(dest, .i64, "SysStat a={s} b=none c={d} d={s}", .{ a0.text, rslot[0], d0.text });
        }
        if (eq(u8, name, "len")) {
            if (args.len != 1) return self.failD(e.pos, "wrong number of arguments for", name);
            if (args[0].data == .name) {
                if (self.findGroup(args[0].data.name)) |g| return try self.node(dest, .i64, "ConstDataLen {d}", .{g.seg});
            }
            const r = try self.regionArg(args[0]);
            return try self.node(dest, .i64, "RegionLen {d}", .{r.slot});
        }
        if (eq(u8, name, "grow")) {
            if (args.len != 2) return self.failD(e.pos, "wrong number of arguments for", name);
            const r = try self.regionArg(args[0]);
            try self.fixedOp(e.pos, r, name);
            const n = try self.expr(args[1], .none);
            return try self.node(dest, .i64, "RegionGrow {d} {s}", .{ r.slot, n.text });
        }
        if (eq(u8, name, "free")) {
            if (args.len != 1) return self.failD(e.pos, "wrong number of arguments for", name);
            try self.rpOwn(args[0]);
            const r = try self.regionArg(args[0]);
            try self.fixedOp(e.pos, r, name);
            return try self.node(dest, .void, "RegionFree {d}", .{r.slot});
        }
        if (eq(u8, name, "drop")) {
            if (args.len != 1) return self.failD(e.pos, "wrong number of arguments for", name);
            try self.rpOwn(args[0]);
            const ri = try self.regionAny(args[0]);
            const r = self.regions.items[ri];
            try self.fixedOp(e.pos, r, name);
            if (!std.mem.eql(u8, r.lo_text, "0")) try self.softD(e.pos, "drop needs an arena with `min 0`:", "drop");
            try self.checkOwned(args[0].pos, r.name);
            try self.emitLine("RegionDrop {s} {d}", .{ laneOf(r.ty), r.slot });
            self.f_rstate[ri] = 1;
            return Op{ .text = "", .ty = .void };
        }
        if (eq(u8, name, "new")) {
            if (args.len != 2) return self.failD(e.pos, "wrong number of arguments for", name);
            try self.rpOwn(args[0]);
            const ri = try self.regionAny(args[0]);
            const r = self.regions.items[ri];
            try self.fixedOp(e.pos, r, name);
            const n = try self.expr(args[1], .none);
            if (n.ty != .i64) return self.fail(args[1].pos, "the argument has the wrong type");
            try self.emitLine("RegionNew {s} {d} {s}", .{ laneOf(r.ty), r.slot, n.text });
            self.f_rstate[ri] = 0;
            return Op{ .text = "", .ty = .void };
        }
        if (eq(u8, name, "move")) {
            if (args.len != 2) return self.failD(e.pos, "wrong number of arguments for", name);
            try self.rpOwn(args[0]);
            try self.rpOwn(args[1]);
            const si = try self.regionAny(args[0]);
            const di = try self.regionAny(args[1]);
            const sr = self.regions.items[si];
            const dr = self.regions.items[di];
            try self.fixedOp(e.pos, sr, name);
            try self.fixedOp(e.pos, dr, name);
            if (self.f_rstate[si] != 0) try self.softD(e.pos, "use of an arena that was dropped or moved:", "move");
            if (sr.ty != dr.ty) return self.failD(e.pos, "move between regions of different element types:", "move");
            if (self.f_rstate[di] == 0) try self.softD(e.pos, "the target of move is still owned:", "move");
            try self.emitLine("RegionMove {s} {d} {d}", .{ laneOf(sr.ty), sr.slot, dr.slot });
            self.f_rstate[si] = 2;
            self.f_rstate[di] = 0;
            return Op{ .text = "", .ty = .void };
        }
        if (self.cur_kind == .pipeline or self.cur_kind == .kernel) {
            if (try self.colCall(e, name, args, dest)) |op| return op;
        }
        if (try self.concCall(e, name, args, dest)) |op| return op;
        if (try self.netCall(e, name, args, dest)) |op| return op;
        const fl = [_]struct { n: []const u8, op: []const u8, argc: usize }{
            .{ .n = "sqrt", .op = "Sqrt", .argc = 1 },
            .{ .n = "floor", .op = "Floor", .argc = 1 },
            .{ .n = "ceil", .op = "Ceil", .argc = 1 },
            .{ .n = "abs", .op = "Abs", .argc = 1 },
            .{ .n = "ln", .op = "Ln", .argc = 1 },
            .{ .n = "exp", .op = "Exp", .argc = 1 },
            .{ .n = "min", .op = "Min", .argc = 2 },
            .{ .n = "max", .op = "Max", .argc = 2 },
            .{ .n = "fma", .op = "Fma", .argc = 3 },
        };
        for (fl) |f| {
            if (!eq(u8, f.n, name)) continue;
            if (!self.opts.target_any and self.cur_kind != .kernel and self.cur_kind != .pipeline)
                try self.softD(e.pos, "the x64 backend does not support this float builtin (use --target=any to lower it anyway):", name);
            if (args.len != f.argc) return self.failD(e.pos, "wrong number of arguments for", name);
            var txt: std.ArrayList(u8) = .empty;
            for (args) |a| {
                const x = try self.expr(a, .none);
                if (x.ty != .f64) return self.failD(e.pos, "this function takes f64 arguments:", name);
                try txt.append(self.alloc, ' ');
                try txt.appendSlice(self.alloc, x.text);
            }
            return try self.node(dest, .f64, "{s} f64x1{s}", .{ f.op, txt.items });
        }
        return null;
    }

    // ---------------------------------------------------------------- statements

    fn lowerBlock(self: *Lower, list: []const ast.Stmt) Error!void {
        const mark = self.f_next_slot;
        const pr0 = self.prot;
        try self.pushScope();
        for (list) |*s| try self.stmt(s);
        if (!self.f_unreach) try self.recHeal();
        if (self.prot != pr0) try self.softD(self.prot_pos, "io_protect and io_unprotect must pair within one block:", self.prot_name);
        try self.srCheck(self.f_scopes.items.len - 1, "a SysResult is neither matched nor returned before its scope ends:");
        try self.futCheck(self.f_scopes.items.len - 1, false);
        self.popScope(mark);
    }

    fn stmt(self: *Lower, s: *const ast.Stmt) Error!void {
        try self.comment(s.pos);
        if (self.sr_reg) |g| {
            const at = if (s.data == .if_ and s.data.if_.sr_arm != null) s.data.if_.cond.data.binary.a else null;
            if (at == null or at.?.data != .name or !std.mem.eql(u8, at.?.data.name, g.name))
                return self.failD(g.pos, "the statement after a receive or a `res_try_send` of a region must be the switch on its result:", g.text);
        }
        switch (s.data) {
            .let => |l| {
                if (self.rv_of.get(@intFromPtr(s))) |rg| return self.recLet(l.name, l.init, rg);
                if (self.bvals.get(@intFromPtr(s))) |bv| return self.bvLet(l.name, l.init, bv);
                try self.letStmt(l.name, l.init, l.ty, l.name_pos);
            },
            .var_ => |v| try self.varStmt(s, v.name, v.init, v.ty),
            .assign => |a| try self.assignStmt(s, a.op, a.lhs, a.rhs),
            .if_ => |i| try self.ifStmt(s.pos, i.cond, i.then, i.els, i.sr_arm),
            .while_ => |w| try self.whileStmt(s, w.cond, w.bound, w.label, w.body),
            .loop => |l| try self.loopStmt(s, l.bound, l.label, l.body),
            .break_ => |b| try self.jump(s, true, b.label, b.label_pos, b.cond),
            .continue_ => |b| try self.jump(s, false, b.label, b.label_pos, b.cond),
            .ret => |r| try self.retStmt(s, r, false),
            .expr => |e| try self.exprStmt(e),
            .switch_ => |sw| try self.switchStmt(s, sw.value, sw.arms, sw.els),
            .lease => |l| try self.leaseStmt(s, l.name, l.name_pos, l.body),
        }
    }

    // ---------------------------------------------------------------- tagged unions (enums with payloads)

    const UMember = struct { idx: usize, name: []const u8, args: []*ast.Expr, has_args: bool };

    /// the member that `E.m`, `E.m(..)`, `E_m` or `E_m(..)` names: of the union `want`, or of another enum
    fn unionMember(self: *Lower, e: *const ast.Expr) ?struct { en: []const u8, m: ?UMember, full: []const u8 } {
        var nm: []const u8 = undefined;
        var args: []*ast.Expr = &.{};
        var has = false;
        switch (e.data) {
            .name => |n| nm = n,
            .call => |c| {
                nm = c.name;
                args = c.args;
                has = true;
            },
            else => return null,
        }
        const d = std.mem.indexOfScalar(u8, nm, '.') orelse std.mem.indexOfScalar(u8, nm, '_') orelse return null;
        const en = nm[0..d];
        const mn = nm[d + 1 ..];
        const full = self.fmt("{s}_{s}", .{ en, mn }) catch return null;
        for (self.enum_order.items) |it| if (std.mem.eql(u8, it.data.enum_.name, en)) {
            for (it.data.enum_.members, 0..) |m, i| if (std.mem.eql(u8, m, mn)) return .{ .en = en, .m = .{ .idx = i, .name = m, .args = args, .has_args = has }, .full = full };
            return .{ .en = en, .m = null, .full = full };
        };
        return null;
    }

    fn unionArity(self: *Lower, en: []const u8, i: usize) usize {
        const it = self.unions.get(en) orelse return 0;
        return it.data.enum_.arity[i];
    }

    /// the first word of element i: an index past the end becomes -1 (`BitOr i (CmpLtU i len - 1)`), so it faults
    fn unionBase(self: *Lower, r: Region, idx: *const ast.Expr) Error!Op {
        const i = try self.expr(idx, .none);
        if (i.ty != .i64) return self.fail(idx.pos, "an index must be i64");
        const c = try self.node(.none, .bool, "CmpLtU {s} {d}", .{ i.text, r.ulen });
        const t = try self.node(.none, .i64, "Cast {s}", .{c.text});
        const m = try self.node(.none, .i64, "Sub {s} 1", .{t.text});
        const o = try self.node(.none, .i64, "BitOr {s} {s}", .{ i.text, m.text });
        return self.node(.none, .i64, "Mul {s} {d}", .{ o.text, r.ustride });
    }

    /// `R[i] = E.m(a, ..)`: the tag, then the payload words
    fn unionStore(self: *Lower, r: Region, idx: *const ast.Expr, rhs: *const ast.Expr) Error!void {
        try self.checkOwned(rhs.pos, r.name);
        const um = self.unionMember(rhs) orelse return self.failD(rhs.pos, "a union arena is used only in `switch R[i]` and in `R[i] = NAME.m(..)`, not here:", origName(r.name));
        const m = um.m orelse return self.failD(rhs.pos, "unknown enum member", um.full);
        if (!std.mem.eql(u8, um.en, r.uni.?)) return self.failD(rhs.pos, "a union value is a member of the arena's enum:", um.full);
        const n = self.unionArity(um.en, m.idx);
        if (m.args.len != n) {
            if (self.opts.check) return self.failD(rhs.pos, "a union value has one expression per payload value of its member", um.full);
            _ = try self.unionBase(r, idx);
            return;
        }
        const b = try self.unionBase(r, idx);
        try self.emitLine("RegionStore i64x1 {d} {s} {d}", .{ r.slot, b.text, m.idx });
        for (m.args, 0..) |a, k| {
            const ad = try self.node(.none, .i64, "Add {s} {d}", .{ b.text, k + 1 });
            const v = try self.expr(a, .none);
            if (v.ty != .i64) if (self.opts.check) return self.fail(a.pos, "the type of the value differs from the arena element type");
            try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ r.slot, ad.text, v.text });
        }
    }

    /// `switch R[i] { E.m(a, b) => {..} }`: a br_table on the tag; an arm binds the payload words to its names
    fn unionSwitch(self: *Lower, s: *const ast.Stmt, r: Region, idx: *const ast.Expr, arms: []const ast.Stmt.Arm, els: ?[]const ast.Stmt) Error!void {
        try self.checkOwned(idx.pos, r.name);
        const b = try self.unionBase(r, idx);
        const tag = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ r.slot, b.text });
        self.depth += 1;
        defer self.depth -= 1;
        const en = r.uni.?;
        const count = self.unions.get(en).?.data.enum_.members.len;
        const k = arms.len;
        var mems = try self.alloc.alloc(UMember, k);
        var cvs = try self.alloc.alloc(i64, k);
        for (arms, 0..) |a, i| {
            const um = self.unionMember(a.value) orelse return self.failD(a.pos, "an arm of a switch on a union must name a member of that union's enum", "case");
            if (!std.mem.eql(u8, um.en, en)) if (self.opts.check) return self.failD(a.pos, "an arm of a switch on a union must name a member of that union's enum", um.full);
            const m = um.m orelse return self.failD(a.pos, "unknown enum member", um.full);
            const n = self.unionArity(en, m.idx);
            var all_names = true;
            for (m.args) |x| if (x.data != .name) {
                all_names = false;
            };
            // under --no-check rux binds the names that the arm gives
            const names_ok = all_names and (m.args.len == n or !self.opts.check);
            if (!names_ok) return self.failD(a.pos, "a payload pattern needs one name per payload value of the member", um.full);
            for (mems[0..i]) |o| if (o.idx == m.idx) try self.softD(a.pos, "this switch case appears twice; found", um.full);
            mems[i] = m;
            cvs[i] = if (std.mem.eql(u8, um.en, en)) @intCast(m.idx) else -1;
        }
        _ = s;
        for (0..k + 2) |_| {
            try self.emitLine("Block", .{});
            try self.f_frames.append(self.alloc, .{ .kind = .block, .id = 0 });
        }
        const tidx = self.n_brtable_idx;
        self.n_brtable_idx += 1;
        var line: std.ArrayList(u8) = .empty;
        try line.print(self.alloc, "br_table {d} default={d} targets=", .{ tidx, k });
        // the table covers the tags of the arms, lo..hi, as for any switch (rx/low3.rux lower_switch)
        // (an arm of another enum, kept under --no-check, has the case value -1)
        _ = count;
        var lo: i64 = 1000000;
        var hi: i64 = 0;
        for (cvs) |cv| {
            lo = @min(lo, cv);
            hi = @max(hi, cv);
        }
        var c = lo;
        while (c <= hi) : (c += 1) {
            var tgt: usize = k;
            for (cvs, 0..) |cv, ai| if (cv == c) {
                tgt = ai;
            };
            if (c > lo) try line.append(self.alloc, ',');
            try line.print(self.alloc, "{d}", .{tgt});
        }
        try self.hdr_body.append(self.alloc, line.items);
        self.n_brtable += 1;
        var sel = tag;
        if (lo > 0) {
            const lc = try self.node(.none, .i64, "ConstI64 {d}", .{lo});
            sel = try self.node(.none, .i64, "Sub {s} {s}", .{ tag.text, lc.text });
        }
        try self.emitLine("_ = BrTable {s} {d}", .{ sel.text, tidx });
        try self.emitLine("End", .{});
        _ = self.f_frames.pop();
        var ai: usize = 0;
        while (ai <= k) : (ai += 1) {
            const body: []const ast.Stmt = if (ai < k) arms[ai].body else (els orelse &.{});
            self.f_unreach = false;
            const mark = self.f_next_slot;
            try self.pushScope();
            if (ai < k) for (mems[ai].args, 0..) |x, j| {
                const ad = try self.node(.none, .i64, "Add {s} {d}", .{ b.text, j + 1 });
                const v = try self.node(.{ .label = x.data.name }, .i64, "RegionLoad i64x1 {d} {s}", .{ r.slot, ad.text });
                try self.bind(.{ .name = x.data.name, .kind = .label, .op = v, .is_let = true });
            };
            try self.lowerBlock(body);
            self.popScope(mark);
            if (ai < k and !blockDiverges(body)) try self.emitLine("Br {d}", .{k - ai});
            try self.emitLine("End", .{});
            _ = self.f_frames.pop();
        }
        self.f_unreach = false;
    }

    fn switchStmt(self: *Lower, s: *const ast.Stmt, value: *const ast.Expr, arms: []const ast.Stmt.Arm, els: ?[]const ast.Stmt) Error!void {
        if (value.data == .index and value.data.index.field == null) if (self.findRegion(value.data.index.base)) |r| if (r.uni != null)
            return self.unionSwitch(s, r, value.data.index.idx, arms, els);
        const v = try self.expr(value, .none);
        try self.recHeal();
        const rm0 = self.f_rmv;
        var rm_acc: u64 = 0;
        var all_un = true;
        self.depth += 1;
        defer self.depth -= 1;
        if (v.ty != .i64) return self.failD(value.pos, "a switch needs an i64 value:", "switch");
        if (arms.len == 0) return self.failD(s.pos, "a switch needs at least one case:", "switch");
        var vals = try self.alloc.alloc(i64, arms.len);
        var lo: i64 = std.math.maxInt(i64);
        var hi: i64 = -1;
        for (arms, 0..) |a, i| {
            const cv = (try self.constValue(a.value)) orelse return self.failD(a.pos, "a switch case must be a non-negative integer or an enum member; found", "case");
            if (cv < 0) return self.failD(a.pos, "a switch case must be a non-negative integer or an enum member; found", try self.fmt("{d}", .{cv}));
            for (vals[0..i]) |o| if (o == cv) try self.softD(a.pos, "this switch case appears twice; found", try self.fmt("{d}", .{cv}));
            vals[i] = cv;
            lo = @min(lo, cv);
            hi = @max(hi, cv);
        }
        if (hi - lo > 255) try self.softD(s.pos, "the cases of this switch are too far apart (at most 256 values from the lowest to the highest case):", "switch");
        const k = arms.len;
        const base_frames = self.f_frames.items.len;
        var i: usize = 0;
        while (i < k + 2) : (i += 1) {
            try self.emitLine("Block", .{});
            try self.f_frames.append(self.alloc, .{ .kind = .block, .id = 0 });
        }
        var sel = v;
        if (lo != 0) {
            const c = try self.node(.none, .i64, "ConstI64 {d}", .{lo});
            sel = try self.node(.none, .i64, "Sub {s} {s}", .{ v.text, c.text });
        }
        const tidx = self.n_brtable_idx;
        self.n_brtable_idx += 1;
        var line: std.ArrayList(u8) = .empty;
        try line.print(self.alloc, "br_table {d} default={d} targets=", .{ tidx, k });
        var c: i64 = lo;
        while (c <= hi) : (c += 1) {
            var tgt: usize = k;
            for (vals, 0..) |cv, ai| if (cv == c) {
                tgt = ai;
            };
            if (c > lo) try line.append(self.alloc, ',');
            try line.print(self.alloc, "{d}", .{tgt});
        }
        try self.hdr_body.append(self.alloc, line.items);
        self.n_brtable += 1;
        try self.emitLine("_ = BrTable {s} {d}", .{ sel.text, tidx });
        try self.emitLine("End", .{});
        _ = self.f_frames.pop();
        const entry = try self.alloc.dupe(u8, self.f_rstate);
        var states: std.ArrayList([]u8) = .empty;
        var ai: usize = 0;
        while (ai <= k) : (ai += 1) {
            @memcpy(self.f_rstate, entry);
            const body: []const ast.Stmt = if (ai < k) arms[ai].body else (els orelse &.{});
            self.f_rmv = rm0;
            self.f_unreach = false;
            try self.lowerBlock(body);
            if (!self.f_unreach) {
                rm_acc |= self.f_rmv;
                all_un = false;
            }
            if (!blockDiverges(body)) {
                try states.append(self.alloc, try self.alloc.dupe(u8, self.f_rstate));
            }
            if (ai < k and !blockDiverges(body)) {
                try self.emitLine("Br {d}", .{k - ai});
            }
            try self.emitLine("End", .{});
            _ = self.f_frames.pop();
        }
        if (states.items.len > 0) {
            for (states.items[1..]) |st| if (!std.mem.eql(u8, st, states.items[0])) try self.soft(s.pos, "the arms of this switch leave regions in different states (dropped or moved)");
            @memcpy(self.f_rstate, states.items[0]);
        }
        self.f_rmv = if (all_un) rm0 else rm_acc;
        self.f_unreach = all_un;
        _ = base_frames;
    }

    fn fixedIdx(self: *Lower, r: Region, idx: *const ast.Expr) Error!void {
        if (!r.fixed) return;
        const v = literalValue(idx) orelse return;
        if (v < 0 or v >= r.hi) if (self.opts.check) return self.fail(idx.pos, try self.fmt("index {d} is past the end of the array `{s}` (length {d})", .{ v, origName(r.name), r.hi }));
    }

    fn fixedOp(self: *Lower, at: Pos, r: Region, name: []const u8) Error!void {
        if (r.uni != null) try self.softD(at, "a union arena takes no arena operation", name);
        if (r.fcomp != null) try self.softD(at, "an arena of records with an f64 array field takes no new, grow, free, move, drop, lease, send or receive:", name);
        if (r.fixed) try self.softD(at, "a fixed array cannot be grown, freed, moved, dropped or leased", name);
    }

    fn leaseStmt(self: *Lower, s: *const ast.Stmt, name: []const u8, npos: Pos, body: []const ast.Stmt) Error!void {
        self.depth += 1;
        defer self.depth -= 1;
        const ri = self.regionIndex(name) orelse return self.failD(npos, "expected an arena name in `lease`:", name);
        try self.checkOwned(npos, name);
        if (self.isLeased(ri)) return self.failD(npos, "the arena is already leased:", name);
        const r = self.regions.items[ri];
        try self.fixedOp(s.pos, r, "lease");
        _ = try self.node(.none, .i64, "RegionLease {s} a={d} b=0", .{ laneOf(r.ty), r.slot });
        try self.leased.append(self.alloc, ri);
        const skipped0 = self.skipped_jumps;
        const loops_at = self.f_loops.items.len;
        try self.lease_at.append(self.alloc, loops_at);
        defer _ = self.lease_at.pop();
        const saved = self.lease_loops;
        self.lease_loops = loops_at;
        try self.lowerBlock(body);
        self.lease_loops = saved;
        _ = self.leased.pop();
        if (!blockDiverges(body) or self.skipped_jumps != skipped0) try self.emitLine("_ = RegionEndLease {s} a={d} b=0", .{ laneOf(r.ty), r.slot });
    }

    fn exprStmt(self: *Lower, e: *const ast.Expr) Error!void {
        switch (e.data) {
            .call => |c| {
                const op = try self.callStmt(e, c.name, c.args);
                _ = op;
            },
            else => return self.fail(e.pos, "this expression statement has no effect"),
        }
    }

    fn callStmt(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr) Error!void {
        self.stmt_call = e;
        const dd: Dest = if (self.cur_kind == .kernel and std.mem.eql(u8, name, "store_col")) .none else .discard;
        _ = try self.callExpr(e, name, args, dd);
    }

    /// a `let` or `var` with a declared type: a sized type (or a sized value) must match it exactly
    fn declCheck(self: *Lower, want: ?ast.Ty, got: T, name: []const u8, at: Pos) Error!void {
        const w = want orelse return;
        const gx = if (toAst(got)) |g| g.ext() else false;
        if ((w.ext() or gx) and fromAst(w) != got) try self.softD(at, "the value does not have the declared type of", name);
    }

    fn letStmt(self: *Lower, name: []const u8, ie: *const ast.Expr, want: ?ast.Ty, npos: Pos) Error!void {
        if (!std.mem.eql(u8, name, "_") and self.srCall(ie)) {
            self.sr_at = ie;
            if (want != null) return self.failD(npos, "SysResult is only the result type of a function:", name);
            const x = try self.expr(ie, .{ .label = name });
            try self.bind(.{ .name = name, .kind = .label, .op = .{ .text = x.text, .ty = .i64, .lit = null, .lane = x.lane }, .is_let = true, .sr = .{ .depth = self.depth, .pos = npos } });
            if (self.sr_reg != null) self.sr_reg.?.name = name;
            return;
        }
        if (std.mem.eql(u8, name, "_")) {
            if (ie.data != .call) return self.fail(ie.pos, "this expression has no effect");
            try self.callStmt(ie, ie.data.call.name, ie.data.call.args);
            return;
        }
        if (want) |w| if (w == .u8 or w.sizedInt()) {
            _ = try self.sizedLiteral(ie, fromAst(w), npos, name);
        };
        if (ie.data == .name) if (try self.poolArg(ie)) |_| return self.failD(npos, "an arena of a generic struct is only passed to a function, not bound to a name:", name);
        const x = try self.expr(ie, .{ .label = name });
        if (x.ty == .void) return self.fail(ie.pos, "this expression has no value");
        try self.declCheck(want, x.ty, name, npos);
        if (x.ty == .future or x.ty == .cfuture or x.ty == .group or x.ty == .coro) {
            try self.bind(.{ .name = name, .kind = .label, .op = .{ .text = x.text, .ty = x.ty, .lit = null }, .is_let = true, .fut = .{ .depth = self.depth, .pos = npos, .worker = self.io_fn, .coro = if (x.ty == .coro) self.co_fn else null } });
            return;
        }
        if (x.fresh) {
            try self.bind(.{ .name = name, .kind = .label, .op = .{ .text = x.text, .ty = x.ty, .lit = null, .lane = x.lane }, .is_let = true, .io_kind = if (x.ty == .io) self.io_kind else 0 });
            return;
        }
        if (x.local) {
            const copy = try self.node(.{ .label = name }, x.ty, "Add {s} 0", .{x.text});
            try self.bind(.{ .name = name, .kind = .label, .op = copy, .is_let = true });
            return;
        }
        try self.bind(.{ .name = name, .kind = .alias, .op = x, .is_let = true });
    }

    fn varStmt(self: *Lower, s: *const ast.Stmt, name: []const u8, ini: ?*const ast.Expr, want: ?ast.Ty) Error!void {
        if (self.f_next_slot >= 64) try self.soft(s.data.var_.name_pos, "too many local variables in scope (64 at most)");
        const slot = self.f_next_slot;
        self.f_next_slot += 1;
        const alias = try self.uniqueLocal(name);
        var ty: T = .i64;
        if (ini) |ie| {
            try self.emitLine("local %{s} = {d}", .{ alias, slot });
            const x = try self.expr(ie, .{ .local = alias });
            if (x.ty == .void) return self.fail(ie.pos, "this expression has no value");
            if (x.ty == .bool) return self.fail(ie.pos, "only an i64 variable can be copied by `let`");
            try self.declCheck(want, x.ty, name, s.data.var_.name_pos);
            ty = x.ty;
            if (!x.fresh) try self.emitLine("%{s} = {s}", .{ alias, x.text });
        } else {
            try self.emitLine("local %{s} = {d}", .{ alias, slot });
        }
        try self.bind(.{ .name = name, .kind = .local, .op = .{ .text = try self.fmt("%{s}", .{alias}), .ty = ty, .local = true }, .is_let = false });
    }

    fn assignStmt(self: *Lower, s: *const ast.Stmt, opx: []const u8, lhs: *const ast.Expr, rhs: *const ast.Expr) Error!void {
        const compound = opx.len > 1;
        const bop = if (compound) opx[0 .. opx.len - 1] else "";
        switch (lhs.data) {
            .name => |n| {
                if (std.mem.indexOfScalar(u8, n, '.')) |d| if (self.lookup(n[0..d])) |rb| if (rb.rec_rg != null) return self.recAssign(rb, n, lhs.pos, compound, bop, lhs, rhs, s.data.assign.op_pos);
                if (std.mem.indexOfScalar(u8, n, '.')) |d| if (self.poolRef(n[0..d])) |pr| return self.gsWrite(pr, n, lhs.pos, null, null, lhs.pos, compound, bop, lhs, rhs, s.data.assign.op_pos);
                if (try self.bvAt(n, lhs.pos)) |b| return self.bWrite(b, null, n, lhs.pos, compound, bop, lhs, rhs, s.data.assign.op_pos);
                if (self.lookup(n)) |rb| if (rb.rec_rg != null) {
                    try self.softD(lhs.pos, "a record value cannot be assigned, bind it with a new `let`:", n);
                    return;
                };
                const b = self.lookup(n) orelse return self.failD(lhs.pos, "undefined variable", n);
                if (b.is_let or b.kind == .alias or b.kind == .label) {
                    try self.softD(lhs.pos, "cannot assign to a `let` binding", n);
                    _ = try self.expr(rhs, .none);
                    return;
                }
                const target = b.op;
                const alias = target.text[1..];
                if (compound) {
                    const rv = try self.expr(rhs, .none);
                    const cur = Op{ .text = target.text, .ty = target.ty, .local = true };
                    _ = try self.binaryOp(lhs, bop, cur, rv, .{ .local = alias });
                } else {
                    const x = try self.expr(rhs, .{ .local = alias });
                    if (x.ty != target.ty) try self.soft(rhs.pos, "the types of the variable and the value differ");
                    if (!x.fresh) try self.emitLine("{s} = {s}", .{ target.text, x.text });
                }
            },
            .index => |ix| {
                if (std.mem.indexOfScalar(u8, ix.base, '.')) |d| if (self.poolRef(ix.base[0..d])) |pr| return self.gsWrite(pr, ix.base, ix.base_pos, ix.idx, ix.field, ix.field_pos, compound, bop, lhs, rhs, s.data.assign.op_pos);
                if (std.mem.indexOfScalar(u8, ix.base, '.')) |d| if (self.lookup(ix.base[0..d])) |rb| if (rb.rec_rg != null) {
                    const at = try self.recElemAddr(rb, ix.base, ix.base_pos, ix.idx);
                    var v: Op = undefined;
                    if (compound) {
                        const cur = try self.fieldLoad(at, .none);
                        const rv = try self.expr(rhs, .none);
                        v = try self.binaryOp(lhs, bop, cur, rv, .none);
                    } else v = try self.expr(rhs, .none);
                    if (v.ty != fieldTy(at)) if (self.opts.check) return self.fail(s.data.assign.op_pos, "the type of the element differs from the type of the array field");
                    try self.fieldStore(at, v);
                    return;
                };
                if (self.boundPool(ix.base) != null) return self.bWrite((try self.bRegionAt(lhs)).?, ix.elem, origName(ix.base), ix.field_pos, compound, bop, lhs, rhs, s.data.assign.op_pos);
                if (try self.bvAt(ix.base, ix.base_pos)) |b| return self.bWrite(b, ix.idx, ix.base, ix.base_pos, compound, bop, lhs, rhs, s.data.assign.op_pos);
                if (ix.field != null) {
                    const at = try self.fieldAddr(lhs);
                    var v: Op = undefined;
                    if (compound) {
                        const cur = try self.fieldLoad(at, .none);
                        const rv = try self.expr(rhs, .none);
                        v = try self.binaryOp(lhs, bop, cur, rv, .none);
                    } else v = try self.expr(rhs, .none);
                    try self.fieldStore(at, v);
                    return;
                }
                const r = self.findRegion(ix.base) orelse {
                    if (!self.opts.check) return;
                    return self.fail(lhs.pos, "only an arena can be indexed");
                };
                if (r.uni != null and !compound) return self.unionStore(r, ix.idx, rhs);
                try self.checkOwned(lhs.pos, ix.base);
                if (self.isLeased(self.regionIndex(ix.base).?)) try self.softD(lhs.pos, "write to a leased arena:", ix.base);
                try self.fixedIdx(r, ix.idx);
                const i = try self.expr(ix.idx, .none);
                if (i.ty != .i64) return self.fail(ix.idx.pos, "an index must be i64");
                var lab: usize = 0;
                if (ix.bound) |bn| {
                    if (bn > 1000000) try self.softBound(ix.bound_pos, bn);
                    lab = self.newProofLabel();
                    try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=region_index_in_bounds target={d} lo=0 hi={d} witness=0", .{ lab, r.slot, bn }));
                }
                var v: Op = undefined;
                if (compound) {
                    const cur = try self.node(.none, fromAst(r.ty), "RegionLoad {s} {d} {s}", .{ laneOf(r.ty), r.slot, i.text });
                    const rv = try self.expr(rhs, .none);
                    v = try self.binaryOp(lhs, bop, cur, rv, .none);
                } else {
                    v = try self.expr(rhs, .none);
                }
                if (v.ty != fromAst(r.ty)) if (self.opts.check) return self.fail(rhs.pos, "the type of the value differs from the arena element type");
                if (ix.bound != null) {
                    try self.emitLine("RegionStore {s} {d} {s} {s} proof={d}", .{ laneOf(r.ty), r.slot, i.text, v.text, self.proofPos(lab) });
                } else try self.emitLine("RegionStore {s} {d} {s} {s}", .{ laneOf(r.ty), r.slot, i.text, v.text });
            },
            .call => |c| {
                if (std.mem.eql(u8, c.name, "byte_at") and !self.fn_index.contains(c.name)) {
                    if (compound) return self.failD(s.data.assign.op_pos, "an element of a generic struct is written with `=`:", bop);
                    const at = try self.gsByteAt(lhs, c.args);
                    var v = try self.expr(rhs, .none);
                    if (v.ty != .u8) try self.soft(s.data.assign.op_pos, "the types of the variable and the value differ");
                    v = try self.node(.none, .i64, "Cast {s}", .{v.text});
                    return self.gsPut(at, v);
                }
                return self.fail(lhs.pos, "cannot assign to this expression");
            },
            else => return self.fail(lhs.pos, "cannot assign to this expression"),
        }
    }

    fn binaryOp(self: *Lower, at: *const ast.Expr, op: []const u8, a: Op, b: Op, dest: Dest) Error!Op {
        return self.binaryOps(at, op, a, b, dest);
    }

    fn condition(self: *Lower, e: *const ast.Expr) Error!Op {
        const c = try self.expr(e, .none);
        if (c.ty != .bool) return self.fail(e.pos, "a condition must be a bool");
        return c;
    }

    fn blockDiverges(list: []const ast.Stmt) bool {
        if (list.len == 0) return false;
        return switch (list[list.len - 1].data) {
            .ret => true,
            .break_ => |b| b.cond == null,
            .continue_ => |b| b.cond == null,
            else => false,
        };
    }

    /// at the start of an arm of the switch that settles the state of a region: gone: it is dropped in this arm, else owned
    fn srRegion(self: *Lower, ri: usize, gone: bool) Error!void {
        self.f_rstate[ri] = @intFromBool(gone);
        const r = self.regions.items[ri];
        if (gone) try self.emitLine("RegionDrop {s} {d}", .{ laneOf(r.ty), r.slot });
    }

    fn ifStmt(self: *Lower, pos: Pos, cond: *const ast.Expr, then: []const ast.Stmt, els: ?[]const ast.Stmt, sr_arm: ?Pos) Error!void {
        const pnd = self.sr_reg;
        self.sr_reg = null;
        if (sr_arm != null) try self.srTake(cond.data.binary.a);
        const c = try self.condition(cond);
        try self.recHeal();
        const rm0 = self.f_rmv;
        const mv0 = self.f_moved;
        try self.emitLine("If {s}", .{c.text});
        try self.f_frames.append(self.alloc, .{ .kind = .iff, .id = 0 });
        const entry = try self.alloc.dupe(u8, self.f_rstate);
        self.depth += 1;
        defer self.depth -= 1;
        self.f_unreach = false;
        if (pnd) |g| try self.srRegion(g.ri, g.recv);
        try self.lowerBlock(then);
        if (pnd != null) try self.srGone(then);
        const un1 = self.f_unreach;
        const m1 = self.f_moved;
        const rm1 = if (un1) rm0 else self.f_rmv;
        self.f_rmv = rm0;
        self.f_moved = mv0;
        self.f_unreach = false;
        if (sr_arm) |at| try self.srErrArm(then, at);
        const s1 = try self.alloc.dupe(u8, self.f_rstate);
        var s2 = entry;
        if (els) |e| {
            @memcpy(self.f_rstate, entry);
            try self.emitLine("Else", .{});
            if (pnd) |g| try self.srRegion(g.ri, !g.recv);
            try self.lowerBlock(e);
            if (pnd != null) try self.srGone(e);
            s2 = try self.alloc.dupe(u8, self.f_rstate);
        }
        _ = self.f_frames.pop();
        try self.emitLine("End", .{});
        const un2 = self.f_unreach;
        if (un2) self.f_rmv = rm1 else self.f_rmv |= rm1;
        if (un2) self.f_moved = m1;
        self.f_unreach = un1 and un2;
        // an arm that ends the program does not come to the end of the switch with its state of the region
        const d1 = blockDiverges(then) or (pnd != null and un1);
        const d2 = if (els) |e| blockDiverges(e) or (pnd != null and un2) else false;
        if (d1 and !d2) {
            @memcpy(self.f_rstate, s2);
        } else if (d2 and !d1) {
            @memcpy(self.f_rstate, s1);
        } else if (!std.mem.eql(u8, s1, s2)) {
            try self.soft(pos, "the branches of this if leave regions in different states (dropped or moved)");
        } else @memcpy(self.f_rstate, s1);
    }

    fn proofPos(self: *Lower, lab: usize) usize {
        return lab + self.n_data + self.n_calltable + self.n_brtable + @intFromBool(self.gn_use);
    }

    fn newProofLabel(self: *Lower) usize {
        const l = self.label_counter;
        self.label_counter += 1;
        return l;
    }

    fn loopHead(self: *Lower, s: *const ast.Stmt, bound: ?u64, bound_pos: Pos, label: ?[]const u8) Error!void {
        _ = bound_pos;
        const bp: Pos = switch (s.data) {
            .while_ => |w| w.bound_pos,
            .loop => |l| l.bound_pos,
            else => s.pos,
        };
        if (bound) |b| if (b > 1000000) try self.softBound(bp, b);
        try self.emitLine("Block", .{});
        const bidx = self.f_frames.items.len;
        try self.f_frames.append(self.alloc, .{ .kind = .block, .id = self.f_next_loop_id });
        if (bound) |b| {
            const lab = self.newProofLabel();
            const posn = self.proofPos(lab);
            try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=loop_bound target=0 lo=0 hi={d} witness=0", .{ lab, b }));
            try self.emitLine("Loop proof={d}", .{posn});
        } else {
            self.f_has_loop_nobound = true;
            try self.emitLine("Loop", .{});
        }
        const lidx = self.f_frames.items.len;
        try self.f_frames.append(self.alloc, .{ .kind = .loop, .id = self.f_next_loop_id });
        try self.f_loops.append(self.alloc, .{ .label = label, .id = self.f_next_loop_id, .block_idx = bidx, .loop_idx = lidx, .depth_lease = 0, .depth = self.depth });
        self.f_next_loop_id += 1;
        self.depth += 2;
    }

    fn loopTail(self: *Lower) !void {
        self.depth -= 2;
        try self.emitLine("Br 0", .{});
        try self.emitLine("End", .{});
        try self.emitLine("End", .{});
        _ = self.f_frames.pop();
        _ = self.f_frames.pop();
        _ = self.f_loops.pop();
    }

    fn checkBound(self: *Lower, s: *const ast.Stmt, bound: ?u64) Error!void {
        if (bound == null) {
            self.cap_need |= Cap.DIVERGE;
            if (self.cap_auto) {
            } else if ((self.cap_mask & Cap.DIVERGE) == 0 and self.opts.check) return self.fail(s.pos, "a loop needs `@bound(N)` or `cap DIVERGE`");
        }
    }

    fn whileStmt(self: *Lower, s: *const ast.Stmt, cond: *const ast.Expr, bound: ?u64, label: ?[]const u8, body: []const ast.Stmt) Error!void {
        try self.checkBound(s, bound);
        try self.recHeal();
        const rm0 = self.f_rmv;
        defer {
            self.f_rmv = rm0;
            self.f_unreach = false;
        }
        try self.loopHead(s, bound, s.pos, label);
        if (s.data.while_.inv) |inv| try self.ckClause(inv, 3);
        const c = try self.condition(cond);
        const stop = try self.node(.none, .bool, "MaskNot {s}", .{c.text});
        try self.emitLine("BrIf {s} 1", .{stop.text});
        const entry = try self.alloc.dupe(u8, self.f_rstate);
        try self.lowerBlock(body);
        if (!std.mem.eql(u8, entry, self.f_rstate)) try self.soft(s.pos, "this loop changes the dropped or moved regions on each pass");
        try self.loopTail();
    }

    fn loopStmt(self: *Lower, s: *const ast.Stmt, bound: ?u64, label: ?[]const u8, body: []const ast.Stmt) Error!void {
        try self.checkBound(s, bound);
        try self.recHeal();
        const rm0 = self.f_rmv;
        defer {
            self.f_rmv = rm0;
            self.f_unreach = false;
        }
        try self.loopHead(s, bound, s.pos, label);
        if (s.data.loop.inv) |inv| try self.ckClause(inv, 3);
        const entry = try self.alloc.dupe(u8, self.f_rstate);
        try self.lowerBlock(body);
        if (!std.mem.eql(u8, entry, self.f_rstate)) try self.soft(s.pos, "this loop changes the dropped or moved regions on each pass");
        try self.loopTail();
    }

    fn jump(self: *Lower, s: *const ast.Stmt, is_break: bool, label: ?[]const u8, label_pos: Pos, cond: ?*const ast.Expr) Error!void {
        if (self.f_loops.items.len == 0) {
            try self.softD(s.pos, "this is not inside a loop:", if (is_break) "break" else "continue");
            self.skipped_jumps += 1;
            return;
        }
        var target: LoopInfo = self.f_loops.items[self.f_loops.items.len - 1];
        if (label) |l| {
            var found = false;
            var i = self.f_loops.items.len;
            while (i > 0) {
                i -= 1;
                if (self.f_loops.items[i].label) |ll| {
                    if (std.mem.eql(u8, ll, l)) {
                        target = self.f_loops.items[i];
                        found = true;
                        break;
                    }
                }
            }
            if (!found) {
                try self.softD(label_pos, "no enclosing loop has the label", l);
                self.skipped_jumps += 1;
                return;
            }
        }
        for (self.f_scopes.items) |sc| for (sc.items) |b| if (b.sr) |x| if (!x.taken and x.depth > target.depth)
            return self.failD(x.pos, "a SysResult is neither matched nor returned before this jump:", b.name);
        for (self.f_scopes.items) |sc| for (sc.items) |b| if (b.fut) |x| if (!x.done and x.depth > target.depth)
            try self.softD(x.pos, "a future is neither awaited nor cancelled before this jump:", b.name);
        // a jump out of lease blocks ends their leases first (innermost first)
        var out_from: usize = self.leased.items.len;
        if (self.leased.items.len > 0) {
            var idx: usize = 0;
            for (self.f_loops.items, 0..) |l, i| if (l.id == target.id) {
                idx = i;
            };
            while (out_from > 0 and self.lease_at.items[out_from - 1] > idx) out_from -= 1;
            if (out_from < self.leased.items.len and (self.cur_kind == .kernel or self.cur_kind == .coro))
                try self.softD(s.pos, "cannot leave a lease block with", if (is_break) "break" else "continue");
        }
        const top = self.f_frames.items.len - 1;
        const depth = top - (if (is_break) target.block_idx else target.loop_idx);
        if (cond) |c| {
            const cv = try self.condition(c);
            try self.recHeal();
            if (out_from < self.leased.items.len) {
                try self.emitLine("If {s}", .{cv.text});
                try self.endLeases(out_from);
                try self.emitLine("Br {d}", .{depth + 1});
                try self.emitLine("End", .{});
            } else try self.emitLine("BrIf {s} {d}", .{ cv.text, depth });
        } else {
            try self.recHeal();
            try self.endLeases(out_from);
            try self.emitLine("Br {d}", .{depth});
            self.f_unreach = true;
        }
    }

    /// `RegionEndLease` for the open leases from index `from` on, innermost first
    fn endLeases(self: *Lower, from: usize) Error!void {
        var i = self.leased.items.len;
        while (i > from) {
            i -= 1;
            const r = self.regions.items[self.leased.items[i]];
            try self.emitLine("_ = RegionEndLease {s} a={d} b=0", .{ laneOf(r.ty), r.slot });
        }
    }

    fn retStmt(self: *Lower, s: *const ast.Stmt, r: ?*const ast.Expr, is_last: bool) Error!void {
        if (self.co_rec != null) return self.coroRet(s, r);
        const f = self.f.?;
        if (self.leased.items.len > 0 and self.cur_kind == .kernel) try self.softD(s.pos, "cannot leave a lease block with", "return");
        const rt = fromAst(f.ret);
        const kw: []const u8 = if (is_last) "End" else "Return";
        if (self.prot > 0) try self.softD(self.prot_pos, "io_protect is not ended before this return:", self.prot_name);
        if (self.anyNotOwned() and f.decl.effects == null and !f.decl.effects_none) try self.soft(s.pos, "an arena is dropped or moved when the function returns");
        defer self.f_unreach = true;
        if (f.decl.ret_rec != null) if (self.bvals.get(@intFromPtr(f.decl))) |rbv| {
            const e = r orelse return self.fail(s.pos, "expected a record value (a literal `NAME { f: e, .. }`, the name of a record value or a call that returns one):");
            try self.bvInto(rbv, e, true);
            try self.endLeases(0);
            try self.emitLine("{s}", .{kw});
            return;
        };
        if (f.decl.ret_rec != null) {
            const e = r orelse return self.fail(s.pos, "expected a record value (a literal `NAME { f: e, .. }`, the name of a record value or a call that returns one):");
            try self.recInto(self.rv_of.get(@intFromPtr(f.decl)).?, e, true);
            try self.recHeal();
            try self.endLeases(0);
            try self.emitLine("{s}", .{kw});
            return;
        }
        if (r) |e| {
            if (f.decl.sr) {
                if (e.sr == 1 or e.sr == 2) {} else if (self.srCall(e)) {
                    self.sr_at = e;
                } else if (e.data == .name and self.lookup(e.data.name) != null and self.lookup(e.data.name).?.sr != null) {
                    try self.srTake(e);
                    @constCast(e).sr = 3;
                } else return self.failD(s.pos, "a function with the result SysResult returns `SysResult.Ok(..)`, `SysResult.Err(..)` or a SysResult:", "return");
            } else if (e.sr == 1 or e.sr == 2) return self.failD(s.pos, "`SysResult.Ok(..)` and `SysResult.Err(..)` are only returned, by a function with the result SysResult:", "return");
            const v = try self.expr(e, .none);
            try self.srCheckAll("a SysResult is neither matched nor returned before this return:");
            for (0..self.f_scopes.items.len) |i| try self.futCheck(i, true);
            if (rt == .void) try self.soft(s.pos, "the returned value does not have the return type of the function");
            if (v.ty != rt) try self.soft(e.pos, "the returned value does not have the return type of the function");
            if (e.sr == 1 or e.sr == 2) try self.srSign(v, e.sr);
            // D-M16: each ensures is checked before the return; `result` is the returned operand
            if (f.decl.ensures.len > 0) {
                self.res = v;
                for (f.decl.ensures) |c| try self.ckClause(c, 2);
            }
            try self.recHeal();
            try self.endLeases(0);
            try self.emitLine("{s} {s}{s}", .{ kw, laneOpt(rt), v.text });
        } else {
            try self.srCheckAll("a SysResult is neither matched nor returned before this return:");
            for (0..self.f_scopes.items.len) |i| try self.futCheck(i, true);
            if (rt != .void) try self.soft(s.pos, "the returned value does not have the return type of the function");
            try self.recHeal();
            try self.endLeases(0);
            try self.emitLine("{s}", .{kw});
        }
    }

    // ---------------------------------------------------------------- functions

    fn lowerFn(self: *Lower, fi: *const FnInfo) Error!void {
        const d = fi.decl;
        self.resetFn();
        self.f = fi;
        self.cur_kind = d.kind;
        self.f_rstate = try self.alloc.alloc(u8, self.regions.items.len);
        @memset(self.f_rstate, 0);
        self.f_has_loop_nobound = false;
        try self.comment(d.pos);
        self.len_cache = .empty;
        if (d.kind == .coro) return self.lowerCoroFn(fi);
        if (d.kind == .pipeline) {
            self.pipeline = true;
            try self.pushScope();
            for (d.attrs) |at| {
                if (std.mem.eql(u8, at.name, "fg") and at.args.len > 0) self.fg = parseIntText(at.args[0]) orelse 1;
                if (std.mem.eql(u8, at.name, "pol") and at.args.len > 0) self.pol = at.args[0];
            }
            for (d.body) |*st| {
                if (st.data == .ret) {
                    try self.comment(st.pos);
                    const v = try self.expr(st.data.ret.?, .none);
                    try self.emitLine("output {s}", .{v.text});
                } else try self.stmt(st);
            }
            return;
        }
        const lane: []const u8 = laneOpt(fromAst(d.ret));
        if (d.kind == .entry) {
            try self.emitLine("$entry__ = Func {s}{s}", .{ lane, fi.full });
        } else {
            try self.emitLine("Func {s}{s}", .{ lane, fi.full });
        }
        try self.pushScope();
        var pi: usize = 0;
        for (d.params) |*p| {
            if (p.rp) continue;
            if (p.rec != null) {
                if (self.bvals.get(@intFromPtr(p))) |bv| {
                    try self.bind(.{ .name = p.name, .kind = .param, .op = .{ .text = "", .ty = .i64 }, .is_let = true, .bv = bv });
                    continue;
                }
                try self.bind(.{ .name = p.name, .kind = .param, .op = .{ .text = "", .ty = .i64 }, .is_let = true, .rec_rg = self.rv_of.get(@intFromPtr(p)).? });
                continue;
            }
            var pool: ?[2]i64 = null;
            if (p.gs) |gn| {
                const g = self.gsIndex(gn) orelse return self.failD(p.pos, "unknown type", gn);
                const ta: i64 = if (d.tparam != null and std.mem.eql(u8, p.gs_arg, d.tparam.?)) 63 else self.gnTarg(p.gs_arg) orelse return self.failD(p.gs_arg_pos, "unknown type", p.gs_arg);
                pool = .{ @intCast(g), ta };
            }
            try self.bind(.{ .name = p.name, .kind = .param, .op = .{ .text = try self.fmt("%{d}", .{pi}), .ty = fromAst(p.ty), .local = true }, .is_let = false, .pool = pool });
            pi += 1;
        }
        if (d.tparam != null) {
            self.f_desc = try self.fmt("%{d}", .{pi});
            pi += 1;
        }
        self.f_next_slot = pi;
        if (d.kind == .kernel and (d.requires.len > 0 or d.ensures.len > 0)) return self.failD(d.name_pos, "a contract is not supported in a kernel fn:", d.name);
        // D-M16: each requires is checked on entry, before the body (a proved program proves them instead)
        if (!self.opts.proved) for (d.requires) |c| try self.ckClause(c, 1);
        const n = d.body.len;
        var ended = false;
        for (d.body, 0..) |*s, i| {
            if (i + 1 == n and s.data == .ret) {
                try self.comment(s.pos);
                try self.retStmt(s, s.data.ret, true);
                ended = true;
            } else try self.stmt(s);
        }
        if (!ended) {
            try self.srCheckAll("a SysResult is neither matched nor returned before its scope ends:");
            for (0..self.f_scopes.items.len) |i| try self.futCheck(i, false);
            if (self.prot > 0) try self.softD(self.prot_pos, "io_protect is not ended before the end of the worker fn:", self.prot_name);
            if (self.diverges(d.body)) {
                if (d.ret != .void and (d.ret == .i64 or d.ret.sizedInt())) {
                    try self.emitLine("End {s} 0", .{std.mem.trimEnd(u8, laneOpt(fromAst(d.ret)), " ")});
                    try self.emitLine("", .{});
                    return;
                }
            } else if (d.nr) try self.softD(d.name_pos, "a noreturn function must end in sys_exit, a call of a noreturn function or an empty loop:", d.name);
            if (d.ret != .void or d.ret_rec != null) {
                if (self.opts.check) return self.fail(d.end_pos, "a function with a result must end with `return`");
                try self.emitLine("End 0", .{});
                try self.emitLine("", .{});
                return;
            }
            if (self.anyNotOwned() and d.effects == null and !d.effects_none) try self.soft(d.end_pos, "an arena is dropped or moved when the function ends");
            if (!self.f_unreach) try self.recHeal();
            try self.emitLine("End", .{});
        }
        try self.emitLine("", .{});
    }

    // ---------------------------------------------------------------- structs

    fn scalarName(t: []const u8) bool {
        return std.mem.eql(u8, t, "i64") or std.mem.eql(u8, t, "u8") or std.mem.eql(u8, t, "bool") or std.mem.eql(u8, t, "f64");
    }

    /// a bound struct cannot contain itself; the plain structs it holds are laid out
    fn boundCycle(self: *Lower, name: []const u8) Error!void {
        if (self.bound_done.contains(name)) return;
        const st = self.struct_items.get(name).?.data.struct_;
        try self.struct_open.put(self.alloc, name, {});
        for (st.fields) |f| {
            if (f.arr != null or !self.struct_items.contains(f.ty)) continue;
            if (self.struct_open.contains(f.ty)) return self.failD(f.ty_pos, "a struct cannot contain itself, directly or through another struct:", f.ty);
            if (self.isBound(f.ty)) try self.boundCycle(f.ty) else _ = try self.layoutStruct(f.ty);
        }
        _ = self.struct_open.remove(name);
        try self.bound_done.put(self.alloc, name, {});
    }

    /// the layout of a struct; a struct that a field names is laid out first (its record line comes first)
    fn layoutStruct(self: *Lower, name: []const u8) Error!*Layout {
        if (self.structs.get(name)) |l| return l;
        const it = self.struct_items.get(name).?;
        const st = it.data.struct_;
        try self.struct_open.put(self.alloc, name, {});
        for (st.fields) |f| {
            if (f.arr != null or !self.struct_items.contains(f.ty)) continue;
            if (self.struct_open.contains(f.ty)) return self.failD(f.ty_pos, "a struct cannot contain itself, directly or through another struct:", f.ty);
            _ = try self.layoutStruct(f.ty);
        }
        var fields: std.ArrayList(SField) = .empty;
        var cells: u64 = 0;
        var fw: u64 = 0;
        var hasarr = false;
        var line: Buf = .{ .alloc = self.alloc };
        try line.print("record {s} {{ ", .{if (st.rec_name.len > 0) st.rec_name else name});
        var first = true;
        for (st.fields) |f| {
            var sf: SField = .{ .name = f.name, .ty = f.ty, .arr = f.arr, .sub = null, .cell = cells, .fcell = fw };
            if (f.arr) |n| {
                hasarr = true;
                if (std.mem.eql(u8, f.ty, "f64")) fw += n else if (std.mem.eql(u8, f.ty, "i64")) cells += n else cells += (n + 7) >> 3;
                if (!first) try line.str(", ");
                try line.print("{s}: {s}*{d}", .{ f.name, f.ty, n });
                first = false;
            } else if (self.structs.get(f.ty)) |sub| {
                sf.sub = sub;
                if (sub.fwords > 0) hasarr = true;
                for (sub.fields) |x| try self.flatLine(&line, &first, f.name, x);
                cells += sub.cells;
                fw += sub.fwords;
            } else if (scalarName(f.ty)) {
                cells += 1;
                if (!first) try line.str(", ");
                try line.print("{s}: {s}", .{ f.name, f.ty });
                first = false;
            } else return self.failD(f.ty_pos, "a field is i64, u8, bool, f64, an array of these or a struct, not:", f.ty);
            try fields.append(self.alloc, sf);
        }
        if (cells == 0 and hasarr) cells = 1;
        try line.str(" }");
        const lay = try self.alloc.create(Layout);
        lay.* = .{ .name = name, .fields = fields.items, .cells = cells, .fwords = fw };
        try self.structs.put(self.alloc, name, lay);
        _ = self.struct_open.remove(name);
        try self.records.put(self.alloc, name, {});
        try self.const_lines.append(self.alloc, line.list.items);
        return lay;
    }

    /// a nested field in the record line: its name joined to the names of the fields around it with `_`
    fn flatLine(self: *Lower, line: *Buf, first: *bool, prefix: []const u8, f: SField) Error!void {
        const n = try self.fmt("{s}_{s}", .{ prefix, f.name });
        if (f.sub) |sub| {
            for (sub.fields) |x| try self.flatLine(line, first, n, x);
            return;
        }
        if (!first.*) try line.str(", ");
        first.* = false;
        if (f.arr) |k| try line.print("{s}: {s}*{d}", .{ n, f.ty, k }) else try line.print("{s}: {s}", .{ n, f.ty });
    }

    const FieldKind = enum { scalar, i64s, f64s, bytes };
    const FieldAt = struct { slot: i64, kind: FieldKind, ty: []const u8, addr: Op, shift: []const u8 = "" };

    /// the address of `r[i].path` or `r[i].path[j]` in the region of structs r
    /// `R[i].f` is read as a path into a region of structs only when R was declared above (the parser decides)
    fn declaredAbove(self: *Lower, name: []const u8, decl: Pos, fpos: Pos) Error!void {
        if (!std.mem.eql(u8, origName(name), name) and !std.mem.startsWith(u8, name, "m0_")) return;
        const fi = self.f orelse return;
        if (fi.decl.file.len != 0) return;
        if (decl.line > fpos.line or (decl.line == fpos.line and decl.col > fpos.col))
            return self.fail(.{ .line = fpos.line, .col = fpos.col - 1 }, "the element is not a record: the arena does not hold records");
    }

    fn fieldAddr(self: *Lower, e: *const ast.Expr) Error!FieldAt {
        const ix = e.data.index;
        const r = self.findRegion(ix.base) orelse return self.fail(e.pos, "only an arena can be indexed");
        if (r.rec != null) try self.declaredAbove(r.name, r.pos, ix.field_pos);
        const lay = r.rec orelse return self.failD(ix.field_pos, "no such field in the record:", ix.field.?);
        try self.checkOwned(e.pos, ix.base);
        var cur = lay;
        var off: u64 = 0;
        var foff: u64 = 0;
        var rest = ix.field.?;
        var f: SField = undefined;
        while (true) {
            const d = std.mem.indexOfScalar(u8, rest, '.');
            const part = if (d) |x| rest[0..x] else rest;
            var found: ?SField = null;
            for (cur.fields) |x| if (std.mem.eql(u8, x.name, part)) {
                found = x;
            };
            f = found orelse return self.failD(ix.field_pos, "no such field in the record:", part);
            off += f.cell;
            foff += f.fcell;
            if (d) |x| {
                cur = f.sub orelse return self.failD(ix.field_pos, "no such field in the record:", rest[x + 1 ..]);
                rest = rest[x + 1 ..];
            } else break;
        }
        if (f.sub != null) return self.failD(ix.field_pos, "a struct field is read or written one scalar field at a time:", ix.field.?);
        if ((f.arr != null) != (ix.elem != null)) return self.failD(ix.field_pos, "an array field is read or written one element at a time, `f[i]`:", ix.field.?);
        if (f.arr != null and self.ctr > 0) return self.failD(ix.field_pos, "an element of this array field is not read in a contract:", ix.field.?);
        if (f.arr != null and std.mem.eql(u8, f.ty, "f64")) {
            const d = self.f.?.decl;
            if (d.pure or d.kind != .plain and d.kind != .entry or d.effects != null or d.effects_none)
                return self.failD(e.pos, "an f64 array field of an arena is used only by ordinary functions without an `effects` clause:", ix.base);
        }
        const i = try self.expr(ix.idx, .none);
        if (i.ty != .i64) return self.fail(ix.idx.pos, "an index must be i64");
        const isf = f.arr != null and std.mem.eql(u8, f.ty, "f64");
        const stride = if (isf) lay.fwords else lay.cells;
        const slot = if (isf) self.regions.items[r.fcomp.?].slot else r.slot;
        const m = try self.node(.none, .i64, "Mul {s} {d}", .{ i.text, stride });
        const a = try self.node(.none, .i64, "Add {s} {d}", .{ m.text, if (isf) foff else off });
        const n = f.arr orelse return .{ .slot = slot, .kind = .scalar, .ty = f.ty, .addr = a };
        const ej = ix.elem.?;
        const j = try self.expr(ej, .none);
        if (j.ty != .i64) return self.fail(ej.pos, "an index must be i64");
        const bytes = std.mem.eql(u8, f.ty, "u8") or std.mem.eql(u8, f.ty, "bool");
        if (j.lit) |jv| {
            if (jv < 0 or jv >= @as(i64, @intCast(n))) {
                if (self.opts.check) return self.fail(ej.pos, try self.fmt("index {d} is past the end of the array `{s}` (length {d})", .{ jv, f.name, n }));
                try self.oobCheck(j.text, n);
            }
            if (bytes) {
                const ad = try self.node(.none, .i64, "Add {s} {d}", .{ a.text, jv >> 3 });
                return .{ .slot = slot, .kind = .bytes, .ty = f.ty, .addr = ad, .shift = try self.fmt("{d}", .{(jv & 7) * 8}) };
            }
        } else {
            const c = try self.node(.none, .bool, "CmpLtU {s} {d}", .{ j.text, n });
            const nc = try self.node(.none, .bool, "MaskNot {s}", .{c.text});
            try self.emitLine("If {s}", .{nc.text});
            try self.emitLine("_ = FailExit", .{});
            try self.emitLine("End", .{});
            if (bytes) {
                const lo = try self.node(.none, .i64, "BitAnd {s} 7", .{j.text});
                const sh = try self.node(.none, .i64, "Shl {s} 3", .{lo.text});
                const w = try self.node(.none, .i64, "ShrU {s} 3", .{j.text});
                const ad = try self.node(.none, .i64, "Add {s} {s}", .{ a.text, w.text });
                return .{ .slot = slot, .kind = .bytes, .ty = f.ty, .addr = ad, .shift = sh.text };
            }
        }
        const ad = try self.node(.none, .i64, "Add {s} {s}", .{ a.text, j.text });
        return .{ .slot = slot, .kind = if (isf) .f64s else .i64s, .ty = f.ty, .addr = ad };
    }

    fn fieldLoad(self: *Lower, at: FieldAt, dest: Dest) Error!Op {
        switch (at.kind) {
            .scalar, .i64s => return self.node(dest, .i64, "RegionLoad i64x1 {d} {s}", .{ at.slot, at.addr.text }),
            .f64s => return self.node(dest, .f64, "RegionLoad f64x1 {d} {s}", .{ at.slot, at.addr.text }),
            .bytes => {
                const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ at.slot, at.addr.text });
                const x = try self.node(.none, .i64, "ShrU {s} {s}", .{ w.text, at.shift });
                const y = try self.node(.none, .i64, "BitAnd {s} 255", .{x.text});
                if (std.mem.eql(u8, at.ty, "u8")) return self.node(dest, .u8, "Cast u8x1 {s}", .{y.text});
                return self.node(dest, .bool, "CmpLt 0 {s}", .{y.text});
            },
        }
    }

    fn fieldStore(self: *Lower, at: FieldAt, v: Op) Error!void {
        switch (at.kind) {
            .scalar, .i64s => try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ at.slot, at.addr.text, v.text }),
            .f64s => try self.emitLine("RegionStore f64x1 {d} {s} {s}", .{ at.slot, at.addr.text, v.text }),
            .bytes => {
                const c = try self.node(.none, .i64, "Cast {s}", .{v.text});
                const d = try self.node(.none, .i64, "BitAnd {s} 255", .{c.text});
                const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ at.slot, at.addr.text });
                const m = try self.node(.none, .i64, "Shl 255 {s}", .{at.shift});
                const nm = try self.node(.none, .i64, "BitXor {s} -1", .{m.text});
                const k = try self.node(.none, .i64, "BitAnd {s} {s}", .{ w.text, nm.text });
                const sh = try self.node(.none, .i64, "Shl {s} {s}", .{ d.text, at.shift });
                const o = try self.node(.none, .i64, "BitOr {s} {s}", .{ k.text, sh.text });
                try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ at.slot, at.addr.text, o.text });
            },
        }
    }

    // ---------------------------------------------------------------- the Io model (rux-io.md, rux-io-v2.md)

    /// a future or group of the scope that is not consumed: at the end of its scope, or at a return
    fn futCheck(self: *Lower, scope: usize, ret: bool) Error!void {
        for (self.f_scopes.items[scope].items) |b| if (b.fut) |x| if (!x.done) {
            if (b.op.ty == .group) {
                try self.softD(x.pos, "a group is not awaited before its scope ends:", b.name);
            } else if (ret) {
                try self.softD(x.pos, "a future is neither awaited nor cancelled before this return:", b.name);
            } else try self.softD(x.pos, "a future is neither awaited nor cancelled before its scope ends:", b.name);
        };
    }

    fn ioBad(self: *Lower) Op {
        return self.noValue();
    }

    /// `ConstI64 0; ConstI64 1; BitAnd io 1; CmpEq .. 0`: the Io is blocking (or evented)
    fn ioCond(self: *Lower, io: Op) Error!Op {
        const z = try self.node(.none, .i64, "ConstI64 0", .{});
        const o = try self.node(.none, .i64, "ConstI64 1", .{});
        const m = try self.node(.none, .i64, "BitAnd {s} {s}", .{ io.text, o.text });
        return self.node(.none, .bool, "CmpEq {s} {s}", .{ m.text, z.text });
    }

    fn ioIfHead(self: *Lower, c: Op) Error!void {
        const lab = self.newProofLabel();
        try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=block_sig target=0 lo=0 hi=0 witness=33", .{lab}));
        try self.emitLine("If proof={d} {s}", .{ self.proofPos(lab), c.text });
    }

    /// an argument of a task: a region (refused by ioNoRegion, kept under --no-check) is rux's literal 0
    fn taskArg(self: *Lower, x: *const ast.Expr) Error!Op {
        if (x.data == .name and self.regionIndex(x.data.name) != null) return self.lit("0", 0);
        return self.expr(x, .none);
    }

    fn ioArgOp(self: *Lower, o: Op) Error!Op {
        if (o.text.len > 0 and (o.text[0] == '$' or o.text[0] == '%')) return o;
        return self.node(.none, .i64, "ConstI64 {s}", .{o.text});
    }

    /// one task under the tag: the blocking arm calls f (io_async) or gives 0 (io_concurrent), the threaded arm spawns it
    fn ioTask(self: *Lower, e: *const ast.Expr, name: []const u8, io: Op, fi: *const FnInfo, rest: []*ast.Expr, async_: bool, dest: Dest, coro: bool) Error!Op {
        try self.needTaskIo(e, name, true);
        const c = try self.ioCond(io);
        try self.ioIfHead(c);
        var a: Op = undefined;
        if (async_) {
            var txt: std.ArrayList(u8) = .empty;
            for (rest, 0..) |x, i| {
                const v = try self.taskArg(x);
                if (i > 0) try txt.appendSlice(self.alloc, ", ");
                try txt.appendSlice(self.alloc, v.text);
            }
            try self.calls.append(self.alloc, .{ self.f.?.idx, fi.idx });
            const rt = fromAst(fi.ret);
            const lane = std.mem.trimEnd(u8, laneOpt(rt), " ");
            a = try self.node(.none, rt, "Call {s}{s}{s}{s}({s})", .{ lane, if (lane.len > 0) " " else "", if (coro) "" else "fg=15 ", fi.full, txt.items });
        } else a = try self.node(.none, .i64, "ConstI64 0", .{});
        try self.emitLine("Else {s}", .{a.text});
        // the threaded arm: TaskSpawn of f with its argument (a coroutine handle stays on its thread: no spawn)
        if (coro) {
            const z = try self.node(.none, .i64, "ConstI64 0", .{});
            return self.node(dest, .i64, "End {s}", .{z.text});
        }
        var b1: []const u8 = "none";
        if (rest.len != fi.params.len) try self.softD(e.pos, "wrong number of arguments for", name);
        if (rest.len == 1) {
            const x = rest[0];
            b1 = if (x.data == .name and self.regionIndex(x.data.name) != null) "0" else (try self.mat(try self.expr(x, .none))).text;
        }
        const t = try self.node(.none, .i64, "TaskSpawn i64x1 a={d} b={s} c=none", .{ fi.id, b1 });
        return self.node(dest, .i64, "End {s}", .{t.text});
    }

    fn ioIo(self: *Lower, e: *const ast.Expr, name: []const u8, a: *const ast.Expr) Error!Op {
        const io = try self.expr(a, .none);
        if (io.ty != .io) try self.softD(e.pos, "expected an Io as the first argument of", name);
        return io;
    }

    /// the worker named by x for io_async, io_concurrent and group_async
    fn ioWorker(self: *Lower, x: *const ast.Expr, async_: bool) Error!?*const FnInfo {
        const fx = self.fn_index.get(x.data.name) orelse {
            try self.softD(x.pos, "unknown function", x.data.name);
            return null;
        };
        const fi = &self.fns.items[fx];
        if (hasRp(fi.decl)) return self.failD(x.pos, "a function with arena parameters is only called by its name, not passed, spawned or started:", x.data.name);
        if (fi.decl.kind != .worker) try self.softD(x.pos, if (async_) "io_async needs a `worker fn`:" else "io_concurrent needs a `worker fn`:", x.data.name);
        if (fi.decl.ret != .i64 or fi.decl.sr) try self.softD(x.pos, "a function of io_async or io_concurrent must return i64:", x.data.name);
        return fi;
    }

    fn ioNoRegion(self: *Lower, rest: []*ast.Expr) Error!void {
        for (rest) |x| if (x.data == .name) if (self.regionIndex(x.data.name) != null)
            try self.softD(x.pos, "an arena cannot be passed to io_async or io_concurrent: send it through a channel:", origName(x.data.name));
    }

    /// the future named by x for io_await, io_cancel and io_status
    fn ioFuture(self: *Lower, e: *const ast.Expr, name: []const u8, x: *const ast.Expr) Error!?*Binding {
        if (x.data != .name) {
            try self.softD(e.pos, "io_await, io_cancel and io_status need a future bound by let:", name);
            return null;
        }
        const b = self.lookup(x.data.name) orelse {
            try self.softD(x.pos, "undefined name", x.data.name);
            return null;
        };
        if (b.op.ty == .group and b.fut != null and !b.fut.?.done) {
            // rux reads the group as a future (it is used up) and refuses it after (low.rux io_wait)
            try self.softD(x.pos, "io_await, io_cancel and io_status need a future bound by let:", x.data.name);
            b.fut.?.done = true;
            return b;
        }
        if (b.fut == null or b.op.ty == .group) {
            try self.softD(x.pos, "io_await, io_cancel and io_status need a future bound by let:", x.data.name);
            return null;
        }
        if (b.fut.?.done) try self.softD(x.pos, "a future was already awaited or cancelled:", x.data.name);
        return b;
    }

    // ---------------------------------------------------------------- coroutines (rux-io-v2)

    const CO_CANCEL: i64 = 4;
    const CO_P0: i64 = 5;
    const CO_NOFD: i64 = -4096;
    const CO_DONE: i64 = 4095;

    /// the regions of the coroutines, at the highest free slots: the close result, the resume result, an 8-byte read
    /// buffer, the epoll output, then one record per coro fn; a coro fn then takes no parameters (they are in its record)
    fn coroSetup(self: *Lower) Error!void {
        var first: ?usize = null;
        for (self.fns.items, 0..) |fi, i| if (fi.decl.kind == .coro) {
            first = i;
            break;
        };
        const f0 = first orelse return;
        const at = self.fns.items[f0].decl;
        self.co_any = true;
        self.co_res = try self.coroRegion(.i64, 1, at);
        self.co_rr = try self.coroRegion(.i64, 1, at);
        self.co_u8 = try self.coroRegion(.u8, 8, at);
        self.co_out = try self.coroRegion(.i64, 16, at);
        for (self.fns.items, 0..) |*fi, i| if (fi.decl.kind == .coro) {
            var nl: i64 = 0;
            for (fi.decl.body) |st| if (st.data == .let) {
                nl += 1;
            };
            const g = try self.coroRegion(.i64, CO_P0 + @as(i64, @intCast(fi.decl.params.len)) + nl, fi.decl);
            self.regions.items[g].coro_of = i;
            fi.params = &.{};
        };
    }

    fn coroRegion(self: *Lower, ty: ast.Ty, n: i64, d: *const ast.Fn) Error!usize {
        var sl: i64 = 63;
        while (sl >= 0) : (sl -= 1) {
            var used = false;
            for (self.regions.items) |o| if (o.slot == sl) {
                used = true;
            };
            if (!used) break;
        }
        if (sl < 0) return self.failD(d.name_pos, "no arena slot is free for the coroutines:", d.name);
        const t = try self.fmt("{d}", .{n});
        try self.regions.append(self.alloc, .{ .name = "", .ty = ty, .slot = sl, .lo = n, .hi = n, .lo_text = t, .hi_text = t, .io = .plain, .pos = d.name_pos, .coro_gen = true });
        return self.regions.items.len - 1;
    }

    fn coroRec(self: *Lower, f: usize) usize {
        for (self.regions.items, 0..) |r, i| if (r.coro_of != null and r.coro_of.? == f) return i;
        return 0;
    }

    fn coSlot(self: *Lower, r: usize) i64 {
        return self.regions.items[r].slot;
    }

    fn coLoad(self: *Lower, r: usize, ix: Op) Error!Op {
        return self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ self.coSlot(r), ix.text });
    }

    fn coConst(self: *Lower, v: i64) Error!Op {
        return self.node(.none, .i64, "ConstI64 {d}", .{v});
    }

    /// word w of record r: `ConstI64 w; RegionLoad`
    fn coWord(self: *Lower, r: usize, w: i64) Error!Op {
        return self.coLoad(r, try self.coConst(w));
    }

    /// word w of record r := v
    fn coStore(self: *Lower, r: usize, w: i64, v: Op) Error!void {
        const ix = try self.coConst(w);
        try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ self.coSlot(r), ix.text, v.text });
    }

    /// word w of record r := the constant v (the index first)
    fn coStoreK(self: *Lower, r: usize, w: i64, v: i64) Error!void {
        const ix = try self.coConst(w);
        const c = try self.coConst(v);
        try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ self.coSlot(r), ix.text, c.text });
    }

    fn coroIoOk(self: *Lower, a: *const ast.Expr, at: Pos, name: []const u8) Error!void {
        var ok = false;
        if (a.data == .name) if (self.lookup(a.data.name)) |b| if (b.is_let and b.op.ty == .io and b.io_kind == 12) {
            ok = true;
        };
        if (!ok) try self.softD(at, "io_coroutine runs only on Io.evented:", name);
    }

    fn coroArg(self: *Lower, rest: []*ast.Expr) bool {
        for (rest) |x| if (x.data == .name) if (self.lookup(x.data.name)) |b| if (b.op.ty == .coro) return true;
        return false;
    }

    /// one step of coro fn f: `Call f()` gives 0 (done), 1 (suspended) or 5 (already done)
    fn coroCall(self: *Lower, f: usize) Error!Op {
        try self.calls.append(self.alloc, .{ self.f.?.idx, f });
        return self.node(.none, .i64, "Call {s}()", .{self.fns.items[f].full});
    }

    fn coroEpoll(self: *Lower, ep: Op, tmo: i64) Error!Op {
        self.cap_need |= Cap.NET;
        const mx = try self.coConst(1);
        const tm = try self.coConst(tmo);
        const z = try self.coConst(0);
        _ = try self.nodePrefixed(.none, "CallArg i64x1 a={s} b={s}", .{ mx.text, tm.text });
        return self.nodePrefixed(.none, "SysEpollWait i64x1 a={s} b={d} c={s}", .{ ep.text, self.coSlot(self.co_out), z.text });
    }

    /// io_coroutine(io, f, args..): the arguments go to the record of f, its state to 0, then f runs to its first suspend
    fn coroStart(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr) Error!Op {
        if (args.len < 2) {
            try self.softD(e.pos, "io_coroutine takes an io, a coro fn and its arguments:", name);
            return self.ioBad();
        }
        try self.coroIoOk(args[0], e.pos, name);
        var fx: ?usize = null;
        if (args[1].data == .name) fx = self.fn_index.get(args[1].data.name);
        const ok = if (fx) |i| self.fns.items[i].decl.kind == .coro and args.len == 2 + self.fns.items[i].decl.params.len else false;
        if (!ok) {
            try self.softD(e.pos, "io_coroutine takes an io, a coro fn and its arguments:", name);
            return self.ioBad();
        }
        const f = fx.?;
        for (self.f_scopes.items) |sc| for (sc.items) |b| if (b.fut) |fv| if (fv.coro != null and fv.coro.? == f and !fv.done)
            try self.softD(e.pos, "a coroutine is started while another one of the same coro fn is not awaited:", name);
        const rg = self.coroRec(f);
        for (args[2..], 0..) |x, j| {
            const v = try self.expr(x, .none);
            if (v.ty != .i64) try self.softD(e.pos, "a coro fn takes i64 parameters only:", name);
            try self.coStore(rg, CO_P0 + @as(i64, @intCast(j)), v);
        }
        try self.coStoreK(rg, 0, 0);
        try self.coStoreK(rg, CO_CANCEL, 0);
        _ = try self.coroCall(f);
        self.co_fn = f;
        return self.node(.none, .coro, "ConstI64 {d}", .{self.fns.items[f].id + 1});
    }

    /// a loop that steps coro fn f until it is done, waiting on its epoll descriptor while it is suspended
    fn coroLoop(self: *Lower, e: *const ast.Expr, f: usize) Error!void {
        const rg = self.coroRec(f);
        self.cap_need |= Cap.NET;
        try self.emitLine("Block", .{});
        self.cap_need |= Cap.DIVERGE;
        if ((self.cap_mask & Cap.DIVERGE) == 0 and self.opts.check and !self.cap_auto) return self.fail(e.pos, "a loop needs `@bound(N)` or `cap DIVERGE`");
        try self.emitLine("Loop", .{});
        const st = try self.coroCall(f);
        const one = try self.coConst(1);
        const p = try self.node(.none, .bool, "CmpEq {s} {s}", .{ st.text, one.text });
        const m = try self.node(.none, .bool, "MaskNot a={s} b=0", .{p.text});
        try self.emitLine("BrIf {s} 1", .{m.text});
        const ep = try self.coWord(rg, 2);
        _ = try self.coroEpoll(ep, -1);
        try self.emitLine("Br 0", .{});
        try self.emitLine("End", .{});
        try self.emitLine("End", .{});
    }

    fn coroAwait(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, b: *Binding) Error!Op {
        const f = b.fut.?.coro orelse return self.ioBad();
        if (std.mem.eql(u8, name, "io_status")) {
            try self.coroIoOk(args[0], e.pos, name);
            return self.coroCall(f);
        }
        if (b.fut.?.depth != self.depth) try self.softD(args[1].pos, "a future must be awaited in the scope that created it:", args[1].data.name);
        b.fut.?.done = true;
        // V2-7: the coroutine sees the cancel at its next suspend point, then it is awaited
        if (std.mem.eql(u8, name, "io_cancel")) try self.coStoreK(self.coroRec(f), CO_CANCEL, 1);
        try self.coroIoOk(args[0], e.pos, name);
        try self.coroLoop(e, f);
        return self.coWord(self.coroRec(f), 1);
    }

    /// coro_resume(h) in a worker: the coroutine of site h runs to its end; its result goes through the resume cell
    fn coroResume(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr) Error!Op {
        if (self.cur_kind != .worker) try self.softD(e.pos, "coro_resume is valid only in a worker fn:", name);
        if (args.len != 1) {
            try self.softD(e.pos, "coro_resume takes one handle, an i64 value:", name);
            return self.ioBad();
        }
        const h = try self.expr(args[0], .none);
        if (h.ty != .i64) try self.softD(e.pos, "coro_resume takes one handle, an i64 value:", name);
        try self.coStore(self.co_rr, 0, try self.coConst(0));
        for (self.fns.items, 0..) |fi, f| if (fi.decl.kind == .coro) {
            const c = try self.coConst(@intCast(fi.id + 1));
            const m = try self.node(.none, .bool, "CmpEq {s} {s}", .{ h.text, c.text });
            try self.emitLine("If {s}", .{m.text});
            try self.coroLoop(e, f);
            const v = try self.coWord(self.coroRec(f), 1);
            try self.coStore(self.co_rr, 0, v);
            try self.emitLine("End", .{});
        };
        return self.coWord(self.co_rr, 0);
    }

    /// sys_close(fd) with coroutines: a coroutine suspended on fd keeps it open (the result is then -16)
    fn coroClose(self: *Lower, txt: []const u8) Error!Op {
        const fd = std.mem.trim(u8, txt, " ");
        try self.coStore(self.co_res, 0, try self.coConst(0));
        for (self.fns.items, 0..) |fi, f| if (fi.decl.kind == .coro) {
            const rg = self.coroRec(f);
            const st = try self.coWord(rg, 0);
            const z = try self.coConst(0);
            const m1 = try self.node(.none, .bool, "CmpLt {s} {s}", .{ z.text, st.text });
            try self.emitLine("If {s}", .{m1.text});
            const c = try self.coConst(CO_DONE);
            const m2 = try self.node(.none, .bool, "CmpLt {s} {s}", .{ st.text, c.text });
            try self.emitLine("If {s}", .{m2.text});
            const cf = try self.coWord(rg, 3);
            const m3 = try self.node(.none, .bool, "CmpEq {s} {s}", .{ cf.text, fd });
            try self.emitLine("If {s}", .{m3.text});
            try self.coStore(self.co_res, 0, try self.coConst(-16));
            try self.emitLine("End", .{});
            try self.emitLine("End", .{});
            try self.emitLine("End", .{});
        };
        const r = try self.coWord(self.co_res, 0);
        const z = try self.coConst(0);
        const m = try self.node(.none, .bool, "CmpEq {s} {s}", .{ r.text, z.text });
        try self.emitLine("If {s}", .{m.text});
        const cl = try self.node(.none, .i64, "SysClose {s}", .{fd});
        try self.coStore(self.co_res, 0, cl);
        try self.emitLine("End", .{});
        return self.coWord(self.co_res, 0);
    }

    /// a coro fn: one guarded segment between suspend points; each segment reloads the i64 locals from the record
    fn lowerCoroFn(self: *Lower, fi: *const FnInfo) Error!void {
        const d = fi.decl;
        self.co_rec = self.coroRec(fi.idx);
        defer self.co_rec = null;
        const rg = self.co_rec.?;
        self.co_seg = 0;
        self.co_ret = false;
        self.co_vars = .empty;
        try self.emitLine("Func {s}", .{fi.full});
        try self.pushScope();
        for (d.params) |*p| {
            if (p.ty != .i64 or p.rec != null) try self.softD(p.pos, "a coro fn takes i64 parameters only:", p.name);
            try self.bind(.{ .name = p.name, .kind = .label, .op = .{ .text = "0", .ty = .i64 }, .is_let = true, .co_seg = 0 });
            try self.co_vars.append(self.alloc, p.name);
        }
        const zi = try self.coConst(0);
        self.co_zi = zi.text;
        const st = try self.coLoad(rg, zi);
        const dn = try self.coConst(CO_DONE);
        const c = try self.node(.none, .bool, "CmpEq {s} {s}", .{ st.text, dn.text });
        try self.emitLine("If {s}", .{c.text});
        const five = try self.coConst(5);
        try self.emitLine("Return {s}", .{five.text});
        try self.emitLine("End", .{});
        try self.coroGuard(0);
        for (d.body) |*s| {
            if (coroSuspok(s)) {
                try self.emitLine("End", .{});
                try self.coroGuard(self.co_seg + 1);
                try self.coroSuspend(s);
            } else try self.stmt(s);
            if (s.data == .let) try self.coroSave(s.data.let.name);
        }
        try self.emitLine("End", .{});
        const z = try self.coConst(0);
        try self.emitLine("End {s}", .{z.text});
        if (!self.co_ret) if (self.opts.check) return self.fail(d.pos, "a function with a result must end with `return`");
        for (0..self.f_scopes.items.len) |i| try self.futCheck(i, false);
        try self.emitLine("", .{});
    }

    fn coroSuspok(s: *const ast.Stmt) bool {
        if (s.data != .let) return false;
        const x = s.data.let.init;
        return x.data == .call and std.mem.eql(u8, x.data.call.name, "io_await_fd");
    }

    /// `If state < seg + 1`: the segment runs unless the coroutine is already past it; its locals come from the record
    fn coroGuard(self: *Lower, seg: u32) Error!void {
        const rg = self.co_rec.?;
        self.co_seg = seg;
        const c = try self.coConst(@intCast(seg + 1));
        const st = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ self.coSlot(rg), self.co_zi });
        const m = try self.node(.none, .bool, "CmpLt {s} {s}", .{ st.text, c.text });
        try self.emitLine("If {s}", .{m.text});
        for (self.co_vars.items, 0..) |nm, k| {
            const b = self.lookup(nm) orelse continue;
            if (b.op.ty != .i64) continue;
            const v = try self.coWord(rg, CO_P0 + @as(i64, @intCast(k)));
            b.op = v;
            b.kind = .label;
            b.co_seg = seg;
        }
    }

    /// `If k < v` or `If v == k`
    fn coIf(self: *Lower, comptime op: enum { above, equal }, k: i64, v: Op) Error!void {
        const c = try self.coConst(k);
        const m = if (op == .above) try self.node(.none, .bool, "CmpLt {s} {s}", .{ c.text, v.text }) else try self.node(.none, .bool, "CmpEq {s} {s}", .{ v.text, c.text });
        try self.emitLine("If {s}", .{m.text});
    }

    /// the state goes to the record and the poll returns 1
    fn coPend(self: *Lower, rg: usize) Error!void {
        try self.coStoreK(rg, 0, @intCast(self.co_seg));
        const one = try self.coConst(1);
        try self.emitLine("Return {s}", .{one.text});
        try self.emitLine("End", .{});
    }

    /// `let v = io_await_fd(ep, fd)`: the word of v in the record gets -125 when the coroutine was cancelled, a negative error of
    /// the system, the counter of an eventfd (8 bytes read) or -22 (another length); when nothing is ready, or the event was of
    /// another descriptor, the poll saves its state and returns 1
    fn coroSuspend(self: *Lower, s: *const ast.Stmt) Error!void {
        const rg = self.co_rec.?;
        const l = s.data.let;
        const args = l.init.data.call.args;
        try self.comment(s.pos);
        self.cap_need |= Cap.NET;
        if (args.len != 2) {
            try self.softD(l.init.pos, "io_await_fd takes an epoll descriptor and a descriptor:", "io_await_fd");
            return;
        }
        const ep = try self.expr(args[0], .none);
        const fd = try self.expr(args[1], .none);
        const w = CO_P0 + @as(i64, @intCast(self.co_vars.items.len));
        try self.coStore(rg, 2, ep);
        try self.coStore(rg, 3, fd);
        const cn = try self.coWord(rg, CO_CANCEL);
        try self.coIf(.equal, 0, cn);
        const n = try self.coroEpoll(ep, 0);
        try self.coIf(.equal, 0, n);
        try self.coPend(rg);
        try self.coStore(rg, w, n);
        try self.coIf(.above, 0, n);
        const got = try self.node(.none, .i64, "SysRead {s} {d} 0 8", .{ fd.text, self.coSlot(self.co_u8) });
        try self.coIf(.equal, -11, got);
        try self.coPend(rg);
        try self.coStore(rg, w, got);
        try self.coIf(.above, -1, got);
        try self.coStoreK(rg, w, -22);
        try self.emitLine("End", .{});
        try self.coIf(.equal, 8, got);
        var acc: Op = undefined;
        for (0..8) |j| {
            const ij = try self.coConst(@intCast(j));
            const bt = try self.node(.none, .u8, "RegionLoad u8x1 {d} {s}", .{ self.coSlot(self.co_u8), ij.text });
            const cv = try self.node(.none, .i64, "Cast i64x1 a={s} b=0", .{bt.text});
            if (j == 0) {
                acc = cv;
                continue;
            }
            const sh = try self.coConst(@intCast(8 * j));
            const h = try self.node(.none, .i64, "Shl {s} {s}", .{ cv.text, sh.text });
            _ = try self.coConst(0);
            acc = try self.node(.none, .i64, "BitOr {s} {s}", .{ acc.text, h.text });
        }
        try self.coStore(rg, w, acc);
        for (0..3) |_| try self.emitLine("End", .{});
        try self.coIf(.above, 0, cn);
        try self.coStoreK(rg, CO_CANCEL, 0);
        try self.coStoreK(rg, w, -125);
        try self.emitLine("End", .{});
        try self.coStoreK(rg, 3, CO_NOFD);
        const v = try self.coWord(rg, w);
        try self.bind(.{ .name = l.name, .kind = .label, .op = v, .is_let = true, .co_seg = self.co_seg });
        try self.co_vars.append(self.alloc, l.name);
    }

    /// after a top-level let: an i64 local goes to its word of the record
    fn coroSave(self: *Lower, name: []const u8) Error!void {
        const b = self.lookup(name) orelse return;
        var k: usize = 0;
        var found = false;
        for (self.co_vars.items, 0..) |nm, i| if (std.mem.eql(u8, nm, name)) {
            k = i;
            found = true;
        };
        if (!found) {
            b.co_seg = self.co_seg;
            k = self.co_vars.items.len;
            try self.co_vars.append(self.alloc, name);
        }
        if (b.op.ty != .i64) return;
        try self.coStore(self.co_rec.?, CO_P0 + @as(i64, @intCast(k)), b.op);
    }

    /// return in a coro fn: the result to word 1, the state to done, and `Return 0`
    fn coroRet(self: *Lower, s: *const ast.Stmt, r: ?*const ast.Expr) Error!void {
        defer self.f_unreach = true;
        if (self.leased.items.len > 0) try self.softD(s.pos, "cannot leave a lease block with", "return");
        const e = r orelse return self.softD(s.pos, "a coro fn returns an i64 value:", "return");
        const v = try self.expr(e, .none);
        if (v.ty != .i64) try self.softD(s.pos, "a coro fn returns an i64 value:", "return");
        for (0..self.f_scopes.items.len) |i| try self.futCheck(i, true);
        try self.coStore(self.co_rec.?, 1, v);
        try self.coStoreK(self.co_rec.?, 0, CO_DONE);
        const z = try self.coConst(0);
        try self.emitLine("Return {s}", .{z.text});
        self.co_ret = true;
    }

    fn ioCall(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!?Op {
        const eq = std.mem.eql;
        if (eq(u8, name, "io_blocking") or eq(u8, name, "io_threaded") or eq(u8, name, "io_evented")) {
            if (args.len != 0) {
                try self.softD(e.pos, "wrong number of arguments for", name);
                return self.ioBad();
            }
            self.io_kind = if (name[3] == 'b') 1 else if (name[3] == 't') 7 else 12;
            const v: u8 = if (name[3] == 'b') 0 else if (name[3] == 't') 1 else 2;
            const o = try self.node(dest, .io, "ConstI64 {d}", .{v});
            return o;
        }
        if (eq(u8, name, "io_async") or eq(u8, name, "io_concurrent")) {
            const async_ = eq(u8, name, "io_async");
            if (args.len < 2) {
                try self.softD(e.pos, "wrong number of arguments for", name);
                return self.ioBad();
            }
            const io = try self.ioIo(e, name, args[0]);
            if (args[1].data != .name) {
                try self.softD(e.pos, "expected a worker function name in", name);
                return self.ioBad();
            }
            const fi = try self.ioWorker(args[1], async_) orelse return self.ioBad();
            if (dest != .label) try self.softD(e.pos, "a future must be bound by let:", name);
            if (args.len > 3) try self.softD(e.pos, "io_async and io_concurrent take at most one argument in v1:", name);
            try self.ioNoRegion(args[2..]);
            if (self.hiddenSlot(fi.idx)) |hs| {
                if (self.chans.items[hs].used) try self.softD(args[1].pos, "a worker fn that reads cancellation can be the function of one io_async or io_concurrent only:", args[1].data.name);
                self.chans.items[hs].used = true;
                try self.emitLine("_ = ChanTryRecv i64x1 a={d} b=0", .{hs});
            }
            self.io_fn = fi.idx;
            const coro = self.coroArg(args[2..]);
            if (coro) try self.coroIoOk(args[0], e.pos, name);
            if (coro) try self.hworkers.append(self.alloc, fi.idx);
            self.co_move = true;
            var o = try self.ioTask(e, name, io, fi, args[2..], async_, dest, coro);
            self.co_move = false;
            for (args[2..]) |x| if (x.data == .name) if (self.lookup(x.data.name)) |b| if (b.op.ty == .coro) {
                b.fut.?.done = true;
            };
            o.ty = if (async_) .future else .cfuture;
            return o;
        }
        if (eq(u8, name, "io_await") or eq(u8, name, "io_cancel") or eq(u8, name, "io_status")) {
            if (args.len != 2) {
                try self.softD(e.pos, "wrong number of arguments for", name);
                return self.ioBad();
            }
            const io = try self.ioIo(e, name, args[0]);
            const b = try self.ioFuture(e, name, args[1]) orelse return self.ioBad();
            if (b.op.ty == .coro) return try self.coroAwait(e, name, args, b);
            const f = b.op;
            const isc = f.ty == .cfuture;
            if (eq(u8, name, "io_status")) {
                if (!isc) try self.softD(args[1].pos, "io_status needs a concurrent future:", args[1].data.name);
                const c = try self.ioCond(io);
                try self.ioIfHead(c);
                const one = try self.node(.none, .i64, "ConstI64 1", .{});
                try self.emitLine("Else {s}", .{one.text});
                const z = try self.node(.none, .i64, "ConstI64 0", .{});
                return try self.node(dest, .i64, "End {s}", .{z.text});
            }
            if (b.fut.?.depth != self.depth) try self.softD(args[1].pos, "a future must be awaited in the scope that created it:", args[1].data.name);
            b.fut.?.done = true;
            try self.needTaskIo(e, name, true);
            const c = try self.ioCond(io);
            try self.ioIfHead(c);
            if (isc) {
                if (eq(u8, name, "io_await")) {
                    self.need(Cap.STDIO);
                    const t = try self.node(.none, .i64, "ConstI64 70", .{});
                    try self.emitLine("_ = SysExit {s}", .{t.text});
                }
                const z = try self.node(.none, .i64, "ConstI64 0", .{});
                try self.emitLine("Else {s}", .{z.text});
            } else try self.emitLine("Else {s}", .{f.text});
            if (eq(u8, name, "io_cancel")) if (b.fut.?.worker) |w| if (self.hiddenSlot(w)) |cs| {
                const one = try self.node(.none, .i64, "ConstI64 1", .{});
                try self.emitLine("_ = ChanTrySend i64x1 a={d} b={s}", .{ cs, one.text });
            };
            const j = try self.node(.none, .i64, "TaskJoin i64x1 a={s} b=0", .{f.text});
            return try self.node(dest, .i64, "End {s}", .{j.text});
        }
        if (eq(u8, name, "io_coroutine")) return try self.coroStart(e, name, args);
        if (eq(u8, name, "io_await_fd")) {
            if (self.cur_kind != .coro) try self.softD(e.pos, "io_await_fd is valid only in a coro fn:", name);
            if (self.leased.items.len > 0) try self.softD(e.pos, "a lease is live across a suspend point:", name);
            try self.softD(e.pos, "io_await_fd must be the value of a top-level let in a coro fn:", name);
            if (args.len != 2) try self.softD(e.pos, "io_await_fd takes an epoll descriptor and a descriptor:", name);
            return try self.node(.none, .i64, "ConstI64 0", .{});
        }
        if (eq(u8, name, "coro_resume")) return try self.coroResume(e, name, args);
        if (eq(u8, name, "io_select")) {
            if (args.len < 3 or args.len > 5) {
                try self.softD(e.pos, "io_select takes an io and two to four scalar channels:", name);
                return self.ioBad();
            }
            const io = try self.ioIo(e, name, args[0]);
            var chs: [4]usize = undefined;
            var bad = false;
            for (args[1..], 0..) |x, i| {
                if (try self.selectChan(x)) |c| chs[i] = c else bad = true;
            }
            if (bad) return self.ioBad();
            try self.needTaskIo(e, name, true);
            const slot = self.f_next_slot;
            self.f_next_slot += 1;
            const alias = try self.uniqueLocal("io_select");
            try self.emitLine("local %{s} = {d}", .{ alias, slot });
            const m1 = try self.node(.none, .i64, "ConstI64 -1", .{});
            try self.emitLine("%{s} = {s}", .{ alias, m1.text });
            try self.emitLine("Block", .{});
            try self.emitLine("Loop", .{});
            for (args[1..], 0..) |_, i| {
                const t = try self.node(.none, .i64, "ChanTryRecv i64x1 a={d} b=0", .{chs[i]});
                const o = try self.node(.none, .i64, "ConstI64 1", .{});
                const c = try self.node(.none, .bool, "CmpEq {s} {s}", .{ t.text, o.text });
                try self.ioIfHead(c);
                const ix = try self.node(.none, .i64, "ConstI64 {d}", .{i});
                try self.emitLine("Else {s}", .{ix.text});
                const n1 = try self.node(.none, .i64, "ConstI64 -1", .{});
                const r = try self.node(.none, .i64, "End {s}", .{n1.text});
                try self.emitLine("%{s} = {s}", .{ alias, r.text });
                const n2 = try self.node(.none, .i64, "ConstI64 -1", .{});
                const lt = try self.node(.none, .bool, "CmpLt {s} %{s}", .{ n2.text, alias });
                try self.emitLine("BrIf {s} 1", .{lt.text});
            }
            const c = try self.ioCond(io);
            try self.emitLine("BrIf {s} 1", .{c.text});
            try self.emitLine("Br 0", .{});
            try self.emitLine("End", .{});
            try self.emitLine("End", .{});
            return try self.node(dest, .i64, "Add %{s} 0", .{alias});
        }
        if (eq(u8, name, "queue_put") or eq(u8, name, "queue_get")) {
            const put = eq(u8, name, "queue_put");
            if (args.len != @as(usize, if (put) 3 else 2)) {
                try self.softD(e.pos, "wrong number of arguments for", name);
                return self.ioBad();
            }
            _ = try self.ioIo(e, name, args[0]);
            _ = try self.selectChan(args[1]) orelse return self.ioBad();
            const cn0 = self.cap_name;
            self.cap_name = name;
            defer self.cap_name = cn0;
            if (put) return try self.concCall(e, "send", args[1..], dest);
            _ = try self.concCall(e, "recv", args[1..2], .none);
            return try self.concCall(e, "recv_val", args[1..2], dest);
        }
        if (eq(u8, name, "io_cancelled") or eq(u8, name, "io_recancel") or eq(u8, name, "io_protect") or eq(u8, name, "io_unprotect")) {
            if (args.len != 0) {
                try self.softD(e.pos, "wrong number of arguments for", name);
                return self.ioBad();
            }
            const cf = self.f.?;
            if (cf.decl.kind != .worker) {
                try self.softD(e.pos, "a cancellation builtin is valid only in a worker fn:", name);
                return self.ioBad();
            }
            if (eq(u8, name, "io_protect")) {
                self.prot += 1;
                self.prot_pos = e.pos;
                self.prot_name = name;
                return try self.node(dest, .i64, "ConstI64 0", .{});
            }
            if (eq(u8, name, "io_unprotect")) {
                if (self.prot == 0) {
                    try self.softD(e.pos, "io_unprotect without a matching io_protect:", name);
                    return self.ioBad();
                }
                self.prot -= 1;
                self.prot_pos = e.pos;
                self.prot_name = name;
                return try self.node(dest, .i64, "ConstI64 0", .{});
            }
            const ch = self.hiddenSlot(cf.idx) orelse {
                try self.softD(e.pos, "a cancellation builtin is valid only in a worker fn:", name);
                return self.ioBad();
            };
            try self.needTaskIo(e, name, false);
            if (eq(u8, name, "io_recancel")) {
                const one = try self.node(.none, .i64, "ConstI64 1", .{});
                try self.emitLine("_ = ChanTrySend i64x1 a={d} b={s}", .{ ch, one.text });
                return try self.node(dest, .i64, "ConstI64 0", .{});
            }
            if (self.prot > 0) return try self.node(dest, .i64, "ConstI64 0", .{});
            const t = try self.node(.none, .i64, "ChanTryRecv i64x1 a={d} b=0", .{ch});
            const o = try self.node(.none, .i64, "ConstI64 1", .{});
            const c = try self.node(.none, .bool, "CmpEq {s} {s}", .{ t.text, o.text });
            try self.ioIfHead(c);
            const one = try self.node(.none, .i64, "ConstI64 1", .{});
            try self.emitLine("Else {s}", .{one.text});
            const z = try self.node(.none, .i64, "ConstI64 0", .{});
            return try self.node(dest, .i64, "End {s}", .{z.text});
        }
        if (eq(u8, name, "io_group")) {
            if (args.len != 1) {
                try self.softD(e.pos, "io_group takes one argument, the io:", name);
                return self.ioBad();
            }
            if (dest != .label) try self.softD(e.pos, "a group must be bound by let:", name);
            _ = try self.ioIo(e, name, args[0]);
            return try self.node(dest, .group, "ConstI64 0", .{});
        }
        if (eq(u8, name, "group_async")) {
            const msg = "group_async takes io, a group, a worker fn and at most one argument:";
            if (args.len != 3 and args.len != 4) {
                try self.softD(e.pos, msg, name);
                return self.ioBad();
            }
            const io = try self.ioIo(e, name, args[0]);
            if (args[1].data != .name) {
                try self.softD(e.pos, msg, name);
                return self.ioBad();
            }
            const g = try self.groupVar(args[1]) orelse return self.ioBad();
            if (args[2].data != .name) {
                try self.softD(e.pos, msg, name);
                return self.ioBad();
            }
            const fi = try self.ioWorker(args[2], true) orelse return self.ioBad();
            if (self.hiddenSlot(fi.idx) != null) try self.softD(args[2].pos, "a worker that reads cancellation cannot be started by group_async:", args[2].data.name);
            try self.ioNoRegion(args[3..]);
            if (g.fut.?.tasks.items.len >= 8) {
                try self.softD(e.pos, "a group takes at most 8 tasks in v1:", name);
                return self.ioBad();
            }
            const t = try self.ioTask(e, name, io, fi, args[3..], true, .none, false);
            try g.fut.?.tasks.append(self.alloc, t);
            return try self.node(dest, .i64, "ConstI64 0", .{});
        }
        if (eq(u8, name, "group_await")) {
            if (args.len != 2) {
                try self.softD(e.pos, "group_await takes an io and a group:", name);
                return self.ioBad();
            }
            const io = try self.ioIo(e, name, args[0]);
            if (args[1].data != .name) {
                try self.softD(e.pos, "group_await takes an io and a group:", name);
                return self.ioBad();
            }
            const g = try self.groupVar(args[1]) orelse return self.ioBad();
            g.fut.?.done = true;
            for (g.fut.?.tasks.items) |t| {
                const c = try self.ioCond(io);
                try self.ioIfHead(c);
                try self.emitLine("Else {s}", .{t.text});
                const j = try self.node(.none, .i64, "TaskJoin i64x1 a={s} b=0", .{t.text});
                _ = try self.node(.none, .i64, "End {s}", .{j.text});
            }
            return try self.node(dest, .i64, "ConstI64 0", .{});
        }
        return null;
    }

    // ---------------------------------------------------------------- generics (rux-data-types-plan.md D-D19 to D-D27)

    fn traitIndex(self: *Lower, name: []const u8) ?usize {
        for (self.traits.items, 0..) |t, i| if (std.mem.eql(u8, t.name, name)) return i;
        return null;
    }

    /// an operation of a trait: (trait, operation)
    fn traitOp(self: *Lower, name: []const u8) ?[2]usize {
        for (self.traits.items, 0..) |t, k| for (t.ops, 0..) |op, i| if (std.mem.eql(u8, op.name, name)) return .{ k, i };
        return null;
    }

    /// the parameters of a generic function: no record value, T in the type of a parameter, at most 3 (D-D19, D-D20)
    fn gnParams(self: *Lower, f: *const ast.Fn) Error!void {
        var used = false;
        for (f.params) |p| {
            if (p.ty == .t) used = true;
            if (p.gs != null and std.mem.eql(u8, p.gs_arg, f.tparam.?)) used = true;
            if (p.rec != null) return self.failD(f.name_pos, "a generic function takes no record value, pass its fields:", f.name);
        }
        if (!used) return self.failD(f.tparam_pos, "the type parameter must be in the type of a parameter, a call takes it from there:", f.tparam.?);
        if (f.params.len > 3) return self.failD(f.name_pos, "a generic function takes at most 3 parameters (the type descriptor is the fourth):", f.name);
        if (f.tbound) |b| if (self.traitIndex(b) == null) return self.failD(f.tparam_pos, "unknown trait:", b);
    }

    fn gsIndex(self: *Lower, name0: []const u8) ?usize {
        const name = if (std.mem.lastIndexOf(u8, name0, "::")) |d| name0[d + 2 ..] else name0;
        for (self.gstructs.items, 0..) |g, i| if (std.mem.eql(u8, g.name, name)) return i;
        return null;
    }

    /// the fields of a generic struct (parse_struct_field, st_field)
    fn gsLayout(self: *Lower, it: *const ast.Item) Error!void {
        const st = it.data.struct_;
        if (self.gstructs.items.len >= 8) return self.failD(st.name_pos, "too many generic declarations or uses:", st.name);
        self.gn_use = true;
        var g: GStruct = .{ .name = st.name, .tparam = st.tparam.?, .fields = &.{}, .pos = st.name_pos, .own = st.own, .unit = st.unit };
        var fl: std.ArrayList(GField) = .empty;
        for (st.fields) |f| {
            const is_t = std.mem.eql(u8, f.ty, g.tparam);
            var gf: GField = .{ .name = f.name, .kind = 0, .len = 1, .off = 0, .ty = f.ty };
            if (is_t or (std.mem.eql(u8, f.ty, "i64") and (f.arr == null or true))) {
                if (f.arr) |n| gf.len = @intCast(n);
                if (is_t) {
                    gf.kind = 2;
                    gf.off = g.w5;
                    g.w5 += gf.len;
                } else {
                    gf.kind = if (f.arr != null) 1 else 0;
                    gf.off = g.w4;
                    g.w4 += gf.len;
                }
            } else {
                var w: i64 = 1;
                if (f.arr) |n| {
                    w = if (std.mem.eql(u8, f.ty, "f64")) @intCast(n) else @intCast((n + 7) >> 3);
                    gf.len = @intCast(n);
                    gf.arr = true;
                } else if (std.mem.indexOfScalar(u8, f.ty, '<')) |lt| {
                    // a generic struct of T: its place is known once every generic struct is read (gsNested)
                    gf.arg = f.ty[lt + 1 .. f.ty.len - 1];
                    gf.kind = if (std.mem.eql(u8, gf.arg, g.tparam)) 4 else 5;
                    gf.ty = f.ty[0..lt];
                    try fl.append(self.alloc, gf);
                    continue;
                } else if (self.struct_items.contains(f.ty)) {
                    w = (try self.blayout(f.ty, f.ty_pos)).words;
                } else if (!scalarName(f.ty)) return self.failD(f.ty_pos, "a field is i64, u8, bool, f64, an array of these or a struct, not:", f.ty);
                gf.kind = 3;
                gf.off = g.w4;
                gf.w = w;
                g.w4 += w;
            }
            try fl.append(self.alloc, gf);
        }
        g.fields = fl.items;
        try self.gstructs.append(self.alloc, g);
    }

    /// the generic structs held by generic structs (st_field kind 4): their fixed words after the own fixed words,
    /// their words of T after the own [T; N] fields, in the order of the fields
    fn gsNested(self: *Lower) Error!void {
        const done = try self.alloc.alloc(u8, self.gstructs.items.len);
        @memset(done, 0);
        for (0..self.gstructs.items.len) |g| try self.gsNest(g, done);
    }

    fn gsNest(self: *Lower, g: usize, done: []u8) Error!void {
        if (done[g] == 2) return;
        if (done[g] == 1) return self.failD(self.gstructs.items[g].pos, "a struct cannot contain itself, directly or through another struct:", self.gstructs.items[g].name);
        done[g] = 1;
        try self.gsFixed(g, done);
        for (self.gstructs.items[g].fields) |*f| if (f.kind == 4) {
            const ng = self.gsIndex(f.ty) orelse return self.failD(self.gstructs.items[g].pos, "unknown type", f.ty);
            try self.gsNest(ng, done);
            const n = self.gstructs.items[ng];
            const gs = &self.gstructs.items[g];
            f.ng = ng;
            f.off = gs.w6;
            f.m = gs.w7;
            gs.w6 += n.w4 + n.w6;
            gs.w7 += ((n.w5 + 7) >> 3) + n.w7;
        };
        const gs = &self.gstructs.items[g];
        gs.holds = gs.own & 1 != 0;
        for (gs.fields) |f| {
            if (f.kind >= 4 and self.gstructs.items[f.ng].holds) gs.holds = true;
            if (f.kind == 3 and !f.arr and self.isBound(f.ty) and self.holdsOpaque(try self.blayout(f.ty, gs.pos))) gs.holds = true;
        }
        done[g] = 2;
    }

    /// the places of the fixed words again when a field is a generic struct with its own type argument (kind 5): its
    /// words are known only now (st_cells)
    fn gsFixed(self: *Lower, g: usize, done: []u8) Error!void {
        for (self.gstructs.items[g].fields) |f| {
            if (f.kind == 5) break;
        } else return;
        var w: i64 = 0;
        for (self.gstructs.items[g].fields) |*f| {
            const words = switch (f.kind) {
                0, 1 => f.len,
                3 => f.w,
                5 => blk: {
                    f.ng = self.gsIndex(f.ty) orelse return self.failD(self.gstructs.items[g].pos, "unknown type", f.ty);
                    f.targ = self.gnTarg(f.arg) orelse return self.failD(self.gstructs.items[g].pos, "unknown type", f.arg);
                    try self.gsNest(f.ng, done);
                    break :blk gsWords(self.gstructs.items[f.ng], (try self.gnWant(f.targ, f.arg, self.gstructs.items[g].pos))[0]);
                },
                else => continue,
            };
            f.off = w;
            w += words;
        }
        self.gstructs.items[g].w4 = w;
    }

    /// `p.a.b`: the generic structs of T on the way (kind 4) move the place; a struct field (kind 3) ends in a place
    /// of a bound layout. Gives the place and the rest of the path, or the end inside a struct.
    const GsAt = union(enum) { gen: struct { pr: PoolRef, rest: []const u8 }, inner: BAt };

    fn gsWalk(self: *Lower, pr0: PoolRef, path0: []const u8, at: Pos) Error!GsAt {
        var pr = pr0;
        var path = path0;
        while (std.mem.indexOfScalar(u8, path, '.')) |d| {
            const part = path[0..d];
            const f = self.gsField(pr.g, part) orelse return .{ .gen = .{ .pr = pr, .rest = path } };
            const g = self.gstructs.items[pr.g];
            if (f.kind == 4) {
                pr.k += g.w4 + f.off;
                pr.m += ((g.w5 + 7) >> 3) + f.m;
                pr.g = f.ng;
                path = path[d + 1 ..];
                continue;
            }
            if (f.kind == 5) {
                pr.k += f.off;
                pr.mt = pr.mt orelse pr.targ;
                pr.g = f.ng;
                pr.targ = f.targ;
                path = path[d + 1 ..];
                continue;
            }
            if (f.kind == 3 and !f.arr and self.struct_items.contains(f.ty)) {
                pr.k += f.off;
                return .{ .inner = try self.bWalk(try self.blayout(f.ty, at), pr, path[d + 1 ..], at) };
            }
            return .{ .gen = .{ .pr = pr, .rest = path } };
        }
        return .{ .gen = .{ .pr = pr, .rest = path } };
    }

    /// the words of a region of a generic struct with elements of size size (st_words)
    fn gsWords(g: GStruct, size: i64) i64 {
        if (g.w6 == 0 and g.w7 == 0) return g.w4 + ((g.w5 * size + 7) >> 3);
        return g.w4 + g.w6 + (((g.w5 + 7) >> 3) + g.w7) * size;
    }

    /// the place of each region of a generic struct in the shared region, and that region (gn_layout)
    fn gsPools(self: *Lower) Error!void {
        // a `unique` struct is a region by itself (D-A4)
        for (self.file.items) |*it| if (it.data == .struct_) for (it.data.struct_.fields) |f| if (std.mem.indexOfScalar(u8, f.ty, '<')) |lt| {
            if (self.gsIndex(f.ty[0..lt])) |g| if (self.gstructs.items[g].own & 2 != 0) return self.failD(f.ty_pos, "a `unique` struct is an arena by itself, not a field of another struct:", f.ty[0..lt]);
        };
        for (self.fns.items) |fi| if (!fi.imported) try self.opqLits(fi.decl.unit, fi.decl.body);
        var w: i64 = 0;
        for (self.pools.items) |*pl| {
            if (pl.bs) |bn| {
                pl.word = w;
                w += (try self.blayout(bn, pl.pos)).words * pl.n;
                continue;
            }
            pl.targ = self.gnTarg(pl.arg) orelse return self.failD(pl.arg_pos, "unknown type", pl.arg);
            if (pl.targ >= 18) return self.failD(pl.arg_pos, "an enum is not an element type of a generic struct yet:", pl.arg);
            if (pl.targ >= 2 and self.gnHasArr(self.rec_order.items[@intCast(pl.targ - 2)])) return self.failD(pl.arg_pos, "a record with an array field is not a type argument:", pl.arg);
            if (self.gstructs.items[pl.g].own & 2 != 0) for (self.pools.items) |o| {
                if (std.mem.eql(u8, o.name, pl.name)) break;
                if (o.bs == null and o.g == pl.g and o.targ == pl.targ) return self.failD(pl.pos, "a `unique` struct has one arena for each type argument, this is a second one:", origName(pl.name));
            };
            pl.word = w;
            w += gsWords(self.gstructs.items[pl.g], self.gnSize(pl.targ));
        }
        try self.bvScan(&w);
        if (self.gstructs.items.len == 0) return;
        if (w == 0) w = 1;
        var sl: i64 = 63;
        while (sl >= 0) : (sl -= 1) {
            var used = false;
            for (self.regions.items) |o| if (o.slot == sl) {
                used = true;
            };
            if (!used) break;
        }
        const t = try self.fmt("{d}", .{w});
        self.gs_region = self.regions.items.len;
        try self.regions.append(self.alloc, .{ .name = "", .ty = .i64, .slot = sl, .lo = w, .hi = w, .lo_text = t, .hi_text = t, .io = .plain, .pos = self.gstructs.items[0].pos });
        // the f64 twin of the shared region, when a bound struct holds an f64 array (G_AF64): same words, f64 cells
        var af = false;
        for (self.pools.items) |pl| if (pl.bs) |bn| {
            if (self.bF64(try self.blayout(bn, pl.pos))) af = true;
        };
        for (self.gstructs.items) |gs| for (gs.fields) |f| if (f.kind == 3) {
            if (f.arr and std.mem.eql(u8, f.ty, "f64")) af = true;
            if (!f.arr and self.struct_items.contains(f.ty) and self.bF64(try self.blayout(f.ty, gs.pos))) af = true;
        };
        var it = self.bvals.valueIterator();
        while (it.next()) |bv| if (self.bF64(try self.blayout(bv.name, bv.pos))) {
            af = true;
        };
        if (af) {
            var s2: i64 = 63;
            while (s2 >= 0) : (s2 -= 1) {
                var used = false;
                for (self.regions.items) |o| if (o.slot == s2) {
                    used = true;
                };
                if (!used) break;
            }
            self.gs_f64 = self.regions.items.len;
            try self.regions.append(self.alloc, .{ .name = "", .ty = .f64, .slot = s2, .lo = w, .hi = w, .lo_text = t, .hi_text = t, .io = .plain, .pos = self.gstructs.items[0].pos });
        }
    }

    fn bF64(self: *Lower, lay: *BLayout) bool {
        for (lay.fields) |f| switch (f.kind) {
            .arr => if (std.mem.eql(u8, f.ty, "f64")) return true,
            .bound => if (self.bF64(f.sub.?)) return true,
            .rec => if (f.rec.?.fwords > 0) return true,
            else => {},
        };
        return false;
    }

    fn gsF64Slot(self: *Lower) i64 {
        return self.regions.items[self.gs_f64.?].slot;
    }

    fn gsSlot(self: *Lower) i64 {
        return self.regions.items[self.gs_region.?].slot;
    }

    /// a name of a region of a generic struct: a pool region or a parameter of the function
    fn poolRef(self: *Lower, name: []const u8) ?PoolRef {
        if (self.lookup(name)) |b| {
            if (b.pool) |pt| return .{ .g = @intCast(pt[0]), .targ = pt[1], .base = b.op, .region = false };
            return null;
        }
        for (self.pools.items) |pl| if (pl.bs == null and std.mem.eql(u8, pl.name, name)) return .{ .g = pl.g, .targ = pl.targ, .base = self.lit(self.fmt("{d}", .{pl.word}) catch "0", pl.word), .region = true };
        return null;
    }

    // ---------------------------------------------------------------- bound structs (D-D58 to D-D70)

    /// the cells of the values of bound structs, after the regions, in the order of the functions: parameters, result, lets (av_setup)
    fn bvScan(self: *Lower, w: *i64) Error!void {
        for (self.fns.items) |*fi| {
            if (fi.imported) continue;
            const d = fi.decl;
            var seen: std.ArrayList(RecSeen) = .empty;
            for (d.params) |*p| if (p.rec) |rn| {
                try seen.append(self.alloc, .{ .name = p.name, .rec = rn });
                if (self.isBound(rn)) try self.bvNew(@intFromPtr(p), rn, p.pos, p.name, w);
            };
            if (d.ret_rec) |rn| if (self.isBound(rn)) try self.bvNew(@intFromPtr(d), rn, d.name_pos, d.name, w);
            try self.bvBlock(d.body, &seen, w);
        }
    }

    fn bvNew(self: *Lower, key: usize, name: []const u8, at: Pos, what: []const u8, w: *i64) Error!void {
        const lay = try self.blayout(name, at);
        if (self.holdsOpaque(lay)) return self.failD(at, "a struct that holds an `opaque` struct stays in an arena, it is not a variable, a parameter or a result:", origName(what));
        try self.bvals.put(self.alloc, key, .{ .word = w.*, .name = name, .pos = at });
        w.* += lay.words;
    }

    fn bvBlock(self: *Lower, list: []const ast.Stmt, seen: *std.ArrayList(RecSeen), w: *i64) Error!void {
        for (list) |*st| switch (st.data) {
            .let => |l| {
                if (self.letRec(l, seen.items)) |rn| {
                    try seen.append(self.alloc, .{ .name = l.name, .rec = rn });
                    if (self.isBound(rn)) try self.bvNew(@intFromPtr(st), rn, l.name_pos, l.name, w);
                }
            },
            .if_ => |x| {
                try self.bvBlock(x.then, seen, w);
                if (x.els) |e| try self.bvBlock(e, seen, w);
            },
            .while_ => |x| try self.bvBlock(x.body, seen, w),
            .loop => |x| try self.bvBlock(x.body, seen, w),
            .switch_ => |x| {
                for (x.arms) |a| try self.bvBlock(a.body, seen, w);
                if (x.els) |e| try self.bvBlock(e, seen, w);
            },
            .lease => |x| try self.bvBlock(x.body, seen, w),
            else => {},
        };
    }

    /// `let x = V`, x a value of a bound struct
    fn bvLet(self: *Lower, name: []const u8, ie: *const ast.Expr, bv: BVal) Error!void {
        try self.bvInto(bv, ie, false);
        _ = self.f_bvmv.remove(bv.word);
        try self.bind(.{ .name = name, .kind = .label, .op = .{ .text = "", .ty = .i64 }, .is_let = true, .bv = bv });
    }

    /// the value x into the cells of dst: a literal is written there, a call's result and a named value copied
    fn bvInto(self: *Lower, dst: BVal, x: *const ast.Expr, ret: bool) Error!void {
        const lay = try self.blayout(dst.name, dst.pos);
        switch (x.data) {
            .rec_lit => |rl| {
                if (!std.mem.eql(u8, rl.name, dst.name)) return self.failD(x.pos, "the record value has another type than the one expected here:", rl.name);
                try self.bvClear(dst.word, lay.words);
                try self.bvFill(x, lay, dst.word);
                return;
            },
            .call => |c| if (self.fn_index.get(c.name)) |fx| {
                const fi = &self.fns.items[fx];
                if (fi.decl.ret_rec) |rr| {
                    if (!std.mem.eql(u8, rr, dst.name)) return self.failD(c.name_pos, "the record value has another type than the one expected here:", c.name);
                    _ = try self.userCall(x, fi, c.args, .discard);
                    try self.bvCopy(self.bvals.get(@intFromPtr(fi.decl)).?, dst);
                    return;
                }
            },
            else => {},
        }
        try self.bvCopy(try self.bvTake(x, dst.name, ret), dst);
    }

    /// the value of a bound struct that x names, moved out
    fn bvTake(self: *Lower, x: *const ast.Expr, want: []const u8, ret: bool) Error!BVal {
        _ = ret;
        const msg = "expected a record value (a literal `NAME { f: e, .. }`, the name of a record value or a call that returns one):";
        if (x.data != .name) return self.failD(x.pos, msg, exprText(x));
        const b = self.lookup(x.data.name) orelse return self.failD(x.pos, msg, x.data.name);
        const bv = b.bv orelse return self.failD(x.pos, msg, x.data.name);
        if (!std.mem.eql(u8, bv.name, want)) return self.failD(x.pos, "the record value has another type than the one expected here:", x.data.name);
        if (self.opts.check and self.f_bvmv.contains(bv.word)) return self.failD(x.pos, "use of a record value that was moved:", x.data.name);
        try self.f_bvmv.put(self.alloc, bv.word, {});
        return bv;
    }

    /// the cells of src copied into the cells of dst (av_cells)
    fn bvCopy(self: *Lower, src: BVal, dst: BVal) Error!void {
        const n = (try self.blayout(dst.name, dst.pos)).words;
        try self.avRun(src.word, dst.word, n, false);
        if (self.gs_f64 != null) try self.avRun(src.word, dst.word, n, true);
    }

    /// a literal of an `opaque` struct outside its module (D-A5), before any other check of the values (parse1)
    fn opqLits(self: *Lower, unit: usize, list: []const ast.Stmt) Error!void {
        for (list) |*st| switch (st.data) {
            .let => |l| try self.opqLit(unit, l.init),
            .ret => |r| if (r) |x| try self.opqLit(unit, x),
            .if_ => |x| {
                try self.opqLits(unit, x.then);
                if (x.els) |e| try self.opqLits(unit, e);
            },
            .while_ => |x| try self.opqLits(unit, x.body),
            .loop => |x| try self.opqLits(unit, x.body),
            .switch_ => |x| {
                for (x.arms) |a| try self.opqLits(unit, a.body);
                if (x.els) |e| try self.opqLits(unit, e);
            },
            .lease => |x| try self.opqLits(unit, x.body),
            else => {},
        };
    }

    fn opqLit(self: *Lower, unit: usize, x: *const ast.Expr) Error!void {
        if (x.data != .rec_lit) return;
        const rl = x.data.rec_lit;
        if (std.mem.indexOfScalar(u8, rl.name, '<')) |lt| if (self.gsIndex(rl.name[0..lt])) |g| {
            const gs = self.gstructs.items[g];
            if (gs.own & 1 != 0 and gs.unit != unit) return self.failD(x.pos, "a value of an `opaque` struct is written only in the module that declares the struct:", gs.name);
        };
        for (rl.fields) |f| try self.opqLit(unit, f.value);
    }

    /// a bound struct holds an `opaque` struct at some depth
    fn holdsOpaque(self: *Lower, lay: *BLayout) bool {
        for (lay.fields) |f| switch (f.kind) {
            .gen => if (self.gstructs.items[f.g].holds) return true,
            .bound => if (self.holdsOpaque(f.sub.?)) return true,
            else => {},
        };
        return false;
    }

    /// a field of an `opaque` struct is used only in its module (D-A5)
    fn opaqueUse(self: *Lower, g: usize, at: Pos, text: []const u8) Error!void {
        const gs = self.gstructs.items[g];
        if (gs.own & 1 == 0) return;
        const u = if (self.f) |fi| fi.decl.unit else 0;
        if (u != gs.unit) return self.failD(at, "a field of an `opaque` struct is used only in the module that declares the struct:", text);
    }

    /// the cells of a value made empty (av_cells with no source)
    fn bvClear(self: *Lower, word: i64, n: i64) Error!void {
        try self.avRun(null, word, n, false);
        if (self.gs_f64 != null) try self.avRun(null, word, n, true);
    }

    /// the n cells from src (none: zero) to dst, in the shared region or its f64 twin (av_run): one by one up to 32,
    /// else in a loop whose counter is named after the first generic struct
    fn avRun(self: *Lower, src: ?i64, dst: i64, n: i64, f64_: bool) Error!void {
        const slot = if (f64_) self.gsF64Slot() else self.gsSlot();
        const lane: []const u8 = if (f64_) "f64x1" else "i64x1";
        if (n <= 32) {
            var k: i64 = 0;
            while (k < n) : (k += 1) {
                var v: Op = undefined;
                if (src) |sw| {
                    v = try self.node(.none, if (f64_) .f64 else .i64, "RegionLoad {s} {d} {d}", .{ lane, slot, sw + k });
                } else if (f64_) {
                    v = try self.node(.none, .f64, "Cast f64x1 0", .{});
                } else v = self.lit("0", 0);
                try self.emitLine("RegionStore {s} {d} {d} {s}", .{ lane, slot, dst + k, v.text });
            }
            return;
        }
        const ls = self.f_next_slot;
        const nm = try self.uniqueLocal(origName(self.gstructs.items[0].name));
        try self.emitLine("local %{s} = {d}", .{ nm, ls });
        try self.emitLine("%{s} = 0", .{nm});
        try self.emitLine("Block", .{});
        const lab = self.newProofLabel();
        const posn = self.proofPos(lab);
        try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=loop_bound target=0 lo=0 hi={d} witness=0", .{ lab, n }));
        try self.emitLine("Loop proof={d}", .{posn});
        const c = try self.node(.none, .bool, "CmpLt %{s} {d}", .{ nm, n });
        const nc = try self.node(.none, .bool, "MaskNot {s}", .{c.text});
        try self.emitLine("BrIf {s} 1", .{nc.text});
        var v: Op = undefined;
        if (src) |sw| {
            const from = try self.node(.none, .i64, "Add %{s} {d}", .{ nm, sw });
            v = try self.node(.none, if (f64_) .f64 else .i64, "RegionLoad {s} {d} {s}", .{ lane, slot, from.text });
        } else if (f64_) {
            v = try self.node(.none, .f64, "Cast f64x1 0", .{});
        } else v = self.lit("0", 0);
        const to = try self.node(.none, .i64, "Add %{s} {d}", .{ nm, dst });
        try self.emitLine("RegionStore {s} {d} {s} {s}", .{ lane, slot, to.text, v.text });
        try self.emitLine("%{s} = Add %{s} 1", .{ nm, nm });
        try self.emitLine("Br 0", .{});
        try self.emitLine("End", .{});
        try self.emitLine("End", .{});
    }

    /// a struct literal into the cells of a bound struct at word (av_fill)
    fn bvFill(self: *Lower, x: *const ast.Expr, lay: *BLayout, word: i64) Error!void {
        const rl = x.data.rec_lit;
        const slot = self.gsSlot();
        for (rl.fields, 0..) |fi, k| {
            var found: ?BField = null;
            for (lay.fields) |f| if (std.mem.eql(u8, f.name, fi.name)) {
                found = f;
            };
            const f = found orelse return self.failD(fi.pos, "no such field in the record:", fi.name);
            for (rl.fields[0..k]) |o| if (std.mem.eql(u8, o.name, fi.name)) return self.failD(fi.pos, "duplicate record field", fi.name);
            const v = fi.value;
            const at = word + f.off;
            switch (f.kind) {
                .arr => {
                    if (v.data != .arr_lit) return self.failD(fi.pos, "this field takes an array literal, `[e; N]` or `[a, b, ..]`:", fi.name);
                    try self.arrFill(v, .{ .name = f.name, .ty = f.ty, .arr = f.n, .sub = null, .cell = 0, .fcell = 0 }, f.n, if (std.mem.eql(u8, f.ty, "f64")) self.gsF64Slot() else slot, @intCast(at));
                },
                .rec => {
                    if (v.data != .rec_lit or !std.mem.eql(u8, v.data.rec_lit.name, f.ty)) return self.failD(fi.pos, "the value of this field is a record literal:", fi.name);
                    try self.bvRecFill(v, f.rec.?, at);
                },
                .bound => {
                    if (v.data != .rec_lit or !std.mem.eql(u8, v.data.rec_lit.name, f.ty)) return self.failD(fi.pos, "the value of this field is a record literal:", fi.name);
                    try self.bvFill(v, f.sub.?, at);
                },
                .gen => {
                    if (v.data != .rec_lit or !std.mem.eql(u8, v.data.rec_lit.name, f.ty)) return self.failD(fi.pos, "the value of this field is a record literal:", fi.name);
                    try self.bvGenFill(v, f, at);
                },
                .scalar => {
                    if (v.data == .arr_lit) return self.failD(fi.pos, "an array literal is the value of an array field only:", fi.name);
                    var xv = try self.expr(v, .none);
                    if (xv.ty == .u8) xv = try self.node(.none, .i64, "Cast {s}", .{xv.text});
                    try self.emitLine("RegionStore i64x1 {d} {d} {s}", .{ slot, at, xv.text });
                },
            }
        }
        if (rl.fields.len != lay.fields.len) return self.failD(x.pos, "a record literal gives every field a value, a field is missing in", rl.name);
    }

    /// a literal of a plain struct inside a bound struct: its cells at word
    fn bvRecFill(self: *Lower, x: *const ast.Expr, lay: *Layout, word: i64) Error!void {
        const rl = x.data.rec_lit;
        const slot = self.gsSlot();
        for (rl.fields, 0..) |fi, k| {
            var found: ?SField = null;
            for (lay.fields) |f| if (std.mem.eql(u8, f.name, fi.name)) {
                found = f;
            };
            const f = found orelse return self.failD(fi.pos, "no such field in the record:", fi.name);
            for (rl.fields[0..k]) |o| if (std.mem.eql(u8, o.name, fi.name)) return self.failD(fi.pos, "duplicate record field", fi.name);
            const v = fi.value;
            const at = word + @as(i64, @intCast(f.cell));
            if (f.arr) |n| {
                if (v.data != .arr_lit) return self.failD(fi.pos, "this field takes an array literal, `[e; N]` or `[a, b, ..]`:", fi.name);
                try self.arrFill(v, f, n, slot, @intCast(at));
                continue;
            }
            if (f.sub) |sub| {
                if (v.data != .rec_lit) return self.failD(fi.pos, "the value of this field is a record literal:", fi.name);
                try self.bvRecFill(v, sub, at);
                continue;
            }
            var xv = try self.expr(v, .none);
            if (xv.ty == .u8) xv = try self.node(.none, .i64, "Cast {s}", .{xv.text});
            try self.emitLine("RegionStore i64x1 {d} {d} {s}", .{ slot, at, xv.text });
        }
        if (rl.fields.len != lay.fields.len) return self.failD(x.pos, "a record literal gives every field a value, a field is missing in", rl.name);
    }

    /// a literal of a struct with a type argument inside a bound struct (av_fill, av_tarr)
    fn bvGenFill(self: *Lower, x: *const ast.Expr, f: BField, word: i64) Error!void {
        const rl = x.data.rec_lit;
        const g = self.gstructs.items[f.g];
        if (g.own & 1 != 0 and (if (self.f) |fi| fi.decl.unit else 0) != g.unit) return self.failD(x.pos, "a value of an `opaque` struct is written only in the module that declares the struct:", g.name);
        const slot = self.gsSlot();
        const sz = self.gnSize(f.targ);
        for (rl.fields, 0..) |fi, k| {
            for (rl.fields[0..k]) |o| if (std.mem.eql(u8, o.name, fi.name)) return self.failD(fi.pos, "duplicate record field", fi.name);
            const gf = self.gsField(f.g, fi.name) orelse return self.failD(fi.pos, "no such field in the record:", fi.name);
            const v = fi.value;
            switch (gf.kind) {
                0 => {
                    var xv = try self.expr(v, .none);
                    if (xv.ty == .u8) xv = try self.node(.none, .i64, "Cast {s}", .{xv.text});
                    try self.emitLine("RegionStore i64x1 {d} {d} {s}", .{ slot, word + gf.off, xv.text });
                },
                1 => {
                    if (v.data != .arr_lit) return self.failD(fi.pos, "this field takes an array literal, `[e; N]` or `[a, b, ..]`:", fi.name);
                    try self.arrFill(v, .{ .name = fi.name, .ty = "i64", .arr = @intCast(gf.len), .sub = null, .cell = 0, .fcell = 0 }, @intCast(gf.len), slot, @intCast(word + gf.off));
                },
                else => {
                    if (v.data != .arr_lit) return self.failD(fi.pos, "this field takes an array literal, `[e; N]` or `[a, b, ..]`:", fi.name);
                    const al = v.data.arr_lit;
                    if (al.count) |c| if (al.elems.len == 1 and isZero(al.elems[0])) {
                        if (c != gf.len) return self.fail(v.pos, "the array literal has another length than the field");
                        continue;
                    };
                    const by = 8 * (word + g.w4) + gf.off * sz;
                    const ty: []const u8 = if (f.targ == 1) "u8" else if (f.targ == 0) "i64" else return self.failD(fi.pos, "the oracle fills only an i64 or u8 array of a generic struct yet:", fi.name);
                    if (@mod(by, 8) != 0) return self.failD(fi.pos, "the oracle fills only an array that starts a word yet:", fi.name);
                    try self.arrFill(v, .{ .name = fi.name, .ty = ty, .arr = @intCast(gf.len), .sub = null, .cell = 0, .fcell = 0 }, @intCast(gf.len), slot, @intCast(@divTrunc(by, 8)));
                },
            }
        }
        if (rl.fields.len != self.gsFieldCount(f.g)) return self.failD(x.pos, "a record literal gives every field a value, a field is missing in", rl.name);
    }

    /// a struct that holds, at any depth, a struct with a type argument
    fn isBound(self: *Lower, name: []const u8) bool {
        if (self.bound_memo.get(name)) |b| return b;
        const it = self.struct_items.get(name) orelse return false;
        const st = it.data.struct_;
        if (st.tparam != null) return false;
        self.bound_memo.put(self.alloc, name, false) catch return false;
        var b = false;
        for (st.fields) |f| if (f.arr == null and (std.mem.indexOfScalar(u8, f.ty, '<') != null or self.isBound(f.ty))) {
            b = true;
        };
        self.bound_memo.put(self.alloc, name, b) catch {};
        return b;
    }

    /// the layout of a bound struct in words: every field starts at a new word (D-D62)
    fn blayout(self: *Lower, name: []const u8, at: Pos) Error!*BLayout {
        if (self.blays.get(name)) |l| return l;
        const it = self.struct_items.get(name) orelse return self.failD(at, "unknown type", name);
        const st = it.data.struct_;
        var fl: std.ArrayList(BField) = .empty;
        var w: i64 = 0;
        for (st.fields) |f| {
            var bf: BField = .{ .name = f.name, .kind = .scalar, .ty = f.ty, .off = w, .words = 1, .pos = f.ty_pos };
            if (f.arr) |n| {
                bf.kind = .arr;
                bf.n = n;
                bf.words = if (std.mem.eql(u8, f.ty, "u8") or std.mem.eql(u8, f.ty, "bool")) @intCast((n + 7) >> 3) else @intCast(n);
            } else if (std.mem.indexOfScalar(u8, f.ty, '<')) |lt| {
                const gn = f.ty[0..lt];
                const arg = f.ty[lt + 1 .. f.ty.len - 1];
                const g = self.gsIndex(gn) orelse return self.failD(f.ty_pos, "unknown type", f.ty);
                const targ = self.gnTarg(arg) orelse return self.failD(f.ty_pos, "unknown type", arg);
                bf.kind = .gen;
                bf.g = g;
                bf.targ = targ;
                bf.words = gsWords(self.gstructs.items[g], self.gnSize(targ));
            } else if (self.isBound(f.ty)) {
                bf.kind = .bound;
                bf.sub = try self.blayout(f.ty, f.ty_pos);
                bf.words = bf.sub.?.words;
            } else if (self.structs.get(f.ty)) |lay| {
                bf.kind = .rec;
                bf.rec = lay;
                bf.words = @intCast(lay.cells);
            } else if (!scalarName(f.ty)) return self.failD(f.ty_pos, "unknown type", f.ty);
            w += bf.words;
            try fl.append(self.alloc, bf);
        }
        const l = try self.alloc.create(BLayout);
        l.* = .{ .name = name, .fields = fl.items, .words = w };
        try self.blays.put(self.alloc, name, l);
        return l;
    }

    fn boundPool(self: *Lower, name: []const u8) ?Pool {
        for (self.pools.items) |pl| if (pl.bs != null and std.mem.eql(u8, pl.name, name)) return pl;
        return null;
    }

    /// what a path inside a bound struct ends at
    const BAt = union(enum) {
        /// a scalar word: its address and its type
        word: struct { addr: Op, ty: []const u8 },
        /// an array field: its first word and the field
        arr: struct { addr: Op, f: SField },
        /// a struct with a type argument, and the rest of the path in it ("" for the struct itself)
        gen: struct { pr: PoolRef, rest: []const u8 },
    };

    /// the place of `R[i]` for a region of bound structs: `Mul i stride`, its first word pl.word
    fn bElem(self: *Lower, pl: Pool, idx: *const ast.Expr) Error!PoolRef {
        const lay = try self.blayout(pl.bs.?, pl.pos);
        const i = try self.expr(idx, .none);
        if (i.ty != .i64) return self.fail(idx.pos, "an index must be i64");
        if (i.lit) |v| {
            if (v < 0 or v >= pl.n) if (self.opts.check) return self.fail(idx.pos, try self.fmt("index {d} is past the end of the array `{s}` (length {d})", .{ v, origName(pl.name), pl.n }));
        } else if (!self.opts.proved) {
            const c = try self.node(.none, .bool, "CmpLtU {s} {d}", .{ i.text, pl.n });
            try self.ckTrap(c);
        }
        const m = try self.node(.none, .i64, "Mul {s} {d}", .{ i.text, lay.words });
        return .{ .g = 0, .targ = 0, .base = m, .region = false, .k = pl.word, .force = true };
    }

    /// the end of the field path `path` (dotted) in the bound struct lay placed at pr
    fn bWalk(self: *Lower, lay0: *BLayout, pr0: PoolRef, path: []const u8, at: Pos) Error!BAt {
        var lay = lay0;
        var pr = pr0;
        var rest = path;
        while (true) {
            const d = std.mem.indexOfScalar(u8, rest, '.');
            const part = if (d) |x| rest[0..x] else rest;
            var found: ?BField = null;
            for (lay.fields) |f| if (std.mem.eql(u8, f.name, part)) {
                found = f;
            };
            const f = found orelse return self.failD(at, "no such field in the record:", path);
            pr.k += f.off;
            const tail: []const u8 = if (d) |x| rest[x + 1 ..] else "";
            switch (f.kind) {
                .bound => {
                    if (d == null) return self.failD(at, "a field that holds a record is not a value, name one of its fields:", path);
                    lay = f.sub.?;
                    rest = tail;
                    continue;
                },
                .gen => {
                    pr.g = f.g;
                    pr.targ = f.targ;
                    if (tail.len > 0) try self.opaqueUse(f.g, at, path);
                    return .{ .gen = .{ .pr = pr, .rest = tail } };
                },
                .rec => {
                    if (d == null) return self.failD(at, "a field that holds a record is not a value, name one of its fields:", path);
                    // a plain struct inside: its scalar field or its array field
                    const pa2 = self.recPath(f.rec.?, try self.fmt("x.{s}", .{tail}), at, false) catch null;
                    if (pa2) |p2| {
                        pr.k += @intCast(p2.off);
                        return .{ .word = .{ .addr = try self.gsBase(pr, 0), .ty = p2.f.ty } };
                    }
                    const p3 = try self.recPath(f.rec.?, try self.fmt("x.{s}", .{tail}), at, true);
                    pr.k += @intCast(p3.off);
                    return .{ .arr = .{ .addr = try self.gsBase(pr, 0), .f = p3.f } };
                },
                .scalar => {
                    if (d != null) return self.failD(at, "no such field in the record:", path);
                    return .{ .word = .{ .addr = try self.gsBase(pr, 0), .ty = f.ty } };
                },
                .arr => {
                    if (d != null) return self.failD(at, "no such field in the record:", path);
                    return .{ .arr = .{ .addr = try self.gsBase(pr, 0), .f = .{ .name = f.name, .ty = f.ty, .arr = f.n, .sub = null, .cell = 0, .fcell = 0 } } };
                },
            }
        }
    }

    /// an argument that is a struct with a type argument: a pool, a parameter, or a field of a bound struct (D-D65)
    fn poolArg(self: *Lower, a: *const ast.Expr) Error!?PoolRef {
        if (a.data == .name) {
            if (try self.bvAt(a.data.name, a.pos)) |b| if (b == .gen and b.gen.rest.len == 0) return b.gen.pr;
            if (std.mem.indexOfScalar(u8, a.data.name, '.')) |d| if (self.poolRef(a.data.name[0..d])) |pr| {
                const rest = try self.fmt("{s}.", .{a.data.name[d + 1 ..]});
                const w = try self.gsWalk(pr, rest, a.pos);
                if (w == .gen and w.gen.rest.len == 0) return w.gen.pr;
            };
            return self.poolRef(a.data.name);
        }
        if (a.data == .index and a.data.index.field != null and a.data.index.elem == null) if (self.boundPool(a.data.index.base) != null) {
            const b = (try self.bRegionAt(a)).?;
            if (b == .gen and b.gen.rest.len == 0) return b.gen.pr;
        };
        return null;
    }

    /// the errors of a path into a generic struct that is an argument: rux finds them before it looks at the call
    fn gsArgPath(self: *Lower, a: *const ast.Expr) Error!void {
        if (a.data != .name) return;
        const d = std.mem.indexOfScalar(u8, a.data.name, '.') orelse return;
        const pr = self.poolRef(a.data.name[0..d]) orelse return;
        const w = try self.gsWalk(pr, a.data.name[d + 1 ..], a.pos);
        if (w != .gen) return;
        if (self.gsField(w.gen.pr.g, w.gen.rest) == null) return self.failD(a.pos, "no such field in the generic struct:", origName(a.data.name));
        try self.opaqueUse(w.gen.pr.g, a.pos, origName(a.data.name));
    }

    /// `v.path` for a value v of a bound struct
    fn bvAt(self: *Lower, text: []const u8, at: Pos) Error!?BAt {
        const d = std.mem.indexOfScalar(u8, text, '.') orelse return null;
        const b = self.lookup(text[0..d]) orelse return null;
        const bv = b.bv orelse return null;
        if (self.opts.check and self.f_bvmv.contains(bv.word)) return self.failD(at, "use of a record value that was moved:", text);
        const pr: PoolRef = .{ .g = 0, .targ = 0, .base = self.lit(try self.fmt("{d}", .{bv.word}), bv.word), .region = true };
        return try self.bWalk(try self.blayout(bv.name, bv.pos), pr, text[d + 1 ..], at);
    }

    fn gsFieldCount(self: *Lower, g: usize) usize {
        return self.gstructs.items[g].fields.len;
    }

    /// `R[i].path` for a region of bound structs
    fn bRegionAt(self: *Lower, e: *const ast.Expr) Error!?BAt {
        if (e.data != .index) return null;
        const ix = e.data.index;
        const pl = self.boundPool(ix.base) orelse return null;
        const fp = ix.field orelse return self.failD(e.pos, "a field that holds a record is not a value, name one of its fields:", origName(ix.base));
        try self.declaredAbove(pl.name, pl.pos, ix.field_pos);
        const pr = try self.bElem(pl, ix.idx);
        return try self.bWalk(try self.blayout(pl.bs.?, pl.pos), pr, fp, ix.field_pos);
    }

    /// a read of a place in a bound struct; elem is the index of an array field
    fn bRead(self: *Lower, b: BAt, elem: ?*const ast.Expr, text: []const u8, at: Pos, dest: Dest) Error!Op {
        const slot = self.gsSlot();
        switch (b) {
            .word => |w| {
                if (elem != null) return self.failD(at, "this field is not an array:", text);
                return self.node(dest, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, w.addr.text });
            },
            .arr => |a| {
                const ej = elem orelse return self.failD(at, "an array field is not a value, name one of its elements:", text);
                const sl = if (std.mem.eql(u8, a.f.ty, "f64")) self.gsF64Slot() else slot;
                return self.fieldLoad(try self.elemAt(a.addr, a.f, sl, ej), dest);
            },
            .gen => |g| {
                if (g.rest.len == 0) return self.failD(at, "an arena of a generic struct is only passed to a function, not bound to a name:", text);
                return self.gsRead(g.pr, try self.fmt("x.{s}", .{g.rest}), at, elem, null, at, dest);
            },
        }
    }

    fn bWrite(self: *Lower, b: BAt, elem: ?*const ast.Expr, text: []const u8, at: Pos, compound: bool, bop: []const u8, lhs: *const ast.Expr, rhs: *const ast.Expr, op_pos: Pos) Error!void {
        const slot = self.gsSlot();
        switch (b) {
            .word => |w| {
                if (elem != null) return self.failD(at, "this field is not an array:", text);
                var v: Op = undefined;
                if (compound) {
                    const cur = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, w.addr.text });
                    const rv = try self.expr(rhs, .none);
                    v = try self.binaryOp(lhs, bop, cur, rv, .none);
                } else v = try self.expr(rhs, .none);
                if (v.ty == .u8) v = try self.node(.none, .i64, "Cast {s}", .{v.text});
                try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, w.addr.text, v.text });
            },
            .arr => |a| {
                const ej = elem orelse return self.failD(at, "an array field is not a value, name one of its elements:", text);
                const fa = try self.elemAt(a.addr, a.f, if (std.mem.eql(u8, a.f.ty, "f64")) self.gsF64Slot() else slot, ej);
                var v: Op = undefined;
                if (compound) {
                    const cur = try self.fieldLoad(fa, .none);
                    const rv = try self.expr(rhs, .none);
                    v = try self.binaryOp(lhs, bop, cur, rv, .none);
                } else v = try self.expr(rhs, .none);
                try self.fieldStore(fa, v);
            },
            .gen => |g| {
                if (g.rest.len == 0) return self.fail(at, "a field that holds a struct is not assigned as a whole, assign its fields");
                return self.gsWrite(g.pr, try self.fmt("x.{s}", .{g.rest}), at, elem, null, at, compound, bop, lhs, rhs, op_pos);
            },
        }
    }

    fn gsField(self: *Lower, g: usize, name: []const u8) ?GField {
        for (self.gstructs.items[g].fields) |f| if (std.mem.eql(u8, f.name, name)) return f;
        return null;
    }

    /// gn_base(more): the first word of the pool plus more
    fn gsBase(self: *Lower, pr: PoolRef, more: i64) Error!Op {
        if (pr.region and pr.targ != 63) {
            const v = pr.base.lit.? + pr.k + more + pr.m * self.gnSize(pr.mt orelse pr.targ);
            return self.lit(try self.fmt("{d}", .{v}), v);
        }
        var b = pr.base;
        if (pr.k + more != 0 or pr.force) b = try self.node(.none, .i64, "Add {s} {d}", .{ pr.base.text, pr.k + more });
        if (pr.m != 0) {
            const sz = try self.gsSize(pr.mt orelse pr.targ);
            const mm = try self.node(.none, .i64, "Mul {d} {s}", .{ pr.m, sz.text });
            b = try self.node(.none, .i64, "Add {s} {s}", .{ b.text, mm.text });
        }
        return b;
    }

    /// the size of the type argument: a literal, or the word of the descriptor of T
    fn gsSize(self: *Lower, targ: i64) Error!Op {
        if (targ == 63) return self.gnLoad(0, .none);
        const v = self.gnSize(targ);
        return self.lit(try self.fmt("{d}", .{v}), v);
    }

    /// an index into an array of length len: checked unless it is a literal in range (E_PIDX)
    fn gsIdx(self: *Lower, idx: *const ast.Expr, len: i64, what: []const u8) Error!Op {
        const i = try self.expr(idx, .none);
        if (i.ty != .i64) return self.fail(idx.pos, "an index must be i64");
        if (i.lit) |v| if (idx.data == .int) {
            if (v >= 0 and v < len) return i;
            if (self.opts.check) return self.fail(idx.pos, try self.fmt("index {d} is past the end of the array `{s}` (length {d})", .{ v, origName(what), len }));
        };
        if (!self.opts.proved) {
            const c = try self.node(.none, .bool, "CmpLtU {s} {d}", .{ i.text, len });
            try self.ckTrap(c);
        }
        return i;
    }

    const GsAddr = struct { word: Op, sh: ?Op, mk: ?Op, ty: T };

    /// the address of an element of a `[T; N]` field (gn_addr, gn_split): its word, and the shift and mask of its bytes
    fn gsElem(self: *Lower, pr: PoolRef, f: GField, idx: *const ast.Expr, what: []const u8, fld: ?[]const u8, fpos: Pos) Error!GsAddr {
        const g = self.gstructs.items[pr.g];
        var vt = pr.targ;
        var roff: i64 = 0;
        if (pr.targ < 2 or pr.targ == 63) {
            if (fld != null) return self.fail(fpos, "the element is not a record: the arena does not hold records");
        } else {
            const fl = fld orelse return self.failD(fpos, "the element is a record, name one of its fields:", what);
            const r = try self.gnRfield(pr.targ - 2, fl, fpos);
            roff = r[0];
            vt = r[1];
        }
        const b = try self.gsBase(pr, g.w4);
        var ad = try self.node(.none, .i64, "Mul {s} 8", .{b.text});
        if (f.off > 0) {
            const sz = try self.gsSize(pr.targ);
            const m = try self.node(.none, .i64, "Mul {d} {s}", .{ f.off, sz.text });
            ad = try self.node(.none, .i64, "Add {s} {s}", .{ ad.text, m.text });
        }
        const i = try self.gsIdx(idx, f.len, what);
        const sz = try self.gsSize(pr.targ);
        const m = try self.node(.none, .i64, "Mul {s} {s}", .{ i.text, sz.text });
        ad = try self.node(.none, .i64, "Add {s} {s}", .{ ad.text, m.text });
        if (roff > 0) ad = try self.node(.none, .i64, "Add {s} {d}", .{ ad.text, roff });
        if (pr.targ == 63) self.gn_v[self.f.?.idx] = true;
        const ty: T = if (vt == 63) .t else if (vt == 1) .u8 else .i64;
        const word = try self.node(.none, .i64, "ShrU {s} 3", .{ad.text});
        if (vt == 0) return .{ .word = word, .sh = null, .mk = null, .ty = ty };
        const lo = try self.node(.none, .i64, "BitAnd {s} 7", .{ad.text});
        const sh = try self.node(.none, .i64, "Shl {s} 3", .{lo.text});
        const sz2 = try self.gsSize(vt);
        const mk = try self.gnMask(sz2);
        return .{ .word = word, .sh = sh, .mk = mk, .ty = ty };
    }

    /// the byte offset and the type (0 i64, 1 u8) of a field path of an element that is the struct k (gn_rfield)
    fn gnRfield(self: *Lower, k0: i64, path: []const u8, at: Pos) Error![2]i64 {
        var k = k0;
        var off: i64 = 0;
        var rest = path;
        while (true) {
            const d = std.mem.indexOfScalar(u8, rest, '.');
            const nm = if (d) |x| rest[0..x] else rest;
            const st = self.struct_items.get(self.rec_order.items[@intCast(k)]).?.data.struct_;
            var fi: ?usize = null;
            for (st.fields, 0..) |f, i| if (std.mem.eql(u8, f.name, nm)) {
                fi = i;
            };
            const i = fi orelse return self.failD(at, "no such field in the record:", path);
            const c = self.gnCode(st.fields[i]);
            const dd = self.dso.get(2 + k) orelse 0;
            if (dd + 6 + i < self.dsw.items.len) off += self.dsw.items[dd + 6 + i];
            if (d == null) {
                if (c >= 2 and c != 62) return self.failD(at, "the path ends at a record, name one of its fields:", path);
                if (c == 62) return self.failD(at, "only an i64 or u8 field can be read or written:", path);
                return .{ off, c };
            }
            if (c < 2 or c == 62) return self.failD(at, "no such field in the record:", path);
            k = c - 2;
            rest = rest[d.? + 1 ..];
        }
    }

    /// a read of a pool path: `p.f` or `p.f[i]` (gn_node, gp_use, gn_elem)
    fn gsRead(self: *Lower, pr0: PoolRef, path: []const u8, pos: Pos, idx: ?*const ast.Expr, fld: ?[]const u8, fpos: Pos, dest: Dest) Error!Op {
        if (path[0] != 'x' or path[1] != '.') try self.opaqueUse(pr0.g, pos, origName(path));
        const d = std.mem.indexOfScalar(u8, path, '.').?;
        var pr = pr0;
        var fname = path[d + 1 ..];
        if (std.mem.indexOfScalar(u8, fname, '.') != null) switch (try self.gsWalk(pr, fname, pos)) {
            .inner => |b| return self.bRead(b, idx, path, pos, dest),
            .gen => |gx| {
                pr = gx.pr;
                fname = gx.rest;
                if (pr.g != pr0.g) try self.opaqueUse(pr.g, pos, origName(path));
            },
        };
        const f = self.gsField(pr.g, fname) orelse return self.failD(pos, "no such field in the generic struct:", origName(path));
        const slot = self.gsSlot();
        if (idx == null) {
            if (f.kind == 1 or f.kind == 2) return self.failD(pos, "this field is an array, index it:", path);
            const a = try self.gsBase(pr, f.off);
            return self.node(dest, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, a.text });
        }
        if (f.kind == 1) {
            const b = try self.gsBase(pr, f.off);
            const i = try self.gsIdx(idx.?, f.len, path);
            const a = try self.node(.none, .i64, "Add {s} {s}", .{ b.text, i.text });
            return self.node(dest, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, a.text });
        }
        if (f.kind == 3 and f.arr and !std.mem.eql(u8, f.ty, "f64")) {
            const at = try self.gsByteAddr(pr, f, idx.?, path);
            const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at[0].text });
            const sh = try self.node(.none, .i64, "ShrU {s} {s}", .{ w.text, at[1].text });
            const b = try self.node(.none, .i64, "BitAnd {s} 255", .{sh.text});
            return self.node(dest, if (std.mem.eql(u8, f.ty, "bool")) .bool else .u8, "Cast u8x1 {s}", .{b.text});
        }
        if (f.kind != 2) return self.failD(pos, "this field is not an array:", path);
        const at = try self.gsElem(pr, f, idx.?, path, fld, fpos);
        if (at.sh == null) return self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at.word.text });
        const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at.word.text });
        const a = try self.node(.none, .i64, "ShrU {s} {s}", .{ w.text, at.sh.?.text });
        if (at.ty == .u8) {
            const b = try self.node(.none, .i64, "BitAnd {s} {s}", .{ a.text, at.mk.?.text });
            return self.node(dest, .u8, "Cast u8x1 {s}", .{b.text});
        }
        return self.node(.none, at.ty, "BitAnd {s} {s}", .{ a.text, at.mk.?.text });
    }

    /// `byte_at(p.f[i], k)`: byte k of an element of a `[T; N]` field (D-D28, gn_byte)
    fn gsByteAt(self: *Lower, e: *const ast.Expr, args: []*ast.Expr) Error!GsAddr {
        const bad = "byte_at takes an element of a `[T; N]` field and a byte index:";
        if (args.len != 2 or args[0].data != .index) return self.failD(e.pos, bad, "byte_at");
        const ix = args[0].data.index;
        if (ix.field != null or ix.bound != null) return self.failD(e.pos, bad, "byte_at");
        const d = std.mem.indexOfScalar(u8, ix.base, '.') orelse return self.failD(e.pos, bad, "byte_at");
        const pr = self.poolRef(ix.base[0..d]) orelse return self.failD(e.pos, bad, "byte_at");
        const f = self.gsField(pr.g, ix.base[d + 1 ..]) orelse return self.failD(e.pos, bad, "byte_at");
        if (f.kind != 2) return self.failD(e.pos, bad, "byte_at");
        const g = self.gstructs.items[pr.g];
        const b = try self.gsBase(pr, g.w4);
        var ad = try self.node(.none, .i64, "Mul {s} 8", .{b.text});
        if (f.off > 0) {
            const sz = try self.gsSize(pr.targ);
            const m = try self.node(.none, .i64, "Mul {d} {s}", .{ f.off, sz.text });
            ad = try self.node(.none, .i64, "Add {s} {s}", .{ ad.text, m.text });
        }
        const i = try self.gsIdx(ix.idx, f.len, ix.base);
        const sz = try self.gsSize(pr.targ);
        const m = try self.node(.none, .i64, "Mul {s} {s}", .{ i.text, sz.text });
        ad = try self.node(.none, .i64, "Add {s} {s}", .{ ad.text, m.text });
        var j: Op = undefined;
        if (pr.targ == 63) {
            j = try self.expr(args[1], .none);
            if (j.ty != .i64) return self.fail(args[1].pos, "an index must be i64");
            if (!self.opts.proved) {
                const n = try self.gnLoad(0, .none);
                const c = try self.node(.none, .bool, "CmpLtU {s} {s}", .{ j.text, n.text });
                try self.ckTrap(c);
            }
        } else j = try self.gsIdx(args[1], self.gnSize(pr.targ), ix.base);
        ad = try self.node(.none, .i64, "Add {s} {s}", .{ ad.text, j.text });
        const word = try self.node(.none, .i64, "ShrU {s} 3", .{ad.text});
        const lo = try self.node(.none, .i64, "BitAnd {s} 7", .{ad.text});
        const sh = try self.node(.none, .i64, "Shl {s} 3", .{lo.text});
        const mk = try self.gnMask(self.lit("1", 1));
        return .{ .word = word, .sh = sh, .mk = mk, .ty = .u8 };
    }

    /// the store of a value of the bytes of an address (lower_pstore)
    fn gsPut(self: *Lower, at: GsAddr, v: Op) Error!void {
        const slot = self.gsSlot();
        const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at.word.text });
        const hole = try self.node(.none, .i64, "Shl {s} {s}", .{ at.mk.?.text, at.sh.?.text });
        const inv = try self.node(.none, .i64, "BitXor {s} -1", .{hole.text});
        const keep = try self.node(.none, .i64, "BitAnd {s} {s}", .{ w.text, inv.text });
        const low = try self.node(.none, .i64, "BitAnd {s} {s}", .{ v.text, at.mk.?.text });
        const put = try self.node(.none, .i64, "Shl {s} {s}", .{ low.text, at.sh.?.text });
        const all = try self.node(.none, .i64, "BitOr {s} {s}", .{ keep.text, put.text });
        try self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, at.word.text, all.text });
    }

    /// a write of a pool path (lower_assign_index, lower_pstore)
    fn gsWrite(self: *Lower, pr0: PoolRef, path: []const u8, pos: Pos, idx: ?*const ast.Expr, fld: ?[]const u8, fpos: Pos, compound: bool, bop: []const u8, lhs: *const ast.Expr, rhs: *const ast.Expr, op_pos: Pos) Error!void {
        if (path[0] != 'x' or path[1] != '.') try self.opaqueUse(pr0.g, pos, origName(path));
        const d = std.mem.indexOfScalar(u8, path, '.').?;
        var pr = pr0;
        var fname = path[d + 1 ..];
        if (std.mem.indexOfScalar(u8, fname, '.') != null) switch (try self.gsWalk(pr, fname, pos)) {
            .inner => |b| return self.bWrite(b, idx, path, pos, compound, bop, lhs, rhs, op_pos),
            .gen => |gx| {
                pr = gx.pr;
                fname = gx.rest;
                if (pr.g != pr0.g) try self.opaqueUse(pr.g, pos, origName(path));
            },
        };
        const f = self.gsField(pr.g, fname) orelse return self.failD(pos, "no such field in the generic struct:", origName(path));
        const slot = self.gsSlot();
        if (f.kind == 2) {
            if (idx == null) return self.failD(pos, "this field is an array, index it:", path);
            if (compound) return self.failD(op_pos, "an element of a generic struct is written with `=`:", bop);
            const at = try self.gsElem(pr, f, idx.?, path, fld, fpos);
            var v = try self.expr(rhs, .none);
            if (v.ty != at.ty) try self.soft(op_pos, "the types of the variable and the value differ");
            if (at.ty == .u8) v = try self.node(.none, .i64, "Cast {s}", .{v.text});
            if (at.sh == null) return self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, at.word.text, v.text });
            const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at.word.text });
            const hole = try self.node(.none, .i64, "Shl {s} {s}", .{ at.mk.?.text, at.sh.?.text });
            const inv = try self.node(.none, .i64, "BitXor {s} -1", .{hole.text});
            const keep = try self.node(.none, .i64, "BitAnd {s} {s}", .{ w.text, inv.text });
            const low = try self.node(.none, .i64, "BitAnd {s} {s}", .{ v.text, at.mk.?.text });
            const put = try self.node(.none, .i64, "Shl {s} {s}", .{ low.text, at.sh.?.text });
            const all = try self.node(.none, .i64, "BitOr {s} {s}", .{ keep.text, put.text });
            return self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, at.word.text, all.text });
        }
        if (f.kind == 3 and f.arr and !std.mem.eql(u8, f.ty, "f64")) {
            if (idx == null) return self.failD(pos, "this field is an array, index it:", path);
            const at = try self.gsByteAddr(pr, f, idx.?, path);
            var v: Op = undefined;
            if (compound) {
                const w0 = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at[0].text });
                const s0 = try self.node(.none, .i64, "ShrU {s} {s}", .{ w0.text, at[1].text });
                const b0 = try self.node(.none, .i64, "BitAnd {s} 255", .{s0.text});
                const cur = try self.node(.none, .u8, "Cast u8x1 {s}", .{b0.text});
                const rv = try self.expr(rhs, .none);
                v = try self.binaryOp(lhs, bop, cur, rv, .none);
            } else v = try self.expr(rhs, .none);
            const c = try self.node(.none, .i64, "Cast {s}", .{v.text});
            const low = try self.node(.none, .i64, "BitAnd {s} 255", .{c.text});
            const w = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, at[0].text });
            const hole = try self.node(.none, .i64, "Shl 255 {s}", .{at[1].text});
            const inv = try self.node(.none, .i64, "BitXor {s} -1", .{hole.text});
            const keep = try self.node(.none, .i64, "BitAnd {s} {s}", .{ w.text, inv.text });
            const put = try self.node(.none, .i64, "Shl {s} {s}", .{ low.text, at[1].text });
            const all = try self.node(.none, .i64, "BitOr {s} {s}", .{ keep.text, put.text });
            return self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, at[0].text, all.text });
        }
        var a: Op = undefined;
        if (f.kind == 1) {
            if (idx == null) return self.failD(pos, "this field is an array, index it:", path);
            const b = try self.gsBase(pr, f.off);
            const i = try self.gsIdx(idx.?, f.len, path);
            a = try self.node(.none, .i64, "Add {s} {s}", .{ b.text, i.text });
        } else {
            if (idx != null) return self.failD(pos, "this field is not an array:", path);
            a = try self.gsBase(pr, f.off);
        }
        if (compound) {
            const cur = try self.node(.none, .i64, "RegionLoad i64x1 {d} {s}", .{ slot, a.text });
            const rv = try self.expr(rhs, .none);
            const r = try self.binaryOp(lhs, bop, cur, rv, .none);
            return self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, a.text, r.text });
        }
        const v = try self.expr(rhs, .none);
        if (v.ty != .i64) try self.soft(op_pos, "the types of the variable and the value differ");
        return self.emitLine("RegionStore i64x1 {d} {s} {s}", .{ slot, a.text, v.text });
    }

    /// the word and the shift of a byte of a `[u8; N]` field of a generic struct
    fn gsByteAddr(self: *Lower, pr: PoolRef, f: GField, idx: *const ast.Expr, what: []const u8) Error![2]Op {
        const b = try self.gsBase(pr, f.off);
        const i = try self.gsIdx(idx, f.len, what);
        const lo = try self.node(.none, .i64, "BitAnd {s} 7", .{i.text});
        const sh = try self.node(.none, .i64, "Shl {s} 3", .{lo.text});
        const q = try self.node(.none, .i64, "ShrU {s} 3", .{i.text});
        const a = try self.node(.none, .i64, "Add {s} {s}", .{ b.text, q.text });
        return .{ a, sh };
    }

    /// the type argument named by a type: 0 i64, 1 u8, 2 + k a struct, 18 + k an enum, 63 the type parameter
    fn gnTarg(self: *Lower, name: []const u8) ?i64 {
        if (std.mem.eql(u8, name, "i64")) return 0;
        if (std.mem.eql(u8, name, "u8")) return 1;
        if (self.f) |fi| if (fi.decl.tparam) |tp| if (std.mem.eql(u8, tp, name)) return 63;
        for (self.rec_order.items, 0..) |r, k| if (std.mem.eql(u8, r, name)) return @intCast(2 + k);
        for (self.enum_order.items, 0..) |en, k| if (std.mem.eql(u8, en.data.enum_.name, name)) return @intCast(18 + k);
        return null;
    }

    fn gnPush(self: *Lower, v: i64) Error!usize {
        try self.dsw.append(self.alloc, v);
        return self.dsw.items.len - 1;
    }

    fn gnHead(self: *Lower, targ: i64, kind: i64, count: i64) Error!usize {
        const d = try self.gnPush(0);
        try self.dso.put(self.alloc, targ, d);
        _ = try self.gnPush(0);
        _ = try self.gnPush(kind);
        _ = try self.gnPush(count);
        _ = try self.gnPush(0);
        const ord: i64 = if (targ < 18) targ else targ - 18 + 2 + @as(i64, @intCast(self.rec_order.items.len));
        _ = try self.gnPush(ord);
        return d;
    }

    fn gnSize(self: *Lower, targ: i64) i64 {
        const d = self.dso.get(targ) orelse 0;
        return self.dsw.items[d];
    }

    /// the size and the alignment of a type argument before the table is made (gn_want_size)
    fn gnWant(self: *Lower, targ: i64, name: []const u8, at: Pos) Error![2]i64 {
        if (targ == 1) return .{ 1, 1 };
        if (targ == 0 or targ == 62) return .{ 8, 8 };
        if (targ >= 18) return self.failD(at, "an enum is not an element type of a generic struct yet:", name);
        const rn = self.rec_order.items[@intCast(targ - 2)];
        if (self.isBound(rn) or self.gnHasArr(rn)) return self.failD(at, "a record with an array field is not a type argument:", name);
        var size: i64 = 0;
        var al: i64 = 1;
        for (self.struct_items.get(rn).?.data.struct_.fields) |f| {
            const x = try self.gnWant(self.gnCode(f), f.ty, at);
            size = gnRound(size, x[1]) + x[0];
            al = @max(al, x[1]);
        }
        return .{ gnRound(size, al), al };
    }

    fn gnRound(x: i64, al: i64) i64 {
        return @divTrunc(x + al - 1, al) * al;
    }

    /// a struct whose layout holds an array, directly or in a nested struct: it has no fields in the table (D-D55)
    fn gnHasArr(self: *Lower, name: []const u8) bool {
        const it = self.struct_items.get(name) orelse return false;
        for (it.data.struct_.fields) |f| {
            if (f.arr != null) return true;
            if (self.struct_items.contains(f.ty) and self.gnHasArr(f.ty)) return true;
        }
        return false;
    }

    fn gnCode(self: *Lower, f: ast.StructField) i64 {
        if (f.arr != null) return 62;
        if (std.mem.eql(u8, f.ty, "i64")) return 0;
        if (std.mem.eql(u8, f.ty, "u8")) return 1;
        for (self.rec_order.items, 0..) |r, k| if (std.mem.eql(u8, r, f.ty)) return @intCast(2 + k);
        return 62;
    }

    /// the type descriptor table (D-D21): the count, then for i64, u8, each struct and each enum its declaration and its
    /// descriptor (size, alignment, kind, count, payload size, number, field offsets)
    fn gnBuild(self: *Lower) Error!void {
        _ = try self.gnPush(@intCast(2 + self.rec_order.items.len + self.enum_order.items.len));
        for (0..2) |a| {
            _ = try self.gnPush(0);
            _ = try self.gnPush(0);
            const d = try self.gnHead(@intCast(a), 0, 0);
            const sz: i64 = if (a == 0) 8 else 1;
            self.dsw.items[d] = sz;
            self.dsw.items[d + 1] = sz;
        }
        for (self.rec_order.items, 0..) |rn, k| {
            const st = self.struct_items.get(rn).?.data.struct_;
            // a bound struct is no type argument (D-D55): its entry has no fields
            const nf: usize = if (self.isBound(rn) or self.gnHasArr(rn)) 0 else st.fields.len;
            _ = try self.gnPush(1);
            _ = try self.gnPush(@intCast(nf));
            for (st.fields[0..nf]) |f| _ = try self.gnPush(self.gnCode(f));
            const d = try self.gnHead(@intCast(2 + k), 1, @intCast(nf));
            var at: i64 = 0;
            var al: i64 = 1;
            for (st.fields[0..nf]) |f| {
                const c = self.gnCode(f);
                var fs: i64 = 8;
                var fa: i64 = 8;
                if (c != 62) {
                    fs = self.gnSize(c);
                    fa = self.dsw.items[(self.dso.get(c) orelse 0) + 1];
                }
                at = gnRound(at, fa);
                _ = try self.gnPush(at);
                at += fs;
                if (al < fa) al = fa;
            }
            self.dsw.items[d] = gnRound(at, al);
            self.dsw.items[d + 1] = al;
        }
        for (self.enum_order.items, 0..) |it, k| {
            const en = it.data.enum_;
            _ = try self.gnPush(2);
            _ = try self.gnPush(@intCast(en.members.len));
            // a tagged union: the payload count of each member; its size is the tag and the largest payload
            var mx: i64 = 0;
            for (en.members, 0..) |_, i| {
                const a: i64 = if (en.arity.len > i) en.arity[i] else 0;
                mx = @max(mx, a);
                _ = try self.gnPush(a);
            }
            const d = try self.gnHead(@intCast(18 + k), 2, @intCast(en.members.len));
            self.dsw.items[d] = 8 * (1 + mx);
            self.dsw.items[d + 1] = 8;
            self.dsw.items[d + 4] = 8 * mx;
        }
    }

    /// the checks and the joins of the impls (D-D25), the table, and the functions that take values of T (D-D24)
    fn gnSetup(self: *Lower) Error!void {
        try self.gsNested();
        for (0..2) |pass| for (self.traits.items) |tr| for (0..2) |a| for (tr.ops, 0..) |*op, i| {
            const fname = tr.impl[a][i] orelse continue;
            const fx = self.fn_index.get(fname) orelse return self.failD(op.name_pos, "unknown function", fname);
            const f: *ast.Fn = @constCast(self.fns.items[fx].decl);
            if (pass == 0) {
                const at = f.name_pos;
                var hasrec = false;
                for (f.params) |p| if (p.rec != null or p.rp) {
                    hasrec = true;
                };
                if (f.tparam != null or hasrec or f.ret_rec != null or f.kind != .plain or f.exported or f.imported or f.pure) return self.failD(at, "the function of an impl is an ordinary function without type parameters or records:", fname);
                if (f.requires.len > 0) return self.failD(at, "the function of an impl takes its `requires` from the trait:", fname);
                const ctr = op.requires.len > 0 or op.ensures.len > 0;
                if (f.params.len != op.params.len or f.ret != op.ret) return self.failD(at, "the function of this impl has another signature than the operation of the trait:", fname);
                for (op.params, 0..) |pp, j| {
                    const w: ast.Ty = if (pp.ty == .t) (if (a == 0) .i64 else .u8) else pp.ty;
                    if (f.params[j].ty != w) return self.failD(at, "the function of this impl has another signature than the operation of the trait:", fname);
                    if (ctr and !std.mem.eql(u8, f.params[j].name, pp.name)) return self.failD(at, "the parameters of this function need the names of the trait, its contract uses them:", fname);
                }
            } else {
                var rq: std.ArrayList(*ast.Expr) = .empty;
                var k = op.requires.len;
                while (k > 0) : (k -= 1) try rq.append(self.alloc, op.requires[k - 1]);
                try rq.appendSlice(self.alloc, f.requires);
                f.requires = rq.items;
                var en: std.ArrayList(*ast.Expr) = .empty;
                k = op.ensures.len;
                while (k > 0) : (k -= 1) try en.append(self.alloc, op.ensures[k - 1]);
                try en.appendSlice(self.alloc, f.ensures);
                f.ensures = en.items;
            }
        };
        self.gn_v = try self.alloc.alloc(bool, self.fns.items.len);
        @memset(self.gn_v, false);
        if (!self.gn_use) return;
        try self.gnBuild();
        try self.data_lines.append(self.alloc, try self.gnHexLine());
        try self.gsPools();
        try self.owCheck();
        for (self.fns.items, 0..) |fi, f| {
            const d = fi.decl;
            var gsig = d.tparam != null;
            for (d.params) |p| if (p.gs != null) {
                gsig = true;
            };
            if (gsig) {
                if (d.kind != .plain or d.exported or d.imported or d.effects != null or d.effects_none or d.pure or d.ret_rec != null)
                    return self.failD(d.name_pos, "a generic function or a function that takes a generic struct is an ordinary function without `effects`:", d.name);
            }
            if (d.ret == .t) self.gn_v[f] = true;
            for (d.params) |p| if (p.ty == .t) {
                self.gn_v[f] = true;
            };
            if (d.tparam) |tp| {
                var calls: std.ArrayList(*const ast.Expr) = .empty;
                for (d.body) |*st| try stmtCalls(st, &calls, self.alloc);
                for (calls.items) |c| {
                    const n = c.data.call.name;
                    if (std.mem.eql(u8, n, tp) or (std.mem.eql(u8, n, "truncate_t") and !self.fn_index.contains(n))) self.gn_v[f] = true;
                }
            }
        }
    }

    // ---------------------------------------------------------------- ownership of the holders of an arena (D-A4 to D-A20, rx::ow_*)

    const MV_T: i64 = 4611686018427387904;
    const MV_ANY: i64 = 9223372036854775807;
    const MV_SH: u6 = 30;
    const OwTy = union(enum) { none, gen: struct { g: usize, targ: i64 }, bound: []const u8 };
    const K_OW_USED = "use of an `own` parameter after it was given away:";
    const K_OW_LENT = "an `own` parameter takes a place in an arena or an `own` parameter, not one that is only borrowed:";
    const K_OW_TWICE = "a parameter is passed twice in one call that has an `own` parameter:";
    const K_OW_SET = "a parameter that names an `opaque` struct or is `own` is not assigned:";
    const K_OW_MOVED = "use of a borrowed parameter after a call that moves the data of its pool, take it from its arena again:";
    const K_OW_ARG = "this call moves the data of a pool, so it is not an argument of a call that borrows from the pool:";
    const K_OW_MISS = "a function that calls a function with `moves` has the same `moves` in its own signature, it is missing for:";
    const K_OW_WORK = "a `worker`, `coro` or `kernel` function cannot reach an arena that holds an `opaque` struct:";

    fn owTarg(self: *Lower, arg: []const u8, f: *const ast.Fn) ?i64 {
        if (f.tparam) |tp| if (std.mem.eql(u8, tp, arg)) return 63;
        return self.gnTarg(arg);
    }

    fn owBrand(targ: i64) i64 {
        if (targ == 63) return MV_T;
        return @as(i64, 1) << @intCast(targ);
    }

    fn owParamTy(self: *Lower, p: *const ast.Param, f: *const ast.Fn) OwTy {
        if (p.gs) |gn| {
            const g = self.gsIndex(gn) orelse return .none;
            return .{ .gen = .{ .g = g, .targ = self.owTarg(p.gs_arg, f) orelse return .none } };
        }
        if (p.rec) |rn| if (self.isBound(rn)) return .{ .bound = rn };
        return .none;
    }

    fn owHolds(self: *Lower, t: OwTy) bool {
        return switch (t) {
            .none => false,
            .gen => |x| self.gstructs.items[x.g].holds,
            .bound => |n| self.holdsOpaque(self.blayout(n, .{ .line = 0, .col = 0 }) catch return false),
        };
    }

    fn owBorrows(self: *Lower, t: OwTy) i64 {
        if (!self.owHolds(t)) return 0;
        switch (t) {
            .bound => return MV_ANY,
            .gen => |x| {
                const m = self.gstructs.items[x.g].own;
                if (m & 2 != 0) return 0;
                if (m & 1 == 0) return MV_ANY;
                return owBrand(x.targ);
            },
            .none => return 0,
        }
    }

    fn owClash(moved: i64, held: i64) bool {
        if (moved == 0 or held == 0) return false;
        return (moved & held) != 0 or ((moved | held) & MV_T) != 0;
    }

    fn owJoin(a: i64, b: i64) i64 {
        if (a < 0) return b;
        if (b < 0) return a;
        return a | b;
    }

    /// the pool or the place of a bound struct that an argument names, and its type (ow_type)
    fn owType(self: *Lower, e: *const ast.Expr) OwTy {
        const f = self.ow_fn.?;
        switch (e.data) {
            .name => |n| {
                for (f.params) |*p| if (std.mem.eql(u8, p.name, n)) return self.owParamTy(p, f);
                for (self.pools.items) |pl| if (std.mem.eql(u8, pl.name, n)) {
                    if (pl.bs) |bn| return .{ .bound = bn };
                    return .{ .gen = .{ .g = pl.g, .targ = pl.targ } };
                };
                return .none;
            },
            .index => |ix| {
                const fp = ix.field orelse return .none;
                if (ix.elem != null) return .none;
                const pl = self.boundPool(ix.base) orelse return .none;
                var lay = self.blayout(pl.bs.?, pl.pos) catch return .none;
                var rest = fp;
                while (true) {
                    const d = std.mem.indexOfScalar(u8, rest, '.');
                    const part = if (d) |x| rest[0..x] else rest;
                    var found: ?BField = null;
                    for (lay.fields) |bf| if (std.mem.eql(u8, bf.name, part)) {
                        found = bf;
                    };
                    const bf = found orelse return .none;
                    switch (bf.kind) {
                        .gen => return if (d == null) .{ .gen = .{ .g = bf.g, .targ = bf.targ } } else .none,
                        .bound => {
                            if (d == null) return .{ .bound = bf.ty };
                            lay = bf.sub.?;
                            rest = rest[d.? + 1 ..];
                        },
                        else => return .none,
                    }
                }
            },
            else => return .none,
        }
    }

    /// the parameter of the checked function that a name means (its first part before a dot), with a type of a pool
    fn owParam(self: *Lower, name: []const u8) ?usize {
        const f = self.ow_fn.?;
        const head = if (std.mem.indexOfScalar(u8, name, '.')) |d| name[0..d] else name;
        for (f.params, 0..) |*p, k| {
            if (self.owParamTy(p, f) == .none and p.gs == null and p.rec == null) continue;
            if (p.gs == null and !(p.rec != null and self.isBound(p.rec.?))) continue;
            if (std.mem.eql(u8, p.name, head)) return k;
        }
        return null;
    }

    fn owBit(k: usize) i64 {
        return @as(i64, 1) << @intCast(k);
    }

    fn owUse(self: *Lower, name: []const u8, at: Pos, st: i64) Error!i64 {
        const k = self.owParam(name) orelse return st;
        if (st > 0) {
            if (st & owBit(k) != 0) return self.failD(at, K_OW_USED, name);
            if (st & (owBit(k) << MV_SH) != 0) return self.failD(at, K_OW_MOVED, name);
        }
        return st;
    }

    fn owMask(self: *Lower, name: []const u8) i64 {
        if (self.fn_index.get(name)) |c| return self.ow_masks[c];
        if (self.traitOp(name)) |ko| {
            var m: i64 = 0;
            const tr = self.traits.items[ko[0]];
            for (0..2) |a| if (tr.impl[a][ko[1]]) |fnm| if (self.fn_index.get(fnm)) |c| {
                m |= self.ow_masks[c];
            };
            return m;
        }
        return 0;
    }

    /// the pools whose data a call moves (ow_effect)
    fn owEffect(self: *Lower, e: *const ast.Expr) i64 {
        if (self.ow_v == 0) return 0;
        switch (e.data) {
            .call => |c| {
                const m = self.owMask(c.name);
                if (m & MV_T == 0) return m;
                if (self.fn_index.get(c.name)) |ci| {
                    const cd = self.fns.items[ci].decl;
                    for (cd.params, 0..) |*p, i| {
                        if (i >= c.args.len) break;
                        if (p.gs != null and (self.owTarg(p.gs_arg, cd) orelse -1) == 63) {
                            const t = self.owType(c.args[i]);
                            if (t == .gen) return (m ^ MV_T) | owBrand(t.gen.targ);
                        }
                    }
                }
                return m ^ MV_T;
            },
            .call_table => |ct| {
                var m: i64 = 0;
                for (self.tables.items) |t| if (std.mem.eql(u8, t.name, ct.table)) for (t.members) |mn| {
                    m |= self.owMask(mn);
                };
                return m;
            },
            else => return 0,
        }
    }

    fn owCallPos(e: *const ast.Expr) struct { pos: Pos, text: []const u8 } {
        return switch (e.data) {
            .call => |c| .{ .pos = c.name_pos, .text = written(e) },
            .call_table => |ct| .{ .pos = .{ .line = e.pos.line, .col = e.pos.col + 5 }, .text = ct.table },
            else => .{ .pos = e.pos, .text = "" },
        };
    }

    fn owStale(self: *Lower, st: i64, m: i64) i64 {
        if (m == 0 or st < 0) return st;
        const f = self.ow_fn.?;
        var out = st;
        for (f.params, 0..) |*p, k| if (owClash(m, self.owBorrows(self.owParamTy(p, f)))) {
            out |= owBit(k) << MV_SH;
        };
        return out;
    }

    fn owRun(self: *Lower, e: *const ast.Expr, st: i64) i64 {
        const m = self.owEffect(e);
        if (m != 0) {
            self.ow_m |= m;
            self.ow_t = e;
        }
        return self.owStale(st, m);
    }

    fn owList(self: *Lower, list: []const *ast.Expr, st0: i64) Error!i64 {
        var st = st0;
        for (list) |a| st = try self.owExpr(a, st);
        return st;
    }

    fn owName(self: *Lower, a: *const ast.Expr) ?usize {
        if (a.data != .name) return null;
        return self.owParam(a.data.name);
    }

    fn owCall(self: *Lower, e: *const ast.Expr, st0: i64) Error!i64 {
        const c = e.data.call;
        const before = self.ow_m;
        self.ow_m = 0;
        const st = try self.owList(c.args, st0);
        if (self.ow_m != 0) for (c.args) |a| if (owClash(self.ow_m, self.owBorrows(self.owType(a)))) {
            const t = owCallPos(self.ow_t.?);
            return self.failD(t.pos, K_OW_ARG, t.text);
        };
        self.ow_m |= before;
        const f = self.ow_fn.?;
        const cps: []const ast.Param = if (self.fn_index.get(c.name)) |ci| self.fns.items[ci].decl.params else &.{};
        var gone: i64 = 0;
        for (c.args, 0..) |a, i| {
            if (self.owName(a) != null) _ = try self.owUse(a.data.name, a.pos, st);
            if (i < cps.len and cps[i].own and cps[i].gs != null) {
                gone |= 1;
                if (self.owName(a)) |q| {
                    if (f.params[q].own) gone |= owBit(q) << 1 else return self.failD(a.pos, K_OW_LENT, a.data.name);
                }
            }
        }
        if (gone > 0) for (c.args, 0..) |a, i| {
            const p = self.owName(a) orelse continue;
            for (c.args[0..i]) |b| if (self.owName(b) == p) return self.failD(a.pos, K_OW_TWICE, a.data.name);
        };
        if (st < 0) return st;
        return self.owRun(e, st | (gone >> 1));
    }

    fn owExpr(self: *Lower, e: *const ast.Expr, st: i64) Error!i64 {
        switch (e.data) {
            .name => |n| return self.owRun(e, try self.owUse(n, e.pos, st)),
            .call => return self.owCall(e, st),
            .binary => |b| return self.owExpr(b.b, try self.owExpr(b.a, st)),
            .unary => |u| return self.owExpr(u.a, st),
            .index => |ix| {
                var s2 = try self.owUse(ix.base, ix.base_pos, st);
                s2 = try self.owExpr(ix.idx, s2);
                if (ix.elem) |el| s2 = try self.owExpr(el, s2);
                return s2;
            },
            .call_table => |ct| return self.owRun(e, try self.owList(ct.args, try self.owExpr(ct.idx, st))),
            .value_if => |v| {
                const c = try self.owExpr(v.cond, st);
                return owJoin(try self.owExpr(v.a, c), try self.owExpr(v.b, c));
            },
            .rec_lit => |r| {
                var s2 = st;
                for (r.fields) |fi| s2 = try self.owExpr(fi.value, s2);
                return s2;
            },
            .arr_lit => |a| return self.owList(a.elems, st),
            else => return st,
        }
    }

    fn owBlock(self: *Lower, list: []const ast.Stmt, st0: i64) Error!i64 {
        var st = st0;
        for (list) |*s| st = try self.owStmt(s, st);
        return st;
    }

    fn owJump(self: *Lower, is_break: bool, label: ?[]const u8, cond: ?*const ast.Expr, st: i64) Error!i64 {
        const at = if (cond) |c| try self.owExpr(c, st) else st;
        if (at > 0) {
            const far = label != null;
            if (far or is_break) self.ow_a |= at;
            if (far or !is_break) self.ow_c |= at;
            if (far) self.ow_b |= at;
        }
        if (cond == null) return -1;
        return at;
    }

    fn owLoop(self: *Lower, cond: ?*const ast.Expr, body: []const ast.Stmt, st: i64) Error!i64 {
        const brk = self.ow_a;
        const far = self.ow_b;
        const cont = self.ow_c;
        var head = st;
        var out = st;
        var i: usize = 0;
        while (i < 2 and st >= 0) : (i += 1) {
            self.ow_a = 0;
            self.ow_b = 0;
            self.ow_c = 0;
            if (cond) |c| head = try self.owExpr(c, head);
            const end = try self.owBlock(body, head);
            out = self.ow_a;
            if (cond != null) out |= head;
            head = owJoin(st, end) | self.ow_c;
        }
        self.ow_a = brk | self.ow_b;
        self.ow_c = cont | self.ow_b;
        self.ow_b = far | self.ow_b;
        return out;
    }

    fn owStmt(self: *Lower, s: *const ast.Stmt, st: i64) Error!i64 {
        switch (s.data) {
            .let => |l| return self.owExpr(l.init, st),
            .var_ => |v| return if (v.init) |x| self.owExpr(x, st) else st,
            .expr => |e| return self.owExpr(e, st),
            .assign => |a| {
                if (self.owName(a.lhs)) |k| {
                    const f = self.ow_fn.?;
                    const p = &f.params[k];
                    const own = p.own or self.owHolds(self.owParamTy(p, f));
                    if (own and std.mem.eql(u8, p.name, a.lhs.data.name)) return self.failD(a.lhs.pos, K_OW_SET, a.lhs.data.name);
                }
                return self.owExpr(a.lhs, try self.owExpr(a.rhs, st));
            },
            .if_ => |x| {
                const c = try self.owExpr(x.cond, st);
                return owJoin(try self.owBlock(x.then, c), if (x.els) |e| try self.owBlock(e, c) else c);
            },
            .while_ => |x| return self.owLoop(x.cond, x.body, st),
            .loop => |x| return self.owLoop(null, x.body, st),
            .break_ => |b| return self.owJump(true, b.label, b.cond, st),
            .continue_ => |b| return self.owJump(false, b.label, b.cond, st),
            .ret => |r| {
                if (r) |x| _ = try self.owExpr(x, st);
                return -1;
            },
            .switch_ => |x| {
                const c = try self.owExpr(x.value, st);
                var out = if (x.els) |e| try self.owBlock(e, c) else c;
                for (x.arms) |a| out = owJoin(out, try self.owBlock(a.body, c));
                return out;
            },
            .lease => |x| return self.owBlock(x.body, st),
        }
    }

    const OwCalls = struct {
        lw: *Lower,
        f: usize,
        need: bool,
        all: *i64,
        fn visit(ctx: OwCalls, e: *const ast.Expr) Error!void {
            try ctx.lw.owCallsIn(e, ctx);
        }
    };

    fn owCallsIn(self: *Lower, e: *const ast.Expr, ctx: OwCalls) Error!void {
        switch (e.data) {
            .call => |c| for (c.args) |a| try self.owCallsIn(a, ctx),
            .call_table => |ct| {
                try self.owCallsIn(ct.idx, ctx);
                for (ct.args) |a| try self.owCallsIn(a, ctx);
            },
            .binary => |b| {
                try self.owCallsIn(b.a, ctx);
                try self.owCallsIn(b.b, ctx);
            },
            .unary => |u| try self.owCallsIn(u.a, ctx),
            .index => |ix| {
                try self.owCallsIn(ix.idx, ctx);
                if (ix.elem) |el| try self.owCallsIn(el, ctx);
            },
            .value_if => |v| {
                try self.owCallsIn(v.cond, ctx);
                try self.owCallsIn(v.a, ctx);
                try self.owCallsIn(v.b, ctx);
            },
            .rec_lit => |r| for (r.fields) |fi| try self.owCallsIn(fi.value, ctx),
            .arr_lit => |a| for (a.elems) |x| try self.owCallsIn(x, ctx),
            else => {},
        }
        if (e.data != .call and e.data != .call_table) return;
        self.ow_fn = self.fns.items[ctx.f].decl;
        const m = self.owEffect(e);
        ctx.all.* |= m;
        if (ctx.need and (m & self.ow_masks[ctx.f]) != m) {
            const t = owCallPos(e);
            return self.failD(t.pos, K_OW_MISS, t.text);
        }
    }

    /// whether a function touches a region that holds an `opaque` struct (ow_touch)
    fn owTouches(self: *Lower, f: *const ast.Fn) Error!bool {
        self.ow_fn = f;
        for (f.params) |*p| if (self.owHolds(self.owParamTy(p, f))) return true;
        var names: std.ArrayList([]const u8) = .empty;
        try eachExpr(f.body, NamesCtx{ .out = &names, .alloc = self.alloc }, NamesCtx.add);
        for (names.items) |n| {
            const head = if (std.mem.indexOfScalar(u8, n, '.')) |d| n[0..d] else n;
            for (self.pools.items) |pl| if (std.mem.eql(u8, pl.name, head) or std.mem.eql(u8, pl.name, n)) {
                const t: OwTy = if (pl.bs) |bn| .{ .bound = bn } else .{ .gen = .{ .g = pl.g, .targ = pl.targ } };
                if (self.owHolds(t)) return true;
            };
        }
        return false;
    }

    const NamesCtx = struct {
        out: *std.ArrayList([]const u8),
        alloc: std.mem.Allocator,
        fn add(ctx: NamesCtx, e: *const ast.Expr) Error!void {
            try owNamesIn(e, ctx.out, ctx.alloc);
        }
    };

    fn owNamesIn(e: *const ast.Expr, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
        switch (e.data) {
            .name => |n| try out.append(alloc, n),
            .call => |c| for (c.args) |a| try owNamesIn(a, out, alloc),
            .call_table => |ct| {
                try owNamesIn(ct.idx, out, alloc);
                for (ct.args) |a| try owNamesIn(a, out, alloc);
            },
            .binary => |b| {
                try owNamesIn(b.a, out, alloc);
                try owNamesIn(b.b, out, alloc);
            },
            .unary => |u| try owNamesIn(u.a, out, alloc),
            .index => |ix| {
                try out.append(alloc, ix.base);
                try owNamesIn(ix.idx, out, alloc);
                if (ix.elem) |el| try owNamesIn(el, out, alloc);
            },
            .value_if => |v| {
                try owNamesIn(v.cond, out, alloc);
                try owNamesIn(v.a, out, alloc);
                try owNamesIn(v.b, out, alloc);
            },
            .rec_lit => |r| for (r.fields) |fi| try owNamesIn(fi.value, out, alloc),
            .arr_lit => |a| for (a.elems) |x| try owNamesIn(x, out, alloc),
            else => {},
        }
    }

    fn owReach(self: *Lower, f: *const ast.Fn, owf: []bool) Error!bool {
        var calls: std.ArrayList(*const ast.Expr) = .empty;
        for (f.body) |*st| try stmtCalls(st, &calls, self.alloc);
        for (calls.items) |c| {
            const n = c.data.call.name;
            if (self.fn_index.get(n)) |ci| {
                if (owf[ci]) return true;
            } else if (self.traitOp(n)) |ko| {
                const tr = self.traits.items[ko[0]];
                for (0..2) |a| if (tr.impl[a][ko[1]]) |fnm| if (self.fn_index.get(fnm)) |ci| if (owf[ci]) return true;
            }
        }
        var tabs: std.ArrayList([]const u8) = .empty;
        try eachExpr(f.body, TabCtx{ .out = &tabs, .alloc = self.alloc }, TabCtx.add);
        for (tabs.items) |tn| for (self.tables.items) |t| if (std.mem.eql(u8, t.name, tn)) for (t.members) |mn| if (self.fn_index.get(mn)) |ci| if (owf[ci]) return true;
        return false;
    }

    const TabCtx = struct {
        out: *std.ArrayList([]const u8),
        alloc: std.mem.Allocator,
        fn add(ctx: TabCtx, e: *const ast.Expr) Error!void {
            try owTabsIn(e, ctx.out, ctx.alloc);
        }
    };

    fn owTabsIn(e: *const ast.Expr, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
        switch (e.data) {
            .call => |c| for (c.args) |a| try owTabsIn(a, out, alloc),
            .call_table => |ct| {
                try out.append(alloc, ct.table);
                try owTabsIn(ct.idx, out, alloc);
                for (ct.args) |a| try owTabsIn(a, out, alloc);
            },
            .binary => |b| {
                try owTabsIn(b.a, out, alloc);
                try owTabsIn(b.b, out, alloc);
            },
            .unary => |u| try owTabsIn(u.a, out, alloc),
            .index => |ix| try owTabsIn(ix.idx, out, alloc),
            .value_if => |v| {
                try owTabsIn(v.cond, out, alloc);
                try owTabsIn(v.a, out, alloc);
                try owTabsIn(v.b, out, alloc);
            },
            else => {},
        }
    }

    fn owWorkers(self: *Lower) Error!void {
        var any = false;
        for (self.fns.items) |fi| if (fi.decl.kind == .worker or fi.decl.kind == .coro or fi.decl.kind == .kernel) {
            any = true;
        };
        if (!any) return;
        const owf = try self.alloc.alloc(bool, self.fns.items.len);
        for (self.fns.items, 0..) |fi, f| owf[f] = !fi.imported and try self.owTouches(fi.decl);
        var more = true;
        while (more) {
            more = false;
            for (self.fns.items, 0..) |fi, f| if (!owf[f] and !fi.imported and try self.owReach(fi.decl, owf)) {
                owf[f] = true;
                more = true;
            };
        }
        for (self.fns.items, 0..) |fi, f| {
            const d = fi.decl;
            if ((d.kind == .worker or d.kind == .coro or d.kind == .kernel) and owf[f]) return self.failD(d.name_pos, K_OW_WORK, d.name);
        }
    }

    /// the rules of the holders of an arena (ow_check)
    fn owCheck(self: *Lower) Error!void {
        self.ow_masks = try self.alloc.alloc(i64, self.fns.items.len);
        @memset(self.ow_masks, 0);
        for (self.fns.items, 0..) |fi, f| for (fi.decl.moves) |mv| {
            const t = self.owTarg(mv.name, fi.decl) orelse return self.failD(mv.pos, "unknown type", mv.name);
            if (t >= 18 and t != 63) return self.failD(mv.pos, "unknown type", mv.name);
            self.ow_masks[f] |= owBrand(t);
            self.ow_v |= owBrand(t);
        };
        try self.owWorkers();
        for (0..2) |pass| {
            for (self.fns.items, 0..) |fi, f| {
                if (fi.imported) continue;
                const entry: usize = if (fi.decl.kind == .entry) 1 else 0;
                if (entry == pass) continue;
                var all: i64 = 0;
                const ctx: OwCalls = .{ .lw = self, .f = f, .need = pass == 1, .all = &all };
                try eachExpr(fi.decl.body, ctx, OwCalls.visit);
                self.ow_masks[f] |= all;
            }
        }
        for (self.fns.items) |fi| {
            if (fi.imported) continue;
            const d = fi.decl;
            var gsig = d.tparam != null;
            for (d.params) |p| if (p.gs != null) {
                gsig = true;
            };
            if (!gsig and self.ow_v == 0) continue;
            self.ow_fn = d;
            self.ow_m = 0;
            self.ow_a = 0;
            self.ow_b = 0;
            self.ow_c = 0;
            _ = try self.owBlock(d.body, 0);
        }
        self.ow_fn = null;
    }

    fn stmtCalls(st: *const ast.Stmt, out: *std.ArrayList(*const ast.Expr), alloc: std.mem.Allocator) Error!void {
        const list = [_]ast.Stmt{st.*};
        try eachExpr(&list, CallsCtx{ .out = out, .alloc = alloc }, CallsCtx.add);
    }

    const CallsCtx = struct {
        out: *std.ArrayList(*const ast.Expr),
        alloc: std.mem.Allocator,
        fn add(ctx: CallsCtx, e: *const ast.Expr) Error!void {
            try callsIn(e, ctx.out, ctx.alloc);
        }
    };

    fn gnHexLine(self: *Lower) Error![]const u8 {
        var b: Buf = .{ .alloc = self.alloc };
        try b.print("data seg {d} types hex \"", .{self.groups.items.len});
        for (self.dsw.items) |w| {
            const u: u64 = @bitCast(w);
            for (0..8) |j| try b.print("{x:0>2}", .{@as(u8, @truncate(u >> @intCast(8 * j)))});
        }
        try b.str("\"");
        return b.list.items;
    }

    /// D-D24: a function that reads or writes values of T takes i64 or u8, not a record (after the lowering)
    fn gnValues(self: *Lower) Error!void {
        var more = true;
        while (more) {
            more = false;
            for (self.gn_edges.items) |ed| if (ed.who >= 0 and self.gn_v[ed.callee] and !self.gn_v[@intCast(ed.who)]) {
                self.gn_v[@intCast(ed.who)] = true;
                more = true;
            };
        }
        for (self.gn_edges.items) |ed| if (ed.who == -1 and self.gn_v[ed.callee]) {
            self.diag.* = .{ .line = ed.pos.line, .col = ed.pos.col, .msg = "this function reads or writes values of its type parameter, so it takes i64 or u8, not a record:", .detail = ed.name, .file = ed.file };
            return error.Syntax;
        };
    }

    fn gnMarked(self: *Lower, who: i64, callee: usize) bool {
        for (self.gn_edges.items) |ed| if (ed.who == who and ed.callee == callee) return true;
        return false;
    }

    fn gnMark(self: *Lower, who: i64, callee: usize, at: Pos) Error!void {
        if (self.gnMarked(who, callee)) return;
        try self.gn_edges.append(self.alloc, .{ .who = who, .callee = callee, .pos = at, .name = self.gn_name, .file = self.curFile() });
    }

    /// D-D28: `T(x)` of a value that may not fit in a byte, in a function that a call with u8 reaches
    fn gnBytes(self: *Lower) Error!void {
        var more = true;
        while (more) {
            more = false;
            var i: usize = 0;
            while (i < self.gn_edges.items.len) : (i += 1) {
                const ed = self.gn_edges.items[i];
                if (ed.who >= 0 and self.gnMarked(-3, ed.callee) and !self.gnMarked(-3, @intCast(ed.who))) {
                    try self.gnMark(-3, @intCast(ed.who), ed.pos);
                    more = true;
                }
            }
        }
        for (self.gn_edges.items) |ed| if (ed.who == -2 and self.gnMarked(-3, ed.callee)) {
            self.diag.* = .{ .line = ed.pos.line, .col = ed.pos.col, .msg = "`T(x)` keeps only the low 8 bits when T = u8, write `truncate_t(x)` to ask for that:", .detail = ed.name, .file = ed.file };
            return error.Syntax;
        };
    }

    /// the descriptor of a type argument: the offset of its descriptor, or the descriptor parameter for T
    fn gnDesc(self: *Lower, targ: i64) Error!Op {
        if (targ == 63) return .{ .text = self.f_desc, .ty = .i64, .local = true };
        const d = self.dso.get(targ) orelse 0;
        return self.lit(try self.fmt("{d}", .{8 * d}), @intCast(8 * d));
    }

    /// a word of the descriptor of T: `ConstDataLoad` at the descriptor parameter plus off
    fn gnLoad(self: *Lower, off: i64, dest: Dest) Error!Op {
        var at = Op{ .text = self.f_desc, .ty = .i64, .local = true };
        if (off > 0) at = try self.node(.none, .i64, "Add {s} {d}", .{ self.f_desc, off });
        return self.node(dest, .i64, "ConstDataLoad i64x1 {d} {s}", .{ self.groups.items.len, at.text });
    }

    /// the mask of the low size_of(T) bytes: -1 >>u (64 - 8 * size)
    fn gnMask(self: *Lower, size: Op) Error!Op {
        const bits = try self.node(.none, .i64, "Shl {s} 3", .{size.text});
        const left = try self.node(.none, .i64, "Sub 64 {s}", .{bits.text});
        return self.node(.none, .i64, "ShrU -1 {s}", .{left.text});
    }

    /// `size_of(TYPE)`
    fn sizeOf(self: *Lower, e: *const ast.Expr, args: []*ast.Expr, dest: Dest) Error!Op {
        if (args.len != 1 or args[0].data != .name) return self.failD(e.pos, "size_of takes the name of a type:", "size_of");
        const nm = args[0].data.name;
        const targ = self.gnTarg(nm) orelse return self.failD(args[0].pos, "unknown type", nm);
        if (targ >= 2 and targ < 18 and self.gnHasArr(self.rec_order.items[@intCast(targ - 2)])) return self.failD(args[0].pos, "a struct with an array field is not a type argument:", nm);
        if (targ == 63) return self.gnLoad(0, dest);
        const v = self.gnSize(targ);
        return self.lit(try self.fmt("{d}", .{v}), v);
    }

    /// `T(x)` and `truncate_t(x)`: the low size_of(T) bytes of an i64 (D-D28)
    fn tconv(self: *Lower, e: *const ast.Expr, name: []const u8, args: []*ast.Expr, dest: Dest) Error!Op {
        if (args.len != 1) return self.failD(e.pos, "a value of a type parameter is made from an i64:", name);
        const x = try self.expr(args[0], .none);
        if (x.ty != .i64) return self.failD(e.pos, "a value of a type parameter is made from an i64:", name);
        if (!std.mem.eql(u8, name, "truncate_t") and !self.u8Static(args[0])) try self.gnMark(-3, self.f.?.idx, e.pos);
        const sz = try self.gnLoad(0, .none);
        const m = try self.gnMask(sz);
        _ = dest;
        var r = try self.node(.none, .t, "BitAnd {s} {s}", .{ x.text, m.text });
        r.ty = .t;
        return r;
    }

    /// a call of a generic function (D-D19): the type argument from the arguments, the descriptor as the last argument,
    /// a u8 argument widened and a u8 result cast back
    fn genCall(self: *Lower, e: *const ast.Expr, fi: *const FnInfo, args: []*ast.Expr, dest: Dest) Error!Op {
        const d = fi.decl;
        const wn = written(e);
        self.gn_name = wn;
        if (args.len != d.params.len) return self.failD(e.pos, "wrong number of arguments for", wn);
        try self.calls.append(self.alloc, .{ self.f.?.idx, fi.idx });
        var ops: std.ArrayList(Op) = .empty;
        var prs: std.ArrayList(?PoolRef) = .empty;
        for (args) |a| {
            if (try self.poolArg(a)) |pr| {
                try ops.append(self.alloc, try self.gsBase(pr, 0));
                try prs.append(self.alloc, pr);
                continue;
            }
            try ops.append(self.alloc, try self.expr(a, .none));
            try prs.append(self.alloc, null);
        }
        var targ: i64 = -1;
        for (d.params, 0..) |p, i| {
            const g = ops.items[i].ty;
            if (p.gs) |gn| {
                const pr = prs.items[i] orelse return self.failD(args[i].pos, "this argument is not an arena of the generic struct that the function takes:", argText(args[i]));
                if (!std.mem.eql(u8, self.gstructs.items[pr.g].name, self.gstructs.items[self.gsIndex(gn) orelse pr.g].name)) return self.failD(args[i].pos, "this argument is not an arena of the generic struct that the function takes:", argText(args[i]));
                if (std.mem.eql(u8, p.gs_arg, d.tparam.?)) {
                    if (targ >= 0 and targ != pr.targ) return self.failD(args[i].pos, "the arguments give two different types for the type parameter:", argText(args[i]));
                    targ = pr.targ;
                } else {
                    const want = self.gnTarg(p.gs_arg) orelse -1;
                    if (want != pr.targ) try self.softD(args[i].pos, "an argument has the wrong type in a call to", argText(args[i]));
                }
                continue;
            }
            if (prs.items[i] != null) return self.failD(args[i].pos, "a value of a type parameter is i64 or u8:", argText(args[i]));
            if (p.ty == .t) {
                var got: i64 = undefined;
                if (g == .t) {
                    got = 63;
                } else if (g == .i64) {
                    got = 0;
                } else if (g == .u8) {
                    ops.items[i] = try self.node(.none, .i64, "Cast {s}", .{ops.items[i].text});
                    got = 1;
                } else return self.failD(args[i].pos, "a value of a type parameter is i64 or u8:", argText(args[i]));
                if (targ >= 0 and targ != got) return self.failD(args[i].pos, "the arguments give two different types for the type parameter:", argText(args[i]));
                targ = got;
            } else if (g != fromAst(p.ty)) try self.softD(args[i].pos, "an argument has the wrong type in a call to", argText(args[i]));
        }
        if (d.tbound) |b| {
            const k = self.traitIndex(b).?;
            if (targ == 63) {
                const cb = self.f.?.decl.tbound;
                if (cb == null or !std.mem.eql(u8, cb.?, b)) return self.failD(e.pos, "the type parameter of the caller has no such bound, it is needed by:", wn);
            } else if (!(targ < 2 and self.traits.items[k].impl_pos[@intCast(targ)] != null)) return self.failD(e.pos, "the type of this call has no impl of a trait that bounds the type parameter of:", wn);
        }
        if (targ == 63) {
            try self.gn_edges.append(self.alloc, .{ .who = @intCast(self.f.?.idx), .callee = fi.idx, .pos = e.pos, .name = wn, .file = self.curFile() });
        } else if (targ == 1) {
            try self.gnMark(-2, fi.idx, e.pos);
        } else if (targ >= 2) try self.gn_edges.append(self.alloc, .{ .who = -1, .callee = fi.idx, .pos = e.pos, .name = wn, .file = self.curFile() });
        try ops.append(self.alloc, try self.gnDesc(targ));
        var txt: std.ArrayList(u8) = .empty;
        for (ops.items, 0..) |o, i| {
            if (i > 0) try txt.appendSlice(self.alloc, ", ");
            try txt.appendSlice(self.alloc, o.text);
        }
        try self.recHeal();
        self.gn_ta = targ;
        var rt = fromAst(fi.ret);
        if (rt == .t and targ == 0) rt = .i64;
        if (rt == .t and targ == 1) {
            const r = try self.node(.none, .i64, "Call {s}({s})", .{ fi.full, txt.items });
            return self.node(dest, .u8, "Cast u8x1 {s}", .{r.text});
        }
        return self.node(dest, if (rt == .void) .void else rt, "Call {s}{s}({s})", .{ laneOpt(rt), fi.full, txt.items });
    }

    /// a call of an operation of a trait in a generic function with that bound (D-D26): the impl, or a branch on the
    /// number of the type in the descriptor when both i64 and u8 have one
    fn traitCall(self: *Lower, e: *const ast.Expr, ko: [2]usize, args: []*ast.Expr, dest: Dest) Error!Op {
        const tr = self.traits.items[ko[0]];
        const op = tr.ops[ko[1]];
        const cf = self.f.?.decl;
        if (cf.tparam == null or cf.tbound == null or !std.mem.eql(u8, cf.tbound.?, tr.name)) return self.failD(e.pos, "an operation of a trait is called in a generic function whose type parameter has that bound:", op.name);
        var ops: std.ArrayList(Op) = .empty;
        for (args) |a| try ops.append(self.alloc, try self.expr(a, .none));
        if (ops.items.len != op.params.len) return self.failD(e.pos, "wrong number of arguments for", op.name);
        for (op.params, 0..) |p, i| if (fromAst(p.ty) != ops.items[i].ty) return self.failD(e.pos, "an argument has the wrong type in a call to", op.name);
        const f0 = tr.impl[0][ko[1]];
        const f1 = tr.impl[1][ko[1]];
        if (f0 == null and f1 == null) return self.failD(e.pos, "the trait has no impl in this program:", op.name);
        if (f0 == null) return self.opCall(f1.?, ops.items, dest);
        if (f1 == null) return self.opCall(f0.?, ops.items, dest);
        const num = try self.gnLoad(40, .none);
        const c = try self.node(.none, .bool, "CmpEq {s} 1", .{num.text});
        const lab = self.newProofLabel();
        try self.hdr_body.append(self.alloc, try self.fmt("proof {d} rule=block_sig target=0 lo=0 hi=0 witness=33", .{lab}));
        try self.emitLine("If proof={d} {s}", .{ self.proofPos(lab), c.text });
        const a = try self.opCall(f1.?, ops.items, .none);
        try self.emitLine("Else {s}", .{a.text});
        const b = try self.opCall(f0.?, ops.items, .none);
        return self.node(dest, .i64, "End {s}", .{b.text});
    }

    fn opCall(self: *Lower, fname: []const u8, ops: []const Op, dest: Dest) Error!Op {
        const fx = self.fn_index.get(fname).?;
        const fi = &self.fns.items[fx];
        try self.calls.append(self.alloc, .{ self.f.?.idx, fx });
        var txt: std.ArrayList(u8) = .empty;
        for (ops, 0..) |o0, i| {
            var o = o0;
            if (fi.params[i].ty == .u8 and o.ty == .t) o = try self.node(.none, .u8, "Cast u8x1 {s}", .{o.text});
            if (i > 0) try txt.appendSlice(self.alloc, ", ");
            try txt.appendSlice(self.alloc, o.text);
        }
        const rt = fromAst(fi.ret);
        return self.node(dest, rt, "Call {s}{s}({s})", .{ laneOpt(rt), fi.full, txt.items });
    }

    /// the hidden cancel channel of worker f (D-L5), if its body reads cancellation
    fn hiddenSlot(self: *Lower, f: usize) ?usize {
        for (self.chans.items, 0..) |c, i| if (c.worker != null and c.worker.? == f) return i;
        return null;
    }

    fn hasCancel(e: *const ast.Expr) bool {
        var calls: std.ArrayList(*const ast.Expr) = .empty;
        callsIn(e, &calls, std.heap.page_allocator) catch return false;
        defer calls.deinit(std.heap.page_allocator);
        for (calls.items) |c| {
            const n = c.data.call.name;
            if (std.mem.eql(u8, n, "io_cancelled") or std.mem.eql(u8, n, "io_recancel") or std.mem.eql(u8, n, "io_protect") or std.mem.eql(u8, n, "io_unprotect")) return true;
        }
        return false;
    }

    const CancelCtx = struct { found: *bool };
    fn cancelExpr(ctx: CancelCtx, e: *const ast.Expr) Error!void {
        if (hasCancel(e)) ctx.found.* = true;
    }

    /// a worker fn whose body names a cancellation builtin gets a hidden cancel channel (cap 1)
    fn cancelSetup(self: *Lower) Error!void {
        for (self.fns.items, 0..) |fi, f| {
            if (fi.imported or fi.decl.kind != .worker) continue;
            var found = false;
            try eachExpr(fi.decl.body, CancelCtx{ .found = &found }, cancelExpr);
            if (!found) continue;
            if (self.chans.items.len >= 16) return self.fail(fi.decl.name_pos, "too many channels (16 at most)");
            try self.chans.append(self.alloc, .{ .name = "", .idx = self.chans.items.len, .cap = "1", .region_ty = null, .max = "", .worker = f, .open = true });
        }
    }

    /// a scalar channel named by x
    fn selectChan(self: *Lower, x: *const ast.Expr) Error!?usize {
        if (x.data != .name) {
            try self.softD(x.pos, "io_select needs scalar channels bound by name:", exprText(x));
            return null;
        }
        for (self.chans.items, 0..) |c, i| if (std.mem.eql(u8, c.name, x.data.name)) {
            if (c.region_ty != null) {
                try self.softD(x.pos, "io_select needs scalar channels bound by name:", x.data.name);
                return null;
            }
            return i;
        };
        try self.softD(x.pos, "unknown channel", x.data.name);
        return null;
    }

    fn groupVar(self: *Lower, x: *const ast.Expr) Error!?*Binding {
        const b = self.lookup(x.data.name) orelse {
            try self.softD(x.pos, "undefined name", x.data.name);
            return null;
        };
        if (b.op.ty != .group) {
            try self.softD(x.pos, "a group must be bound by let:", x.data.name);
            return null;
        }
        if (b.fut.?.done) {
            try self.softD(x.pos, "a group was already awaited:", x.data.name);
            return null;
        }
        if (b.fut.?.depth != self.depth) {
            try self.softD(x.pos, "a future must be awaited in the scope that created it:", x.data.name);
            return null;
        }
        return b;
    }

    // ---------------------------------------------------------------- region parameters (D-N23 to D-N33)

    fn hasRp(d: *const ast.Fn) bool {
        for (d.params) |p| if (p.rp) return true;
        return false;
    }

    fn copyName(self: *Lower, c: *const RpCopy) Error![]const u8 {
        return self.fmt("{s}/{d}", .{ self.fns.items[c.tmpl].full, c.k });
    }

    /// the regions given to the region parameters of g at a call; null when one is not a region (loud: refused)
    fn rpTuple(self: *Lower, g: usize, args: []const *ast.Expr, loud: bool) Error!?[]usize {
        const ps = self.fns.items[g].decl.params;
        var out: std.ArrayList(usize) = .empty;
        for (ps, 0..) |p, i| {
            if (!p.rp) continue;
            if (i >= args.len) return null;
            const a = args[i];
            const nm: ?[]const u8 = if (a.data == .name) a.data.name else null;
            const ri = if (nm) |n| self.regionIndex(n) else null;
            if (ri == null) {
                if (loud) try self.softD(a.pos, "this parameter takes an arena, give the name of an arena here:", exprText(a));
                return null;
            }
            const r = self.regions.items[ri.?];
            if (r.rec != null or r.value) {
                if (loud) try self.softD(a.pos, "this arena cannot be an arena parameter, it is an arena of records, of a struct or a union:", origName(nm.?));
                return null;
            }
            if (r.ty != p.ty) {
                if (loud) try self.softD(a.pos, "the arena has another element type than this arena parameter:", origName(nm.?));
                return null;
            }
            if (loud) try self.checkOwned(a.pos, nm.?);
            try out.append(self.alloc, ri.?);
        }
        return out.items;
    }

    /// the copy of g for the regions regs, made when make is set and there is none
    fn rpCopyOf(self: *Lower, g: usize, regs: []const usize, make: bool) ?*RpCopy {
        var k: usize = 0;
        for (self.rp_copies.items) |*c| if (c.tmpl == g) {
            k += 1;
            if (std.mem.eql(usize, c.regs, regs)) return c;
        };
        if (!make) return null;
        const own = self.alloc.dupe(usize, regs) catch return null;
        self.rp_copies.append(self.alloc, .{ .tmpl = g, .regs = own, .k = k + 1 }) catch return null;
        return &self.rp_copies.items[self.rp_copies.items.len - 1];
    }

    fn callsIn(e: *const ast.Expr, out: *std.ArrayList(*const ast.Expr), alloc: std.mem.Allocator) Error!void {
        switch (e.data) {
            .int, .float, .str, .name => {},
            .unary => |x| try callsIn(x.a, out, alloc),
            .binary => |x| {
                try callsIn(x.a, out, alloc);
                try callsIn(x.b, out, alloc);
            },
            .call => |c| {
                try out.append(alloc, e);
                for (c.args) |a| try callsIn(a, out, alloc);
            },
            .index => |ix| {
                try callsIn(ix.idx, out, alloc);
                if (ix.elem) |x| try callsIn(x, out, alloc);
            },
            .call_table => |c| {
                try callsIn(c.idx, out, alloc);
                for (c.args) |a| try callsIn(a, out, alloc);
            },
            .value_if => |v| {
                try callsIn(v.cond, out, alloc);
                try callsIn(v.a, out, alloc);
                try callsIn(v.b, out, alloc);
            },
            .forall => |fa| {
                try callsIn(fa.hi, out, alloc);
                try callsIn(fa.body, out, alloc);
            },
            .rec_lit => |r| for (r.fields) |f| try callsIn(f.value, out, alloc),
            .arr_lit => |a| for (a.elems) |x| try callsIn(x, out, alloc),
        }
    }

    /// the expressions of a block, in source order, each given to f
    /// rux reads `R[i].f` while it parses the function, when only the regions above it are known: a region of the
    /// program declared below its use is refused at the `.` before any function is lowered
    fn belowPass(self: *Lower) Error!void {
        for (self.file.items) |*it| if (it.data == .fn_) {
            const d = &it.data.fn_;
            if (d.file.len != 0) continue;
            try eachExpr(d.body, self, belowIn);
        };
    }

    fn belowIn(self: *Lower, e: *const ast.Expr) Error!void {
        switch (e.data) {
            .int, .float, .str, .name => {},
            .unary => |x| try self.belowIn(x.a),
            .binary => |x| {
                try self.belowIn(x.a);
                try self.belowIn(x.b);
            },
            .call => |c| for (c.args) |a| try self.belowIn(a),
            .index => |ix| {
                try self.belowIn(ix.idx);
                if (ix.field != null and std.mem.indexOfScalar(u8, ix.base, '.') == null) {
                    for (self.file.items) |*r| if (r.data == .region) {
                        const rg = r.data.region;
                        if (!std.mem.eql(u8, rg.name, ix.base)) continue;
                        if (!std.mem.eql(u8, origName(rg.name), rg.name) and !std.mem.startsWith(u8, rg.name, "m0_")) continue;
                        const fp = ix.field_pos;
                        if (r.pos.line > fp.line or (r.pos.line == fp.line and r.pos.col > fp.col))
                            return self.fail(.{ .line = fp.line, .col = fp.col - 1 }, "the element is not a record: the arena does not hold records");
                    };
                }
                if (ix.elem) |x| try self.belowIn(x);
            },
            .call_table => |c| {
                try self.belowIn(c.idx);
                for (c.args) |a| try self.belowIn(a);
            },
            .value_if => |v| {
                try self.belowIn(v.cond);
                try self.belowIn(v.a);
                try self.belowIn(v.b);
            },
            .forall => |fa| {
                try self.belowIn(fa.hi);
                try self.belowIn(fa.body);
            },
            .rec_lit => |r| for (r.fields) |f| try self.belowIn(f.value),
            .arr_lit => |a| for (a.elems) |x| try self.belowIn(x),
        }
    }

    fn eachExpr(list: []const ast.Stmt, ctx: anytype, f: fn (@TypeOf(ctx), *const ast.Expr) Error!void) Error!void {
        for (list) |*st| switch (st.data) {
            .let => |l| try f(ctx, l.init),
            .var_ => |v| if (v.init) |i| try f(ctx, i),
            .assign => |a| {
                try f(ctx, a.lhs);
                try f(ctx, a.rhs);
            },
            .if_ => |x| {
                try f(ctx, x.cond);
                try eachExpr(x.then, ctx, f);
                if (x.els) |e| try eachExpr(e, ctx, f);
            },
            .while_ => |x| {
                if (x.inv) |i| try f(ctx, i);
                try f(ctx, x.cond);
                try eachExpr(x.body, ctx, f);
            },
            .loop => |x| {
                if (x.inv) |i| try f(ctx, i);
                try eachExpr(x.body, ctx, f);
            },
            .break_ => |b| if (b.cond) |c| try f(ctx, c),
            .continue_ => |b| if (b.cond) |c| try f(ctx, c),
            .ret => |r| if (r) |e| try f(ctx, e),
            .expr => |e| try f(ctx, e),
            .switch_ => |x| {
                try f(ctx, x.value);
                for (x.arms) |a| try eachExpr(a.body, ctx, f);
                if (x.els) |e| try eachExpr(e, ctx, f);
            },
            .lease => |x| try eachExpr(x.body, ctx, f),
        };
    }

    const CallCtx = struct { l: *Lower, out: *std.ArrayList(*const ast.Expr) };
    fn addCalls(ctx: CallCtx, e: *const ast.Expr) Error!void {
        try callsIn(e, ctx.out, ctx.l.alloc);
    }

    fn fnCalls(self: *Lower, d: *const ast.Fn) Error![]*const ast.Expr {
        var out: std.ArrayList(*const ast.Expr) = .empty;
        try eachExpr(d.body, CallCtx{ .l = self, .out = &out }, addCalls);
        return out.items;
    }

    fn namesIn(e: *const ast.Expr, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
        switch (e.data) {
            .int, .float, .str => {},
            .name => |n| try out.append(alloc, n),
            .unary => |x| try namesIn(x.a, out, alloc),
            .binary => |x| {
                try namesIn(x.a, out, alloc);
                try namesIn(x.b, out, alloc);
            },
            .call => |c| for (c.args) |a| try namesIn(a, out, alloc),
            .index => |ix| {
                try out.append(alloc, ix.base);
                try namesIn(ix.idx, out, alloc);
                if (ix.elem) |x| try namesIn(x, out, alloc);
            },
            .call_table => |c| {
                try namesIn(c.idx, out, alloc);
                for (c.args) |a| try namesIn(a, out, alloc);
            },
            .value_if => |v| {
                try namesIn(v.cond, out, alloc);
                try namesIn(v.a, out, alloc);
                try namesIn(v.b, out, alloc);
            },
            .forall => |fa| {
                try namesIn(fa.hi, out, alloc);
                try namesIn(fa.body, out, alloc);
            },
            .rec_lit => |r| for (r.fields) |f| try namesIn(f.value, out, alloc),
            .arr_lit => |a| for (a.elems) |x| try namesIn(x, out, alloc),
        }
    }

    const NameCtx = struct { l: *Lower, out: *std.ArrayList([]const u8) };
    fn addNames(ctx: NameCtx, e: *const ast.Expr) Error!void {
        try namesIn(e, ctx.out, ctx.l.alloc);
    }

    /// the copies the program needs: the calls of the functions without region parameters, then those of each copy
    fn rpScanAll(self: *Lower) Error!void {
        for (self.fns.items, 0..) |fi, f| {
            if (fi.imported or hasRp(fi.decl)) continue;
            try self.rpScan(f, null);
        }
        var s: usize = 0;
        while (s < self.rp_copies.items.len) : (s += 1) {
            if (self.rp_copies.items.len > 4096) return self.fail(self.fns.items[self.rp_copies.items[s].tmpl].decl.name_pos, "too many arena parameters in a function (24), or copies of functions with them in a program (4096):");
            try self.rpScan(self.rp_copies.items[s].tmpl, s);
        }
        // D-N32: the effect of a copy: the regions its body names, and the effects of the functions it calls
        var more = true;
        while (more) {
            more = false;
            for (0..self.rp_copies.items.len) |ci| {
                const m0 = self.rp_copies.items[ci].mask;
                const m = m0 | try self.rpCallMask(ci);
                if (m != m0) {
                    self.rp_copies.items[ci].mask = m;
                    more = true;
                }
            }
        }
    }

    fn rpScan(self: *Lower, f: usize, copy: ?usize) Error!void {
        const save = self.f_rp;
        defer self.f_rp = save;
        self.f_rp = if (copy) |c| &self.rp_copies.items[c] else null;
        const d = self.fns.items[f].decl;
        if (copy) |c| {
            var names: std.ArrayList([]const u8) = .empty;
            try eachExpr(d.body, NameCtx{ .l = self, .out = &names }, addNames);
            var m: u64 = 0;
            for (names.items) |n| if (self.regionIndex(n)) |ri| {
                m |= @as(u64, 1) << @intCast(ri);
            };
            self.rp_copies.items[c].mask |= m;
        }
        for (try self.fnCalls(d)) |e| {
            const g = self.fn_index.get(e.data.call.name) orelse continue;
            if (!hasRp(self.fns.items[g].decl)) continue;
            const regs = try self.rpTuple(g, e.data.call.args, false) orelse continue;
            _ = self.rpCopyOf(g, regs, true);
            if (copy) |c| self.f_rp = &self.rp_copies.items[c];
        }
    }

    fn effMask(self: *Lower, g: usize) u64 {
        const d = self.fns.items[g].decl;
        if (d.effects_none) return 0;
        var m: u64 = 0;
        if (d.effects) |effs| {
            for (effs) |ef| {
                var it = std.mem.splitScalar(u8, ef.slots, ',');
                while (it.next()) |sv| {
                    const v = std.fmt.parseInt(i64, sv, 10) catch continue;
                    for (self.regions.items, 0..) |r, j| if (r.slot == v) {
                        m |= @as(u64, 1) << @intCast(j);
                    };
                }
            }
            return m;
        }
        for (0..self.regions.items.len) |j| m |= @as(u64, 1) << @intCast(j);
        return m;
    }

    fn rpCallMask(self: *Lower, ci: usize) Error!u64 {
        const save = self.f_rp;
        defer self.f_rp = save;
        self.f_rp = &self.rp_copies.items[ci];
        const d = self.fns.items[self.rp_copies.items[ci].tmpl].decl;
        var m: u64 = 0;
        for (try self.fnCalls(d)) |e| {
            const g = self.fn_index.get(e.data.call.name) orelse continue;
            if (hasRp(self.fns.items[g].decl)) {
                const regs = try self.rpTuple(g, e.data.call.args, false) orelse continue;
                if (self.rpCopyOf(g, regs, false)) |c| m |= c.mask;
            } else m |= self.effMask(g);
        }
        return m;
    }

    fn rpIndex(d: *const ast.Fn, name: []const u8) ?usize {
        var j: usize = 0;
        for (d.params) |p| if (p.rp) {
            if (std.mem.eql(u8, p.name, name)) return j;
            j += 1;
        };
        return null;
    }

    /// the index among the region parameters of g of the parameter at argument place pos
    fn rpAt(d: *const ast.Fn, pos: usize) ?usize {
        if (pos >= d.params.len or !d.params[pos].rp) return null;
        var j: usize = 0;
        for (d.params[0..pos]) |p| if (p.rp) {
            j += 1;
        };
        return j;
    }

    fn rootName(e: *const ast.Expr) ?[]const u8 {
        return switch (e.data) {
            .name => |n| n,
            .index => |ix| ix.base,
            else => null,
        };
    }

    const WriteCtx = struct { l: *Lower, f: usize };
    fn writesExpr(ctx: WriteCtx, e: *const ast.Expr) Error!void {
        const self = ctx.l;
        const d = self.fns.items[ctx.f].decl;
        var calls: std.ArrayList(*const ast.Expr) = .empty;
        try callsIn(e, &calls, self.alloc);
        for (calls.items) |ce| {
            const c = ce.data.call;
            const g = self.fn_index.get(c.name);
            const ro = g == null and (std.mem.eql(u8, c.name, "len") or std.mem.eql(u8, c.name, "sys_write"));
            for (c.args, 0..) |a, pos| {
                if (a.data != .name) continue;
                const i = rpIndex(d, a.data.name) orelse continue;
                var w = false;
                if (g) |gi| {
                    if (rpAt(self.fns.items[gi].decl, pos)) |j| w = (self.rpw[gi] >> @intCast(j)) & 1 == 1;
                } else w = !ro;
                if (w) self.rpw[ctx.f] |= @as(u64, 1) << @intCast(i);
            }
        }
    }

    fn writesBlock(self: *Lower, f: usize, list: []const ast.Stmt) Error!void {
        const d = self.fns.items[f].decl;
        for (list) |*st| switch (st.data) {
            .assign => |a| if (rootName(a.lhs)) |n| if (rpIndex(d, n)) |i| {
                self.rpw[f] |= @as(u64, 1) << @intCast(i);
            },
            .if_ => |x| {
                try self.writesBlock(f, x.then);
                if (x.els) |e| try self.writesBlock(f, e);
            },
            .while_ => |x| try self.writesBlock(f, x.body),
            .loop => |x| try self.writesBlock(f, x.body),
            .switch_ => |x| {
                for (x.arms) |a| try self.writesBlock(f, a.body);
                if (x.els) |e| try self.writesBlock(f, e);
            },
            .lease => |x| try self.writesBlock(f, x.body),
            else => {},
        };
    }

    const MarkCtx = struct { l: *Lower, f: usize };
    fn markExpr(ctx: MarkCtx, e: *const ast.Expr) Error!void {
        const self = ctx.l;
        var calls: std.ArrayList(*const ast.Expr) = .empty;
        try callsIn(e, &calls, self.alloc);
        for (calls.items) |ce| {
            const c = ce.data.call;
            const g = self.fn_index.get(c.name) orelse continue;
            const gd = self.fns.items[g].decl;
            if (!hasRp(gd)) continue;
            for (c.args, 0..) |a, pos| {
                const j = rpAt(gd, pos) orelse continue;
                if (a.data != .name) continue;
                const w = (self.rpw[g] >> @intCast(j)) & 1 == 1;
                if (a.mark == 1 and !w) return self.failD(a.pos, "the function does not write this arena, so `mut` does not belong here:", a.data.name);
                if (a.mark == 1) @constCast(a).mark = 3;
                if (a.mark == 0 and w) {
                    if (self.mut_warn_n == 0) {
                        self.mut_warn_pos = a.pos;
                        self.mut_warn_name = origName(a.data.name);
                        const file = self.fns.items[ctx.f].decl.file;
                        self.mut_warn_file = if (file.len > 0) file else self.name;
                    }
                    self.mut_warn_n += 1;
                }
            }
        }
    }

    fn leftExpr(ctx: MarkCtx, e: *const ast.Expr) Error!void {
        const self = ctx.l;
        var names: std.ArrayList(*const ast.Expr) = .empty;
        try markedIn(e, &names, self.alloc);
        for (names.items) |n| {
            if (n.mark == 1) return self.failD(n.pos, "`mut` stands before an arena argument that the function writes, nowhere else:", n.data.name);
            if (n.mark == 2) return self.failD(n.pos, "`move` passes a linear value on, and this is not one:", n.data.name);
        }
    }

    fn markedIn(e: *const ast.Expr, out: *std.ArrayList(*const ast.Expr), alloc: std.mem.Allocator) Error!void {
        switch (e.data) {
            .name => if (e.mark != 0) try out.append(alloc, e),
            .unary => |x| try markedIn(x.a, out, alloc),
            .binary => |x| {
                try markedIn(x.a, out, alloc);
                try markedIn(x.b, out, alloc);
            },
            .call => |c| for (c.args) |a| try markedIn(a, out, alloc),
            .index => |ix| try markedIn(ix.idx, out, alloc),
            .value_if => |v| {
                try markedIn(v.cond, out, alloc);
                try markedIn(v.a, out, alloc);
                try markedIn(v.b, out, alloc);
            },
            else => {},
        }
    }

    /// the region parameters each function writes (to a fixed point), then each `mut` at the calls (D-N42)
    fn rpMarks(self: *Lower) Error!void {
        const n = self.fns.items.len;
        self.rpw = try self.alloc.alloc(u64, n);
        @memset(self.rpw, 0);
        var more = true;
        while (more) {
            more = false;
            for (self.fns.items, 0..) |fi, f| {
                if (fi.imported or !hasRp(fi.decl)) continue;
                const before = self.rpw[f];
                try self.writesBlock(f, fi.decl.body);
                try eachExpr(fi.decl.body, WriteCtx{ .l = self, .f = f }, writesExpr);
                if (self.rpw[f] != before) more = true;
            }
        }
        try self.linearAll();
        for (self.fns.items, 0..) |fi, f| {
            if (fi.imported) continue;
            try eachExpr(fi.decl.body, MarkCtx{ .l = self, .f = f }, markExpr);
        }
        for (self.fns.items, 0..) |fi, f| {
            if (fi.imported) continue;
            try eachExpr(fi.decl.body, MarkCtx{ .l = self, .f = f }, leftExpr);
        }
    }

    // ---------------------------------------------------------------- linear values (learn-from-blood B)
    // A value of a `linear struct` lives in a let or a parameter and is consumed exactly once on every path: passed on
    // as `move x`, returned, or ended by `consume(x)`. It can be read (`x.f`) before that, never copied or stored.

    fn isLinear(self: *Lower, name: ?[]const u8) bool {
        const n = name orelse return false;
        const it = self.struct_items.get(n) orelse return false;
        return it.data.struct_.own & 4 != 0;
    }

    fn linearAll(self: *Lower) Error!void {
        var any = false;
        var it = self.struct_items.valueIterator();
        while (it.next()) |x| if (x.*.data.struct_.own & 4 != 0) {
            any = true;
        };
        if (!any) return;
        const msg = "a linear struct cannot be stored in an arena or a field:";
        for (self.file.items) |*item| if (item.data == .region) if (self.isLinear(item.data.region.struct_ty)) return self.failD(item.data.region.name_pos, msg, item.data.region.name);
        for (self.file.items) |*item| if (item.data == .struct_) for (item.data.struct_.fields) |f| if (f.arr == null and self.isLinear(f.ty)) return self.failD(f.pos, msg, f.name);
        for (self.fns.items) |fi| {
            if (fi.imported) continue;
            self.ln_vals.clearRetainingCapacity();
            self.ln_loops.clearRetainingCapacity();
            for (fi.decl.params) |p| if (self.isLinear(p.rec)) try self.ln_vals.append(self.alloc, .{ .name = p.name, .pos = p.pos, .rec = p.rec.? });
            var st: ?u64 = 0;
            for (fi.decl.body) |*s| {
                if (st == null) break;
                st = try self.lnStm(s, st.?);
            }
            if (st) |x| try self.lnAllConsumed(0, x);
        }
    }

    /// the live linear value that a name (or a field path `v.f`) names, the last declared first; 1 whole, 2 a field
    fn lnFind(self: *Lower, s: []const u8) ?struct { v: usize, kind: u8 } {
        var i = self.ln_vals.items.len;
        while (i > 0) {
            i -= 1;
            const n = self.ln_vals.items[i].name;
            if (std.mem.eql(u8, s, n)) return .{ .v = i, .kind = 1 };
            if (s.len > n.len and std.mem.startsWith(u8, s, n) and s[n.len] == '.') return .{ .v = i, .kind = 2 };
        }
        return null;
    }

    fn lnErr(self: *Lower, v: usize, msg: []const u8) Error {
        return self.failD(self.ln_vals.items[v].pos, msg, self.ln_vals.items[v].name);
    }

    /// the linear struct of the value of e: a literal, a call, or `move x`
    fn lnType(self: *Lower, e: *const ast.Expr) ?[]const u8 {
        var rk: ?[]const u8 = null;
        switch (e.data) {
            .rec_lit => |r| rk = r.name,
            .call => |c| if (self.fn_index.get(c.name)) |g| {
                rk = self.fns.items[g].decl.ret_rec;
            },
            .name => |n| if (e.mark != 0) if (self.lnFind(n)) |x| {
                rk = self.ln_vals.items[x.v].rec;
            },
            else => {},
        }
        return if (self.isLinear(rk)) rk else null;
    }

    fn lnEx(self: *Lower, e: *const ast.Expr, st0: u64) Error!u64 {
        var st = st0;
        switch (e.data) {
            .name => |n| {
                const x = self.lnFind(n) orelse return st;
                if ((st >> @intCast(x.v)) & 1 == 1) return self.failD(e.pos, "a linear value is used after it was moved:", n);
                if (x.kind == 2) return st;
                if (e.mark != 2) return self.failD(e.pos, "a linear value is passed on or copied only as `move x`:", n);
                @constCast(e).mark = 4;
                return st | (@as(u64, 1) << @intCast(x.v));
            },
            .unary => |u| return self.lnEx(u.a, st),
            .binary => |b| {
                st = try self.lnEx(b.a, st);
                return self.lnEx(b.b, st);
            },
            .index => |ix| {
                st = try self.lnEx(ix.idx, st);
                if (ix.elem) |el| st = try self.lnEx(el, st);
                return st;
            },
            .value_if => |v| {
                st = try self.lnEx(v.cond, st);
                const a = try self.lnEx(v.a, st);
                const b = try self.lnEx(v.b, st);
                return (try self.lnJoin(a, b)).?;
            },
            .call => |c| for (c.args) |a| {
                st = try self.lnEx(a, st);
            },
            .rec_lit => |r| for (r.fields) |f| {
                st = try self.lnEx(f.value, st);
            },
            .arr_lit => |a| for (a.elems) |x| {
                st = try self.lnEx(x, st);
            },
            else => {},
        }
        return st;
    }

    /// two paths join: both must have consumed the same values (null: the path has left)
    fn lnJoin(self: *Lower, a: ?u64, b: ?u64) Error!?u64 {
        const x = a orelse return b;
        const y = b orelse return a;
        if (x == y) return x;
        var v: usize = 0;
        while ((x >> @intCast(v)) & 1 == (y >> @intCast(v)) & 1) v += 1;
        return self.lnErr(v, "a linear value is consumed on one path only, consume it on every path or on none:");
    }

    fn lnAllConsumed(self: *Lower, from: usize, st: u64) Error!void {
        var v = from;
        while (v < self.ln_vals.items.len) : (v += 1) if ((st >> @intCast(v)) & 1 == 0) return self.lnErr(v, "a linear value is not consumed before it goes out of scope:");
    }

    fn lnOuterSame(self: *Lower, n: usize, entry: u64, now: u64) Error!void {
        for (0..n) |v| if ((entry >> @intCast(v)) & 1 != (now >> @intCast(v)) & 1) return self.lnErr(v, "a linear value from outside the loop is consumed inside it:");
    }

    fn lnBlk(self: *Lower, list: []const ast.Stmt, st0: u64) Error!?u64 {
        const base0 = self.ln_vals.items.len;
        var st: ?u64 = st0;
        for (list) |*s| {
            if (st == null) break;
            st = try self.lnStm(s, st.?);
        }
        if (st) |x| {
            try self.lnAllConsumed(base0, x);
            st = x & ((@as(u64, 1) << @intCast(base0)) - 1);
        }
        self.ln_vals.shrinkRetainingCapacity(base0);
        return st;
    }

    fn lnLoop(self: *Lower, label: ?[]const u8, body: []const ast.Stmt, st: u64) Error!u64 {
        const n = self.ln_vals.items.len;
        try self.ln_loops.append(self.alloc, .{ .label = label, .n = n, .st = st });
        const a = try self.lnBlk(body, st);
        _ = self.ln_loops.pop();
        if (a) |x| try self.lnOuterSame(n, st, x);
        return st;
    }

    fn lnJump(self: *Lower, label: ?[]const u8, st: u64) Error!void {
        if (self.ln_loops.items.len == 0) return;
        var d = self.ln_loops.items.len - 1;
        if (label) |lab| while (d > 0) : (d -= 1) {
            if (self.ln_loops.items[d].label) |l| if (std.mem.eql(u8, l, lab)) break;
        };
        const lp = self.ln_loops.items[d];
        try self.lnAllConsumed(lp.n, st);
        try self.lnOuterSame(lp.n, lp.st, st);
    }

    fn lnJumpStm(self: *Lower, label: ?[]const u8, cond: ?*ast.Expr, st0: u64) Error!?u64 {
        var st = st0;
        if (cond) |c| st = try self.lnEx(c, st);
        try self.lnJump(label, st);
        return if (cond == null) null else st;
    }

    fn lnStm(self: *Lower, s: *const ast.Stmt, st0: u64) Error!?u64 {
        var st = st0;
        switch (s.data) {
            .let => |l| {
                var rk = self.lnType(l.init);
                st = try self.lnEx(l.init, st);
                if (rk == null and self.isLinear(l.rec)) rk = l.rec;
                if (rk) |r| {
                    const v = self.ln_vals.items.len;
                    try self.ln_vals.append(self.alloc, .{ .name = l.name, .pos = l.name_pos, .rec = r });
                    st &= (@as(u64, 1) << @intCast(v)) - 1;
                }
                return st;
            },
            .var_ => |x| {
                if (x.init) |ie| {
                    const rk = self.lnType(ie);
                    st = try self.lnEx(ie, st);
                    if (rk != null) return self.failD(x.name_pos, "a linear value is declared with `let`, not `var`:", x.name);
                }
                return st;
            },
            .assign => |a| {
                st = try self.lnEx(a.rhs, st);
                return try self.lnEx(a.lhs, st);
            },
            .expr => |e| {
                if (e.data == .call and std.mem.eql(u8, e.data.call.name, "consume") and self.fn_index.get("consume") == null) return try self.lnConsume(s, e, st);
                if (e.data == .call and self.lnType(e) != null) return self.failD(e.pos, "the result of this call is a linear value, so bind it with `let` and consume it:", e.data.call.name);
                return try self.lnEx(e, st);
            },
            .ret => |r| {
                if (r) |e| {
                    if (e.data == .name and e.mark == 0) if (self.lnFind(e.data.name)) |x| if (x.kind == 1) {
                        @constCast(e).mark = 2;
                    };
                    st = try self.lnEx(e, st);
                }
                try self.lnAllConsumed(0, st);
                return null;
            },
            .if_ => |x| {
                st = try self.lnEx(x.cond, st);
                const a = try self.lnBlk(x.then, st);
                const b = if (x.els) |e| try self.lnBlk(e, st) else st;
                return try self.lnJoin(a, b);
            },
            .while_ => |w| {
                st = try self.lnEx(w.cond, st);
                if (w.inv) |iv| _ = try self.lnEx(iv, st);
                return try self.lnLoop(w.label, w.body, st);
            },
            .loop => |w| {
                if (w.inv) |iv| _ = try self.lnEx(iv, st);
                return try self.lnLoop(w.label, w.body, st);
            },
            .break_ => |b| return try self.lnJumpStm(b.label, b.cond, st),
            .continue_ => |b| return try self.lnJumpStm(b.label, b.cond, st),
            .switch_ => |sw| {
                st = try self.lnEx(sw.value, st);
                var out: ?u64 = if (sw.els) |e| try self.lnBlk(e, st) else st;
                for (sw.arms) |a| out = try self.lnJoin(out, try self.lnBlk(a.body, st));
                return out;
            },
            .lease => |l| return try self.lnBlk(l.body, st),
        }
    }

    /// `consume(x)` ends x and becomes `if 1 == 0 {}`, so no later pass sees it
    fn lnConsume(self: *Lower, s: *const ast.Stmt, e: *const ast.Expr, st: u64) Error!u64 {
        const c = e.data.call;
        const home = "`consume` ends a linear value of a struct declared in the same file:";
        if (c.args.len != 1 or c.args[0].data != .name) return self.failD(e.pos, home, "consume");
        const a = c.args[0];
        const x = self.lnFind(a.data.name) orelse return self.failD(a.pos, home, a.data.name);
        if (x.kind != 1) return self.failD(a.pos, home, a.data.name);
        if ((st >> @intCast(x.v)) & 1 == 1) return self.failD(a.pos, "a linear value is used after it was moved:", a.data.name);
        const one = try self.alloc.create(ast.Expr);
        one.* = .{ .pos = e.pos, .data = .{ .int = "1" } };
        const zero = try self.alloc.create(ast.Expr);
        zero.* = .{ .pos = e.pos, .data = .{ .int = "0" } };
        const cond = try self.alloc.create(ast.Expr);
        cond.* = .{ .pos = e.pos, .data = .{ .binary = .{ .op = "==", .a = one, .b = zero } } };
        @constCast(s).data = .{ .if_ = .{ .cond = cond, .then = &.{}, .els = null } };
        return st | (@as(u64, 1) << @intCast(x.v));
    }

    // ---------------------------------------------------------------- struct values (a region each)

    fn plainParams(self: *Lower, ps: []const ast.Param) Error![]const ast.Param {
        var out: std.ArrayList(ast.Param) = .empty;
        for (ps) |p| if (p.rec == null and !p.rp) try out.append(self.alloc, p);
        return out.items;
    }

    /// the region of a struct value at the highest free slot, and the f64 region of its f64 array fields
    fn recRegion(self: *Lower, lay: *Layout, at: Pos) Error!usize {
        if (self.regions.items.len >= 64) return self.fail(at, "too many regions and record values (at most 64 together):");
        const g = self.regions.items.len;
        const ct = try self.fmt("{d}", .{lay.cells});
        try self.regions.append(self.alloc, .{ .name = "", .ty = .i64, .rec = lay, .slot = self.freeSlot(), .lo = 0, .hi = @intCast(lay.cells), .lo_text = "0", .hi_text = ct, .io = .plain, .pos = at, .value = true });
        if (lay.fwords > 0) {
            const ft = try self.fmt("{d}", .{lay.fwords});
            self.regions.items[g].fcomp = self.regions.items.len;
            try self.regions.append(self.alloc, .{ .name = "", .ty = .f64, .slot = self.freeSlot(), .lo = 0, .hi = @intCast(lay.fwords), .lo_text = "0", .hi_text = ft, .io = .plain, .pos = at, .value = true });
        }
        return g;
    }

    fn freeSlot(self: *Lower) i64 {
        var sl: i64 = 63;
        while (sl >= 0) : (sl -= 1) {
            var used = false;
            for (self.regions.items) |o| if (o.slot == sl) {
                used = true;
            };
            if (!used) return sl;
        }
        return 0;
    }

    const RecSeen = struct { name: []const u8, rec: []const u8 };

    /// the struct of a let: its type, a struct literal, a call of a function that returns one, or an earlier one
    fn letRec(self: *Lower, l: anytype, seen: []const RecSeen) ?[]const u8 {
        if (l.rec) |r| return r;
        switch (l.init.data) {
            .rec_lit => |r| return r.name,
            .call => |c| if (self.fn_index.get(c.name)) |fi| return self.fns.items[fi].decl.ret_rec,
            .name => |n| {
                var i = seen.len;
                while (i > 0) {
                    i -= 1;
                    if (std.mem.eql(u8, seen[i].name, n)) return seen[i].rec;
                }
            },
            else => {},
        }
        return null;
    }

    fn recSetupBlock(self: *Lower, list: []const ast.Stmt, seen: *std.ArrayList(RecSeen), any: *bool) Error!void {
        for (list) |*st| switch (st.data) {
            .let => |l| {
                if (self.letRec(l, seen.items)) |rn| {
                    const lay = self.structs.get(rn) orelse continue;
                    try self.rv_of.put(self.alloc, @intFromPtr(st), try self.recRegion(lay, l.name_pos));
                    try seen.append(self.alloc, .{ .name = l.name, .rec = rn });
                    any.* = true;
                }
            },
            .if_ => |x| {
                try self.recSetupBlock(x.then, seen, any);
                if (x.els) |e| try self.recSetupBlock(e, seen, any);
            },
            .while_ => |x| try self.recSetupBlock(x.body, seen, any),
            .loop => |x| try self.recSetupBlock(x.body, seen, any),
            .switch_ => |x| {
                for (x.arms) |a| try self.recSetupBlock(a.body, seen, any);
                if (x.els) |e| try self.recSetupBlock(e, seen, any);
            },
            .lease => |x| try self.recSetupBlock(x.body, seen, any),
            else => {},
        };
    }

    /// the regions of the struct values of each function, in the order of the functions: parameters, result, lets
    fn recSetup(self: *Lower) Error!void {
        for (self.fns.items) |*fi| {
            const d = fi.decl;
            if (fi.imported) continue;
            var sig = d.ret_rec != null;
            for (d.params) |p| if (p.rec != null) {
                sig = true;
            };
            var in_table = false;
            for (self.tables.items) |t| for (t.members) |m| if (std.mem.eql(u8, m, fi.name)) {
                in_table = true;
            };
            if (sig and (d.exported or in_table)) return self.failD(d.name_pos, "a function that takes or returns a record is called by its name in this program only:", d.name);
            var seen: std.ArrayList(RecSeen) = .empty;
            var any = sig;
            for (d.params) |*p| if (p.rec) |rn| {
                if (self.isBound(rn)) continue;
                const lay = self.structs.get(rn) orelse return self.failD(p.pos, "unknown type", rn);
                try self.rv_of.put(self.alloc, @intFromPtr(p), try self.recRegion(lay, p.pos));
                try seen.append(self.alloc, .{ .name = p.name, .rec = rn });
            };
            if (sig and d.params.len > 4) return self.failD(d.name_pos, "a function that takes or returns a record has at most 4 parameters:", d.name);
            if (d.ret_rec) |rn| if (!self.isBound(rn)) {
                const lay = self.structs.get(rn) orelse return self.failD(d.name_pos, "unknown type", rn);
                try self.rv_of.put(self.alloc, @intFromPtr(d), try self.recRegion(lay, d.name_pos));
            };
            try self.recSetupBlock(d.body, &seen, &any);
            if (!any) continue;
            if (d.pure or d.kind == .worker or d.kind == .kernel or d.effects != null or d.effects_none)
                return self.failD(d.name_pos, "a record value is used only by the entry and by ordinary functions without an `effects` clause, not by", d.name);
            if (self.reaches(fi.id, fi.id)) return self.failD(d.name_pos, "a function with a record value cannot call itself, directly or through another function:", d.name);
        }
    }

    /// whether function g is reached from the calls of function f
    fn reaches(self: *Lower, f: usize, g: usize) bool {
        const seen = self.alloc.alloc(bool, self.fns.items.len) catch return false;
        @memset(seen, false);
        return self.reachVisit(f, g, seen);
    }

    fn reachVisit(self: *Lower, f: usize, g: usize, seen: []bool) bool {
        var names: std.ArrayList([]const u8) = .empty;
        callNamesIn(self.fns.items[f].decl.body, &names, self.alloc) catch return false;
        for (names.items) |n| {
            const c = self.fn_index.get(n) orelse continue;
            if (c == g) return true;
            if (seen[c]) continue;
            seen[c] = true;
            if (self.reachVisit(c, g, seen)) return true;
        }
        return false;
    }

    fn recNew(self: *Lower, rg: usize) Error!void {
        const r = self.regions.items[rg];
        if (r.fcomp) |fc| {
            const f = self.regions.items[fc];
            try self.emitLine("RegionNew f64x1 {d} {s}", .{ f.slot, f.hi_text });
            self.f_moved &= ~(@as(u64, 1) << @intCast(fc));
        }
        try self.emitLine("RegionNew i64x1 {d} {s}", .{ r.slot, r.hi_text });
        self.f_moved &= ~(@as(u64, 1) << @intCast(rg));
    }

    fn recShiftTy(self: *Lower, src: usize, dst: usize, lane: []const u8) Error!void {
        const bs = @as(u64, 1) << @intCast(src);
        const bd = @as(u64, 1) << @intCast(dst);
        if (self.f_moved & bd == 0) try self.emitLine("RegionDrop {s} {d}", .{ lane, self.regions.items[dst].slot });
        try self.emitLine("RegionMove {s} {d} {d}", .{ lane, self.regions.items[src].slot, self.regions.items[dst].slot });
        self.f_moved = (self.f_moved | bs) & ~bd;
    }

    fn recShift(self: *Lower, src: usize, dst: usize) Error!void {
        if (self.regions.items[src].fcomp) |fs| try self.recShiftTy(fs, self.regions.items[dst].fcomp.?, "f64x1");
        try self.recShiftTy(src, dst, "i64x1");
    }

    /// the struct value regions moved away are made again (empty), so that every region exists where it is used
    fn recHeal(self: *Lower) Error!void {
        var i: usize = 0;
        while (self.f_moved != 0 and i < self.regions.items.len) : (i += 1) {
            if (self.f_moved & (@as(u64, 1) << @intCast(i)) != 0 and self.regions.items[i].value) try self.recNew(i);
        }
    }

    fn recLive(self: *Lower, b: *const Binding, at: Pos, text: []const u8) Error!void {
        if (self.opts.check and self.f_rmv & (@as(u64, 1) << @intCast(b.rec_rg.?)) != 0) return self.failD(at, "use of a record value that was moved:", text);
    }

    /// the struct value named by x, moved out (its region is returned)
    fn recTake(self: *Lower, x: *const ast.Expr, lay: *Layout, ret: bool) Error!usize {
        const msg = "expected a record value (a literal `NAME { f: e, .. }`, the name of a record value or a call that returns one):";
        if (x.data != .name) return self.failD(x.pos, msg, exprText(x));
        const b = self.lookup(x.data.name) orelse return self.failD(x.pos, msg, x.data.name);
        const rg = b.rec_rg orelse return self.failD(x.pos, msg, x.data.name);
        if (self.regions.items[rg].rec.? != lay) return self.failD(x.pos, "the record value has another type than the one expected here:", x.data.name);
        try self.recLive(b, x.pos, x.data.name);
        if (!ret and b.rec_depth < self.f_loops.items.len) try self.softD(x.pos, "a record value declared outside a loop cannot be moved inside it:", x.data.name);
        self.f_rmv |= @as(u64, 1) << @intCast(rg);
        return rg;
    }

    /// the value x into the struct value region dst: a literal is written there, a call's result and a named value moved
    fn recInto(self: *Lower, dst: usize, x: *const ast.Expr, ret: bool) Error!void {
        const lay = self.regions.items[dst].rec.?;
        switch (x.data) {
            .rec_lit => |rl| {
                if (!std.mem.eql(u8, rl.name, lay.name)) return self.failD(x.pos, "the record value has another type than the one expected here:", rl.name);
                try self.recNew(dst);
                try self.recFill(x, dst, 0, 0);
                return;
            },
            .call => |c| if (self.fn_index.get(c.name)) |fx| {
                const fi = &self.fns.items[fx];
                if (fi.decl.ret_rec) |rr| {
                    if (!std.mem.eql(u8, rr, lay.name)) return self.failD(c.name_pos, "the record value has another type than the one expected here:", c.name);
                    _ = try self.userCall(x, fi, c.args, .discard);
                    try self.recShift(self.rv_of.get(@intFromPtr(fi.decl)).?, dst);
                    return;
                }
            },
            else => {},
        }
        const src = try self.recTake(x, lay, ret);
        try self.recShift(src, dst);
    }

    fn recLet(self: *Lower, name: []const u8, ie: *const ast.Expr, rg: usize) Error!void {
        try self.recInto(rg, ie, false);
        try self.bind(.{ .name = name, .kind = .label, .op = .{ .text = "", .ty = .i64 }, .is_let = true, .rec_rg = rg, .rec_depth = self.f_loops.items.len });
        self.f_rmv &= ~(@as(u64, 1) << @intCast(rg));
    }

    fn fieldCode(f: SField) u8 {
        if (std.mem.eql(u8, f.ty, "i64")) return 0;
        if (std.mem.eql(u8, f.ty, "u8")) return 1;
        return 2;
    }

    const PathAt = struct { f: SField, off: u64, foff: u64 };

    /// the field named by the part of `text` after its first dot, in the struct lay
    fn recPath(self: *Lower, lay: *Layout, text: []const u8, at: Pos, want_arr: bool) Error!PathAt {
        const d0 = std.mem.indexOfScalar(u8, text, '.').?;
        var rest = text[d0 + 1 ..];
        var cur = lay;
        var off: u64 = 0;
        var foff: u64 = 0;
        while (true) {
            const d = std.mem.indexOfScalar(u8, rest, '.');
            const part = if (d) |x| rest[0..x] else rest;
            var found: ?SField = null;
            for (cur.fields) |x| if (std.mem.eql(u8, x.name, part)) {
                found = x;
            };
            const f = found orelse return self.failD(at, "no such field in the record:", text);
            off += f.cell;
            foff += f.fcell;
            if (d) |x| {
                cur = f.sub orelse return self.failD(at, "no such field in the record:", text);
                rest = rest[x + 1 ..];
                continue;
            }
            if (f.arr != null) {
                if (!want_arr) return self.failD(at, "an array field is not a value, name one of its elements:", text);
            } else if (f.sub != null) {
                return self.failD(at, "a field that holds a record is not a value, name one of its fields:", text);
            } else if (want_arr) {
                return self.failD(at, "no such field in the record:", text);
            } else if (fieldCode(f) == 2) return self.failD(at, "only an i64 or u8 field can be read or written:", text);
            return .{ .f = f, .off = off, .foff = foff };
        }
    }

    fn recLoad(self: *Lower, b: *const Binding, text: []const u8, at: Pos, dest: Dest) Error!Op {
        try self.recLive(b, at, text);
        const rg = b.rec_rg.?;
        const pa = try self.recPath(self.regions.items[rg].rec.?, text, at, false);
        return self.node(dest, .i64, "RegionLoad i64x1 {d} {d}", .{ self.regions.items[rg].slot, pa.off });
    }

    fn recAssign(self: *Lower, b: *const Binding, text: []const u8, at: Pos, compound: bool, bop: []const u8, lhs: *const ast.Expr, rhs: *const ast.Expr, op_pos: Pos) Error!void {
        const rg = b.rec_rg.?;
        const pa = try self.recPath(self.regions.items[rg].rec.?, text, at, false);
        var v: Op = undefined;
        if (compound) {
            const cur = try self.recLoad(b, text, at, .none);
            const rv = try self.expr(rhs, .none);
            v = try self.binaryOp(lhs, bop, cur, rv, .none);
        } else v = try self.expr(rhs, .none);
        if (v.ty != .i64) try self.soft(op_pos, "a record field takes an i64 value:");
        try self.recLive(b, at, text);
        try self.emitLine("RegionStore i64x1 {d} {d} {s}", .{ self.regions.items[rg].slot, pa.off, v.text });
    }

    fn fieldTy(at: FieldAt) T {
        if (at.kind == .f64s) return .f64;
        if (std.mem.eql(u8, at.ty, "u8")) return .u8;
        if (std.mem.eql(u8, at.ty, "bool")) return .bool;
        return .i64;
    }

    /// the address of `v.f[j]` in the struct value v
    fn recElemAddr(self: *Lower, b: *const Binding, text: []const u8, at: Pos, ej: *const ast.Expr) Error!FieldAt {
        try self.recLive(b, at, text);
        const rg = b.rec_rg.?;
        const r = self.regions.items[rg];
        const pa = try self.recPath(r.rec.?, text, at, true);
        const isf = std.mem.eql(u8, pa.f.ty, "f64");
        const slot = if (isf) self.regions.items[r.fcomp.?].slot else r.slot;
        const base = if (isf) pa.foff else pa.off;
        return self.elemAt(.{ .text = try self.fmt("{d}", .{base}), .ty = .i64, .lit = @intCast(base) }, pa.f, slot, ej);
    }

    /// under --no-check rux keeps the bounds check of an index past the end, as for a computed index
    fn oobCheck(self: *Lower, j: []const u8, n: anytype) Error!void {
        const c = try self.node(.none, .bool, "CmpLtU {s} {d}", .{ j, n });
        const nc = try self.node(.none, .bool, "MaskNot {s}", .{c.text});
        try self.emitLine("If {s}", .{nc.text});
        try self.emitLine("_ = FailExit", .{});
        try self.emitLine("End", .{});
    }

    /// the element j of the array field f whose first cell is at a
    fn elemAt(self: *Lower, a: Op, f: SField, slot: i64, ej: *const ast.Expr) Error!FieldAt {
        const n = f.arr.?;
        const isf = std.mem.eql(u8, f.ty, "f64");
        const j = try self.expr(ej, .none);
        if (j.ty != .i64) return self.fail(ej.pos, "an index must be i64");
        const bytes = std.mem.eql(u8, f.ty, "u8") or std.mem.eql(u8, f.ty, "bool");
        if (j.lit) |jv| {
            if (jv < 0 or jv >= @as(i64, @intCast(n))) {
                if (self.opts.check) return self.fail(ej.pos, try self.fmt("index {d} is past the end of the array `{s}` (length {d})", .{ jv, f.name, n }));
                try self.oobCheck(j.text, n);
            }
            if (bytes) {
                const ad = try self.node(.none, .i64, "Add {s} {d}", .{ a.text, jv >> 3 });
                return .{ .slot = slot, .kind = .bytes, .ty = f.ty, .addr = ad, .shift = try self.fmt("{d}", .{(jv & 7) * 8}) };
            }
        } else {
            const c = try self.node(.none, .bool, "CmpLtU {s} {d}", .{ j.text, n });
            const nc = try self.node(.none, .bool, "MaskNot {s}", .{c.text});
            try self.emitLine("If {s}", .{nc.text});
            try self.emitLine("_ = FailExit", .{});
            try self.emitLine("End", .{});
            if (bytes) {
                const lo = try self.node(.none, .i64, "BitAnd {s} 7", .{j.text});
                const sh = try self.node(.none, .i64, "Shl {s} 3", .{lo.text});
                const w = try self.node(.none, .i64, "ShrU {s} 3", .{j.text});
                const ad = try self.node(.none, .i64, "Add {s} {s}", .{ a.text, w.text });
                return .{ .slot = slot, .kind = .bytes, .ty = f.ty, .addr = ad, .shift = sh.text };
            }
        }
        const ad = try self.node(.none, .i64, "Add {s} {s}", .{ a.text, j.text });
        return .{ .slot = slot, .kind = if (isf) .f64s else .i64s, .ty = f.ty, .addr = ad };
    }

    /// the fields of the struct literal x into the region rg, at cell off (and f64 word foff)
    fn recFill(self: *Lower, x: *const ast.Expr, rg: usize, off: u64, foff: u64) Error!void {
        const rl = x.data.rec_lit;
        const lay = self.structs.get(rl.name).?;
        const r = self.regions.items[rg];
        for (rl.fields, 0..) |fi, k| {
            var found: ?SField = null;
            for (lay.fields) |f| if (std.mem.eql(u8, f.name, fi.name)) {
                found = f;
            };
            const f = found orelse return self.failD(fi.pos, "no such field in the record:", fi.name);
            for (rl.fields[0..k]) |o| if (std.mem.eql(u8, o.name, fi.name)) return self.failD(fi.pos, "duplicate record field", fi.name);
            const v = fi.value;
            if (f.arr) |n| {
                if (v.data != .arr_lit) return self.failD(fi.pos, "this field takes an array literal, `[e; N]` or `[a, b, ..]`:", fi.name);
                if (std.mem.eql(u8, f.ty, "f64")) {
                    try self.arrFill(v, f, n, self.regions.items[r.fcomp.?].slot, foff + f.fcell);
                } else try self.arrFill(v, f, n, r.slot, off + f.cell);
                continue;
            }
            if (v.data == .arr_lit) return self.failD(fi.pos, "an array literal is the value of an array field only:", fi.name);
            if (f.sub) |sub| {
                if (v.data != .rec_lit) return self.failD(fi.pos, "the value of this field is a record literal:", fi.name);
                if (!std.mem.eql(u8, v.data.rec_lit.name, sub.name)) return self.failD(fi.pos, "the record value has another type than the one expected here:", fi.name);
                try self.recFill(v, rg, off + f.cell, foff + f.fcell);
                continue;
            }
            if (fieldCode(f) == 2) return self.failD(fi.pos, "only an i64 or u8 field can be read or written:", fi.name);
            const xv = try self.expr(v, .none);
            if (xv.ty != .i64) try self.softD(fi.pos, "a record field takes an i64 value:", fi.name);
            try self.emitLine("RegionStore i64x1 {d} {d} {s}", .{ r.slot, off + f.cell, xv.text });
        }
        if (rl.fields.len != lay.fields.len) return self.failD(x.pos, "a record literal gives every field a value, a field is missing in", rl.name);
    }

    fn arrValue(self: *Lower, x: *const ast.Expr, ty: []const u8) Error!Op {
        const v = try self.expr(x, .none);
        const want: T = if (std.mem.eql(u8, ty, "u8")) .u8 else if (std.mem.eql(u8, ty, "bool")) .bool else if (std.mem.eql(u8, ty, "f64")) .f64 else .i64;
        if (v.ty != want) return self.fail(x.pos, "the type of the element differs from the type of the array field");
        if (want == .u8 or want == .bool) {
            const c = try self.node(.none, .i64, "Cast {s}", .{v.text});
            return self.node(.none, .i64, "BitAnd {s} 255", .{c.text});
        }
        return v;
    }

    fn isZero(x: *const ast.Expr) bool {
        switch (x.data) {
            .int => |t| return (parseIntText(t) orelse 1) == 0,
            .call => |c| if (std.mem.eql(u8, c.name, "u8") and c.args.len == 1 and c.args[0].data == .int) return (parseIntText(c.args[0].data.int) orelse 1) == 0,
            else => {},
        }
        return false;
    }

    /// an array literal into the cells of an array field: bytes packed 8 to a cell
    fn arrFill(self: *Lower, x: *const ast.Expr, f: SField, n: u64, slot: i64, at: u64) Error!void {
        const al = x.data.arr_lit;
        const got: u64 = al.count orelse al.elems.len;
        if (got != n) return self.fail(x.pos, "the array literal has another length than the field");
        const bytes = std.mem.eql(u8, f.ty, "u8") or std.mem.eql(u8, f.ty, "bool");
        const lane: []const u8 = if (std.mem.eql(u8, f.ty, "f64")) "f64x1" else "i64x1";
        if (al.count != null) {
            var v = try self.arrValue(al.elems[0], f.ty);
            if (isZero(al.elems[0])) return;
            var cells = n;
            var tail: u64 = 0;
            if (bytes) {
                cells = (n + 7) >> 3;
                tail = n & 7;
                v = try self.node(.none, .i64, "Mul {s} 72340172838076673", .{v.text});
            }
            if (cells > 4096) return self.fail(x.pos, "an array literal `[e; N]` fills at most 4096 cells");
            var i: u64 = 0;
            while (i < cells) : (i += 1) {
                if (tail > 0 and i + 1 == cells) v = try self.node(.none, .i64, "ShrU {s} {d}", .{ v.text, 64 - 8 * tail });
                try self.emitLine("RegionStore {s} {d} {d} {s}", .{ lane, slot, at + i, v.text });
            }
            return;
        }
        var acc: Op = undefined;
        for (al.elems, 0..) |ex, ii| {
            const i: u64 = @intCast(ii);
            var v = try self.arrValue(ex, f.ty);
            var cell = i;
            var full = true;
            if (bytes) {
                if (i & 7 > 0) {
                    const sh = try self.node(.none, .i64, "Shl {s} {d}", .{ v.text, (i & 7) << 3 });
                    v = try self.node(.none, .i64, "BitOr {s} {s}", .{ acc.text, sh.text });
                }
                acc = v;
                cell = i >> 3;
                full = (i & 7) == 7 or i + 1 == n;
            }
            if (full) try self.emitLine("RegionStore {s} {d} {d} {s}", .{ lane, slot, at + cell, v.text });
        }
    }

    // ---------------------------------------------------------------- SysResult (error-handling.md)

    /// the name of a call as the source writes it (a module's function has a qualified name after linking)
    fn written(e: *const ast.Expr) []const u8 {
        if (e.data == .call and e.data.call.written.len > 0) return e.data.call.written;
        return if (e.data == .call) e.data.call.name else "";
    }

    /// a statement that never ends: sys_exit or a call of a noreturn function
    fn divergingCall(self: *Lower, e: *const ast.Expr) bool {
        if (e.data != .call) return false;
        const n = e.data.call.name;
        if (self.fn_index.get(n)) |fi| return self.fns.items[fi].decl.nr;
        return std.mem.eql(u8, n, "sys_exit");
    }

    /// the statements end in a diverging call, or in an if whose two branches do
    fn diverges(self: *Lower, list: []const ast.Stmt) bool {
        if (list.len == 0) return false;
        return switch (list[list.len - 1].data) {
            .expr => |e| self.divergingCall(e),
            .if_ => |i| if (i.els) |e| self.diverges(i.then) and self.diverges(e) else false,
            // an empty loop has no way out but its bound (trap 70)
            .loop => |l| l.body.len == 0,
            else => false,
        };
    }

    fn srBuiltin(name: []const u8) bool {
        return parse.resSys(name) != null;
    }

    /// res_X is sys_X that gives a SysResult
    fn srSys(name: []const u8) []const u8 {
        return parse.resSys(name) orelse name;
    }

    /// a call that gives a SysResult: a function with that result, or a res_ builtin
    fn srCall(self: *Lower, e: *const ast.Expr) bool {
        if (e.data != .call) return false;
        const n = e.data.call.name;
        if (self.fn_index.get(n)) |fi| return self.fns.items[fi].decl.sr;
        return srBuiltin(n);
    }

    /// a switch or a return takes the SysResult named by e
    fn srTake(self: *Lower, e: *const ast.Expr) Error!void {
        const n = if (e.data == .name) e.data.name else "";
        const b = self.lookup(n) orelse return self.failD(e.pos, "a switch with the arms of a SysResult needs a SysResult:", n);
        if (b.sr == null) return self.failD(e.pos, "a switch with the arms of a SysResult needs a SysResult:", n);
        if (b.sr.?.taken) return self.failD(e.pos, "a SysResult was already matched or returned:", n);
        if (b.sr.?.depth != self.depth) return self.failD(e.pos, "a SysResult must be matched or returned in the block that bound it:", n);
        b.sr.?.taken = true;
    }

    fn srCheck(self: *Lower, scope: usize, msg: []const u8) Error!void {
        for (self.f_scopes.items[scope].items) |b| if (b.sr) |x| if (!x.taken) return self.failD(x.pos, msg, b.name);
    }

    fn srCheckAll(self: *Lower, msg: []const u8) Error!void {
        for (0..self.f_scopes.items.len) |i| try self.srCheck(i, msg);
    }

    /// `return SysResult.Ok(v)` traps when v < 0, `SysResult.Err(v)` when 0 <= v
    fn srSign(self: *Lower, v: Op, m: u8) Error!void {
        const z = try self.node(.none, .i64, "ConstI64 0", .{});
        const lt = try self.node(.none, .bool, "CmpLt {s} {s}", .{ v.text, z.text });
        if (m == 2) return self.ckTrap(lt);
        try self.emitLine("If {s}", .{lt.text});
        try self.emitLine("_ = FailExit", .{});
        try self.emitLine("End", .{});
    }

    fn srRd(e: ?*const ast.Expr, nt: []const u8, any: bool) bool {
        const x = e orelse return false;
        return switch (x.data) {
            .name => |n| any and std.mem.eql(u8, n, nt),
            .binary => |b| srRd(b.a, nt, any) or srRd(b.b, nt, any),
            .index => |ix| srRd(ix.idx, nt, any),
            .unary => |u| srRd(u.a, nt, any),
            .call => |c| blk: {
                for (c.args) |a| if (srRd(a, nt, true)) break :blk true;
                break :blk false;
            },
            else => false,
        };
    }

    const SrLoop = struct { label: ?[]const u8, ex: i8 };

    fn srComb(a: i8, b: i8) i8 {
        if (a < 0) return b;
        if (b < 0) return a;
        return @min(a, b);
    }

    fn rdi(b: bool) i8 {
        return if (b) 1 else 0;
    }

    /// R7': the status after the statements of the Err arm: -1 the path ends, 0 it goes on and the error was not read,
    /// 1 it goes on after a read; a path that leaves the arm before a read is refused
    fn srWalk(self: *Lower, list: []const ast.Stmt, rd: i8, nt: []const u8, loops: *std.ArrayList(SrLoop)) Error!i8 {
        var r = rd;
        for (list) |s| switch (s.data) {
            .ret => |v| {
                const err = if (v) |x| x.sr == 2 else false;
                if (!err and r == 0 and !srRd(v, nt, true)) return self.failD(s.pos, "this leaves the Err arm before it looks at its error, without an exit and without `return SysResult.Err(..)`:", "return");
                return -1;
            },
            .expr => |e| {
                if (self.divergingCall(e)) return -1;
                r |= rdi(srRd(e, nt, false));
            },
            .if_ => |i| {
                const r1 = r | rdi(srRd(i.cond, nt, true));
                var st = try self.srWalk(i.els orelse &.{}, r1, nt, loops);
                st = srComb(st, try self.srWalk(i.then, r1, nt, loops));
                if (st < 0) return -1;
                r = st;
            },
            .switch_ => |sw| {
                const r1 = r | rdi(srRd(sw.value, nt, true));
                var st = try self.srWalk(sw.els orelse &.{}, r1, nt, loops);
                for (sw.arms) |a| st = srComb(st, try self.srWalk(a.body, r1, nt, loops));
                if (st < 0) return -1;
                r = st;
            },
            .lease => |l| {
                r = try self.srWalk(l.body, r, nt, loops);
                if (r < 0) return -1;
            },
            .while_, .loop => {
                var r1 = r;
                var ex: i8 = -1;
                var body: []const ast.Stmt = undefined;
                var label: ?[]const u8 = null;
                if (s.data == .while_) {
                    r1 = r | rdi(srRd(s.data.while_.cond, nt, true));
                    ex = r1;
                    body = s.data.while_.body;
                    label = s.data.while_.label;
                } else {
                    body = s.data.loop.body;
                    label = s.data.loop.label;
                }
                try loops.append(self.alloc, .{ .label = label, .ex = ex });
                _ = try self.srWalk(body, r1, nt, loops);
                r = loops.pop().?.ex;
                if (r < 0) return -1;
            },
            .break_, .continue_ => {
                const b = if (s.data == .break_) .{ s.data.break_.label, s.data.break_.cond } else .{ s.data.continue_.label, s.data.continue_.cond };
                const b_label: ?[]const u8 = b[0];
                const b_cond: ?*ast.Expr = b[1];
                const rc = r | rdi(srRd(b_cond, nt, true));
                var tg: ?usize = null;
                if (b_label) |lab| {
                    var i = loops.items.len;
                    while (i > 0) {
                        i -= 1;
                        if (loops.items[i].label) |l2| if (std.mem.eql(u8, l2, lab)) {
                            tg = i;
                            break;
                        };
                    }
                } else if (loops.items.len > 0) tg = loops.items.len - 1;
                if (tg) |t| {
                    if (s.data == .break_) loops.items[t].ex = srComb(loops.items[t].ex, rc);
                } else if (rc == 0) return self.failD(s.pos, "this leaves the Err arm before it looks at its error, without an exit and without `return SysResult.Err(..)`:", if (s.data == .break_) "break" else "continue");
                if (b_cond == null) return -1;
                r = rc;
            },
            .let => |l| r |= rdi(srRd(l.init, nt, false)),
            .var_ => |v| r |= rdi(srRd(v.init, nt, false)),
            .assign => |a| r |= rdi(srRd(a.lhs, nt, false) or srRd(a.rhs, nt, false)),
        };
        return r;
    }

    /// an arm that ends the program: a FailExit that no run reaches tells the verifier so (a noreturn call does not)
    fn srGone(self: *Lower, arm: []const ast.Stmt) Error!void {
        if (self.f_unreach or !try self.srEnds(arm)) return;
        try self.emitLine("_ = FailExit", .{});
        self.f_unreach = true;
    }

    /// every path of the arm (`let x = r`, then its statements) ends in sys_exit, a noreturn call, a return or a jump
    fn srEnds(self: *Lower, arm: []const ast.Stmt) Error!bool {
        var loops: std.ArrayList(SrLoop) = .empty;
        return try self.srWalk(arm, 1, arm[0].data.let.name, &loops) < 0;
    }

    fn srErrArm(self: *Lower, then: []const ast.Stmt, at: Pos) Error!void {
        const nt = then[0].data.let.name;
        var loops: std.ArrayList(SrLoop) = .empty;
        if (then.len == 1 or try self.srWalk(then[1..], 0, nt, &loops) == 0)
            return self.failD(at, "the Err arm must look at its error (in a condition, as an argument of a call or in a return) or end in sys_exit, in a call of a noreturn function or in `return SysResult.Err(..)`:", "SysResult.Err");
    }

    // ---------------------------------------------------------------- contracts (D-M15, D-M16)

    /// one clause as run-time checks, in the mode of the clause
    fn ckClause(self: *Lower, c: *const ast.Expr, mode: u8) Error!void {
        const save = self.ctr;
        self.ctr = mode;
        defer self.ctr = save;
        try self.ckExpr(c);
    }

    /// `&&` splits (the operands are pure), a forall is two checks, anything else is one check
    fn ckExpr(self: *Lower, e: *const ast.Expr) Error!void {
        switch (e.data) {
            .forall => |fa| return self.ckForall(e, fa.var_, fa.hi, fa.body),
            .binary => |b| if (std.mem.eql(u8, b.op, "&&")) {
                try self.ckExpr(b.a);
                try self.ckExpr(b.b);
                return;
            },
            else => {},
        }
        const c = try self.condition(e);
        try self.ckTrap(c);
    }

    /// `$t = MaskNot c`, `If $t`, `_ = FailExit`, `End`
    fn ckTrap(self: *Lower, c: Op) Error!void {
        const n = try self.node(.none, .bool, "MaskNot {s}", .{c.text});
        try self.emitLine("If {s}", .{n.text});
        try self.emitLine("_ = FailExit", .{});
        try self.emitLine("End", .{});
    }

    fn hasVar(e: *const ast.Expr, v: []const u8) bool {
        return switch (e.data) {
            .name => |s| std.mem.eql(u8, s, v),
            .binary => |b| hasVar(b.a, v) or hasVar(b.b, v),
            .unary => |u| hasVar(u.a, v),
            else => false,
        };
    }

    /// a forall body is linear in its variable: + and -, a constant times it, unary minus
    fn ckLin(self: *Lower, e: *const ast.Expr, v: []const u8) Error!void {
        const msg = "a forall body must be linear in its variable, and this operator is not allowed:";
        switch (e.data) {
            .int, .name => return,
            .unary => |u| if (u.op == '-') return self.ckLin(u.a, v) else return self.failD(e.pos, msg, "!"),
            .binary => |b| {
                if (std.mem.eql(u8, b.op, "*")) {
                    if (hasVar(b.a, v) and hasVar(b.b, v)) return self.failD(e.pos, msg, b.op);
                } else if (!(std.mem.eql(u8, b.op, "+") or std.mem.eql(u8, b.op, "-"))) return self.failD(e.pos, msg, b.op);
                try self.ckLin(b.a, v);
                try self.ckLin(b.b, v);
            },
            .call => |c| return self.failD(e.pos, msg, c.name),
            .index => |ix| return self.failD(e.pos, msg, ix.base),
            else => return self.failD(e.pos, msg, exprText(e)),
        }
    }

    /// `forall i in 0..N: B` at run time: B is linear in i, so it holds on 0..N-1 when it holds at 0 and at N-1;
    /// an empty range holds. i is bound to N - N, then to N - 1.
    fn ckForall(self: *Lower, e: *const ast.Expr, v: []const u8, hi: *const ast.Expr, body: *const ast.Expr) Error!void {
        if (self.ctr == 3) return self.failD(e.pos, "a forall is not supported in an invariant:", "forall");
        if (body.data != .binary) return self.failD(e.pos, "a forall body must be linear in its variable, and this operator is not allowed:", "forall");
        try self.ckLin(body.data.binary.a, v);
        try self.ckLin(body.data.binary.b, v);
        const n = try self.expr(hi, .none);
        if (n.ty != .i64) return self.failD(e.pos, "a forall bound must be an i64:", "forall");
        const et = try self.node(.none, .bool, "CmpLt {s} 1", .{n.text});
        const gt = try self.node(.none, .bool, "MaskNot {s}", .{et.text});
        try self.emitLine("If {s}", .{gt.text});
        const z0 = try self.node(.none, .i64, "Sub {s} {s}", .{ n.text, n.text });
        const slot = self.f_next_slot;
        try self.pushScope();
        try self.bind(.{ .name = v, .kind = .alias, .op = z0, .is_let = true });
        try self.ckTrap(try self.condition(body));
        const z1 = try self.node(.none, .i64, "Sub {s} 1", .{n.text});
        self.lookup(v).?.op = z1;
        try self.ckTrap(try self.condition(body));
        self.popScope(slot);
        try self.emitLine("End", .{});
    }

    // ---------------------------------------------------------------- the order of the functions

    fn callNames(e: *const ast.Expr, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
        switch (e.data) {
            .int, .float, .str, .name => {},
            .unary => |x| try callNames(x.a, out, alloc),
            .binary => |x| {
                try callNames(x.a, out, alloc);
                try callNames(x.b, out, alloc);
            },
            .call => |c| {
                try out.append(alloc, c.name);
                for (c.args) |a| try callNames(a, out, alloc);
            },
            .index => |ix| {
                try callNames(ix.idx, out, alloc);
                if (ix.elem) |x| try callNames(x, out, alloc);
            },
            .call_table => |c| {
                try callNames(c.idx, out, alloc);
                for (c.args) |a| try callNames(a, out, alloc);
            },
            .value_if => |v| {
                try callNames(v.cond, out, alloc);
                try callNames(v.a, out, alloc);
                try callNames(v.b, out, alloc);
            },
            .forall => |fa| {
                try callNames(fa.hi, out, alloc);
                try callNames(fa.body, out, alloc);
            },
            .rec_lit => |r| for (r.fields) |f| try callNames(f.value, out, alloc),
            .arr_lit => |a| for (a.elems) |x| try callNames(x, out, alloc),
        }
    }

    fn callNamesIn(list: []const ast.Stmt, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
        for (list) |s| switch (s.data) {
            .let => |l| try callNames(l.init, out, alloc),
            .var_ => |v| if (v.init) |i| try callNames(i, out, alloc),
            .assign => |a| {
                try callNames(a.lhs, out, alloc);
                try callNames(a.rhs, out, alloc);
            },
            .if_ => |i| {
                try callNames(i.cond, out, alloc);
                try callNamesIn(i.then, out, alloc);
                if (i.els) |e| try callNamesIn(e, out, alloc);
            },
            .while_ => |w| {
                try callNames(w.cond, out, alloc);
                if (w.inv) |x| try callNames(x, out, alloc);
                try callNamesIn(w.body, out, alloc);
            },
            .loop => |l| {
                if (l.inv) |x| try callNames(x, out, alloc);
                try callNamesIn(l.body, out, alloc);
            },
            .break_ => |b| if (b.cond) |c| try callNames(c, out, alloc),
            .continue_ => |b| if (b.cond) |c| try callNames(c, out, alloc),
            .ret => |r| if (r) |e| try callNames(e, out, alloc),
            .expr => |e| try callNames(e, out, alloc),
            .switch_ => |sw| {
                try callNames(sw.value, out, alloc);
                for (sw.arms) |a| {
                    try callNames(a.value, out, alloc);
                    try callNamesIn(a.body, out, alloc);
                }
                if (sw.els) |e| try callNamesIn(e, out, alloc);
            },
            .lease => |l| try callNamesIn(l.body, out, alloc),
        };
    }

    fn fnDepth(f: *const ast.Fn) bool {
        for (f.attrs) |a| if (std.mem.eql(u8, a.name, "depth")) return true;
        return false;
    }

    fn orderVisit(self: *Lower, i: usize, rank: []i64, next: *i64, cyc: *bool) Error!void {
        rank[i] = -2;
        const d = self.fns.items[i].decl;
        var names: std.ArrayList([]const u8) = .empty;
        for (d.requires) |c| try callNames(c, &names, self.alloc);
        for (d.ensures) |c| try callNames(c, &names, self.alloc);
        try callNamesIn(d.body, &names, self.alloc);
        for (names.items) |n| {
            if (self.fn_index.get(n) == null) if (self.traitOp(n)) |ko| {
                // a call of an operation of a trait reaches the functions of its impls (order_trait)
                for (0..2) |a| if (self.traits.items[ko[0]].impl[a][ko[1]]) |fname| if (self.fn_index.get(fname)) |c| {
                    if (self.fns.items[c].imported or fnDepth(self.fns.items[c].decl)) continue;
                    if (rank[c] == -1) try self.orderVisit(c, rank, next, cyc);
                    if (rank[c] == -2) cyc.* = true;
                };
                continue;
            };
            const c = self.fn_index.get(n) orelse continue;
            const cf = self.fns.items[c];
            if (cf.imported or fnDepth(cf.decl)) continue;
            if (rank[c] == -1) try self.orderVisit(c, rank, next, cyc);
            if (rank[c] == -2) cyc.* = true;
        }
        rank[i] = next.*;
        next.* += 1;
    }

    /// the order in which the functions are lowered, and their ids: a function comes after every function that it
    /// calls (the verifier takes a call to a later function as a possible cycle), unless the declared cap has DIVERGE
    /// or the calls form a cycle; the dead functions come last. Imported functions take the first ids.
    fn orderFns(self: *Lower) Error![]usize {
        const n = self.fns.items.len;
        const rank = try self.alloc.alloc(i64, n);
        @memset(rank, -1);
        var next: i64 = 0;
        var cyc = false;
        var cyc0 = false;
        for ([_]bool{ false, true }) |dead| {
            for ([_]bool{ true, false }) |bounded| {
                for (self.fns.items, 0..) |fi, i| {
                    if (fi.imported or fi.decl.dead != dead or fnDepth(fi.decl) != bounded or rank[i] != -1) continue;
                    try self.orderVisit(i, rank, &next, &cyc);
                }
            }
            if (!dead) cyc0 = cyc;
        }
        const keep = !self.cap_auto and (self.cap_mask & Cap.DIVERGE) != 0;
        if (keep or cyc0) {
            next = 0;
            for ([_]bool{ false, true }) |dead| {
                for (self.fns.items, 0..) |fi, i| if (!fi.imported and fi.decl.dead == dead) {
                    rank[i] = next;
                    next += 1;
                };
            }
        }
        var nimp: usize = 0;
        for (self.fns.items) |*fi| if (fi.imported) {
            fi.id = nimp;
            nimp += 1;
        };
        const order = try self.alloc.alloc(usize, n - nimp);
        for (self.fns.items, 0..) |*fi, i| if (!fi.imported) {
            const r: usize = @intCast(rank[i]);
            fi.id = nimp + r;
            order[r] = i;
        };
        return order;
    }

    /// a dead function is lowered for its errors, with every capability, and its output is dropped
    fn lowerDead(self: *Lower, fi: *const FnInfo) Error!void {
        const body_len = self.body.list.items.len;
        const hdr_len = self.hdr_body.items.len;
        const lab = self.label_counter;
        const mask = self.cap_mask;
        const cneed = self.cap_need;
        const un = self.cap_union;
        const nflex = self.cap_flex.items.len;
        const ncalls = self.calls.items.len;
        const auto = self.cap_auto;
        self.cap_mask = 0xffff;
        self.cap_auto = false;
        try self.lowerFn(fi);
        self.cap_mask = mask;
        self.cap_auto = auto;
        self.cap_need = cneed;
        self.cap_union = un;
        self.cap_flex.shrinkRetainingCapacity(nflex);
        self.calls.shrinkRetainingCapacity(ncalls);
        self.body.list.shrinkRetainingCapacity(body_len);
        self.hdr_body.shrinkRetainingCapacity(hdr_len);
        self.label_counter = lab;
    }

    fn hasCycle(self: *Lower) bool {
        const n = self.fns.items.len;
        const color = self.alloc.alloc(u8, n) catch return true;
        @memset(color, 0);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (color[i] == 0 and self.dfs(i, color)) return true;
        }
        return false;
    }

    fn dfs(self: *Lower, u: usize, color: []u8) bool {
        color[u] = 1;
        for (self.calls.items) |e| {
            if (e[0] != u) continue;
            // a call to a function with `@depth(N)` is bounded: it makes no cycle (gen3 call: pk_edge, no add_edge)
            if (fnDepth(self.fns.items[e[1]].decl)) continue;
            if (color[e[1]] == 1) return true;
            if (color[e[1]] == 0 and self.dfs(e[1], color)) return true;
        }
        color[u] = 2;
        return false;
    }

    // ---------------------------------------------------------------- assembly

    pub fn run(self: *Lower) Error![]const u8 {
        try self.collect();
        try self.belowPass();
        for (self.tables.items) |*t| {
            var ids: std.ArrayList(usize) = .empty;
            var first: ?usize = null;
            for (t.members, 0..) |m, i| {
                const fi = self.fn_index.get(m) orelse return self.failD(t.pos[i], "unknown function", m);
                const f = self.fns.items[fi];
                if (f.decl.sr) return self.failD(t.pos[i], "a function with the result SysResult can only be called:", m);
                if (f.params.len > 4) return self.failD(t.pos[i], "functions in a fntable take at most 4 parameters:", m);
                if (first) |fst| {
                    const g = self.fns.items[fst];
                    var same = g.params.len == f.params.len and g.ret == f.ret;
                    if (same) for (g.params, 0..) |pp, k| {
                        if (pp.ty != f.params[k].ty) same = false;
                    };
                    if (!same) try self.softD(t.pos[i], "a fntable needs functions with one signature:", m);
                } else first = fi;
                try ids.append(self.alloc, fi);
            }
            t.ids = ids.items;
            self.n_calltable += 1;
        }
        var has_entry = false;
        var entry_name: []const u8 = "";
        for (self.fns.items) |fi| {
            if (fi.decl.kind == .entry) {
                if (has_entry) return self.fail(fi.decl.pos, "more than one `entry fn`");
                has_entry = true;
                entry_name = fi.full;
                if (fi.params.len != 0) return self.fail(fi.decl.pos, "the `entry fn` takes no parameters");
            }
            if (fi.params.len > 4) try self.soft(fi.decl.name_pos, "a function takes at most 4 parameters");
        }
        try self.rpMarks();
        try self.recSetup();
        try self.coroSetup();
        try self.rpScanAll();
        try self.cancelSetup();
        for (self.chans.items) |_| _ = self.newProofLabel();
        for (self.regions.items) |r| {
            const lab = self.newProofLabel();
            const wit: []const u8 = switch (r.ty) {
                .u8 => "u8",
                .i64 => "i64",
                .f64 => "f64",
                .bool => "mask",
                else => r.ty.wire(),
            };
            const io: []const u8 = switch (r.io) {
                .plain => "plain",
                .input => "input",
                .output => "output",
            };
            try self.region_lines.append(self.alloc, try self.fmt("proof {d} rule=region_decl target={d} lo={s} hi={s} witness={s}:{s}", .{ lab, r.slot, r.lo_text, r.hi_text, wit, io }));
        }
        if (self.opts.check) try self.memCheck();
        for (self.file.items) |*it| {
            if (it.data == .data) {
                self.n_data += 1;
            }
        }
        const order = try self.orderFns();
        // the ids: a function with region parameters has one for each copy, at its place; one never called has none
        {
            var next: usize = 0;
            for (self.fns.items) |fi| if (fi.imported) {
                next += 1;
            };
            for (order) |i| {
                if (hasRp(self.fns.items[i].decl)) {
                    for (self.rp_copies.items) |*c| if (c.tmpl == i) {
                        c.id = next;
                        next += 1;
                    };
                } else {
                    self.fns.items[i].id = next;
                    next += 1;
                }
            }
        }
        for (order) |i| {
            const fi = &self.fns.items[i];
            if (hasRp(fi.decl)) {
                for (self.rp_copies.items) |*c| if (c.tmpl == i) {
                    var cf = fi.*;
                    cf.full = try self.copyName(c);
                    cf.id = c.id;
                    self.f_rp = c;
                    defer self.f_rp = null;
                    if (fi.decl.dead) try self.lowerDead(&cf) else try self.lowerFn(&cf);
                };
                continue;
            }
            if (fi.decl.dead) try self.lowerDead(fi) else try self.lowerFn(fi);
        }
        try self.gnValues();
        try self.gnBytes();
        for (self.chans.items) |c| if (c.recvd and !c.sent and !c.open) try self.softD(c.pos, "a receive needs a send, and the program has none for the channel:", c.name);
        if (self.mut_warn_n > 0) self.warn_line = try self.fmt("{s}:{d}:{d}: warning: `{s}` is written by the called function: write `mut {s}`; such places in the program: {d}", .{ self.mut_warn_file, self.mut_warn_pos.line, self.mut_warn_pos.col, self.mut_warn_name, self.mut_warn_name, self.mut_warn_n });
        if (!has_entry and !self.pipeline and self.fns.items.len > 0) {
            var any_export = false;
            for (self.fns.items) |fi| if (fi.decl.exported or fi.imported) {
                any_export = true;
            };
            if (!any_export) {
                self.f = null;
                try self.soft(self.file.first, "the program has no `entry fn`");
            }
        }
        if (self.hasCycle()) self.cap_need |= Cap.DIVERGE;
        for (self.cap_flex.items) |m| {
            if ((self.cap_need & m) == 0) self.cap_need |= m & (~m +% 1);
        }
        if (!self.cap_auto and self.have_cap and (self.cap_mask & ~(self.cap_need | self.cap_union)) != 0) self.warning = self.cap_pos;
        // header
        var out: Buf = .{ .alloc = self.alloc };
        if (self.cap_auto) {
            try out.print("cap 0x{x:0>8}\n", .{self.cap_need});
        } else {
            try out.print("cap {s}\n", .{if (self.have_cap) self.cap_text else "NONE"});
        }
        if (self.sized) try out.str("# sized integers: the program must be proved\n");
        for (self.used_builtins.items) |i| try out.print("const {s} = {d}\n", .{ builtins[i].name, builtins[i].val });
        for (self.const_lines.items) |l| try out.print("{s}\n", .{l});
        for (self.chans.items) |c| {
            if (c.region_ty) |t| {
                try out.print("chan {d} cap={s} kind=arena:{s} max={s}\n", .{ c.idx, c.cap, tyName(t), c.max });
            } else try out.print("chan {d} cap={s} kind=i64\n", .{ c.idx, c.cap });
        }
        for (self.regions.items) |r| {
            if (r.imported) try out.print("import arena {s} {d}\n", .{ r.name, r.slot });
            if (r.exported) try out.print("export arena {s} {d}\n", .{ r.name, r.slot });
        }
        for (self.region_lines.items) |l| try out.print("{s}\n", .{l});
        for (self.data_lines.items) |l| try out.print("{s}\n", .{l});
        for (self.arenas.items) |a| {
            try out.print("arena {d} len={s} lane=f64x8", .{ a.idx, a.len });
            if (a.align_.len > 0) try out.print(" align={s}", .{a.align_});
            if (a.mut) try out.str(" mut=true");
            if (a.ver_decl) try out.print(" ver={d}", .{a.ver});
            try out.str("\n");
        }
        for (self.tables.items) |t| {
            try out.print("call_table {d} funcs=", .{t.idx});
            for (t.ids, 0..) |id, i| {
                if (i > 0) try out.str(",");
                try out.print("{d}", .{self.fns.items[id].id});
            }
            try out.str("\n");
        }
        for (self.hdr_body.items) |l| try out.print("{s}\n", .{l});
        for (self.externs.items) |x| {
            var ps: std.ArrayList(u8) = .empty;
            for (x.params, 0..) |pk, i| {
                if (i > 0) try ps.append(self.alloc, ',');
                try ps.appendSlice(self.alloc, bufKind(pk) orelse pk);
            }
            const params: []const u8 = if (x.params.len == 0) "none" else ps.items;
            try out.print("ffi {d} lib=\"{s}\" sym=\"{s}\" params={s} ret={s}{s}\n", .{ x.idx, x.lib, x.name, params, tyName(x.ret), if (x.worker_safe) " worker_safe=true" else "" });
        }
        var cx: usize = 0;
        for (self.fns.items) |fi| {
            for (fi.decl.attrs) |at| {
                if (!std.mem.eql(u8, at.name, "c_export")) continue;
                if (at.args.len == 0) return self.fail(at.pos, "expected a string");
                const sym = std.mem.trim(u8, at.args[0], "\"");
                var ps: std.ArrayList(u8) = .empty;
                if (at.args.len > 1) {
                    try ps.appendSlice(self.alloc, std.mem.trim(u8, at.args[1], "\""));
                } else if (fi.params.len == 0) {
                    try ps.appendSlice(self.alloc, "void");
                } else for (fi.params, 0..) |p, i| {
                    if (i > 0) try ps.append(self.alloc, ',');
                    try ps.appendSlice(self.alloc, tyName(p.ty));
                }
                const ret = if (at.args.len > 2) std.mem.trim(u8, at.args[2], "\"") else if (fi.ret == .void) "void" else tyName(fi.ret);
                try out.print("c_export {d} func={d} sym=\"{s}\" params={s} ret={s}\n", .{ cx, fi.id, sym, ps.items, ret });
                cx += 1;
            }
        }
        try out.str(self.hdr_funcs.list.items);
        var hdr_list: std.ArrayList(struct { fi: FnInfo, copy: ?*const RpCopy }) = .empty;
        for (self.fns.items, 0..) |fi, i| {
            if (!hasRp(fi.decl)) {
                try hdr_list.append(self.alloc, .{ .fi = fi, .copy = null });
                continue;
            }
            for (self.rp_copies.items) |*c| if (c.tmpl == i) {
                var cf = fi;
                cf.full = try self.copyName(c);
                cf.id = c.id;
                try hdr_list.append(self.alloc, .{ .fi = cf, .copy = c });
            };
        }
        // the workers (not those that receive a coroutine handle) and the plain functions they reach
        const spawned = try self.alloc.alloc(bool, self.fns.items.len);
        @memset(spawned, false);
        for (self.fns.items, 0..) |fi, i| if (fi.decl.kind == .worker and std.mem.indexOfScalar(usize, self.hworkers.items, i) == null) {
            spawned[i] = true;
        };
        var more = true;
        while (more) {
            more = false;
            for (self.fns.items, 0..) |fi, i| if (spawned[i]) {
                var names: std.ArrayList([]const u8) = .empty;
                try callNamesIn(fi.decl.body, &names, self.alloc);
                for (names.items) |n| {
                    const c = self.fn_index.get(n) orelse continue;
                    const k = self.fns.items[c].decl.kind;
                    if (spawned[c] or (k != .plain and k != .entry)) continue;
                    spawned[c] = true;
                    more = true;
                }
            };
        }
        for (hdr_list.items) |hl| {
            const fi = hl.fi;
            if (self.pipeline) break;
            if (fi.decl.dead) continue;
            try out.print("{s} func {s} {d}\n", .{ if (fi.imported) "import" else "export", fi.full, fi.id });
            var ps: std.ArrayList(u8) = .empty;
            for (fi.params, 0..) |p, i| {
                if (i > 0) try ps.append(self.alloc, ',');
                try ps.appendSlice(self.alloc, if (p.ty == .bool) "mask" else tyName(p.ty));
            }
            const hi: []const u8 = if (fi.params.len == 0) "0" else ps.items;
            try out.print("proof auto rule=func_sig target={s} lo={d} hi={s} witness={s}\n", .{ fi.full, fi.params.len, hi, if (fi.ret == .void) "void" else if (fi.ret == .bool) "mask" else tyName(fi.ret) });
            for (fi.decl.attrs) |at| if (std.mem.eql(u8, at.name, "depth")) {
                try out.print("proof auto rule=depth_bound target={s} lo=0 hi={s} witness=0\n", .{ fi.full, at.args[0] });
            };
            if (fi.imported) {
                if (fi.decl.effects) |effs| for (effs) |ef| try out.print("func_region_effect func={s} {s}={s} pre={s} post={s}\n", .{ fi.full, ef.kw, ef.slots, ef.pre, ef.post });
                continue;
            }
            const d = fi.decl;
            if (hl.copy) |c| {
                if (c.mask == 0) {
                    try out.print("func_region_effect func={s} slot=none pre=owned post=owned\n", .{fi.full});
                } else {
                    var sl: std.ArrayList(u8) = .empty;
                    for (self.regions.items, 0..) |r, j| if (c.mask & (@as(u64, 1) << @intCast(j)) != 0) {
                        if (sl.items.len > 0) try sl.append(self.alloc, ',');
                        try sl.print(self.alloc, "{d}", .{r.slot});
                    };
                    try out.print("func_region_effect func={s} slots={s} pre=owned post=owned\n", .{ fi.full, sl.items });
                }
            } else if (d.effects_none) {
                try out.print("func_region_effect func={s} slot=none pre=owned post=owned\n", .{fi.full});
            } else if (d.effects) |effs| {
                for (effs) |ef| try out.print("func_region_effect func={s} {s}={s} pre={s} post={s}\n", .{ fi.full, ef.kw, ef.slots, ef.pre, ef.post });
            } else {
                var sl: std.ArrayList(u8) = .empty;
                var cnt: usize = 0;
                const hw = std.mem.indexOfScalar(usize, self.hworkers.items, fi.idx) != null;
                const sp = spawned[fi.idx];
                for (self.regions.items) |r| {
                    if (hw and !r.coro_gen) continue;
                    if (!hw and sp and !(r.io == .plain and std.mem.eql(u8, r.lo_text, "0"))) continue;
                    if (d.kind == .coro and !workerOk(r)) continue;
                    if (cnt > 0) try sl.append(self.alloc, ',');
                    try sl.print(self.alloc, "{d}", .{r.slot});
                    cnt += 1;
                }
                if (cnt == 0) {
                    try out.print("func_region_effect func={s} slot=none pre=owned post=owned\n", .{fi.full});
                } else {
                    try out.print("func_region_effect func={s} slots={s} pre=owned post=owned\n", .{ fi.full, sl.items });
                }
            }
        }
        try out.str(self.body.list.items);
        if (has_entry and !self.pipeline) try out.str("output $entry__\n");
        return out.list.items;
    }
};

pub fn lower(alloc: std.mem.Allocator, file: ast.File, name: []const u8, opts: Options, diag: *Diag, warn: *?Pos, warn_line: *?[]const u8) Error![]const u8 {
    var l = Lower.init(alloc, file, name, opts, diag);
    const out = try l.run();
    warn.* = l.warning;
    warn_line.* = l.warn_line;
    return out;
}
