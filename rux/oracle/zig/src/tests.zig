const std = @import("std");
const lex = @import("lex.zig");
const parse = @import("parse.zig");
const dump = @import("dump.zig");
const lower = @import("lower.zig");
const ast = @import("ast.zig");

const Result = struct { ok: bool, text: []const u8, line: u32 = 0, col: u32 = 0 };

fn compile(arena: std.mem.Allocator, src: []const u8, opts: lower.Options) !Result {
    var d: lex.Diag = .{};
    const toks = lex.lex(arena, src, &d) catch return .{ .ok = false, .text = d.msg, .line = d.line, .col = d.col };
    const file = parse.parse(arena, src, toks, &d) catch return .{ .ok = false, .text = d.msg, .line = d.line, .col = d.col };
    var warn: ?ast.Pos = null;
    var wl: ?[]const u8 = null;
    const out = lower.lower(arena, file, "t.rux", opts, &d, &warn, &wl) catch return .{ .ok = false, .text = d.msg, .line = d.line, .col = d.col };
    return .{ .ok = true, .text = out };
}

fn expectLine(text: []const u8, line: []const u8) !void {
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| if (std.mem.eql(u8, l, line)) return;
    std.debug.print("missing line: {s}\n--- output ---\n{s}\n", .{ line, text });
    return error.MissingLine;
}

fn expectFails(src: []const u8, opts: lower.Options, line: u32, col: u32, msg: []const u8) !void {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const r = try compile(arena_state.allocator(), src, opts);
    try std.testing.expect(!r.ok);
    try std.testing.expectEqual(line, r.line);
    try std.testing.expectEqual(col, r.col);
    try std.testing.expectEqualStrings(msg, r.text);
}

fn lowered(arena: std.mem.Allocator, src: []const u8) ![]const u8 {
    const r = try compile(arena, src, .{});
    if (!r.ok) {
        std.debug.print("unexpected error {d}:{d}: {s}\n", .{ r.line, r.col, r.text });
        return error.CompileFailed;
    }
    return r.text;
}

test "tokens: kinds, columns and the EOF row" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var d: lex.Diag = .{};
    const toks = try lex.lex(a, "x >>s 2 <u 3 'a ::", &d);
    var buf: std.ArrayList(u8) = .empty;
    var w: std.Io.Writer.Allocating = .fromArrayList(a, &buf);
    try lex.dump(&w.writer, "x >>s 2 <u 3 'a ::", toks);
    const got = w.writer.buffered();
    try std.testing.expect(std.mem.indexOf(u8, got, "29 1:3 >>s") != null);
    try std.testing.expect(std.mem.indexOf(u8, got, "36 1:9 <u") != null);
    try std.testing.expect(std.mem.endsWith(u8, got, "0 1:19 \n"));
}

test "lexer: asm block is rejected at the asm token" {
    try expectFails("cap NONE\nasm {\n", .{}, 2, 1, "`asm { }` blocks are not Rux: write the function in Rux");
}

test "lexer: a string may not contain a newline" {
    try expectFails("cap NONE\nconst A = \"ab\ncd\"\n", .{}, 2, 11, "unterminated string");
}

test "parser: a non-identifier at declaration level has no found token" {
    try expectFails("cap NONE\n5\n", .{}, 2, 1, "expected a declaration: module, cap, const, region or fn");
}

test "parser: import needs fn after it" {
    try expectFails("cap NONE\nimport i64\n", .{}, 2, 8, "expected `fn` after `import`");
}

test "lowering: a let of a literal emits no code" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const out = try lowered(arena_state.allocator(), "cap NONE\n\nentry fn main() -> i64 {\n  let a = 1\n  return a\n}\n");
    try expectLine(out, "End 1");
    try expectLine(out, "$entry__ = Func main");
}

test "lowering: cap auto prints the minimum bits" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const out = try lowered(arena_state.allocator(), "cap auto\n\nentry fn main() -> i64 {\n  return sys_argc()\n}\n");
    try expectLine(out, "cap 0x00000100");
}

test "proof numbering: a data segment shifts the proof position of a later loop" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const src =
        "cap DIVERGE\n\ndata msgs { A = \"ab\" }\n\nentry fn main() -> i64 {\n  var i = 0\n  while i < 3 @bound(3) {\n    i += 1\n  }\n  return i\n}\n";
    const out = try lowered(arena_state.allocator(), src);
    try expectLine(out, "proof 1 rule=loop_bound target=0 lo=0 hi=3 witness=0");
    try expectLine(out, "Loop proof=2");
}

