//! `@derive(Json)` and typed holes `?NAME: T`, as rux/rx/synth.rux: Rux text written for a file, lexed after its
//! tokens and parsed as written code is. The text and the token positions are those of synth.rux.
const std = @import("std");
const lex = @import("lex.zig");
const Token = lex.Token;
const Diag = lex.Diag;
const Error = lex.Error;

pub const Result = struct {
    src: []const u8,
    toks: []const Token,
    /// the first hole: refused after all other checks
    hole: ?Hole = null,
};

pub const Hole = struct { line: u32, col: u32, note: []const u8 };

const max_depth = 8;

const Synth = struct {
    alloc: std.mem.Allocator,
    src: std.ArrayList(u8),
    toks: std.ArrayList(Token),
    diag: *Diag,
    out: std.ArrayList(u8) = .empty,
    alias: []const u8 = "json_tape",
    next: usize = 0,
    path: [max_depth][]const u8 = undefined,

    fn text(self: *Synth, i: usize) []const u8 {
        const t = self.toks.items[i];
        return self.src.items[t.start..t.end];
    }

    fn kind(self: *Synth, i: usize) lex.Kind {
        return if (i < self.toks.items.len) self.toks.items[i].kind else .eof;
    }

    fn isWord(self: *Synth, i: usize, w: []const u8) bool {
        return self.kind(i) == .ident and std.mem.eql(u8, self.text(i), w);
    }

    fn fail(self: *Synth, i: usize, msg: []const u8, detail: ?usize) Error {
        const t = self.toks.items[i];
        self.diag.* = .{ .line = t.line, .col = t.col, .msg = msg, .detail = if (detail) |d| self.alloc.dupe(u8, self.text(d)) catch return error.OutOfMemory else "" };
        return error.Syntax;
    }

    fn put(self: *Synth, s: []const u8) Error!void {
        try self.out.appendSlice(self.alloc, s);
    }

    fn print(self: *Synth, comptime f: []const u8, args: anytype) Error!void {
        const s = try std.fmt.allocPrint(self.alloc, f, args);
        try self.out.appendSlice(self.alloc, s);
    }

    /// lex `self.out` after the tokens, each new token at the position of `at`
    fn lexAt(self: *Synth, at: Token) Error!void {
        const base: u32 = @intCast(self.src.items.len);
        try self.src.appendSlice(self.alloc, self.out.items);
        var d: Diag = .{};
        const gen = try lex.lex(self.alloc, self.out.items, &d);
        _ = self.toks.pop();
        for (gen) |g| {
            var t = g;
            t.start += base;
            t.end += base;
            t.line = at.line;
            t.col = at.col;
            try self.toks.append(self.alloc, t);
        }
        self.out = .empty;
    }

    fn findStruct(self: *Synth, p: usize) Error!usize {
        var t: usize = 0;
        while (t + 2 < self.toks.items.len) : (t += 1) {
            if (self.isWord(t, "struct") and self.kind(t + 1) == .ident and std.mem.eql(u8, self.text(t + 1), self.text(p + 2)) and self.kind(t + 2) == .lbrace) return t + 1;
        }
        return self.fail(p + 2, msg_field, p + 2);
    }

    const msg_field = "`@derive(Json)` reads i64 and u8 fields, arrays of i64, u8 and bool, and structs of these declared in this file, not this field:";

    fn scalar(s: []const u8) u8 {
        const names = [_][]const u8{ "i64", "u8", "bool", "", "f64" };
        for (names, 1..) |n, k| if (n.len > 0 and std.mem.eql(u8, s, n)) return @intCast(k);
        return 0;
    }

    const Ty = struct { kind: u8, n: usize };

    fn fieldType(self: *Synth, p: usize) Error!Ty {
        if (self.kind(p + 2) != .lbracket) {
            const k = scalar(self.text(p + 2));
            // a record value has no bool or f64 scalar field
            if (k == 3 or k == 5) return self.fail(p + 2, msg_field, p + 2);
            return .{ .kind = if (k == 0) 4 else k, .n = 0 };
        }
        const k = scalar(self.text(p + 3));
        if (k == 0 or k == 5 or self.kind(p + 5) != .int) return self.fail(p + 3, msg_field, p + 3);
        const n = std.fmt.parseInt(usize, self.text(p + 5), 0) catch 0;
        const most: usize = if (k == 2) 256 else 64;
        if (n < 1 or n > most) return self.fail(p, "`@derive(Json)` takes an array of at most 64 elements (a string of at most 256 bytes), not:", p);
        return .{ .kind = k, .n = n };
    }

    fn fieldEnd(self: *Synth, p: usize) usize {
        var q = if (self.kind(p + 2) == .lbracket) p + 7 else p + 3;
        if (self.kind(q) == .comma) q += 1;
        return q;
    }

    fn name(self: *Synth, k: ?usize) Error![]const u8 {
        return if (k) |i| try std.fmt.allocPrint(self.alloc, "f{d}", .{i}) else "node";
    }

    fn genFind(self: *Synth, k: usize, parent: ?usize, p: usize) Error!void {
        const key = try self.alloc.dupe(u8, self.text(p));
        for (key, 0..) |c, i| try self.print("{s}::key_put({d}, {d})\n", .{ self.alias, i, c });
        try self.print("let f{d} = {s}::find({s}, {d})\n", .{ k, self.alias, try self.name(parent), key.len });
    }

    fn isFn(kind_: u8) []const u8 {
        return switch (kind_) {
            1 => "::is_i64(",
            2 => "::is_u8(",
            3 => "::is_bool(",
            else => "::is_obj(",
        };
    }

    const bad = ") {{\nreturn 1 == 0\n}}\n";

    fn genCheck(self: *Synth, k: usize, t: Ty) Error!void {
        const j_ = self.alias;
        if (t.n == 0) return self.print("if !{s}{s}f{d}" ++ bad, .{ j_, isFn(t.kind), k });
        try self.print("if !{s}{s}f{d}, {d}" ++ bad, .{ j_, if (t.kind == 2) "::is_str(" else "::is_arr(", k, t.n });
        if (t.kind == 2) return;
        for (0..t.n) |j| try self.print("if !{s}{s}{s}::arr_get(f{d}, {d})" ++ bad, .{ j_, isFn(t.kind), j_, k, j });
    }

    fn genValue(self: *Synth, k: usize, t: Ty) Error!void {
        const j_ = self.alias;
        const read = if (t.kind == 3) "::read_bool(" else "::read_i64(";
        if (t.n == 0) {
            try self.print("{s}{s}f{d})", .{ j_, read, k });
            // the field takes an i64 that fits u8
            if (t.kind == 2) try self.put(" & 255");
            return;
        }
        try self.put("[");
        for (0..t.n) |j| {
            if (j > 0) try self.put(", ");
            if (t.kind == 2) {
                try self.print("truncate_u8({s}::str_byte(f{d}, {d}))", .{ j_, k, j });
            } else {
                try self.print("{s}{s}{s}::arr_get(f{d}, {d}))", .{ j_, read, j_, k, j });
            }
        }
        try self.put("]");
    }

    fn walk(self: *Synth, s: usize, parent: ?usize, mode: u8, depth: usize) Error!void {
        if (depth >= max_depth) return self.fail(s, "`@derive(Json)` takes structs nested at most 8 deep:", s);
        var p = s + 2;
        var first = true;
        while (p + 1 < self.toks.items.len and self.kind(p) != .rbrace) {
            if (self.kind(p) != .ident or self.kind(p + 1) != .colon) return self.fail(p, msg_field, p);
            const t = try self.fieldType(p);
            const k = self.next;
            self.next += 1;
            if (mode < 2) {
                try self.genFind(k, parent, p);
            } else {
                if (!first) try self.put(", ");
                try self.put(try self.alloc.dupe(u8, self.text(p)));
                try self.put(": ");
            }
            first = false;
            if (t.kind == 4) {
                const sub = try self.findStruct(p);
                if (mode == 0) try self.print("if !{s}::is_obj(f{d}" ++ bad, .{ self.alias, k });
                if (mode == 2) {
                    try self.put(try self.alloc.dupe(u8, self.text(sub)));
                    try self.put(" {\n");
                    try self.walk(sub, k, mode, depth + 1);
                    try self.put("}");
                } else try self.walk(sub, k, mode, depth + 1);
            } else if (mode == 0) {
                try self.genCheck(k, t);
            } else if (mode == 2) {
                try self.genValue(k, t);
            }
            p = self.fieldEnd(p);
        }
    }

    fn byte(self: *Synth, c: u8) Error!void {
        try self.print("p = {s}::put_byte(p, {d})\n", .{ self.alias, c });
    }

    /// `p = J::put_X(p, VALUE)`, VALUE the field at p (element j of it)
    fn putValue(self: *Synth, p: usize, depth: usize, k: u8, j: ?usize) Error!void {
        const f = switch (k) {
            3 => "::put_bool(p, ",
            4 => "::put_text(p, ",
            else => "::put_i64(p, ",
        };
        try self.print("p = {s}{s}", .{ self.alias, f });
        const wide = k == 2 or k == 4;
        if (wide) try self.put("i64(");
        try self.put("v");
        for (self.path[0..depth]) |n| try self.print(".{s}", .{n});
        try self.print(".{s}", .{try self.alloc.dupe(u8, self.text(p))});
        if (j) |i| try self.print("[{d}]", .{i});
        if (wide) try self.put(")");
        try self.put(")\n");
    }

    fn walkTo(self: *Synth, s: usize, depth: usize) Error!void {
        try self.byte('{');
        var p = s + 2;
        var first = true;
        while (p + 1 < self.toks.items.len and self.kind(p) != .rbrace) {
            if (!first) try self.byte(',');
            first = false;
            try self.byte('"');
            const key = try self.alloc.dupe(u8, self.text(p));
            for (key) |c| try self.byte(c);
            try self.byte('"');
            try self.byte(':');
            const t = try self.fieldType(p);
            if (t.kind == 4) {
                const sub = try self.findStruct(p);
                self.path[depth] = key;
                try self.walkTo(sub, depth + 1);
            } else if (t.n == 0) {
                try self.putValue(p, depth, t.kind, null);
            } else if (t.kind == 2) {
                try self.byte('"');
                for (0..t.n) |j| try self.putValue(p, depth, 4, j);
                try self.byte('"');
            } else {
                try self.byte('[');
                for (0..t.n) |j| {
                    if (j > 0) try self.byte(',');
                    try self.putValue(p, depth, t.kind, j);
                }
                try self.byte(']');
            }
            p = self.fieldEnd(p);
        }
        try self.byte('}');
    }

    fn derive(self: *Synth, s: usize, at: Token) Error!void {
        const n = try self.alloc.dupe(u8, self.text(s));
        const j_ = self.alias;
        try self.print("fn {s}::check_json(node: i64) -> bool {{\nif !{s}::is_obj(node) {{\nreturn 1 == 0\n}}\n", .{ n, j_ });
        self.next = 0;
        try self.walk(s, null, 0, 0);
        try self.put("return 1 == 1\n}\n");
        try self.print("fn {s}::from_json(node: i64) -> {s} {{\n", .{ n, n });
        self.next = 0;
        try self.walk(s, null, 1, 0);
        try self.print("let r = {s} {{\n", .{n});
        self.next = 0;
        try self.walk(s, null, 2, 0);
        try self.put("}\nreturn r\n}\n");
        try self.print("fn {s}::to_json(v: {s}, at: i64) -> i64 {{\nvar p = at\n", .{ n, n });
        try self.walkTo(s, 0);
        try self.put("return p\n}\n");
        try self.lexAt(at);
    }

    /// the names declared before the token `at` in its function and still in scope
    fn scope(self: *Synth, at: usize) Error![]const usize {
        const Name = struct { tok: usize, depth: isize };
        var names: std.ArrayList(Name) = .empty;
        var depth: isize = 0;
        var pending: ?usize = null;
        var pline: u32 = 0;
        const add = struct {
            fn f(a: std.mem.Allocator, l: *std.ArrayList(Name), t: usize, d: isize) Error!void {
                if (l.items.len < 32) try l.append(a, .{ .tok = t, .depth = d });
            }
        }.f;
        var t: usize = 0;
        while (t < at) : (t += 1) {
            if (pending) |x| if (self.toks.items[t].line > pline) {
                try add(self.alloc, &names, x, depth);
                pending = null;
            };
            const k = self.kind(t);
            if (k == .lbrace) depth += 1;
            if (k == .rbrace) {
                depth -= 1;
                while (names.items.len > 0 and names.items[names.items.len - 1].depth > depth) _ = names.pop();
            }
            if (self.isWord(t, "fn") and self.kind(t + 2) == .lparen) {
                names.clearRetainingCapacity();
                pending = null;
                depth = 0;
                var q = t + 3;
                while (q + 1 < at and self.kind(q) != .rparen) : (q += 1) {
                    if (self.kind(q) == .ident and self.kind(q + 1) == .colon) try add(self.alloc, &names, q, 1);
                }
            }
            if ((self.isWord(t, "let") or self.isWord(t, "var")) and self.kind(t + 1) == .ident) {
                pending = t + 1;
                pline = self.toks.items[t].line;
            }
        }
        if (pending) |x| if (self.toks.items[at].line > pline) try add(self.alloc, &names, x, depth);
        var out: std.ArrayList(usize) = .empty;
        for (names.items) |x| try out.append(self.alloc, x.tok);
        return out.items;
    }

    fn hole(self: *Synth, i: usize) Error!Hole {
        const msg = "a typed hole is written `?NAME: T` with T one of i64, u8, bool and f64";
        if (!(i + 3 < self.toks.items.len - 1 and self.kind(i + 1) == .ident and self.kind(i + 2) == .colon)) return self.fail(i, msg, null);
        const k = scalar(self.text(i + 3));
        if (k == 0) return self.fail(i, msg, null);
        const at = self.toks.items[i];
        var note: std.ArrayList(u8) = .empty;
        const ty = try self.alloc.dupe(u8, self.text(i + 3));
        try note.print(self.alloc, "?{s}: {s}", .{ self.text(i + 1), ty });
        const names = try self.scope(i);
        for (names, 0..) |n, j| try note.print(self.alloc, "{s}{s}", .{ if (j == 0) ", in scope: " else ", ", self.text(n) });
        const call = try std.fmt.allocPrint(self.alloc, "hole__{d}", .{i});
        const cs: u32 = @intCast(self.src.items.len);
        try self.src.appendSlice(self.alloc, call);
        try self.src.appendSlice(self.alloc, "()");
        const ce = cs + @as(u32, @intCast(call.len));
        const zero = switch (k) {
            1 => "0",
            2 => "u8(0)",
            3 => "1 == 0",
            else => "0.0",
        };
        try self.print("fn {s}() -> {s} {{\nreturn {s}\n}}\n", .{ call, ty, zero });
        self.toks.items[i] = .{ .kind = .ident, .line = at.line, .col = at.col, .start = cs, .end = ce };
        self.toks.items[i + 1].kind = .lparen;
        self.toks.items[i + 1].start = ce;
        self.toks.items[i + 1].end = ce + 1;
        self.toks.items[i + 2].kind = .rparen;
        self.toks.items[i + 2].start = ce + 1;
        self.toks.items[i + 2].end = ce + 2;
        _ = self.toks.orderedRemove(i + 3);
        try self.lexAt(at);
        return .{ .line = at.line, .col = at.col, .note = note.items };
    }

    fn findUse(self: *Synth) ?[]const u8 {
        var t: usize = 0;
        while (t + 1 < self.toks.items.len - 1) : (t += 1) {
            if (self.isWord(t, "use") and self.isWord(t + 1, "stdlib.json_tape")) {
                if (self.isWord(t + 2, "as")) return self.alloc.dupe(u8, self.text(t + 3)) catch null;
                return "json_tape";
            }
        }
        return null;
    }
};

