const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
pub fn main() !void {
    var rb = try std.RingBuffer.init(t.gpa, 4);
    try rb.write(9);
    t.int(rb.readAssumeLength());
    t.int(rb.readAssumeLength());
    t.int(@intCast(rb.len()));
}
