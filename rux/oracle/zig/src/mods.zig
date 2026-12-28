// Modules (doc/design/module-state.md): `use DIR.FILE` reads DIR/FILE.rux from the directory of the program or a
// `--lib` directory. Written from the rules of the language, not from the compiler's token tables:
//   - units are numbered in the order they are first met, depth first (the program is unit 0);
//   - the items of the program are the items of the modules, each module after the modules it uses (a depth-first
//     post-order), then the items of the program;
//   - a name of unit u is qualified: a function of a module DIR.FILE is DIR::FILE::NAME, a function of the program
//     is program::NAME (an entry, export, worker, kernel or pipeline fn keeps its name), a constant or a region is
//     m<u>_NAME;
//   - another unit's name is written ALIAS::NAME, ALIAS being the last word of the path or the name after `as`;
//     a name listed in `{ }` is written bare;
//   - a region of a module has no slot: it gets the highest slot (63 down) that no region declares.
// prune() marks dead the module functions that the program does not reach: they are checked, not written out.
const std = @import("std");
const Io = std.Io;
const lex = @import("lex.zig");
const synth = @import("synth.zig");
const parse = @import("parse.zig");
const ast = @import("ast.zig");
const Diag = lex.Diag;
const Pos = ast.Pos;

pub const Error = error{ Syntax, OutOfMemory };

const Unit = struct {
    path: []const u8,
    /// DIR/FILE.rux, as the `# FILE:LINE` comments and the errors name it
    rel: []const u8,
    num: usize,
    file: ast.File,
    /// qualifier -> unit
    aliases: std.StringHashMapUnmanaged(usize) = .empty,
    /// name listed in `{ }` -> unit
    imports: std.StringHashMapUnmanaged(usize) = .empty,
    /// own name -> qualified name
    names: std.StringHashMapUnmanaged(Name) = .empty,
    /// its uses are being followed (a use of it then closes a cycle)
    open: bool = false,
};

const NameKind = enum { fn_, const_, region, chan, key, group, extern_, type_ };
const Name = struct { q: []const u8, kind: NameKind, private: bool = false };

