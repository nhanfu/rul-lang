const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
fn at(s: isize, n: isize) std.time.Instant {
    return .{ .timestamp = .{ .sec = s, .nsec = n } };
}
pub fn main() void {
    t.int(@intCast(at(5, 9).since(at(5, 9))));
    t.int(@intCast(at(6, 0).since(at(5, 999999999))));
    t.int(@intCast(at(5, 8).since(at(5, 9))));
}
