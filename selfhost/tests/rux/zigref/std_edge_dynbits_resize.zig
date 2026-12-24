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
var a: std.DynamicBitSet = undefined;
fn to(n: usize, fill: bool) void {
    t.st(a.resize(n, fill));
    all(&a);
}
pub fn main() !void {
    t.seed(1);
    a = try std.DynamicBitSet.initEmpty(t.gpa, 0);
    all(&a);
    t.opt(a.toggleFirstSet());
    a.toggleAll();
    a.setRangeValue(.{ .start = 0, .end = a.capacity() }, true);
    all(&a);
    to(1, true);
    to(63, false);
    to(64, true);
    to(65, true);
    a.unset(64);
    to(200, true);
    a.unset(199);
    all(&a);
    to(70, false);
    to(200, false);
    to(64, true);
    to(128, true);
    to(129, false);
    a.set(128);
    all(&a);
    const c = try std.DynamicBitSet.initFull(t.gpa, 128);
    b(a.eql(c));
    b(a.unmanaged.subsetOf(c.unmanaged));
    b(a.unmanaged.supersetOf(c.unmanaged));
    b(c.unmanaged.supersetOf(a.unmanaged));
    to(0, true);
    to(300, false);
    to(513, true);
}
