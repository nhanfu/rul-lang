const std = @import("std");

pub const Pos = struct { line: u32, col: u32 };

// The scalar types of the language (doc/design/highlevel.md, "Types"). `usize` is read as `u64` and `isize` as `i64`.
// The sized integers i8 .. u64 are 64-bit values whose range is a proof obligation; f32 is an f64 rounded to single
// precision after every operation. io, future, cfuture and group are the handles of the Io model (rux-io.md).
pub const Ty = enum {
    i64,
    u8,
    f64,
    bool,
    void,
    i8,
    i16,
    i32,
    u16,
    u32,
    u64,
    f32,
    io,
    future,
    cfuture,
    group,
    /// a value of the type parameter of a generic function (carried as an i64 word)
    t,

    pub fn sizedInt(t: Ty) bool {
        return switch (t) {
            .i8, .i16, .i32, .u16, .u32, .u64 => true,
            else => false,
        };
    }
    pub fn ext(t: Ty) bool {
        return t.sizedInt() or t == .f32;
    }
    pub fn signed(t: Ty) bool {
        return switch (t) {
            .i64, .i8, .i16, .i32 => true,
            else => false,
        };
    }
    pub fn bits(t: Ty) u7 {
        return switch (t) {
            .u8, .i8 => 8,
            .i16, .u16 => 16,
            .i32, .u32 => 32,
            else => 64,
        };
    }
    /// the name of the type as the output and the AST dump write it: the sized integers and the handles of the Io
    /// model are i64 words, f32 is an f64
    pub fn wire(t: Ty) []const u8 {
        return switch (t) {
            .io, .future, .cfuture, .group, .i8, .i16, .i32, .u16, .u32, .u64, .t => "i64",
            .f32 => "f64",
            else => t.name(),
        };
    }
    pub fn name(t: Ty) []const u8 {
        return switch (t) {
            .i64 => "i64",
            .u8 => "u8",
            .f64 => "f64",
            .bool => "bool",
            .void => "void",
            .i8 => "i8",
            .i16 => "i16",
            .i32 => "i32",
            .u16 => "u16",
            .u32 => "u32",
            .u64 => "u64",
            .f32 => "f32",
            .io => "Io",
            .future => "Future",
            .cfuture => "ConcFuture",
            .group => "Group",
            .t => "T",
        };
    }
};

pub const Expr = struct {
    pos: Pos,
    data: Data,
    /// SysResult marks (error-handling.md): 1 the value of `SysResult.Ok(..)` and 2 of `SysResult.Err(..)` in a return,
    /// 3 a SysResult variable read by the test of a matched switch, 4 that test itself (the AST dump writes no operator)
    sr: u8 = 0,
    /// `mut NAME` (1) or `move NAME` (2) as an argument of a call; 3 once a check took the `mut`
    mark: u8 = 0,

    pub const Data = union(enum) {
        int: []const u8,
        float: []const u8,
        str: []const u8,
        name: []const u8,
        unary: struct { op: u8, a: *Expr },
        binary: struct { op: []const u8, a: *Expr, b: *Expr },
        call: struct { name: []const u8, args: []*Expr, name_pos: Pos, written: []const u8 = "" },
        index: struct { base: []const u8, idx: *Expr, bound: ?u64, base_pos: Pos, bound_pos: Pos, field: ?[]const u8 = null, field_pos: Pos = .{ .line = 0, .col = 0 }, elem: ?*Expr = null },
        call_table: struct { table: []const u8, idx: *Expr, args: []*Expr },
        value_if: struct { cond: *Expr, sig: []const u8, sig_pos: Pos, a: *Expr, b: *Expr, b_pos: Pos },
        /// `forall i in 0..N: body`, only in a contract
        forall: struct { var_: []const u8, hi: *Expr, body: *Expr },
        /// `NAME { field: value, .. }`: a struct value (a let, a return, a field of another literal)
        rec_lit: struct { name: []const u8, fields: []RecInit },
        /// `[e; N]` or `[a, b, ..]`: the value of an array field in a struct literal
        arr_lit: struct { elems: []*Expr, count: ?u64 },
    };
};

