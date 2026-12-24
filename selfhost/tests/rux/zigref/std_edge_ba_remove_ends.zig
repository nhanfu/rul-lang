const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.len));
    for (p.constSlice()) |x| t.int(@intCast(x));
}
pub fn main() !void {
    var xs = try std.BoundedArray(i64, 7).init(0);
    for (0..7) |i| try xs.append(@intCast(i * 3));
    t.int(xs.orderedRemove(0));
    all(&xs);
    t.int(xs.orderedRemove(xs.len - 1));
    all(&xs);
    t.int(xs.swapRemove(0));
    all(&xs);
    t.int(xs.swapRemove(xs.len - 1));
    all(&xs);
}
