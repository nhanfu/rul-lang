const std = @import("std");
const t = @import("t.zig");
var xs: std.ArrayList(i64) = undefined;
const lt = std.sort.asc(i64);
fn fill(n: usize, kind: usize) !void {
    xs.clearRetainingCapacity();
    const m: i64 = @intCast(n);
    for (0..n) |j| {
        const i: i64 = @intCast(j);
        try xs.append(switch (kind) {
            0 => i,
            1 => m - i,
            2 => 5,
            3 => -@divTrunc(i, 3),
            else => if (i == m - 1) -1 else i,
        });
    }
}
fn show() void {
    t.int(@intFromBool(std.sort.isSorted(i64, xs.items, {}, lt)));
    for (xs.items) |x| t.mix(x);
    t.show();
}
fn run(n: usize) !void {
    for (0..5) |kind| {
        try fill(n, kind);
        t.int(@intFromBool(std.sort.isSorted(i64, xs.items, {}, lt)));
        t.opt(std.sort.argMin(i64, xs.items, {}, lt));
        t.opt(std.sort.argMax(i64, xs.items, {}, lt));
        std.sort.insertion(i64, xs.items, {}, lt);
        show();
        try fill(n, kind);
        std.sort.heap(i64, xs.items, {}, lt);
        show();
        try fill(n, kind);
        std.sort.pdq(i64, xs.items, {}, lt);
        show();
        std.sort.pdq(i64, xs.items, {}, lt);
        show();
    }
}
pub fn main() !void {
    t.seed(1);
    xs = std.ArrayList(i64).init(t.gpa);
    for ([_]usize{ 0, 1, 2, 3, 20, 21, 24, 25, 49, 50, 51, 300 }) |n| try run(n);
}