pub const RecInit = struct { name: []const u8, pos: Pos, value: *Expr };

pub const Param = struct {
    name: []const u8,
    ty: Ty,
    pos: Pos,
    rec: ?[]const u8 = null,
    rp: bool = false,
    /// `p: G<ARG>`: a region of a generic struct, passed as its first word (D-D27)
    gs: ?[]const u8 = null,
    gs_arg: []const u8 = "",
    gs_arg_pos: Pos = .{ .line = 0, .col = 0 },
    /// `own p: G<ARG>`: the function takes the holder away (D-A7)
    own: bool = false,
};

/// `moves T` of a function (D-A20)
pub const Moves = struct { name: []const u8, pos: Pos };

pub const Stmt = struct {
    pos: Pos,
    data: Data,

    pub const Arm = struct { pos: Pos, value: *Expr, body: []Stmt };

    pub const Data = union(enum) {
        let: struct { name: []const u8, init: *Expr, name_pos: Pos, ty: ?Ty = null, rec: ?[]const u8 = null, rec_pos: Pos = .{ .line = 0, .col = 0 } },
        var_: struct { name: []const u8, init: ?*Expr, name_pos: Pos, ty: ?Ty = null },
        assign: struct { op: []const u8, lhs: *Expr, rhs: *Expr, op_pos: Pos = .{ .line = 0, .col = 0 } },
        if_: struct { cond: *Expr, then: []Stmt, els: ?[]Stmt, sr_arm: ?Pos = null },
        while_: struct { cond: *Expr, bound: ?u64, bound_pos: Pos, label: ?[]const u8, body: []Stmt, inv: ?*Expr = null },
        loop: struct { bound: ?u64, bound_pos: Pos, label: ?[]const u8, body: []Stmt, inv: ?*Expr = null },
        break_: struct { label: ?[]const u8, label_pos: Pos, cond: ?*Expr },
        continue_: struct { label: ?[]const u8, label_pos: Pos, cond: ?*Expr },
        ret: ?*Expr,
        expr: *Expr,
        switch_: struct { value: *Expr, arms: []Arm, els: ?[]Stmt },
        lease: struct { name: []const u8, name_pos: Pos, body: []Stmt },
    };
};

pub const StructField = struct { name: []const u8, pos: Pos, ty: []const u8, ty_pos: Pos, arr: ?u64 = null, arr_pos: Pos = .{ .line = 0, .col = 0 } };

pub const Effect = struct { kw: []const u8, slots: []const u8, pre: []const u8, post: []const u8 };

pub const FnKind = enum { plain, entry, worker, kernel, pipeline, coro };

pub const Attr = struct { name: []const u8, args: []const []const u8, pos: Pos };

pub const Fn = struct {
    pos: Pos,
    name: []const u8,
    name_pos: Pos,
    kind: FnKind,
    exported: bool,
    imported: bool,
    params: []Param,
    ret: Ty,
    effects: ?[]Effect,
    effects_none: bool,
    attrs: []Attr,
    body: []Stmt,
    end_pos: Pos,
    /// the contract (D-M16): checked on entry, before each return; a pure fn may be called from a contract
    requires: []*Expr = &.{},
    ensures: []*Expr = &.{},
    pure: bool = false,
    /// `private fn`: a function that only its own module names
    private: bool = false,
    /// the result is a SysResult (an i64 whose sign tells Ok from Err)
    sr: bool = false,
    /// `-> noreturn`: the function never returns (its calls end the paths that reach them)
    nr: bool = false,
    /// the file of the function, as the `# FILE:LINE` comments name it (empty: the program)
    file: []const u8 = "",
    /// the unit of the function: 0 the program, else a module (its functions are lowered only when they are called)
    unit: usize = 0,
    /// a function of a module that the program never reaches: checked, not written out
    /// the names of the module functions that this body spells as local names (they count as reached, as in rux)
    spelled: []const []const u8 = &.{},
    /// `moves T` clauses (D-A20)
    moves: []const Moves = &.{},
    dead: bool = false,
    /// the struct that the function returns (its IR result is void: the value is in a region)
    ret_rec: ?[]const u8 = null,
    /// `fn NAME<T>` or `fn NAME<T: TRAIT>`: the type parameter and its bound (D-D19, D-D25)
    tparam: ?[]const u8 = null,
    tparam_pos: Pos = .{ .line = 0, .col = 0 },
    tbound: ?[]const u8 = null,
    /// an operation of a trait (a declaration with no body)
    op_of: ?[]const u8 = null,
};

