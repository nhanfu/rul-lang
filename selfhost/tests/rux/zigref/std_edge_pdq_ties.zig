const std = @import("std");
const t = @import("t.zig");
const E = struct { k: i64, v: i64 };
fn cmp(_: void, a: E, b: E) std.math.Order {
    return std.math.order(a.k, b.k);
}
fn show(e: ?E) void {
    if (e) |x| {
        t.int(1);
        t.int(x.k);
        t.int(x.v);
    } else t.int(0);
}
var q: std.PriorityDequeue(E, void, cmp) = undefined;
fn fill(n: usize, keys: usize) !void {
    q.len = 0;
    for (0..n) |i| try q.add(.{ .k = @intCast(i % keys), .v = @intCast(i) });
}
fn drain(kind: usize) void {
    var i: usize = 0;
    while (q.count() > 0) : (i += 1) {
        show(q.peekMin());
        show(q.peekMax());
        const side = if (kind == 2) i % 2 else kind;
        show(if (side == 0) q.removeMinOrNull() else q.removeMaxOrNull());
    }
}
pub fn main() !void {
    q = std.PriorityDequeue(E, void, cmp).init(t.gpa, {});
    show(q.removeMinOrNull());
    show(q.removeMaxOrNull());
    show(q.peekMin());
    show(q.peekMax());
    t.int(if (q.update(.{ .k = 1, .v = 0 }, .{ .k = 2, .v = 0 })) |_| 1 else |_| 0);
    for (1..5) |n| {
        try fill(n, 1);
        drain(0);
        try fill(n, 1);
        drain(1);
        try fill(n, 5);
        drain(2);
    }
    try fill(20, 1);
    drain(0);
    try fill(20, 1);
    drain(1);
    try fill(23, 3);
    drain(2);
    try fill(16, 4);
    drain(1);
    try q.add(.{ .k = std.math.minInt(i64), .v = 1 });
    try q.add(.{ .k = std.math.maxInt(i64), .v = 2 });
    try q.add(.{ .k = 0, .v = 3 });
    drain(2);
    show(q.removeMaxOrNull());
}
