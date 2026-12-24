const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
pub fn main() !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    try xs.append(3);
    t.int(xs.getLast());
    t.int(if (xs.pop()) |_| 1 else 0);
    t.int(xs.getLast());
}
