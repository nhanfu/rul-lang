const std = @import("std");
const ast = @import("ast.zig");
const W = std.Io.Writer;

fn tyName(t: ast.Ty) []const u8 {
    return t.wire();
}

fn expr(w: *W, e: *const ast.Expr) W.Error!void {
    switch (e.data) {
        .int, .float, .name => |s| try w.writeAll(s),
        .str => |s| try w.print("(call {s})", .{s}),
        .unary => |u| {
            try w.print("({c} ", .{u.op});
            try expr(w, u.a);
            try w.writeAll(")");
        },
        .binary => |b| {
            try w.print("({s} ", .{if (e.sr == 4) "" else b.op});
            try expr(w, b.a);
            try w.writeAll(" ");
            try expr(w, b.b);
            try w.writeAll(")");
        },
        .call => |c| {
            try w.print("(call {s}", .{c.name});
            for (c.args) |a| {
                try w.writeAll(" ");
                try expr(w, a);
            }
            try w.writeAll(")");
        },
        .index => |i| {
            try w.print("(index {s} ", .{i.base});
            try expr(w, i.idx);
            try w.writeAll(")");
        },
        .call_table => |c| {
            try w.print("(call {s}", .{c.table});
            for (c.args) |a| {
                try w.writeAll(" ");
                try expr(w, a);
            }
            try w.writeAll(")");
        },
        .forall => try w.writeAll("(forall)"),
        .rec_lit => |r| try w.print("(rec {s})", .{r.name}),
        .arr_lit => try w.writeAll("(arr)"),
        .value_if => |v| {
            try w.writeAll("(call if ");
            try expr(w, v.cond);
            try w.writeAll(")");
        },
    }
}

fn indent(w: *W, n: usize) W.Error!void {
    var i: usize = 0;
    while (i < n) : (i += 1) try w.writeAll("  ");
}

fn stmts(w: *W, list: []const ast.Stmt, lvl: usize, first: []const u8) W.Error!void {
    for (list) |s| {
        try indent(w, lvl);
        switch (s.data) {
            .let => |l| {
                try w.print("let {s} ", .{l.name});
                try expr(w, l.init);
            },
            .var_ => |v| {
                try w.print("var {s} ", .{v.name});
                if (v.init) |i| try expr(w, i) else try w.print("(call {s})", .{first});
            },
            .assign => |a| {
                try w.print("assign {s} ", .{a.op});
                try expr(w, a.lhs);
                try w.writeAll(" ");
                try expr(w, a.rhs);
            },
            .if_ => |i| {
                try w.writeAll("if ");
                try expr(w, i.cond);
                try w.writeAll("\n");
                try stmts(w, i.then, lvl + 1, first);
                if (i.els) |e| {
                    try indent(w, lvl);
                    try w.writeAll("else\n");
                    try stmts(w, e, lvl + 1, first);
                }
                continue;
            },
            .while_ => |l| {
                try w.writeAll("while ");
                try expr(w, l.cond);
                if (l.bound) |b| try w.print(" @bound({d})", .{b});
                try w.writeAll("\n");
                try stmts(w, l.body, lvl + 1, first);
                continue;
            },
            .loop => |l| {
                try w.writeAll("loop");
                if (l.bound) |b| try w.print(" @bound({d})", .{b});
                try w.writeAll("\n");
                try stmts(w, l.body, lvl + 1, first);
                continue;
            },
            .break_ => try w.writeAll("break"),
            .continue_ => try w.writeAll("continue"),
            .ret => |r| {
                try w.writeAll("return");
                if (r) |e| {
                    try w.writeAll(" ");
                    try expr(w, e);
                }
            },
            .expr => |e| {
                try w.writeAll("expr ");
                try expr(w, e);
            },
            .switch_ => |sw| {
                try w.writeAll("expr ");
                try expr(w, sw.value);
            },
            .lease => try w.print("expr (call {s})", .{first}),
        }
        try w.writeAll("\n");
    }
}

pub fn dump(w: *W, file: ast.File) W.Error!void {
    for (file.items) |it| {
        switch (it.data) {
            .module => |m| try w.print("module {s}\n", .{m}),
            .use_, .part_, .type_ => {},
            .cap => |c| {
                try w.writeAll("cap ");
                for (c.names, 0..) |n, i| {
                    if (i > 0) try w.writeAll("|");
                    try w.writeAll(n);
                }
                try w.writeAll("\n");
            },
            .default => try w.writeAll("fn default()\n"),
            .mem => {},
            .const_ => |c| {
                try w.print("const {s} ", .{c.name});
                try expr(w, c.value);
                try w.writeAll("\n");
            },
            .record => |r| try w.print("record {s}\n", .{r.name}),
            .enum_ => |r| try w.print("enum {s}\n", .{r.name}),
            .data => |r| try w.print("data {s}\n", .{r.name}),
            .region => |r| {
                try w.print("region {s} {s} slot ", .{ r.name, tyName(r.ty) });
                if (r.slot) |sl| try expr(w, sl) else try w.writeAll("-1");
                try w.writeAll(" lo ");
                try expr(w, r.lo);
                try w.writeAll(" hi ");
                try expr(w, r.hi);
                switch (r.io) {
                    .plain => {},
                    .input => try w.writeAll(" input"),
                    .output => try w.writeAll(" output"),
                }
                try w.writeAll("\n");
            },
            .struct_ => |r| try w.print("record {s}\n", .{r.name}),
            .arena => |r| try w.print("fn {s}()\n", .{r.name}),
            .chan => |r| try w.print("fn {s}()\n", .{r.name}),
            .extern_ => |r| try w.print("fn {s}()\n", .{r.name}),
            .fntable => |r| try w.print("fn {s}()\n", .{r.name}),
            .trait_ => |r| try w.print("trait {s}\n", .{r.name}),
            .impl_ => |r| try w.print("impl {s}\n", .{r.trait}),
            .fn_ => |f| {
                if (f.imported) {
                    try w.print("fn {s}()\n", .{f.name});
                    continue;
                }
                try w.writeAll("fn ");
                if (f.exported) try w.writeAll("export ") else if (f.kind == .entry) try w.writeAll("entry ");
                try w.print("{s}(", .{f.name});
                for (f.params, 0..) |p, i| {
                    if (i > 0) try w.writeAll(", ");
                    try w.print("{s}: {s}", .{ p.name, tyName(p.ty) });
                }
                try w.writeAll(")");
                if (f.ret != .void) try w.print(" -> {s}", .{tyName(f.ret)});
                try w.writeAll("\n");
                try stmts(w, f.body, 1, file.first_name);
            },
        }
    }
}