pub fn apply(alloc: std.mem.Allocator, src: []const u8, toks: []const Token, diag: *Diag) Error!Result {
    var any = false;
    for (toks) |t| {
        if (t.kind == .question) any = true;
        if (t.kind == .ident and std.mem.eql(u8, src[t.start..t.end], "derive")) any = true;
    }
    if (!any) return .{ .src = src, .toks = toks };
    var s: Synth = .{ .alloc = alloc, .src = .empty, .toks = .empty, .diag = diag };
    try s.src.appendSlice(alloc, src);
    try s.toks.appendSlice(alloc, toks);
    var first: ?Hole = null;
    var looked = false;
    var i: usize = 0;
    while (i + 1 < s.toks.items.len) {
        if (s.kind(i) == .at and s.isWord(i + 1, "derive")) {
            const ok = i + 7 < s.toks.items.len - 1 and s.kind(i + 2) == .lparen and s.isWord(i + 3, "Json") and s.kind(i + 4) == .rparen and
                s.isWord(i + 5, "struct") and s.kind(i + 6) == .ident and s.kind(i + 7) == .lbrace;
            if (!ok) return s.fail(i, "the only derive is `@derive(Json)`, which stands before a `struct`", null);
            if (!looked) {
                looked = true;
                s.alias = s.findUse() orelse return s.fail(i, "`@derive(Json)` needs `use stdlib.json_tape`", null);
            }
            const at = s.toks.items[i];
            try s.toks.replaceRange(alloc, i, 5, &.{});
            try s.derive(i + 1, at);
        } else {
            if (s.kind(i) == .question) {
                const h = try s.hole(i);
                if (first == null) first = h;
            }
            i += 1;
        }
    }
    return .{ .src = s.src.items, .toks = s.toks.items, .hole = first };
}
