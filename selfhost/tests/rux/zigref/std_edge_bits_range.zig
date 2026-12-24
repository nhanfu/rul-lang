const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.count()));
    t.opt(p.findFirstSet());
    var it = p.iterator(.{});
    while (it.next()) |x| t.mixu(x);
    t.show();
}
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
var a = std.StaticBitSet(200).initEmpty();
fn put(from: usize, to: usize, v: bool) void {
    a.setRangeValue(.{ .start = from, .end = to }, v);
    all(&a);
}
pub fn main() void {
    t.seed(1);
    put(0, 0, true);
    put(200, 200, true);
    put(199, 200, true);
    put(0, 1, true);
    put(63, 65, true);
    put(64, 128, true);
    put(127, 128, false);
    put(0, 200, true);
    put(0, 64, false);
    put(128, 192, false);
    put(64, 64, false);
    put(192, 200, false);
    put(3, 199, true);
    put(0, 200, false);
}
