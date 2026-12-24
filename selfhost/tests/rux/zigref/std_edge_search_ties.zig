const std = @import("std");
const t = @import("t.zig");
var xs: std.ArrayList(i64) = undefined;
fn cmp(a: i64, b: i64) std.math.Order {
    return std.math.order(a, b);
}
fn look(x: i64) void {
    t.int(@intCast(std.sort.lowerBound(i64, xs.items, x, cmp)));
    t.int(@intCast(std.sort.upperBound(i64, xs.items, x, cmp)));
    t.opt(std.sort.binarySearch(i64, xs.items, x, cmp));
}
pub fn main() !void {
    xs = std.ArrayList(i64).init(t.gpa);
    look(1);
    try xs.append(4);
    look(3);
    look(4);
    look(5);
    try xs.appendNTimes(4, 6);
    look(3);
    look(4);
    look(5);
    try xs.appendNTimes(9, 5);
    try xs.append(12);
    look(4);
    look(9);
    look(12);
    look(-9223372036854775807);
    look(9223372036854775807);
}