test "proof numbering: the index proof is numbered before the stored value" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const src =
        "cap NONE\n\ndata msgs { A = \"ab\" }\nregion buf: u8 slot 0 len 16\n\nentry fn main() -> i64 {\n  var i = 0\n  buf[i & 7] @bound(8) = u8(msgs[i & 1] @bound(2))\n  return 0\n}\n";
    const out = try lowered(arena_state.allocator(), src);
    try expectLine(out, "proof 2 rule=region_index_in_bounds target=0 lo=0 hi=8 witness=0");
    try expectLine(out, "proof 3 rule=const_data_in_bounds target=0 lo=0 hi=2 witness=0");
}

test "diagnostics: a loop bound above 1000000 is reported at the number" {
    const src = "cap NONE\n\nentry fn main() -> i64 {\n  while 1 < 2 @bound(1000001) {\n  }\n  return 0\n}\n";
    try expectFails(src, .{}, 4, 22, "the loop bound is above 1000000, the most vfy accepts:");
}

test "diagnostics: a call with the wrong argument type is reported at the call" {
    const src = "cap NONE\nfn f(x: i64) -> i64 { return x }\nentry fn main() -> i64 { return f(1.5) }\n";
    try expectFails(src, .{}, 3, 33, "an argument has the wrong type in a call to");
}

test "diagnostics: a function used as a value" {
    const src = "cap NONE\nfn f(x: i64) -> i64 { return x }\nentry fn main() -> i64 { return f }\n";
    try expectFails(src, .{}, 3, 33, "function used as a value");
}

test "diagnostics: a region cannot be passed to a function" {
    const src = "cap NONE\nregion a: u8 slot 0 min 0 max 4\nfn f(x: i64) -> i64 { return x }\nentry fn main() -> i64 { return f(a) }\n";
    try expectFails(src, .{}, 4, 35, "a region cannot be passed to a function");
}

test "diagnostics: move reports at the statement with the callee name" {
    const src = "cap NONE\n\nregion a: u8 slot 0 min 0 max 4\nregion b: u8 slot 1 min 0 max 4\n\nentry fn main() -> i64 {\n  move(b, a)\n  return 0\n}\n";
    try expectFails(src, .{}, 7, 3, "the target of move is still owned:");
}

test "diagnostics: --no-check lowers a break outside a loop to nothing" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const src = "cap NONE\n\nentry fn main() -> i64 {\n  break\n  return 0\n}\n";
    try expectFails(src, .{}, 4, 3, "this is not inside a loop:");
    const r = try compile(arena_state.allocator(), src, .{ .check = false });
    try std.testing.expect(r.ok);
}

test "pipeline: arena versions advance after a store and no function table is emitted" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const src =
        "cap auto\ndefault @fg(1) @pol(simd)\narena floats: len 8 mut\npipeline fn scale() -> f64 {\n  let doubled = store_col(floats, col(floats) * 2.0)\n  return assert_finite(sum(doubled))\n}\n";
    const out = try lowered(arena_state.allocator(), src);
    try expectLine(out, "arena 0 len=8 lane=f64x8 mut=true");
    try expectLine(out, "$doubled = ArenaMutate f64x8 fg=1 pol=simd tok=consume(0,1) a=0 b=$t3");
    try std.testing.expect(std.mem.indexOf(u8, out, "Func") == null);
}

test "kernel: a bool region column carries the lane of the accessor" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const src =
        "cap STDIO\n\nregion src: bool slot 0 min 0 max 64\nregion dst: bool slot 1 min 0 max 64\n\nkernel fn copy(n: i64) -> f64 {\n  let m = col1(src, n)\n  store_col(dst, n, m)\n  return 0.0\n}\n\nentry fn main() -> i64 {\n  return 0\n}\n";
    const out = try lowered(arena_state.allocator(), src);
    try expectLine(out, "$m = RegionColumn maskx1 fg=1 pol=simd proof=0 tok=pure a=0 b=$t1");
}

test "chunked reading: the source cap is a constant of main" {
    try std.testing.expectEqual(@as(usize, 64 * 1024 * 1024), @import("main.zig").src_cap);
}