pub const ImplPair = struct { op: []const u8, op_pos: Pos, func: []const u8, func_pos: Pos };

pub const DataEntry = struct { name: []const u8, text: []const u8, hex: bool };


pub const RegionIo = enum { plain, input, output };

pub const Item = struct {
    pos: Pos,
    data: Data,

    pub const Data = union(enum) {
        module: []const u8,
        /// `mem N`: the budget of the regions, in bytes
        mem: *Expr,
        cap: struct { text: []const u8, names: []const []const u8 },
        default: []Attr,
        const_: struct { name: []const u8, value: *Expr },
        record: struct { name: []const u8, fields: []Param },
        enum_: struct { name: []const u8, members: []const []const u8, arity: []const u8 = &.{}, is_union: bool = false },
        data: struct { name: []const u8, entries: []DataEntry, raw: []const u8 },
        region: struct { name: []const u8, name_pos: Pos = .{ .line = 0, .col = 0 }, ty: Ty, struct_ty: ?[]const u8 = null, slot: ?*Expr, lo: *Expr, hi: *Expr, io: RegionIo, exported: bool, imported: bool, gs: ?[]const u8 = null, gs_arg: []const u8 = "", gs_arg_pos: Pos = .{ .line = 0, .col = 0 }, fixed: bool = false, slot_pos: Pos = .{ .line = 0, .col = 0 } },
        arena: struct { name: []const u8, len: *Expr, mut: bool, align_: ?*Expr, ver: ?*Expr },
        chan: struct { name: []const u8, slot: ?*Expr, cap: *Expr, region_ty: ?Ty, region_max: ?*Expr, exported: bool, imported: bool, name_pos: Pos = .{ .line = 0, .col = 0 } },
        extern_: struct { name_pos: Pos, lib: []const u8, name: []const u8, params: []const []const u8, ret: Ty, worker_safe: bool },
        fntable: struct { name: []const u8, members: []const []const u8, member_pos: []Pos },
        fn_: Fn,
        /// `struct NAME { field: TYPE, .. }`: a TYPE is i64, u8, bool, f64, `[ELEM; N]` or a struct
        struct_: struct { name: []const u8, name_pos: Pos, fields: []StructField, tparam: ?[]const u8 = null, tparam_pos: Pos = .{ .line = 0, .col = 0 }, own: u8 = 0, rec_name: []const u8 = "", unit: usize = 0 },
        /// `use DIR.FILE [as NAME] [{ A, B }]`: a module (doc/design/module-state.md)
        use_: struct { path: []const u8, path_pos: Pos, alias: ?[]const u8, names: []const []const u8, name_pos: []const Pos },
        /// `part DIR.FILE`: more text of the module, in another file (D-N42)
        part_: struct { path: []const u8, path_pos: Pos },
        /// `type NAME = T where E`: a refined type, rewritten by the parser into contracts (learn-from-blood.md, A)
        type_: []const u8,
        /// `trait NAME { fn OP(a: Self, ..) -> i64 [requires ..] [ensures ..] .. }`
        trait_: struct { name: []const u8, name_pos: Pos, ops: []Fn },
        /// `impl TRAIT for TYPE { OP = FN, .. }`
        impl_: struct { trait: []const u8, trait_pos: Pos, ty: []const u8, ty_pos: Pos, pairs: []ImplPair, end_pos: Pos },
    };
};

pub const File = struct { items: []Item, first_name: []const u8, sized: bool = false, first: Pos = .{ .line = 1, .col = 1 } };