pub const Linker = struct {
    alloc: std.mem.Allocator,
    io: Io,
    diag: *Diag,
    prog_name: []const u8,
    prog_dir: []const u8,
    libs: []const []const u8,
    units: std.ArrayList(*Unit) = .empty,
    order: std.ArrayList(usize) = .empty,
    /// the name of the data block that holds segment 0, where the data blocks of the modules go (D-N35)
    seg0: []const u8 = "",
    /// the module functions that the body being rewritten spells as local names
    spelled: std.ArrayList([]const u8) = .empty,
    /// the files read as parts of a module (D-N44: none of them is used as a module)
    parts: std.StringHashMapUnmanaged(void) = .empty,

    fn fmt(self: *Linker, comptime f: []const u8, args: anytype) ![]const u8 {
        return std.fmt.allocPrint(self.alloc, f, args);
    }

    fn failAt(self: *Linker, file: []const u8, p: Pos, msg: []const u8, detail: []const u8) Error {
        self.diag.* = .{ .line = p.line, .col = p.col, .msg = msg, .detail = detail, .file = file };
        return error.Syntax;
    }

    fn find(self: *Linker, path: []const u8) ?usize {
        for (self.units.items, 0..) |u, i| if (std.mem.eql(u8, u.path, path)) return i;
        return null;
    }

    fn exists(self: *Linker, rel: []const u8) bool {
        var dirs: std.ArrayList([]const u8) = .empty;
        dirs.append(self.alloc, self.prog_dir) catch return false;
        for (self.libs) |l| dirs.append(self.alloc, l) catch return false;
        for (dirs.items) |d| {
            const full = std.fs.path.join(self.alloc, &.{ d, rel }) catch return false;
            const f = Io.Dir.cwd().openFile(self.io, full, .{}) catch continue;
            f.close(self.io);
            return true;
        }
        return false;
    }

    fn readModule(self: *Linker, rel: []const u8) ?[]u8 {
        var dirs: std.ArrayList([]const u8) = .empty;
        dirs.append(self.alloc, self.prog_dir) catch return null;
        for (self.libs) |l| dirs.append(self.alloc, l) catch return null;
        for (dirs.items) |d| {
            const full = std.fs.path.join(self.alloc, &.{ d, rel }) catch return null;
            const src = Io.Dir.cwd().readFileAlloc(self.io, full, self.alloc, .limited(64 * 1024 * 1024)) catch continue;
            return src;
        }
        return null;
    }

    /// the refined types that the file `src` can name through its `use` lines, read before it is parsed. A module
    /// that is missing or does not parse gives none; useUnit reports it.
    pub fn refinedUses(self: *Linker, src: []const u8, toks: []const lex.Token, depth: usize) Error![]const parse.Named {
        var out: std.ArrayList(parse.Named) = .empty;
        if (depth > 16) return out.items;
        var i: usize = 0;
        while (i + 1 < toks.len) : (i += 1) {
            if (toks[i].kind != .ident or !std.mem.eql(u8, src[toks[i].start..toks[i].end], "use")) continue;
            const path = src[toks[i + 1].start..toks[i + 1].end];
            const dot = std.mem.indexOfScalar(u8, path, '.') orelse continue;
            var j = i + 2;
            var alias = path[dot + 1 ..];
            if (j + 1 < toks.len and std.mem.eql(u8, src[toks[j].start..toks[j].end], "as")) {
                alias = src[toks[j + 1].start..toks[j + 1].end];
                j += 2;
            }
            var names: std.ArrayList([]const u8) = .empty;
            if (j < toks.len and toks[j].kind == .lbrace) {
                j += 1;
                while (j < toks.len and toks[j].kind != .rbrace and toks[j].kind != .eof) : (j += 1) {
                    if (toks[j].kind == .ident) try names.append(self.alloc, src[toks[j].start..toks[j].end]);
                }
            }
            const stem = try std.mem.replaceOwned(u8, self.alloc, path, ".", "/");
            const msrc = self.readModule(try std.mem.concat(self.alloc, u8, &.{ stem, ".rux" })) orelse continue;
            var d: Diag = .{};
            const mtoks = lex.lex(self.alloc, msrc, &d) catch |e| switch (e) {
                error.Syntax => continue,
                else => return error.OutOfMemory,
            };
            const ext = try self.refinedUses(msrc, mtoks, depth + 1);
            var own: std.ArrayList(parse.Named) = .empty;
            const made = synth.apply(self.alloc, msrc, mtoks, &d) catch |e| switch (e) {
                error.Syntax => continue,
                else => return error.OutOfMemory,
            };
            _ = parse.parseWith(self.alloc, made.src, made.toks, &d, true, ext, &own) catch |e| switch (e) {
                error.Syntax => continue,
                else => return error.OutOfMemory,
            };
            const full = try std.mem.replaceOwned(u8, self.alloc, path, ".", "::");
            for (own.items) |t| {
                const r: parse.RefinedTy = .{ .ty = t.r.ty, .cond = try parse.qualified(self.alloc, t.r.cond, alias) };
                try out.append(self.alloc, .{ .name = try self.fmt("{s}::{s}", .{ alias, t.name }), .r = r });
                try out.append(self.alloc, .{ .name = try self.fmt("{s}::{s}", .{ full, t.name }), .r = r });
                for (names.items) |n| if (std.mem.eql(u8, n, t.name)) try out.append(self.alloc, .{ .name = t.name, .r = r });
            }
        }
        return out.items;
    }

    /// the unit of `use PATH` met in unit `from`: read, parsed and its own uses followed (depth first)
    fn useUnit(self: *Linker, from: *Unit, path: []const u8, at: Pos) Error!usize {
        if (self.parts.contains(path)) return self.failAt(from.rel, at, "this file is a part of a module; it is not used as a module:", path);
        if (self.find(path)) |i| {
            if (self.units.items[i].open) return self.failAt(from.rel, at, "modules use each other in a cycle, through:", path);
            return i;
        }
        const dot = std.mem.indexOfScalar(u8, path, '.').?;
        if (std.mem.indexOfScalar(u8, path[dot + 1 ..], '.') != null or std.mem.eql(u8, path[0..dot], "program"))
            return self.failAt(from.rel, at, "a module is named DIRECTORY.FILE, and the directory is not `program`:", path);
        const stem = try std.mem.replaceOwned(u8, self.alloc, path, ".", "/");
        const rel = try std.mem.concat(self.alloc, u8, &.{ stem, ".rux" });
        const src = self.readModule(rel) orelse {
            if (self.exists(try std.mem.concat(self.alloc, u8, &.{ stem, ".rxi" })))
                return self.failAt(from.rel, at, "a module is a `.rux` file, rename the `.rxi` file of this module to `.rux`:", path);
            return self.failAt(from.rel, at, "no file for this module in the directory of the program or in a `--lib` directory:", path);
        };
        var d: Diag = .{};
        const toks = lex.lex(self.alloc, src, &d) catch |e| switch (e) {
            error.Syntax => return self.failAt(rel, .{ .line = d.line, .col = d.col }, d.msg, d.detail),
            else => return error.OutOfMemory,
        };
        const ext = try self.refinedUses(src, toks, 0);
        const made = synth.apply(self.alloc, src, toks, &d) catch |e| switch (e) {
            error.Syntax => return self.failAt(rel, .{ .line = d.line, .col = d.col }, d.msg, d.detail),
            else => return error.OutOfMemory,
        };
        const file = parse.parseWith(self.alloc, made.src, made.toks, &d, true, ext, null) catch |e| switch (e) {
            error.Syntax => return self.failAt(rel, .{ .line = d.line, .col = d.col }, d.msg, d.detail),
            else => return error.OutOfMemory,
        };
        const u = try self.alloc.create(Unit);
        u.* = .{ .path = path, .rel = rel, .num = self.units.items.len, .file = file };
        try self.units.append(self.alloc, u);
        try self.visit(u);
        return u.num;
    }

    /// the parts of unit u: their items follow its own, in the order of the `part` lines (D-N42 to D-N45)
    fn readParts(self: *Linker, u: *Unit) Error!void {
        var items: std.ArrayList(ast.Item) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        var any = false;
        try items.appendSlice(self.alloc, u.file.items);
        for (u.file.items) |it| if (it.data == .part_) {
            any = true;
            const pt = it.data.part_;
            if (u.num == 0) return self.failAt(u.rel, it.pos, "only a module has parts, a program or a package has none:", "part");
            if (seen.contains(pt.path)) return self.failAt(u.rel, pt.path_pos, "the module names this part twice:", pt.path);
            try seen.put(self.alloc, pt.path, {});
            const stem = try std.mem.replaceOwned(u8, self.alloc, pt.path, ".", "/");
            const rel = try std.mem.concat(self.alloc, u8, &.{ stem, ".rux" });
            const src = self.readModule(rel) orelse return self.failAt(u.rel, pt.path_pos, "no file for this part in the directory of the program or in a `--lib` directory:", pt.path);
            var d: Diag = .{};
            const toks = lex.lex(self.alloc, src, &d) catch |e| switch (e) {
                error.Syntax => return self.failAt(rel, .{ .line = d.line, .col = d.col }, d.msg, d.detail),
                else => return error.OutOfMemory,
            };
            const file = parse.parseModule(self.alloc, src, toks, &d) catch |e| switch (e) {
                error.Syntax => return self.failAt(rel, .{ .line = d.line, .col = d.col }, d.msg, d.detail),
                else => return error.OutOfMemory,
            };
            const msg = "a part holds only fn, const, record, struct, enum, trait and impl, not:";
            for (file.items) |pi| {
                var x = pi;
                switch (pi.data) {
                    .fn_ => {
                        if (pi.data.fn_.kind == .entry) return self.failAt(rel, pi.pos, msg, "entry");
                        if (pi.data.fn_.exported) return self.failAt(rel, pi.pos, msg, "export");
                        x.data.fn_.file = rel;
                    },
                    .const_, .struct_, .enum_, .trait_, .impl_ => {},
                    .region => return self.failAt(rel, pi.pos, msg, "arena"),
                    .use_ => return self.failAt(rel, pi.pos, msg, "use"),
                    .part_ => return self.failAt(rel, pi.pos, msg, "part"),
                    .data => return self.failAt(rel, pi.pos, msg, "data"),
                    .extern_ => return self.failAt(rel, pi.pos, msg, "extern"),
                    .chan => return self.failAt(rel, pi.pos, msg, "chan"),
                    .cap => return self.failAt(rel, pi.pos, msg, "cap"),
                    else => return self.failAt(rel, pi.pos, msg, "this declaration"),
                }
                try items.append(self.alloc, x);
            }
            try self.parts.put(self.alloc, pt.path, {});
        };
        if (any) u.file.items = items.items;
    }

    fn visit(self: *Linker, u: *Unit) Error!void {
        try self.readParts(u);
        u.open = true;
        defer u.open = false;
        for (u.file.items) |it| {
            switch (it.data) {
                .use_ => |us| {
                    const t = try self.useUnit(u, us.path, us.path_pos);
                    const last = if (std.mem.lastIndexOfScalar(u8, us.path, '.')) |d| us.path[d + 1 ..] else us.path;
                    const key = us.alias orelse last;
                    if (u.aliases.get(key)) |o| if (o != t) return self.failAt(u.rel, us.path_pos, "this name has two meanings in this file, name one with `as` or remove it from the braces:", us.path);
                    try u.aliases.put(self.alloc, key, t);
                    try u.aliases.put(self.alloc, try std.mem.replaceOwned(u8, self.alloc, us.path, ".", "::"), t);
                    for (us.names) |n| try u.imports.put(self.alloc, n, t);
                },
                .cap, .module, .mem => if (u.num != 0) return self.failAt(u.rel, it.pos, "a module holds only use DIRECTORY.FILE, part DIRECTORY.FILE, const, region, chan, data, extern, record, enum, struct, trait, impl, fn, worker fn and coro fn, not:", if (it.data == .cap) "cap" else if (it.data == .mem) "mem" else "module"),
                else => {},
            }
        }
        if (u.num != 0) try self.order.append(self.alloc, u.num);
    }

    fn keeps(f: *const ast.Fn) bool {
        return f.kind != .plain or f.exported or f.imported;
    }

    /// the qualified names of the items of unit u
    fn nameItems(self: *Linker, u: *Unit) Error!void {
        const prefix = if (u.num == 0) "program::" else try self.fmt("{s}::", .{try std.mem.replaceOwned(u8, self.alloc, u.path, ".", "::")});
        for (u.file.items) |*it| {
            switch (it.data) {
                .fn_ => |*f| {
                    if (std.mem.lastIndexOf(u8, f.name, "::")) |d| if (u.aliases.contains(f.name[0..d]))
                        return self.failAt(u.rel, f.name_pos, "a file cannot declare a name inside a module that it uses:", f.name);
                    const q = if (u.num == 0 and keeps(f)) f.name else try self.fmt("{s}{s}", .{ prefix, f.name });
                    try u.names.put(self.alloc, f.name, .{ .q = q, .kind = .fn_, .private = f.private });
                },
                .const_ => |c| try u.names.put(self.alloc, c.name, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, c.name }), .kind = .const_ }),
                .extern_ => |x| try u.names.put(self.alloc, x.name, .{ .q = x.name, .kind = .extern_ }),
                .trait_ => |tr| for (tr.ops) |op| try u.names.put(self.alloc, op.name, .{ .q = op.name, .kind = .fn_ }),
                .region => |r| try u.names.put(self.alloc, r.name, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, r.name }), .kind = .region }),
                // a channel of a module is private to it, as a region (chore plan M1)
                .chan => |c| if (u.num != 0) try u.names.put(self.alloc, c.name, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, c.name }), .kind = .chan }),
                // a struct of a module has the name of its unit (rux writes `record m2_Point`); a generic one keeps its name
                .struct_ => |st| if (u.num != 0 and st.tparam == null) try u.names.put(self.alloc, st.name, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, st.name }), .kind = .type_ }),
                .enum_ => |en| {
                    for (en.members) |m| {
                        const n = try self.fmt("{s}_{s}", .{ en.name, m });
                        try u.names.put(self.alloc, n, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, n }), .kind = .const_ });
                    }
                    const n = try self.fmt("{s}_COUNT", .{en.name});
                    try u.names.put(self.alloc, n, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, n }), .kind = .const_ });
                    try u.names.put(self.alloc, en.name, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, en.name }), .kind = .const_ });
                },
                .data => |d| {
                    if (u.num == 0) {
                        for (d.entries) |en| try u.names.put(self.alloc, en.name, .{ .q = en.name, .kind = .key });
                    } else {
                        try u.names.put(self.alloc, d.name, .{ .q = self.seg0, .kind = .group });
                        for (d.entries) |en| try u.names.put(self.alloc, en.name, .{ .q = try self.fmt("m{d}_{s}", .{ u.num, en.name }), .kind = .key });
                    }
                },
                else => {},
            }
        }
    }

    const Scope = struct {
        names: std.ArrayList([]const u8) = .empty,
        fn has(s: *const Scope, n: []const u8) bool {
            for (s.names.items) |x| if (std.mem.eql(u8, x, n)) return true;
            return false;
        }
    };

    /// a key of a data block, `KEY.off` or `KEY.len` (or the string form with quotes): a module names its own keys
    /// (written m<U>_KEY), the program names none of a module's (D-N35, D-N36)
    fn dataKey(self: *Linker, u: *Unit, s: []const u8, at: Pos, quoted: bool) Error!?[]const u8 {
        const t = if (quoted) s[1 .. s.len - 1] else s;
        if (!(std.mem.endsWith(u8, t, ".off") or std.mem.endsWith(u8, t, ".len")) or std.mem.indexOf(u8, t, "::") != null) return null;
        const k = t[0 .. t.len - 4];
        const own = if (u.names.get(k)) |x| x.kind == .key else false;
        if (own) {
            const q = u.names.get(k).?.q;
            const out = try self.fmt("{s}{s}", .{ q, t[t.len - 4 ..] });
            return if (quoted) try self.fmt("\"{s}\"", .{out}) else out;
        }
        var other = false;
        for (self.units.items) |o| if (o != u) if (o.names.get(k)) |x| if (x.kind == .key) {
            other = true;
        };
        if (!other) return null;
        // rux refuses it where it writes the operand (put_op, md_verb), after the checks of the call that takes it:
        // a mark that the lowering turns into the error, or (--no-check) into the key as written
        const res = s;
        return try self.fmt("\x01{d}:{d}:{d}\x02{s}\x03{s}\x04", .{ at.line, at.col, @as(u8, if (u.num == 0) 0 else 1), s, res });
    }

    /// a private function or a channel of another module is refused where it is named
    fn shown(self: *Linker, u: *Unit, x: Name, s: []const u8, at: Pos) Error!void {
        if (x.kind == .chan) return self.failAt(u.rel, at, "a channel belongs to its module, use a function of the module to reach:", s);
        if (x.private) return self.failAt(u.rel, at, "this function is private to its module:", s);
    }

    fn resolve(self: *Linker, u: *Unit, sc: *const Scope, s: []const u8, at: Pos) Error![]const u8 {
        if (try self.dataKey(u, s, at, false)) |k| return k;
        if (u.num != 0) if (u.names.get(s)) |x| if (x.kind == .group) return x.q;
        if (std.mem.lastIndexOf(u8, s, "::")) |d| {
            const q = s[0..d];
            const n = s[d + 2 ..];
            if (u.aliases.get(q)) |t| {
                // `m::E.x`: a member of an enum of the module (the parser rewrites `E.x` only for its own enums)
                const n2 = if (std.mem.indexOfScalar(u8, n, '.')) |dd| try self.fmt("{s}_{s}", .{ n[0..dd], n[dd + 1 ..] }) else n;
                const x = self.units.items[t].names.get(n) orelse self.units.items[t].names.get(n2) orelse return self.failAt(u.rel, at, "the module has no item with this name:", s);
                if (x.kind == .region) return self.failAt(u.rel, at, "a region belongs to its module, use a function of the module to reach:", s);
                if (x.kind == .extern_) return self.failAt(u.rel, at, "the library functions of a module are private to it:", s);
                try self.shown(u, x, s, at);
                return x.q;
            }
            // a function declared with a namespace (`fn ns::f`), in this file or in a namespace listed in `{ }`
            if (u.names.get(s)) |x| return x.q;
            const first = s[0..std.mem.indexOf(u8, s, "::").?];
            if (u.imports.get(first)) |t| if (self.units.items[t].names.get(s)) |x| {
                try self.shown(u, x, s, at);
                return x.q;
            };
            return s;
        }
        if (sc.has(s)) {
            if (u.names.get(s)) |x| if (x.kind == .fn_) try self.spelled.append(self.alloc, x.q);
            return s;
        }
        if (u.names.get(s)) |x| return x.q;
        // `R.f`: a field path of a region of a generic struct
        if (std.mem.indexOfScalar(u8, s, '.')) |d| if (!sc.has(s[0..d])) if (u.names.get(s[0..d])) |x| if (x.kind == .region)
            return self.fmt("{s}{s}", .{ x.q, s[d..] });
        if (u.imports.get(s)) |t| {
            if (self.units.items[t].names.get(s)) |x| return x.q;
        }
        if (u.num != 0) if (self.units.items[0].names.get(s)) |x| if (x.kind == .fn_)
            return self.failAt(u.rel, at, "a module sees only its own names and those of the modules it uses, not this function of the program:", s);
        return s;
    }

    /// the name of a type in unit u: a struct of a module by its qualified name; `G<A>` resolves A
    fn typeName(self: *Linker, u: *Unit, s: []const u8) Error![]const u8 {
        if (std.mem.indexOfScalar(u8, s, '<')) |lt| {
            if (s[s.len - 1] != '>') return s;
            const a = try self.typeName(u, s[lt + 1 .. s.len - 1]);
            return self.fmt("{s}<{s}>", .{ s[0..lt], a });
        }
        if (u.names.get(s)) |x| if (x.kind == .type_) return x.q;
        if (u.imports.get(s)) |t| if (self.units.items[t].names.get(s)) |x| if (x.kind == .type_) return x.q;
        if (std.mem.lastIndexOf(u8, s, "::")) |d| if (u.aliases.get(s[0..d])) |t| if (self.units.items[t].names.get(s[d + 2 ..])) |x| if (x.kind == .type_) return x.q;
        return s;
    }

    fn expr(self: *Linker, u: *Unit, sc: *Scope, e: *ast.Expr) Error!void {
        switch (e.data) {
            .int, .float => {},
            .str => |*t| if (t.len >= 2) {
                if (try self.dataKey(u, t.*, e.pos, true)) |k| {
                    t.* = k;
                } else {
                    // the string form of a name: "LIMIT", "m::LIMIT", "Color.green"
                    var inner = t.*[1 .. t.len - 1];
                    if (std.mem.indexOfScalar(u8, inner, '.')) |d| if (std.mem.indexOf(u8, inner, "::") == null) {
                        const cand = try self.fmt("{s}_{s}", .{ inner[0..d], inner[d + 1 ..] });
                        if (u.names.get(cand) != null) inner = cand;
                    };
                    const r = try self.resolve(u, sc, inner, e.pos);
                    t.* = try self.fmt("\"{s}\"", .{r});
                }
            },
            .name => |*s| s.* = try self.resolve(u, sc, s.*, e.pos),
            .unary => |x| try self.expr(u, sc, x.a),
            .binary => |x| {
                try self.expr(u, sc, x.a);
                try self.expr(u, sc, x.b);
            },
            .call => |*c| {
                const before = c.name;
                c.name = try self.resolve(u, sc, c.name, c.name_pos);
                if (c.name.ptr != before.ptr) c.written = before;
                for (c.args) |a| try self.expr(u, sc, a);
            },
            .index => |*ix| {
                ix.base = try self.resolve(u, sc, ix.base, ix.base_pos);
                try self.expr(u, sc, ix.idx);
                if (ix.elem) |x| try self.expr(u, sc, x);
            },
            .call_table => |*c| {
                c.table = try self.resolve(u, sc, c.table, e.pos);
                try self.expr(u, sc, c.idx);
                for (c.args) |a| try self.expr(u, sc, a);
            },
            .value_if => |v| {
                try self.expr(u, sc, v.cond);
                try self.expr(u, sc, v.a);
                try self.expr(u, sc, v.b);
            },
            .forall => |fa| {
                try self.expr(u, sc, fa.hi);
                const n = sc.names.items.len;
                try sc.names.append(self.alloc, fa.var_);
                try self.expr(u, sc, fa.body);
                sc.names.shrinkRetainingCapacity(n);
            },
            .rec_lit => |*r| {
                r.name = try self.typeName(u, r.name);
                for (r.fields) |f| try self.expr(u, sc, f.value);
            },
            .arr_lit => |a| for (a.elems) |x| try self.expr(u, sc, x),
        }
    }

    fn block(self: *Linker, u: *Unit, sc: *Scope, list: []ast.Stmt) Error!void {
        const n = sc.names.items.len;
        defer sc.names.shrinkRetainingCapacity(n);
        for (list) |*s| try self.stmt(u, sc, s);
    }

    fn stmt(self: *Linker, u: *Unit, sc: *Scope, s: *ast.Stmt) Error!void {
        switch (s.data) {
            .let => |*l| {
                if (l.rec) |r| l.rec = try self.typeName(u, r);
                try self.expr(u, sc, l.init);
                try sc.names.append(self.alloc, l.name);
            },
            .var_ => |v| {
                if (v.init) |i| try self.expr(u, sc, i);
                try sc.names.append(self.alloc, v.name);
            },
            .assign => |a| {
                try self.expr(u, sc, a.lhs);
                try self.expr(u, sc, a.rhs);
            },
            .if_ => |i| {
                try self.expr(u, sc, i.cond);
                try self.block(u, sc, i.then);
                if (i.els) |e| try self.block(u, sc, e);
            },
            .while_ => |w| {
                try self.expr(u, sc, w.cond);
                if (w.inv) |x| try self.expr(u, sc, x);
                try self.block(u, sc, w.body);
            },
            .loop => |l| {
                if (l.inv) |x| try self.expr(u, sc, x);
                try self.block(u, sc, l.body);
            },
            .break_ => |b| if (b.cond) |c| try self.expr(u, sc, c),
            .continue_ => |b| if (b.cond) |c| try self.expr(u, sc, c),
            .ret => |r| if (r) |e| try self.expr(u, sc, e),
            .expr => |e| try self.expr(u, sc, e),
            .switch_ => |sw| {
                try self.expr(u, sc, sw.value);
                for (sw.arms) |*a| {
                    try self.expr(u, sc, a.value);
                    try self.block(u, sc, a.body);
                }
                if (sw.els) |e| try self.block(u, sc, e);
            },
            .lease => |*l| {
                l.name = try self.resolve(u, sc, l.name, l.name_pos);
                try self.block(u, sc, l.body);
            },
        }
    }

    fn rewrite(self: *Linker, u: *Unit) Error!void {
        for (u.file.items) |it| if (it.data == .use_) {
            const us = it.data.use_;
            for (us.names, 0..) |n, i| if (self.units.items[u.imports.get(n).?].names.get(n)) |x| try self.shown(u, x, n, us.name_pos[i]);
        };
        var empty: Scope = .{};
        for (u.file.items) |*it| {
            switch (it.data) {
.fn_ => |*f| {
                    f.name = u.names.get(f.name).?.q;
                    f.unit = u.num;
                    for (f.params) |*p| {
                        if (p.rec) |r| p.rec = try self.typeName(u, r);
                        if (p.gs != null) p.gs_arg = try self.typeName(u, p.gs_arg);
                    }
                    if (f.ret_rec) |r| f.ret_rec = try self.typeName(u, r);
                    if (f.file.len == 0) f.file = if (u.num == 0) "" else u.rel;
                    var sc: Scope = .{};
                    for (f.params) |p| try sc.names.append(self.alloc, p.name);
                    for (f.requires) |c| try self.expr(u, &sc, c);
                    try sc.names.append(self.alloc, "result");
                    for (f.ensures) |c| try self.expr(u, &sc, c);
                    _ = sc.names.pop();
                    self.spelled = .empty;
                    try self.block(u, &sc, f.body);
                    f.spelled = self.spelled.items;
                },
                .enum_ => |*en| en.name = u.names.get(en.name).?.q,
                .struct_ => |*st| {
                    st.rec_name = try self.fmt("m{d}_{s}", .{ u.num, st.name });
                    st.unit = u.num;
                    for (st.fields) |*f| f.ty = try self.typeName(u, f.ty);
                    if (u.names.get(st.name)) |x| if (x.kind == .type_) {
                        st.name = x.q;
                    };
                },
                .mem => |x| try self.expr(u, &empty, x),
                .const_ => |*c| {
                    c.name = u.names.get(c.name).?.q;
                    try self.expr(u, &empty, c.value);
                },
                .chan => |*c| if (u.names.get(c.name)) |x| {
                    if (x.kind == .chan) c.name = x.q;
                },
                .region => |*r| {
                    r.name = u.names.get(r.name).?.q;
                    if (r.struct_ty) |t| r.struct_ty = try self.typeName(u, t);
                    if (r.gs != null) r.gs_arg = try self.typeName(u, r.gs_arg);
                    if (r.slot) |x| try self.expr(u, &empty, x);
                    try self.expr(u, &empty, r.lo);
                    if (r.hi != r.lo) try self.expr(u, &empty, r.hi);
                },
                .impl_ => |*im| {
                    const ps = try self.alloc.alloc(ast.ImplPair, im.pairs.len);
                    for (im.pairs, 0..) |pr, i| {
                        ps[i] = pr;
                        ps[i].func = try self.resolve(u, &empty, pr.func, pr.func_pos);
                    }
                    im.pairs = ps;
                },
                .trait_ => |*tr| for (tr.ops) |*op| {
                    var sc: Scope = .{};
                    for (op.params) |p| try sc.names.append(self.alloc, p.name);
                    for (op.requires) |c| try self.expr(u, &sc, c);
                    try sc.names.append(self.alloc, "result");
                    for (op.ensures) |c| try self.expr(u, &sc, c);
                },
                .fntable => |*ft| {
                    const m = try self.alloc.alloc([]const u8, ft.members.len);
                    for (ft.members, 0..) |x, i| m[i] = try self.resolve(u, &empty, x, ft.member_pos[i]);
                    ft.members = m;
                },
                else => {},
            }
        }
    }

    /// a data block of module u with its keys written m<U>_KEY
    fn renameData(self: *Linker, it: ast.Item, num: usize) ast.Item {
        var out = it;
        const d = it.data.data;
        const ents = self.alloc.alloc(ast.DataEntry, d.entries.len) catch return it;
        for (d.entries, 0..) |en, i| {
            ents[i] = en;
            ents[i].name = self.fmt("m{d}_{s}", .{ num, en.name }) catch en.name;
        }
        // the text between the braces, each key line renamed
        var buf: std.ArrayList(u8) = .empty;
        const inner = std.mem.trim(u8, d.raw, "{}");
        var it2 = std.mem.splitScalar(u8, inner, '\n');
        while (it2.next()) |line| {
            const t = std.mem.trimStart(u8, line, " \t");
            if (t.len == 0) continue;
            buf.appendSlice(self.alloc, line[0 .. line.len - t.len]) catch {};
            if ((t[0] >= 'A' and t[0] <= 'Z') or (t[0] >= 'a' and t[0] <= 'z') or t[0] == '_') {
                buf.print(self.alloc, "m{d}_", .{num}) catch {};
            }
            buf.appendSlice(self.alloc, t) catch {};
            buf.append(self.alloc, '\n') catch {};
        }
        out.data = .{ .data = .{ .name = d.name, .entries = ents, .raw = buf.items } };
        return out;
    }

    /// segment 0: the first block of the program (if any), then each block of the modules, a blank line between them
    fn mergeData(self: *Linker, first: ?ast.Item, mods: []const ast.Item) Error!ast.Item {
        var buf: std.ArrayList(u8) = .empty;
        var ents: std.ArrayList(ast.DataEntry) = .empty;
        try buf.appendSlice(self.alloc, "{\n");
        var n: usize = 0;
        var base = mods[0];
        if (first) |f| {
            base = f;
            const inner = std.mem.trim(u8, f.data.data.raw, "{}");
            try buf.appendSlice(self.alloc, std.mem.trimStart(u8, inner, "\n"));
            if (buf.items[buf.items.len - 1] != '\n') try buf.append(self.alloc, '\n');
            try ents.appendSlice(self.alloc, f.data.data.entries);
            n += 1;
        }
        for (mods) |m| {
            if (n > 0) try buf.append(self.alloc, '\n');
            try buf.appendSlice(self.alloc, m.data.data.raw);
            try ents.appendSlice(self.alloc, m.data.data.entries);
            n += 1;
        }
        try buf.append(self.alloc, '}');
        var out = base;
        out.data = .{ .data = .{ .name = self.seg0, .entries = ents.items, .raw = buf.items } };
        return out;
    }

    /// one library function, one shape (D-N40): a second extern of the same name joins the first when it matches
    fn sameExtern(self: *Linker, have: []const ast.Item, it: ast.Item, rel: []const u8) Error!bool {
        if (it.data != .extern_) return false;
        const x = it.data.extern_;
        for (have) |o| if (o.data == .extern_ and std.mem.eql(u8, o.data.extern_.name, x.name)) {
            const y = o.data.extern_;
            var same = std.mem.eql(u8, y.lib, x.lib) and y.ret == x.ret and y.params.len == x.params.len;
            if (same) for (x.params, 0..) |pp, i| {
                if (!std.mem.eql(u8, pp, y.params[i])) same = false;
            };
            if (!same) return self.failAt(rel, x.name_pos, "another file declares this library function with other parameters or another result:", x.name);
            return true;
        };
        return false;
    }

    /// the program and its modules as one file
    pub fn link(self: *Linker, prog: ast.File) Error!ast.File {
        const prog_unit = try self.alloc.create(Unit);
        prog_unit.* = .{ .path = "", .rel = self.prog_name, .num = 0, .file = prog };
        try self.units.append(self.alloc, prog_unit);
        try self.visit(prog_unit);
        for (prog.items) |it| if (it.data == .data) {
            self.seg0 = it.data.data.name;
            break;
        };
        if (self.seg0.len == 0) for (self.order.items) |i| {
            for (self.units.items[i].file.items) |it| if (it.data == .data) {
                self.seg0 = it.data.data.name;
                break;
            };
            if (self.seg0.len > 0) break;
        };
        for (self.units.items) |u| try self.nameItems(u);
        for (self.units.items) |u| try self.rewrite(u);
        var items: std.ArrayList(ast.Item) = .empty;
        var sized = prog.sized;
        // the data blocks of the modules join segment 0: the first block of the program, or the first of a module
        var mdata: std.ArrayList(ast.Item) = .empty;
        for (self.order.items) |i| {
            for (self.units.items[i].file.items) |it| if (it.data == .data) try mdata.append(self.alloc, self.renameData(it, self.units.items[i].num));
        }
        var seg0_done = false;
        for (self.order.items) |i| {
            const u = self.units.items[i];
            sized = sized or u.file.sized;
            for (u.file.items) |it| if (it.data != .use_ and it.data != .data and it.data != .part_) {
                if (try self.sameExtern(items.items, it, u.rel)) continue;
                try items.append(self.alloc, it);
            };
        }
        var prog_has = false;
        for (prog.items) |it| if (it.data == .data) {
            prog_has = true;
        };
        if (!prog_has and mdata.items.len > 0) {
            try items.append(self.alloc, try self.mergeData(null, mdata.items));
            seg0_done = true;
        }
        for (prog.items) |it| {
            if (it.data == .use_) continue;
            if (try self.sameExtern(items.items, it, self.prog_name)) continue;
            if (it.data == .data and !seg0_done and mdata.items.len > 0) {
                try items.append(self.alloc, try self.mergeData(it, mdata.items));
                seg0_done = true;
                continue;
            }
            try items.append(self.alloc, it);
        }
        // a region of a module gets the highest slot (63 down) that no region declares
        var used: [64]bool = @splat(false);
        for (items.items) |it| if (it.data == .region) if (it.data.region.slot) |x| if (x.data == .int) {
            const v = std.fmt.parseInt(i64, x.data.int, 0) catch -1;
            if (v >= 0 and v < 64) used[@intCast(v)] = true;
        };
        // a struct that holds a struct with a type argument, at any depth, is bound: its regions take no slot (D-D66)
        var bound: std.StringHashMapUnmanaged(void) = .empty;
        var more = true;
        while (more) {
            more = false;
            for (items.items) |it| if (it.data == .struct_ and it.data.struct_.tparam == null and !bound.contains(it.data.struct_.name)) {
                for (it.data.struct_.fields) |f| if (std.mem.indexOfScalar(u8, f.ty, '<') != null or bound.contains(f.ty)) {
                    try bound.put(self.alloc, it.data.struct_.name, {});
                    more = true;
                    break;
                };
            };
        }
        for (items.items) |*it| if (it.data == .region and it.data.region.slot == null and it.data.region.gs == null and !(it.data.region.struct_ty != null and bound.contains(it.data.region.struct_ty.?))) {
            var s: usize = 64;
            while (s > 0) {
                s -= 1;
                if (!used[s]) break;
            }
            used[s] = true;
            const e = try self.alloc.create(ast.Expr);
            e.* = .{ .pos = it.pos, .data = .{ .int = try self.fmt("{d}", .{s}) } };
            it.data.region.slot = e;
        };
        return .{ .items = items.items, .first_name = prog.first_name, .sized = sized, .first = if (prog.items.len > 0) prog.items[0].pos else .{ .line = 1, .col = 1 } };
    }
};

