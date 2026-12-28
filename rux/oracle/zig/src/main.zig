const std = @import("std");
const Io = std.Io;
const lex = @import("lex.zig");
const parse = @import("parse.zig");
const dump = @import("dump.zig");
const lower = @import("lower.zig");
const mods = @import("mods.zig");
const synth = @import("synth.zig");
const ast = @import("ast.zig");

pub const src_cap: usize = 64 * 1024 * 1024;

fn readAll(alloc: std.mem.Allocator, io: Io) ![]u8 {
    var buf: [65536]u8 = undefined;
    var rd: Io.File.Reader = .init(.stdin(), io, &buf);
    var list: std.ArrayList(u8) = .empty;
    var chunk: [65536]u8 = undefined;
    while (true) {
        const n = try rd.interface.readSliceShort(&chunk);
        if (n == 0) break;
        if (list.items.len + n > src_cap) return error.TooLarge;
        try list.appendSlice(alloc, chunk[0..n]);
    }
    return list.items;
}

fn report(io: Io, name0: []const u8, d: lex.Diag) void {
    _ = io;
    const name = if (d.file.len > 0) d.file else name0;
    if (d.detail.len > 0) {
        std.debug.print("{s}:{d}:{d}: {s} `{s}`\n", .{ name, d.line, d.col, d.msg, d.detail });
    } else {
        std.debug.print("{s}:{d}:{d}: {s}\n", .{ name, d.line, d.col, d.msg });
    }
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);
    if (args.len < 2) {
        std.debug.print("usage: rux-zig NAME [--tokens|--ast|--no-check|--target=any] < x.rux\n", .{});
        return 1;
    }
    const name = args[1];
    var mode: enum { lower, tokens, ast } = .lower;
    var opts: lower.Options = .{};
    var libs: std.ArrayList([]const u8) = .empty;
    for (args[2..]) |a| {
        if (std.mem.eql(u8, a, "--tokens")) mode = .tokens else if (std.mem.eql(u8, a, "--ast")) mode = .ast else if (std.mem.eql(u8, a, "--no-check")) opts.check = false else if (std.mem.eql(u8, a, "--target=any")) opts.target_any = true else if (std.mem.eql(u8, a, "--proved")) opts.proved = true else if (std.mem.startsWith(u8, a, "--lib=")) try libs.append(alloc, a[6..]);
    }
    const src = readAll(alloc, io) catch {
        std.debug.print("{s}:1:1: program too large\n", .{name});
        return 1;
    };
    var d: lex.Diag = .{};
    const toks = lex.lex(alloc, src, &d) catch |e| switch (e) {
        error.Syntax => {
            report(io, name, d);
            return 1;
        },
        else => return e,
    };
    var out_buf: [65536]u8 = undefined;
    var w: Io.File.Writer = .init(.stdout(), io, &out_buf);
    if (mode == .tokens) {
        try lex.dump(&w.interface, src, toks);
        try w.interface.flush();
        return 0;
    }
    const made = synth.apply(alloc, src, toks, &d) catch |e| switch (e) {
        error.Syntax => {
            report(io, name, d);
            return 1;
        },
        else => return e,
    };
    var pre: mods.Linker = .{ .alloc = alloc, .io = io, .diag = &d, .prog_name = name, .prog_dir = std.fs.path.dirname(name) orelse ".", .libs = libs.items };
    const ext = try pre.refinedUses(src, toks, 0);
    var file = parse.parseWith(alloc, made.src, made.toks, &d, false, ext, null) catch |e| switch (e) {
        error.Syntax => {
            report(io, name, d);
            return 1;
        },
        else => return e,
    };
    if (mods.hasUse(file)) {
        var lk: mods.Linker = .{ .alloc = alloc, .io = io, .diag = &d, .prog_name = name, .prog_dir = std.fs.path.dirname(name) orelse ".", .libs = libs.items };
        file = lk.link(file) catch |e| switch (e) {
            error.Syntax => {
                report(io, name, d);
                return 1;
            },
            else => return e,
        };
    }
    if (mode == .ast) {
        try dump.dump(&w.interface, file);
        try w.interface.flush();
        return 0;
    }
    file = try mods.prune(alloc, file);
    var warn: ?ast.Pos = null;
    var warn_line: ?[]const u8 = null;
    const out = lower.lower(alloc, file, name, opts, &d, &warn, &warn_line) catch |e| switch (e) {
        error.Syntax => {
            report(io, name, d);
            return 1;
        },
        else => return e,
    };
    // a typed hole is refused after all other checks
    if (made.hole) |h| {
        report(io, name, .{ .line = h.line, .col = h.col, .msg = "this hole is not filled:", .detail = h.note });
        return 1;
    }
    if (warn_line) |wl| std.debug.print("{s}\n", .{wl});
    if (warn) |wp| std.debug.print("{s}:{d}:{d}: warning: the declared `cap` is wider than the program needs; `cap auto` computes the minimum\n", .{ name, wp.line, wp.col });
    try w.interface.writeAll(out);
    try w.interface.flush();
    return 0;
}
