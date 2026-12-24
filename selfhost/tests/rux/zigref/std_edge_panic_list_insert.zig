const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
pub fn main() !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    t.st(xs.insert(0, 4));
    t.st(xs.insert(1, 5));
    t.st(xs.insert(3, 6));
    t.int(@intCast(xs.items.len));
}