pub fn hasUse(f: ast.File) bool {
    for (f.items) |it| if (it.data == .use_) return true;
    return false;
}

fn callsIn(e: *const ast.Expr, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
    switch (e.data) {
        .int, .float, .str => {},
        .name => |s| try out.append(alloc, s),
        .unary => |x| try callsIn(x.a, out, alloc),
        .binary => |x| {
            try callsIn(x.a, out, alloc);
            try callsIn(x.b, out, alloc);
        },
        .call => |c| {
            try out.append(alloc, c.name);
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

fn callsInBlock(list: []const ast.Stmt, out: *std.ArrayList([]const u8), alloc: std.mem.Allocator) Error!void {
    for (list) |s| switch (s.data) {
        .let => |l| try callsIn(l.init, out, alloc),
        .var_ => |v| if (v.init) |i| try callsIn(i, out, alloc),
        .assign => |a| {
            try callsIn(a.lhs, out, alloc);
            try callsIn(a.rhs, out, alloc);
        },
        .if_ => |i| {
            try callsIn(i.cond, out, alloc);
            try callsInBlock(i.then, out, alloc);
            if (i.els) |e| try callsInBlock(e, out, alloc);
        },
        .while_ => |w| {
            try callsIn(w.cond, out, alloc);
            if (w.inv) |x| try callsIn(x, out, alloc);
            try callsInBlock(w.body, out, alloc);
        },
        .loop => |l| {
            if (l.inv) |x| try callsIn(x, out, alloc);
            try callsInBlock(l.body, out, alloc);
        },
        .break_ => |b| if (b.cond) |c| try callsIn(c, out, alloc),
        .continue_ => |b| if (b.cond) |c| try callsIn(c, out, alloc),
        .ret => |r| if (r) |e| try callsIn(e, out, alloc),
        .expr => |e| try callsIn(e, out, alloc),
        .switch_ => |sw| {
            try callsIn(sw.value, out, alloc);
            for (sw.arms) |a| try callsInBlock(a.body, out, alloc);
            if (sw.els) |e| try callsInBlock(e, out, alloc);
        },
        .lease => |l| try callsInBlock(l.body, out, alloc),
    };
}

/// the file with the module functions that no function of the program reaches marked dead
pub fn prune(alloc: std.mem.Allocator, f: ast.File) Error!ast.File {
    var index: std.StringHashMapUnmanaged(usize) = .empty;
    for (f.items, 0..) |it, i| if (it.data == .fn_) try index.put(alloc, it.data.fn_.name, i);
    const live = try alloc.alloc(bool, f.items.len);
    @memset(live, false);
    var work: std.ArrayList(usize) = .empty;
    for (f.items, 0..) |it, i| {
        switch (it.data) {
            .fn_ => |fun| if (fun.unit == 0) {
                live[i] = true;
                try work.append(alloc, i);
            },
            .fntable => |ft| for (ft.members) |m| if (index.get(m)) |j| if (!live[j]) {
                live[j] = true;
                try work.append(alloc, j);
            },
            .impl_ => |im| {
                live[i] = true;
                for (im.pairs) |pr| if (index.get(pr.func)) |j| if (!live[j]) {
                    live[j] = true;
                    try work.append(alloc, j);
                };
            },
            else => live[i] = true,
        }
    }
    while (work.pop()) |i| {
        const fun = f.items[i].data.fn_;
        var names: std.ArrayList([]const u8) = .empty;
        for (fun.requires) |c| try callsIn(c, &names, alloc);
        for (fun.ensures) |c| try callsIn(c, &names, alloc);
        try callsInBlock(fun.body, &names, alloc);
        try names.appendSlice(alloc, fun.spelled);
        for (names.items) |n| if (index.get(n)) |j| if (!live[j]) {
            live[j] = true;
            try work.append(alloc, j);
        };
    }
    const items = try alloc.dupe(ast.Item, f.items);
    for (items, 0..) |*it, i| if (it.data == .fn_ and !live[i]) {
        it.data.fn_.dead = true;
    };
    return .{ .items = items, .first_name = f.first_name, .sized = f.sized, .first = f.first };
}
