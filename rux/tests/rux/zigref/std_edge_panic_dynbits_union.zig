const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
pub fn main() !void {
    var a = try std.DynamicBitSet.initEmpty(t.gpa, 65);
    var c = try std.DynamicBitSet.initFull(t.gpa, 65);
    a.setUnion(c);
    t.int(@intCast(a.count()));
    try c.resize(66, false);
    a.setUnion(c);
    t.int(@intCast(a.count()));
}
