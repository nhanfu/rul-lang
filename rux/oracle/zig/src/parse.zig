const std = @import("std");
const lex = @import("lex.zig");
const ast = @import("ast.zig");
const Kind = lex.Kind;
const Token = lex.Token;
const Diag = lex.Diag;
const Pos = ast.Pos;

pub const Error = error{ Syntax, OutOfMemory };

fn isLabel(src: []const u8, t: Token) bool {
    return t.kind == .ident and src[t.start] == '\'';
}

/// the calls `sys_X` that also have a form `res_X`, which gives a SysResult (error-handling.md section 3.2)
const res_calls = [_][]const u8{ "sys_argv", "sys_open_at", "sys_read", "sys_write", "sys_close", "sys_stat", "sys_fstat", "sys_socket", "sys_setsockopt", "sys_bind", "sys_listen", "sys_accept", "sys_getsockname", "sys_connect", "sys_sendto", "sys_recvfrom", "sys_epoll_create", "sys_epoll_ctl", "sys_epoll_wait", "sys_eventfd" };

/// the channel and task calls `X` that also have a form `res_X` (error-handling.md, phase Q5)
const res_chan = [_][]const u8{ "send", "try_send", "recv", "try_recv", "spawn" };

/// `sys_X` (or the call `X`) for the name `res_X` of the language, else null
pub fn resSys(name: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, name, "res_")) return null;
    for (res_chan) |c| if (std.mem.eql(u8, c, name[4..])) return c;
    for (res_calls) |c| if (std.mem.eql(u8, c[4..], name[4..])) return c;
    return null;
}

