const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.len));
    for (p.constSlice()) |x| t.int(@intCast(x));
}
pub fn main() !void {
    var xs = try std.BoundedArray(i64, 4).init(0);
    t.st(xs.insert(1, 5));
    t.st(xs.insert(0, 5));
    t.st(xs.insert(2, 6));
    t.st(xs.insert(1, 6));
    t.st(xs.insert(100, 7));
    all(&xs);
    try xs.appendNTimes(8, 2);
    t.st(xs.insert(5, 7));
    t.st(xs.insert(4, 7));
    all(&xs);
}
