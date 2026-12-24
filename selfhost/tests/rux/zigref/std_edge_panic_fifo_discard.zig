const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
pub fn main() !void {
    var xs = std.fifo.LinearFifo(i64, .{ .Static = 4 }).init();
    try xs.writeItem(1);
    try xs.writeItem(2);
    xs.discard(1);
    t.int(@intCast(xs.readableLength()));
    xs.discard(2);
    t.int(@intCast(xs.readableLength()));
}
