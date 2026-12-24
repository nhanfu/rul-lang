const std = @import("std");
const t = @import("t.zig");
fn lt(_: void, a: i64, b: i64) bool {
    return @divTrunc(a, 100000) < @divTrunc(b, 100000);
}
fn key(i: i64, n: i64, shape: usize, keys: i64) i64 {
    return switch (shape) {
        0 => t.next(keys),
        1 => @divTrunc(i * keys, n),
        2 => @divTrunc((n - 1 - i) * keys, n),
        3 => @rem(i, keys),
        4 => if (t.next(16) == 0) t.next(keys) else @divTrunc(i * keys, n),
        else => if (i < @divTrunc(n, 2)) @rem(i, keys) else @rem(n - i, keys),
    };
}
fn run(n: i64, shape: usize, keys: i64) !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    defer xs.deinit();
    for (0..@intCast(n)) |u| {
        const i: i64 = @intCast(u);
        try xs.append(key(i, n, shape, keys) * 100000 + i);
    }
    std.sort.pdq(i64, xs.items, {}, lt);
    for (xs.items) |x| t.mix(x);
    t.show();
}
pub fn main() !void {
    t.seed(9);
    for ([_]i64{ 1, 2, 20, 21, 24, 25, 31, 49, 50, 51, 64, 100, 257, 1000, 3000 }) |n| {
        for (0..6) |s| for ([_]i64{ 1, 2, 5, 40, 1000 }) |k| try run(n, s, k);
    }
}