pub const Parser = struct {
    alloc: std.mem.Allocator,
    src: []const u8,
    toks: []const Token,
    p: usize = 0,
    diag: *Diag,
    no_idx_bound: bool = false,
    /// the file is a module: a region has no `slot` (the compiler gives it one)
    in_module: bool = false,
    /// the function being parsed is noreturn
    cur_nr: bool = false,
    cur_pure: bool = false,
    /// the type parameter of the function being parsed, and `Self` in the operations of a trait
    cur_tparam: ?[]const u8 = null,
    cur_self: bool = false,
    /// an operation of a trait: a declaration with no body
    cur_op: bool = false,
    /// a sized integer type was named somewhere (the output then says that the program must be proved)
    sized: bool = false,
    enums: std.StringHashMapUnmanaged(void) = .empty,
    /// the enums with payloads (tagged unions): a region can hold them
    unions: std.StringHashMapUnmanaged(void) = .empty,
    /// the refined types declared above: base type and condition (`self` the value)
    refined: std.StringHashMapUnmanaged(Refined) = .empty,
    has_mem: bool = false,
    /// the check that follows `let x: NAME = e` (td_let)
    td_pending: ?ast.Stmt = null,
    /// the refined types declared in this file (`refined` also holds those of the modules it uses)
    own_refined: std.ArrayList(Named) = .empty,
    /// the variables of the function being parsed that have a refined type or hide one, innermost last
    td_vars: std.ArrayList(TdVar) = .empty,
    /// the refined type of the `let` or `var` parsed last
    decl_td: ?Refined = null,

    fn cur(self: *Parser) Token {
        return self.toks[self.p];
    }

    fn peekKind(self: *Parser, n: usize) Kind {
        const i = @min(self.p + n, self.toks.len - 1);
        return self.toks[i].kind;
    }

    fn text(self: *Parser, t: Token) []const u8 {
        return self.src[t.start..t.end];
    }

    fn curText(self: *Parser) []const u8 {
        return self.text(self.cur());
    }

    fn pos(self: *Parser) Pos {
        const t = self.cur();
        return .{ .line = t.line, .col = t.col };
    }

    fn fail(self: *Parser, t: Token, msg: []const u8) Error {
        self.diag.* = .{ .line = t.line, .col = t.col, .msg = msg };
        return error.Syntax;
    }

    fn failTok(self: *Parser, t: Token, msg: []const u8) Error {
        self.diag.* = .{ .line = t.line, .col = t.col, .msg = msg, .detail = self.text(t) };
        return error.Syntax;
    }

    fn failD(self: *Parser, p: Pos, msg: []const u8, d: []const u8) Error {
        self.diag.* = .{ .line = p.line, .col = p.col, .msg = msg, .detail = d };
        return error.Syntax;
    }

    fn failHere(self: *Parser, msg: []const u8) Error {
        return self.fail(self.cur(), msg);
    }

    /// a top-level declaration was expected here: `region` is no longer a keyword, so it gets a hint (N7 R5)
    fn failDecl(self: *Parser) Error {
        if (self.isKw("region")) return self.failFound("`region` is no longer a keyword: a region is declared with `arena` (`arena NAME: T slot S len N`), not");
        return self.failFound("expected a declaration: module, cap, const, arena or fn; found");
    }

    fn failFound(self: *Parser, msg: []const u8) Error {
        const t = self.cur();
        self.diag.* = .{ .line = t.line, .col = t.col, .msg = msg, .detail = self.text(t) };
        return error.Syntax;
    }

    fn isKw(self: *Parser, kw: []const u8) bool {
        const t = self.cur();
        return t.kind == .ident and std.mem.eql(u8, self.text(t), kw);
    }

    fn isKwAt(self: *Parser, n: usize, kw: []const u8) bool {
        const i = @min(self.p + n, self.toks.len - 1);
        const t = self.toks[i];
        return t.kind == .ident and std.mem.eql(u8, self.text(t), kw);
    }

    fn eatKw(self: *Parser, kw: []const u8) bool {
        if (self.isKw(kw)) {
            self.p += 1;
            return true;
        }
        return false;
    }

    /// `arena` starts a region (`arena NAME: T ...`) unless it is the columnar declaration `arena NAME: len N`
    fn arenaIsRegion(self: *Parser) bool {
        return self.isKw("arena") and !self.isKwAt(3, "len");
    }

    fn eat(self: *Parser, k: Kind) bool {
        if (self.cur().kind == k) {
            self.p += 1;
            return true;
        }
        return false;
    }

    fn expect(self: *Parser, k: Kind, msg: []const u8) Error!Token {
        const t = self.cur();
        if (t.kind != k) return self.fail(t, msg);
        self.p += 1;
        return t;
    }

    fn expectName(self: *Parser) Error![]const u8 {
        const t = try self.expect(.ident, "expected a name");
        return self.text(t);
    }

    fn parseInt(self: *Parser, t: Token) Error!u64 {
        const s = self.text(t);
        if (s.len > 2 and (s[1] == 'x' or s[1] == 'X')) return std.fmt.parseInt(u64, s[2..], 16) catch self.fail(t, "expected a number");
        return std.fmt.parseInt(u64, s, 10) catch self.fail(t, "expected a number");
    }

    pub fn parseFile(self: *Parser) Error!ast.File {
        var items: std.ArrayList(ast.Item) = .empty;
        var first: []const u8 = "";
        for (self.toks) |t| {
            if (t.kind == .ident) {
                first = self.text(t);
                break;
            }
        }
        while (self.cur().kind != .eof) {
            // A top-level `test "NAME" @attr .. { BODY }` is dropped in a normal build (doc/design/rux-test.md
            // section 3.3): the build gives the same bytes as the file without it.
            if (self.isKw("test") and self.peekKind(1) == .string) {
                while (self.cur().kind != .lbrace and self.cur().kind != .eof) self.p += 1;
                var depth: usize = 0;
                while (self.cur().kind != .eof) {
                    const k = self.cur().kind;
                    self.p += 1;
                    if (k == .lbrace) depth += 1;
                    if (k == .rbrace) {
                        depth -= 1;
                        if (depth == 0) break;
                    }
                }
                continue;
            }
            try items.append(self.alloc, try self.parseItem());
        }
        return .{ .items = items.items, .first_name = first, .sized = self.sized, .first = if (items.items.len > 0) items.items[0].pos else .{ .line = 1, .col = 1 } };
    }

    fn parseTy(self: *Parser) Error!ast.Ty {
        const t = try self.expect(.ident, "expected a type");
        const s = self.text(t);
        if (std.mem.eql(u8, s, "i64")) return .i64;
        if (std.mem.eql(u8, s, "u8")) return .u8;
        if (std.mem.eql(u8, s, "f64")) return .f64;
        if (std.mem.eql(u8, s, "bool")) return .bool;
        const named = [_]struct { n: []const u8, t: ast.Ty }{
            .{ .n = "f32", .t = .f32 },     .{ .n = "i8", .t = .i8 },         .{ .n = "i16", .t = .i16 },
            .{ .n = "u16", .t = .u16 },     .{ .n = "u64", .t = .u64 },       .{ .n = "i32", .t = .i32 },
            .{ .n = "u32", .t = .u32 },     .{ .n = "usize", .t = .u64 },     .{ .n = "isize", .t = .i64 },
            .{ .n = "Io", .t = .io },       .{ .n = "Future", .t = .future }, .{ .n = "ConcFuture", .t = .cfuture },
            .{ .n = "Group", .t = .group },
        };
        for (named) |e| if (std.mem.eql(u8, s, e.n)) {
            if (e.t.sizedInt()) self.sized = true;
            return e.t;
        };
        if (std.mem.eql(u8, s, "SysResult")) return self.failTok(t, "SysResult is only the result type of a function:");
        if (self.cur_tparam) |tp| if (std.mem.eql(u8, s, tp)) return .t;
        if (self.cur_self and std.mem.eql(u8, s, "Self")) return .t;
        return self.failTok(t, "unknown type");
    }

    fn numOrConst(self: *Parser) Error!*ast.Expr {
        const t = self.cur();
        if (t.kind == .int or t.kind == .ident) {
            self.p += 1;
            return self.mk(.{ .line = t.line, .col = t.col }, if (t.kind == .int) .{ .int = self.text(t) } else .{ .name = self.text(t) });
        }
        return self.fail(t, "expected a number or a constant name");
    }

    fn mk(self: *Parser, p: Pos, d: ast.Expr.Data) Error!*ast.Expr {
        const e = try self.alloc.create(ast.Expr);
        e.* = .{ .pos = p, .data = d };
        return e;
    }

    fn parseAttrs(self: *Parser) Error![]ast.Attr {
        var list: std.ArrayList(ast.Attr) = .empty;
        while (self.cur().kind == .at) {
            const at = self.cur();
            self.p += 1;
            const nm = try self.expect(.ident, "expected a name");
            const name = self.text(nm);
            try self.leakAttr(name, nm);
            var args: std.ArrayList([]const u8) = .empty;
            if (std.mem.eql(u8, name, "depth")) {
                // @depth(N): the bound on the chain of calls from this function (1 to 4096)
                _ = try self.expect(.lparen, "expected `(`");
                const nt = self.cur();
                const v = if (nt.kind == .int) parseIntLit(self.text(nt)) orelse 0 else 0;
                if (v < 1 or v > 4096) return self.fail(nt, "@depth(N) needs a whole number N from 1 to 4096");
                self.p += 1;
                _ = try self.expect(.rparen, "expected `)`");
                try args.append(self.alloc, self.text(nt));
                try list.append(self.alloc, .{ .name = name, .args = args.items, .pos = .{ .line = at.line, .col = at.col } });
                continue;
            }
            if (self.eat(.lparen)) {
                while (self.cur().kind != .rparen) {
                    const t = self.cur();
                    if (t.kind == .eof) return self.fail(t, "unterminated attribute");
                    if (t.kind != .comma) try args.append(self.alloc, self.text(t));
                    self.p += 1;
                }
                self.p += 1;
            }
            try list.append(self.alloc, .{ .name = name, .args = args.items, .pos = .{ .line = at.line, .col = at.col } });
        }
        return list.items;
    }

    fn leakAttr(self: *Parser, name: []const u8, at: Token) Error!void {
        if (std.mem.eql(u8, name, "hdr") or std.mem.eql(u8, name, "label") or std.mem.eql(u8, name, "raw"))
            return self.fail(at, "the `@hdr`, `@label` and `@raw` function headers are not Rux");
        if (std.mem.eql(u8, name, "id")) return self.fail(at, "`@id(N)` is not Rux: functions are numbered in order");
        if (std.mem.eql(u8, name, "slot")) return self.fail(at, "`@slot(N)` is not Rux: locals get their slots in order");
    }

    pub const Refined = struct { ty: ast.Ty, cond: *ast.Expr };
    const TdVar = struct { name: []const u8, r: ?Refined };

    fn tdVarFind(self: *Parser, name: []const u8) ?Refined {
        var i = self.td_vars.items.len;
        while (i > 0) {
            i -= 1;
            if (std.mem.eql(u8, self.td_vars.items[i].name, name)) return self.td_vars.items[i].r;
        }
        return null;
    }

    /// the check of a variable of a refined type: `while 1 == 0 @bound(1) invariant E[x] {}` (td_let)
    fn tdCheck(self: *Parser, r: Refined, name: []const u8, at: Pos) Error!ast.Stmt {
        const one = try self.alloc.create(ast.Expr);
        one.* = .{ .pos = at, .data = .{ .int = "1" } };
        const zero = try self.alloc.create(ast.Expr);
        zero.* = .{ .pos = at, .data = .{ .int = "0" } };
        const c = try self.alloc.create(ast.Expr);
        c.* = .{ .pos = at, .data = .{ .binary = .{ .op = "==", .a = one, .b = zero } } };
        return .{ .pos = at, .data = .{ .while_ = .{ .cond = c, .bound = 1, .bound_pos = at, .label = null, .body = &.{}, .inv = try self.tdCopy(r.cond, name) } } };
    }

    /// a copy of the condition e of a refined type with `self` replaced by the name to (td_copy)
    fn tdCopy(self: *Parser, e: *const ast.Expr, to: []const u8) Error!*ast.Expr {
        const n = try self.alloc.create(ast.Expr);
        n.* = e.*;
        switch (e.data) {
            .name => |s| if (std.mem.eql(u8, s, "self")) {
                n.data = .{ .name = to };
            },
            .unary => |u| n.data = .{ .unary = .{ .op = u.op, .a = try self.tdCopy(u.a, to) } },
            .binary => |b| n.data = .{ .binary = .{ .op = b.op, .a = try self.tdCopy(b.a, to), .b = try self.tdCopy(b.b, to) } },
            else => {},
        }
        return n;
    }

    fn tdFind(self: *Parser) ?Refined {
        if (self.cur().kind != .ident) return null;
        const r = self.refined.get(self.curText()) orelse return null;
        self.p += 1;
        return r;
    }

    fn parseItem(self: *Parser) Error!ast.Item {
        {
            const kw0 = self.curText();
            const items = [_][]const u8{ "const", "arena", "enum", "struct", "record", "chan", "arena", "data", "fntable", "trait", "linear", "type" };
            for (items) |w| if (std.mem.eql(u8, kw0, w) and self.peekKind(1) == .ident) try self.langName(self.toks[self.p + 1]);
        }
        const t = self.cur();
        const p: Pos = .{ .line = t.line, .col = t.col };
        if (t.kind != .ident) return self.fail(t, "expected a declaration: module, cap, const, arena or fn");
        const kw = self.text(t);
        // `private fn` (chore plan M4): in a program the word has no effect
        if (std.mem.eql(u8, kw, "private") and self.peekKind(1) == .ident) {
            self.p += 1;
            const task: usize = if (self.isKw("worker") or self.isKw("coro") or self.isKw("pure") or self.isKw("spec")) 1 else 0;
            if (self.peekKind(task) != .ident or !std.mem.eql(u8, self.text(self.toks[self.p + task]), "fn"))
                return self.fail(self.cur(), "expected fn, pure fn, spec fn, worker fn or coro fn after private");
            var it = try self.parseItem();
            if (it.data == .fn_) it.data.fn_.private = true;
            return it;
        }
        if (std.mem.eql(u8, kw, "declare")) return self.fail(t, "`declare` is not Rux: a function is declared by its definition");
        if (std.mem.eql(u8, kw, "asm")) return self.fail(t, "`asm { }` blocks are not Rux: write the function in Rux");
        if (std.mem.eql(u8, kw, "module")) {
            self.p += 1;
            return .{ .pos = p, .data = .{ .module = try self.expectName() } };
        }
        if (std.mem.eql(u8, kw, "cap")) {
            self.p += 1;
            var names: std.ArrayList([]const u8) = .empty;
            const c = self.cur();
            if (c.kind == .int) {
                self.p += 1;
                try names.append(self.alloc, self.text(c));
            } else {
                try names.append(self.alloc, try self.expectNameFor("expected a capability name"));
                while (self.eat(.pipe)) try names.append(self.alloc, try self.expectNameFor("expected a capability name"));
            }
            return .{ .pos = p, .data = .{ .cap = .{ .text = self.src[c.start..self.toks[self.p - 1].end], .names = names.items } } };
        }
        if (std.mem.eql(u8, kw, "mem") and (self.peekKind(1) == .int or self.peekKind(1) == .ident)) {
            if (self.has_mem) return self.fail(t, "the program has two budgets `mem`");
            self.has_mem = true;
            self.p += 1;
            return .{ .pos = p, .data = .{ .mem = try self.numOrConst() } };
        }
        if (std.mem.eql(u8, kw, "default")) {
            self.p += 1;
            return .{ .pos = p, .data = .{ .default = try self.parseAttrs() } };
        }
        if (std.mem.eql(u8, kw, "const")) {
            self.p += 1;
            const name = try self.expectName();
            _ = try self.expect(.assign, "expected `=`");
            return .{ .pos = p, .data = .{ .const_ = .{ .name = name, .value = try self.parseExpr() } } };
        }
        if (std.mem.eql(u8, kw, "type") and self.peekKind(1) == .ident) {
            self.p += 1;
            const nt = self.cur();
            const name = try self.expectName();
            if (self.refined.contains(name)) return self.fail(nt, "this refined type is declared twice");
            _ = try self.expect(.assign, "a refined type is written `type NAME = T where E`");
            const ty = try self.parseTy();
            if (!self.eatKw("where")) return self.failHere("expected `where` and the condition of the refined type");
            const c = try self.parseContract();
            try self.refined.put(self.alloc, name, .{ .ty = ty, .cond = c });
            try self.own_refined.append(self.alloc, .{ .name = name, .r = .{ .ty = ty, .cond = c } });
            return .{ .pos = p, .data = .{ .type_ = name } };
        }
        if (std.mem.eql(u8, kw, "record") and self.peekKind(1) == .ident) return self.failTok(t, "`record` is not a word of Rux any more, write `struct NAME { .. }`:");
        if (std.mem.eql(u8, kw, "struct") and self.peekKind(1) == .ident and (self.peekKind(2) == .lbrace or self.peekKind(2) == .lt)) return self.parseStruct(p, 0);
        if ((std.mem.eql(u8, kw, "opaque") or std.mem.eql(u8, kw, "unique") or std.mem.eql(u8, kw, "linear")) and self.peekKind(1) == .ident) {
            var own: u8 = 0;
            while (self.isKw("opaque") or self.isKw("unique") or self.isKw("linear")) {
                own |= if (self.isKw("opaque")) @as(u8, 1) else if (self.isKw("unique")) @as(u8, 2) else 4;
                self.p += 1;
            }
            if (self.isKw("struct") and self.peekKind(1) == .ident) return self.parseStruct(p, own);
            return self.failDecl();
        }
        if (std.mem.eql(u8, kw, "record")) {
            self.p += 1;
            const name = try self.expectName();
            _ = try self.expect(.lbrace, "expected `{`");
            var fields: std.ArrayList(ast.Param) = .empty;
            while (self.cur().kind != .rbrace) {
                const fp = self.pos();
                const fname = try self.expectName();
                _ = try self.expect(.colon, "expected `:`");
                const ty = try self.parseTy();
                try fields.append(self.alloc, .{ .name = fname, .ty = ty, .pos = fp });
                _ = self.eat(.comma);
            }
            self.p += 1;
            return .{ .pos = p, .data = .{ .record = .{ .name = name, .fields = fields.items } } };
        }
        if (std.mem.eql(u8, kw, "enum")) {
            self.p += 1;
            const name = try self.expectName();
            try self.enums.put(self.alloc, name, {});
            _ = try self.expect(.lbrace, "expected `{`");
            var members: std.ArrayList([]const u8) = .empty;
            var arity: std.ArrayList(u8) = .empty;
            var is_union = false;
            while (self.cur().kind != .rbrace) {
                try members.append(self.alloc, try self.expectName());
                var n: u8 = 0;
                // `M(i64, ..)`: a member with a payload makes the enum a tagged union
                if (self.eat(.lparen)) {
                    is_union = true;
                    while (self.cur().kind != .rparen) {
                        const tt = self.cur();
                        const ty = try self.parseTy();
                        if (ty != .i64) return self.fail(tt, "a union payload must be i64");
                        n += 1;
                        if (!self.eat(.comma)) break;
                    }
                    _ = try self.expect(.rparen, "expected `)`");
                }
                try arity.append(self.alloc, n);
                _ = self.eat(.comma);
            }
            self.p += 1;
            if (is_union) try self.unions.put(self.alloc, name, {});
            return .{ .pos = p, .data = .{ .enum_ = .{ .name = name, .members = members.items, .arity = arity.items, .is_union = is_union } } };
        }
        if (std.mem.eql(u8, kw, "data")) {
            self.p += 1;
            const name = try self.expectName();
            const open_tok = try self.expect(.lbrace, "expected `{`");
            var entries: std.ArrayList(ast.DataEntry) = .empty;
            while (self.cur().kind != .rbrace) {
                const en = try self.expectName();
                _ = try self.expect(.assign, "expected `=`");
                var hex = false;
                if (self.eatKw("hex")) hex = true;
                const s = try self.expect(.string, "expected a string");
                try entries.append(self.alloc, .{ .name = en, .text = self.text(s), .hex = hex });
                _ = self.eat(.comma);
            }
            const close_tok = self.cur();
            self.p += 1;
            return .{ .pos = p, .data = .{ .data = .{ .name = name, .entries = entries.items, .raw = self.src[open_tok.start..close_tok.end] } } };
        }
        var exported = false;
        var imported = false;
        if (std.mem.eql(u8, kw, "export") or std.mem.eql(u8, kw, "import")) {
            exported = std.mem.eql(u8, kw, "export");
            imported = !exported;
            self.p += 1;
            if (!(self.isKw("fn") or self.arenaIsRegion() or self.isKw("chan"))) {
                if (imported) return self.fail(self.cur(), "expected `fn` after `import`");
                self.p -= 1;
                return self.failDecl();
            }
        }
        if (self.isKw("part") and self.peekKind(1) == .ident and std.mem.indexOfScalar(u8, self.text(self.toks[self.p + 1]), '.') != null) {
            self.p += 1;
            const pp = self.pos();
            const path = self.curText();
            self.p += 1;
            return .{ .pos = p, .data = .{ .part_ = .{ .path = path, .path_pos = pp } } };
        }
        if (self.isKw("use") and self.peekKind(1) == .ident and std.mem.indexOfScalar(u8, self.text(self.toks[self.p + 1]), '.') != null) {
            self.p += 1;
            const pp = self.pos();
            const path = self.curText();
            self.p += 1;
            var alias: ?[]const u8 = null;
            if (self.isKw("as") and self.peekKind(1) == .ident) {
                self.p += 1;
                const at = self.cur();
                const a = self.text(at);
                if (std.mem.indexOfScalar(u8, a, '.') != null or std.mem.indexOf(u8, a, "::") != null) return self.failTok(at, "the name after `as` is one word without `.` and `::`:");
                alias = a;
                self.p += 1;
            }
            var names: std.ArrayList([]const u8) = .empty;
            var name_pos: std.ArrayList(Pos) = .empty;
            if (self.eat(.lbrace)) {
                while (self.cur().kind != .rbrace) {
                    if (self.cur().kind != .ident) return self.failHere("expected a name");
                    try name_pos.append(self.alloc, self.pos());
                    try names.append(self.alloc, self.curText());
                    self.p += 1;
                    if (self.eat(.comma)) continue;
                    if (self.cur().kind != .rbrace) return self.failHere("expected `}`");
                }
                self.p += 1;
            }
            return .{ .pos = p, .data = .{ .use_ = .{ .path = path, .path_pos = pp, .alias = alias, .names = names.items, .name_pos = name_pos.items } } };
        }
        if (self.arenaIsRegion()) {
            self.p += 1;
            const rnp = self.pos();
            const name = try self.expectName();
            _ = try self.expect(.colon, "expected `:`");
            if (self.cur().kind == .lbracket) {
                // `[T; N]`: a fixed array of N elements
                self.p += 1;
                const ty = try self.parseTy();
                _ = try self.expect(.semi, "expected `;`");
                const nt = self.cur();
                if (nt.kind != .int) return self.fail(nt, "expected the length of the array");
                const n = try self.numOrConst();
                _ = try self.expect(.rbracket, "expected `]`");
                const slot = try self.regionSlot();
                return .{ .pos = p, .data = .{ .region = .{ .name = name, .name_pos = rnp, .ty = ty, .slot = slot, .lo = n, .hi = n, .io = .plain, .exported = exported, .imported = imported, .fixed = true } } };
            }
            if (self.cur().kind == .ident and self.peekKind(1) == .lt) {
                if (try self.tryGen()) |g| {
                    if (self.isKw("slot") or self.isKw("len") or self.isKw("min")) return self.failHere("an arena of a generic struct takes no `slot` and no length: the compiler places it");
                    const z = try self.mk(rnp, .{ .int = "0" });
                    return .{ .pos = p, .data = .{ .region = .{ .name = name, .name_pos = rnp, .ty = .i64, .slot = null, .lo = z, .hi = z, .io = .plain, .exported = exported, .imported = imported, .gs = g.name, .gs_arg = g.arg, .gs_arg_pos = g.arg_pos } } };
                }
            }
            var sty: ?[]const u8 = null;
            var ty: ast.Ty = .i64;
            if (self.cur().kind == .ident and (self.isStructName(self.curText()) or self.unions.contains(self.curText()))) {
                sty = self.curText();
                self.p += 1;
            } else ty = try self.parseTy();
            // a region of structs may leave out `slot`: the compiler places a region of bound structs (D-D66)
            const spos = self.pos();
            const slot = if (sty != null and !self.in_module and !self.isKw("slot")) null else try self.regionSlot();
            var lo: *ast.Expr = undefined;
            var hi: *ast.Expr = undefined;
            if (self.eatKw("len")) {
                lo = try self.numOrConst();
                hi = lo;
            } else if (self.eatKw("min")) {
                lo = try self.numOrConst();
                if (!self.eatKw("max")) return self.failHere("expected `max`");
                hi = try self.numOrConst();
            } else return self.failHere("expected `len` or `min`");
            var io: ast.RegionIo = .plain;
            if (self.eatKw("input")) io = .input else if (self.eatKw("output")) io = .output;
            return .{ .pos = p, .data = .{ .region = .{ .name = name, .name_pos = rnp, .ty = ty, .struct_ty = sty, .slot = slot, .lo = lo, .hi = hi, .io = io, .exported = exported, .imported = imported, .slot_pos = spos } } };
        }
        if (self.isKw("chan")) {
            self.p += 1;
            const cnp = self.pos();
            const name = try self.expectName();
            _ = try self.expect(.colon, "expected `:`");
            var slot: ?*ast.Expr = null;
            if (self.eatKw("slot")) slot = try self.numOrConst();
            if (!self.eatKw("cap")) return self.failHere("expected `cap`");
            const capt = self.cur();
            const cap = try self.numOrConst();
            if (cap.data == .int) {
                const cv = std.fmt.parseInt(i64, cap.data.int, 0) catch 0;
                if (cv < 1 or cv > 65536) return self.failTok(capt, "a channel capacity is 1 to 65536:");
            }
            if (!self.eatKw("kind")) return self.failHere("expected `kind`");
            var rty: ?ast.Ty = null;
            var rmax: ?*ast.Expr = null;
            if (self.eatKw("arena")) {
                rty = try self.parseTy();
                if (!self.eatKw("max")) return self.failHere("expected `max`");
                rmax = try self.numOrConst();
            } else if (!self.eatKw("i64")) return self.failHere("a channel carries i64 or `arena T max N`");
            return .{ .pos = p, .data = .{ .chan = .{ .name = name, .slot = slot, .cap = cap, .region_ty = rty, .region_max = rmax, .exported = exported, .imported = imported, .name_pos = cnp } } };
        }
        if (std.mem.eql(u8, kw, "arena")) {
            self.p += 1;
            const name = try self.expectName();
            _ = try self.expect(.colon, "expected `:`");
            if (!self.eatKw("len")) return self.failHere("expected `len`");
            const len = try self.numOrConst();
            var mut = false;
            var al: ?*ast.Expr = null;
            var ver: ?*ast.Expr = null;
            while (true) {
                if (self.eatKw("mut")) mut = true else if (self.eatKw("align")) al = try self.numOrConst() else if (self.eatKw("ver")) ver = try self.numOrConst() else break;
            }
            return .{ .pos = p, .data = .{ .arena = .{ .name = name, .len = len, .mut = mut, .align_ = al, .ver = ver } } };
        }
        if (std.mem.eql(u8, kw, "extern")) {
            self.p += 1;
            const lib = try self.expect(.string, "expected the library name in quotes after `extern`");
            if (!self.eatKw("fn")) return self.failHere("expected `fn` after the library name");
            const name_pos = self.pos();
            const name = try self.expectName();
            _ = try self.expect(.lparen, "expected `(`");
            var params: std.ArrayList([]const u8) = .empty;
            while (self.cur().kind != .rparen) {
                const t2 = self.cur();
                const s = self.text(t2);
                if (t2.kind != .ident or !(std.mem.eql(u8, s, "ro") or std.mem.eql(u8, s, "mut") or std.mem.eql(u8, s, "nul") or std.mem.eql(u8, s, "i64") or std.mem.eql(u8, s, "f64")))
                    return self.fail(t2, "expected ro, mut, nul, i64 or f64");
                self.p += 1;
                try params.append(self.alloc, s);
                if (!self.eat(.comma)) break;
            }
            _ = try self.expect(.rparen, "expected `)`");
            var ret: ast.Ty = .void;
            if (self.eat(.arrow)) {
                if (self.eatKw("void")) ret = .void else ret = try self.parseTy();
            }
            const ws = self.eatKw("worker_safe");
            const lt = self.text(lib);
            return .{ .pos = p, .data = .{ .extern_ = .{ .name_pos = name_pos, .lib = lt[1 .. lt.len - 1], .name = name, .params = params.items, .ret = ret, .worker_safe = ws } } };
        }
        if (std.mem.eql(u8, kw, "fntable")) {
            self.p += 1;
            const name = try self.expectName();
            _ = try self.expect(.assign, "expected `=`");
            _ = try self.expect(.lbracket, "expected `[`");
            var members: std.ArrayList([]const u8) = .empty;
            var mpos: std.ArrayList(Pos) = .empty;
            while (self.cur().kind != .rbracket) {
                try mpos.append(self.alloc, self.pos());
                try members.append(self.alloc, try self.expectName());
                if (!self.eat(.comma)) break;
            }
            _ = try self.expect(.rbracket, "expected `]`");
            return .{ .pos = p, .data = .{ .fntable = .{ .name = name, .members = members.items, .member_pos = mpos.items } } };
        }
        var pure = false;
        if (self.isKw("pure")) {
            self.p += 1;
            if (!self.isKw("fn")) return self.failHere("`pure` must be followed by `fn`, not");
            pure = true;
        }
        var kind: ast.FnKind = .plain;
        if (self.isKw("worker")) {
            kind = .worker;
            self.p += 1;
            if (!self.isKw("fn")) return self.failHere("expected `fn` after `worker`");
        } else if (self.isKw("kernel")) {
            kind = .kernel;
            self.p += 1;
            if (!self.isKw("fn")) return self.failHere("expected `fn` after `kernel`");
        } else if (self.isKw("pipeline")) {
            kind = .pipeline;
            self.p += 1;
            if (!self.isKw("fn")) return self.failHere("expected `fn` after `pipeline`");
        } else if (self.isKw("coro")) {
            kind = .coro;
            self.p += 1;
            if (!self.isKw("fn")) return self.failHere("expected `fn` after `coro`");
        } else if (self.isKw("entry")) {
            kind = .entry;
            self.p += 1;
            if (!self.isKw("fn")) return self.failHere("expected `fn`");
        }
        if (self.isKw("fn")) {
            self.p += 1;
            const name_tok = self.p;
            self.cur_pure = pure;
            defer self.cur_pure = false;
            var f = try self.parseFn(p, kind, exported, imported);
            f.pure = pure;
            if (kind == .coro and f.ret != .i64) return self.failD(f.name_pos, "a coro fn must return i64:", f.name);
            if (pure and f.nr) return self.failTok(self.toks[name_tok], "only an ordinary function can be noreturn:");
            if (pure and f.sr) return self.failTok(self.toks[name_tok], "only an ordinary function can have the result SysResult:");
            return .{ .pos = p, .data = .{ .fn_ = f } };
        }
        if (!imported and !exported and self.isKw("trait") and self.peekKind(1) == .ident) return self.parseTrait(p);
        if (!imported and !exported and self.isKw("impl") and self.peekKind(1) == .ident) return self.parseImpl(p);
        if (imported or exported) return self.failDecl();
        return self.failDecl();
    }

    fn parseTrait(self: *Parser, p: Pos) Error!ast.Item {
        self.p += 1;
        const np = self.pos();
        const name = try self.expectName();
        _ = try self.expect(.lbrace, "expected `{`");
        var ops: std.ArrayList(ast.Fn) = .empty;
        self.cur_self = true;
        defer self.cur_self = false;
        while (self.cur().kind != .rbrace) {
            if (!self.isKw("fn")) return self.failHere("a trait holds `fn NAME(..) -> i64` declarations");
            const fp = self.pos();
            self.p += 1;
            self.cur_op = true;
            defer self.cur_op = false;
            var f = try self.parseFn(fp, .plain, false, true);
            f.imported = false;
            f.op_of = name;
            try ops.append(self.alloc, f);
        }
        self.p += 1;
        if (ops.items.len == 0 or ops.items.len > 8) return self.failD(np, "a trait has 1 to 8 operations:", name);
        return .{ .pos = p, .data = .{ .trait_ = .{ .name = name, .name_pos = np, .ops = ops.items } } };
    }

    fn parseImpl(self: *Parser, p: Pos) Error!ast.Item {
        self.p += 1;
        const tp = self.pos();
        const tr = try self.expectName();
        if (!self.isKw("for")) return self.failHere("expected `for` in `impl TRAIT for TYPE`");
        self.p += 1;
        const yp = self.pos();
        const ty = try self.expectName();
        _ = try self.expect(.lbrace, "expected `{`");
        var pairs: std.ArrayList(ast.ImplPair) = .empty;
        while (self.cur().kind != .rbrace) {
            const op_pos = self.pos();
            const op = try self.expectName();
            _ = try self.expect(.assign, "expected `=`");
            const fp = self.pos();
            const func = try self.expectName();
            try pairs.append(self.alloc, .{ .op = op, .op_pos = op_pos, .func = func, .func_pos = fp });
            _ = self.eat(.comma);
        }
        const ep = self.pos();
        self.p += 1;
        return .{ .pos = p, .data = .{ .impl_ = .{ .trait = tr, .trait_pos = tp, .ty = ty, .ty_pos = yp, .pairs = pairs.items, .end_pos = ep } } };
    }

    /// `struct NAME { a: TYPE, b: [ELEM; N] }`: the types are checked when the struct is laid out
    fn parseStruct(self: *Parser, p: Pos, own: u8) Error!ast.Item {
        self.p += 1;
        const np = self.pos();
        const name = try self.expectName();
        if (own & 3 != 0 and self.cur().kind != .lt) return self.failD(np, "`opaque` and `unique` stand before a struct with a type parameter:", name);
        var tparam: ?[]const u8 = null;
        var tparam_pos = np;
        if (self.eat(.lt)) {
            tparam_pos = self.pos();
            tparam = try self.expectName();
            if (self.cur().kind == .colon) return self.failD(np, "the type parameter of a struct takes no bound:", name);
            if (self.cur().kind != .gt) return self.failHere("expected `>` (one type parameter or one type argument)");
            self.p += 1;
        }
        _ = try self.expect(.lbrace, "expected `{`");
        var fields: std.ArrayList(ast.StructField) = .empty;
        while (self.cur().kind != .rbrace) {
            const ft = self.cur();
            const fname = try self.expectName();
            for (fields.items) |f| if (std.mem.eql(u8, f.name, fname)) return self.failTok(ft, "duplicate record field");
            _ = try self.expect(.colon, "expected `:`");
            var f: ast.StructField = .{ .name = fname, .pos = .{ .line = ft.line, .col = ft.col }, .ty = "", .ty_pos = self.pos() };
            if (self.eat(.lbracket)) {
                const et = self.cur();
                if (et.kind != .ident) return self.failTok(et, "the elements of an array field are i64, u8, bool or f64, not");
                const e = self.text(et);
                const is_t = tparam != null and std.mem.eql(u8, e, tparam.?);
                if (!(is_t or std.mem.eql(u8, e, "i64") or std.mem.eql(u8, e, "u8") or std.mem.eql(u8, e, "bool") or std.mem.eql(u8, e, "f64")))
                    return self.failTok(et, "the elements of an array field are i64, u8, bool or f64, not");
                self.p += 1;
                f.ty = e;
                f.ty_pos = .{ .line = et.line, .col = et.col };
                _ = try self.expect(.semi, "expected `;`");
                const lt = self.cur();
                if (lt.kind != .int) return self.fail(lt, "expected the length of the array");
                const n = parseIntLit(self.text(lt)) orelse 0;
                if (n < 1 or n > 65536) return self.fail(lt, if (tparam != null) "an array of a generic struct has 1 to 65536 elements" else "an array field has 1 to 65536 elements");
                self.p += 1;
                f.arr = @intCast(n);
                f.arr_pos = .{ .line = lt.line, .col = lt.col };
                _ = try self.expect(.rbracket, "expected `]`");
            } else {
                const tt = try self.expect(.ident, "expected a name");
                f.ty = self.text(tt);
                f.ty_pos = .{ .line = tt.line, .col = tt.col };
                if (tparam != null and std.mem.eql(u8, f.ty, tparam.?)) return self.failTok(tt, "a field of the type of the type parameter is an array, as in `[T; N]`, not:");
                if (self.cur().kind == .lt) {
                    // `G<ARG>`: a generic struct inside a struct
                    self.p += 1;
                    const at = try self.expect(.ident, "expected a name");
                    if (self.cur().kind != .gt) return self.failHere("expected `>` (one type parameter or one type argument)");
                    self.p += 1;
                    f.ty = self.src[tt.start..self.toks[self.p - 1].end];
                    _ = at;
                }
            }
            try fields.append(self.alloc, f);
            _ = self.eat(.comma);
        }
        self.p += 1;
        return .{ .pos = p, .data = .{ .struct_ = .{ .name = name, .name_pos = np, .fields = fields.items, .tparam = tparam, .tparam_pos = tparam_pos, .own = own } } };
    }

    /// a generic struct of the file: `struct NAME<`
    fn isGenName(self: *Parser, n: []const u8) bool {
        var i: usize = 0;
        while (i + 2 < self.toks.len) : (i += 1) {
            if (self.toks[i].kind == .ident and self.toks[i + 1].kind == .ident and self.toks[i + 2].kind == .lt and
                std.mem.eql(u8, self.text(self.toks[i]), "struct") and std.mem.eql(u8, self.text(self.toks[i + 1]), n)) return true;
        }
        return false;
    }

    /// `G<ARG>` where G is a generic struct: the name, the argument and its position
    fn tryGen(self: *Parser) Error!?struct { name: []const u8, arg: []const u8, arg_pos: Pos } {
        if (self.cur().kind != .ident or self.peekKind(1) != .lt) return null;
        if (!self.isGenName(self.curText()) and !(self.peekKind(2) == .ident and self.peekKind(3) == .gt and !self.isStructName(self.curText()))) return null;
        const n = self.curText();
        self.p += 2;
        const ap = self.pos();
        const a = try self.expectName();
        if (self.cur().kind != .gt) return self.failHere("expected `>` (one type parameter or one type argument)");
        self.p += 1;
        return .{ .name = n, .arg = a, .arg_pos = ap };
    }

    /// `slot S` of a region; a region of a module has none (the compiler gives it a free slot)
    fn regionSlot(self: *Parser) Error!?*ast.Expr {
        if (self.in_module) {
            if (self.isKw("slot")) return self.failHere("an arena of a module has no `slot`: the compiler gives it one that no other arena has");
            return null;
        }
        if (!self.eatKw("slot")) return self.failHere("expected `slot`");
        return try self.numOrConst();
    }

    /// a name with a capital first letter listed in `use M { .. }`: a struct of that module (rux knows the module's
    /// items when it parses the file that uses it)
    fn isUsedType(self: *Parser, n: []const u8) bool {
        if (n.len == 0 or n[0] < 'A' or n[0] > 'Z') return false;
        var i: usize = 0;
        while (i < self.toks.len) : (i += 1) {
            if (self.toks[i].kind != .ident or !std.mem.eql(u8, self.text(self.toks[i]), "use")) continue;
            var j = i + 1;
            while (j < self.toks.len and self.toks[j].line == self.toks[i].line and self.toks[j].kind != .lbrace) : (j += 1) {}
            if (j >= self.toks.len or self.toks[j].kind != .lbrace) continue;
            j += 1;
            while (j < self.toks.len and self.toks[j].kind != .rbrace and self.toks[j].kind != .eof) : (j += 1) {
                if (self.toks[j].kind == .ident and std.mem.eql(u8, self.text(self.toks[j]), n)) return true;
            }
        }
        return false;
    }

    /// a struct of the file (declared anywhere in it)
    fn isStructName(self: *Parser, n: []const u8) bool {
        if (!(self.peekKind(1) == .lt and std.mem.eql(u8, self.curText(), n)) and !self.isGenName(n) and self.isUsedType(n)) return true;
        var i: usize = 0;
        while (i + 2 < self.toks.len) : (i += 1) {
            if (self.toks[i].kind == .ident and self.toks[i + 1].kind == .ident and (self.toks[i + 2].kind == .lbrace or self.toks[i + 2].kind == .lt) and
                std.mem.eql(u8, self.text(self.toks[i]), "struct") and std.mem.eql(u8, self.text(self.toks[i + 1]), n)) return true;
        }
        return false;
    }

    fn expectNameFor(self: *Parser, msg: []const u8) Error![]const u8 {
        const t = try self.expect(.ident, msg);
        return self.text(t);
    }

    /// a contract expression: it ends at the `{` of the body, so an index takes no `@bound` there and a forall may appear
    fn parseContract(self: *Parser) Error!*ast.Expr {
        const save = self.no_idx_bound;
        self.no_idx_bound = true;
        defer self.no_idx_bound = save;
        return self.parseExpr();
    }

    /// SysResult and the builtins that give one are names of the language
    fn langName(self: *Parser, t: Token) Error!void {
        if (t.kind != .ident) return;
        const s = self.text(t);
        if (std.mem.eql(u8, s, "SysResult") or resSys(s) != null) return self.failTok(t, "this name belongs to the language:");
    }

    /// a struct type in a signature or a let: the name of a struct of the file (not a generic one)
    fn tryRec(self: *Parser) ?[]const u8 {
        if (self.cur().kind != .ident or self.peekKind(1) == .lt) return null;
        const n = self.curText();
        if (!self.isStructName(n)) return null;
        self.p += 1;
        return n;
    }

    /// a contract names no region parameter (D-N29)
    fn rpCtr(self: *Parser, e: *const ast.Expr, ps: []const ast.Param) Error!void {
        const nm: ?[]const u8 = switch (e.data) {
            .name => |n| n,
            .index => |ix| ix.base,
            else => null,
        };
        if (nm) |n| for (ps) |pa| if (pa.rp and std.mem.eql(u8, pa.name, n)) {
            const bp = if (e.data == .index) e.data.index.base_pos else e.pos;
            self.diag.* = .{ .line = bp.line, .col = bp.col, .msg = "a contract cannot name an arena parameter:", .detail = n };
            return error.Syntax;
        };
        switch (e.data) {
            .unary => |u| try self.rpCtr(u.a, ps),
            .binary => |b| {
                try self.rpCtr(b.a, ps);
                try self.rpCtr(b.b, ps);
            },
            .call => |c| for (c.args) |a| try self.rpCtr(a, ps),
            .index => |ix| try self.rpCtr(ix.idx, ps),
            .forall => |fa| {
                try self.rpCtr(fa.hi, ps);
                try self.rpCtr(fa.body, ps);
            },
            else => {},
        }
    }

    /// the value of a let, a return or a field: a struct literal or an expression
    fn parseInit(self: *Parser) Error!*ast.Expr {
        if (self.cur().kind == .ident and self.peekKind(1) == .lbrace and self.isStructName(self.curText())) return self.parseRecLit();
        if (self.cur().kind == .ident and self.peekKind(1) == .lt and self.peekKind(2) == .ident and self.peekKind(3) == .gt and self.peekKind(4) == .lbrace) return self.parseRecLit();
        return self.parseExpr();
    }

    fn parseRecLit(self: *Parser) Error!*ast.Expr {
        const p = self.pos();
        var name = self.curText();
        self.p += 1;
        if (self.cur().kind == .lt) {
            // a value of a struct with a type argument, inside a bound struct (D-D63)
            name = try std.fmt.allocPrint(self.alloc, "{s}<{s}>", .{ name, self.text(self.toks[self.p + 1]) });
            self.p += 3;
        }
        _ = try self.expect(.lbrace, "expected `{`");
        var list: std.ArrayList(ast.RecInit) = .empty;
        while (self.cur().kind != .rbrace) {
            const fp = self.pos();
            const fname = try self.expectName();
            _ = try self.expect(.colon, "expected `:`");
            const v = if (self.cur().kind == .lbracket) try self.parseArrLit() else try self.parseInit();
            try list.append(self.alloc, .{ .name = fname, .pos = fp, .value = v });
            if (!self.eat(.comma)) break;
        }
        _ = try self.expect(.rbrace, "expected `}`");
        return self.mk(p, .{ .rec_lit = .{ .name = name, .fields = list.items } });
    }

    fn parseArrLit(self: *Parser) Error!*ast.Expr {
        const p = self.pos();
        self.p += 1;
        var elems: std.ArrayList(*ast.Expr) = .empty;
        try elems.append(self.alloc, try self.parseExpr());
        var count: ?u64 = null;
        if (self.eat(.semi)) {
            const t = self.cur();
            if (t.kind != .int) return self.failHere("expected an integer");
            count = std.fmt.parseInt(u64, self.text(t), 0) catch 0;
            self.p += 1;
        } else {
            while (self.eat(.comma)) {
                if (self.cur().kind == .rbracket) break;
                try elems.append(self.alloc, try self.parseExpr());
            }
        }
        _ = try self.expect(.rbracket, "expected `]`");
        return self.mk(p, .{ .arr_lit = .{ .elems = elems.items, .count = count } });
    }

    fn parseFn(self: *Parser, p: Pos, kind: ast.FnKind, exported: bool, imported: bool) Error!ast.Fn {
        const np = self.pos();
        const np_tok = self.p;
        try self.langName(self.cur());
        const name = try self.expectName();
        var tparam: ?[]const u8 = null;
        var tparam_pos = np;
        var tbound: ?[]const u8 = null;
        if (self.cur().kind == .lt) {
            self.p += 1;
            tparam_pos = self.pos();
            tparam = try self.expectName();
            if (self.eat(.colon)) tbound = try self.expectName();
            if (self.cur().kind != .gt) return self.failHere("expected `>` (one type parameter or one type argument)");
            self.p += 1;
        }
        const saved_tp = self.cur_tparam;
        if (tparam != null) self.cur_tparam = tparam;
        defer self.cur_tparam = saved_tp;
        _ = try self.expect(.lparen, "expected `(`");
        var params: std.ArrayList(ast.Param) = .empty;
        var td_reqs: std.ArrayList(*ast.Expr) = .empty;
        var td_ens: ?*ast.Expr = null;
        self.td_vars.clearRetainingCapacity();
        while (self.cur().kind != .rparen) {
            const own = self.isKw("own") and self.peekKind(1) == .ident and self.peekKind(2) == .colon;
            if (own) self.p += 1;
            const pp = self.pos();
            const pn = try self.expectName();
            _ = try self.expect(.colon, "expected `:`");
            if (try self.tryGen()) |g| {
                try params.append(self.alloc, .{ .name = pn, .ty = .i64, .pos = pp, .gs = g.name, .gs_arg = g.arg, .gs_arg_pos = g.arg_pos, .own = own });
                if (!self.eat(.comma)) break;
                continue;
            }
            if (own) return self.failD(pp, "`own` stands before a parameter whose type is a struct with a type argument:", pn);
            if (self.tdFind()) |r| {
                try td_reqs.append(self.alloc, try self.tdCopy(r.cond, pn));
                try self.td_vars.append(self.alloc, .{ .name = pn, .r = r });
                try params.append(self.alloc, .{ .name = pn, .ty = r.ty, .pos = pp });
                if (!self.eat(.comma)) break;
                continue;
            }
            if (self.tryRec()) |rn| {
                try params.append(self.alloc, .{ .name = pn, .ty = .i64, .pos = pp, .rec = rn });
                if (!self.eat(.comma)) break;
                continue;
            }
            if (self.isKw("arena")) {
                self.p += 1;
                const rty = try self.parseTy();
                try params.append(self.alloc, .{ .name = pn, .ty = rty, .pos = pp, .rp = true });
                if (!self.eat(.comma)) break;
                continue;
            }
            const ty = try self.parseTy();
            if (ty == .future or ty == .cfuture or ty == .group) return self.failD(pp, "a future cannot be a parameter:", pn);
            try params.append(self.alloc, .{ .name = pn, .ty = ty, .pos = pp });
            if (!self.eat(.comma)) break;
        }
        _ = try self.expect(.rparen, "expected `)`");
        var ret: ast.Ty = .void;
        const rpos = self.cur();
        var sr = false;
        var nr = false;
        var ret_rec: ?[]const u8 = null;
        if (self.eat(.arrow)) {
            if (self.tryRec()) |rn| {
                ret_rec = rn;
            } else if (self.isKw("noreturn")) {
                self.p += 1;
                nr = true;
                ret = .i64;
            } else if (self.isKw("SysResult")) {
                self.p += 1;
                sr = true;
                ret = .i64;
            } else if (self.tdFind()) |r| {
                ret = r.ty;
                td_ens = try self.tdCopy(r.cond, "result");
            } else {
                const rt = self.cur();
                ret = try self.parseTy();
                if (ret == .io or ret == .future or ret == .cfuture or ret == .group) return self.failTok(rt, "an Io or a future cannot be returned from a function:");
            }
        }
        _ = rpos;
        var effects: ?[]ast.Effect = null;
        var effects_none = false;
        var reqs: std.ArrayList(*ast.Expr) = .empty;
        var ens: std.ArrayList(*ast.Expr) = .empty;
        try reqs.appendSlice(self.alloc, td_reqs.items);
        if (td_ens) |x| try ens.append(self.alloc, x);
        var moves: std.ArrayList(ast.Moves) = .empty;
        while (self.isKw("requires") or self.isKw("ensures") or (self.isKw("moves") and self.peekKind(1) == .ident)) {
            if (self.isKw("moves")) {
                self.p += 1;
                const mp = self.pos();
                try moves.append(self.alloc, .{ .name = try self.expectName(), .pos = mp });
                continue;
            }
            const is_req = self.isKw("requires");
            self.p += 1;
            const c = try self.parseContract();
            if (is_req) try reqs.append(self.alloc, c) else try ens.append(self.alloc, c);
        }
        if (ens.items.len > 0 and ret == .void) return self.failTok(self.toks[np_tok], "ensures needs a function that returns a value:");
        if (nr and (kind == .worker or kind == .kernel or kind == .pipeline)) return self.failTok(self.toks[np_tok], "only an ordinary function can be noreturn:");
        if (sr and (kind != .plain or exported or imported)) return self.failTok(self.toks[np_tok], "only an ordinary function can have the result SysResult:");
        if (sr and ens.items.len > 0) return self.failTok(self.toks[np_tok], "a function with the result SysResult takes no ensures:");
        if (self.isKw("effects")) {
            self.p += 1;
            _ = try self.expect(.lparen, "expected `(`");
            var list: std.ArrayList(ast.Effect) = .empty;
            if (self.eatKw("none")) {
                effects_none = true;
            } else {
                while (true) {
                    const kw = self.curText();
                    if (!(self.eatKw("slot") or self.eatKw("slots"))) return self.failHere("expected `slot`");
                    var slots: std.ArrayList(u8) = .empty;
                    while (self.cur().kind == .int) {
                        if (slots.items.len > 0) try slots.append(self.alloc, ',');
                        try slots.appendSlice(self.alloc, self.curText());
                        self.p += 1;
                        if (!self.eat(.comma)) break;
                    }
                    const pre = try self.expectName();
                    _ = try self.expect(.arrow, "expected `->`");
                    const post = try self.expectName();
                    try list.append(self.alloc, .{ .kw = kw, .slots = slots.items, .pre = pre, .post = post });
                    if (!self.eat(.comma)) break;
                }
                effects = list.items;
            }
            _ = try self.expect(.rparen, "expected `)`");
        }
        const attrs = try self.parseAttrs();
        var nrp: usize = 0;
        var nrec: usize = 0;
        for (params.items) |pa| {
            if (pa.rp) nrp += 1;
            if (pa.rec != null) nrec += 1;
        }
        if (nrp > 0) {
            var depth = false;
            for (attrs) |at| if (std.mem.eql(u8, at.name, "depth")) {
                depth = true;
            };
            if (kind != .plain or exported or imported or self.cur_pure or nrec > 0 or effects != null or effects_none or depth or nr or ret_rec != null)
                return self.failTok(self.toks[np_tok], "a function with arena parameters is a plain fn, not entry, export, extern, a worker, a coroutine, pure, spec, generic, with a record parameter, effects, @depth or never:");
            if (nrp > 24) return self.failTok(self.toks[np_tok], "too many arena parameters in a function (24), or copies of functions with them in a program (4096):");
            for (reqs.items) |c| try self.rpCtr(c, params.items);
            for (ens.items) |c| try self.rpCtr(c, params.items);
        }
        var body: []ast.Stmt = &.{};
        var end_pos = self.pos();
        if (!imported) {
            self.cur_nr = nr;
            defer self.cur_nr = false;
            const r = try self.parseBlock();
            body = r.stmts;
            end_pos = r.end;
        }
        return .{ .pos = p, .name = name, .name_pos = np, .kind = kind, .exported = exported, .imported = imported, .params = params.items, .ret = ret, .effects = effects, .effects_none = effects_none, .attrs = attrs, .body = body, .end_pos = end_pos, .requires = reqs.items, .ensures = ens.items, .sr = sr, .nr = nr, .ret_rec = ret_rec, .tparam = tparam, .tparam_pos = tparam_pos, .tbound = tbound, .moves = moves.items };
    }

    const Block = struct { stmts: []ast.Stmt, end: Pos };

    fn parseBlock(self: *Parser) Error!Block {
        _ = try self.expect(.lbrace, "expected `{`");
        var list: std.ArrayList(ast.Stmt) = .empty;
        const tdv = self.td_vars.items.len;
        defer self.td_vars.shrinkRetainingCapacity(tdv);
        while (true) {
            while (self.eat(.semi)) {}
            const t = self.cur();
            if (t.kind == .rbrace) {
                self.p += 1;
                return .{ .stmts = list.items, .end = .{ .line = t.line, .col = t.col } };
            }
            if (t.kind == .eof) return self.fail(t, "unexpected end of file, `}` missing");
            const st = try self.parseStmt();
            try list.append(self.alloc, st);
            switch (st.data) {
                .let => |l| {
                    try self.td_vars.append(self.alloc, .{ .name = l.name, .r = self.decl_td });
                    if (self.decl_td) |r| try list.append(self.alloc, try self.tdCheck(r, l.name, l.name_pos));
                },
                .var_ => |v| {
                    try self.td_vars.append(self.alloc, .{ .name = v.name, .r = self.decl_td });
                    if (self.decl_td) |r| try list.append(self.alloc, try self.tdCheck(r, v.name, v.name_pos));
                },
                .assign => |a| if (a.lhs.data == .name) {
                    if (self.tdVarFind(a.lhs.data.name)) |r| try list.append(self.alloc, try self.tdCheck(r, a.lhs.data.name, a.lhs.pos));
                },
                else => {},
            }
        }
    }

    fn parseStmt(self: *Parser) Error!ast.Stmt {
        const t = self.cur();
        const p: Pos = .{ .line = t.line, .col = t.col };
        if (t.kind == .ident) {
            const kw = self.text(t);
            if (std.mem.eql(u8, kw, "asm") and self.peekKind(1) == .lbrace) return self.fail(t, "`asm { }` blocks are not Rux: write the function in Rux");
            if (std.mem.eql(u8, kw, "let")) {
                self.p += 1;
                const np = self.pos();
                const name = try self.expectName();
                var ty: ?ast.Ty = null;
                var rec: ?[]const u8 = null;
                var rpos = np;
                var td: ?Refined = null;
                if (self.eat(.colon)) {
                    rpos = self.pos();
                    rec = self.tryRec();
                    if (rec == null) {
                        td = self.tdFind();
                        ty = if (td) |r| r.ty else try self.parseTy();
                    }
                }
                _ = try self.expect(.assign, "expected `=`");
                const value = try self.parseInit();
                self.decl_td = td;
                return .{ .pos = p, .data = .{ .let = .{ .name = name, .init = value, .name_pos = np, .ty = ty, .rec = rec, .rec_pos = rpos } } };
            }
            if (std.mem.eql(u8, kw, "var")) {
                self.p += 1;
                const np = self.pos();
                const name = try self.expectName();
                if (self.cur().kind == .at) _ = try self.parseAttrs();
                var ty: ?ast.Ty = null;
                var vrec = false;
                var td: ?Refined = null;
                if (self.eat(.colon)) {
                    if (self.tryRec() != null) {
                        vrec = true;
                    } else {
                        td = self.tdFind();
                        ty = if (td) |r| r.ty else try self.parseTy();
                    }
                }
                var init: ?*ast.Expr = null;
                if (self.eat(.assign)) init = try self.parseInit();
                if (vrec or (init != null and init.?.data == .rec_lit)) return self.failD(np, "a record value is declared with `let`, not `var`:", name);
                self.decl_td = td;
                return .{ .pos = p, .data = .{ .var_ = .{ .name = name, .init = init, .name_pos = np, .ty = ty } } };
            }
            if (std.mem.eql(u8, kw, "if")) return self.parseIf();
            if (std.mem.eql(u8, kw, "while")) return self.parseLoop(null);
            if (std.mem.eql(u8, kw, "loop")) return self.parseLoop(null);
            if (isLabel(self.src, t) and self.peekKind(1) == .colon) {
                const label = kw;
                self.p += 2;
                if (!(self.isKw("while") or self.isKw("loop"))) return self.failHere("a label must be followed by `while` or `loop`");
                return self.parseLoop(label);
            }
            if (std.mem.eql(u8, kw, "break") or std.mem.eql(u8, kw, "continue")) {
                self.p += 1;
                var label: ?[]const u8 = null;
                var lp = p;
                if (self.cur().kind == .ident and isLabel(self.src, self.cur())) {
                    label = self.curText();
                    lp = self.pos();
                    self.p += 1;
                }
                var cond: ?*ast.Expr = null;
                if (self.isKw("if")) {
                    self.p += 1;
                    cond = try self.parseExpr();
                }
                if (std.mem.eql(u8, kw, "break")) return .{ .pos = p, .data = .{ .break_ = .{ .label = label, .label_pos = lp, .cond = cond } } };
                return .{ .pos = p, .data = .{ .continue_ = .{ .label = label, .label_pos = lp, .cond = cond } } };
            }
            if (std.mem.eql(u8, kw, "return")) {
                if (self.cur_nr) return self.failTok(self.cur(), "a noreturn function cannot return:");
                self.p += 1;
                const n = self.cur().kind;
                if (n == .rbrace or n == .semi or n == .eof) return .{ .pos = p, .data = .{ .ret = null } };
                const re = try self.parseInit();
                if (re.data == .call) if (srMember(re.data.call.name)) |m| {
                    // `return SysResult.Ok(x)`: the returned value is x, marked with its constructor
                    if (re.data.call.args.len != 1) {
                        self.diag.* = .{ .line = re.pos.line, .col = re.pos.col, .msg = "wrong number of arguments for", .detail = re.data.call.name };
                        return error.Syntax;
                    }
                    const x = re.data.call.args[0];
                    x.sr = m;
                    return .{ .pos = p, .data = .{ .ret = x } };
                };
                return .{ .pos = p, .data = .{ .ret = re } };
            }
            if (std.mem.eql(u8, kw, "switch")) return self.parseSwitch();
            if (std.mem.eql(u8, kw, "lease")) {
                self.p += 1;
                const np = self.pos();
                const nm = try self.expectNameFor("expected an arena name in `lease`:");
                const b = try self.parseBlock();
                return .{ .pos = p, .data = .{ .lease = .{ .name = nm, .name_pos = np, .body = b.stmts } } };
            }
        }
        const e = try self.parseExpr();
        const k = self.cur().kind;
        switch (k) {
            .assign, .plus_eq, .minus_eq, .star_eq, .slash_eq, .percent_eq, .amp_eq, .pipe_eq, .caret_eq, .shl_eq, .shr_eq => {
                const op = self.curText();
                const opp = self.pos();
                self.p += 1;
                const rhs = try self.parseExpr();
                return .{ .pos = p, .data = .{ .assign = .{ .op = op, .lhs = e, .rhs = rhs, .op_pos = opp } } };
            },
            else => return .{ .pos = p, .data = .{ .expr = e } },
        }
    }

    fn parseIf(self: *Parser) Error!ast.Stmt {
        const p = self.pos();
        self.p += 1;
        const save = self.no_idx_bound;
        self.no_idx_bound = false;
        const cond = try self.parseExpr();
        self.no_idx_bound = save;
        const th = try self.parseBlock();
        var els: ?[]ast.Stmt = null;
        if (self.isKw("else")) {
            self.p += 1;
            if (self.isKw("if")) {
                const one = try self.alloc.alloc(ast.Stmt, 1);
                one[0] = try self.parseIf();
                els = one;
            } else els = (try self.parseBlock()).stmts;
        }
        return .{ .pos = p, .data = .{ .if_ = .{ .cond = cond, .then = th.stmts, .els = els } } };
    }

    fn parseBound(self: *Parser) Error!?struct { n: u64, pos: Pos } {
        if (self.cur().kind == .at and self.peekKind(1) == .ident and std.mem.eql(u8, self.text(self.toks[self.p + 1]), "bound")) {
            const bp = self.pos();
            self.p += 2;
            _ = try self.expect(.lparen, "expected `(`");
            const nt = try self.expect(.int, "expected a number");
            _ = try self.expect(.rparen, "expected `)`");
            _ = bp;
            return .{ .n = try self.parseInt(nt), .pos = Pos{ .line = nt.line, .col = nt.col } };
        }
        return null;
    }

    fn parseLoop(self: *Parser, label: ?[]const u8) Error!ast.Stmt {
        const p = self.pos();
        const is_while = self.isKw("while");
        self.p += 1;
        var cond: *ast.Expr = undefined;
        if (is_while) {
            const save = self.no_idx_bound;
            self.no_idx_bound = true;
            cond = try self.parseExpr();
            self.no_idx_bound = save;
        }
        const bp = self.pos();
        const b = try self.parseBound();
        var inv: ?*ast.Expr = null;
        if (self.isKw("invariant")) {
            self.p += 1;
            inv = try self.parseContract();
        }
        const body = (try self.parseBlock()).stmts;
        if (is_while) return .{ .pos = p, .data = .{ .while_ = .{ .cond = cond, .bound = if (b) |x| x.n else null, .bound_pos = if (b) |x| x.pos else bp, .label = label, .body = body, .inv = inv } } };
        return .{ .pos = p, .data = .{ .loop = .{ .bound = if (b) |x| x.n else null, .bound_pos = if (b) |x| x.pos else bp, .label = label, .body = body, .inv = inv } } };
    }

    fn parseSwitch(self: *Parser) Error!ast.Stmt {
        const p = self.pos();
        const sw_tok = self.p;
        var arm_toks: std.ArrayList(usize) = .empty;
        var res = false;
        var else_tok: ?usize = null;
        self.p += 1;
        const v = try self.parseExpr();
        _ = try self.expect(.lbrace, "expected `{`");
        var arms: std.ArrayList(ast.Stmt.Arm) = .empty;
        var els: ?[]ast.Stmt = null;
        while (self.cur().kind != .rbrace) {
            if (self.cur().kind == .eof) return self.failHere("unexpected end of file, `}` missing");
            if (self.isKw("else")) {
                else_tok = self.p;
                self.p += 1;
                _ = try self.expect(.fat_arrow, "expected `=>`");
                els = (try self.parseBlock()).stmts;
                continue;
            }
            const ap = self.pos();
            try arm_toks.append(self.alloc, self.p);
            const val = try self.parseExpr();
            _ = try self.expect(.fat_arrow, "expected `=>`");
            const body = (try self.parseBlock()).stmts;
            try arms.append(self.alloc, .{ .pos = ap, .value = val, .body = body });
            if (labelName(val)) |ln| if (srMember(ln) != null) {
                res = true;
            };
        }
        self.p += 1;
        if (res) return self.srSwitch(p, sw_tok, v, arms.items, arm_toks.items, else_tok);
        return .{ .pos = p, .data = .{ .switch_ = .{ .value = v, .arms = arms.items, .els = els } } };
    }

    fn labelName(e: *const ast.Expr) ?[]const u8 {
        return switch (e.data) {
            .call => |c| c.name,
            .name => |n| n,
            else => null,
        };
    }

    /// a switch over a SysResult is `if r < 0 { let e = r; ERR } else { let v = r; OK }` (error-handling.md 2.3)
    fn srSwitch(self: *Parser, p: Pos, sw_tok: usize, scr: *ast.Expr, arms: []ast.Stmt.Arm, arm_toks: []usize, else_tok: ?usize) Error!ast.Stmt {
        var good: ?usize = null;
        var bad: ?usize = null;
        for (arms, 0..) |a, i| {
            const ln = labelName(a.value);
            const m = if (ln) |x| srMember(x) else null;
            const named = m != null and a.value.data == .call and a.value.data.call.args.len == 1 and a.value.data.call.args[0].data == .name;
            if (!named) return self.failTok(self.toks[arm_toks[i]], "an arm of a switch over a SysResult is `SysResult.Ok(name)` or `SysResult.Err(name)`:");
            if ((m.? == 1 and good != null) or (m.? == 2 and bad != null)) {
                self.diag.* = .{ .line = a.value.pos.line, .col = a.value.pos.col, .msg = "this switch case appears twice; found", .detail = ln.? };
                return error.Syntax;
            }
            if (m.? == 1) good = i else bad = i;
        }
        if (else_tok) |et| return self.failTok(self.toks[et], "a switch over a SysResult takes no else:");
        if (good == null) return self.failTok(self.toks[sw_tok], "a switch over a SysResult has no arm `SysResult.Ok(name)`:");
        if (bad == null) return self.failTok(self.toks[sw_tok], "a switch over a SysResult has no arm `SysResult.Err(name)`:");
        const sname: []const u8 = switch (scr.data) {
            .call => |c| {
                self.diag.* = .{ .line = scr.pos.line, .col = scr.pos.col, .msg = "a SysResult must be bound by let or returned at once:", .detail = c.name };
                return error.Syntax;
            },
            .name => |n| n,
            else => {
                self.diag.* = .{ .line = scr.pos.line, .col = scr.pos.col, .msg = "a switch with the arms of a SysResult needs a SysResult:", .detail = "" };
                return error.Syntax;
            },
        };
        const zero = try self.mk(scr.pos, .{ .int = "0" });
        const r0 = try self.mk(scr.pos, .{ .name = sname });
        r0.sr = 3;
        const cond = try self.mk(p, .{ .binary = .{ .op = "<", .a = r0, .b = zero } });
        cond.sr = 4;
        const then = try self.srArm(arms[bad.?], sname, scr.pos);
        const els = try self.srArm(arms[good.?], sname, scr.pos);
        return .{ .pos = p, .data = .{ .if_ = .{ .cond = cond, .then = then, .els = els, .sr_arm = arms[bad.?].pos } } };
    }

    fn srArm(self: *Parser, a: ast.Stmt.Arm, sname: []const u8, at: Pos) Error![]ast.Stmt {
        const nm = a.value.data.call.args[0];
        const r = try self.mk(at, .{ .name = sname });
        r.sr = 3;
        var list: std.ArrayList(ast.Stmt) = .empty;
        try list.append(self.alloc, .{ .pos = nm.pos, .data = .{ .let = .{ .name = nm.data.name, .init = r, .name_pos = nm.pos } } });
        try list.appendSlice(self.alloc, a.body);
        return list.items;
    }

    pub fn parseExpr(self: *Parser) Error!*ast.Expr {
        return self.parseBin(0);
    }

    fn binLevel(k: Kind) ?u8 {
        return switch (k) {
            .or_or => 0,
            .and_and => 1,
            .lt, .le, .gt, .ge, .eq, .ne, .lt_u, .gt_u => 2,
            .pipe => 3,
            .caret => 4,
            .amp => 5,
            .shl, .shr, .shr_s => 6,
            .plus, .minus => 7,
            .star, .slash, .percent => 8,
            else => null,
        };
    }

    fn parseBin(self: *Parser, min: u8) Error!*ast.Expr {
        var lhs = try self.parseUnary();
        while (true) {
            const t = self.cur();
            const lv = binLevel(t.kind) orelse break;
            if (lv < min) break;
            self.p += 1;
            const rhs = try self.parseBin(lv + 1);
            lhs = try self.mk(.{ .line = t.line, .col = t.col }, .{ .binary = .{ .op = self.text(t), .a = lhs, .b = rhs } });
        }
        return lhs;
    }

    fn parseUnary(self: *Parser) Error!*ast.Expr {
        const t = self.cur();
        if (t.kind == .minus or t.kind == .bang) {
            self.p += 1;
            const a = try self.parseUnary();
            return self.mk(.{ .line = t.line, .col = t.col }, .{ .unary = .{ .op = self.src[t.start], .a = a } });
        }
        return self.parsePrimary();
    }

    fn parseArgs(self: *Parser) Error![]*ast.Expr {
        var args: std.ArrayList(*ast.Expr) = .empty;
        while (self.cur().kind != .rparen) {
            try args.append(self.alloc, try self.parseExpr());
            if (!self.eat(.comma)) break;
        }
        _ = try self.expect(.rparen, "expected `)`");
        return args.items;
    }

    fn parsePrimary(self: *Parser) Error!*ast.Expr {
        const t = self.cur();
        const p: Pos = .{ .line = t.line, .col = t.col };
        switch (t.kind) {
            .int => {
                self.p += 1;
                return self.mk(p, .{ .int = self.text(t) });
            },
            .float => {
                self.p += 1;
                return self.mk(p, .{ .float = self.text(t) });
            },
            .string => {
                self.p += 1;
                return self.mk(p, .{ .str = self.text(t) });
            },
            .lparen => {
                self.p += 1;
                const e = try self.parseExpr();
                _ = try self.expect(.rparen, "expected `)`");
                return e;
            },
            .ident => {
                const s = self.text(t);
                if ((std.mem.eql(u8, s, "mut") or std.mem.eql(u8, s, "move")) and self.peekKind(1) == .ident) {
                    self.p += 1;
                    const nm = try self.parsePrimary();
                    if (nm.data != .name) return self.fail(t, "`mut` and `move` stand before a name");
                    nm.mark = if (s[1] == 'u') 1 else 2;
                    return nm;
                }
                if (self.no_idx_bound and std.mem.eql(u8, s, "forall") and self.peekKind(1) == .ident and std.mem.eql(u8, self.text(self.toks[self.p + 2]), "in")) return self.parseForall();
                if (std.mem.eql(u8, s, "if")) return self.parseValueIf();
                if (std.mem.eql(u8, s, "call") and self.peekKind(1) == .ident and self.peekKind(2) == .lbracket) {
                    self.p += 1;
                    const table = try self.expectName();
                    _ = try self.expect(.lbracket, "expected `[`");
                    const idx = try self.parseExpr();
                    _ = try self.expect(.rbracket, "expected `]`");
                    _ = try self.expect(.lparen, "expected `(`");
                    const args = try self.parseArgs();
                    return self.mk(p, .{ .call_table = .{ .table = table, .idx = idx, .args = args } });
                }
                self.p += 1;
                if (self.cur().kind == .lparen) {
                    self.p += 1;
                    const args = try self.parseArgs();
                    // `NAME::check(x)` of a refined type: its condition about x
                    if (std.mem.endsWith(u8, s, "::check")) if (self.refined.get(s[0 .. s.len - "::check".len])) |r| {
                        if (args.len != 1 or args[0].data != .name) return self.fail(t, "NAME::check takes one variable:");
                        return self.tdCopy(r.cond, args[0].data.name);
                    };
                    return self.mk(p, .{ .call = .{ .name = s, .args = args, .name_pos = p } });
                }
                if (self.cur().kind == .lbracket) {
                    self.p += 1;
                    const idx = try self.parseExpr();
                    _ = try self.expect(.rbracket, "expected `]`");
                    var bound: ?u64 = null;
                    var bpos = p;
                    if (!self.no_idx_bound) {
                        if (try self.parseBound()) |b| {
                            bound = b.n;
                            bpos = b.pos;
                        }
                    }
                    var field: ?[]const u8 = null;
                    var fpos: Pos = p;
                    var elem: ?*ast.Expr = null;
                    if (self.cur().kind == .dot and self.peekKind(1) == .ident) {
                        // `r[i].field`, `r[i].a.b`, `r[i].arr[j]`: a field of a region of structs
                        self.p += 1;
                        const ft = self.cur();
                        fpos = .{ .line = ft.line, .col = ft.col };
                        field = self.text(ft);
                        self.p += 1;
                        if (self.cur().kind == .lbracket) {
                            self.p += 1;
                            elem = try self.parseExpr();
                            _ = try self.expect(.rbracket, "expected `]`");
                        }
                    }
                    return self.mk(p, .{ .index = .{ .base = s, .idx = idx, .bound = bound, .base_pos = p, .bound_pos = bpos, .field = field, .field_pos = fpos, .elem = elem } });
                }
                return self.mk(p, .{ .name = try self.enumName(s) });
            },
            else => return self.fail(t, "expected an expression"),
        }
    }

    /// `forall i in 0..N: body`: the range starts at 0 (D-P3)
    fn parseForall(self: *Parser) Error!*ast.Expr {
        const t = self.cur();
        self.p += 1;
        const v = self.text(self.cur());
        self.p += 2;
        const zt = self.cur();
        if (zt.kind != .int or (parseIntLit(self.text(zt)) orelse 1) != 0) return self.fail(zt, "a forall ranges from 0: write forall i in 0..N: body");
        self.p += 1;
        _ = try self.expect(.dot_dot, "a forall needs .. and a colon: forall i in 0..N: body");
        const hi = try self.parseExpr();
        _ = try self.expect(.colon, "a forall needs .. and a colon: forall i in 0..N: body");
        const body = try self.parseExpr();
        return self.mk(.{ .line = t.line, .col = t.col }, .{ .forall = .{ .var_ = v, .hi = hi, .body = body } });
    }

    fn enumName(self: *Parser, s: []const u8) Error![]const u8 {
        if (std.mem.indexOfScalar(u8, s, '.')) |d| {
            if (self.enums.contains(s[0..d])) {
                const out = try self.alloc.dupe(u8, s);
                out[d] = '_';
                return out;
            }
        }
        return s;
    }

    fn parseValueIf(self: *Parser) Error!*ast.Expr {
        const t = self.cur();
        const p: Pos = .{ .line = t.line, .col = t.col };
        self.p += 1;
        const cond = try self.parseExpr();
        if (!(self.cur().kind == .at and self.peekKind(1) == .ident and std.mem.eql(u8, self.text(self.toks[self.p + 1]), "sig")))
            return self.failHere("expected `@sig(type)` after the condition of a value `if`");
        self.p += 2;
        _ = try self.expect(.lparen, "expected `(`");
        const sp = self.pos();
        const sig = try self.expectName();
        _ = try self.expect(.rparen, "expected `)`");
        _ = try self.expect(.lbrace, "expected `{`");
        const a = try self.parseExpr();
        _ = try self.expect(.rbrace, "expected `}`");
        if (!self.eatKw("else")) return self.failHere("a value `if` needs `else`");
        _ = try self.expect(.lbrace, "expected `{`");
        const bp = self.pos();
        const b = try self.parseExpr();
        _ = try self.expect(.rbrace, "expected `}`");
        return self.mk(p, .{ .value_if = .{ .cond = cond, .sig = sig, .sig_pos = sp, .a = a, .b = b, .b_pos = bp } });
    }
};

