const std = @import("std");
const t = @import("t.zig");
const E = struct { k: i64, v: i64 };
fn cmp(_: void, a: E, b: E) std.math.Order {
    return std.math.order(a.k, b.k);
}
const Q = std.PriorityQueue(E, void, cmp);
fn both(e: E) void {
    t.mix(e.k);
    t.mix(e.v);
}
fn step(p: *Q, op: i64, k: i64, v: i64) !void {
    if (op < 4) try p.add(.{ .k = k, .v = v });
    if (op == 4 or op == 5) {
        if (p.removeOrNull()) |e| both(e) else t.mix(-1);
    }
    if (op == 6 and p.count() > 0) both(p.removeIndex(@as(usize, @intCast(v)) % p.count()));
    if (op == 7) if (p.peek()) |e| both(e);
    if (op == 8) {
        if (p.update(.{ .k = k, .v = 0 }, .{ .k = @rem(v, 100), .v = v })) |_| t.mix(1) else |_| t.mix(0);
    }
    t.mixu(p.count());
}
pub fn main() !void {
    t.seed(23);
    var q = Q.init(t.gpa, {});
    var w = Q.init(t.gpa, {});
    for (0..20000) |i| {
        const op = t.next(9);
        const k = t.next(100);
        try step(&q, op, k, @intCast(i));
        const op2 = t.next(9);
        try step(&w, op2, k, @intCast(i));
        if (i % 4000 == 0) t.show();
    }
    while (q.removeOrNull()) |e| t.mix(e.k * 7 + e.v);
    t.show();
    t.int(0);
}
