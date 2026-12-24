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
var q: std.PriorityQueue(E, void, cmp) = undefined;
fn fill(n: usize, keys: usize) !void {
    q.clearRetainingCapacity();
    for (0..n) |i| try q.add(.{ .k = @intCast(i % keys), .v = @intCast(i) });
}
fn drain() void {
    while (q.count() > 0) {
        show(q.peek());
        show(q.removeOrNull());
    }
}
fn change(old: i64, k: i64, v: i64) void {
    t.int(if (q.update(.{ .k = old, .v = 0 }, .{ .k = k, .v = v })) |_| 1 else |_| 0);
}
pub fn main() !void {
    q = std.PriorityQueue(E, void, cmp).init(t.gpa, {});
    show(q.removeOrNull());
    show(q.peek());
    change(1, 2, 3);
    try fill(1, 1);
    drain();
    show(q.removeOrNull());
    try fill(12, 1);
    drain();
    try fill(17, 3);
    drain();
    try fill(9, 2);
    show(q.removeIndex(8));
    show(q.removeIndex(0));
    show(q.removeIndex(6));
    show(q.removeIndex(3));
    drain();
    try fill(8, 4);
    change(2, 2, 70);
    change(3, -1, 71);
    change(0, 9, 72);
    change(5, 1, 73);
    change(1, 1, 74);
    drain();
    try q.add(.{ .k = std.math.minInt(i64), .v = 1 });
    try q.add(.{ .k = std.math.maxInt(i64), .v = 2 });
    try q.add(.{ .k = 0, .v = 3 });
    drain();
}
