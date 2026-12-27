const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.items.len));
    for (p.items) |x| t.int(@intCast(x));
}
fn run(comptime T: type, p: *std.ArrayList(T)) !void {
    for (0..8) |i| try p.append(@intCast(i + 1));
    all(p);
    t.st(p.append(9));
    all(p);
    while (p.items.len < 16) t.st(p.insert(p.items.len, @intCast(100 + p.items.len)));
    t.st(p.insert(0, 50));
    all(p);
    while (p.items.len < 32) try p.insert(1, @intCast(p.items.len));
    t.st(p.insert(32, 33));
    t.st(p.appendNTimes(6, 31));
    t.st(p.appendNTimes(7, 1));
    all(p);
}
pub fn main() !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    var bs = std.ArrayList(u8).init(t.gpa);
    var ys = std.ArrayList(i64).init(t.gpa);
    try run(i64, &xs);
    try run(u8, &bs);
    try ys.appendNTimes(-1, 64);
    t.st(xs.appendSlice(ys.items));
    t.int(@intCast(xs.items.len));
    t.int(xs.items[64]);
    t.int(xs.items[65]);
    t.int(xs.getLast());
}
