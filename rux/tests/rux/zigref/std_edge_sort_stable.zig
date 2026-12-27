const std = @import("std");
const t = @import("t.zig");
fn lt(_: void, a: i64, b: i64) bool {
    return @divTrunc(a, 1000) < @divTrunc(b, 1000);
}
fn run(n: usize, keys: i64) !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    for (0..n) |i| try xs.append(t.next(keys) * 1000 + @as(i64, @intCast(i)));
    t.opt(std.sort.argMin(i64, xs.items, {}, lt));
    t.opt(std.sort.argMax(i64, xs.items, {}, lt));
    std.sort.insertion(i64, xs.items, {}, lt);
    for (xs.items) |x| t.int(x);
}
pub fn main() !void {
    t.seed(5);
    try run(2, 1);
    try run(3, 1);
    try run(8, 2);
    try run(24, 4);
    try run(100, 7);
}