/// 1 for SysResult.Ok, 2 for SysResult.Err
pub fn srMember(s: []const u8) ?u8 {
    if (std.mem.eql(u8, s, "SysResult.Ok")) return 1;
    if (std.mem.eql(u8, s, "SysResult.Err")) return 2;
    return null;
}

fn parseIntLit(s: []const u8) ?i64 {
    return std.fmt.parseInt(i64, s, 0) catch null;
}

pub const RefinedTy = Parser.Refined;

/// a refined type under its name
pub const Named = struct { name: []const u8, r: Parser.Refined };

/// parse a file that may name the refined types `ext` of the modules it uses; its own are put in `own`
pub fn parseWith(alloc: std.mem.Allocator, src: []const u8, toks: []const Token, diag: *Diag, in_module: bool, ext: []const Named, own: ?*std.ArrayList(Named)) Error!ast.File {
    var ps: Parser = .{ .alloc = alloc, .src = src, .toks = toks, .diag = diag, .in_module = in_module };
    for (ext) |t| try ps.refined.put(alloc, t.name, t.r);
    const file = try ps.parseFile();
    if (own) |o| try o.appendSlice(alloc, ps.own_refined.items);
    return file;
}

/// the condition of a refined type of a module as another module reads it: its constants are named `alias::NAME`
pub fn qualified(alloc: std.mem.Allocator, e: *const ast.Expr, alias: []const u8) Error!*ast.Expr {
    const n = try alloc.create(ast.Expr);
    n.* = e.*;
    switch (e.data) {
        .name => |s| if (!std.mem.eql(u8, s, "self")) {
            n.data = .{ .name = try std.fmt.allocPrint(alloc, "{s}::{s}", .{ alias, s }) };
        },
        .unary => |u| n.data = .{ .unary = .{ .op = u.op, .a = try qualified(alloc, u.a, alias) } },
        .binary => |b| n.data = .{ .binary = .{ .op = b.op, .a = try qualified(alloc, b.a, alias), .b = try qualified(alloc, b.b, alias) } },
        else => {},
    }
    return n;
}

pub fn parse(alloc: std.mem.Allocator, src: []const u8, toks: []const Token, diag: *Diag) Error!ast.File {
    return parseWith(alloc, src, toks, diag, false, &.{}, null);
}

pub fn parseModule(alloc: std.mem.Allocator, src: []const u8, toks: []const Token, diag: *Diag) Error!ast.File {
    return parseWith(alloc, src, toks, diag, true, &.{}, null);
}
