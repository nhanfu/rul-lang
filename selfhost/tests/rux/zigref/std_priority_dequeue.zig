const std = @import("std");
const t = @import("t.zig");
const E = struct { k: i64, v: i64 };
fn cmp(_: void, a: E, b: E) std.math.Order {
    return std.math.order(a.k, b.k);
}
fn both(o: ?E) void {
    if (o) |e| {
        t.mix(e.k);
        t.mix(e.v);
    } else t.mix(-1);
}
pub fn main() !void {
    t.seed(24);
    var q = std.PriorityDequeue(E, void, cmp).init(t.gpa, {});
    for (0..30000) |i| {
        const op = t.next(9);
        const k = t.next(500);
        if (op < 5) try q.add(.{ .k = k, .v = @intCast(i) });
        if (op == 5) both(q.removeMinOrNull());
        if (op == 6) both(q.removeMaxOrNull());
        if (op == 7) both(q.peekMin());
        if (op == 8) both(q.peekMax());
        t.mixu(q.count());
        if (i % 5000 == 0) t.show();
    }
    var i: usize = 0;
    while (q.count() > 0) : (i += 1) {
        if (i % 3 == 0) both(q.removeMaxOrNull()) else both(q.removeMinOrNull());
    }
    t.show();
    t.int(0);
}
